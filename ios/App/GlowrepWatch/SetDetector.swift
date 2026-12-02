import Foundation

// Erkennt Sätze aus den Bewegungsdaten der Uhr (Phase 2).
// Reine Rechnung ohne Apple-Frameworks: dieselbe Logik steckt zum Testen in
// ios/App/GlowrepWatch/tests/set-detector.js (künstliche Curls, Drücken, Gehen, Herumhantieren).
//
// Idee: Ein Satz ist eine Phase mit Bewegung, die sich gleichmäßig wiederholt
// (eine Wiederholung dauert 1,2 bis 7 Sekunden). Gehen (Armschwung ~1,1 s, Schritte ~0,55 s)
// und einzelne Handgriffe (Trinken, Handtuch) zählen nicht. Endet die Bewegung und ist
// 2,5 Sekunden Ruhe, wird der Abschnitt ausgewertet.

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
    var duration: Double { end - start }
}

struct SetDetector {
    // Gleiche Werte wie im JS-Test
    static let rate = 50.0          // Hz
    static let onLevel = 0.07       // Bewegung beginnt
    static let offLevel = 0.035     // Bewegung vorbei
    static let quiet = 2.5          // s Ruhe bis zur Auswertung
    static let minDuration = 6.0    // s
    static let minReps = 4
    static let maxDuration = 150.0  // s, länger ist kein Satz (z. B. Laufen)
    static let downsample = 5       // 50 Hz -> 10 Hz für die Auswertung
    static let minRhythm = 0.55
    static let maxWalk = 0.5
    static let maxFast = 0.5
    static let minPeriod = 1.2      // s
    static let maxPeriod = 7.0      // s

    private(set) var moving = false
    private var buffer: [MotionSample] = []
    private var energy = 0.0
    private var quietSince: Double?
    private var start = 0.0
    private var lastActive = 0.0

    /// Bewegt sich gerade etwas (für die Anzeige „Satz läuft…“)?
    var isMoving: Bool { moving }

    mutating func reset() {
        moving = false
        buffer.removeAll(keepingCapacity: true)
        energy = 0
        quietSince = nil
        start = 0
        lastActive = 0
    }

    /// Ein Messwert rein, ein fertiger Satz raus (oder nil)
    mutating func push(_ s: MotionSample) -> DetectedSet? {
        let e = hypot3(s.ax, s.ay, s.az) + 0.1 * hypot3(s.rx, s.ry, s.rz)
        energy += (e - energy) / (Self.rate * 0.75)
        buffer.append(s)
        let cap = Int(Self.rate * (Self.maxDuration + 5))
        if buffer.count > cap { buffer.removeFirst(buffer.count - cap) }

        if !moving {
            let keep = Int(Self.rate * 10)
            if buffer.count > keep { buffer.removeFirst(buffer.count - keep) }
            if energy > Self.onLevel {
                moving = true
                start = s.t - 1.0
                lastActive = s.t
                quietSince = nil
            }
            return nil
        }

        if energy > Self.offLevel { lastActive = s.t; quietSince = nil } else if quietSince == nil { quietSince = s.t }
        if s.t - start > Self.maxDuration { reset(); return nil }
        guard let q = quietSince, s.t - q >= Self.quiet else { return nil }

        let seg = buffer.filter { $0.t >= start && $0.t <= lastActive }
        let found = Self.bestSet(seg)
        let tail = Array(buffer.suffix(Int(Self.rate * 2)))
        reset()
        buffer = tail
        return found
    }

    // MARK: Auswertung

    struct Analysis {
        let period: Double, rhythm: Double, walk: Double, fast: Double, reps: Int, duration: Double
    }

    /// Ganzer Abschnitt ein Satz? Sonst Gehen davor oder danach abschneiden (in 2-s-Schritten).
    static func bestSet(_ seg: [MotionSample]) -> DetectedSet? {
        func make(_ part: ArraySlice<MotionSample>) -> DetectedSet? {
            guard let first = part.first, let last = part.last, let a = analyse(part), isSet(a) else { return nil }
            return DetectedSet(start: first.t, end: last.t, reps: a.reps, period: a.period, rhythm: a.rhythm)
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
        guard a.rhythm >= minRhythm, a.period >= minPeriod, a.walk < maxWalk, a.fast < maxFast,
              a.duration >= minDuration, a.reps >= minReps else { return false }
        // Die gezählten Gipfel müssen zur Dauer passen
        let expected = a.duration / a.period
        return Double(a.reps) >= expected * 0.65 && Double(a.reps) <= expected * 1.35 + 1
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
        // Zu schneller Rhythmus (unter 1,2 s, z. B. Armschwung)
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
        return Analysis(period: Double(period) / hz, rhythm: rhythm, walk: walk, fast: fast, reps: reps, duration: Double(n) / hz)
    }

    // MARK: Hilfen

    private static func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }

    private static func sd(_ a: [Double]) -> Double {
        let m = mean(a)
        return (a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(max(1, a.count))).squareRoot()
    }

    private static func autocorr(_ x: [Double], _ lag: Int) -> Double {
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
