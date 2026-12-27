// Prüft GlowrepFormMath.swift ohne Xcode. Start: bash tests/swift/form.sh
// Eine räumliche Figur wird mit einer Kamera in Höhe c und Abstand D abgebildet, `yaw` dreht sie aus der reinen Seitenansicht.
import Foundation

func rad(_ g: Double) -> Double { g * .pi / 180 }
struct V { var x = 0.0, y = 0.0, z = 0.0 }       // x nach vorn (Blickrichtung), y nach oben, z zur Seite
struct Cam { var c = 0.8, D = 2.6, yaw = 0.0, noise = 0.0 }
var seed: UInt64 = 88172645463325252
func rnd() -> Double { var a = 0.0; for _ in 0..<12 { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; a += Double(seed % 100000) / 100000 }; return a - 6 }

func shoot(_ j: [FormJoint: V], _ k: Cam) -> FormPose {
    var q = FormPose()
    for (n, v) in j {
        let a = rad(k.yaw), x = v.x * cos(a) - v.z * sin(a), z = v.x * sin(a) + v.z * cos(a), d = k.D + z
        q.p[n] = FormPoint(x: 0.3 + 0.75 * x / d + rnd() * k.noise, y: 0.5 + 0.75 * (v.y - k.c) / d + rnd() * k.noise, c: n.rawValue.hasPrefix("r") ? 0.9 : 0.6)
    }
    return q
}
func both(_ p: [(FormJoint, FormJoint, V, Double)]) -> [FormJoint: V] {
    var o: [FormJoint: V] = [:]
    for (l, r, v, w) in p { o[r] = V(x: v.x, y: v.y, z: -w); o[l] = V(x: v.x, y: v.y, z: w) }     // rechts ist nah
    return o
}
// Kniebeuge: Winkel des Oberschenkels gegen die Senkrechte, Neigung des Rumpfs
func squat(_ th: Double, lean: Double? = nil) -> [FormJoint: V] {
    let s = th / 90, ank = V(y: 0.08), knee = V(x: 0.44 * sin(rad(30 * s)), y: 0.08 + 0.44 * cos(rad(30 * s)))
    let hip = V(x: knee.x - 0.42 * sin(rad(th)), y: knee.y + 0.42 * cos(rad(th))), l = rad(lean ?? 38 * s)
    let sho = V(x: hip.x + 0.5 * sin(l), y: hip.y + 0.5 * cos(l))
    return both([(.lAnk, .rAnk, ank, 0.12), (.lKnee, .rKnee, knee, 0.13), (.lHip, .rHip, hip, 0.1), (.lSho, .rSho, sho, 0.18), (.lElb, .rElb, V(x: sho.x + 0.1, y: sho.y - 0.25), 0.2), (.lWri, .rWri, V(x: sho.x + 0.25, y: sho.y - 0.1), 0.1)])
}
func hinge(_ t: Double, knee kn: Double = 160) -> [FormJoint: V] {
    let s = min(1, t / 70), b = rad((180 - kn) * s), ank = V(y: 0.08), knee = V(x: 0.44 * sin(b * 0.4), y: 0.08 + 0.44 * cos(b * 0.4))
    let hip = V(x: knee.x - 0.42 * sin(b * 0.6), y: knee.y + 0.42 * cos(b * 0.6)), sho = V(x: hip.x + 0.5 * sin(rad(t)), y: hip.y + 0.5 * cos(rad(t)))
    return both([(.lAnk, .rAnk, ank, 0.12), (.lKnee, .rKnee, knee, 0.12), (.lHip, .rHip, hip, 0.1), (.lSho, .rSho, sho, 0.18), (.lElb, .rElb, V(x: sho.x, y: sho.y - 0.28), 0.2), (.lWri, .rWri, V(x: sho.x, y: sho.y - 0.53), 0.2)])
}
// Liegestütz: Winkel im Ellenbogen, Unterarm senkrecht. sag senkt (minus) oder hebt die Hüfte in Metern
func push(_ e: Double, sag: Double = 0) -> [FormJoint: V] {
    let u = rad(180 - e), sho = V(x: 1.35, y: 0.25 + 0.28 * cos(u)), ank = V(y: 0.08), k = 0.31, h = 0.64
    func on(_ f: Double, _ d: Double) -> V { V(x: ank.x + (sho.x - ank.x) * f, y: ank.y + (sho.y - ank.y) * f + d) }
    let elb = V(x: sho.x - 0.28 * sin(u), y: 0.25)
    return both([(.lAnk, .rAnk, ank, 0.1), (.lKnee, .rKnee, on(k, sag * 0.4), 0.1), (.lHip, .rHip, on(h, sag), 0.1), (.lSho, .rSho, sho, 0.18), (.lElb, .rElb, elb, 0.22), (.lWri, .rWri, V(x: elb.x, y: 0), 0.2)])
}
// Schulterdrücken von vorn: 0 Hände neben der Schulter, 1 ganz oben; el = Ellenbogen am höchsten Punkt, lean = seitlich geneigt. z ist die Breite
func press(_ s: Double, el: Double = 172, lean: Double = 0) -> [FormJoint: V] {
    var o = both([(.lAnk, .rAnk, V(y: 0.08), 0.12), (.lKnee, .rKnee, V(x: 0.02, y: 0.5), 0.12), (.lHip, .rHip, V(y: 0.93), 0.1)])
    let t = rad(lean * s), e = 50 + (el - 50) * s, up = rad(20 + (150 - 20) * s)
    for (sho, elb, wri, w) in [(FormJoint.lSho, FormJoint.lElb, FormJoint.lWri, 1.0), (.rSho, .rElb, .rWri, -1.0)] {
        let a = V(y: 0.93 + 0.5 * cos(t), z: 0.18 * w + 0.5 * sin(t)), b = V(y: a.y - 0.28 * cos(up), z: a.z + w * 0.28 * sin(up)), f = up + rad(180 - e)
        o[sho] = a; o[elb] = b; o[wri] = V(y: b.y - 0.25 * cos(f), z: b.z + w * 0.25 * sin(f))
    }
    return o
}

// 30 Bilder je Sekunde wie in der App
struct Film {
    var track: [FormSample] = [], t = 0.0, cam = Cam(), smooth = FormSmooth(), live: FormCounter
    init(_ k: FormKind, _ c: Cam = Cam()) { cam = c; live = FormCounter(k, left: false) }
    mutating func show(_ j: [FormJoint: V], _ sec: Double = 1.0 / 30) { raw(sec) { shoot(j, $0) } }
    mutating func raw(_ sec: Double, _ q: (Cam) -> FormPose) {
        for _ in 0..<max(1, Int((sec * 30).rounded())) { t += 1.0 / 30; let p = q(cam); track.append(FormSample(t: t, q: p)); _ = live.add(smooth.add(p), at: t) }
    }
    // Runter, kurz halten, hoch, kurz stehen
    mutating func rep(_ down: Double = 1.8, _ up: Double = 1.0, _ f: @escaping (Double) -> [FormJoint: V], back: ((Double) -> [FormJoint: V])? = nil) {
        let a = Int(down * 30), b = Int(up * 30)
        for i in 1...a { show(f(0.5 - 0.5 * cos(.pi * Double(i) / Double(a)))) }
        show(f(1), 0.15)
        for i in 1...b { show((back ?? f)(0.5 + 0.5 * cos(.pi * Double(i) / Double(b)))) }
        show(f(0), 0.4)
    }
    func set(_ k: FormKind) -> FormSet {
        let left = FormSide.left(track.map(\.q))
        return FormSet(id: "2026-12-27T18:00:00", ex: "x", name: "X", kind: k, kg: 24, reps: FormCounter.all(track, k, left: left), left: left)
    }
}
var bad = 0
func check(_ name: String, _ ok: Bool, _ note: String = "") { print(ok ? "ok  " : "FEHLER", name, ok ? "" : note); if !ok { bad += 1 } }

// MARK: Kniebeuge
var a = Film(.squat); a.show(squat(3), 1)
for i in 0..<8 { a.rep { squat(3 + (i < 6 ? 84.0 : 60.0) * $0) } }
let A = a.set(.squat)
check("Acht Wiederholungen, sechs sauber", A.reps.count == 8 && A.ok == 6 && a.live.reps.count == 8, "\(A.reps.map { ($0.n, $0.faults) })")
check("Satz wie im Entwurf", A.say == ("Sechs von acht waren sauber.", "Zum Schluss fehlte dir die Tiefe."), "\(A.say)")
check("Zeile Tiefe", A.items[0].text == "Ab der siebten zu hoch" && A.items[0].ok == 6, "\(A.items)")
check("Rat fürs nächste Mal", A.next.hasPrefix("Bleib bei 24\u{00A0}kg und hör nach sechs sauberen auf."), A.next)
check("Beste ist sauber, schwächste nicht", A.best?.clean == true && (A.worst?.n ?? 0) >= 7)
check("Tempo etwa zwei Sekunden", abs(FormMath.median(A.reps.map(\.lower)) - 1.4) < 0.45, "\(A.reps.map(\.lower))")
check("Umkehrpunkt liegt in der Wiederholung", A.reps.allSatisfy { $0.start < $0.turn && $0.turn < $0.end })
for c in [0.1, 0.5, 0.8, 1.2] { for y in [-20.0, 0, 20] {
    var g = Film(.squat, Cam(c: c, D: 2.6, yaw: y, noise: 0.003)), h = Film(.squat, Cam(c: c, D: 2.6, yaw: y, noise: 0.003))
    g.show(squat(3), 1); h.show(squat(3), 1)
    for _ in 0..<3 { g.rep { squat(3 + 85 * $0) }; h.rep { squat(3 + 62 * $0) } }
    let u = g.set(.squat), v = h.set(.squat)
    check("Kamera \(c) m, \(Int(y)) Grad gedreht: tief ist gut, 65 Grad nicht", u.reps.count == 3 && u.ok == 3 && v.reps.count == 3 && v.ok == 0, "\(u.reps.map { ($0.share, $0.faults) }) \(v.reps.map { ($0.share, $0.faults) })")
} }
var r = Film(.squat); r.show(squat(3), 1)
for _ in 0..<3 { r.rep(1.8, 1.0, { squat(3 + 84 * $0) }, back: { squat(3 + 84 * $0, lean: 38 * $0 + 60 * $0 * (1 - $0) * 2.2) }) }
check("Hüfte kommt zuerst hoch", r.set(.squat).main == .rise, "\(r.set(.squat).reps.map(\.faults))")
var fast = Film(.squat); fast.show(squat(3), 1); for _ in 0..<4 { fast.rep(0.8, 0.7) { squat(3 + 84 * $0) } }
check("Schnell runter ist ein Hinweis, kein Fehler", fast.set(.squat).ok == 4 && fast.set(.squat).items.last?.ok == 0 && fast.set(.squat).say.1.contains("Zeit"), "\(fast.set(.squat).reps.map { ($0.lower, $0.faults) })")

// MARK: Fehlbilder und Störungen
var gl = Film(.squat); gl.show(squat(3), 1)
for i in 0..<120 { gl.show(i % 25 == 10 ? squat(85) : squat(3)) }
check("Einzelne Fehlbilder zählen nicht", gl.live.reps.isEmpty && gl.set(.squat).reps.isEmpty)
var lost = Film(.squat); lost.show(squat(3), 1); lost.show(squat(85), 0.6); lost.raw(2) { _ in FormPose() }; lost.show(squat(3), 1)
check("Halb aus dem Bild gelaufen zählt nicht", lost.live.reps.isEmpty)
var wip = Film(.squat); wip.show(squat(3), 1); for _ in 0..<3 { wip.rep(0.6, 0.6) { squat(3 + 22 * $0) } }
check("Kleines Wippen zählt nicht", wip.set(.squat).reps.isEmpty)
for s in [0.004, 0.007] {
    var n = Film(.squat, Cam(noise: s)); n.show(squat(3), 1); for _ in 0..<8 { n.rep { squat(3 + 87 * $0) } }
    check("Verrauschte Punkte (\(s)): acht sauber", n.set(.squat).reps.count == 8 && n.set(.squat).ok >= 7, "\(n.set(.squat).reps.map(\.faults))")
}

// MARK: Kreuzheben, Liegestütz, Drücken
func three(_ k: FormKind, _ f: @escaping (Double) -> [FormJoint: V]) -> FormSet { var x = Film(k, Cam(c: k == .push ? 0.3 : 0.8, yaw: k == .press ? 90 : 0, noise: 0.002)); x.show(f(0), 1); for _ in 0..<3 { x.rep(1.8, 1.0, f) }; return x.set(k) }
let h1 = three(.hinge) { hinge(2 + 72 * $0) }, h2 = three(.hinge) { hinge(2 + 42 * $0) }, h3 = three(.hinge) { hinge(2 + 72 * $0, knee: 112) }
check("Kreuzheben sauber", h1.reps.count == 3 && h1.ok == 3, "\(h1.reps.map { ($0.share, $0.faults) })")
check("Kreuzheben zu aufrecht", h2.reps.count == 3 && h2.main == .depth, "\(h2.reps.map { ($0.share, $0.faults) })")
check("Kreuzheben mit zu viel Knie", h3.main == .knee, "\(h3.reps.map { ($0.share, $0.faults) })")
let p1 = three(.push) { push(172 - 87 * $0) }, p2 = three(.push) { push(172 - 62 * $0) }, p3 = three(.push) { push(172 - 87 * $0, sag: -0.16) }, p4 = three(.push) { push(172 - 87 * $0, sag: 0.24) }
check("Liegestütz sauber", p1.reps.count == 3 && p1.ok == 3, "\(p1.reps.map { ($0.share, $0.faults) })")
check("Halber Liegestütz", p2.reps.count == 3 && p2.main == .depth, "\(p2.reps.map { ($0.share, $0.faults) })")
check("Hüfte hängt", p3.main == .sag, "\(p3.reps.map(\.faults))")
check("Hüfte zu hoch", p4.main == .pike, "\(p4.reps.map(\.faults))")
let o1 = three(.press) { press($0) }, o2 = three(.press) { press($0, el: 135) }, o3 = three(.press) { press($0, lean: 18) }
check("Drücken sauber", o1.reps.count == 3 && o1.ok == 3, "\(o1.reps.map { ($0.share, $0.faults) })")
check("Arme nicht gestreckt", o2.reps.count == 3 && o2.main == .depth, "\(o2.reps.map { ($0.share, $0.faults) })")
check("Rumpf weicht zur Seite aus", o3.reps.count == 3 && o3.main == .lean, "\(o3.reps.map(\.faults))")

// MARK: Aufstellen
func gate(_ v: FormView, _ l: [(Double, FormPose)]) -> [FormSetup] {
    var g = FormGate(v), t = 0.0, out: [FormSetup] = []
    for (sec, q) in l { for _ in 0..<Int(sec * 30) { t += 1.0 / 30; let e = g.add(q, at: t); if out.last != e { out.append(e) } } }
    return out
}
var noFeet = shoot(squat(3), Cam()); noFeet.p[.lAnk] = nil; noFeet.p[.rAnk] = nil
check("Schritt für Schritt", gate(.side, [(0.3, FormPose()), (0.5, noFeet), (0.5, shoot(squat(3), Cam(yaw: 90))), (1.2, shoot(squat(3), Cam()))]) == [.person, .back, .turn, .hold, .ready],
      "\(gate(.side, [(0.3, FormPose()), (0.5, noFeet), (0.5, shoot(squat(3), Cam(yaw: 90))), (1.2, shoot(squat(3), Cam()))]))")
check("Zu weit weg", gate(.side, [(0.3, shoot(squat(3), Cam(D: 6)))]) == [.closer])
var w = FormGate(.side), started = false
for i in 0..<60 { if w.add(shoot(squat(3), Cam(D: 1.9 + 0.02 * Double(i))), at: Double(i) / 30) == .ready { started = true } }
check("Wer noch zurückgeht, startet nichts", !started)
check("Langhantel schräg von vorn", gate(.slant, [(0.5, shoot(squat(3), Cam())), (1.2, shoot(squat(3), Cam(yaw: 30)))]) == [.front, .hold, .ready], "\(gate(.slant, [(0.5, shoot(squat(3), Cam())), (1.2, shoot(squat(3), Cam(yaw: 30)))]))")
for y in [25.0, 35] {
    var g = Film(.squat, Cam(yaw: y, noise: 0.003)), h = Film(.hinge, Cam(yaw: y, noise: 0.003))
    g.show(squat(3), 1); h.show(hinge(2), 1)
    for _ in 0..<3 { g.rep { squat(3 + 85 * $0) }; h.rep { hinge(2 + 72 * $0) } }
    check("Schräg \(Int(y)) Grad: Kniebeuge und Kreuzheben sauber", g.set(.squat).ok == 3 && h.set(.hinge).ok == 3, "\(g.set(.squat).reps.map(\.faults)) \(h.set(.hinge).reps.map { ($0.share, $0.faults) })")
}
// Wie im Probevideo: eine Hand springt oben zum Kopf
var jump = Film(.push, Cam(c: 0.3)); func hop(_ s: Double) -> [FormJoint: V] { var j = push(172 - 87 * s); if s < 0.15 { j[.rWri] = V(x: 1.45, y: 0.45, z: -0.2) }; return j }
jump.show(hop(0), 1); for _ in 0..<3 { jump.rep { hop($0) } }
check("Falsche Hand im Liegestütz stört nicht", jump.set(.push).ok == 3 && jump.set(.push).reps.count == 3, "\(jump.set(.push).reps.map { ($0.share, $0.faults) })")
check("Von vorn für das Gleichgewicht", gate(.front, [(0.2, shoot(squat(3), Cam())), (1.2, shoot(squat(3), Cam(yaw: 90)))]).last == .ready)
check("Im Liegen", gate(.lying, [(1.2, shoot(push(172), Cam(c: 0.3)))]).last == .ready && gate(.lying, [(0.2, shoot(squat(3), Cam()))]) == [.pose])

// MARK: Halten
func stand(_ up: Double) -> [FormJoint: V] { var j = squat(3); j[.lAnk]!.y += up; j[.lKnee]!.y += up * 0.6; return j }
var e1 = FormHold(.balance, cap: 60), log: [FormHoldEvent] = [], tt = 0.0
func hold(_ sec: Double, _ q: FormPose) { for _ in 0..<Int(sec * 30) { tt += 1.0 / 30; let e = e1.add(q, at: tt); if e != .none { log.append(e) } } }
let fr = Cam(yaw: 90)
hold(1, shoot(stand(0), fr)); hold(24, shoot(stand(0.25), fr)); hold(1, shoot(stand(0), fr))
check("Einbeinstand 24 Sekunden", log == [.start, .stop] && abs(e1.seconds(at: tt) - 24) < 0.4 && e1.leftUp, "\(log) \(e1.seconds(at: tt))")
e1 = FormHold(.balance, cap: 60); log = []; tt = 0; hold(70, shoot(stand(0.25), fr))
check("Höchstens 60 Sekunden", log == [.start, .stop] && e1.seconds(at: tt) == 60)
let low = Cam(c: 0.3)
e1 = FormHold(.plank, cap: 300); log = []; tt = 0; hold(40, shoot(push(172), low)); hold(3, shoot(push(172, sag: -0.3), low))
check("Unterarmstütz: warnt, dann Stopp", log == [.start, .warn, .stop] && abs(e1.seconds(at: tt) - 40) < 0.4, "\(log) \(e1.seconds(at: tt))")
e1 = FormHold(.plank, cap: 300); log = []; tt = 0; hold(20, shoot(push(172), low)); hold(3, FormPose())
check("Aufgestanden und weg beendet", log == [.start, .stop] && abs(e1.seconds(at: tt) - 20) < 0.2)

// MARK: Person und Ausschnitt
let me = shoot(squat(3), Cam(D: 3)); var other = shoot(squat(3), Cam(D: 1.6)); for j in other.p.keys { other.p[j]!.x += 0.35 }
check("Größte Person, solange niemand feststeht", FormPick.choose([me, other], near: nil) == other)
check("Danach bleibt es dieselbe", FormPick.choose([other, me], near: shoot(squat(12), Cam(D: 3))) == me && FormPick.choose([other], near: me) == nil)
let cr = FormCrop.make([me], ratio: 0.5625, width: 330, height: 400), mx = me.hip!.x * cr.scale + cr.x
func inside(_ c: FormCrop, _ q: FormPose, _ w: Double, _ h: Double) -> Bool { q.p.values.allSatisfy { let x = $0.x * c.scale + c.x, y = (1 - $0.y) * c.scale + c.y; return x > 0 && x < w && y > 0 && y < h } }
check("Ausschnitt zeigt den ganzen Körper, Mensch in der Mitte", inside(cr, me, 330, 400) && abs(mx - 165) < 60, "\(cr) \(mx)")
let big = shoot(squat(3), Cam(D: 1.75))
check("Auch wer nah steht, behält die Füße", inside(FormCrop.make([big], ratio: 0.5625, width: 330, height: 400), big, 330, 400))
let tr = FormTrack(l: a.track, ratio: 0.5625)
check("Haltung zum Zeitpunkt", tr.at(5.01) == a.track.min { abs($0.t - 5.01) < abs($1.t - 5.01) }?.q && tr.at(9999) == nil)
var walk = a; walk.cam.yaw = 90; walk.show(squat(3), 0.5); walk.rep { squat(3 + 85 * $0) }
check("Zur Kamera gedreht zählt nicht", walk.set(.squat).reps.count == 8, "\(walk.set(.squat).reps.count)")
var A2 = A; A2.drop(7)
check("Wiederholung streichen", A2.reps.map(\.n) == Array(1...7) && A2.say.0 == "Sechs von sieben waren sauber.")

// MARK: Worte
check("Stelle im Satz", FormWord.place([7, 8], 8) == "Ab der siebten" && FormWord.place([3], 8) == "Bei der dritten" && FormWord.place([2, 5], 8) == "Bei 2 und 5" && FormWord.place([1, 2], 2) == "Jedes Mal" && FormWord.place([8], 8) == "Bei der letzten")
check("Leerer Satz", FormSet(id: "", ex: "", name: "", kind: .squat, reps: [], left: true).say.0 == "Keine Wiederholung erkannt.")
check("Jede Art hat Ansage und Tipp", FormKind.allCases.allSatisfy { k in FormFault.allCases.allSatisfy { !FormWord.cue($0, k).isEmpty && !FormWord.tip($0, k).isEmpty } })
print(bad == 0 ? "alles ok" : "\(bad) Fehler"); exit(bad == 0 ? 0 : 1)
