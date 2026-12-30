// Prüft NotePlan in GlowrepNotePlan.swift. Start: bash tests/swift/mitteilungen.sh
import Foundation

var bad = 0
func check<T: Equatable>(_ name: String, _ got: T, _ want: T) {
    if got != want { bad += 1 }
    print(got == want ? "ok  " : "FAIL", name, got == want ? "" : "\n     ist:  \(got)\n     soll: \(want)")
}
func at(_ t: String, _ day: Int = 4) -> Date {   // 4.1.2027 = Montag
    let p = t.split(separator: ":").map { Int($0)! }
    return Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: day, hour: p[0], minute: p[1]))!
}
func supp(_ n: String, _ t: String, _ dose: String = "", day: Int = 4) -> NoteSupp {
    NoteSupp(id: n, name: n, dose: dose, day: NotePlan.day(at(t, day)), time: t, at: at(t, day))
}
func train(_ t: String, _ title: String = "Ganzkörper", own: Bool = true) -> NoteTrain {
    NoteTrain(day: "2027-01-04", title: title, count: 6, minutes: 55, at: at(t), own: own)
}
func bed(_ remind: String, _ b: String, _ min: Double = 480) -> NoteBed { NoteBed(day: "2027-01-04", remind: at(remind), bed: at(b), minutes: min) }
func plan(_ x: NoteInput, now: String = "6:00", told: Set<String> = []) -> [Note] { NotePlan.build(x, now: at(now), told: told) }
func short(_ l: [Note]) -> [String] { l.map { "\(NotePlan.clock($0.at)) \($0.title) | \($0.body)" } }
let nb = "\u{00A0}"

let evening = NoteInput(supps: ["Magnesium", "Zink", "Omega 3", "Vitamin D", "Glycin"].map { supp($0, "21:00") } + [supp("Ashwagandha", "21:30")],
                        beds: [bed("22:00", "22:30")])
let one = plan(evening)
check("Abend wie im Entwurf: eine statt drei", short(one), ["21:00 Supplemente, dann ins Bett | 6 sind jetzt dran. Leg dich um 22:30 hin, dann schläfst du 8\(nb)Stunden."])
check("Abhaken gilt für alle Zeiten der Mitteilung", one[0].supps.map(\.key).last, "Ashwagandha_21:30")
check("nach dem Senden kommt nichts davon noch einmal", plan(evening, now: "21:10", told: Set(one[0].told)), [])
check("vorher abgehakt: Schlafenszeit kommt allein", short(plan(NoteInput(beds: [bed("22:00", "22:30", 460)]))), ["22:00 Bald ins Bett | Leg dich um 22:30 hin, dann schläfst du rund 7,5\(nb)Stunden."])
check("Morgen", short(plan(NoteInput(supps: ["Kreatin", "Magnesiumcitrat", "Omega 3 Fischöl Kapseln", "Vitamin D", "Zink"].map { supp($0, "08:00") }))),
      ["8:00 5 Supplemente am Morgen | Kreatin, Magnesiumcitrat und 3 weitere."])
check("Namen kürzen", NotePlan.names(["Kreatin", "Vitamin D", "Zink", "Eisen", "Jod"].map { supp($0, "08:00") }, 34), "Kreatin, Vitamin D und 3 weitere")
check("genau eins übrig", NotePlan.names(["Kreatin", "Vitamin D", "Magnesiumcitrat"].map { supp($0, "08:00") }, 35), "Kreatin, Vitamin D und ein weiteres")
check("ein Supplement mit und ohne Menge", short(plan(NoteInput(supps: [supp("Kreatin", "08:00", "5 g"), supp("Zink", "12:30")]))), ["8:00 Kreatin | 5 g, jetzt nehmen.", "12:30 Zink | Zeit, es zu nehmen."])
check("31 Minuten Abstand bleiben zwei", plan(NoteInput(supps: [supp("A", "08:00"), supp("B", "08:31")])).count, 2)
check("dichte Kette zählt ab der ersten", plan(NoteInput(supps: [supp("A", "08:00"), supp("B", "08:25"), supp("C", "08:50")])).map(\.supps.count), [2, 1])

check("Training mit eigener Uhrzeit", short(plan(NoteInput(trains: [train("16:30")]))), ["16:00 Ganzkörper um 16:30 | 6 Übungen, etwa 55 Minuten."])
check("Training ohne eigene Uhrzeit nennt keine", short(plan(NoteInput(trains: [train("16:30", own: false)]))), ["16:30 Heute: Ganzkörper | 6 Übungen, etwa 55 Minuten."])
check("langer Name", short(plan(NoteInput(trains: [train("16:30", "Oberkörper, Brust und Schultern")]))), ["16:00 Training um 16:30 | Oberkörper, Brust und Schultern. 6 Übungen, etwa 55 Minuten."])
check("Supplement vor dem Training", short(plan(NoteInput(supps: [supp("Kreatin", "16:15")], trains: [train("16:30")]))), ["16:15 Kreatin, Training um 16:30 | Kreatin. Danach Ganzkörper."])
check("Supplement kurz nach Beginn: Training früher", short(plan(NoteInput(supps: [supp("Eiweiß", "17:00")], trains: [train("16:30")]))).map { String($0.prefix(5)) }, ["15:30", "17:00"])
check("Training schon angekündigt", plan(NoteInput(trains: [train("16:30")]), now: "15:00", told: ["train.2027-01-04.16:30"]), [])
check("auf später verschoben: neue Erinnerung", plan(NoteInput(trains: [train("19:00")]), now: "16:10", told: ["train.2027-01-04.16:30"]).count, 1)
check("spätes Training: Schlafenszeit rückt nach hinten", plan(NoteInput(trains: [train("20:30")], beds: [bed("21:00", "21:45")])).map { NotePlan.clock($0.at) }, ["20:00", "21:30"])
check("passt nicht mehr: Schlafenszeit fällt weg", plan(NoteInput(trains: [train("21:00")], beds: [bed("21:00", "21:30")])).map(\.target), [.train])
check("Supplement nach dem Hinlegen kommt mit der Schlafenszeit", short(plan(NoteInput(supps: [supp("Zink", "22:45")], beds: [bed("22:00", "22:30")]))), ["22:00 Zink, dann ins Bett | Eins ist jetzt dran. Leg dich um 22:30 hin, dann schläfst du 8\(nb)Stunden."])

check("Rückblick allein", short(plan(NoteInput(week: at("18:00")))), ["18:00 Dein Wochenrückblick ist da | Schau dir an, wie deine Woche lief."])
check("Rückblick hängt sich an", short(plan(NoteInput(supps: [supp("A", "19:00"), supp("B", "19:00")], beds: [bed("20:00", "20:30")], week: at("18:00")))),
      ["19:00 Supplemente, dann ins Bett | 2 sind jetzt dran. Leg dich um 20:30 hin. Dein Wochenrückblick ist da."])
check("Rückblick wartet nach dem Training", plan(NoteInput(trains: [train("18:00")], week: at("18:00"))).map { NotePlan.clock($0.at) }, ["17:30", "19:00"])
check("Plan geht weiter, mit den Supplementen", short(plan(NoteInput(supps: [supp("Kreatin", "08:00", "5 g")], back: at("9:00")))), ["8:00 Kreatin | 5 g, jetzt nehmen. Dein Plan geht heute weiter."])

// Viele zufällige Tage: Abstand, Längen, kein Supplement geht verloren, nichts doppelt
var seed: UInt64 = 7
func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
let pool = ["Kreatin", "Magnesiumbisglycinat Komplex Forte", "Zink", "Omega 3 Fischöl", "Vitamin D3 und K2 Tropfen mit Kokosöl", "Eisen", "  ", String(repeating: "Lang", count: 40)]
var gaps = 0, lost = 0, long = 0, twice = 0, most = 0
for _ in 0..<10000 {
    var x = NoteInput()
    for i in 0..<rnd(8) { let t = String(format: "%02d:%02d", 6 + rnd(17), rnd(12) * 5); x.supps.append(NoteSupp(id: "s\(i)", name: pool[rnd(pool.count)], dose: rnd(2) == 0 ? "" : "400 mg", day: "2027-01-04", time: t, at: at(t))) }
    if rnd(3) > 0 { x.trains = [train(String(format: "%02d:%02d", 7 + rnd(14), rnd(4) * 15), rnd(2) == 0 ? "Beine" : "Ganzkörper und Rumpf mit viel Zug", own: rnd(2) == 0)] }
    if rnd(4) > 0 { let m = 20 * 60 + 30 + rnd(120), w = rnd(7) * 15; x.beds = [NoteBed(day: "2027-01-04", remind: at("0:00").addingTimeInterval(Double(m - w) * 60), bed: at("0:00").addingTimeInterval(Double(m) * 60), minutes: 480)] }
    if rnd(3) == 0 { x.week = at("18:00") }
    if rnd(5) == 0 { x.back = at("9:00") }
    let r = plan(x, now: "5:00")
    if r.flatMap(\.supps).count != x.supps.count { lost += 1 }
    let t = r.flatMap(\.told); if Set(t).count != t.count { twice += 1 }
    for n in r { most = max(most, n.body.count); if n.title.count > 30 || n.body.count > 125 || n.title.isEmpty || n.body.isEmpty { long += 1; if long < 4 { print(n) } } }
    for (a, b) in zip(r, r.dropFirst()) where b.at.timeIntervalSince(a.at) < 90 * 60 && (a.supps.isEmpty || b.supps.isEmpty) { gaps += 1; if gaps < 4 { print(short(r)) } }
}
check("10000 Tage: 90 Minuten Abstand, außer zwischen Supplementen", gaps, 0)
check("10000 Tage: kein Supplement verloren", lost, 0)
check("10000 Tage: nichts doppelt", twice, 0)
check("10000 Tage: Texte kurz genug (längster: \(most))", long, 0)
print(bad == 0 ? "alles ok" : "\(bad) Fehler"); exit(bad == 0 ? 0 : 1)
