// Prüft GlowrepFitAgeMath.swift ohne Xcode. Start: bash tests/swift/fitnessalter.sh
import Foundation

var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FEHLER", name); if !ok { bad += 1 } }
func near(_ a: Double?, _ b: Double, _ e: Double = 0.02) -> Bool { a.map { abs($0 - b) <= e } ?? false }
typealias M = FitAgeMath

check("HR 1,1 ist rund ein Jahr", near(M.years(1.1), 0.95) && M.years(1) == 0)
check("Laborwerte je Jahrzehnt", near(M.norm(25, female: false), 47.6) && near(M.norm(75, female: false), 25.8) && near(M.norm(35, female: true), 30.9) && near(M.norm(29, female: false), 45.76))
check("Formel nach Jurca: 9,46 MET", near(M.formula(age: 45, female: false, bmi: 30, rhr: 70, level: 1), 9.46 * 3.5))
check("Formel nur von 20 bis 70", M.formula(age: 19, female: false, bmi: 22, rhr: 60, level: 1) == nil && M.formula(age: 71, female: true, bmi: 22, rhr: 60, level: 1) == nil)
let levels: [Int] = [(0.0, false), (10, true), (20, true), (60, true), (200, true)].map { M.level(aerobicMinutes: $0.0, active: $0.1) }
check("Bewegungsstufen", levels.elementsEqual([0, 1, 2, 3, 4]))
check("Uhr und Formel gemischt", near(M.combine(watch: 41.6, formula: 46.1), 44.07, 0.05) && M.combine(watch: 41.6, formula: nil) == 41.6 && M.combine(watch: nil, formula: nil) == nil)
check("Durchschnitt ändert nichts", near(M.vo2Years(45.76, age: 29, female: false), 0) && near(M.stepYears(M.usualSteps), 0) && near(M.regularityYears(M.usualRegularity), 0) && M.sleepYears(8) == 0 && M.strengthYears(0) == 0)
check("1 MET mehr ist 1,4 Jahre jünger", near(M.vo2Years(45.76 + 3.5, age: 29, female: false), -1.39))
check("Schritte: mehr ist nie schlechter", stride(from: 0.0, to: 20000, by: 250).allSatisfy { M.stepYears($0 + 250) <= M.stepYears($0) })
check("Regelmäßigkeit: mehr ist nie schlechter", stride(from: 0.0, to: 100, by: 1).allSatisfy { M.regularityYears($0 + 1) <= M.regularityYears($0) })
check("Kraft ab 40 Minuten gleich", near(M.strengthYears(40), -1.63) && M.strengthYears(240) == M.strengthYears(40))
check("6 Stunden Schlaf", near(M.sleepYears(6), 0.58))

let night: [ClosedRange<Double>] = [660...1140]   // 23 bis 7 Uhr
check("immer gleiche Nacht = 100", near(M.regularity(Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, night) })), 100))
check("jeden Tag eine Stunde versetzt", near(M.regularity(Dictionary(uniqueKeysWithValues: (0..<7).map { ($0, $0 % 2 == 0 ? night : [720...1200]) })), 100 - 200 * 120 / 1440, 0.5))
check("Lücken ergeben keinen Wert", M.regularity([0: night, 2: night, 4: night, 6: night, 8: night, 10: night]) == nil)

// Auslöser: 29 Jahre, Uhr misst 41,6 VO2max. Die alte Rechnung sagte 40.
let one: Double = M.vo2Years(41.6, age: 29, female: false)
check("29 Jahre, nur Uhr 41,6: \(M.age(29, years: [one]))", M.age(29, years: [one]) == 31)
let fit: [Double] = [M.vo2Years(44.07, age: 29, female: false), M.stepYears(8000), M.strengthYears(180), M.sleepYears(7.2), M.regularityYears(80)]
check("trainiert, normal geschlafen: \(M.age(29, years: fit))", M.age(29, years: fit) == 28)
let low: [Double] = [M.vo2Years(25, age: 29, female: false), M.stepYears(2000), 0, M.sleepYears(5), M.regularityYears(50)]
let top: [Double] = [M.vo2Years(65, age: 29, female: false), M.stepYears(15000), M.strengthYears(100), 0, M.regularityYears(95)]
check("Grenzfälle bleiben glaubhaft: \(M.age(29, years: low)) und \(M.age(29, years: top))", M.age(29, years: low) <= 50 && M.age(29, years: top) == 18)
exit(bad == 0 ? 0 : 1)
