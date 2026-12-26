import Foundation

// MARK: - Fitnessalter rechnen (nur Foundation, Test: bash tests/swift/fitnessalter.sh, Quellen: docs/wissen/fitnessalter.md)
// Prinzip „effektives Alter“ (Spiegelhalter 2016): Das Sterberisiko steigt je Lebensjahr um rund 10 %.
// Ein Hazard Ratio aus einer Studie wird damit zu Jahren: 10 · ln(HR). Alle Jahre zusammen kommen aufs echte Alter.
// Null ist immer der Durchschnitt der Studie, nicht ein Ideal. Ruhepuls zählt nur in der VO2max, sonst wäre er doppelt drin.

enum FitAgeMath {
    static func years(_ hr: Double) -> Double { 10 * log(hr) }

    // Gerade Linie zwischen Stützpunkten, außerhalb der letzte bekannte Wert (nie über die Studie hinaus rechnen)
    static func line(_ x: Double, _ p: [(Double, Double)]) -> Double {
        guard let a = p.first, let z = p.last else { return 0 }
        if x <= a.0 { return a.1 }
        for i in 1..<p.count where x <= p[i].0 {
            let f = (x - p[i - 1].0) / (p[i].0 - p[i - 1].0)
            return p[i - 1].1 + f * (p[i].1 - p[i - 1].1)
        }
        return z.1
    }

    // MARK: Fitness (VO2max in ml/kg/min)

    static let watchError = 5.6             // Apple Watch, Validierung von Apple
    static let formulaError = 1.45 * 3.5    // Jurca et al. 2005; 1 MET = 3,5 ml/kg/min

    // Laborwerte im Durchschnitt, Mitte der Jahrzehnte 25 bis 75 (FRIEND-Register, Kaminsky et al. 2015)
    static func norm(_ age: Double, female: Bool) -> Double {
        let m: [Double] = female ? [37.6, 30.9, 27.9, 24.2, 20.7, 18.3] : [47.6, 43.0, 38.8, 33.8, 29.4, 25.8]
        return line(age, m.enumerated().map { (25 + 10 * Double($0.offset), $0.element) })
    }

    // Bewegung nach Jurca: Ausdauer pro Woche. Stufe 1 = regelmäßig aktiv, aber kaum Ausdauer (auch Krafttraining).
    static func level(aerobicMinutes: Double, active: Bool) -> Int {
        if aerobicMinutes > 180 { return 4 }
        if aerobicMinutes >= 60 { return 3 }
        if aerobicMinutes >= 20 { return 2 }
        return active ? 1 : 0
    }

    // VO2max ohne Belastungstest, gültig von 20 bis 70 Jahren (Jurca et al. 2005, NASA-Modell)
    static func formula(age: Double, female: Bool, bmi: Double, rhr: Double, level: Int) -> Double? {
        guard (20...70).contains(age) else { return nil }
        let points: [Double] = [0, 0.32, 1.06, 1.76, 3.03]
        var met: Double = 18.07 - 0.10 * age - 0.17 * bmi - 0.03 * rhr
        met += female ? 0 : 2.77
        met += points[min(4, max(0, level))]
        return met * 3.5
    }

    // Uhr und Formel nach ihrer Genauigkeit gewichtet (1/Fehler²)
    static func combine(watch: Double?, formula: Double?) -> Double? {
        var sum = 0.0, weight = 0.0
        if let w = watch { let g = 1 / (watchError * watchError); sum += w * g; weight += g }
        if let f = formula { let g = 1 / (formulaError * formulaError); sum += f * g; weight += g }
        return weight > 0 ? sum / weight : nil
    }

    // Je MET mehr 13 % weniger Risiko (Kodama et al. 2009), verglichen mit dem Durchschnitt im gleichen Alter
    static func vo2Years(_ vo2: Double, age: Double, female: Bool) -> Double {
        (vo2 - norm(age, female: female)) / 3.5 * years(0.87)
    }

    // MARK: Bewegung

    // Schritte am Tag (Paluch et al. 2022, 15 Kohorten). Null liegt zwischen den beiden mittleren Vierteln.
    static let usualSteps = 6822.0
    static func stepYears(_ steps: Double) -> Double {
        let p: [(Double, Double)] = [(3553, 1), (5801, 0.60), (7842, 0.55), (10901, 0.47)].map { ($0.0, years($0.1)) }
        return line(steps, p) - line(usualSteps, p)
    }

    // Krafttraining je Woche: ab 40 Minuten 15 % weniger Risiko (Momma et al. 2022), mehr bringt keinen belegten Zusatz
    static func strengthYears(_ minutes: Double) -> Double { line(minutes, [(0, 0), (40, years(0.85))]) }

    // MARK: Schlaf

    // Unter 7 Stunden je Stunde 6 % mehr Risiko (Yin et al. 2017). Langer Schlaf ist oft Folge von Krankheit und zählt nicht.
    static func sleepYears(_ hours: Double) -> Double { max(0, 7 - hours) * years(1.06) }

    // Schlafregelmäßigkeit 0…100 (Windred et al. 2024, um die Schlafdauer bereinigt). Null ist das mittlere Fünftel.
    static let usualRegularity = 81.0
    static func regularityYears(_ sri: Double) -> Double {
        let p: [(Double, Double)] = [(67, 1), (75, 0.83), (81, 0.78), (85, 0.75), (90, 0.74)].map { ($0.0, years($0.1 / 0.78)) }
        return line(sri, p)
    }

    // Sleep Regularity Index: Wie oft ist man zur gleichen Uhrzeit an zwei Tagen im gleichen Zustand (wach oder Schlaf)?
    // days: fortlaufende Tagesnummer → Schlafabschnitte in Minuten ab 12 Uhr des Vortags. Ab 5 Paaren aufeinanderfolgender Tage.
    static func regularity(_ days: [Int: [ClosedRange<Double>]]) -> Double? {
        func grid(_ s: [ClosedRange<Double>]) -> [Bool] {
            (0..<288).map { i in let t = Double(i) * 5 + 2.5; return s.contains { $0.contains(t) } }
        }
        let g = days.mapValues(grid)
        var same = 0, all = 0
        for (d, a) in g {
            guard let b = g[d + 1] else { continue }
            all += a.count
            for i in 0..<a.count where a[i] == b[i] { same += 1 }
        }
        guard all >= 5 * 288 else { return nil }
        return 200 * Double(same) / Double(all) - 100
    }

    static func age(_ real: Int, years: [Double]) -> Int { max(18, Int((Double(real) + years.reduce(0, +)).rounded())) }
}
