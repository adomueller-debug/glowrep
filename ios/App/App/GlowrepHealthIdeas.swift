import SwiftUI
import Charts

// Ideen aus Apples neuer Health-App (iOS 27.3), in celados eigenem Stil (Jonas 2026-12-19, Entwurf celado/health-ideen/):
// 3 Fitnessalter mit drei Bereichen (Trends). Der Form-Check steht in GlowrepForm.swift.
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
                LineRow(title: i.name, sub: i.detail) { Text(Self.say(i.years)).font(.subheadline).foregroundStyle(Glow.sub).fixedSize() }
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
            Text(note).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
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
                Text("\(value), du").font(.footnote).foregroundStyle(Glow.sub).fixedSize().position(x: min(w - 14, max(24, yv)), y: 36)
                if !near { Text("\(age)").font(.footnote).foregroundStyle(Glow.sub).fixedSize().position(x: ya, y: 36) }
            }
        }
        .accessibilityHidden(true)
    }
}
