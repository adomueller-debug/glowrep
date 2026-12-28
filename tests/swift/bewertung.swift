import Foundation
var fail = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { fail += 1 } }
let now = Date(timeIntervalSince1970: 1_800_000_000)
func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }
check("zweites Training: nein", !ReviewRule.may(trainings: 2, calm: true, last: nil, now: now))
check("drittes Training: ja", ReviewRule.may(trainings: 3, calm: true, last: nil, now: now))
check("Schmerz oder Abbruch: nein", !ReviewRule.may(trainings: 9, calm: false, last: nil, now: now))
check("nach 119 Tagen: nein", !ReviewRule.may(trainings: 9, calm: true, last: ago(119), now: now))
check("nach 120 Tagen: ja", ReviewRule.may(trainings: 9, calm: true, last: ago(120), now: now))
exit(fail == 0 ? 0 : 1)
