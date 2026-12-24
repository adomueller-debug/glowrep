import SwiftUI
import Charts
import AVFoundation

// Ideen aus Apples neuer Health-App (iOS 27.3), in celados eigenem Stil (Jonas 2026-12-19, Entwurf celado/health-ideen/):
// 3 Fitnessalter mit fünf Bereichen (Trends) und 4 Form-Check alle vier Wochen (Plan).
// Tagesform als Wort steht in GlowrepNow.swift, Trainingsnotiz in GlowrepWorkout.swift, Aufgefallen in GlowrepTrendsPage.swift.

// MARK: - Fitnessalter

struct FitArea: Identifiable {
    let id: String
    let name: String
    let tone: Int?           // 1 stark, 0 im Mittel, -1 ausbaufähig, nil noch keine Daten
    let detail: String
    var word: String { tone.map { $0 > 0 ? "stark" : $0 == 0 ? "im Mittel" : "ausbaufähig" } ?? "noch offen" }
    var frac: Double { tone.map { $0 > 0 ? 0.85 : $0 == 0 ? 0.55 : 0.28 } ?? 0 }
}

struct FitAgeResult {
    let age: Int
    let value: Int
    let precise: Bool        // mit Ausdauerwert (VO2max) der Watch
    let areas: [FitArea]
    let lever: String
}

@MainActor
enum FitAgeModel {
    static let weeksKey = "glowrep.fitage.weeks"   // [Montag: Fitnessalter], einmal pro Woche festgehalten

    // Durchschnittliche VO2max nach Alter, grob nach den Normwerten der HUNT-Fitness-Studie (Nes et al. 2013)
    static func norm(_ age: Double, female: Bool) -> Double { female ? 40 - 0.27 * (age - 20) : 48 - 0.32 * (age - 20) }

    static func compute(strengthPct: Double?, done: Int, need: Int) -> FitAgeResult? {
        let coach = GlowrepCoach.shared
        guard let raw = coach.raw, let age = raw.age, age >= 16 else { return nil }
        let a = Double(age)
        func avg(_ v: [Double]) -> Double? { v.isEmpty ? nil : v.reduce(0, +) / Double(v.count) }
        let vo2 = raw.vo2.sorted { $0.key < $1.key }.last?.value
        let today = GlowrepShared.day(Date())
        let from14 = CoachMath.addDays(today, -14), from30 = CoachMath.addDays(today, -30)
        let rhr = avg(raw.rhr.filter { $0.key >= from14 }.map(\.value))
        let t = coach.today
        let sleep = avg((t?.sleep.long ?? []).filter { $0.day >= from30 }.map { Double($0.value) })
        let rec = avg((t?.recovery.long ?? []).filter { $0.day >= from30 }.map { Double($0.value) })
        let ratio = need > 0 ? Double(done) / Double(need) : nil

        // Grundwert: Alter, bei dem deine VO2max dem Durchschnitt entspricht (sonst dein echtes Alter)
        var base = a
        if let v = vo2 {
            let slope = raw.female ? 0.27 : 0.32, n20 = raw.female ? 40.0 : 48.0
            base = min(a + 15, max(a - 15, 20 + (n20 - v) / slope))
        }
        var adj = 0.0
        if let r = rhr { adj += r < 55 ? -1.5 : r < 60 ? -0.5 : r > 75 ? 2 : r > 70 ? 1 : 0 }
        if let s = sleep { adj += s >= 80 ? -1 : s >= 70 ? -0.5 : s < 55 ? 1 : 0 }
        if let q = ratio { adj += q >= 0.8 ? -1 : q < 0.5 ? 1 : 0 }
        if let k = strengthPct, k >= 3 { adj -= 0.5 }
        if let r = rec { adj += r >= 67 ? -0.5 : r < 34 ? 0.5 : 0 }
        let value = Int(min(a + 20, max(max(18, a - 20), base + adj)).rounded())

        func tone(_ v: Double?, good: Double, mid: Double) -> Int? { v.map { $0 >= good ? 1 : $0 >= mid ? 0 : -1 } }
        let vRatio = vo2.map { $0 / norm(a, female: raw.female) }
        let areas = [
            FitArea(id: "kraft", name: "Kraft", tone: tone(strengthPct, good: 3, mid: 0),
                    detail: strengthPct.map { "In 3 Monaten \($0 >= 0 ? "+" : "−")\(Int(abs($0).rounded())) % bei deinen Übungen" } ?? "Noch zu wenige Trainings"),
            FitArea(id: "ausdauer", name: "Ausdauer", tone: tone(vRatio, good: 1.1, mid: 0.9),
                    detail: vo2.map { "VO2max \(ProfileEditor.fmt(($0 * 10).rounded() / 10)), Schnitt in deinem Alter \(Int(norm(a, female: raw.female).rounded()))" } ?? "Keine Messung der Apple Watch"),
            FitArea(id: "erholung", name: "Erholung", tone: tone(rec, good: 67, mid: 34),
                    detail: rec.map { "Erholung im Schnitt \(Int($0.rounded())) in 30 Tagen" } ?? "Noch keine Werte"),
            FitArea(id: "schlaf", name: "Schlaf", tone: tone(sleep, good: 80, mid: 65),
                    detail: sleep.map { "Schlafwert im Schnitt \(Int($0.rounded())) in 30 Tagen" } ?? "Noch keine Werte"),
            FitArea(id: "rhythmus", name: "Regelmäßigkeit", tone: tone(ratio, good: 0.8, mid: 0.5),
                    detail: need > 0 ? "\(done) von \(need) geplanten Trainings in 30 Tagen" : "Noch kein Plan")
        ]
        return FitAgeResult(age: age, value: value, precise: vo2 != nil, areas: areas, lever: lever(areas, hasVO2: vo2 != nil))
    }

    private static func lever(_ areas: [FitArea], hasVO2: Bool) -> String {
        let order = ["ausdauer", "rhythmus", "schlaf", "kraft", "erholung"]
        let weak = order.compactMap { id in areas.first { $0.id == id } }
        let pick = weak.first { $0.tone == -1 } ?? weak.first { $0.tone == 0 }
        switch pick?.id {
        case "ausdauer":
            return hasVO2 ? "Zwei lockere Ausdauer-Einheiten pro Woche, zum Beispiel 30 Minuten zügig gehen oder Rad fahren. Das hebt deinen Ausdauerwert am stärksten."
                : "Geh ab und zu 20 Minuten zügig draußen mit der Apple Watch. Dann schätzt sie deinen Ausdauerwert und das Fitnessalter wird genauer."
        case "rhythmus": return "Halte deine geplanten Trainings ein. Regelmäßigkeit bringt mehr als einzelne harte Einheiten."
        case "schlaf": return "Geh eine halbe Stunde früher ins Bett. Mehr Schlaf senkt den Ruhepuls und hebt die Erholung."
        case "kraft": return "Steigere bei deinen Hauptübungen das Gewicht, sobald alle Sätze klappen."
        case "erholung": return "Plane nach harten Tagen einen leichten Tag ein, zum Beispiel Yoga oder einen Spaziergang."
        default: return "Weiter so. Halte deinen Rhythmus, dann bleibt dein Fitnessalter niedrig."
        }
    }

    // Einmal pro Woche festhalten (Montag als Schlüssel). Angezeigt wird der Wert der Woche, damit er nicht täglich springt.
    static func weekly(_ r: FitAgeResult) -> Int {
        let mon = monday(Date())
        var d = UserDefaults.standard.dictionary(forKey: weeksKey) as? [String: Int] ?? [:]
        if let v = d[mon] { return v }
        d[mon] = r.value
        UserDefaults.standard.set(d, forKey: weeksKey)
        return r.value
    }

    static var history: [(String, Int)] {
        (UserDefaults.standard.dictionary(forKey: weeksKey) as? [String: Int] ?? [:]).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    static var current: Int? { (UserDefaults.standard.dictionary(forKey: weeksKey) as? [String: Int])?[monday(Date())] ?? history.last?.1 }

    static func monday(_ d: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2
        let m = cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
        return GlowrepShared.day(m)
    }
}

struct FitAgePage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @StateObject private var long = TrendsPageData()     // 3 Monate: Kraft
    @StateObject private var month = TrendsPageData()    // 30 Tage: Regelmäßigkeit
    @State private var result: FitAgeResult?
    @State private var shown: Int?
    @State private var ready = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Fitnessalter", sub: "Schätzung, jeden Montag neu")
                if let r = result, let v = shown {
                    hero(r, v)
                    areas(r)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Am meisten bringt dir jetzt").font(.subheadline.weight(.semibold))
                        Text(r.lever).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    if !r.precise {
                        Button("Ausdauerwert aus Health freigeben") { Task { await coach.askAgain(); compute() } }
                            .glowStyle(prominent: false)
                    }
                    historyChart
                    Text("Geschätzt aus Ausdauer (VO2max der Apple Watch), Ruhepuls, Schlaf, Erholung, Kraft und Regelmäßigkeit, angelehnt an das Fitnessalter der HUNT-Studie (Nes et al. 2013). Kein medizinischer Befund.")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if ready {
                    Text("Für dein Fitnessalter braucht celado dein Geburtsdatum aus Apple Health und Werte deiner Apple Watch.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Zugriff auf Health prüfen") { Task { await coach.askAgain(); compute() } }
                        .glowStyle(prominent: false)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(16)
        }
        .trendPage("Fitnessalter")
        .task(id: engine.ready) {
            guard engine.ready else { return }
            await long.load(engine, days: 90)
            await month.load(engine, days: 30)
            compute()
        }
    }

    private func compute() {
        result = FitAgeModel.compute(strengthPct: long.strengthPct, done: month.done, need: month.need)
        if let r = result { shown = FitAgeModel.weekly(r) }
        ready = true
    }

    private func hero(_ r: FitAgeResult, _ v: Int) -> some View {
        let hist = FitAgeModel.history
        let cutoff = CoachMath.addDays(FitAgeModel.monday(Date()), -84)
        let old = hist.last { $0.0 <= cutoff } ?? (hist.count >= 2 ? hist[hist.count - 2] : nil)
        let since = old.map { o -> String in o.0 <= cutoff ? "Vor 3 Monaten \(o.1)." : "Letzte Woche \(o.1)." } ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text("\(v)").font(.system(size: 72, weight: .heavy, design: .rounded)).monospacedDigit().fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Jahre").font(.headline)
                    Text("Du bist \(r.age). \(since)").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            FitAgeScale(age: r.age, value: v)
                .frame(height: 44)
            if !r.precise {
                Text("Ohne Ausdauerwert der Apple Watch ungenauer.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Fitnessalter \(v) Jahre, du bist \(r.age)")
    }

    private func areas(_ r: FitAgeResult) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(r.areas.enumerated()), id: \.element.id) { i, a in
                if i > 0 { Divider().padding(.leading, 16) }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(a.name).font(.subheadline.weight(.semibold)).fixedSize()
                        Spacer(minLength: 8)
                        Text(a.word).font(.subheadline.weight(.semibold)).foregroundStyle(color(a.tone)).fixedSize()
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(.systemGray5))
                            Capsule().fill(color(a.tone)).frame(width: g.size.width * a.frac)
                        }
                    }
                    .frame(height: 5)
                    Text(a.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 11).padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder private var historyChart: some View {
        let h = FitAgeModel.history.suffix(26)
        if h.count >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Verlauf").font(.subheadline.weight(.semibold))
                Chart(Array(h), id: \.0) { p in
                    LineMark(x: .value("Woche", GlowrepShared.date(p.0, time: "12:00") ?? Date()), y: .value("Jahre", p.1))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(Glow.onSoft)
                    PointMark(x: .value("Woche", GlowrepShared.date(p.0, time: "12:00") ?? Date()), y: .value("Jahre", p.1))
                        .foregroundStyle(Glow.onSoft).symbolSize(20)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 120)
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func color(_ tone: Int?) -> Color {
        guard let t = tone else { return .secondary }
        return t > 0 ? .green : t == 0 ? .yellow : .orange
    }
}

// Waagerechte Linie jünger ↔ älter: echtes Alter als Ring, Fitnessalter als Punkt, dazwischen die Strecke
struct FitAgeScale: View {
    let age: Int
    let value: Int
    var body: some View {
        GeometryReader { g in
            let lo = Double(age - 15), hi = Double(age + 15)
            let x = { (v: Int) -> CGFloat in CGFloat((min(hi, max(lo, Double(v))) - lo) / (hi - lo)) * (g.size.width - 16) + 8 }
            let ya = x(age), yv = x(value)
            let c: Color = value <= age ? .green : .orange
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color(.systemGray5)).frame(height: 4).offset(y: 18)
                Capsule().fill(c).frame(width: abs(ya - yv), height: 4).offset(x: min(ya, yv), y: 18)
                Circle().strokeBorder(Color.secondary, lineWidth: 2).background(Circle().fill(Glow.bg))
                    .frame(width: 12, height: 12).offset(x: ya - 6, y: 14)
                Circle().fill(c).frame(width: 14, height: 14).offset(x: yv - 7, y: 13)
                Text("jünger").font(.caption2).foregroundStyle(.secondary).offset(y: 0)
                Text("älter").font(.caption2).foregroundStyle(.secondary).frame(width: g.size.width, alignment: .trailing)
                Text("\(value)").font(.caption2.weight(.semibold)).fixedSize().position(x: yv, y: 38)
                if abs(ya - yv) > 22 {
                    Text("\(age)").font(.caption2).foregroundStyle(.secondary).fixedSize().position(x: ya, y: 38)
                }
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(data.due ? "Form-Check \(data.number)" : "Form-Check").font(.headline)
                Spacer(minLength: 8)
                Text(status).font(.subheadline).foregroundStyle(data.due ? Glow.onSoft : .secondary).fixedSize()
            }
            if data.span > 1 { path }
            Text(data.entries.isEmpty ? "Vier kurze Tests zu Hause, etwa 10 Minuten. Alle vier Wochen wiederholt, siehst du schwarz auf weiß, wie du fitter wirst."
                 : "Vier kurze Tests zu Hause, etwa 10 Minuten. Rechts steht dein letztes Ergebnis.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(FormCheckTest.allCases) { t in
                    if t.rawValue > 0 { Divider() }
                    HStack(alignment: .firstTextBaseline) {
                        Text(t.name).font(.subheadline.weight(.semibold)).fixedSize()
                        Spacer(minLength: 8)
                        Text(FormCheckEntry.text(t.rawValue, data.last)).font(.subheadline).foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 9)
                }
            }
            Button { running = true } label: {
                Text(data.due ? "Form-Check starten" : "Jetzt testen").frame(maxWidth: .infinity)
            }
            .glowStyle(prominent: data.due)
            .controlSize(.large)
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
        .fullScreenCover(isPresented: $running) {
            FormCheckFlow(last: data.last, number: data.number) { e in data.save(e, engine) }
        }
    }

    private var status: String {
        if data.due { return data.entries.isEmpty ? "Jetzt starten" : "Fällig" }
        if let n = data.nextWeek, n > data.week { return "Wieder in Woche \(n)" }
        if let l = data.last { return "Wieder ab \(TrendFmt.date(CoachMath.addDays(l.d, 28), "d. MMMM"))" }
        return ""
    }

    // Plan-Wochen als Strich-Weg, die Check-Wochen als Kreise (erledigte gefüllt)
    private var path: some View {
        let weeks = data.span
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                ForEach(1...weeks, id: \.self) { w in
                    if data.checkWeeks.contains(w) {
                        Circle().strokeBorder(Glow.onSoft, lineWidth: 2)
                            .background(Circle().fill(w < data.week || (w == data.week && !data.due) ? Glow.onSoft : Color.clear))
                            .frame(width: 14, height: 14)
                    } else {
                        Capsule().fill(w <= data.week ? Glow.onSoft : Color(.systemGray5)).frame(height: 5).frame(maxWidth: .infinity)
                    }
                }
            }
            Text("Woche \(min(data.week, weeks)) von \(weeks)" + (data.checkWeeks.contains { (1...weeks).contains($0) } ? " · Kreise sind Form-Checks" : "")).font(.caption).foregroundStyle(.secondary)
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
                    ProgressView(value: Double(step), total: Double(FormCheckTest.allCases.count)).tint(Glow.onSoft)
                    Text("Test \(step + 1) von 4").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text(t.name).font(.largeTitle.bold())
                    Text(t.how).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let l = last { Text("Letztes Mal: \(FormCheckEntry.text(t.rawValue, l))").font(.subheadline.weight(.semibold)) }
                    Spacer(minLength: 10)
                    input(t)
                    Spacer(minLength: 10)
                    Button { next(t) } label: { Text(step == 3 ? "Fertig" : "Weiter").frame(maxWidth: .infinity) }
                        .glowStyle(prominent: true).controlSize(.large)
                        .disabled(!ready(t))
                } else {
                    resultView
                }
            }
            .padding(20)
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Form-Check \(number)").navigationBarTitleDisplayMode(.inline)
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
                Text("\(count)").font(.system(size: 64, weight: .heavy, design: .rounded)).monospacedDigit()
                    .frame(minWidth: 110).contentTransition(.numericText())
                round("plus") { count += 1 }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) Liegestütze")
            .accessibilityAdjustableAction { d in count = d == .increment ? count + 1 : max(0, count - 1) }
        case .squat:
            VStack(spacing: 10) {
                ForEach([2, 1, 0], id: \.self) { v in
                    Button { squat = v } label: {
                        HStack {
                            Text(["Nicht ganz tief", "Tief, aber Fersen heben sich", "Tief, Fersen bleiben unten"][v])
                                .font(.body.weight(.semibold))
                            Spacer()
                            if squat == v { Image(systemName: "checkmark").font(.body.weight(.bold)) }
                        }
                        .padding(16)
                        .foregroundStyle(squat == v ? Glow.onSoft : Color.primary)
                        .background(squat == v ? Glow.soft : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        case .balance, .plank:
            TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
                let s = start.map { min(t.cap, Int(ctx.date.timeIntervalSince($0))) } ?? seconds
                VStack(spacing: 16) {
                    Text("\(s) Sek.").font(.system(size: 64, weight: .heavy, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Button {
                        if let st = start { seconds = min(t.cap, Int(Date().timeIntervalSince(st))); start = nil; say(-2) }
                        else { seconds = 0; start = Date(); say(-1) }
                    } label: {
                        Text(start == nil ? (seconds > 0 ? "Noch einmal" : "Uhr starten") : "Stopp").frame(maxWidth: .infinity)
                    }
                    .glowStyle(prominent: start != nil).controlSize(.large)
                }
                .frame(maxWidth: .infinity)
                .onChange(of: s) { _, v in if start != nil && v >= t.cap { seconds = t.cap; start = nil; say(-2) } }
            }
        }
    }

    private func round(_ sf: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Image(systemName: sf).font(.title2.weight(.bold)).frame(width: 64, height: 64)
                .foregroundStyle(Glow.onSoft).background(Glow.soft, in: Circle())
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
            Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                .frame(width: 56, height: 56).background(Color.green, in: Circle())
            Text("Form-Check geschafft").font(.largeTitle.bold())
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
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text(last == nil ? "Dein Startpunkt steht. In vier Wochen testest du wieder und siehst, was sich getan hat." : "Gespeichert. In vier Wochen geht es weiter.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button { dismiss() } label: { Text("Fertig").frame(maxWidth: .infinity) }
                .glowStyle(prominent: true).controlSize(.large)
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
