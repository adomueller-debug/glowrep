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
    /// Tagesform als Wort (schonen/locker/bereit/vollekraft) und nächstes Training („Oberkörper 17:30“), vom iPhone
    var tf: String?
    var tfNext: String?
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
        case "w": return [WatchField(key: "kg", label: "kg", step: 2.5, max: 400), WatchField(key: "reps", label: "Wdh", step: 1, max: 100)]
        case "carry": return [WatchField(key: "kg", label: "kg", step: 2.5, max: 400), WatchField(key: "reps", label: "m", step: 5, max: 1000)]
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

// @Observable statt ObservableObject (watchOS 10): eine Ansicht zeichnet nur neu, wenn sich ein Wert ändert,
// den sie wirklich liest. Vorher zeichnete jeder Pulswert, jede gezählte Wiederholung und jede Sekunde
// die ganze Uhr-Oberfläche neu (Ruckeln beim Wischen und Drehen der Krone).
@MainActor
@Observable
final class WatchModel: NSObject {
    static let shared = WatchModel()

    private(set) var plan: WatchPlan?
    private(set) var phoneReachable = false
    /// Auf der Uhr abgehakte Sätze, die der Plan vom iPhone noch nicht kennt (Schlüssel: Übung)
    private var localDone: [String: Int] = [:]
    /// Übung, die man auf der Uhr selbst gewählt hat (sonst die erste offene)
    var pickedID: String?
    /// Werte für den nächsten Satz, auf der Uhr eingestellt
    var values: [String: Double] = [:]
    private(set) var restEnd: Date?
    private(set) var restTotal: Double = 0
    private(set) var restName = ""
    var lastLogged: String?

    let workout = WatchWorkout()
    /// Hinweis, wenn der Puls lange sehr hoch ist (einmal pro 10 Minuten, 20 Sekunden sichtbar)
    private(set) var hrWarn: String?
    @ObservationIgnored private var hrHighSince: Date?
    @ObservationIgnored private var hrWarnedAt: Date?
    let motion = WatchMotion()
    @ObservationIgnored private var valuesFor = ""

    // Einstellungen: liegen direkt in UserDefaults (Zugriff/Änderung trotzdem beobachtet)
    @ObservationIgnored private let defaults = UserDefaults.standard
    private func flag(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }

    // Phase 2: Satz-Erkennung
    /// Sätze automatisch erkennen und „Satz erkannt“ melden
    var autoDetect: Bool {
        get { access(keyPath: \.autoDetect); return flag("glowrep.watch.auto") }
        set { withMutation(keyPath: \.autoDetect) { defaults.set(newValue, forKey: "glowrep.watch.auto") } }
    }
    /// Bewegungsdaten mit den Sätzen aufzeichnen (Trainingsdaten für Phase 3/4)
    var recordMotion: Bool {
        get { access(keyPath: \.recordMotion); return flag("glowrep.watch.rec") }
        set { withMutation(keyPath: \.recordMotion) { defaults.set(newValue, forKey: "glowrep.watch.rec") } }
    }
    /// Erkannten Satz nach Ablauf des Timers selbst eintragen (Jonas 2026-12-19); aus = nur nach „Stimmt“
    var autoLog: Bool {
        get { access(keyPath: \.autoLog); return flag("glowrep.watch.autolog") }
        set { withMutation(keyPath: \.autoLog) { defaults.set(newValue, forKey: "glowrep.watch.autolog") } }
    }
    /// Sekunden, bis ein erkannter Satz von selbst eingetragen wird
    static let confirmSeconds: Double = 10

    /// Erkannter Satz, der auf Bestätigung wartet (Uhr und iPhone zeigen „Satz erkannt“ mit Timer)
    struct PendingSet: Equatable {
        let ref: String         // wird zur id des Satzes, wenn er eingetragen wird (iPhone ordnet so zu)
        var set: DetectedSet
        var ex: String
        var name: String
        /// Übung in der Meldung von Hand gewählt (dann darf die Uhr daraus lernen, auch wenn der Timer einträgt)
        var exChosen = false
        var reps: Int
        /// Läuft ab = wird eingetragen. nil: Timer angehalten (man hat etwas geändert oder Auto-Eintragen ist aus)
        var until: Date?
        let at: Date
    }
    private(set) var pending: PendingSet?

    /// Zuletzt eingetragener Satz (nachträglich Gewicht/Wiederholungen ändern, „Satz löschen“)
    struct LoggedSet: Equatable {
        let id: String; let sid: String; let ex: String; let name: String; let type: String
        var reps: Double?; var kg: Double?; var sec: Double?; var min: Double?
        let number: Int; let auto: Bool; let at: Date; var learned = false
        /// Beginn des erkannten Satzes (nur bei automatisch erkannten Sätzen), damit ein „verlängerter“
        /// Satz nur genau diesen Eintrag ändert
        var detStart: Double? = nil
    }
    private(set) var lastSet: LoggedSet?
    /// Pause abgelaufen: Zeit läuft rot ins Minus, bis der nächste Satz beginnt
    private(set) var restOvertime = false
    /// Gerade Bewegung am Handgelenk (Anzeige „Bewegung erkannt“)
    private(set) var moving = false

    // Phase 3/4: Wiederholungen live zählen, Übung erkennen
    /// Wiederholungen im laufenden Satz
    private(set) var liveReps = 0
    /// Übung automatisch erkennen (aus dem Plan wählen oder neu hinzufügen)
    var recognizeExercise: Bool {
        get { access(keyPath: \.recognizeExercise); return flag("glowrep.watch.exrec") }
        set { withMutation(keyPath: \.recognizeExercise) { defaults.set(newValue, forKey: "glowrep.watch.exrec") } }
    }
    /// Hinweis „Erkannt: …“ oder „Neu: …“ (mit Rückgängig, wenn neu hinzugefügt), 15 Sekunden sichtbar
    struct Recognized: Equatable { let text: String; let addedID: String?; let prevID: String?; let at: Date }
    private(set) var recognized: Recognized?
    /// Auf der Uhr hinzugefügte Übungen, die der Plan vom iPhone noch nicht enthält
    private var extra: [WatchItem] = []
    /// Aufzeichnungen, die noch auf der Uhr liegen
    private(set) var waitingRecordings = 0
    @ObservationIgnored private var lastLogAt: Double = 0
    @ObservationIgnored private var lastLearned = false
    @ObservationIgnored private var lastDetected: DetectedSet?
    @ObservationIgnored private var restTimer: Timer?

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
        workout.onRunning = { running in WatchModel.shared.workoutRunning(running) }
        workout.onHeartRate = { hr in WatchModel.shared.heartRateChanged(hr) }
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
                hrWarn = "Puls lange sehr hoch (\(Int(hr))). Atme durch, die nächste Pause darf länger sein."
                WKInterfaceDevice.current().play(.notification)
                later(20) { m in m.hrWarn = nil }
            }
        } else if hr < hi - 8 {
            hrHighSince = nil
        }
    }

    func dismissHRWarn() { hrWarn = nil }

    /// Etwas nach einer Weile erledigen (Hinweise ausblenden, Timer). Statt Ansichten, die jede Sekunde neu zeichnen.
    private func later(_ seconds: Double, _ job: @escaping @MainActor (WatchModel) -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            job(WatchModel.shared)
        }
    }

    private func showRecognized(_ r: Recognized) {
        recognized = r
        later(15) { m in if m.recognized == r { m.recognized = nil } }
    }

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
            showRecognized(Recognized(text: "Erkannt: \(it.n)", addedID: nil, prevID: prev, at: Date()))
            motion.label(["kind": "recognized", "ex": it.ex, "final": final, "ts": Date().timeIntervalSince1970])
            WKInterfaceDevice.current().play(.directionUp)
        case .add(let ex, let name, let type):
            // Mit Plan vom iPhone nichts Neues hinzufügen: an Maschinen lag die Uhr dabei meist falsch
            // (Jonas 2026-12-20: Flys/Latzug als „KH-Schulterdrücken“). Ohne Plan (freies Training) weiter wie bisher.
            guard plan?.items.isEmpty ?? true else { return }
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
        showRecognized(Recognized(text: "Neu: \(name)", addedID: item.id, prevID: prev, at: Date()))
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
            // Erst ablehnen (Beschriftung landet noch in der Aufnahme), dann Sensoren aus
            if pending != nil { rejectPending(silent: true) }
            motion.stop()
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
        guard autoDetect, workout.running, !workout.paused, detectable else { return }
        // Satz war nur kurz unterbrochen und ging weiter
        if set.merged {
            // Wartet noch auf Bestätigung: Wiederholungen nachziehen, Timer neu starten (der Satz lief ja weiter)
            if var p = pending {
                p.set = set
                if p.until != nil {
                    p.reps = set.reps
                    if usesReps { values["reps"] = Double(set.reps) }
                    p.until = Date().addingTimeInterval(Self.confirmSeconds)
                }
                pending = p
                schedulePending(p)
                tellPhone(p)
                return
            }
            // Schon eingetragen: Wiederholungen nachziehen
            // Nur wenn der verlängerte Satz genau dieser Eintrag ist (nicht z. B. nach „Kein Satz“ ein anderer)
            if var a = lastSet, a.auto, a.detStart == set.start, Date().timeIntervalSince(a.at) < 180, Double(set.reps) > (a.reps ?? 0) {
                a.reps = Double(set.reps)
                lastSet = a
                send(["id": UUID().uuidString, "action": "upd", "sid": a.sid, "ex": a.ex, "ref": a.id, "reps": set.reps,
                      "ts": Date().timeIntervalSince1970 * 1000])
            }
            return
        }
        // Schon von Hand abgehakt (während oder kurz nach dem Satz)? Dann nichts melden.
        if lastLogAt > set.start - 5 { lastDetected = nil; return }
        if pending != nil { confirmPending() } // Vorheriger Satz noch offen: der zählt, jetzt kommt der neue
        guard let cur = current else { return }
        if usesReps, set.reps > 0 { values["reps"] = Double(set.reps) }
        let p = PendingSet(ref: UUID().uuidString, set: set, ex: cur.ex, name: cur.n, reps: set.reps,
                           until: autoLog ? Date().addingTimeInterval(Self.confirmSeconds) : nil, at: Date())
        pending = p
        WKInterfaceDevice.current().play(.notification)
        schedulePending(p)
        tellPhone(p)
    }

    /// Wiederholungen der aktuellen Übung sind Wiederholungen (nicht Meter beim Tragen)
    private var usesReps: Bool { current?.t == "w" || current?.t == "bw" }

    /// Timer abgelaufen: eintragen. Ohne Timer verschwindet die Meldung nach 2 Minuten.
    private func schedulePending(_ p: PendingSet) {
        let wait = p.until.map { $0.timeIntervalSinceNow } ?? 120
        let ref = p.ref, until = p.until
        later(wait) { m in
            guard let now = m.pending, now.ref == ref, now.until == until else { return }
            if until != nil { m.confirmPending(auto: true) } else { m.rejectPending(silent: true) }
        }
    }

    /// Gewicht oder Wiederholungen in der Meldung geändert: Timer anhalten, man bestätigt selbst
    func pendingEdited() {
        guard var p = pending, p.until != nil else { return }
        p.until = nil
        if let r = values["reps"] { p.reps = Int(r) }
        pending = p
        schedulePending(p)
        tellPhone(p)
    }

    /// Andere Übung für den erkannten Satz wählen (Meldung: auf den Namen tippen)
    func changePendingExercise(_ item: WatchItem) {
        guard var p = pending else { return }
        p.ex = item.ex
        p.name = item.n
        p.exChosen = true
        p.until = nil
        pending = p
        pickedID = item.id
        pickedAt = Date()
        // Werte der neuen Übung übernehmen, erkannte Wiederholungen behalten
        var v: [String: Double] = [:]
        for f in item.fields { if let x = item.value(f.key) { v[f.key] = x } }
        if item.t == "w" || item.t == "bw" { v["reps"] = Double(p.reps) }
        values = v
        valuesFor = "\(item.id)#\(done(item))"
        schedulePending(p)
        tellPhone(p)
        motion.label(["kind": "exchosen", "ex": item.ex, "ts": Date().timeIntervalSince1970])
    }

    /// „Stimmt“ (Uhr oder iPhone) oder Timer abgelaufen: Satz eintragen, Pause startet
    func confirmPending(auto: Bool = false) {
        guard let p = pending else { return }
        pending = nil
        // Übung inzwischen gewechselt? Der Satz gehört zur Übung, bei der er erkannt wurde
        if current?.ex != p.ex, let it = items.first(where: { $0.ex == p.ex && done($0) < $0.sets }) { pickedID = it.id }
        logSet(source: "auto", id: p.ref, learn: !auto || p.exChosen, det: p.set)
        sendNow(["action": "detx", "ref": p.ref, "how": auto ? "auto" : "ok"])
    }

    /// „Kein Satz“: nichts eintragen. Wird als Gegenbeispiel mit aufgezeichnet.
    func rejectPending(silent: Bool = false) {
        guard let p = pending else { return }
        pending = nil
        // Abgelehnte Bewegung nie als Beispiel für eine Übung lernen
        if lastDetected?.start == p.set.start { lastDetected = nil }
        motion.label(["kind": silent ? "ignored" : "rejected", "start": p.set.start, "end": p.set.end, "ex": p.ex])
        sendNow(["action": "detx", "ref": p.ref, "how": "no"])
        valuesFor = ""
        refreshValues()
    }

    /// Antwort vom iPhone („Stimmt“ / „Kein Satz“ in der Meldung)
    fileprivate func phoneAnswered(ref: String, ok: Bool) {
        guard pending?.ref == ref else { return }
        if ok { confirmPending() } else { rejectPending() }
    }

    /// Meldung „Satz erkannt“ auch auf dem iPhone zeigen (nur wenn erreichbar, sonst wäre sie veraltet)
    private func tellPhone(_ p: PendingSet) {
        var msg: [String: Any] = ["action": "det", "ref": p.ref, "sid": plan?.sid ?? "", "ex": p.ex, "n": p.name,
                                  "until": (p.until?.timeIntervalSince1970 ?? 0) * 1000]
        if usesReps { msg["reps"] = p.reps }
        if let kg = values["kg"] { msg["kg"] = kg }
        sendNow(msg)
    }

    /// Zuletzt eingetragenen Satz nachträglich ändern (Gewicht, Wiederholungen …)
    func editLast(_ key: String, _ value: Double) {
        guard var a = lastSet else { return }
        let v = max(0, value)
        switch key {
        case "kg": a.kg = v
        case "reps": a.reps = v
        case "sec": a.sec = v
        default: a.min = v
        }
        lastSet = a
        // Gewicht gilt auch für die nächsten Sätze dieser Übung (wie auf dem iPhone)
        if key == "kg", current?.ex == a.ex { values["kg"] = v }
        send(["id": UUID().uuidString, "action": "upd", "sid": a.sid, "ex": a.ex, "ref": a.id, key: v,
              "ts": Date().timeIntervalSince1970 * 1000])
        motion.label(["kind": "corrected", "ex": a.ex, key: v, "ts": Date().timeIntervalSince1970])
    }

    /// Wiederholungen des letzten Satzes um d ändern (Kurzform für ± in der Pause)
    func adjustLast(by d: Double) {
        guard let a = lastSet else { return }
        editLast("reps", (a.reps ?? 0) + d)
    }

    /// Zuletzt eingetragenen Satz löschen (war kein Satz)
    func undoLast() {
        guard let a = lastSet else { return }
        send(["id": UUID().uuidString, "action": "unset", "sid": a.sid, "ex": a.ex, "ref": a.id, "ts": Date().timeIntervalSince1970 * 1000])
        if let n = localDone[a.ex], n > 0 { localDone[a.ex] = n - 1; saveLocal() }
        motion.label(["kind": "undone", "ex": a.ex, "ts": Date().timeIntervalSince1970])
        if a.learned { ExerciseClassifier.forgetLast(ex: a.ex) }
        lastSet = nil
        restOver(haptic: false)
        pickedID = items.first { $0.ex == a.ex }?.id
        valuesFor = ""
        refreshValues()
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

    @ObservationIgnored private var pickedAt: Date?

    func pick(_ item: WatchItem) {
        pickedID = item.id
        pickedAt = Date()
        valuesFor = ""
        refreshValues()
    }

    // MARK: Satz abhaken

    @discardableResult
    /// learn: Satz als Beispiel für die Übungserkennung merken. Nur wenn ein Mensch ihn bestätigt hat
    /// (von Hand abgehakt, „Stimmt“, Übung in der Meldung gewählt), nicht wenn der Timer ihn eingetragen hat.
    func logSet(source: String = "manual", id given: String? = nil, learn: Bool = true, det: DetectedSet? = nil) -> String? {
        let detStart = det?.start
        guard let cur = current else { return nil }
        let sid = plan?.sid ?? ""
        let id = given ?? UUID().uuidString
        // Von Hand abgehakt, während „Satz erkannt“ wartet: das ist derselbe Satz
        if source == "manual", let p = pending {
            pending = nil
            sendNow(["action": "detx", "ref": p.ref, "how": "ok"])
        }
        var msg: [String: Any] = [
            "id": id, "action": "set", "sid": sid, "ex": cur.ex,
            "ts": Date().timeIntervalSince1970 * 1000
        ]
        if source == "auto" { msg["auto"] = 1 }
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
        // Automatisch: genau die Erkennung dieses Satzes (nicht die neuere, die ihn gerade bestätigt hat).
        // Von Hand: nur eine Erkennung, die kurz vorher zu Ende ging (nicht z. B. die der Vorübung im Supersatz).
        let match = det ?? (source == "manual" ? lastDetected.flatMap { now - $0.end < 45 ? $0 : nil } : nil)
        if let d = match {
            label["det"] = ["start": d.start, "end": d.end, "reps": d.reps, "period": d.period, "rhythm": d.rhythm]
            // Übung lernen: dieser Satz gehört zu dieser Übung
            if learn, let f = d.features, cur.t == "w" || cur.t == "bw" || cur.t == "carry" {
                ExerciseClassifier.learn(f, ex: cur.ex, name: cur.n, type: cur.t)
                lastLearned = true
            }
            if lastDetected?.start == d.start { lastDetected = nil }
        }
        // Auf der Uhr hinzugefügte Übung bleibt offen, bis eine andere erkannt oder gewählt wird
        if let k = extra.firstIndex(where: { $0.id == cur.id }), n >= extra[k].sets {
            extra[k].sets = n + 1
            saveExtra()
        }
        motion.label(label)
        lastSet = LoggedSet(id: id, sid: sid, ex: cur.ex, name: cur.n, type: cur.t, reps: values["reps"], kg: values["kg"],
                            sec: values["sec"], min: values["min"], number: n, auto: source == "auto", at: Date(), learned: lastLearned,
                            detStart: detStart)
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
    private(set) var endedSid: String?

    /// tellPhone: auf der Uhr beendet, das iPhone beendet das Training dann auch
    func finishWorkout(tellPhone: Bool = false) async {
        // Erkannter Satz mit laufendem Timer zählt noch mit
        if let p = pending { if p.until != nil { confirmPending(auto: true) } else { rejectPending(silent: true) } }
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
    @ObservationIgnored var sentLog: [[String: Any]]?

    private func send(_ msg: [String: Any]) {
        sentLog?.append(msg)
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        // transferUserInfo kommt garantiert an (auch später); das iPhone erkennt doppelte an der id
        s.transferUserInfo(msg)
        if s.isReachable { s.sendMessage(msg, replyHandler: nil, errorHandler: nil) }
    }

    /// Nur jetzt sinnvoll (Meldung „Satz erkannt“): direkt senden, wenn das iPhone erreichbar ist, sonst verwerfen
    private func sendNow(_ msg: [String: Any]) {
        var m = msg
        m["id"] = m["id"] ?? UUID().uuidString
        m["ts"] = Date().timeIntervalSince1970 * 1000
        sentLog?.append(m)
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(m, replyHandler: nil, errorHandler: nil)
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
        // iPhone: „Stimmt“ / „Kein Satz“ in der Meldung „Satz erkannt“
        if message["cmd"] as? String == "det", let ref = message["ref"] as? String {
            let ok = message["ok"] as? Bool ?? false
            Task { @MainActor in WatchModel.shared.phoneAnswered(ref: ref, ok: ok) }
            return
        }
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
