import Combine
import Foundation
import SwiftUI
import WatchConnectivity
import WatchKit

// Daten der Watch-App: der Plan von heute (vom iPhone), was auf der Uhr schon abgehakt wurde,
// die Pause und das laufende Workout. Alles, was die Uhr selbst abhakt, gilt sofort auf der Uhr
// und geht ans iPhone, sobald es erreichbar ist.

struct WatchPlan: Codable, Equatable {
    var v: Int = 1
    var date: String = ""
    var live: Int = 0
    var fin: Int?
    var sid: String?
    var day: String?
    var title: String?
    var start: Double?
    var items: [WatchItem] = []
    var rest: WatchRest?
}

struct WatchItem: Codable, Equatable, Identifiable {
    var i: Int
    var ex: String
    var n: String
    var t: String
    var sets: Int
    var done: Int
    var kg: Double?
    var reps: Double?
    var sec: Double?
    var min: Double?
    var target: String
    var rest: Int
    var side: Int?
    var g: String?      // Supersatz: gleiche Kennung = Sätze im Wechsel (fehlt bei älteren iPhone-Versionen)
    var id: String { "\(i)-\(ex)" }
}

struct WatchRest: Codable, Equatable {
    var end: Double   // ms seit 1970
    var total: Double // s
    var name: String
}

/// Ein Wert, den man für den nächsten Satz einstellen kann (Gewicht, Wiederholungen, Sekunden, Minuten)
struct WatchField: Identifiable, Equatable {
    let key: String     // kg, reps, sec, min (wie in der Web-App)
    let label: String   // kg, Wdh, Sek, Min, m
    let step: Double
    let max: Double
    var id: String { key }
}

extension WatchItem {
    var fields: [WatchField] {
        switch t {
        case "w": return [WatchField(key: "kg", label: "kg", step: 1.25, max: 400), WatchField(key: "reps", label: "Wdh", step: 1, max: 100)]
        case "carry": return [WatchField(key: "kg", label: "kg", step: 1.25, max: 400), WatchField(key: "reps", label: "m", step: 5, max: 1000)]
        case "iso": return [WatchField(key: "sec", label: "Sek", step: 5, max: 600)]
        case "bw": return [WatchField(key: "reps", label: "Wdh", step: 1, max: 200)]
        default: return [WatchField(key: "min", label: "Min", step: 1, max: 300)]
        }
    }

    func value(_ key: String) -> Double? {
        switch key {
        case "kg": return kg
        case "reps": return reps ?? Double(target.split(whereSeparator: { !$0.isNumber }).first ?? "")
        case "sec": return sec ?? Double(target.split(whereSeparator: { !$0.isNumber }).first ?? "")
        default: return min ?? Double(target.split(whereSeparator: { !$0.isNumber }).first ?? "")
        }
    }

    var unitWord: String {
        switch t {
        case "iso": return "Sek"
        case "cardio": return ""
        case "carry": return "m"
        default: return "Wdh"
        }
    }
}

@MainActor
final class WatchModel: NSObject, ObservableObject {
    static let shared = WatchModel()

    @Published private(set) var plan: WatchPlan?
    @Published private(set) var phoneReachable = false
    /// Auf der Uhr abgehakte Sätze, die der Plan vom iPhone noch nicht kennt (Schlüssel: Übung)
    @Published private var localDone: [String: Int] = [:]
    /// Übung, die man auf der Uhr selbst gewählt hat (sonst die erste offene)
    @Published var pickedID: String?
    /// Werte für den nächsten Satz, auf der Uhr eingestellt
    @Published var values: [String: Double] = [:]
    @Published private(set) var restEnd: Date?
    @Published private(set) var restTotal: Double = 0
    @Published private(set) var restName = ""
    @Published var lastLogged: String?

    let workout = WatchWorkout()
    let motion = WatchMotion()
    private var valuesFor = ""
    private var bag: Set<AnyCancellable> = []

    // Phase 2: Satz-Erkennung
    /// Sätze automatisch erkennen und „Satz fertig?“ vorschlagen
    @Published var autoDetect: Bool = UserDefaults.standard.object(forKey: "glowrep.watch.auto") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoDetect, forKey: "glowrep.watch.auto") }
    }
    /// Bewegungsdaten mit den Sätzen aufzeichnen (Trainingsdaten für Phase 3/4)
    @Published var recordMotion: Bool = UserDefaults.standard.object(forKey: "glowrep.watch.rec") as? Bool ?? true {
        didSet { UserDefaults.standard.set(recordMotion, forKey: "glowrep.watch.rec") }
    }
    /// Erkannter Satz, der auf Bestätigung wartet
    @Published private(set) var suggestion: DetectedSet?
    /// Erkannte Sätze direkt eintragen wie bei Motra (Jonas 2026-12-08), sonst erst fragen
    @Published var autoLog: Bool = UserDefaults.standard.object(forKey: "glowrep.watch.autolog") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoLog, forKey: "glowrep.watch.autolog") }
    }
    /// Zuletzt automatisch eingetragener Satz (für „Rückgängig“ und wenn der Satz doch weiterging)
    struct AutoSet: Equatable { let id: String; let sid: String; let ex: String; let name: String; var reps: Int; let at: Date }
    @Published private(set) var lastAuto: AutoSet?
    /// Pause abgelaufen: Zeit läuft rot ins Minus, bis der nächste Satz beginnt
    @Published private(set) var restOvertime = false
    /// Gerade Bewegung am Handgelenk (Anzeige „Bewegung erkannt“)
    @Published private(set) var moving = false
    private var lastLogAt: Double = 0
    private var lastDetected: DetectedSet?
    private var restTimer: Timer?

    private static let planKey = "glowrep.watch.plan"
    private static let localKey = "glowrep.watch.local"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.planKey), let p = try? JSONDecoder().decode(WatchPlan.self, from: data) {
            plan = p
        }
        localDone = UserDefaults.standard.dictionary(forKey: Self.localKey) as? [String: Int] ?? [:]
        dropOldPlan()
        // Sensoren laufen genau dann, wenn das Workout läuft
        workout.$running.removeDuplicates().dropFirst().sink { running in
            Task { @MainActor in WatchModel.shared.workoutRunning(running) }
        }.store(in: &bag)
        motion.onSet = { set in Task { @MainActor in WatchModel.shared.detected(set) } }
        motion.onMoving = { m in Task { @MainActor in WatchModel.shared.moving = m } }
    }

    private func workoutRunning(_ running: Bool) {
        if running {
            motion.start(record: recordMotion)
        } else {
            motion.stop()
            suggestion = nil
            moving = false
        }
    }

    // MARK: Satz-Erkennung (Phase 2)

    /// Übungsarten mit Wiederholungen, bei denen die Erkennung Sinn ergibt (nicht Halten, nicht Cardio)
    var detectable: Bool { guard let t = current?.t else { return false }; return t == "w" || t == "bw" || t == "carry" }

    fileprivate func detected(_ set: DetectedSet) {
        lastDetected = set
        moving = false
        motion.label(["kind": "detected", "start": set.start, "end": set.end, "reps": set.reps,
                      "period": set.period, "rhythm": set.rhythm, "merged": set.merged, "ex": current?.ex ?? ""])
        guard autoDetect, workout.running, detectable else { return }
        // Satz war nur kurz unterbrochen: offenen Vorschlag verlängern, sonst nichts Neues melden
        if set.merged {
            // schon automatisch eingetragen: Wiederholungen nachziehen
            if var a = lastAuto, Date().timeIntervalSince(a.at) < 180, set.reps > a.reps {
                a.reps = set.reps
                lastAuto = a
                send(["id": UUID().uuidString, "action": "upd", "sid": a.sid, "ex": a.ex, "ref": a.id, "reps": set.reps,
                      "ts": Date().timeIntervalSince1970 * 1000])
                return
            }
            guard suggestion != nil else { return }
            suggestion = set
            scheduleSuggestionTimeout(set)
            return
        }
        // Schon von Hand abgehakt (während oder kurz nach dem Satz)? Dann nichts vorschlagen.
        if lastLogAt > set.start - 5 { return }
        if autoLog { autoLogSet(set); return }
        suggestion = set
        WKInterfaceDevice.current().play(.notification)
        scheduleSuggestionTimeout(set)
    }

    /// Unbeantworteter Vorschlag verschwindet nach 2 Minuten
    private func scheduleSuggestionTimeout(_ set: DetectedSet) {
        let id = set.end
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000_000)
            if WatchModel.shared.suggestion?.end == id { WatchModel.shared.dismissSuggestion(silent: true) }
        }
    }

    /// Satz erkannt: sofort eintragen, Pause startet automatisch. Gewicht lässt sich in der Pause anpassen.
    private func autoLogSet(_ set: DetectedSet) {
        guard let cur = current else { return }
        if (cur.t == "w" || cur.t == "bw"), set.reps > 0 { values["reps"] = Double(set.reps) }
        guard let id = logSet(source: "auto") else { return }
        lastAuto = AutoSet(id: id, sid: plan?.sid ?? "", ex: cur.ex, name: cur.n, reps: set.reps, at: Date())
    }

    /// Automatisch eingetragenen Satz zurücknehmen (war kein Satz)
    func undoAuto() {
        guard let a = lastAuto else { return }
        send(["id": UUID().uuidString, "action": "unset", "sid": a.sid, "ex": a.ex, "ref": a.id, "ts": Date().timeIntervalSince1970 * 1000])
        if let n = localDone[a.ex], n > 0 { localDone[a.ex] = n - 1; saveLocal() }
        motion.label(["kind": "undone", "ex": a.ex, "ts": Date().timeIntervalSince1970])
        lastAuto = nil
        restOver(haptic: false)
        pickedID = items.first { $0.ex == a.ex }?.id
        valuesFor = ""
        refreshValues()
    }

    func confirmSuggestion() {
        guard suggestion != nil else { return }
        logSet(source: "auto")
        suggestion = nil
    }

    /// „Nein“: kein Satz. Wird als Gegenbeispiel mit aufgezeichnet.
    func dismissSuggestion(silent: Bool = false) {
        guard let s = suggestion else { return }
        motion.label(["kind": silent ? "ignored" : "rejected", "start": s.start, "end": s.end, "ex": current?.ex ?? ""])
        suggestion = nil
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Plan

    private static func todayString() -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Plan von gestern nicht mehr zeigen
    func dropOldPlan() {
        if let p = plan, p.date != Self.todayString() {
            plan = nil
            localDone = [:]
            saveLocal()
        }
    }

    fileprivate func receive(json: String) {
        guard let data = json.data(using: .utf8), let p = try? JSONDecoder().decode(WatchPlan.self, from: data) else { return }
        let wasLive = plan?.live == 1 && plan?.sid == p.sid
        let localKeyChanged = plan?.sid != p.sid
        plan = p
        UserDefaults.standard.set(data, forKey: Self.planKey)
        if localKeyChanged { localDone = [:] }
        // Was das iPhone jetzt kennt, muss die Uhr nicht mehr selbst zählen
        for item in p.items where (localDone[item.ex] ?? 0) <= item.done { localDone[item.ex] = nil }
        saveLocal()
        // Pause vom iPhone übernehmen (z. B. am iPhone abgehakt)
        if let r = p.rest {
            let end = Date(timeIntervalSince1970: r.end / 1000)
            if end > Date(), restEnd == nil || abs(end.timeIntervalSince(restEnd!)) > 2 { startRest(until: end, total: r.total, name: r.name) }
        }
        refreshValues()
        // Training am iPhone abgeschlossen: Workout auf der Uhr auch beenden
        if wasLive, p.fin == 1, workout.running { Task { await finishWorkout() } }
        // Training am iPhone ohne Satz beendet (verworfen): Workout auf der Uhr verwerfen
        else if wasLive, p.live == 0, p.fin != 1, workout.running { restOver(haptic: false); workout.discard() }
    }

    private func saveLocal() { UserDefaults.standard.set(localDone, forKey: Self.localKey) }

    func done(_ item: WatchItem) -> Int { max(item.done, localDone[item.ex] ?? 0) }

    var items: [WatchItem] { plan?.items ?? [] }
    var hasPlan: Bool { !items.isEmpty }
    var totalSets: Int { items.reduce(0) { $0 + $1.sets } }
    var doneSets: Int { items.reduce(0) { $0 + min(done($1), $1.sets) } }

    /// Die Übung, die gerade dran ist
    var current: WatchItem? {
        if let id = pickedID, let it = items.first(where: { $0.id == id }), done(it) < it.sets { return it }
        return choose { done($0) }
    }

    var next: WatchItem? {
        guard let cur = current else { return nil }
        let n = done(cur) + 1
        if cur.g == nil && n < cur.sets { return cur }
        return choose { $0.id == cur.id ? n : done($0) }
    }

    /// Erste offene Übung; im Supersatz die Übung der Gruppe mit den wenigsten Sätzen (A1, B1, A2, B2 …)
    private func choose(_ d: (WatchItem) -> Int) -> WatchItem? {
        guard let first = items.first(where: { d($0) < $0.sets }) else { return nil }
        guard let g = first.g else { return first }
        let open = items.filter { $0.g == g && d($0) < $0.sets }
        return open.min { d($0) < d($1) } ?? first
    }

    /// Im Supersatz kommt die Pause erst, wenn alle Übungen der Runde dran waren
    private func roundOpen(after cur: WatchItem, sets n: Int) -> Bool {
        guard let g = cur.g else { return false }
        return items.contains { $0.g == g && $0.id != cur.id && done($0) < n && done($0) < $0.sets }
    }

    /// Werte für den nächsten Satz aus dem Plan übernehmen, wenn sich Übung oder Satz geändert haben
    func refreshValues() {
        guard let cur = current else { values = [:]; valuesFor = ""; return }
        let key = "\(cur.id)#\(done(cur))"
        guard key != valuesFor else { return }
        let sameExercise = valuesFor.hasPrefix(cur.id + "#")
        valuesFor = key
        // Gleiche Übung, und das iPhone kennt den letzten Satz noch nicht: die auf der Uhr eingestellten Werte behalten
        if sameExercise, (localDone[cur.ex] ?? 0) > cur.done, !values.isEmpty { return }
        var v: [String: Double] = [:]
        for f in cur.fields { if let x = cur.value(f.key) { v[f.key] = x } }
        values = v
    }

    func pick(_ item: WatchItem) {
        pickedID = item.id
        valuesFor = ""
        refreshValues()
    }

    // MARK: Satz abhaken

    @discardableResult
    func logSet(source: String = "manual") -> String? {
        guard let cur = current else { return nil }
        let sid = plan?.sid ?? ""
        let id = UUID().uuidString
        var msg: [String: Any] = [
            "id": id, "action": "set", "sid": sid, "ex": cur.ex,
            "ts": Date().timeIntervalSince1970 * 1000
        ]
        if source == "auto" { msg["auto"] = 1 } else { lastAuto = nil }
        restOver(haptic: false)
        for f in cur.fields { if let x = values[f.key] { msg[f.key] = x } }
        send(msg)
        let n = done(cur) + 1
        localDone[cur.ex] = n
        saveLocal()
        lastLogged = "Satz \(n) gespeichert"
        // Beschriftung für die Bewegungsdaten
        let now = Date().timeIntervalSince1970
        lastLogAt = now
        var label: [String: Any] = ["kind": "set", "src": source, "ex": cur.ex, "name": cur.n, "type": cur.t,
                                    "set": n, "ts": now]
        for f in cur.fields { if let x = values[f.key] { label[f.key] = x } }
        if let d = lastDetected, now - d.end < 180 {
            label["det"] = ["start": d.start, "end": d.end, "reps": d.reps, "period": d.period, "rhythm": d.rhythm]
        }
        motion.label(label)
        if source == "manual" { suggestion = nil }
        WKInterfaceDevice.current().play(.success)
        if !workout.running { Task { await startWorkout(tellPhone: true) } }
        if cur.rest > 0 && (n < cur.sets || next != nil) && !roundOpen(after: cur, sets: n) {
            startRest(until: Date().addingTimeInterval(Double(cur.rest)), total: Double(cur.rest), name: cur.n)
        }
        if n >= cur.sets || cur.g != nil { pickedID = nil }
        refreshValues()
        return id
    }

    // MARK: Pause

    // Pause läuft oder ist abgelaufen und zählt ins Minus (bis zum nächsten Satz, höchstens 15 Minuten)
    var resting: Bool { restEnd != nil }

    func startRest(until end: Date, total: Double, name: String) {
        restEnd = end
        restTotal = max(total, 1)
        restName = name
        restOvertime = false
        restTimer?.invalidate()
        restTimer = Timer.scheduledTimer(withTimeInterval: max(0.1, end.timeIntervalSinceNow), repeats: false) { _ in
            Task { @MainActor in WatchModel.shared.restElapsed() }
        }
    }

    /// Pause vorbei: kräftig antippen, Zeit läuft rot ins Minus weiter
    private func restElapsed() {
        guard restEnd != nil else { return }
        restOvertime = true
        WKInterfaceDevice.current().play(.notification)
        restTimer?.invalidate()
        restTimer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: false) { _ in
            Task { @MainActor in WatchModel.shared.restOver(haptic: false) }
        }
    }

    func addRest(_ seconds: Double) {
        guard let e = restEnd else { return }
        let base = max(e, Date())
        startRest(until: base.addingTimeInterval(seconds), total: restOvertime ? seconds : restTotal + seconds, name: restName)
    }

    func restOver(haptic: Bool) {
        restTimer?.invalidate()
        restTimer = nil
        guard restEnd != nil else { return }
        restEnd = nil
        restOvertime = false
        if haptic { WKInterfaceDevice.current().play(.notification) }
    }

    // MARK: Workout

    func startWorkout(tellPhone: Bool) async {
        guard !workout.running else { return }
        await workout.start()
        if tellPhone, workout.running {
            send(["id": UUID().uuidString, "action": "start", "ts": Date().timeIntervalSince1970 * 1000])
        }
    }

    func finishWorkout() async {
        restOver(haptic: false)
        let sets = items.isEmpty ? localDone.values.reduce(0, +) : doneSets
        await workout.finish(sets: sets)
    }

    // MARK: Senden

    private func send(_ msg: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        // transferUserInfo kommt garantiert an (auch später); das iPhone erkennt doppelte an der id
        s.transferUserInfo(msg)
        if s.isReachable { s.sendMessage(msg, replyHandler: nil, errorHandler: nil) }
    }

    fileprivate func askPhone() {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["action": "hello"], replyHandler: { reply in
            if let ctx = reply["ctx"] as? String, !ctx.isEmpty {
                Task { @MainActor in WatchModel.shared.receive(json: ctx) }
            }
        }, errorHandler: nil)
    }

    fileprivate func setReachable(_ r: Bool) { phoneReachable = r }
}

extension WatchModel: WCSessionDelegate {
    // Aufzeichnung ist auf dem iPhone angekommen: auf der Uhr löschen
    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard error == nil else { return }
        try? FileManager.default.removeItem(at: fileTransfer.file.fileURL)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let ctx = session.receivedApplicationContext["ctx"] as? String
        let reachable = session.isReachable
        Task { @MainActor in
            if let ctx = ctx { WatchModel.shared.receive(json: ctx) }
            WatchModel.shared.setReachable(reachable)
            WatchModel.shared.askPhone()
            // Aufzeichnungen, die noch auf der Uhr liegen, ans iPhone schicken
            if !WatchModel.shared.workout.running { WatchMotion.sendAll() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let ctx = applicationContext["ctx"] as? String else { return }
        Task { @MainActor in WatchModel.shared.receive(json: ctx) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let ctx = message["ctx"] as? String else { return }
        Task { @MainActor in WatchModel.shared.receive(json: ctx) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            WatchModel.shared.setReachable(reachable)
            if reachable { WatchModel.shared.askPhone() }
        }
    }
}
