import Foundation

// Erkennt Sätze aus den Bewegungsdaten der Uhr (Phase 2).
// Reine Rechnung ohne Apple-Frameworks: dieselbe Logik steckt zum Testen in
// ios/App/GlowrepWatch/tests/set-detector.js (künstliche Fälle: node run.js).
// Eingestellt mit dem öffentlichen Microsoft-Datensatz RecoFit (94 Personen, 126 Trainings,
// 1.346 Sätze): findet ca. 81 % der Sätze, ca. 87 % der Meldungen sind echte Sätze.
//
// Idee: Ein Satz ist eine Phase, in der sich eine Bewegung gleichmäßig wiederholt
// (eine Wiederholung dauert 1,2 bis 7 Sekunden). Jede Sekunde werden die letzten 10 Sekunden
// geprüft. Zwei rhythmische Fenster mit gleichem Tempo = Satz beginnt, 4 Sekunden ohne
// Rhythmus = Satz vorbei. Eine Ruhepause ist nicht nötig (zwischen Sätzen bewegt man sich meist).
// Gehen (Armschwung schneller als 1,6 s, Unterarm dreht sich kaum) und einzelne Handgriffe zählen nicht.

struct MotionSample {
    var t: Double                     // Sekunden seit 1970
    var ax: Double, ay: Double, az: Double   // Beschleunigung ohne Schwerkraft (g)
    var rx: Double, ry: Double, rz: Double   // Drehung (rad/s)
    var gx: Double, gy: Double, gz: Double   // Schwerkraft-Richtung (Lage der Uhr)
}

struct DetectedSet: Equatable {
    let start: Double
    let end: Double
    let reps: Int          // geschätzte Wiederholungen (Phase 3 macht das genauer)
    let period: Double     // Sekunden pro Wiederholung
    let rhythm: Double     // 0...1, wie gleichmäßig
    /// true: verlängert den zuletzt gemeldeten Satz (war nur kurz unterbrochen)
    var merged = false
    /// Merkmale für die Übungserkennung (ExerciseClassifier), nil wenn zu kurz
    var features: [Double]? = nil
    var duration: Double { end - start }
}

struct SetDetector {
    // Gleiche Werte wie im JS-Test
    static let rate = 50.0          // Hz
    static let downsample = 5       // 50 Hz -> 10 Hz für die Auswertung
    static let window = 10.0        // s, geprüftes Fenster
    static let startRun = 2         // rhythmische Fenster in Folge, bis ein Satz beginnt
    static let endMiss = 4          // Sekunden ohne Rhythmus, bis der Satz vorbei ist
    static let periodTolerance = 0.35
    static let mergeGap = 10.0      // s, kürzere Unterbrechung bei gleichem Tempo = derselbe Satz
    static let minDuration = 6.0    // s
    static let minReps = 4
    static let maxDuration = 90.0   // s, länger am Stück ist kein Kraftsatz (Cardio)
    // Cardio (Rudergerät, Crosstrainer, Rad): nach 60 s Satz mit mind. 80 % rhythmischen Sekunden in der letzten Minute
    // ist es kein Satz. Danach nichts melden, bis 20 s ohne Rhythmus vergangen sind.
    // Aus Jonas' Aufnahmen 12/2026: Aufwärmen am Gerät lief als „Latzug 79 Wdh“, echte Sätze hatten höchstens 42 %.
    static let cardioMin = 60.0
    static let cardioFrac = 0.8
    static let cardioQuiet = 20
    // Nur ein schneller Takt (unter 2,6 s, Rudergerät/Rad/Crosstrainer) zählt nach 60 s als Cardio.
    // Lange langsame Sätze (z. B. 20 Wdh Beinpresse à 3 s) bleiben Sätze; über 90 s am Stück greift maxDuration.
    static let cardioPeriod = 2.6
    static let minAccel = 0.04      // g, Mindestbewegung
    static let minRotation = 0.2    // rad/s
    static let minRhythm = 0.55
    static let maxWalk = 0.65
    static let maxFast = 0.5
    static let minPeriod = 1.2      // s
    static let maxPeriod = 7.0      // s
    static let walkPeriod = 1.6     // s, schnellerer Rhythmus ohne Drehung = Gehen
    static let walkTilt = 0.25

    private var buffer: [MotionSample] = []
    private var inSet = false
    private var run = 0
    private var runPeriod = 0.0
    private var runStart = 0.0
    private var tick = 0
    private var miss = 0
    private var start = 0.0
    private var lastGood = 0.0
    private var previous: DetectedSet?
    /// Rhythmisch ja/nein der letzten 60 Sekunden (für die Cardio-Erkennung)
    private var history: [Bool] = []
    /// Gerade Cardio: keine Sätze melden
    private(set) var cardio = false
    private var quiet = 0
    /// Wiederholungen im laufenden Satz (Phase 3, live auf der Uhr)
    private(set) var liveReps = 0
    /// +1, wenn die x-Achse der Uhr zur Hand zeigt (linkes Handgelenk, Krone rechts), sonst -1
    var xSign = 1.0

    /// Läuft gerade ein Satz (für die Anzeige „Satz läuft…“)?
    var isMoving: Bool { inSet }
    /// Beginn des laufenden Satzes
    var setStart: Double? { inSet ? start : nil }
    /// Messwerte des laufenden Satzes bis jetzt (für die Übungserkennung während des Satzes)
    var currentSegment: [MotionSample] { inSet ? buffer.filter { $0.t >= start } : [] }

    mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
        inSet = false
        run = 0; runPeriod = 0; runStart = 0; tick = 0; miss = 0
        start = 0; lastGood = 0
        previous = nil
        liveReps = 0
        history.removeAll(keepingCapacity: true)
        cardio = false
        quiet = 0
    }

    private mutating func toCardio() -> DetectedSet? {
        inSet = false; run = 0; miss = 0; liveReps = 0
        previous = nil
        cardio = true
        quiet = 0
        return nil
    }

    /// Ein Messwert rein, ein fertiger Satz raus (oder nil). `merged` = verlängert den letzten Satz.
    mutating func push(_ s: MotionSample) -> DetectedSet? {
        buffer.append(s)
        let cap = Int(Self.rate * (inSet ? Self.maxDuration + Self.window + 5 : Self.window + 2))
        // In Blöcken kürzen statt bei jedem Messwert (50 Mal pro Sekunde alles verschieben kostet Akku)
        if buffer.count > cap + Int(Self.rate) * 5 { buffer.removeFirst(buffer.count - cap) }
        tick += 1
        let winCount = Int(Self.rate * Self.window)
        guard tick >= Int(Self.rate), buffer.count >= winCount else { return nil }
        tick = 0

        let w = buffer.suffix(winCount)
        let a = Self.analyse(w)
        var accel = 0.0, rot = 0.0
        for x in w { accel += hypot3(x.ax, x.ay, x.az); rot += hypot3(x.rx, x.ry, x.rz) }
        accel /= Double(winCount); rot /= Double(winCount)
        let good = accel > Self.minAccel && rot > Self.minRotation && a.map { Self.rhythmic($0, slack: 0.4) } == true
        history.append(good)
        if history.count > 60 { history.removeFirst(history.count - 60) }
        if cardio {
            quiet = good ? 0 : quiet + 1
            if quiet < Self.cardioQuiet { return nil }
            cardio = false
            run = 0
        }

        if !inSet {
            guard good, let a = a else { run = 0; return nil }
            if run > 0 && abs(a.period - runPeriod) <= Self.periodTolerance * runPeriod { run += 1 } else { run = 1; runStart = w.first!.t }
            runPeriod = a.period
            if run >= Self.startRun { inSet = true; start = runStart; lastGood = s.t; miss = 0; updateLive() }
            return nil
        }
        if good { lastGood = s.t; miss = 0 } else { miss += 1 }
        if s.t - start > Self.maxDuration { return toCardio() }
        if s.t - start >= Self.cardioMin, let p = a?.period, p < Self.cardioPeriod, history.count >= 60,
           Double(history.filter { $0 }.count) >= Self.cardioFrac * 60 { return toCardio() }
        if miss >= Self.endMiss { return finish() }
        if good { updateLive() }
        return nil
    }

    /// Wiederholungen bis jetzt zählen (nie weniger als zuletzt, damit die Anzeige nicht springt)
    private mutating func updateLive() {
        let seg = buffer.filter { $0.t >= start }
        liveReps = max(liveReps, Self.countReps(seg[...]).reps)
    }

    private mutating func finish() -> DetectedSet? {
        let seg = buffer.filter { $0.t >= start && $0.t <= lastGood }
        var found = seg.isEmpty ? nil : Self.bestSet(seg)
        let segStart = start, cut = lastGood
        inSet = false; run = 0; miss = 0; liveReps = 0
        buffer.removeAll { $0.t <= cut - Self.window }
        if let f = found {
            let part = seg.filter { $0.t >= f.start && $0.t <= f.end }
            found?.features = ExerciseClassifier.features(part[...], xSign: xSign)
        }
        guard let set = found else { return nil }
        // Kurz unterbrochen, gleiches Tempo: gehört zum letzten Satz
        if let p = previous, segStart - p.end < Self.mergeGap, abs(set.period - p.period) <= Self.periodTolerance * p.period {
            var m = DetectedSet(start: p.start, end: set.end, reps: p.reps + set.reps, period: set.period, rhythm: set.rhythm, merged: true)
            m.features = set.features
            previous = m
            return m
        }
        previous = set
        return set
    }

    // MARK: Auswertung

    struct Analysis {
        let period: Double, rhythm: Double, walk: Double, fast: Double, reps: Int, duration: Double, tilt: Double
    }

    /// Ganzer Abschnitt ein Satz? Sonst vorne oder hinten abschneiden (in 2-s-Schritten).
    static func bestSet(_ seg: [MotionSample]) -> DetectedSet? {
        func make(_ part: ArraySlice<MotionSample>) -> DetectedSet? {
            guard let first = part.first, let last = part.last, let a = analyse(part), isSet(a) else { return nil }
            let counted = countReps(part).reps
            return DetectedSet(start: first.t, end: last.t, reps: counted > 0 ? counted : a.reps, period: a.period, rhythm: a.rhythm)
        }
        if let s = make(seg[...]) { return s }
        let step = Int(rate * 2), minCount = Int(rate * minDuration)
        var n = seg.count - step
        while n >= minCount { if let s = make(seg[0..<n]) { return s }; n -= step }
        var k = step
        while seg.count - k >= minCount { if let s = make(seg[k...]) { return s }; k += step }
        return nil
    }

    static func isSet(_ a: Analysis) -> Bool {
        a.duration >= minDuration && a.reps >= minReps && rhythmic(a, slack: 0.35)
    }

    /// Gleichmäßiger Rhythmus, kein Gehen, und die gezählten Gipfel passen zur Dauer
    static func rhythmic(_ a: Analysis, slack: Double) -> Bool {
        guard a.rhythm >= minRhythm, a.period >= minPeriod, a.walk < maxWalk, a.fast < maxFast else { return false }
        if a.period < walkPeriod && a.tilt < walkTilt { return false }
        let expected = a.duration / a.period
        return Double(a.reps) >= expected * (1 - slack) && Double(a.reps) <= expected * (1 + slack) + 1
    }

    static func analyse(_ seg: ArraySlice<MotionSample>) -> Analysis? {
        let hz = rate / Double(downsample)
        var ch = Array(repeating: [Double](), count: 7)
        var i = seg.startIndex
        while i + downsample <= seg.endIndex {
            var sums = Array(repeating: 0.0, count: 7)
            for s in seg[i..<(i + downsample)] {
                sums[0] += s.gx; sums[1] += s.gy; sums[2] += s.gz
                sums[3] += s.ax; sums[4] += s.ay; sums[5] += s.az
                sums[6] += hypot3(s.ax, s.ay, s.az)
            }
            for j in 0..<7 { ch[j].append(sums[j] / Double(downsample)) }
            i += downsample
        }
        let n = ch[0].count
        guard Double(n) >= hz * 3 else { return nil }

        // Kanal mit der größten Schwankung: erst die Lage (Schwerkraft), sonst die Beschleunigung
        var best = 0, bestSD = 0.0
        for j in 0..<3 { let s = sd(ch[j]); if s > bestSD { bestSD = s; best = j } }
        let tilt = bestSD
        if bestSD < 0.08 {
            bestSD = 0
            for j in 3..<6 { let s = sd(ch[j]); if s > bestSD { bestSD = s; best = j } }
        }
        let raw = ch[best]
        let x = raw.indices.map { k in (raw[max(0, k - 1)] + raw[k] + raw[min(raw.count - 1, k + 1)]) / 3 }

        // Rhythmus: stärkste Selbstähnlichkeit bei 1,2 bis 7 s Abstand
        let lo = Int((minPeriod * hz).rounded()), hi = min(Int((maxPeriod * hz).rounded()), n / 2)
        var period = 0, rhythm = 0.0
        if lo <= hi { for lag in lo...hi { let v = autocorr(x, lag); if v > rhythm { rhythm = v; period = lag } } }
        // Gehen: Schritt-Stöße alle 0,4 bis 0,7 s
        var walk = 0.0
        for lag in 4...7 { walk = max(walk, autocorr(ch[6], lag)) }
        // Zu schneller Rhythmus (unter 1,2 s)
        var fast = 0.0
        if lo > 6 { for lag in 6..<lo { fast = max(fast, autocorr(x, lag)) } }

        // Wiederholungen: Gipfel im Abstand von mindestens 0,6 Perioden
        var reps = 0
        if period > 0 {
            let m = mean(x), s = sd(x), w = max(1, Int((Double(period) * 0.35).rounded()))
            var last = -1_000_000
            for k in 0..<n where x[k] - m >= 0.3 * s {
                var peak = true
                for j in max(0, k - w)...min(n - 1, k + w) where x[j] > x[k] { peak = false; break }
                if peak && Double(k - last) >= Double(period) * 0.6 { reps += 1; last = k }
            }
        }
        return Analysis(period: Double(period) / hz, rhythm: rhythm, walk: walk, fast: fast, reps: reps,
                        duration: Double(n) / hz, tilt: tilt)
    }

    // MARK: Wiederholungen zählen (Phase 3)
    // Hauptrichtung der Bewegung (Lage der Uhr; bei wenig Drehung zusätzlich die Beschleunigung) per
    // Hauptkomponente, Takt per Autokorrelation, dann jede volle Schwingung zählen (mit Hysterese).
    // Auf Microsoft RecoFit: bei sauber abgegrenzten Sätzen 86 % auf ±1 Wiederholung genau.
    static let rcMinTilt = 0.05
    static let rcMinPeriod = 1.0     // s
    static let rcMaxPeriod = 8.0     // s
    static let rcSmooth = 0.4        // Glättung in Perioden
    static let rcHighpass = 1.3      // Grundlinie in Perioden
    static let rcHysteresis = 0.3    // Schwelle in Standardabweichungen

    static func countReps(_ seg: ArraySlice<MotionSample>) -> (reps: Int, period: Double) {
        guard let x = repSignal(seg) else { return (0, 0) }
        let hz = rate / Double(downsample)
        let lo = Int((rcMinPeriod * hz).rounded()), hi = min(Int((rcMaxPeriod * hz).rounded()), x.count / 2)
        guard lo <= hi else { return (0, 0) }
        var lag = 0, best = -2.0
        for l in lo...hi { let v = autocorr(x, l); if v > best { best = v; lag = l } }
        guard lag > 0 else { return (0, 0) }
        var y = smooth(x, max(1, Int(Double(lag) * rcSmooth)))
        if Double(y.count) > Double(lag) * 2 {
            let base = smooth(y, max(3, Int(Double(lag) * rcHighpass)))
            for i in y.indices { y[i] -= base[i] }
        } else {
            let m = mean(y); for i in y.indices { y[i] -= m }
        }
        let th = rcHysteresis * sd(y)
        var state = 0, count = 0
        for v in y {
            if state <= 0 && v > th { state = 1; count += 1 } else if state >= 0 && v < -th { state = -1 }
        }
        return (count, Double(lag) / hz)
    }

    /// 10-Hz-Signal entlang der Hauptrichtung der Bewegung
    static func repSignal(_ seg: ArraySlice<MotionSample>) -> [Double]? {
        var cols = Array(repeating: [Double](), count: 6)
        var i = seg.startIndex
        while i + downsample <= seg.endIndex {
            var sums = Array(repeating: 0.0, count: 6)
            for s in seg[i..<(i + downsample)] {
                sums[0] += s.gx; sums[1] += s.gy; sums[2] += s.gz
                sums[3] += s.ax; sums[4] += s.ay; sums[5] += s.az
            }
            for j in 0..<6 { cols[j].append(sums[j] / Double(downsample)) }
            i += downsample
        }
        guard cols[0].count >= 20 else { return nil }
        let tilt = (sd(cols[0]) * sd(cols[0]) + sd(cols[1]) * sd(cols[1]) + sd(cols[2]) * sd(cols[2])).squareRoot()
        let use = tilt >= rcMinTilt ? Array(cols[0..<3]) : Array(cols[0..<3]) + cols[3..<6].map { smooth($0, 3) }
        return smooth(mainAxis(use), 3)
    }

    /// Projektion auf die erste Hauptkomponente (Potenzmethode)
    static func mainAxis(_ cols: [[Double]]) -> [Double] {
        let d = cols.count, n = cols[0].count
        let m = cols.map { mean($0) }
        var c = Array(repeating: Array(repeating: 0.0, count: d), count: d)
        for i in 0..<n { for a in 0..<d { for b in a..<d { c[a][b] += (cols[a][i] - m[a]) * (cols[b][i] - m[b]) } } }
        for a in 0..<d { for b in 0..<a { c[a][b] = c[b][a] } }
        var v = Array(repeating: 1 / Double(d).squareRoot(), count: d)
        for _ in 0..<50 {
            let w = (0..<d).map { r in (0..<d).reduce(0.0) { $0 + c[r][$1] * v[$1] } }
            var l = (w.reduce(0) { $0 + $1 * $1 }).squareRoot()
            if l == 0 { l = 1 }
            v = w.map { $0 / l }
        }
        return (0..<n).map { i in (0..<d).reduce(0.0) { $0 + (cols[$1][i] - m[$1]) * v[$1] } }
    }

    /// Gleitender Mittelwert über w Werte, an den Rändern mit dem Randwert aufgefüllt (wie im JS-Test)
    static func smooth(_ x: [Double], _ w: Int) -> [Double] {
        guard w >= 2, !x.isEmpty else { return x }
        let h = w / 2, n = x.count
        return (0..<n).map { i in
            var s = 0.0
            for k in (i - h)..<(i - h + w) { s += x[min(n - 1, max(0, k))] }
            return s / Double(w)
        }
    }

    // MARK: Hilfen

    static func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }

    static func sd(_ a: [Double]) -> Double {
        let m = mean(a)
        return (a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(max(1, a.count))).squareRoot()
    }

    static func autocorr(_ x: [Double], _ lag: Int) -> Double {
        let m = mean(x)
        var num = 0.0, den = 0.0
        for i in 0..<x.count {
            let d = x[i] - m
            den += d * d
            if i + lag < x.count { num += d * (x[i + lag] - m) }
        }
        return den > 0 ? num / den : 0
    }
}

private func hypot3(_ a: Double, _ b: Double, _ c: Double) -> Double { (a * a + b * b + c * c).squareRoot() }
