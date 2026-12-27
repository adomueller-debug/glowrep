import Foundation

// MARK: - Rechnen und Benennen für Sporteinheiten (ohne HealthKit und SwiftUI, damit es sich einzeln testen lässt)
// Fehlt ein Wert, bleibt er weg. Nichts wird geschätzt.

struct SportPoint {
    let t: Date
    let lat: Double
    let lon: Double
    let alt: Double?
    var speed: Double?     // m/s vom GPS, nil wenn unbekannt
    var dist = 0.0         // Meter seit dem Start
}

// Ein Kilometer (Lauf, Rad …) oder eine Abfahrt (Ski)
struct SportSplit: Identifiable, Equatable {
    let index: Int
    let start: Date
    let end: Date
    var seconds: Double
    var meters: Double?
    var down: Double?
    var topSpeed: Double?   // m/s
    var id: Int { index }
}

struct SportFact: Identifiable, Equatable {
    let value: String
    let unit: String
    let label: String
    var id: String { label }
    var text: String { unit.isEmpty ? value : value + (unit.hasPrefix("/") ? " " : "\u{00A0}") + unit.replacingOccurrences(of: "/", with: "/\u{2060}") }   // „S/min“ nie am Schrägstrich trennen
}

enum SportMath {
    // MARK: Zahlen

    static func num(_ v: Double, _ digits: Int = 0) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? String(Int(v))
    }

    static func km(_ m: Double) -> String { num(m / 1000, 1) }

    // Tempo „5:54“ (Minuten:Sekunden) für eine Strecke von `per` Metern
    static func pace(seconds: Double, meters: Double, per: Double = 1000) -> String? {
        guard meters > 0, seconds > 0 else { return nil }
        let s = Int((seconds / meters * per).rounded())
        guard s < 3600 else { return nil }
        return clock(s)
    }

    static func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    // „42“ min oder „1:05“ h
    static func time(_ minutes: Double) -> (String, String) {
        let m = Int(minutes.rounded())
        return m < 60 ? ("\(m)", "min") : (String(format: "%d:%02d", m / 60, m % 60), "h")
    }

    // MARK: Hauptwerte: höchstens 3, was fehlt, ersetzen Zeit, Puls und Kalorien

    static func facts(sport: String, minutes: Double, meters: Double?, kcal: Double?, avgHR: Double?, down: Double?, runs: Int) -> [SportFact] {
        let m = meters.flatMap { $0 >= 50 ? $0 : nil }
        let t = time(minutes)
        let zeit = SportFact(value: t.0, unit: t.1, label: "Zeit")
        var out: [SportFact] = []
        func strecke(_ label: String = "Strecke") {
            guard let m else { return }
            out.append(m < 1000 || sport == "schwimmen" ? SportFact(value: num(m), unit: "m", label: label) : SportFact(value: km(m), unit: "km", label: label))
        }
        switch sport {
        case "joggen", "spazieren", "wandern":
            strecke(); out.append(zeit)
            if let m, let p = pace(seconds: minutes * 60, meters: m) { out.append(SportFact(value: p, unit: "/km", label: "Tempo")) }
        case "rad", "rudern":
            strecke(); out.append(zeit)
            if let m, minutes > 0 { out.append(SportFact(value: num(m / 1000 / (minutes / 60), 1), unit: "km/h", label: "Im Schnitt")) }
        case "schwimmen":
            strecke(); out.append(zeit)
            if let m, let p = pace(seconds: minutes * 60, meters: m, per: 100) { out.append(SportFact(value: p, unit: "/100 m", label: "Tempo")) }
        case "ski":
            strecke(runs > 0 ? "Abfahrt" : "Strecke")
            if let d = down, d >= 1 { out.append(SportFact(value: num(d), unit: "m", label: "bergab")) }
            if runs > 1 { out.append(SportFact(value: "\(runs)", unit: "", label: "Abfahrten")) }
        default: break
        }
        if !out.contains(zeit) { out.append(zeit) }
        if let h = avgHR, h > 0 { out.append(SportFact(value: num(h), unit: "S/min", label: "Puls im Schnitt")) }
        if let k = kcal, k >= 1 { out.append(SportFact(value: num(k), unit: "kcal", label: "Aktiv")) }
        return Array(out.prefix(3))
    }

    // MARK: Route

    static func meters(_ a: SportPoint, _ b: SportPoint) -> Double {
        let r = Double.pi / 180, dLat = (b.lat - a.lat) * r, dLon = (b.lon - a.lon) * r
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * r) * cos(b.lat * r) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }

    // Strecke aufsummieren. Weicht sie wenig vom Wert aus Apple Health ab, zählt dessen Strecke (die Uhr glättet besser).
    static func measured(_ raw: [SportPoint], total: Double?) -> [SportPoint] {
        var out: [SportPoint] = []
        for var p in raw.sorted(by: { $0.t < $1.t }) {
            if let l = out.last {
                guard p.t > l.t else { continue }
                p.dist = l.dist + meters(l, p)
            } else { p.dist = 0 }
            out.append(p)
        }
        if let total, let sum = out.last?.dist, sum > 0, total > 0, abs(total / sum - 1) <= 0.1 {
            for i in out.indices { out[i].dist *= total / sum }
        }
        return out
    }

    static func thin<T>(_ a: [T], _ limit: Int) -> [T] {
        guard a.count > limit, limit > 1 else { return a }
        return (0..<limit).map { a[$0 * (a.count - 1) / (limit - 1)] }
    }

    // Volle Kilometer. Pausen (über 20 s fast ohne Bewegung) zählen nicht zur Zeit.
    static func kilometers(_ p: [SportPoint]) -> [SportSplit] {
        guard p.count > 1 else { return [] }
        var out: [SportSplit] = [], start = p[0].t, secs = 0.0, next = 1000.0
        for i in 1..<p.count {
            let a = p[i - 1], b = p[i], d = b.dist - a.dist, dt = b.t.timeIntervalSince(a.t)
            let paused = dt > 20 && d / dt < 0.5
            if paused && d < 1 { continue }
            var from = 0.0
            while d > 0, b.dist >= next {
                let f = (next - a.dist) / d
                if !paused { secs += dt * (f - from) }
                let end = a.t.addingTimeInterval(dt * f)
                out.append(SportSplit(index: out.count + 1, start: start, end: end, seconds: secs, meters: 1000))
                start = end; secs = 0; from = f; next += 1000
            }
            if !paused { secs += dt * (1 - from) }
        }
        return out
    }

    // Höhe über etwa 20 Sekunden geglättet
    static func smooth(_ p: [SportPoint]) -> [(t: Date, alt: Double)] {
        let a = p.compactMap { q in q.alt.map { (t: q.t, alt: $0) } }
        var out: [(t: Date, alt: Double)] = [], lo = 0, hi = 0, sum = 0.0
        for x in a {
            while hi < a.count, a[hi].t.timeIntervalSince(x.t) <= 10 { sum += a[hi].alt; hi += 1 }
            while x.t.timeIntervalSince(a[lo].t) > 10 { sum -= a[lo].alt; lo += 1 }
            out.append((x.t, sum / Double(hi - lo)))
        }
        return out
    }

    // Abfahrten: vom höchsten zum tiefsten Punkt, bis es wieder 30 m bergauf geht (Lift). Unter 40 m Gefälle zählt nicht.
    static func descents(_ p: [SportPoint], rise: Double = 30, minDrop: Double = 40) -> [SportSplit] {
        let a = smooth(p)
        guard a.count > 2 else { return [] }
        var out: [SportSplit] = [], top = 0, low = 0, falling = false, peak = a[0].alt
        func close() {
            let drop = a[top].alt - a[low].alt
            guard falling, drop >= minDrop else { return }
            let s = a[top].t, e = a[low].t, part = p.filter { $0.t >= s && $0.t <= e }
            // Höchsttempo über drei Punkte gemittelt: ein einzelner GPS-Sprung zählt nicht
            let v = part.compactMap(\.speed)
            let best = v.count < 3 ? v.max() : (1..<(v.count - 1)).map { (v[$0 - 1] + v[$0] + v[$0 + 1]) / 3 }.max()
            out.append(SportSplit(index: out.count + 1, start: s, end: e, seconds: e.timeIntervalSince(s),
                                  meters: part.count > 1 ? part.last!.dist - part.first!.dist : nil, down: drop, topSpeed: best))
        }
        for i in 1..<a.count {
            if !falling {
                // oben: der letzte Punkt nahe der größten Höhe, damit Stehen am Lift nicht zur Abfahrt zählt
                peak = max(peak, a[i].alt)
                if a[i].alt >= peak - 2 { top = i }
                if peak - a[i].alt >= 15 { falling = true; low = i }
            } else {
                if a[i].alt < a[low].alt { low = i }
                if a[i].alt - a[low].alt >= rise { close(); falling = false; top = i; peak = a[i].alt }
            }
        }
        close()
        return out
    }

    // MARK: Vergleich mit den letzten Einheiten derselben Sportart

    // Bei Fußball, Padel oder Yoga sagt die Strecke nichts, dort zählt die Zeit
    static func byDistance(_ sport: String) -> Bool {
        ["rad", "joggen", "schwimmen", "ski", "langlauf", "wandern", "rudern", "spazieren"].contains(sport)
    }

    static func compare(meters: Double?, minutes: Double, before: [(meters: Double?, minutes: Double)], many: String) -> String? {
        let last = Array(before.prefix(4))
        guard last.count >= 2 else { return nil }
        let words = ["", "", "zwei", "drei", "vier"], who = "deine letzten \(words[last.count]) \(many) im Schnitt"
        let ms = last.compactMap(\.meters)
        if let m = meters, m >= 100, ms.count == last.count {
            let avg = ms.reduce(0, +) / Double(ms.count), d = m - avg
            if abs(d) < max(100, avg * 0.03) { return "Etwa so weit wie \(who)." }
            let v = abs(d) < 1000 ? num((abs(d) / 10).rounded() * 10) + "\u{00A0}m" : km(abs(d)) + "\u{00A0}km"
            return "\(v) \(d > 0 ? "weiter" : "kürzer") als \(who)."
        }
        let avg = last.map(\.minutes).reduce(0, +) / Double(last.count), d = minutes - avg
        if abs(d) < max(2, avg * 0.05) { return "Etwa so lang wie \(who)." }
        let t = time(abs(d))
        return "\(t.0)\u{00A0}\(t.1) \(d > 0 ? "länger" : "kürzer") als \(who)."
    }

    // MARK: Namen

    // Einzahl und Mehrzahl zu den Namen aus GlowrepCoach.workoutName
    static func noun(_ name: String) -> (one: String, many: String) {
        switch name {
        case "Laufen": return ("Lauf", "Läufe")
        case "Gehen": return ("Spaziergang", "Spaziergänge")
        case "Wandern": return ("Wanderung", "Wanderungen")
        case "Rad": return ("Radfahrt", "Radfahrten")
        case "Ski fahren": return ("Ski fahren", "Skitage")
        case "Snowboard": return ("Snowboard", "Snowboard-Tage")
        case "Kraft": return ("Krafttraining", "Krafttrainings")
        case "Training": return ("Training", "Trainings")
        default: return (name, "Einheiten \(name)")
        }
    }

    static func count(_ n: Int, _ name: String) -> String {
        let w = noun(name)
        if w.many.hasPrefix("Einheiten") { return "\(n)-mal \(name)" }
        return n == 1 ? "1 " + (name == "Ski fahren" ? "Skitag" : name == "Snowboard" ? "Snowboard-Tag" : w.one) : "\(n) \(w.many)"
    }
}
