// Prüft GlowrepTechMath.swift ohne Xcode. Start: bash tests/swift/technik.sh
import Foundation

func pose(_ p: [TechJoint: (Double, Double)]) -> TechPose { TechPose(p: p.mapValues { TechPoint(x: $0.0, y: $0.1) }) }
// Von vorn: d = Hüfthöhe über dem Knie (1 steht), inL = linkes Knie nach innen (Anteil Oberschenkel)
func front(_ d: Double, inL: Double = 0, lean: Double = 0) -> TechPose {
    let t = 0.2, hy = 0.3 + t * d
    return pose([.lAnk: (0.6, 0.1), .rAnk: (0.4, 0.1), .lKnee: (0.6 - inL * t, 0.3), .rKnee: (0.4, 0.3), .lHip: (0.56, hy), .rHip: (0.44, hy), .lSho: (0.6 + lean, hy + 0.25), .rSho: (0.4 + lean, hy + 0.25)])
}
func rad(_ g: Double) -> Double { g * .pi / 180 }
// Von der Seite, Blick nach rechts
func bow(_ g: Double, back: Double) -> TechPose {
    let h = (0.5 - back, 0.5)
    return pose([.rAnk: (0.5, 0.1), .rKnee: (0.5 - back * 0.3, 0.3), .rHip: h, .rSho: (h.0 + 0.25 * sin(rad(g)), h.1 + 0.25 * cos(rad(g)))])
}
func arm(_ miss: Double, lean: Double = 0) -> TechPose {
    let s = (0.5 - 0.25 * sin(rad(lean)), 0.5 + 0.25 * cos(rad(lean))), g = miss - lean
    return pose([.lHip: (0.5, 0.5), .lSho: s, .lElb: (s.0 + 0.12 * sin(rad(g)), s.1 + 0.12 * cos(rad(g))), .lWri: (s.0 + 0.24 * sin(rad(g)), s.1 + 0.24 * cos(rad(g)))])
}
// 15 Bilder je Sekunde wie in der App
struct Film {
    var c: TechCounter, t = 0.0, ready = false, reps = 0
    init(_ m: TechMove) { c = TechCounter(m) }
    mutating func show(_ q: TechPose, _ n: Int = 1) { for _ in 0..<n { t += 1.0 / 15; let e = c.add(q, at: t); if e == .ready { ready = true }; if e == .rep { reps += 1 } } }
}
func run(_ m: TechMove, _ up: TechPose, _ turn: TechPose, _ between: (Double) -> TechPose, n: Int = 3) -> TechCounter {
    var f = Film(m)
    f.show(up, 20)
    for _ in 0..<n { for x in stride(from: 0.0, through: 1, by: 0.1) { f.show(between(x)) }; f.show(turn, 4); for x in stride(from: 1.0, through: 0, by: -0.1) { f.show(between(x)) }; f.show(up, 6) }
    return f.c
}
// Räumliche Figur vor einer Kamera in Höhe c und Abstand D: s = 0 steht, 1 = Oberschenkel genau waagerecht
func cam(_ s: Double, c: Double = 0.8, D: Double = 2.6) -> TechPose {
    func q(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double) { (0.3 + 0.8 * x / (D + z), 0.5 + 0.8 * (y - c) / (D + z)) }
    let a = rad(30 * s), b = rad(90 * s), t = rad(40 * s)
    let ky = 0.08 + 0.44 * cos(a), kz = -0.44 * sin(a), hy = ky + 0.42 * cos(b), hz = kz + 0.42 * sin(b), sy = hy + 0.5 * cos(t), sz = hz - 0.5 * sin(t)
    return pose([.lAnk: q(0.12, 0.08, 0), .rAnk: q(-0.12, 0.08, 0), .lKnee: q(0.13, ky, kz), .rKnee: q(-0.13, ky, kz), .lHip: q(0.1, hy, hz), .rHip: q(-0.1, hy, hz), .lSho: q(0.18, sy, sz), .rSho: q(-0.18, sy, sz)])
}
func squats(_ f: inout Film, _ s: Double = 1, c: Double = 0.8, D: Double = 2.6) { for _ in 0..<3 { for i in 0...45 { f.show(cam(s * sin(Double(i) / 45 * .pi), c: c, D: D)) }; f.show(cam(0, c: c, D: D), 6) } }
var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FEHLER", name); if !ok { bad += 1 } }
func grade(_ c: TechCounter, _ id: String) -> TechGrade? { c.items.first { $0.id == id }?.grade }

let deep = run(.squat, front(1), front(0.05), { front(1 - 0.95 * $0) })
check("Kniebeuge: drei Wiederholungen", deep.reps.count == 3 && deep.done)
check("Kniebeuge: tief und gerade ist gut", deep.items.allSatisfy { $0.grade == .good })
let high = run(.squat, front(1), front(0.5), { front(1 - 0.5 * $0) })
check("Kniebeuge: zu hoch", grade(high, "depth") == .train)
let knee = run(.squat, front(1), front(0.05, inL: 0.25), { front(1 - 0.95 * $0, inL: 0.25 * $0) })
check("Knie links nach innen, rechts gut", grade(knee, "kneeL") == .train && grade(knee, "kneeR") == .good)
check("Satz nennt das linke Knie", TechResult(move: .squat, day: "", items: knee.items).say.1.contains("linkes Knie"))
let mirrored = TechPose(p: deep.reps[0].p.mapValues { TechPoint(x: 1 - $0.x, y: $0.y) })
let mc = run(.squat, TechPose(p: front(1).p.mapValues { TechPoint(x: 1 - $0.x, y: $0.y) }), mirrored, { x in TechPose(p: front(1 - 0.95 * x).p.mapValues { TechPoint(x: 1 - $0.x, y: $0.y) }) })
check("Spiegeln ändert die Knie nicht", mc.done && mc.items.filter { $0.id.hasPrefix("knee") }.allSatisfy { $0.grade == .good })
let small = run(.squat, front(1), front(0.8), { front(1 - 0.2 * $0) })
check("Kleines Wippen zählt nicht", small.reps.isEmpty)
let hinge = run(.hinge, bow(0, back: 0), bow(70, back: 0.08), { bow(70 * $0, back: 0.08 * $0) })
check("Hüfte beugen gut", hinge.reps.count == 3 && hinge.items.count == 3 && hinge.items.allSatisfy { $0.grade == .good })
let stiff = run(.hinge, bow(0, back: 0), bow(38, back: 0), { bow(38 * $0, back: 0) })
check("Hüfte bleibt stehen", grade(stiff, "back") == .train && grade(stiff, "trunk") == .train)
let reach = run(.reach, arm(170), arm(5), { arm(170 - 165 * $0) })
check("Arme oben", reach.reps.count == 3 && reach.items.allSatisfy { $0.grade == .good })
let lean = run(.reach, arm(170), arm(20, lean: 18), { arm(170 - 150 * $0, lean: 18 * $0) })
check("Ausweichen im Rumpf", grade(lean, "lean") == .train && grade(lean, "arms") == .almost)
var none = TechCounter(.squat)
check("Ohne Füße im Bild passiert nichts", none.add(pose([.lHip: (0, 0)]), at: 0) == .none && none.items.isEmpty)

// Fehler vom 2026-12-27: So stellt man sich wirklich vor die Kamera
var walk = Film(.squat)
for i in 0..<30 { walk.show(cam(0, D: 1.6 + 0.04 * Double(i))) }
check("Wer noch zurückgeht, startet nichts", !walk.ready)
walk.show(cam(0, D: 2.8), 20); squats(&walk, D: 2.8)
check("Nach dem Zurückgehen zählt es trotzdem", walk.ready && walk.reps == 3)
var step = Film(.squat)
step.show(cam(0, D: 2.0), 20); for i in 0..<20 { step.show(cam(0, D: 2.0 + 0.04 * Double(i))) }; squats(&step, D: 2.8)
check("Ein Schritt zurück nach dem Start stört nicht", step.reps == 3)
var glitch = Film(.squat)
glitch.show(cam(0), 20)
for i in 0..<90 { glitch.show(i % 20 == 10 ? cam(0.9) : i % 20 < 2 ? cam(1) : cam(0)) }
check("Einzelne Fehlbilder zählen nicht", glitch.ready && glitch.reps == 0)
var lost = Film(.squat)
lost.show(cam(0), 20); lost.show(cam(1), 8); lost.show(pose([:]), 30); lost.show(cam(0), 20)
check("Halb aus dem Bild gelaufen zählt nicht", lost.reps == 0)
for h in [0.1, 0.5, 0.8, 1.2] {
    var a = Film(.squat), b = Film(.squat)
    a.show(cam(0, c: h), 20); squats(&a, c: h)
    b.show(cam(0, c: h), 20); squats(&b, 0.6, c: h)
    check("Kamera \(h) m hoch: waagerecht ist gut, halb hoch nicht", grade(a.c, "depth") == .good && grade(b.c, "depth") != .good && b.reps == 3)
}
check("Sagt, was fehlt", TechMove.squat.missing(pose([.lSho: (0, 1), .rSho: (0, 1), .lHip: (0, 1), .rHip: (0, 1), .lKnee: (0, 1), .rKnee: (0, 1)])) == "Deine Füße fehlen im Bild." && TechMove.squat.missing(cam(0)) == nil)
print(bad == 0 ? "alles ok" : "\(bad) Fehler"); exit(bad == 0 ? 0 : 1)
