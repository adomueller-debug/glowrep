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
        // Reste einer früheren Sitzung (App wurde beendet) aufräumen
        Task { for a in Activity<GlowrepRestAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    func handle(_ body: [String: Any]) {
        let endMs = (body["end"] as? NSNumber)?.doubleValue ?? 0
        guard endMs > 0 else { stop(); return }
        let total = (body["total"] as? NSNumber)?.doubleValue ?? 0
        let endDate = Date(timeIntervalSince1970: endMs / 1000)
        guard endDate > Date() else { stop(); return }
        let startDate = endDate.addingTimeInterval(-max(total, 1))
        name = body["name"] as? String ?? ""
        end = endDate
        let state = GlowrepRestAttributes.ContentState(start: startDate, end: endDate, exercise: name, next: body["next"] as? String)
        let content = ActivityContent(state: state, staleDate: endDate)
        if UIApplication.shared.applicationState == .background { scheduleNote() }
        if let a = activity, a.activityState == .active {
            Task { await a.update(content) }
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(attributes: GlowrepRestAttributes(day: body["day"] as? String ?? ""), content: content, pushType: nil)
        } catch {
            print("Glowrep Live Activity:", error)
        }
    }

    func stop() {
        end = nil
        cancelNote()
        guard let a = activity else { return }
        activity = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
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
