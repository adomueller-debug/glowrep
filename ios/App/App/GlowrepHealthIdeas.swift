import SwiftUI
import Charts
import AVFoundation

// Ideen aus Apples neuer Health-App (iOS 27.3), in celados eigenem Stil (Jonas 2026-12-19, Entwurf celado/health-ideen/):
// 3 Fitnessalter mit drei Bereichen (Trends) und 4 Form-Check alle vier Wochen (Plan).
// Tagesform als Wort steht in GlowrepNow.swift, Trainingsnotiz in GlowrepWorkout.swift, Aufgefallen in GlowrepTrendsPage.swift.

// MARK: - Fitnessalter in drei Bereichen: Fitness, Bewegung, Schlaf
// Rechnung in GlowrepFitAgeMath.swift, Quellen in docs/wissen/fitnessalter.md.

struct FitAgeItem: Identifiable {
    let id: String
    let name: String
    let detail: String
    let years: Double?       // plus = älter, minus = jünger, nil = noch keine Daten
}

struct FitAgeArea: Identifiable {
    let id: String
    let items: [FitAgeItem]
    var years: Double? {
        let v: [Double] = items.compactMap(\.years)
        return v.isEmpty ? nil : v.reduce(0, +)
    }
}

struct FitAgeResult {
    let age: Int
    let value: Int
    let areas: [FitAgeArea]
    let hasWatch: Bool       // VO2max der Uhr in den letzten 90 Tagen
    var known: Int { areas.filter { $0.years != nil }.count }
}

@MainActor
enum FitAgeModel {
    private static let weeksKey = "glowrep.fitage.weeks2"   // [Montag: Fitnessalter], neueste Rechnung der Woche

    // Sportarten, die Ausdauer sind. Alles andere (Spaziergang, Ski, Unbekanntes) zählt ab 64 % vom Maximalpuls (ACSM: mittlere Anstrengung).
    private static let endurance: Set<String> = ["joggen", "rad", "wandern", "schwimmen", "rudern", "fussball", "basketball", "handball", "hockey", "tennis", "badminton", "tanzen", "kampfsport", "hiit"]
    private static let strength: Set<String> = ["Kraft", "Core"]
    private static let never: Set<String> = ["Kraft", "Core", "Yoga", "Dehnen"]

    private static func aerobic(_ s: SportSession, hrMax: Double) -> Bool {
        if never.contains(s.name) { return false }
        if endurance.contains(s.sport) || s.name == "Langlauf" { return true }
        return (s.avgHR ?? 0) >= 0.64 * hrMax
    }

    private static func avg(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
    private static func one(_ v: Double) -> String { ProfileEditor.fmt((v * 10).rounded() / 10) }

    private static func whole(_ v: Double) -> String { Int(v.rounded()).formatted(.number.locale(TrendFmt.de)) }

    // Rechnet neu und hält den Wert der Woche fest. nil: Alter fehlt, unter 20 oder weniger als zwei Bereiche mit Daten.
    @discardableResult
    static func refresh(_ engine: GlowrepEngine) async -> FitAgeResult? {
        let coach = GlowrepCoach.shared
        guard let raw = coach.raw, let age = coach.age(), age >= 20 else { return nil }
        let month = TrendsPageData()
        await month.load(engine, days: 30)
        let sport: [SportSession] = await SportStore.shared.period(28)
        let own: [[Any]] = await engine.json("window.GW_SPORT?GW_SPORT.own():[]") as? [[Any]] ?? []
        let areas: [FitAgeArea] = [
            fitness(raw, age: age, female: MuscleFigure.female, sport: sport, trainings: month.done, kg: month.weightNow),
            movement(raw, sport: sport, own: own, trainings: month.done),
            sleep(raw)
        ]
        let hasWatch: Bool = watch(raw) != nil
        guard areas.filter({ $0.years != nil }).count >= 2 else { return nil }
        let value: Int = FitAgeMath.age(age, years: areas.compactMap(\.years))
        var d = UserDefaults.standard.dictionary(forKey: weeksKey) as? [String: Int] ?? [:]
        d[monday(Date())] = value
        UserDefaults.standard.set(d, forKey: weeksKey)
        UserDefaults.standard.removeObject(forKey: "glowrep.fitage.weeks")   // Werte der alten Rechnung, nicht vergleichbar
        return FitAgeResult(age: age, value: value, areas: areas, hasWatch: hasWatch)
    }

    private static func since(_ days: Int) -> String { CoachMath.addDays(GlowrepShared.day(Date()), -days) }
    private static func watch(_ raw: CoachRaw) -> Double? {
        let from = since(90)
        return avg(raw.vo2.filter { $0.key >= from }.map(\.value))
    }

    // Ausdauer: Uhr (Mittel aus 90 Tagen) und Formel aus Ruhepuls, BMI und Bewegung
    private static func fitness(_ raw: CoachRaw, age: Int, female: Bool, sport: [SportSession], trainings: Int, kg: Double?) -> FitAgeArea {
        let from = since(30)
        let rhr: Double? = avg(raw.rhr.filter { $0.key >= from }.map(\.value))
        let bmi: Double? = kg.flatMap { BodyFacts.bmi($0) }
        let minutes: Double = sport.filter { aerobic($0, hrMax: raw.hrMax) }.map(\.minutes).reduce(0, +) / 4
        let level: Int = FitAgeMath.level(aerobicMinutes: minutes, active: trainings + sport.count >= 4)
        var formula: Double?
        if let r = rhr, let b = bmi { formula = FitAgeMath.formula(age: Double(age), female: female, bmi: b, rhr: r, level: level) }
        let w: Double? = watch(raw)
        guard let v = FitAgeMath.combine(watch: w, formula: formula) else {
            var miss: [String] = []
            if rhr == nil { miss.append("Ruhepuls") }
            if BodyFacts.height == nil { miss.append("Größe") }
            if kg == nil { miss.append("Gewicht") }
            let say: String = miss.isEmpty ? "Noch keine Messung der Uhr" : "Es fehlt: \(miss.joined(separator: ", "))"
            return FitAgeArea(id: "Fitness", items: [FitAgeItem(id: "vo2", name: "Ausdauer", detail: say, years: nil)])
        }
        let norm: Double = FitAgeMath.norm(Double(age), female: female)
        let from2: String = w != nil && formula != nil ? "aus Uhr \(one(w ?? 0)) und Formel \(one(formula ?? 0))" : w != nil ? "von der Uhr" : "aus Ruhepuls, BMI und Bewegung"
        let item = FitAgeItem(id: "vo2", name: "Ausdauer", detail: "VO₂max \(one(v)) \(from2), üblich in deinem Alter \(one(norm))",
                              years: FitAgeMath.vo2Years(v, age: Double(age), female: female))
        return FitAgeArea(id: "Fitness", items: [item])
    }

    private static func movement(_ raw: CoachRaw, sport: [SportSession], own: [[Any]], trainings: Int) -> FitAgeArea {
        let from = since(28), today = GlowrepShared.day(Date())
        // Heute ist noch nicht vorbei; Tage unter 500 Schritten lag das iPhone herum
        let days: [Double] = raw.steps.filter { $0.key >= from && $0.key < today && $0.value >= 500 }.map(\.value)
        let steps: Double? = days.count >= 7 ? avg(days) : nil
        let stepSay: String = steps.map { "\(whole($0)) am Tag, üblich \(whole(FitAgeMath.usualSteps))" } ?? "Noch zu wenige Tage"
        // celados Trainings haben oft Beginn und Ende, sonst zählt jedes 45 Minuten
        let start: Double = (Date().timeIntervalSince1970 - 28 * 86400) * 1000
        let times: [Double] = own.compactMap { t -> Double? in
            guard t.count == 2, let a = (t[0] as? NSNumber)?.doubleValue, let b = (t[1] as? NSNumber)?.doubleValue, b > a, a >= start else { return nil }
            return min(180, (b - a) / 60000)
        }
        let mine: Double = times.isEmpty ? Double(trainings) * 45 : times.reduce(0, +)
        let other: Double = sport.filter { strength.contains($0.name) }.map(\.minutes).reduce(0, +)
        let week: Double = (mine + other) / 4
        let power = FitAgeItem(id: "kraft", name: "Krafttraining", detail: "\(Int(week.rounded())) Minuten pro Woche, volle Wirkung ab 40", years: FitAgeMath.strengthYears(week))
        return FitAgeArea(id: "Bewegung", items: [FitAgeItem(id: "schritte", name: "Schritte", detail: stepSay, years: steps.map(FitAgeMath.stepYears)), power])
    }

    // Nur gemessene Nächte der letzten 30 Tage
    private static func sleep(_ raw: CoachRaw) -> FitAgeArea {
        let from = since(30)
        let nights: [CoachNight] = raw.nights.filter { $0.key >= from && !$0.value.manual && $0.value.asleep >= 120 }.map(\.value)
        let hours: Double? = nights.count >= 7 ? avg(nights.map { $0.asleep / 60 }) : nil
        var days: [Int: [ClosedRange<Double>]] = [:]
        let cal = Calendar.current
        for n in nights {
            guard let noon = GlowrepShared.date(CoachMath.addDays(n.day, -1), time: "12:00") else { continue }
            let nr: Int = cal.dateComponents([.day], from: Date(timeIntervalSince1970: 0), to: noon).day ?? 0
            let asleep: [CoachStage] = n.stages.filter { $0.kind != .awake }
            let parts: [(Date, Date)] = asleep.isEmpty ? [(n.bed, n.wake)] : asleep.map { ($0.from, $0.to) }
            days[nr] = parts.filter { $0.1 > $0.0 }.map { p in p.0.timeIntervalSince(noon) / 60 ... p.1.timeIntervalSince(noon) / 60 }
        }
        let sri: Double? = nights.count >= 7 ? FitAgeMath.regularity(days) : nil
        let long: String = hours.map { "\(one($0)) Stunden im Schnitt, ab 7 ist es genug" } ?? "Noch zu wenige gemessene Nächte"
        let even: String = sri.map { "\(Int($0.rounded())) von 100, üblich \(Int(FitAgeMath.usualRegularity))" } ?? "Noch zu wenige Nächte hintereinander"
        return FitAgeArea(id: "Schlaf", items: [
            FitAgeItem(id: "dauer", name: "Schlafdauer", detail: long, years: hours.map(FitAgeMath.sleepYears)),
            FitAgeItem(id: "zeiten", name: "Feste Schlafzeiten", detail: even, years: sri.map(FitAgeMath.regularityYears))
        ])
    }

    // Der Punkt, der dich am meisten älter macht, sonst Ausdauer
    static func lever(_ r: FitAgeResult) -> String {
        let all: [FitAgeItem] = r.areas.flatMap(\.items)
        let worst: FitAgeItem? = all.filter { ($0.years ?? 0) >= 0.3 }.max { ($0.years ?? 0) < ($1.years ?? 0) }
        switch worst?.id {
        case "schritte": return "Mehr Schritte im Alltag. Schon 2.000 mehr am Tag machen einen Unterschied."
        case "dauer": return "Geh eine halbe Stunde früher ins Bett, bis du auf sieben Stunden kommst."
        case "zeiten": return "Geh jeden Tag ungefähr zur gleichen Zeit schlafen und steh zur gleichen Zeit auf, auch am Wochenende."
        case "vo2": return "Ein bis drei Stunden Ausdauer pro Woche, zum Beispiel laufen, Rad fahren oder schwimmen. Krafttraining allein hebt die Ausdauer kaum."
        default:
            return r.hasWatch ? "Weiter so. Am meisten Luft nach oben ist fast immer bei der Ausdauer."
                : "Geh ab und zu 20 Minuten zügig draußen mit der Apple Watch. Dann schätzt sie deine Ausdauer und das Fitnessalter wird genauer."
        }
    }

    static var history: [(String, Int)] {
        (UserDefaults.standard.dictionary(forKey: weeksKey) as? [String: Int] ?? [:]).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    static var current: Int? { history.last?.1 }
    // Wert einer bestimmten Woche (Montag), nil ohne Rechnung in dieser Woche
    static func value(week: String) -> Int? { (UserDefaults.standard.dictionary(forKey: weeksKey) as? [String: Int])?[week] }

    static func monday(_ d: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2
        let m = cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
        return GlowrepShared.day(m)
    }
}

struct FitAgePage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var result: FitAgeResult?
    @State private var ready = false
    @State private var askHeight = false
    @State private var heightText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if let r = result { content(r) } else if ready { empty } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .alert("Wie groß bist du in cm?", isPresented: $askHeight) {
            TextField("175", text: $heightText).keyboardType(.decimalPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") {
                if let v = ProfileEditor.num(heightText), v >= 100, v <= 230 { BodyFacts.setHeight(v); Task { await load() } }
            }
        } message: { Text("Deine Größe bleibt auf diesem iPhone.") }
        .trendPage("Fitnessalter")
        .task(id: "\(engine.ready)-\(coach.today?.updated.timeIntervalSince1970 ?? 0)") {
            guard engine.ready else { return }
            await load()
        }
    }

    private func load() async {
        result = await FitAgeModel.refresh(engine)
        ready = true
    }

    @ViewBuilder private func content(_ r: FitAgeResult) -> some View {
        PageSay(fact: "Dein Körper ist etwa wie mit \(r.value).", meaning: meaning(r))
        hero(r)
        tiles
        NoteTile(title: "Was am meisten bringt", text: FitAgeModel.lever(r))
        ForEach(r.areas) { a in
            HomeSectionTitle(text: a.id)
            RowCard(a.items) { i in
                LineRow(title: i.name, sub: i.detail) { Text(Self.say(i.years)).font(.subheadline).foregroundStyle(.secondary).fixedSize() }
            }
        }
        if !r.hasWatch {
            Button("Ausdauerwert aus Health freigeben") { Task { await coach.askAgain(); await load() } }.buttonStyle(PlainLinkStyle())
        }
        heightButton
        SmallPrint("Grobe Schätzung, kein medizinischer Befund. Große Studien zeigen, wie stark Ausdauer, Schritte, Krafttraining und Schlaf mit der Lebenserwartung zusammenhängen. celado rechnet das in Jahre um und zählt sie zu deinem Alter. Null heißt: wie der Durchschnitt, ohne Krafttraining. Die Werte überschneiden sich teilweise.")
    }

    @ViewBuilder private var empty: some View {
        if let a = coach.age(), a < 20 {
            PageSay(fact: "Das Fitnessalter gibt es ab 20.", meaning: "Für Jüngere fehlen passende Vergleichswerte.")
        } else {
            PageSay(fact: "Dein Fitnessalter ist noch offen.", meaning: "celado braucht dein Alter und eine Woche mit Schritten, Schlaf oder Ruhepuls aus Apple Health.")
            Button("Zugriff auf Health prüfen") { Task { await coach.askAgain(); await load() } }.buttonStyle(NowPrimaryStyle())
            heightButton
        }
    }

    @ViewBuilder private var heightButton: some View {
        if BodyFacts.height == nil {
            Button("Größe eintragen") { askHeight = true }.buttonStyle(PlainLinkStyle())
        }
    }

    // „−1,4 Jahre“; unter einem Zehntel ist es der Durchschnitt
    private static func say(_ y: Double?) -> String {
        guard let y else { return "noch offen" }
        let v: Double = (abs(y) * 10).rounded() / 10
        if v == 0 { return "±0" }
        return "\(y > 0 ? "+" : "−")\(ProfileEditor.fmt(v))\u{00A0}\(v == 1 ? "Jahr" : "Jahre")"
    }

    private func meaning(_ r: FitAgeResult) -> String {
        let d = r.age - r.value
        if d == 0 { return "Genau so alt wie im Ausweis." }
        let n: String = abs(d) == 1 ? "Ein Jahr" : "\(CountWord.of(abs(d), start: true)) Jahre"
        return "\(n) \(d > 0 ? "jünger" : "älter") als im Ausweis."
    }

    private func hero(_ r: FitAgeResult) -> some View {
        let note: String = r.known == 3 ? "Grobe Schätzung aus drei Bereichen" : "Erst zwei von drei Bereichen, noch ungenau"
        return VStack(alignment: .leading, spacing: 1) {
            ValueText(value: "\(r.value)", unit: "Jahre", size: 40)
            Text(note).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            FitAgeScale(age: r.age, value: r.value).frame(height: 48).padding(.top, 14)
        }
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Fitnessalter \(r.value) Jahre, du bist \(r.age). \(note)")
    }

    @ViewBuilder private var tiles: some View {
        let h: [Double] = FitAgeModel.history.suffix(12).map { Double($0.1) }
        let pulse: [Double] = CoachHistory.shared.series(.rhr).suffix(14).map(\.v)
        HomeTileRow {
            if let p = pulse.last {
                ValueTile(value: "\(Int(p.rounded()))", label: "Ruhepuls") { MiniLine(values: pulse).frame(height: 40) }
            }
            if h.count >= 2, let l = h.last {
                ValueTile(value: "\(Int(l))", unit: "Jahre", label: "Verlauf") { MiniLine(values: h).frame(height: 40) }
            }
        }
    }
}

// Linie von jung nach alt: Fitnessalter als großer Punkt, echtes Alter als kleiner
struct FitAgeScale: View {
    let age: Int
    let value: Int
    var body: some View {
        GeometryReader { g in
            let lo: Double = Double(age - 15), hi: Double = Double(age + 15)
            let w: CGFloat = g.size.width - 18
            let ya: CGFloat = 9 + w * CGFloat((min(hi, max(lo, Double(age))) - lo) / (hi - lo))
            let yv: CGFloat = 9 + w * CGFloat((min(hi, max(lo, Double(value))) - lo) / (hi - lo))
            let near: Bool = abs(ya - yv) < 58
            ZStack(alignment: .topLeading) {
                Capsule().fill(HomeTile.track).frame(height: 5).offset(y: 7)
                Circle().fill(Color.secondary).frame(width: 11, height: 11).position(x: ya, y: 9.5)
                Circle().fill(Glow.ink).frame(width: 18, height: 18).position(x: yv, y: 9.5)
                Text("\(value), du").font(.footnote).foregroundStyle(.secondary).fixedSize().position(x: min(w - 14, max(24, yv)), y: 36)
                if !near { Text("\(age)").font(.footnote).foregroundStyle(.secondary).fixedSize().position(x: ya, y: 36) }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Form-Check alle vier Wochen (Plan)

struct FormCheckEntry: Identifiable, Equatable {
    let d: String
    var push: Int?        // Liegestütze am Stück
    var squat: Int?       // tiefe Kniebeuge: 2 tief mit Fersen unten, 1 Fersen heben sich, 0 nicht ganz tief
    var balance: Int?     // Einbeinstand in Sekunden
    var plank: Int?       // Unterarmstütz in Sekunden
    var id: String { d }

    init(d: String, push: Int? = nil, squat: Int? = nil, balance: Int? = nil, plank: Int? = nil) {
        self.d = d; self.push = push; self.squat = squat; self.balance = balance; self.plank = plank
    }
    init?(_ o: [String: Any]) {
        guard let d = o["d"] as? String else { return nil }
        func n(_ k: String) -> Int? { (o[k] as? NSNumber)?.intValue }
        self.init(d: d, push: n("p"), squat: n("s"), balance: n("b"), plank: n("k"))
    }
    var js: String {
        func v(_ x: Int?) -> String { x.map(String.init) ?? "null" }
        return "{d:\(jsString(d)),p:\(v(push)),s:\(v(squat)),b:\(v(balance)),k:\(v(plank))}"
    }

    static let squatWords = ["nicht ganz tief", "Fersen heben", "tief, Fersen unten"]
    static func text(_ i: Int, _ e: FormCheckEntry?) -> String {
        guard let e else { return "–" }
        switch i {
        case 0: return e.push.map { "\($0)" } ?? "–"
        case 1: return e.squat.map { squatWords[max(0, min(2, $0))] } ?? "–"
        case 2: return e.balance.map { "\($0) Sek." } ?? "–"
        default: return e.plank.map { "\($0) Sek." } ?? "–"
        }
    }
}

enum FormCheckTest: Int, CaseIterable, Identifiable {
    case push, squat, balance, plank
    var id: Int { rawValue }
    var name: String { ["Liegestütze", "Tiefe Kniebeuge", "Einbeinstand", "Unterarmstütz"][rawValue] }
    var how: String {
        switch self {
        case .push: return "So viele saubere Liegestütze wie möglich am Stück. Körper gerade, Brust bis kurz über den Boden. Auf den Knien zählt auch, dann jedes Mal gleich."
        case .squat: return "Füße schulterbreit, Arme nach vorn. Geh so tief wie möglich in die Hocke und halte kurz. Bleiben die Fersen am Boden?"
        case .balance: return "Auf einem Bein stehen, Augen offen, Hände an der Hüfte. Starte die Uhr und stoppe, sobald der andere Fuß den Boden berührt. Höchstens 60 Sekunden."
        case .plank: return "Unterarme unter den Schultern, Körper eine gerade Linie. Starte die Uhr und stoppe, wenn die Hüfte absinkt."
        }
    }
    var timed: Bool { self == .balance || self == .plank }
    var cap: Int { self == .balance ? 60 : 300 }
}

@MainActor
final class FormCheckData: ObservableObject {
    @Published var entries: [FormCheckEntry] = []
    @Published var week = 0
    @Published var span = 0
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("(function(){var g=goalWeek(today());return {w:g.w||0,span:g.span||0,fc:S.profile.fc||[]};})()") as? [String: Any] else { loaded = true; return }
        week = (o["w"] as? NSNumber)?.intValue ?? 0
        span = (o["span"] as? NSNumber)?.intValue ?? 0
        entries = (o["fc"] as? [[String: Any]] ?? []).compactMap(FormCheckEntry.init).sorted { $0.d < $1.d }
        loaded = true
    }

    var last: FormCheckEntry? { entries.last }
    // Fällig: Woche 1, 5, 9 … des Plans, oder der letzte Check ist 4 Wochen her (bzw. es gab noch keinen)
    var due: Bool {
        let today = GlowrepShared.day(Date())
        if let l = last { return l.d <= CoachMath.addDays(today, -26) }
        return true
    }
    var checkWeeks: [Int] { span > 0 ? stride(from: 1, through: span, by: 4).map { $0 } : [] }
    var nextWeek: Int? { checkWeeks.first { $0 >= week } }
    var number: Int { entries.count + 1 }

    func save(_ e: FormCheckEntry, _ engine: GlowrepEngine) {
        entries.removeAll { $0.d == e.d }
        entries.append(e)
        entries.sort { $0.d < $1.d }
        engine.saveProfile("S.profile.fc=(S.profile.fc||[]).filter(function(x){return x.d!==\(jsString(e.d));}).concat([\(e.js)])")
    }
}

// Karte auf dem Plan: Weg mit den Check-Wochen, letzter Stand, Knopf zum Starten
struct FormCheckCard: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = FormCheckData()
    @State private var running = false

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: "Form-Check")
            VStack(alignment: .leading, spacing: 12) {
                Text(data.entries.isEmpty ? "Vier kurze Tests zu Hause, etwa 10 Minuten. Alle vier Wochen wiederholt, siehst du, wie du fitter wirst." : status)
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if data.span > 1 { path }
                if !data.entries.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(FormCheckTest.allCases) { t in
                            if t.rawValue > 0 { Divider() }
                            HStack(alignment: .firstTextBaseline) {
                                Text(t.name).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text(FormCheckEntry.text(t.rawValue, data.last)).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 12)
                        }
                    }
                }
            }
            .modifier(TileBack())
            Button(data.due ? "Form-Check starten" : "Jetzt testen") { running = true }.buttonStyle(SoftButtonStyle())
        }
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
        .fullScreenCover(isPresented: $running) {
            FormCheckFlow(last: data.last, number: data.number) { e in data.save(e, engine) }
        }
    }

    private var status: String {
        if data.due { return "Zeit für Check \(data.number). Hier steht dein letztes Ergebnis." }
        if let n = data.nextWeek, n > data.week { return "Der nächste ist in Woche \(n) dran." }
        if let l = data.last { return "Der nächste ist ab \(TrendFmt.date(CoachMath.addDays(l.d, 28), "d. MMMM")) dran." }
        return ""
    }

    // Plan-Wochen als Strich-Weg, die Check-Wochen als Kreise (erledigte gefüllt)
    private var path: some View {
        let weeks = data.span
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                ForEach(1...weeks, id: \.self) { w in
                    if data.checkWeeks.contains(w) {
                        Circle().strokeBorder(Glow.ink, lineWidth: 2)
                            .background(Circle().fill(w < data.week || (w == data.week && !data.due) ? Glow.ink : Color.clear))
                            .frame(width: 14, height: 14)
                    } else {
                        Capsule().fill(w <= data.week ? Glow.ink : Color(.systemGray5)).frame(height: 5).frame(maxWidth: .infinity)
                    }
                }
            }
            Text("Woche \(min(data.week, weeks)) von \(weeks)" + (data.checkWeeks.contains { (1...weeks).contains($0) } ? ", Kreise sind Form-Checks" : "")).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Woche \(data.week) von \(weeks), Form-Check in den Wochen \(data.checkWeeks.map(String.init).joined(separator: ", "))")
    }
}

// Geführter Ablauf: ein Test nach dem anderen, das iPhone sagt an, Zeit-Tests mit Stoppuhr
struct FormCheckFlow: View {
    let last: FormCheckEntry?
    let number: Int
    let done: (FormCheckEntry) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var entry = FormCheckEntry(d: GlowrepShared.day(Date()))
    @State private var count = 10
    @State private var squat: Int?
    @State private var start: Date?
    @State private var seconds = 0
    @AppStorage("glowrep.formcheck.voice") private var voice = true
    @State private var speaker = AVSpeechSynthesizer()

    private var test: FormCheckTest? { FormCheckTest(rawValue: step) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                if let t = test {
                    MeterBar(share: Double(step + 1) / Double(FormCheckTest.allCases.count))
                        .accessibilityElement().accessibilityLabel("Test \(step + 1) von 4")
                    PageSay(fact: "\(t.name).", meaning: t.how, size: 24)
                    if let l = last { SmallPrint("Letztes Mal: \(FormCheckEntry.text(t.rawValue, l))") }
                    Spacer(minLength: 10)
                    input(t)
                    Spacer(minLength: 10)
                    Button { next(t) } label: { Text(step == 3 ? "Fertig" : "Weiter") }
                        .buttonStyle(NowPrimaryStyle())
                        .disabled(!ready(t)).opacity(ready(t) ? 1 : 0.4)
                } else {
                    resultView
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Form-Check \(number)").inlineBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(test == nil ? "Schließen" : "Abbrechen") { stopVoice(); dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { voice.toggle(); if !voice { stopVoice() } } label: {
                        Image(systemName: voice ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    }
                    .accessibilityLabel(voice ? "Ansage aus" : "Ansage an")
                }
            }
        }
        .onAppear { if let p = last?.push { count = p }; say(0) }
    }

    @ViewBuilder private func input(_ t: FormCheckTest) -> some View {
        switch t {
        case .push:
            HStack(spacing: 24) {
                round("minus") { count = max(0, count - 1) }
                Text("\(count)").scaledFont(size: 64, weight: .semibold).monospacedDigit()
                    .frame(minWidth: 110).contentTransition(.numericText())
                round("plus") { count += 1 }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) Liegestütze")
            .accessibilityAdjustableAction { d in count = d == .increment ? count + 1 : max(0, count - 1) }
        case .squat:
            RowCard(data: [2, 1, 0], id: \.self) { v in
                Button { squat = v } label: {
                    LineRow(title: ["Nicht ganz tief", "Tief, aber Fersen heben sich", "Tief, Fersen bleiben unten"][v]) { PickMark(on: squat == v) }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(squat == v ? .isSelected : [])
            }
        case .balance, .plank:
            TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
                let s = start.map { min(t.cap, Int(ctx.date.timeIntervalSince($0))) } ?? seconds
                VStack(spacing: 16) {
                    Text("\(s)\u{00A0}s").scaledFont(size: 64, weight: .semibold).monospacedDigit()
                        .contentTransition(.numericText())
                    Button {
                        if let st = start { seconds = min(t.cap, Int(Date().timeIntervalSince(st))); start = nil; say(-2) }
                        else { seconds = 0; start = Date(); say(-1) }
                    } label: {
                        Text(start == nil ? (seconds > 0 ? "Noch einmal" : "Uhr starten") : "Stopp")
                    }
                    .buttonStyle(SoftButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .onChange(of: s) { _, v in if start != nil && v >= t.cap { seconds = t.cap; start = nil; say(-2) } }
            }
        }
    }

    private func round(_ sf: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: sf).font(.title2.weight(.bold)).frame(width: 64, height: 64)
                .foregroundStyle(Glow.ink).background(HomeTile.button, in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
    }

    private func ready(_ t: FormCheckTest) -> Bool {
        switch t {
        case .push: return true
        case .squat: return squat != nil
        default: return start == nil && seconds > 0
        }
    }

    private func next(_ t: FormCheckTest) {
        switch t {
        case .push: entry.push = count
        case .squat: entry.squat = squat
        case .balance: entry.balance = seconds
        case .plank: entry.plank = seconds
        }
        seconds = 0; start = nil
        withAnimation(.smooth) { step += 1 }
        if step >= 4 { done(entry); say(-3) } else { say(step) }
    }

    private var resultView: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageSay(fact: "Form-Check geschafft.", meaning: last == nil ? "Dein Startpunkt steht. In vier Wochen siehst du, was sich getan hat." : "In vier Wochen geht es weiter.")
            VStack(spacing: 0) {
                ForEach(FormCheckTest.allCases) { t in
                    if t.rawValue > 0 { Divider() }
                    HStack(alignment: .firstTextBaseline) {
                        Text(t.name).font(.subheadline.weight(.semibold)).fixedSize()
                        Spacer(minLength: 8)
                        if last != nil {
                            Text(FormCheckEntry.text(t.rawValue, last)).font(.subheadline).foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        Text(FormCheckEntry.text(t.rawValue, entry)).font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 11)
                }
            }
            .padding(.horizontal, 16)
            .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            Spacer()
            Button("Fertig") { dismiss() }.buttonStyle(NowPrimaryStyle())
        }
    }

    // Ansagen: Test-Name + Anleitung, Start/Stopp der Uhr, Ende
    private func say(_ i: Int) {
        guard voice else { return }
        let text: String
        switch i {
        case -1: text = "Los."
        case -2: text = "Stopp. \(seconds) Sekunden."
        case -3: text = "Geschafft. Dein Form-Check ist gespeichert."
        default: guard let t = FormCheckTest(rawValue: i) else { return }; text = "\(t.name). \(t.how)"
        }
        stopVoice()
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "de-DE")
        speaker.speak(u)
    }
    private func stopVoice() { if speaker.isSpeaking { speaker.stopSpeaking(at: .immediate) } }
}
