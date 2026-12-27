import Foundation

// MARK: - Bewegungscheck: Rechnen (Jonas 2026-12-25, Entwürfe E15 und E16)
// Nur Foundation, deshalb einzeln testbar: tests/swift/technik.sh. Punkte in Bildhöhen, x nach rechts, y nach oben, nicht gespiegelt.
// Gemessen wird nur, was eine Kamera von einer Seite wirklich sieht. Ob der Rücken rund ist, gehört nicht dazu.

enum TechJoint: String, CaseIterable, Codable { case lSho, rSho, lElb, rElb, lWri, rWri, lHip, rHip, lKnee, rKnee, lAnk, rAnk }

struct TechPoint: Codable, Equatable { var x: Double, y: Double }

struct TechPose: Codable, Equatable {
    var p: [TechJoint: TechPoint] = [:]
    func mid(_ a: TechJoint, _ b: TechJoint) -> TechPoint? {
        guard let u = p[a], let v = p[b] else { return p[a] ?? p[b] }
        return TechPoint(x: (u.x + v.x) / 2, y: (u.y + v.y) / 2)
    }
}

enum TechGrade: Int, Codable { case good = 2, almost = 1, train = 0
    var word: String { self == .good ? "Gut" : self == .almost ? "Fast gut" : "Üben" }
}

struct TechItem: Codable, Equatable, Identifiable {
    var id: String        // depth, kneeL, kneeR, lean, trunk, bend, back, arms, elbow
    var name: String
    var text: String
    var grade: TechGrade
}

enum TechMove: String, CaseIterable, Identifiable, Codable {
    case squat, hinge, reach
    var id: String { rawValue }
    var title: String { self == .squat ? "Kniebeuge" : self == .hinge ? "Hüfte beugen" : "Arme über Kopf" }
    var side: Bool { self != .squat }     // seitlich zur Kamera stehen
    // Was im Bild sein muss, bevor es losgeht
    func sees(_ q: TechPose) -> Bool {
        func l(_ j: [TechJoint]) -> Bool { j.allSatisfy { q.p[$0] != nil } }
        switch self {
        case .squat: return l([.lSho, .rSho, .lHip, .rHip, .lKnee, .rKnee, .lAnk, .rAnk])
        case .hinge: return l([.lSho, .lHip, .lKnee, .lAnk]) || l([.rSho, .rHip, .rKnee, .rAnk])
        case .reach: return l([.lSho, .lHip, .lElb, .lWri]) || l([.rSho, .rHip, .rElb, .rWri])
        }
    }
    // Was gerade nicht zu sehen ist, als Satz. nil: alles da
    func missing(_ q: TechPose) -> String? {
        if sees(q) { return nil }
        if q.p.count < 4 { return "Ich sehe dich noch nicht ganz." }
        func has(_ a: TechJoint, _ b: TechJoint) -> Bool { self == .squat ? q.p[a] != nil && q.p[b] != nil : q.p[a] != nil || q.p[b] != nil }
        if self != .reach {
            if !has(.lAnk, .rAnk) { return "Deine Füße fehlen im Bild." }
            if !has(.lKnee, .rKnee) { return "Deine Knie fehlen im Bild." }
        }
        if !has(.lSho, .rSho) { return "Deine Schultern fehlen im Bild." }
        if self == .reach, !has(.lWri, .rWri) { return "Deine Hände fehlen im Bild." }
        return side ? "Stell dich ganz seitlich hin." : "Stell dich gerade von vorn hin."
    }
}

// Ein einzelnes Fehlbild der Erkennung (Punkt springt oder fehlt) darf nichts auslösen: Mitte aus den letzten fünf Bildern
struct TechSmooth {
    private var last: [TechPose] = []
    mutating func add(_ q: TechPose) -> TechPose {
        last.append(q)
        if last.count > 5 { last.removeFirst() }
        var out = TechPose()
        for j in TechJoint.allCases {
            let v: [TechPoint] = last.compactMap { $0.p[j] }
            guard v.count * 2 > last.count else { continue }
            out.p[j] = TechPoint(x: TechMath.median(v.map(\.x)), y: TechMath.median(v.map(\.y)))
        }
        return out
    }
}

enum TechMath {
    static func dist(_ a: TechPoint, _ b: TechPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    // Winkel bei b in Grad
    static func angle(_ a: TechPoint, _ b: TechPoint, _ c: TechPoint) -> Double {
        let u = (a.x - b.x, a.y - b.y), v = (c.x - b.x, c.y - b.y)
        let n: Double = hypot(u.0, u.1) * hypot(v.0, v.1)
        guard n > 1e-9 else { return 180 }
        return acos(max(-1, min(1, (u.0 * v.0 + u.1 * v.1) / n))) * 180 / .pi
    }
    // Neigung der Linie von unten nach oben gegen die Senkrechte in Grad
    static func tilt(_ low: TechPoint, _ high: TechPoint) -> Double { abs(atan2(high.x - low.x, high.y - low.y)) * 180 / .pi }
    static func median(_ v: [Double]) -> Double {
        let s = v.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

enum TechEvent: Equatable { case none, ready, rep }

// Wartet, bis man ruhig steht, zählt dann Wiederholungen und merkt sich je Wiederholung den Umkehrpunkt
struct TechCounter {
    let move: TechMove
    static let goal = 3
    static let still = 0.8                       // so lange ruhig stehen, bevor es losgeht (Sekunden)
    static let shortest = 0.4                    // schneller bewegt sich niemand, das ist ein Fehlbild
    static let gap = 1.0                         // so lange nicht im Bild: angefangene Wiederholung verfällt
    private(set) var reps: [TechPose] = []       // Haltung am Umkehrpunkt
    private(set) var ready = false
    private var smooth = TechSmooth()
    private var calm: [(t: Double, q: TechPose)] = []
    private var stand: Double = 0                // Hüfte über den Füßen im Stehen, gemessen in Schulterbreiten: So ist der Abstand zur Kamera egal
    private var best: (v: Double, q: TechPose)?
    private var since: Double?                   // Beginn der laufenden Wiederholung
    private var lastSeen: Double = 0

    init(_ m: TechMove) { move = m }
    var done: Bool { reps.count >= Self.goal }

    // t: Zeit des Bildes in Sekunden
    mutating func add(_ raw: TechPose, at t: Double) -> TechEvent {
        let q: TechPose = smooth.add(raw)
        guard !done, move.sees(q) else { return .none }
        if t - lastSeen > Self.gap { since = nil; best = nil; calm = [] }
        lastSeen = t
        guard ready else { return settle(q, t) ? .ready : .none }
        guard let v = value(q) else { return .none }
        let enter: Double = limits.enter, leave: Double = limits.leave
        guard let from = since else {
            if v < enter { since = t; best = (v, q) }
            return .none
        }
        if let b = best, v < b.v { best = (v, q) }
        guard v > leave, let b = best else { return .none }
        since = nil
        best = nil
        guard t - from >= Self.shortest else { return .none }
        reps.append(b.q)
        return .rep
    }

    private var limits: (enter: Double, leave: Double) {
        switch move {
        case .squat: return (0.84, 0.92)         // Höhe der Hüfte, 1 = steht, 0,49 = Oberschenkel waagerecht
        case .hinge: return (-30, -18)           // Neigung des Rumpfs, negativ gerechnet
        case .reach: return (60, 100)            // Grad, die bis ganz oben fehlen
        }
    }

    // Aufrecht und ruhig: Größe und Ort im Bild ändern sich kaum. Wer noch zurückgeht, startet nichts
    private mutating func settle(_ q: TechPose, _ t: Double) -> Bool {
        calm.append((t, q))
        while calm.count > 1, t - calm[1].t >= Self.still { calm.removeFirst() }
        guard let first = calm.first, t - first.t >= Self.still, calm.count >= 5 else { return false }
        let mid: [(h: TechPoint, s: TechPoint)] = calm.compactMap { c in
            guard let h = c.q.mid(.lHip, .rHip), let s = c.q.mid(.lSho, .rSho) else { return nil }
            return (h, s)
        }
        let size: [Double] = mid.map { TechMath.dist($0.h, $0.s) }
        let unit: Double = TechMath.median(size)
        guard unit > 0.03, mid.count == calm.count else { return false }
        func span(_ v: [Double]) -> Double { ((v.max() ?? 0) - (v.min() ?? 0)) / unit }
        guard span(size) < 0.08, span(mid.map(\.h.x)) < 0.12, span(mid.map(\.h.y)) < 0.08 else { return false }
        if move == .squat {
            let r: Double = TechMath.median(calm.compactMap { Self.ratio($0.q) })
            // Sitzt oder hockt noch: Der Oberschenkel zeigt im Bild kaum nach oben
            guard r > 0, let h = q.mid(.lHip, .rHip), let k = q.mid(.lKnee, .rKnee), let a = q.mid(.lAnk, .rAnk), h.y - k.y > 0.6 * (k.y - a.y) else { return false }
            stand = r
        } else {
            guard let v = value(q), v > limits.leave else { return false }
        }
        ready = true
        calm = []
        return true
    }

    // Hüfte über den Füßen, gemessen in Schulterbreiten. Hüfte gegen Knie taugt von vorn nicht: Das Knie liegt näher an der Kamera,
    // je nach Höhe der Kamera verschiebt sich das um mehr als die halbe Bewegung
    private static func ratio(_ q: TechPose) -> Double? {
        guard let h = q.mid(.lHip, .rHip), let a = q.mid(.lAnk, .rAnk), let l = q.p[.lSho], let r = q.p[.rSho], TechMath.dist(l, r) > 0.03 else { return nil }
        return (h.y - a.y) / TechMath.dist(l, r)
    }
    private func depth(_ q: TechPose) -> Double? { stand > 0 ? Self.ratio(q).map { $0 / stand } : nil }
    // Oberschenkel in Bildhöhen, passend zum Abstand in genau diesem Bild
    private func thigh(_ q: TechPose) -> Double? {
        guard let l = q.p[.lSho], let r = q.p[.rSho] else { return nil }
        return max(TechMath.dist(l, r) * stand * 0.49, 0.03)
    }

    // Je kleiner, desto weiter in der Bewegung
    private func value(_ q: TechPose) -> Double? {
        switch move {
        case .squat:
            return depth(q)
        case .hinge:
            guard let s = Self.side(q) else { return nil }
            return -TechMath.tilt(s.hip, s.sho)
        case .reach:
            guard let s = Self.side(q), let w = s.wri else { return nil }
            return 180 - TechMath.angle(s.hip, s.sho, w)
        }
    }

    // Die Seite, die zur Kamera zeigt (alle Punkte da)
    private static func side(_ q: TechPose) -> (sho: TechPoint, hip: TechPoint, knee: TechPoint?, ank: TechPoint?, elb: TechPoint?, wri: TechPoint?)? {
        func one(_ l: Bool) -> (Int, TechPoint, TechPoint)? {
            guard let s = q.p[l ? .lSho : .rSho], let h = q.p[l ? .lHip : .rHip] else { return nil }
            let rest: [TechJoint] = l ? [.lKnee, .lAnk, .lElb, .lWri] : [.rKnee, .rAnk, .rElb, .rWri]
            return (rest.filter { q.p[$0] != nil }.count, s, h)
        }
        let a = one(true), b = one(false)
        guard a != nil || b != nil else { return nil }
        let left: Bool = (a?.0 ?? -1) >= (b?.0 ?? -1)
        guard let u = left ? a : b else { return nil }
        return (u.1, u.2, q.p[left ? .lKnee : .rKnee], q.p[left ? .lAnk : .rAnk], q.p[left ? .lElb : .rElb], q.p[left ? .lWri : .rWri])
    }

    // MARK: Ergebnis (Mitte aus den Wiederholungen, eine schiefe zählt nicht allein)

    var items: [TechItem] {
        guard !reps.isEmpty else { return [] }
        switch move {
        case .squat: return squat
        case .hinge: return hinge
        case .reach: return reach
        }
    }

    private var squat: [TechItem] {
        // Wie weit die Hüfte zu den Füßen sinkt. Von vorn auf etwa ein Zehntel genau, deshalb kein „waagerecht“
        let deep: Double = TechMath.median(reps.compactMap { depth($0) })
        var out: [TechItem] = [TechItem(id: "depth", name: "Tiefe", text: deep <= 0.57 ? "Schön tief" : deep <= 0.67 ? "Fast tief genug" : "Noch recht hoch",
                                        grade: deep <= 0.57 ? .good : deep <= 0.67 ? .almost : .train)]
        for left in [true, false] {
            // Abstand des Knies von der Linie über dem Fuß, zur Körpermitte hin positiv
            let v: [Double] = reps.compactMap { q in
                guard let k = q.p[left ? .lKnee : .rKnee], let a = q.p[left ? .lAnk : .rAnk], let o = q.p[left ? .rAnk : .lAnk], let u = thigh(q) else { return nil }
                return (k.x - a.x) * (o.x > a.x ? 1 : -1) / u
            }
            let m: Double = TechMath.median(v)
            out.append(TechItem(id: left ? "kneeL" : "kneeR", name: left ? "Knie links" : "Knie rechts",
                                text: m <= 0.05 ? "Bleibt über dem Fuß" : m <= 0.15 ? "Kippt etwas nach innen" : "Kippt nach innen",
                                grade: m <= 0.05 ? .good : m <= 0.15 ? .almost : .train))
        }
        let l: [Double] = reps.compactMap { q in
            guard let s = q.mid(.lSho, .rSho), let h = q.mid(.lHip, .rHip) else { return nil }
            return TechMath.tilt(h, s)
        }
        let lean: Double = TechMath.median(l)
        out.append(TechItem(id: "lean", name: "Gewicht", text: lean <= 6 ? "Bleibt in der Mitte" : "Wandert zu einer Seite", grade: lean <= 6 ? .good : lean <= 12 ? .almost : .train))
        return out
    }

    private var hinge: [TechItem] {
        let s = reps.compactMap { Self.side($0) }
        let t: Double = TechMath.median(s.map { TechMath.tilt($0.hip, $0.sho) })
        var out: [TechItem] = [TechItem(id: "trunk", name: "Oberkörper", text: t >= 60 ? "Weit nach vorn" : t >= 45 ? "Geht noch etwas weiter" : "Bleibt recht aufrecht",
                                        grade: t >= 60 ? .good : t >= 45 ? .almost : .train)]
        let k: [Double] = s.compactMap { x in
            guard let a = x.knee, let b = x.ank else { return nil }
            return TechMath.angle(x.hip, a, b)
        }
        if !k.isEmpty {
            let b: Double = TechMath.median(k)
            out.append(TechItem(id: "bend", name: "Knie", text: b < 130 ? "Zu stark gebeugt" : b < 142 ? "Etwas viel gebeugt" : b <= 176 ? "Leicht gebeugt" : "Ganz durchgestreckt",
                                grade: b < 130 ? .train : b < 142 || b > 176 ? .almost : .good))
        }
        let h: [Double] = s.compactMap { x in
            guard let a = x.ank else { return nil }
            let leg: Double = TechMath.dist(x.hip, x.knee ?? a) + (x.knee.map { TechMath.dist($0, a) } ?? 0)
            return (x.hip.x - a.x) * (x.sho.x > x.hip.x ? -1 : 1) / max(leg, 0.03)
        }
        if !h.isEmpty {
            let b: Double = TechMath.median(h)
            out.append(TechItem(id: "back", name: "Hüfte", text: b >= 0.1 ? "Geht nach hinten" : b >= 0.04 ? "Geht wenig nach hinten" : "Bleibt über den Füßen",
                                grade: b >= 0.1 ? .good : b >= 0.04 ? .almost : .train))
        }
        return out
    }

    private var reach: [TechItem] {
        let s = reps.compactMap { Self.side($0) }
        let a: Double = TechMath.median(s.compactMap { x in x.wri.map { 180 - TechMath.angle(x.hip, x.sho, $0) } })
        let e: Double = TechMath.median(s.compactMap { x -> Double? in
            guard let b = x.elb, let w = x.wri else { return nil }
            return TechMath.angle(x.sho, b, w)
        })
        let t: Double = TechMath.median(s.map { TechMath.tilt($0.hip, $0.sho) })
        return [
            TechItem(id: "arms", name: "Arme", text: a <= 15 ? "Ganz oben" : a <= 30 ? "Fast ganz oben" : "Kommen nicht ganz hoch", grade: a <= 15 ? .good : a <= 30 ? .almost : .train),
            TechItem(id: "elbow", name: "Ellenbogen", text: e >= 160 ? "Gestreckt" : e >= 145 ? "Leicht gebeugt" : "Deutlich gebeugt", grade: e >= 160 ? .good : e >= 145 ? .almost : .train),
            TechItem(id: "lean", name: "Rumpf", text: t <= 8 ? "Bleibt aufrecht" : t <= 15 ? "Neigt sich etwas" : "Weicht deutlich aus", grade: t <= 8 ? .good : t <= 15 ? .almost : .train),
        ]
    }
}

struct TechResult: Codable, Equatable {
    var move: TechMove
    var day: String
    var items: [TechItem]
    var pose: TechPose? = nil      // Haltung am Umkehrpunkt, nur Punkte, kein Bild

    // Ein „Üben“ macht das Ganze nicht gut, ein „Fast gut“ macht es fast gut
    var grade: TechGrade { items.map(\.grade).min { $0.rawValue < $1.rawValue } ?? .good }
    var weak: TechItem? { items.filter { $0.grade != .good }.min { $0.grade.rawValue < $1.grade.rawValue } }

    // „Schön tief. Dein linkes Knie kippt etwas nach innen.“
    var say: (String, String) {
        guard let w = weak else {
            return ("Das sitzt.", move == .squat ? "Schön tief, die Knie bleiben über den Füßen." : move == .hinge ? "Die Hüfte geht nach hinten, die Knie bleiben ruhig." : "Die Arme kommen ganz nach oben.")
        }
        let good: String
        switch move {
        case .squat: good = items.first { $0.id == "depth" }?.grade == .good ? "Schön tief." : "Gut gemacht."
        case .hinge: good = items.first { $0.id == "back" }?.grade == .good ? "Die Hüfte geht schön nach hinten." : "Gut gemacht."
        case .reach: good = items.first { $0.id == "arms" }?.grade == .good ? "Die Arme kommen ganz hoch." : "Gut gemacht."
        }
        let t: String
        switch w.id {
        case "kneeL": t = "Dein linkes Knie kippt \(w.grade == .almost ? "etwas " : "")nach innen."
        case "kneeR": t = "Dein rechtes Knie kippt \(w.grade == .almost ? "etwas " : "")nach innen."
        case "depth": t = "Etwas tiefer geht noch."
        case "lean": t = move == .squat ? "Dein Gewicht wandert zu einer Seite." : "Dein Rumpf weicht dabei aus."
        case "trunk": t = "Der Oberkörper darf weiter nach vorn."
        case "bend": t = w.text == "Ganz durchgestreckt" ? "Lass die Knie ein wenig locker." : "Die Knie beugen sich dabei zu viel."
        case "back": t = "Schieb die Hüfte weiter nach hinten."
        case "elbow": t = "Streck die Ellenbogen noch durch."
        default: t = "Die Arme kommen noch nicht ganz hoch."
        }
        return (good, t)
    }

    // Tipp und passende Übung aus dem Katalog (Schlüssel in index.html)
    var help: (text: String, ex: String, name: String)? {
        guard let w = weak else { return nil }
        switch w.id {
        case "kneeL", "kneeR": return ("Denk daran, die Knie nach außen zu drücken. Dazu zweimal pro Woche Seitschritte mit Band.", "bandwalk", "Seitschritte")
        case "depth": return ("Stell die Füße etwas breiter und lass dir beim Absenken drei Sekunden Zeit. Dabei hilft Goblet Squat mit leichtem Gewicht.", "gobletslow", "Goblet Squat")
        case "lean", "elbow", "arms":
            if move == .squat { return ("Verteil dein Gewicht auf beide Füße und geh langsamer nach unten. Ein leichter Goblet Squat hält dich in der Mitte.", "gobletslow", "Goblet Squat") }
            return ("Zieh die Rippen nach unten und heb die Arme nur so weit, wie der Rumpf ruhig bleibt. Y-T-W in Bauchlage macht die Schultern beweglicher.", "ytw", "Y-T-W")
        default: return ("Stell dir vor, du schließt mit dem Po eine Tür hinter dir. Üb das mit Good Mornings ohne oder mit wenig Gewicht.", "goodmorning", "Good Mornings")
        }
    }
}
