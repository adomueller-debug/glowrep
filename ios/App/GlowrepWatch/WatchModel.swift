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
    var hrHi: Double?   // Puls „sehr hoch“ (vom iPhone aus Ruhepuls und Maximalpuls)
    var lvl: Int?       // Empfehlung von heute: 2 steigern, 1 wie geplant, 0 leichter, -1 Pause
    var rest: WatchRest?
    /// Welche Übung man je Bewegungsart sonst macht: Familie -> [ex, Name, Art] (Phase 4, vom iPhone)
    var fam: [String: [String]]?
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
    /// Hinweis, wenn der Puls lange sehr hoch ist (einmal pro 10 Minuten)
    @Published private(set) var hrWarn: (text: String, at: Date)?
    private var hrHighSince: Date?
    private var hrWarnedAt: Date?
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
    struct AutoSet: Equatable { let id: String; let sid: String; let ex: String; let name: String; var reps: Int; let at: Date; var learned = false }
    @Published private(set) var lastAuto: AutoSet?
    /// Pause abgelaufen: Zeit läuft rot ins Minus, bis der nächste Satz beginnt
    @Published private(set) var restOvertime = false
    /// Gerade Bewegung am Handgelenk (Anzeige „Bewegung erkannt“)
    @Published private(set) var moving = false

    // Phase 3/4: Wiederholungen live zählen, Übung erkennen
    /// Wiederholungen im laufenden Satz
    @Published private(set) var liveReps = 0
    /// Übung automatisch erkennen (aus dem Plan wählen oder neu hinzufügen)
    @Published var recognizeExercise: Bool = UserDefaults.standard.object(forKey: "glowrep.watch.exrec") as? Bool ?? true {
        didSet { UserDefaults.standard.set(recognizeExercise, forKey: "glowrep.watch.exrec") }
    }
    /// Hinweis „Erkannt: …“ oder „Neu: …“ (mit Rückgängig, wenn neu hinzugefügt)
    struct Recognized: Equatable { let text: String; let addedID: String?; let prevID: String?; let at: Date }
    @Published private(set) var recognized: Recognized?
    /// Auf der Uhr hinzugefügte Übungen, die der Plan vom iPhone noch nicht enthält
    @Published private var extra: [WatchItem] = []
    /// Aufzeichnungen, die noch auf der Uhr liegen
    @Published private(set) var waitingRecordings = 0
    private var lastLogAt: Double = 0
    private var lastLearned = false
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
        workout.$heartRate.removeDuplicates().sink { hr in
            Task { @MainActor in WatchModel.shared.heartRateChanged(hr) }
        }.store(in: &bag)
        motion.onSet = { set in Task { @MainActor in WatchModel.shared.detected(set) } }
        motion.onMoving = { m in Task { @MainActor in WatchModel.shared.movingChanged(m) } }
        motion.onLiveReps = { n in Task { @MainActor in WatchModel.shared.liveRepsChanged(n) } }
        motion.onEarlyFeatures = { f in Task { @MainActor in WatchModel.shared.recognize(f, final: false) } }
        if let data = UserDefaults.standard.data(forKey: Self.extraKey), let e = try? JSONDecoder().decode([WatchItem].self, from: data),
           UserDefaults.standard.string(forKey: Self.extraKey + ".date") == Self.todayString() {
            extra = e
        }
        refreshWaiting()
    }

    private static let extraKey = "glowrep.watch.extra"

    private func saveExtra() {
        if let data = try? JSONEncoder().encode(extra) { UserDefaults.standard.set(data, forKey: Self.extraKey) }
        UserDefaults.standard.set(Self.todayString(), forKey: Self.extraKey + ".date")
    }

    /// Richtung der x-Achse: zeigt sie zur Hand? (linkes Handgelenk + Krone rechts oder rechtes + Krone links)
    private var xSign: Double {
        let d = WKInterfaceDevice.current()
        let left = d.wristLocation == .left, crownRight = d.crownOrientation == .right
        return left == crownRight ? 1 : -1
    }

    /// 90 Sekunden am Stück über der Grenze: einmal antippen und kurz einblenden, ruhig statt Alarm
    private func heartRateChanged(_ hr: Double) {
        guard workout.running, !workout.paused, let hi = plan?.hrHi, hi > 100, hr > 0 else { hrHighSince = nil; return }
        if hr >= hi {
            let now = Date()
            if hrHighSince == nil { hrHighSince = now }
            if let since = hrHighSince, now.timeIntervalSince(since) >= 90, hrWarnedAt.map({ now.timeIntervalSince($0) > 600 }) ?? true {
                hrWarnedAt = now
                hrWarn = ("Puls lange sehr hoch (\(Int(hr))). Atme durch, die nächste Pause darf länger sein.", now)
                WKInterfaceDevice.current().play(.notification)
            }
        } else if hr < hi - 8 {
            hrHighSince = nil
        }
    }

    func dismissHRWarn() { hrWarn = nil }

    private func movingChanged(_ m: Bool) {
        moving = m
        if m { liveReps = 0 }
    }

    /// Jede neue Wiederholung kurz am Handgelenk antippen
    private func liveRepsChanged(_ n: Int) {
        guard autoDetect, moving else { return }
        if n > liveReps && n > 0 { WKInterfaceDevice.current().play(.click) }
        liveReps = n
    }

    // MARK: Übung erkennen (Phase 4)

    /// Übungen, die gerade erkannt werden können (mit Wiederholungen)
    private func repItems() -> [WatchItem] { items.filter { $0.t == "w" || $0.t == "bw" || $0.t == "carry" } }

    fileprivate func recognize(_ f: [Double], final: Bool) {
        guard recognizeExercise, autoDetect, workout.running else { return }
        // Von Hand gewählte Übung nicht überstimmen, solange man sie gerade erst gewählt hat
        if let at = pickedAt, Date().timeIntervalSince(at) < 120 { return }
        let cands = repItems().map { ExerciseClassifier.Candidate(id: $0.id, ex: $0.ex, open: done($0) < $0.sets) }
        var pref: [String: (ex: String, name: String, type: String)] = [:]
        for (k, v) in plan?.fam ?? [:] where v.count == 3 { pref[k] = (v[0], v[1], v[2]) }
        switch ExerciseClassifier.decide(f, candidates: cands, current: current?.id, pref: pref) {
        case .keep:
            break
        case .switchTo(let id):
            guard let it = items.first(where: { $0.id == id }) else { return }
            let prev = current?.id
            pickedID = id
            valuesFor = ""
            refreshValues()
            recognized = Recognized(text: "Erkannt: \(it.n)", addedID: nil, prevID: prev, at: Date())
            motion.label(["kind": "recognized", "ex": it.ex, "final": final, "ts": Date().timeIntervalSince1970])
            WKInterfaceDevice.current().play(.directionUp)
        case .add(let ex, let name, let type):
            addExercise(ex: ex, name: name, type: type, final: final)
        }
    }

    /// Neue Übung ins Training (auf der Uhr sofort, das iPhone übernimmt sie in die Einheit)
    private func addExercise(ex: String, name: String, type: String, final: Bool) {
        let item = WatchItem(i: 1000 + extra.count, ex: ex, n: name, t: type, sets: 3, done: 0, kg: nil, reps: nil, sec: nil, min: nil,
                             target: "", rest: 90, side: 0, g: nil)
        let prev = current?.id
        extra.append(item)
        saveExtra()
        pickedID = item.id
        valuesFor = ""
        refreshValues()
        send(["id": UUID().uuidString, "action": "add", "sid": plan?.sid ?? "", "ex": ex, "n": name,
              "ts": Date().timeIntervalSince1970 * 1000])
        recognized = Recognized(text: "Neu: \(name)", addedID: item.id, prevID: prev, at: Date())
        motion.label(["kind": "added", "ex": ex, "final": final, "ts": Date().timeIntervalSince1970])
        WKInterfaceDevice.current().play(.directionUp)
    }

    /// „Falsch“: hinzugefügte Übung wieder entfernen (nur solange noch kein Satz darin ist)
    func undoRecognized() {
        guard let r = recognized else { return }
        recognized = nil
        pickedID = r.prevID
        pickedAt = Date()
        valuesFor = ""
        refreshValues()
        guard let id = r.addedID, let it = extra.first(where: { $0.id == id }) else { return }
        if done(it) > 0 { return }
        extra.removeAll { $0.id == id }
        saveExtra()
        if pickedID == id { pickedID = nil }
        send(["id": UUID().uuidString, "action": "rem", "sid": plan?.sid ?? "", "ex": it.ex, "ts": Date().timeIntervalSince1970 * 1000])
        valuesFor = ""
        refreshValues()
    }

    func refreshWaiting() { waitingRecordings = workout.running ? 0 : WatchMotion.waitingRecordings() }

    /// Aufzeichnungen jetzt ans iPhone schicken
    func sendRecordings() {
        WatchMotion.sendAll()
        refreshWaiting()
    }

    private func workoutRunning(_ running: Bool) {
        if running {
            motion.start(record: recordMotion, xSign: xSign)
            waitingRecordings = 0
        } else {
            motion.stop()
            suggestion = nil
            moving = false
            liveReps = 0
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                WatchModel.shared.refreshWaiting()
            }
        }
    }

    // MARK: Satz-Erkennung (Phase 2)

    /// Übungsarten mit Wiederholungen, bei denen die Erkennung Sinn ergibt (nicht Halten, nicht Cardio)
    var detectable: Bool { guard let t = current?.t else { return false }; return t == "w" || t == "bw" || t == "carry" }

    func detected(_ set: DetectedSet) {
        lastDetected = set
        moving = false
        motion.label(["kind": "detected", "start": set.start, "end": set.end, "reps": set.reps,
                      "period": set.period, "rhythm": set.rhythm, "merged": set.merged, "ex": current?.ex ?? ""])
        liveReps = 0
        if !set.merged, let f = set.features { recognize(f, final: true) }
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
        lastAuto = AutoSet(id: id, sid: plan?.sid ?? "", ex: cur.ex, name: cur.n, reps: set.reps, at: Date(), learned: lastLearned)
    }

    /// Wiederholungen des automatisch eingetragenen Satzes korrigieren (Pausen-Ansicht, ±)
    func adjustAuto(by d: Int) {
        guard var a = lastAuto else { return }
        a.reps = max(0, a.reps + d)
        lastAuto = a
        send(["id": UUID().uuidString, "action": "upd", "sid": a.sid, "ex": a.ex, "ref": a.id, "reps": a.reps,
              "ts": Date().timeIntervalSince1970 * 1000])
        motion.label(["kind": "corrected", "ex": a.ex, "reps": a.reps, "ts": Date().timeIntervalSince1970])
    }

    /// Automatisch eingetragenen Satz zurücknehmen (war kein Satz)
    func undoAuto() {
        guard let a = lastAuto else { return }
        send(["id": UUID().uuidString, "action": "unset", "sid": a.sid, "ex": a.ex, "ref": a.id, "ts": Date().timeIntervalSince1970 * 1000])
        if let n = localDone[a.ex], n > 0 { localDone[a.ex] = n - 1; saveLocal() }
        motion.label(["kind": "undone", "ex": a.ex, "ts": Date().timeIntervalSince1970])
        if a.learned { ExerciseClassifier.forgetLast(ex: a.ex) }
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
            extra = []
            saveExtra()
            localDone = [:]
            saveLocal()
        }
    }

    func receive(json: String) {
        guard let data = json.data(using: .utf8), let p = try? JSONDecoder().decode(WatchPlan.self, from: data) else { return }
        let wasLive = plan?.live == 1 && plan?.sid == p.sid
        let localKeyChanged = plan?.sid != p.sid
        plan = p
        UserDefaults.standard.set(data, forKey: Self.planKey)
        if p.live != 1 || p.sid != endedSid { endedSid = nil }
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

    var items: [WatchItem] {
        let p = plan?.items ?? []
        return p + extra.filter { e in !p.contains { $0.ex == e.ex } }
    }
    var hasPlan: Bool { !items.isEmpty }
    var totalSets: Int { items.reduce(0) { $0 + $1.sets } }
    var doneSets: Int { items.reduce(0) { $0 + min(done($1), $1.sets) } }

    /// Die Übung, die gerade dran ist
    var current: WatchItem? {
        if let id = pickedID, let it = items.first(where: { $0.id == id }) ?? itemFor(pickedID: id), done(it) < it.sets { return it }
        return choose { done($0) }
    }

    /// Auf der Uhr hinzugefügte Übung steht inzwischen im Plan vom iPhone (andere id): über die Übung finden
    private func itemFor(pickedID id: String) -> WatchItem? {
        guard let ex = id.split(separator: "-", maxSplits: 1).last.map(String.init) else { return nil }
        return items.first { $0.ex == ex }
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

    private var pickedAt: Date?

    func pick(_ item: WatchItem) {
        pickedID = item.id
        pickedAt = Date()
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
        lastLearned = false
        if let d = lastDetected, now - d.end < 180 {
            label["det"] = ["start": d.start, "end": d.end, "reps": d.reps, "period": d.period, "rhythm": d.rhythm]
            // Übung lernen: dieser Satz gehört zu dieser Übung
            if let f = d.features, cur.t == "w" || cur.t == "bw" || cur.t == "carry" {
                ExerciseClassifier.learn(f, ex: cur.ex, name: cur.n, type: cur.t)
                lastLearned = true
            }
            lastDetected = nil
        }
        // Auf der Uhr hinzugefügte Übung bleibt offen, bis eine andere erkannt oder gewählt wird
        if let k = extra.firstIndex(where: { $0.id == cur.id }), n >= extra[k].sets {
            extra[k].sets = n + 1
            saveExtra()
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
        endedSid = nil
        await workout.start()
        if tellPhone, workout.running {
            send(["id": UUID().uuidString, "action": "start", "ts": Date().timeIntervalSince1970 * 1000])
        }
    }

    /// Auf der Uhr beendetes Training: der Plan vom iPhone kann noch kurz „läuft“ sagen, bis das iPhone es auch beendet hat
    @Published private(set) var endedSid: String?

    /// tellPhone: auf der Uhr beendet, das iPhone beendet das Training dann auch
    func finishWorkout(tellPhone: Bool = false) async {
        if tellPhone {
            endedSid = plan?.sid ?? ""
            send(["id": UUID().uuidString, "action": "end", "sid": plan?.sid ?? "", "ts": Date().timeIntervalSince1970 * 1000])
        }
        restOver(haptic: false)
        let sets = items.isEmpty ? localDone.values.reduce(0, +) : doneSets
        await workout.finish(sets: sets)
    }

    // MARK: Senden

    /// Selbsttest (WatchSelfTest.swift): gesendete Nachrichten mitschreiben
    var sentLog: [[String: Any]]?

    private func send(_ msg: [String: Any]) {
        sentLog?.append(msg)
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
        Task { @MainActor in WatchModel.shared.refreshWaiting() }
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
            WatchModel.shared.refreshWaiting()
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
