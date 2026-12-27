import Foundation

// MARK: - Form-Check: Rechnen (Jonas 2026-12-27: „Beides, Satz prüfen zuerst“)
// Nur Foundation, deshalb einzeln testbar: bash tests/swift/form.sh. Punkte in Bildhöhen, x nach rechts, y nach oben, nicht gespiegelt.
// Gewertet wird nur, was eine Kamera von der Seite wirklich sieht. Für Ferse, Zehen und Wirbelsäule liefert Apples Erkennung keine Punkte,
// deshalb steht nirgends etwas über einen runden Rücken oder angehobene Fersen.

enum FormJoint: String, CaseIterable, Codable { case lSho, rSho, lElb, rElb, lWri, rWri, lHip, rHip, lKnee, rKnee, lAnk, rAnk }

struct FormPoint: Codable, Equatable {
    var x: Double, y: Double
    var c: Double = 1        // Sicherheit der Erkennung, 0 bis 1
}

struct FormPose: Codable, Equatable {
    var p: [FormJoint: FormPoint] = [:]
    func mid(_ a: FormJoint, _ b: FormJoint) -> FormPoint? {
        guard let u = p[a], let v = p[b] else { return p[a] ?? p[b] }
        return FormPoint(x: (u.x + v.x) / 2, y: (u.y + v.y) / 2, c: min(u.c, v.c))
    }
    var sho: FormPoint? { mid(.lSho, .rSho) }
    var hip: FormPoint? { mid(.lHip, .rHip) }
    var trunk: Double? { sho.flatMap { s in hip.map { FormMath.dist(s, $0) } } }
}

struct FormSample: Codable, Equatable { var t: Double, q: FormPose }

enum FormMath {
    static func dist(_ a: FormPoint, _ b: FormPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    // Winkel bei b in Grad
    static func angle(_ a: FormPoint, _ b: FormPoint, _ c: FormPoint) -> Double {
        let ux: Double = a.x - b.x, uy: Double = a.y - b.y, vx: Double = c.x - b.x, vy: Double = c.y - b.y
        let n: Double = hypot(ux, uy) * hypot(vx, vy)
        guard n > 1e-9 else { return 180 }
        return acos(max(-1, min(1, (ux * vx + uy * vy) / n))) * 180 / .pi
    }
    // Neigung der Linie von unten nach oben gegen die Senkrechte, 0 bis 180 Grad
    static func tilt(_ low: FormPoint, _ high: FormPoint) -> Double { abs(atan2(high.x - low.x, high.y - low.y)) * 180 / .pi }
    static func median(_ v: [Double]) -> Double {
        let s = v.sorted()
        guard !s.isEmpty else { return 0 }
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
    // Mitte aus benachbarten Bildern: Ein springender oder fehlender Punkt löst nichts aus
    static func blend(_ l: ArraySlice<FormPose>) -> FormPose {
        var out = FormPose()
        for j in FormJoint.allCases {
            let v: [FormPoint] = l.compactMap { $0.p[j] }
            guard v.count * 2 > l.count else { continue }
            out.p[j] = FormPoint(x: median(v.map(\.x)), y: median(v.map(\.y)), c: median(v.map(\.c)))
        }
        return out
    }
    // Zweiter Durchgang nach dem Satz: Jedes Bild kennt auch die Bilder danach, das glättet ohne Verzögerung
    static func polish(_ l: [FormSample]) -> [FormSample] {
        let raw: [FormPose] = l.map(\.q)
        let mid: [FormPose] = raw.indices.map { i in blend(raw[max(0, i - 3)...min(raw.count - 1, i + 3)]) }
        return l.indices.map { i in
            var q = FormPose()
            for j in FormJoint.allCases {
                let v: [FormPoint] = mid[max(0, i - 1)...min(mid.count - 1, i + 1)].compactMap { $0.p[j] }
                guard mid[i].p[j] != nil, !v.isEmpty else { continue }
                let n = Double(v.count)
                q.p[j] = FormPoint(x: v.reduce(0) { $0 + $1.x } / n, y: v.reduce(0) { $0 + $1.y } / n, c: mid[i].p[j]?.c ?? 0)
            }
            return FormSample(t: l[i].t, q: q)
        }
    }
}

// Dieselbe Person behalten, auch wenn jemand durchs Bild läuft
enum FormPick {
    static func height(_ q: FormPose) -> Double {
        let y: [Double] = q.p.values.map(\.y)
        return (y.max() ?? 0) - (y.min() ?? 0)
    }
    // near: zuletzt gesehene Haltung. Ohne sie zählt die größte Person im Bild
    static func choose(_ all: [FormPose], near: FormPose?) -> FormPose? {
        guard let c = near?.sho ?? near?.hip, let size = near?.trunk else { return all.max { width($0) < width($1) } }
        func way(_ q: FormPose) -> Double { (q.sho ?? q.hip).map { FormMath.dist($0, c) } ?? .infinity }
        guard let b = all.min(by: { way($0) < way($1) }), way(b) < max(0.12, size * 1.2) else { return nil }
        return b
    }
    // Größe der Person: Liegende sind breit statt hoch
    private static func width(_ q: FormPose) -> Double {
        let x: [Double] = q.p.values.map(\.x)
        return max(height(q), (x.max() ?? 0) - (x.min() ?? 0))
    }
}

// Ausschnitt, der den Körper groß zeigt, immer von Kopf bis Fuß. Ist er höher als breit, bleibt an den Seiten Platz
struct FormCrop: Equatable {
    var scale: Double                 // Punkte je Bildhöhe
    var x: Double, y: Double          // linke obere Ecke des Bildes in der Fläche
    static func make(_ l: [FormPose], ratio: Double, width: Double, height: Double) -> FormCrop {
        let all: [FormPoint] = l.flatMap { Array($0.p.values) }
        let fill: Double = max(width / max(0.1, ratio), height)
        guard let x0 = all.map(\.x).min(), let x1 = all.map(\.x).max(), let y0 = all.map(\.y).min(), let y1 = all.map(\.y).max() else {
            return FormCrop(scale: fill, x: (width - fill * ratio) / 2, y: (height - fill) / 2)
        }
        // Platz für Kopf und Füße, dort gibt es keine Punkte
        let w: Double = x1 - x0 + 0.16, h: Double = y1 - y0 + 0.2
        let whole: Double = min(width / max(0.1, ratio), height)
        let s: Double = min(max(whole, min(width / w, height / h)), fill * 2)
        let cx: Double = (x0 + x1) / 2, cy: Double = 1 - ((y0 + y1) / 2 + 0.03)
        func place(_ size: Double, _ room: Double, _ c: Double) -> Double { size <= room ? (room - size) / 2 : min(0, max(room - size, room / 2 - c * s)) }
        return FormCrop(scale: s, x: place(s * ratio, width, cx), y: place(s, height, cy))
    }
}

// Glättet live über die letzten Bilder
struct FormSmooth {
    private var last: [FormPose] = []
    mutating func add(_ q: FormPose) -> FormPose {
        last.append(q)
        if last.count > 7 { last.removeFirst() }
        return FormMath.blend(last[...])
    }
}

// MARK: Übungen

enum FormKind: String, Codable, CaseIterable {
    case squat, hinge, push, press

    // Schlüssel aus dem Übungskatalog (index.html). Nur Übungen, bei denen kein Gerät den Körper verdeckt.
    // Langhantel auf oder vor den Schultern fehlt bewusst: Im Probevideo verdeckte die Scheibe so viel, dass Apple niemanden fand (2026-12-28)
    static let catalog: [(ex: String, kind: FormKind)] = [
        ("gobletsq", .squat), ("airsquat", .squat), ("kbgoblet", .squat),
        ("rdl", .hinge), ("dbrdl", .hinge), ("stiffdl", .hinge),
        ("pushup", .push), ("diamondpush", .push), ("declinepush", .push), ("inclinepush", .push), ("kneepush", .push),
        ("dbohp", .press), ("kbpress", .press),
    ]
    static func of(_ ex: String) -> FormKind? { catalog.first { $0.ex == ex }?.kind }
    // Langhantel vor den Beinen: Von der reinen Seite verdeckt die Scheibe die Hüfte, schräg von vorn ist der Körper frei
    static let bars: Set<String> = ["rdl", "stiffdl"]
    static func view(_ ex: String) -> FormView { of(ex) == .push ? .lying : of(ex) == .press ? .front : bars.contains(ex) ? .slant : .side }

    var lying: Bool { self == .push }
    var measure: String { self == .hinge ? "Neigung" : self == .press ? "Streckung" : "Tiefe" }
    var why: String {      // warum so stehen
        switch self {
        case .squat, .push: return "So sehe ich, wie tief du gehst."
        case .hinge: return "So sehe ich, wie weit du dich vorbeugst."
        case .press: return "So sehe ich beide Arme."
        }
    }
}

// Die Seite, die zur Kamera zeigt
struct FormSide {
    let sho: FormPoint, hip: FormPoint, knee: FormPoint?, ank: FormPoint?, elb: FormPoint?, wri: FormPoint?
    let hand: FormPoint?              // die tiefere Hand. Im Liegestütz springt eine manchmal zum Kopf, am Boden ist die andere
    let lift: Double?                 // Ellenbogen plus Hände über der Schulter, Anteil des Rumpfs, beide Arme gemittelt
    let stretch: Double?              // Winkel im Ellenbogen, beide Arme gemittelt
    // front: von vorn zählt die Mitte zwischen beiden Seiten
    init?(_ q: FormPose, left: Bool, front: Bool = false) {
        // Fehlt ein Punkt auf der nahen Seite, hilft der von der anderen: Von der Seite liegen beide fast aufeinander
        func at(_ l: FormJoint, _ r: FormJoint) -> FormPoint? { left ? q.p[l] ?? q.p[r] : q.p[r] ?? q.p[l] }
        guard let s = front ? q.sho : at(.lSho, .rSho), let h = front ? q.hip : at(.lHip, .rHip) else { return nil }
        sho = s; hip = h; knee = at(.lKnee, .rKnee); ank = at(.lAnk, .rAnk)
        elb = left ? q.p[.lElb] : q.p[.rElb]
        wri = left ? q.p[.lWri] : q.p[.rWri]
        hand = [q.p[.lWri], q.p[.rWri]].compactMap { $0 }.min { $0.y < $1.y }
        let t: Double = max(0.01, FormMath.dist(s, h))
        func over(_ a: FormJoint, _ b: FormJoint) -> Double? {
            let l: [Double] = [q.p[a], q.p[b]].compactMap { $0.map { ($0.y - s.y) / t } }
            return l.isEmpty ? nil : l.reduce(0, +) / Double(l.count)
        }
        lift = over(.lElb, .rElb).flatMap { e in over(.lWri, .rWri).map { e + $0 } }
        let arms: [(FormJoint, FormJoint, FormJoint)] = [(.lSho, .lElb, .lWri), (.rSho, .rElb, .rWri)]
        let bent: [Double] = arms.compactMap { a in q.p[a.0].flatMap { x in q.p[a.1].flatMap { y in q.p[a.2].map { FormMath.angle(x, y, $0) } } } }
        stretch = bent.isEmpty ? nil : bent.reduce(0, +) / Double(bent.count)
    }
    // Welche Seite über viele Bilder sicherer zu sehen ist
    static func left(_ l: [FormPose]) -> Bool {
        func sum(_ j: [FormJoint]) -> Double { l.reduce(0) { a, q in a + j.reduce(0) { $0 + (q.p[$1]?.c ?? 0) } } }
        return sum([.lSho, .lElb, .lWri, .lHip, .lKnee, .lAnk]) >= sum([.rSho, .rElb, .rWri, .rHip, .rKnee, .rAnk])
    }
    var trunk: Double { FormMath.dist(sho, hip) }
    var lean: Double { FormMath.tilt(hip, sho) }
    var thigh: Double? { knee.map { FormMath.tilt($0, hip) } }                       // 0 steht, 90 waagerecht
    var kneeAngle: Double? { knee.flatMap { k in ank.map { FormMath.angle(hip, k, $0) } } }
    // Gerade Linie Schulter, Hüfte, Knie. Minus: Hüfte hängt, plus: Hüfte zu hoch
    var line: Double? {
        guard let k = knee else { return nil }
        let bend: Double = 180 - FormMath.angle(sho, hip, k)
        let dx: Double = k.x - sho.x
        guard abs(dx) > 0.01 else { return bend }
        let y: Double = sho.y + (k.y - sho.y) * (hip.x - sho.x) / dx
        return hip.y < y ? -bend : bend
    }
}

// MARK: Aufstellen

// Ein Schritt nach dem anderen. Der nächste kommt erst, wenn der vorige geklappt hat
enum FormSetup: Equatable {
    case person, closer, back, turn, front, pose, hold, ready
    // Wie viele der drei Haken stehen: ganz im Bild, richtige Seite, ruhig
    var ticks: Int {
        switch self {
        case .person, .closer, .back: return 0
        case .turn, .front: return 1
        case .pose, .hold: return 2
        case .ready: return 3
        }
    }
}

enum FormView { case side, slant, front, lying }

struct FormGate {
    let view: FormView
    static let still = 0.8            // so lange ruhig, bevor es losgeht (Sekunden)
    private var calm: [FormSample] = []
    init(_ v: FormView) { view = v }

    mutating func add(_ q: FormPose, at t: Double) -> FormSetup {
        let s: FormSetup = look(q)
        guard s == .hold else { calm = []; return s }
        if let l = calm.last, t - l.t > 0.5 { calm = [] }
        calm.append(FormSample(t: t, q: q))
        while calm.count > 1, t - calm[1].t >= Self.still { calm.removeFirst() }
        guard let f = calm.first, t - f.t >= Self.still, calm.count >= 5 else { return .hold }
        let size: [Double] = calm.compactMap(\.q.trunk), hips: [FormPoint] = calm.compactMap(\.q.hip)
        let unit: Double = FormMath.median(size)
        guard unit > 0.03 else { return .hold }
        func span(_ v: [Double]) -> Double { ((v.max() ?? 0) - (v.min() ?? 0)) / unit }
        return span(size) < 0.09 && span(hips.map(\.x)) < 0.14 && span(hips.map(\.y)) < 0.09 ? .ready : .hold
    }

    private func look(_ q: FormPose) -> FormSetup {
        guard q.p.count >= 4, let s = q.sho, let h = q.hip, let trunk = q.trunk else { return .person }
        let low: Bool = view == .front ? q.p[.lAnk] != nil && q.p[.rAnk] != nil : q.mid(.lAnk, .rAnk) != nil || (view == .lying && q.mid(.lKnee, .rKnee) != nil)
        if !low || q.mid(.lKnee, .rKnee) == nil { return .back }
        if view != .lying, s.y > 0.9 { return .back }                       // Kopf ragt oben hinaus
        let lean: Double = FormMath.tilt(h, s)
        switch view {
        case .lying:
            if trunk < 0.1 { return .closer }
            return lean > 55 && lean < 125 ? .hold : .pose
        case .side, .slant, .front:
            if trunk < 0.11 { return .closer }
            var wide: Double = 0                                            // Schultern nebeneinander: von vorn etwa 0,7, von der Seite unter 0,3
            if let l = q.p[.lSho], let r = q.p[.rSho] { wide = abs(l.x - r.x) / trunk }
            if view == .side, wide > 0.4 { return .turn }
            if view == .slant, wide > 0.62 { return .turn }
            if view == .slant, wide < 0.14, q.p[.lSho] != nil, q.p[.rSho] != nil { return .front }
            if view == .front, wide < 0.45 { return .front }
            guard lean < 25, let k = q.mid(.lKnee, .rKnee), FormMath.tilt(k, h) < 28 else { return .pose }
            return .hold
        }
    }
}

// MARK: Wertung

enum FormFault: String, Codable, CaseIterable {
    case depth, trunk, rise, knee, sag, pike, lean, fast
}

struct FormRep: Codable, Equatable, Identifiable {
    var n: Int                       // 1, 2, 3 …
    var start: Double, turn: Double, end: Double     // Sekunden im Video
    var share: Double                // 1 = Ziel erreicht
    var lower: Double                // Sekunden beim Ablassen
    var faults: [FormFault]
    var pose: FormPose               // am Umkehrpunkt
    var id: Int { n }
    var clean: Bool { faults.allSatisfy { $0 == .fast } }     // Tempo ist ein Hinweis, macht aber keine Wiederholung schlecht
    var main: FormFault? { faults.first }
}

struct FormCounter {
    let kind: FormKind
    let left: Bool
    static let shortest = 0.5        // schneller bewegt sich niemand, das ist ein Fehlbild
    static let gap = 1.0             // so lange nicht im Bild: angefangene Wiederholung verfällt
    private(set) var reps: [FormRep] = []
    private(set) var lastSeen: Double = 0
    private var line: [FormSample] = []           // seit dem Ende der letzten Wiederholung
    private var top: (v: Double, i: Int)?         // weitester Punkt der laufenden Wiederholung

    init(_ k: FormKind, left: Bool) { kind = k; self.left = left }

    // Weg der Bewegung: Start klein, am Umkehrpunkt am größten
    static func value(_ s: FormSide, _ k: FormKind) -> Double? {
        switch k {
        case .squat: return s.thigh
        case .hinge: return s.lean
        // Wie weit die Schulter über den Händen steht. Der Ellenbogen selbst ist im Liegen zu oft falsch erkannt
        case .push: return s.lean > 50 && s.lean < 130 && s.trunk > 0.03 ? s.hand.map { (1 - (s.sho.y - $0.y) / s.trunk) * 100 } : nil
        case .press: return s.lift.map { $0 * 100 }
        }
    }
    private var enter: Double { kind == .squat ? 34 : kind == .hinge ? 30 : kind == .push ? 20 : 85 }
    private var leave: Double { kind == .squat ? 24 : kind == .hinge ? 18 : kind == .push ? 11 : 60 }

    // Die fertige Wiederholung, wenn mit diesem Bild eine zu Ende ging. q ist schon geglättet
    mutating func add(_ q: FormPose, at t: Double) -> FormRep? {
        guard let s = FormSide(q, left: left, front: kind == .press), let v = Self.value(s, kind) else { return nil }
        if t - lastSeen > Self.gap { line = []; top = nil }
        lastSeen = t
        line.append(FormSample(t: t, q: q))
        guard let b = top else {
            if v > enter { top = (v, line.count - 1) } else if line.count > 240 { line.removeFirst(120) }
            return nil
        }
        if v > b.v { top = (v, line.count - 1) }
        guard v < leave else { return nil }
        defer { line = [FormSample(t: t, q: q)]; top = nil }
        guard let r = judge(line, at: top?.i ?? b.i), r.end - r.start >= Self.shortest else { return nil }
        reps.append(r)
        return r
    }

    // Ein ganzer Satz auf einmal, für den zweiten Durchgang
    static func all(_ track: [FormSample], _ kind: FormKind, left: Bool) -> [FormRep] {
        var c = FormCounter(kind, left: left)
        for s in FormMath.polish(track) { _ = c.add(s.q, at: s.t) }
        return c.reps
    }

    private struct Frame { let t: Double, s: FormSide }
    private func judge(_ l: [FormSample], at top: Int) -> FormRep? {
        let s: [Frame] = l.compactMap { x in FormSide(x.q, left: left, front: kind == .press).map { Frame(t: x.t, s: $0) } }
        guard s.count == l.count, s.indices.contains(top), let end = s.last?.t else { return nil }
        let turn: Frame = s[top]
        // Beginn: das letzte ruhige Bild vor der Bewegung
        let vals: [Double] = s.map { Self.value($0.s, kind) ?? 0 }
        let peak: Double = vals[top]
        var a = top
        while a > 0, vals[a] > leave * 0.8 { a -= 1 }
        // Der Umkehrpunkt ist oft eine kurze Pause: Ablassen zählt nur bis fast unten
        let near: Double = peak - (peak - vals[a]) * 0.08
        let low: Int = (a...top).first { vals[$0] >= near } ?? top
        // Wer sich zur Kamera dreht, um das iPhone zu holen, macht keine Wiederholung
        if kind == .squat || kind == .hinge, let l0 = l[a].q.p[.lSho], let r0 = l[a].q.p[.rSho], abs(l0.x - r0.x) > s[a].s.trunk * 0.64 { return nil }
        var out: [FormFault] = []
        var share: Double = 1
        var lower: Double = s[low].t - s[a].t
        switch kind {
        case .squat:
            // 80 Grad im Hüftgelenk sind außen gemessen etwa „Oberschenkel waagerecht“
            share = peak / 80
            if peak < 78 { out.append(.depth) }
            if (s[a...].map(\.s.lean).max() ?? 0) > 55 { out.append(.trunk) }
            // Hochkommen: Kippt der Oberkörper im ersten Drittel deutlich weiter vor, kam die Hüfte zuerst
            let up = s[top...].prefix { (Self.value($0.s, kind) ?? 0) > peak * 0.62 }
            if (up.map(\.s.lean).max() ?? 0) - turn.s.lean > 11 { out.append(.rise) }
        case .hinge:
            // Schräg gesehen wirkt die Neigung bis 4 Grad kleiner
            share = peak / 58
            if peak < 54 { out.append(.depth) }
            if let k = turn.s.kneeAngle, k < 128 { out.append(.knee) }
        case .push:
            share = peak / 42                       // Oberarm waagerecht: Schulter eine Unterarmlänge über der Hand
            if peak < 38 { out.append(.depth) }
            let b: Double = FormMath.median(s[a...].compactMap(\.s.line))
            if b < -18 { out.append(.sag) } else if b > 22 { out.append(.pike) }
        case .press:
            let e: Double = s[max(0, top - 4)...min(s.count - 1, top + 4)].compactMap(\.s.stretch).max() ?? 180
            share = e / 160
            if e < 152 { out.append(.depth) }
            // Von vorn: Der Rumpf weicht zur Seite aus
            if turn.s.lean > 12 { out.append(.lean) }
            let fall: Int = s.indices[top...].last { vals[$0] >= near } ?? top
            lower = end - s[fall].t
        }
        if lower < 0.8 { out.append(.fast) }
        return FormRep(n: reps.count + 1, start: s[a].t, turn: turn.t, end: end, share: min(1.15, max(0, share)), lower: lower, faults: out, pose: l[top].q)
    }
}

// MARK: Ein geprüfter Satz

struct FormItem: Identifiable, Equatable { let id: String, name: String, text: String, ok: Int, of: Int }

struct FormSet: Codable, Equatable, Identifiable {
    var id: String                   // Zeitpunkt, z. B. 2026-12-27T18:03:11
    var ex: String
    var name: String
    var kind: FormKind
    var kg: Double?
    var reps: [FormRep]
    var left: Bool
    var kept = false                 // Video behalten

    var day: String { String(id.prefix(10)) }
    var ok: Int { reps.filter(\.clean).count }
    var best: FormRep? { reps.filter(\.clean).max { $0.share < $1.share } ?? reps.min { ($0.faults.count, -$0.share) < ($1.faults.count, -$1.share) } }
    var worst: FormRep? { reps.max { (Self.bad($0), -$0.share) < (Self.bad($1), -$1.share) } }
    private static func bad(_ r: FormRep) -> Int { r.faults.filter { $0 != .fast }.count }
    // Saubere am Stück von Anfang an
    var streak: Int { reps.prefix { $0.clean }.count }

    // „Das war keine Wiederholung“, z. B. beim Abstellen der Hantel
    mutating func drop(_ n: Int) {
        reps.removeAll { $0.n == n }
        for i in reps.indices { reps[i].n = i + 1 }
    }

    // Häufigster Fehler, bei Gleichstand der wichtigere
    var main: FormFault? {
        let l: [(FormFault, Int)] = FormFault.allCases.filter { $0 != .fast }.map { f in (f, reps.filter { $0.faults.contains(f) }.count) }
        guard let m = l.map(\.1).max(), m > 0 else { return nil }
        return l.first { $0.1 == m }?.0
    }

    // „Sechs von acht waren sauber. Zum Schluss fehlte dir die Tiefe.“
    var say: (String, String) {
        let n = reps.count
        guard n > 0 else { return ("Keine Wiederholung erkannt.", "Bleib ganz im Bild, dann klappt es.") }
        guard let f = main else {
            let quick: Bool = reps.filter { $0.faults.contains(.fast) }.count * 2 > n
            return (n == 1 ? "Die war sauber." : "Alle \(FormWord.n(n)) waren sauber.", quick ? "Lass dir beim Ablassen etwas mehr Zeit." : "Genau so weiter.")
        }
        let head: String = ok == 0 ? (n == 1 ? "Die war noch nicht sauber." : "Noch keine war ganz sauber.")
            : ok == 1 ? "Eine von \(FormWord.dat(n)) war sauber." : "\(FormWord.n(ok, start: true)) von \(FormWord.dat(n)) waren sauber."
        let hit: [Int] = reps.filter { $0.faults.contains(f) }.map(\.n)
        let end: Bool = n >= 4 && hit.count <= n / 2 && hit == Array((n - hit.count + 1)...n)
        return (head, FormWord.told(f, kind, end: end))
    }

    var items: [FormItem] {
        let n = reps.count
        func row(_ id: String, _ name: String, _ f: [FormFault], _ good: String, _ bad: (FormFault) -> String) -> FormItem {
            let hit: [FormRep] = reps.filter { r in r.faults.contains { f.contains($0) } }
            let w: FormFault = f.max { a, b in hit.filter { $0.faults.contains(a) }.count < hit.filter { $0.faults.contains(b) }.count } ?? f[0]
            return FormItem(id: id, name: name, text: hit.isEmpty ? good : "\(FormWord.place(hit.map(\.n), n)) \(bad(w))", ok: n - hit.count, of: n)
        }
        let sec: Double = FormMath.median(reps.map(\.lower))
        let tempo = row("fast", "Tempo", [.fast], "Etwa \(FormWord.sec(sec)) beim Ablassen") { _ in "zu schnell abgelassen" }
        switch kind {
        case .squat:
            return [row("depth", "Tiefe", [.depth], "Oberschenkel waagerecht") { _ in "zu hoch" }, row("trunk", "Oberkörper", [.trunk], "Bleibt aufrecht") { _ in "weit vorgebeugt" },
                    row("rise", "Hochkommen", [.rise], "Hüfte und Schultern gleichzeitig") { _ in "Hüfte zuerst" }, tempo]
        case .hinge:
            return [row("depth", "Neigung", [.depth], "Weit genug vorgebeugt") { _ in "zu aufrecht" }, row("knee", "Knie", [.knee], "Nur leicht gebeugt") { _ in "zu stark gebeugt" }, tempo]
        case .push:
            return [row("depth", "Tiefe", [.depth], "Tief genug") { _ in "nur halb" }, row("line", "Körperlinie", [.sag, .pike], "Bleibt gerade") { $0 == .sag ? "hängt die Hüfte" : "Hüfte zu hoch" }, tempo]
        case .press:
            return [row("depth", "Streckung", [.depth], "Arme ganz oben") { _ in "nicht ganz gestreckt" }, row("lean", "Rumpf", [.lean], "Bleibt aufrecht") { _ in "zur Seite geneigt" }, tempo]
        }
    }

    // Rat fürs nächste Mal
    var next: String {
        let w: String = kg.map { $0 > 0 ? "Bleib bei \(FormWord.kg($0))" : "" } ?? ""
        let n = reps.count
        if main == nil { return n >= 3 ? "Das Gewicht passt. Behalte Tempo und Haltung bei." : "Prüf beim nächsten Mal einen ganzen Satz, dann siehst du, ob es am Ende sauber bleibt." }
        if streak >= 3, streak < n { return (w.isEmpty ? "Hör" : w + " und hör") + " nach \(FormWord.n(streak)) sauberen auf. Danach kommt wieder eine dazu." }
        let tip: String = main.map { FormWord.tip($0, kind) } ?? ""
        return (w.isEmpty ? "" : w + ". ") + tip
    }
}

// MARK: Aufnahme

// Was zum Video gehört: Haltung je Bild, Seitenverhältnis. Zeiten zählen ab Beginn des Videos
struct FormTrack: Codable, Equatable {
    var l: [FormSample]
    var ratio: Double
    // Nächstes Bild zum Zeitpunkt t
    func at(_ t: Double) -> FormPose? {
        guard !l.isEmpty else { return nil }
        var a = 0, b = l.count - 1
        while a < b { let m = (a + b) / 2; if l[m].t < t { a = m + 1 } else { b = m } }
        if a > 0, abs(l[a - 1].t - t) < abs(l[a].t - t) { a -= 1 }
        return abs(l[a].t - t) < 0.35 ? l[a].q : nil
    }
}

// MARK: Worte

enum FormWord {
    private static let num = ["null", "eine", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf"]
    private static let ord = ["", "ersten", "zweiten", "dritten", "vierten", "fünften", "sechsten", "siebten", "achten", "neunten", "zehnten", "elften", "zwölften"]
    static func n(_ v: Int, start: Bool = false) -> String {
        let t: String = num.indices.contains(v) ? num[v] : "\(v)"
        return start ? t.prefix(1).uppercased() + t.dropFirst() : t
    }
    static func dat(_ v: Int) -> String { v == 1 ? "einer" : n(v) }
    static func order(_ v: Int) -> String { ord.indices.contains(v) ? ord[v] : "\(v)." }
    static func kg(_ v: Double) -> String {
        let r: Double = (v * 100).rounded() / 100
        return (r == r.rounded() ? String(Int(r)) : String(r).replacingOccurrences(of: ".", with: ",")) + "\u{00A0}kg"
    }
    static func sec(_ v: Double) -> String {
        let r: Int = max(1, Int(v.rounded()))
        return r == 1 ? "eine Sekunde" : "\(n(r)) Sekunden"
    }
    // Wo im Satz: „Ab der siebten“, „Bei der dritten“, „Bei 2 und 5“
    static func place(_ hit: [Int], _ all: Int) -> String {
        guard let a = hit.first else { return "" }
        if hit.count == all { return all == 1 ? "Dabei" : "Jedes Mal" }
        if hit.count >= 2, hit == Array(a...all) { return "Ab der \(order(a))" }
        if hit.count == 1 { return a == all ? "Bei der letzten" : "Bei der \(order(a))" }
        if hit.count <= 3 { return "Bei " + hit.dropLast().map(String.init).joined(separator: ", ") + " und \(hit[hit.count - 1])" }
        return "Bei \(n(hit.count)) von \(dat(all))"
    }
    static func told(_ f: FormFault, _ k: FormKind, end: Bool) -> String {
        let a: String = end ? "Zum Schluss" : "Meist"
        switch f {
        case .depth: return k == .press ? "\(a) waren die Arme nicht ganz gestreckt." : k == .hinge ? "\(a) hast du dich zu wenig vorgebeugt." : "\(a) fehlte dir die Tiefe."
        case .trunk: return "\(a) ging der Oberkörper weit nach vorn."
        case .rise: return "\(a) kam die Hüfte vor den Schultern hoch."
        case .knee: return "\(a) waren die Knie zu stark gebeugt."
        case .sag: return "\(a) hing die Hüfte durch."
        case .pike: return "\(a) war die Hüfte zu hoch."
        case .lean: return "\(a) hat sich der Rumpf geneigt."
        case .fast: return "\(a) ging es zu schnell runter."
        }
    }
    // Eine Ansage während des Satzes, so kurz wie möglich
    static func cue(_ f: FormFault, _ k: FormKind) -> String {
        switch f {
        case .depth: return k == .press ? "Arme ganz durchstrecken." : k == .hinge ? "Weiter vorbeugen." : "Etwas tiefer."
        case .trunk: return "Brust aufrecht."
        case .rise: return "Hüfte und Schultern zusammen hoch."
        case .knee: return "Knie weniger beugen."
        case .sag: return "Hüfte höher."
        case .pike: return "Hüfte tiefer."
        case .lean: return "Rumpf gerade halten."
        case .fast: return "Langsamer runter."
        }
    }
    static func tip(_ f: FormFault, _ k: FormKind) -> String {
        switch f {
        case .depth:
            switch k {
            case .squat: return "Senk dich drei Sekunden lang ab und bleib unten kurz stehen."
            case .hinge: return "Schieb die Hüfte weit nach hinten, als würdest du mit dem Po eine Tür schließen."
            case .push: return "Leg die Hände auf eine Bank, bis du ganz runterkommst."
            case .press: return "Nimm etwas weniger Gewicht und streck die Arme oben ganz durch."
            }
        case .trunk: return "Halt das Gewicht nah am Körper und die Brust oben."
        case .rise: return "Drück den Boden mit dem ganzen Fuß weg und nimm die Brust gleichzeitig mit hoch."
        case .knee: return "Beug die Knie nur leicht und lass die Hüfte die Arbeit machen."
        case .sag: return "Spann Bauch und Po an, bevor du runtergehst."
        case .pike: return "Senk die Hüfte, bis Schultern, Hüfte und Knie eine Linie bilden."
        case .lean: return "Spann Bauch und Po an. Weichst du trotzdem zur Seite aus, nimm etwas weniger Gewicht."
        case .fast: return "Zähl beim Ablassen bis zwei."
        }
    }
}

// MARK: Halten (Einbeinstand, Unterarmstütz)

enum FormHoldEvent: Equatable { case none, start, warn, stop }

struct FormHold {
    enum Kind { case balance, plank }
    let kind: Kind
    let cap: Double
    private(set) var began: Double?
    private(set) var ended: Double?
    private(set) var leftUp = false          // Einbeinstand: welcher Fuß oben ist
    private var since: Double?               // seit wann die nächste Stufe gilt
    private var warned = false
    private var seen: Double = 0

    init(_ k: Kind, cap: Double) { kind = k; self.cap = cap }

    func seconds(at t: Double) -> Double { began.map { max(0, min(cap, (ended ?? t) - $0)) } ?? 0 }

    // Zurück auf Anfang, z. B. wenn beim zweiten Mal dasselbe Bein oben ist
    mutating func reset() { began = nil; ended = nil; since = nil; warned = false }

    mutating func add(_ q: FormPose, at t: Double) -> FormHoldEvent {
        guard ended == nil else { return .none }
        let state: Double? = kind == .balance ? lift(q) : bend(q)      // 1 gut, 0 schlecht, dazwischen Vorwarnung
        guard let s = state else {
            // Kurz verdeckt ist egal, länger weg beendet den Test beim letzten sicheren Bild
            if began != nil, t - seen > 1.5 { ended = seen; return .stop }
            return .none
        }
        seen = t
        guard let b = began else {
            guard s >= 1 else { since = nil; return .none }
            let a: Double = since ?? t
            since = a
            guard t - a >= (kind == .balance ? 0.3 : 0.8) else { return .none }
            began = a
            since = nil
            return .start
        }
        if t - b >= cap { ended = b + cap; return .stop }
        if s >= 0.5 { since = nil; if s >= 1 { warned = false }; return .none }
        let a: Double = since ?? t
        since = a
        let bad: Double = t - a
        if s <= 0, bad >= (kind == .balance ? 0.2 : 1.2) { ended = a; return .stop }
        if kind == .plank, bad >= 0.4, !warned { warned = true; return .warn }
        return .none
    }

    private mutating func lift(_ q: FormPose) -> Double? {
        guard let l = q.p[.lAnk], let r = q.p[.rAnk], let h = q.hip else { return nil }
        let d: Double = abs(l.y - r.y) / max(0.05, h.y - min(l.y, r.y))
        if began == nil { leftUp = l.y > r.y }
        // Der andere Fuß ist oben: gewechselt, also vorbei
        if began != nil, d > 0.05, (l.y > r.y) != leftUp { return 0 }
        return d > 0.1 ? 1 : d > 0.045 ? 0.5 : 0
    }
    private func bend(_ q: FormPose) -> Double? {
        guard let s = FormSide(q, left: FormSide.left([q])), let b = s.line else { return nil }
        guard s.lean > 50, s.lean < 130 else { return 0 }
        return abs(b) < 16 ? 1 : abs(b) < 22 ? 0.5 : abs(b) < 30 ? 0.2 : 0
    }
}
