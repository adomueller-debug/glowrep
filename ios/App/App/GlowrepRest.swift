import ActivityKit
import Foundation
import UIKit
import UserNotifications

// Startet, verlängert und beendet die Pausen-Live-Activity.
// Die Web-App meldet über "glowrepNative" {type: "rest", end: <ms>, total: <s>, name, next, day};
// end = 0 heißt: Pause vorbei oder übersprungen.
// Liegt die App im Hintergrund, kommt zum Pausenende zusätzlich eine kurze Mitteilung mit Ton
// (nur wenn Mitteilungen schon erlaubt sind, z. B. für die Supplement-Erinnerungen).
@MainActor
final class GlowrepRest {
    static let shared = GlowrepRest()
    private var activity: Activity<GlowrepRestAttributes>?
    private var end: Date?
    private var name = ""
    private static let noteID = "glowrep.rest.end"

    private init() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in GlowrepRest.shared.scheduleNote() }
        }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in GlowrepRest.shared.cancelNote() }
        }
        // Reste einer früheren Sitzung (App wurde beendet) aufräumen. Die Liste jetzt festhalten:
        // sonst beendet der Task auch die Activity, die gleich danach für die erste Meldung startet.
        let old = Activity<GlowrepRestAttributes>.activities
        Task { for a in old { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    // Laufendes Training: {type: "live", start: <ms>, name, next, day, canTick}; start = 0 heißt: beendet
    private var liveStart: Date?
    private var liveName = ""
    private var liveNext: String?
    private var liveCanTick = false
    private var day = ""
    private var restStart: Date?

    func handleLive(_ body: [String: Any]) {
        let ms = (body["start"] as? NSNumber)?.doubleValue ?? 0
        if ms > 0 {
            liveStart = Date(timeIntervalSince1970: ms / 1000)
            liveName = body["name"] as? String ?? ""
            liveNext = body["next"] as? String
            liveCanTick = (body["canTick"] as? Bool) ?? false
            if let d = body["day"] as? String, !d.isEmpty { day = d }
        } else {
            liveStart = nil
            end = nil
            restStart = nil
            cancelNote()
        }
        refresh()
    }

    func handle(_ body: [String: Any]) {
        let endMs = (body["end"] as? NSNumber)?.doubleValue ?? 0
        guard endMs > 0 else { stop(); return }
        let total = (body["total"] as? NSNumber)?.doubleValue ?? 0
        let endDate = Date(timeIntervalSince1970: endMs / 1000)
        guard endDate > Date() else { stop(); return }
        restStart = endDate.addingTimeInterval(-max(total, 1))
        name = body["name"] as? String ?? ""
        restNext = body["next"] as? String
        if let d = body["day"] as? String, !d.isEmpty { day = d }
        end = endDate
        if UIApplication.shared.applicationState == .background { scheduleNote() }
        refresh()
    }
    private var restNext: String?

    // Pause hat Vorrang; ohne Pause zeigt die Activity das laufende Training, ohne beides endet sie.
    // Nach dem Pausenende bleibt die Pause stehen und zählt rot ins Minus, bis der nächste Satz startet
    // (Knopf "Nächster Satz", Satz abgehakt oder Pause übersprungen), höchstens 15 Minuten lang.
    private static let overMax: TimeInterval = 15 * 60
    private func refresh() {
        let content: ActivityContent<GlowrepRestAttributes.ContentState>
        if let end = end, let rs = restStart, end > Date().addingTimeInterval(-Self.overMax) {
            let state = GlowrepRestAttributes.ContentState(start: rs, end: end, exercise: name, next: restNext, workoutStart: liveStart, resting: true, canTick: liveStart != nil && liveCanTick, tone: tone.rawValue)
            content = ActivityContent(state: state, staleDate: end) // staleDate: das System zeichnet zum Pausenende neu (Minus-Zeit)
        } else if let ls = liveStart {
            let state = GlowrepRestAttributes.ContentState(start: ls, end: ls, exercise: liveName, next: liveNext, workoutStart: ls, resting: false, canTick: liveCanTick, tone: tone.rawValue)
            content = ActivityContent(state: state, staleDate: nil)
        } else {
            guard let a = activity else { return }
            activity = nil
            Task { await a.end(nil, dismissalPolicy: .immediate) }
            return
        }
        if let a = activity, a.activityState == .active {
            Task { await a.update(content) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            if !warnedOff {
                warnedOff = true
                report?("Live-Aktivitäten sind für Glowrep aus. Einschalten unter Einstellungen › Glowrep › Live-Aktivitäten.")
            }
            return
        }
        do {
            activity = try Activity.request(attributes: GlowrepRestAttributes(day: day), content: content, pushType: nil)
        } catch {
            print("Glowrep Live Activity:", error)
            report?("Live-Aktivität konnte nicht starten: \(error.localizedDescription)")
        }
    }

    // Zeigt einen Hinweis in der App (setzt GlowrepTabs.swift), damit ein Fehler nicht unsichtbar bleibt
    var report: ((String) -> Void)?
    private var warnedOff = false

    // Tagesfarbe für Sperrbildschirm und Dynamic Island (setzt GlowTheme, sobald die Erholung berechnet ist)
    private var tone: GlowTone = .neutral
    func setTone(_ t: GlowTone) {
        guard t != tone else { return }
        tone = t
        if activity != nil { refresh() }
    }

    // "Nächster Satz" im Sperrbildschirm: Pause beenden, die Activity zeigt wieder das Training
    func nextSet() {
        stop()
    }

    func stop() {
        end = nil
        restStart = nil
        cancelNote()
        refresh()
    }

    private func scheduleNote() {
        guard let end = end, end > Date().addingTimeInterval(1) else { return }
        let label = name, id = Self.noteID
        // Den Notification-Center im Callback neu holen statt ihn einzufangen (Swift-Concurrency-Warnung)
        UNUserNotificationCenter.current().getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            let c = UNMutableNotificationContent()
            c.title = "Pause vorbei"
            c.body = label.isEmpty ? "Weiter mit dem nächsten Satz." : "Weiter mit \(label)."
            c.sound = .default
            let t = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: t))
        }
    }

    private func cancelNote() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.noteID])
    }
}
