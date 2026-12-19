import Foundation
import WatchKit

// Selbsttest der Watch-App für den watchOS-Simulator (GitHub Actions: .github/workflows/watch-test.yml).
// Läuft nur, wenn die App mit dem Startargument -celadoSelfTest geöffnet wird; sonst passiert hier nichts.
// Spielt ein Training durch, wie es Jonas auf der Uhr macht: Plan vom iPhone, Workout (Puls, Zeit),
// Satz von Hand, Pause mit Minuszeit, Supersatz im Wechsel, automatisch erkannter Satz mit Korrektur
// und Rückgängig, Workout pausieren, Training am iPhone beenden.
// Ausgabe (stdout): "CELADO-TEST OK|FAIL|INFO <Name>: <Details>", "CELADO-SNAP <Name>" (der Workflow macht
// dann ein Bildschirmfoto) und am Ende "CELADO-TEST DONE <ok>/<alle>".

@MainActor
enum WatchSelfTest {
    static var enabled: Bool { ProcessInfo.processInfo.arguments.contains("-celadoSelfTest") }

    private static var ok = 0
    private static var all = 0

    private static func check(_ name: String, _ pass: Bool, _ detail: String = "") {
        all += 1
        if pass { ok += 1 }
        print("CELADO-TEST \(pass ? "OK" : "FAIL") \(name)\(detail.isEmpty ? "" : ": " + detail)")
    }

    private static func info(_ name: String, _ detail: String) {
        print("CELADO-TEST INFO \(name): \(detail)")
    }

    /// Bildschirmfoto anfordern und kurz warten, bis der Workflow es gemacht hat
    private static func snap(_ name: String) async {
        print("CELADO-SNAP \(name)")
        await sleep(3)
    }

    private static func sleep(_ s: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000))
    }

    /// Wartet, bis die Bedingung gilt (höchstens `timeout` Sekunden)
    private static func wait(_ timeout: Double, _ cond: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if cond() { return true }
            await sleep(0.25)
        }
        return cond()
    }

    private static func today() -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func plan(live: Int, fin: Int?, start: Double) -> String {
        let d = today()
        var o: [String: Any] = [
            "v": 1, "date": d, "live": live, "sid": "s-\(d)-A", "day": "A", "title": "Selbsttest", "start": start, "hrHi": 150,
            "items": [
                ["i": 0, "ex": "bbbench", "n": "Bankdrücken", "t": "w", "sets": 2, "done": 0, "kg": 60, "reps": 8, "target": "8", "rest": 5],
                ["i": 1, "ex": "curl", "n": "Bizeps-Curl", "t": "w", "sets": 2, "done": 0, "kg": 12.5, "reps": 10, "target": "10", "rest": 5, "g": "g0"],
                ["i": 2, "ex": "pushdown", "n": "Trizepsdrücken", "t": "w", "sets": 2, "done": 0, "kg": 20, "reps": 12, "target": "12", "rest": 5, "g": "g0"],
                ["i": 3, "ex": "plank", "n": "Plank", "t": "iso", "sets": 1, "done": 0, "sec": 45, "target": "45", "rest": 0],
            ],
        ]
        if let f = fin { o["fin"] = f }
        let data = try! JSONSerialization.data(withJSONObject: o)
        return String(data: data, encoding: .utf8)!
    }

    /// Künstliche Bizeps-Curls wie in tests/run.js: Ruhe, 10 Wiederholungen à 2,5 s, Ruhe
    private static func curlSamples(from t0: Double) -> [MotionSample] {
        var seed: UInt64 = 7
        func g() -> Double {
            var x = 0.0
            for _ in 0..<3 { seed = (seed * 16807) % 2147483647; x += Double(seed) / 2147483647 }
            return (x - 1.5) * 0.6
        }
        var out: [MotionSample] = []
        var t = t0
        for (kind, dur) in [("rest", 20.0), ("curl", 25.0), ("rest", 20.0)] {
            let n = Int(dur * 50)
            for i in 0..<n {
                var s = MotionSample(t: t, ax: 0.01 * g(), ay: 0.01 * g(), az: 0.01 * g(), rx: 0.03 * g(), ry: 0.03 * g(), rz: 0.03 * g(),
                                     gx: 0, gy: -0.2, gz: -0.98)
                if kind == "curl" {
                    let ph = 2 * Double.pi * (Double(i) / 50) / 2.5
                    let ang = (1 - cos(ph)) / 2 * 2.2
                    s.gy = -cos(ang); s.gz = -sin(ang); s.rx += 1.4 * sin(ph); s.ax += 0.12 * sin(ph) + 0.03 * g(); s.ay += 0.08 * cos(ph)
                }
                out.append(s)
                t += 0.02
            }
        }
        return out
    }

    static func run() async {
        let m = WatchModel.shared
        let w = m.workout
        let saved = (m.autoDetect, m.autoLog, m.recognizeExercise, m.recordMotion)
        m.autoDetect = true
        m.autoLog = true
        m.recognizeExercise = false
        m.recordMotion = false
        m.sentLog = []
        await sleep(2)
        print("CELADO-TEST START")

        // 1. Plan vom iPhone
        let start = Date().timeIntervalSince1970 * 1000
        m.receive(json: plan(live: 1, fin: nil, start: start))
        check("Plan empfangen", m.items.count == 4, "\(m.items.count) Übungen")
        check("Erste Übung dran", m.current?.ex == "bbbench", m.current?.n ?? "keine")
        check("Werte aus dem Plan", m.values["kg"] == 60 && m.values["reps"] == 8, "\(m.values)")

        // 2. Workout: Puls, Kalorien, Zeit (Apple Health)
        Task { await m.startWorkout(tellPhone: true) }
        await sleep(2)
        await snap("health-freigabe")
        let running = await wait(120) { w.running || w.problem != nil }
        check("Workout läuft", w.running, w.problem ?? (running ? "" : "nach 120 s nicht gestartet (wartet auf Apple-Health-Freigabe: \(w.starting))"))
        check("Start ans iPhone gemeldet", (m.sentLog ?? []).contains { $0["action"] as? String == "start" })
        if w.running {
            let hr = await wait(30) { w.heartRate > 0 }
            info("Puls", hr ? "\(Int(w.heartRate)) bpm" : "kein Pulswert nach 30 s (im Simulator möglich)")
            info("Bewegungssensor", m.motion.available ? "verfügbar" : "im Simulator nicht verfügbar")
        }
        await snap("satz-eintragen")

        // 3. Satz von Hand (Gewicht mit der Krone geändert)
        m.values["kg"] = 62.5
        m.logSet()
        let last = m.sentLog?.last ?? [:]
        check("Satz ans iPhone", last["action"] as? String == "set" && last["ex"] as? String == "bbbench"
              && (last["kg"] as? Double) == 62.5 && (last["reps"] as? Double) == 8, "\(last)")
        check("Satz gezählt", m.items.first.map { m.done($0) } == 1)
        check("Pause startet", m.resting && !m.restOvertime)
        await snap("pause")
        _ = await wait(8) { m.restOvertime }
        check("Pause läuft ins Minus", m.restOvertime)
        await snap("pause-minus")

        // 4. Zweiter Satz, dann Supersatz im Wechsel
        m.logSet()
        check("Übung fertig, weiter zum Supersatz", m.current?.ex == "curl", m.current?.ex ?? "keine")
        m.restOver(haptic: false)
        m.logSet() // Curl 1
        check("Supersatz: keine Pause zwischen A und B", !m.resting)
        check("Supersatz: dann Trizeps", m.current?.ex == "pushdown", m.current?.ex ?? "keine")
        await snap("supersatz")
        m.logSet() // Trizeps 1
        check("Supersatz: Pause nach der Runde", m.resting)
        check("Supersatz: wieder Curl", m.current?.ex == "curl", m.current?.ex ?? "keine")
        m.restOver(haptic: false)

        // 5. Automatisch erkannter Satz (Bewegungsdaten künstlich, die Sensoren gibt es im Simulator nicht)
        var det = SetDetector()
        var found: [DetectedSet] = []
        for s in curlSamples(from: Date().timeIntervalSince1970 + 10) {
            if let d = det.push(s) { if d.merged, !found.isEmpty { found.removeLast() }; found.append(d) }
        }
        check("Satz-Erkennung findet den Satz", found.count == 1 && abs((found.first?.reps ?? 0) - 10) <= 1,
              found.map { "\($0.reps) Wdh, \(Int($0.duration)) s" }.joined(separator: " | "))
        if let set = found.first, w.running {
            m.detected(set)
            check("Satz erkannt: Meldung mit Timer", m.pending != nil && m.pending?.until != nil
                  && (m.sentLog?.last?["action"] as? String) == "det", "\(m.pending.map { "\($0.name) \($0.reps) Wdh" } ?? "nichts")")
            await snap("satz-erkannt")
            let ref = m.pending?.ref
            // Timer läuft ab: Satz wird von selbst eingetragen
            let logged = await wait(WatchModel.confirmSeconds + 3) { m.pending == nil }
            let setMsg = m.sentLog?.last(where: { $0["action"] as? String == "set" })
            check("Nach Ablauf eingetragen", logged && m.lastSet?.ex == "curl" && (setMsg?["auto"] as? Int) == 1
                  && setMsg?["id"] as? String == ref, "\(m.lastSet.map { "\($0.name) \(Int($0.reps ?? 0)) Wdh" } ?? "nichts")")
            check("iPhone erfährt es", (m.sentLog?.last?["action"] as? String) == "detx" && (m.sentLog?.last?["how"] as? String) == "auto")
            await snap("auto-satz")
            m.adjustLast(by: 1)
            check("Wiederholungen nachträglich ändern", m.sentLog?.last?["action"] as? String == "upd" && (m.sentLog?.last?["reps"] as? Double) == Double(set.reps + 1))
            m.editLast("kg", 15)
            check("Gewicht nachträglich ändern", m.sentLog?.last?["action"] as? String == "upd" && (m.sentLog?.last?["kg"] as? Double) == 15)
            m.undoLast()
            check("Satz löschen", m.sentLog?.last?["action"] as? String == "unset" && m.current?.ex == "curl")
            // Zweite Erkennung: „Kein Satz“
            m.detected(DetectedSet(start: Date().timeIntervalSince1970 + 100, end: Date().timeIntervalSince1970 + 120, reps: 9, period: 2, rhythm: 0.8))
            m.rejectPending()
            check("Kein Satz verwirft", m.pending == nil && (m.sentLog?.last?["how"] as? String) == "no")
        } else {
            check("Satz erkannt", false, w.running ? "kein Satz erkannt" : "Workout läuft nicht, Erkennung aus")
        }

        // 6. Workout pausieren und fortsetzen
        if w.running {
            w.togglePause()
            check("Workout pausiert", await wait(5) { w.paused })
            await snap("workout-pausiert")
            w.togglePause()
            check("Workout fortgesetzt", await wait(5) { !w.paused })
        }

        // 7. Training am iPhone abgeschlossen: Workout auf der Uhr endet mit Zusammenfassung
        m.receive(json: plan(live: 0, fin: 1, start: start))
        let ended = await wait(15) { w.summary != nil && !w.running }
        check("Ende vom iPhone beendet das Workout", ended)
        await snap("zusammenfassung")
        w.clearSummary()

        // 8. Training auf der Uhr beenden: das iPhone erfährt es, die Uhr zeigt nicht wieder das laufende Training
        m.receive(json: plan(live: 1, fin: nil, start: start))
        Task { await m.startWorkout(tellPhone: false) }
        _ = await wait(20) { w.running || w.problem != nil }
        if w.running {
            await m.finishWorkout(tellPhone: true)
            check("Beenden auf der Uhr ans iPhone", m.sentLog?.last?["action"] as? String == "end")
            check("Uhr bleibt beendet, solange das iPhone noch läuft", m.endedSid != nil && !w.running)
            await snap("beendet-auf-uhr")
            w.clearSummary()
        } else {
            check("Beenden auf der Uhr", false, "Workout startet nicht")
        }

        (m.autoDetect, m.autoLog, m.recognizeExercise, m.recordMotion) = saved
        m.sentLog = nil
        print("CELADO-TEST DONE \(ok)/\(all)")
    }
}
