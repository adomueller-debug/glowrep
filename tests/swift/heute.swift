// Prüft FlowMatch in GlowrepFlowSay.swift. Start: bash tests/swift/heute.sh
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
exit(bad == 0 ? 0 : 1)
