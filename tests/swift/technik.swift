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
func run(_ m: TechMove, _ up: TechPose, _ turn: TechPose, _ between: (Double) -> TechPose, n: Int = 3) -> TechCounter {
    var c = TechCounter(m)
    _ = c.add(up)
    for _ in 0..<n { for f in stride(from: 0.0, through: 1, by: 0.1) { _ = c.add(between(f)) }; _ = c.add(turn); for f in stride(from: 1.0, through: 0, by: -0.1) { _ = c.add(between(f)) }; _ = c.add(up) }
    return c
}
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
var mc = TechCounter(.squat); _ = mc.add(front(1)); _ = mc.add(mirrored); _ = mc.add(front(1))
check("Spiegeln ändert die Knie nicht", mc.items.filter { $0.id.hasPrefix("knee") }.allSatisfy { $0.grade == .good })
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
check("Ohne Füße im Bild passiert nichts", !none.add(pose([.lHip: (0, 0)])) && none.items.isEmpty)
print(bad == 0 ? "alles ok" : "\(bad) Fehler"); exit(bad == 0 ? 0 : 1)
