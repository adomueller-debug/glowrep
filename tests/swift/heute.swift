// Prüft FlowMatch und DayOrder in GlowrepFlowSay.swift. Start: bash tests/swift/heute.sh
import Foundation

func act(_ k: String, _ sp: String, done: Bool = true) -> FlowItem { FlowItem(["k": k, "kind": "act", "sp": sp, "n": sp, "done": done])! }
let train = FlowItem(["k": "train", "kind": "train", "n": "Ganzkörper", "done": true])!
var bad = 0
func check(_ name: String, _ items: [FlowItem], _ sports: [String], _ planned: [String: Int], _ extra: [Int]) {
    let r = FlowMatch.split(items, sports)
    let ok = r.planned == planned && r.extra == extra
    if !ok { bad += 1 }
    print(ok ? "ok  " : "FAIL", name, ok ? "" : "\(r)")
}
check("Ski geplant, Lauf ungeplant", [act("ski", "ski")], ["ski", "joggen"], ["ski": 0], [1])
check("Training geplant, Lauf ungeplant", [train], ["joggen"], [:], [0])
check("Ruhetag mit Lauf", [], ["joggen"], [:], [0])
check("zweimal Ski, einmal geplant", [act("ski", "ski")], ["ski", "ski"], ["ski": 0], [1])
check("zweimal Rad geplant und aufgezeichnet", [act("rad", "rad"), act("rad:b", "rad")], ["rad", "rad"], ["rad": 0, "rad:b": 1], [])
check("von Hand abgehakt, nichts aufgezeichnet", [act("yoga", "yoga")], [], [:], [])
check("noch offen: Aufzeichnung bleibt sichtbar", [act("ski", "ski", done: false)], ["ski"], [:], [0])
check("„Andere“ gehört zu keinem Punkt", [act("andere", "andere")], ["andere"], [:], [0])

// Reihenfolge auf der Achse: Kennungen nach Rang, „jetzt“ dazwischen
func item(_ k: String, _ kind: String, slot: String = "", time: String? = nil, done: Bool = false, at: Int? = nil) -> FlowItem {
    var o: [String: Any] = ["k": k, "kind": kind, "sp": k, "n": k, "t": slot, "done": done]
    o["time"] = time; o["at"] = at
    return FlowItem(o)!
}
func order(_ name: String, _ items: [FlowItem], starts: [String: Int] = [:], minute: Int, _ want: [String]) {
    var r = DayOrder.ranks(items, starts: starts, minute: minute)
    r["jetzt"] = DayOrder.rank(minute, DayOrder.now)
    let got: [String] = r.sorted { $0.value < $1.value }.map(\.key)
    if got != want { bad += 1 }
    print(got == want ? "ok  " : "FAIL", name, got == want ? "" : "\(got)")
}
let ski = item("ski", "act", slot: "m"), kraft = item("train", "train", slot: "n"), reha = item("reha", "reha", slot: "d")
order("morgens: erst Ski, dann Training, dann Reha", [ski, kraft, reha], minute: 480, ["jetzt", "ski", "train", "reha"])
order("abends noch offen: Reihenfolge bleibt", [ski, kraft, reha], minute: 1300, ["jetzt", "ski", "train", "reha"])
order("Ski gemacht, Training offen", [item("ski", "act", slot: "m", done: true), kraft], starts: ["ski": 570], minute: 800, ["ski", "jetzt", "train"])
order("Training mit Uhrzeit verpasst", [item("train", "train", time: "18:00")], minute: 1200, ["train", "jetzt"])
order("Uhrzeit später", [item("train", "train", time: "18:00")], minute: 600, ["jetzt", "train"])
order("fertiges Training steht, wo es war", [item("train", "train", time: "18:00", done: true, at: 540), item("yoga", "act", time: "10:00", done: true)], minute: 700, ["train", "yoga", "jetzt"])
order("früher abgehakt als geplant", [item("yoga", "act", time: "19:00", done: true)], minute: 700, ["yoga", "jetzt"])
for (m, w) in [(5, nil), (20, "Seit 20\u{00A0}Minuten offen"), (75, "Seit 1\u{00A0}Stunde offen"), (130, "Seit 2\u{00A0}Stunden offen")] as [(Int, String?)] where DayOrder.late(m) != w { bad += 1; print("FAIL late", m) }
if DayOrder.clock(485) != "8:05" || DayOrder.minutes("08:05") != 485 { bad += 1; print("FAIL Uhrzeit") }
exit(bad == 0 ? 0 : 1)
