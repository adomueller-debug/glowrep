import SwiftUI
import Charts

// MARK: - Trends: jede Kachel öffnet ihre eigene Detailseite (Jonas 2026-12-08, Bild 10)
//
// Fehler vorher: alle Trends-Kacheln standen in EINER Listenzeile. Ein Tipp in eine Listenzeile löst jeden
// NavigationLink darin aus, deshalb gingen Schlaf, Erholung und Belastung gleichzeitig auf (oben lag Belastung,
// Zurück zeigte Erholung, dann Schlaf). Jetzt sind die Kacheln normale Knöpfe, die über openTrend genau
// eine Seite öffnen. Das navigationDestination dafür sitzt am Tab (GlowrepNativeViews.swift).

enum TrendRoute: Hashable, Identifiable {
    case health(CoachKind), training, muscles, balance, goal, progress, vitals, fitAge, sport, volume
    var id: String {
        switch self {
        case .health(let k): return "health-\(k.rawValue)"
        case .training: return "training"
        case .muscles: return "muscles"
        case .balance: return "balance"
        case .goal: return "goal"
        case .progress: return "progress"
        case .vitals: return "vitals"
        case .fitAge: return "fitAge"
        case .sport: return "sport"
        case .volume: return "volume"
        }
    }
}

private struct OpenTrendKey: EnvironmentKey {
    static let defaultValue: (TrendRoute) -> Void = { _ in }
}

extension EnvironmentValues {
    var openTrend: (TrendRoute) -> Void {
        get { self[OpenTrendKey.self] }
        set { self[OpenTrendKey.self] = newValue }
    }
}

struct TrendRouteView: View {
    let route: TrendRoute
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        switch route {
        case .health(let k): HealthTrendDetail(kind: k)
        case .training: TrainingTrendDetail()
        case .muscles: MuscleRecoveryDetail()
        case .balance: MuscleBalanceDetail()
        case .goal: GoalWeightDetail()
        case .progress: ProgressOverview()
        case .vitals: VitalsTrendPage()
        case .fitAge: FitAgePage()
        case .sport: SportTrendPage()
        case .volume: VolumePage()
        }
    }
}

// Körperwerte für die Trends-Liste: letzter Wert je Messung, wie viele im Normalbereich (oder auf der guten Seite)
@MainActor
enum VitalsSummary {
    static let metrics: [HealthMetric] = [.rhr, .hrv, .resp, .spo2, .temp]
    static func count() -> (ok: Int, all: Int, off: [String]) {
        let today = GlowrepShared.day(Date())
        var ok = 0, all = 0, off: [String] = []
        for m in metrics {
            let pts = CoachHistory.shared.series(m)
            guard !pts.isEmpty else { continue }
            let st = MetricStats(m, pts, day: MetricTile.lastDay(pts, today))
            switch st.status {
            case .normal: ok += 1; all += 1
            case .high: all += 1; if m.better > 0 { ok += 1 } else { off.append(m.title) }
            case .low: all += 1; if m.better < 0 { ok += 1 } else { off.append(m.title) }
            default: break
            }
        }
        return (ok, all, off)
    }
}

// MARK: - Bausteine

enum TrendFmt {
    static let de = Locale(identifier: "de_DE")
    static func date(_ day: String, _ format: String) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00") else { return day }
        let f = DateFormatter()
        f.locale = de
        f.dateFormat = format
        return f.string(from: d).replacingOccurrences(of: "..", with: ".")
    }
    static func short(_ day: String) -> String { date(day, "d. MMM") }
    static func weekdayShort(_ day: String) -> String { date(day, "EE, d. MMM") }
    static func range(_ from: String, _ to: String) -> String { "\(date(from, "d. MMM")) – \(date(to, "d. MMM"))" }
    static func num(_ v: Double) -> String { ProfileEditor.fmt((v * 10).rounded() / 10) }
    // Kleine Helfer mit festen Typen, damit der Compiler lange Ausdrücke nicht durchprobieren muss
    static func sign(_ d: Double) -> String {
        if d > 0 { return "+" }
        if d < 0 { return "−" }
        return "±"
    }
    static func signed(_ d: Double, _ text: String) -> String {
        let sg: String = sign(d)
        return sg + text
    }
    static func trend(_ d: Double, _ eps: Double) -> Bool? {
        if abs(d) < eps { return nil }
        return d > 0
    }
    static func intText(_ v: Int?) -> String {
        guard let v = v else { return "–" }
        return String(v)
    }
}

private struct TrendBarTitle: ViewModifier {
    let title: String
    @State private var shown = false
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y + g.contentInsets.top > 44 } action: { _, v in
                    withAnimation(GlowMotion.swap) { shown = v }
                }
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title).font(.headline).opacity(shown ? 1 : 0).accessibilityHidden(!shown)
                    }
                }
        } else {
            content
        }
    }
}

// Auch für das Fitnessalter (GlowrepHealthIdeas.swift), daher nicht privat
extension View {
    // Oben auf der Seite steht der Satz. Der Name der Seite erscheint in der Leiste erst beim Scrollen.
    func trendPage(_ title: String) -> some View {
        modifier(TrendBarTitle(title: title))
            .readableWidth()
            .barRoom()
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(title)
            .inlineBar()
            .toolbar(.visible, for: .navigationBar)
    }
}

// MARK: - 1 · Schlaf / Erholung / Belastung: Verlauf

struct HealthTrendDetail: View {
    let kind: CoachKind
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var days: Int = { let d = UserDefaults.standard.integer(forKey: TrendsPeriod.key); return [7, 30, 90].contains(d) ? d : (d > 90 ? 90 : 7) }()
    @State private var sel: Date?

    private struct P: Identifiable { let day: String; let date: Date; let v: Int; var id: String { day } }

    private var today: String { HealthDay.today }
    private func since(_ n: Int) -> String { CoachMath.addDays(today, -(n - 1)) }

    // Begleitwert, der den Score am meisten erklärt
    private var companion: HealthMetric { kind == .sleep ? .asleep : kind == .recovery ? .hrv : .activeMin }

    var body: some View {
        let _ = coach.today   // neu zeichnen, wenn Health-Daten kommen
        let all = CoachHistory.shared.scores(kind)
        let from = since(days)
        let pts: [P] = all.filter { $0.key >= from && $0.key <= today }
            .map { P(day: $0.key, date: HealthDay.date($0.key), v: $0.value) }
            .sorted { $0.day < $1.day }
        let prevFrom: String = since(days * 2)
        let prev: [Int] = all.filter { $0.key >= prevFrom && $0.key < from }.map(\.value)
        let avg: Double? = Self.mean(pts.map(\.v), min: 1)
        let pavg: Double? = Self.mean(prev, min: 2)
        let best = pts.max { $0.v < $1.v }
        let low = pts.min { $0.v < $1.v }
        let selP: P? = sel.flatMap { s in pts.first { Calendar.current.isDate($0.date, inSameDayAs: s) } }

        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                let t = say(pts: pts, avg: avg, pavg: pavg, best: best)
                PageSay(fact: t.0, meaning: t.1)
                SpanPicker(days: $days, spans: Array(TrendsSpan.all.prefix(3)))
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        ValueText(value: Self.headline(selP?.v, avg), unit: "%", size: 40)
                        Text(selP.map { TrendFmt.weekdayShort($0.day) } ?? "im Schnitt").font(.subheadline).foregroundStyle(Glow.sub)
                    }
                    if pts.isEmpty {
                        Text(kind == .strain ? "Noch keine Pulsdaten der Apple Watch." : "Noch keine Daten in diesem Zeitraum.")
                            .font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    } else {
                        let first: String = since(90)
                        let whole: [P] = all.filter { $0.key >= first && $0.key <= today }
                            .map { P(day: $0.key, date: HealthDay.date($0.key), v: $0.value) }
                            .sorted { $0.day < $1.day }
                        chart(whole, avg: avg, on: selP?.day ?? pts.last?.day, from: from)
                    }
                }
                .modifier(TileBack())
                .sensoryFeedback(.selection, trigger: selP?.day)
                if pts.count >= 2 {
                    HomeTileRow {
                        ValueTile(value: TrendFmt.intText(best?.v), unit: "%", label: best.map { "Höchster, " + ScoreDetail.weekday($0.day) } ?? "")
                        ValueTile(value: TrendFmt.intText(low?.v), unit: "%", label: low.map { "Tiefster, " + ScoreDetail.weekday($0.day) } ?? "")
                    }
                }
                MetricTrends(kind: kind, day: today)
                if !pts.isEmpty {
                    HomeSectionTitle(text: "Tage")
                    RowCard(Array(pts.reversed())) { p in
                        NavigationLink(value: HealthRoute(kind: kind, day: p.day)) {
                            LineRow(title: HealthDay.label(p.day), sub: companionText(p.day) ?? "") {
                                Text("\(p.v)\u{00A0}%").font(.body).monospacedDigit().fixedSize()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .navigationDestination(for: HealthRoute.self) { r in
            ScoreDetail(kind: r.kind, day: r.day).environmentObject(engine)
        }
        .onChange(of: days) { sel = nil }
        .trendPage(kind.title)
    }

    // Immer alle 90 Tage, der Zeitraum ist nur der Ausschnitt: Beim Wechsel zoomt das Diagramm, statt neu zu erscheinen
    private func chart(_ pts: [P], avg: Double?, on: String?, from: String) -> some View {
        Chart {
            ForEach(pts) { p in
                BarMark(x: .value("Tag", p.date, unit: .day), y: .value(kind.title, p.v))
                    .foregroundStyle(p.day == on ? ScoreTile.color(kind) : HomeTile.track)
                    .cornerRadius(days == 7 ? 6 : 2)
            }
            if let a = avg {
                RuleMark(y: .value("Schnitt", a))
                    .foregroundStyle(Glow.sub.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
        }
        .chartXSelection(value: $sel)
        .chartYScale(domain: 0...100)
        .chartYAxis(.hidden)
        .chartXAxis {
            if days == 7 {
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
            } else {
                AxisMarks(values: .stride(by: .day, count: days == 30 ? 7 : 21)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
            }
        }
        .chartXScale(domain: HealthDay.date(from).addingTimeInterval(-12 * 3600)...HealthDay.date(today).addingTimeInterval(12 * 3600))
        .zoomPlot()
        .frame(height: 150)
        .animation(GlowMotion.zoom, value: days)
    }

    // Was ist, und wie es zum Zeitraum davor steht
    private func say(pts: [P], avg: Double?, pavg: Double?, best: P?) -> (String, String) {
        guard let a = avg, pts.count >= 2 else { return ("Hier entsteht dein Verlauf.", "Ab zwei Tagen mit Werten siehst du ihn.") }
        let word: String = kind == .sleep ? "Dein Schlaf" : kind == .recovery ? "Deine Erholung" : "Deine Belastung"
        let top: String = best.map { "Der höchste Wert war \(Self.inSentence($0.day))." } ?? ""
        guard let p = pavg else { return ("\(word) liegt bei \(Int(a.rounded()))\u{00A0}%.", top) }
        let d = Int((a - p).rounded())
        if abs(d) < 3 { return ("\(word) bleibt stabil.", top) }
        return ("\(word) \(d > 0 ? "steigt" : "sinkt").", "Im Schnitt \(abs(d)) Punkte \(d > 0 ? "mehr" : "weniger") als im Zeitraum davor.")
    }

    private static func mean(_ v: [Int], min n: Int) -> Double? {
        guard v.count >= n, !v.isEmpty else { return nil }
        let sum: Int = v.reduce(0, +)
        return Double(sum) / Double(v.count)
    }

    private static func headline(_ sel: Int?, _ avg: Double?) -> String {
        if let v = sel { return String(v) }
        if let a = avg { return String(Int(a.rounded())) }
        return "–"
    }

    private func companionText(_ day: String) -> String? {
        guard let p = CoachHistory.shared.series(companion).first(where: { $0.day == day }) else { return nil }
        let f = companion.format(p.v)
        return "\(companion.title) \(f.0)\(f.1.isEmpty ? "" : " " + f.1)"
    }

    // „gestern“, „am Donnerstag, 10. Dezember“
    static func inSentence(_ day: String) -> String {
        let today = GlowrepShared.day(Date())
        if day == today { return "heute" }
        if day == CoachMath.addDays(today, -1) { return "gestern" }
        return "am " + TrendFmt.date(day, "EEEE, d. MMMM")
    }

}

// MARK: - 2 · Training: Verlauf

struct TrainingSessionRow: Identifiable {
    let id: Int
    let day: String
    let title: String
    let min: Double
    let sets: Double
    let vol: Double
}

struct TrainingMonth: Identifiable {
    let id: String              // „2026-12“
    let n: Double
    let min: Double
    let vol: Double
    let sets: Double
    let kcal: Double
    let toDay: Double           // Trainings bis zum heutigen Tag im Monat, für den fairen Vergleich
    var first: String { id + "-01" }
    var name: String { TrendFmt.date(first, "MMMM") }
}

// Monat für Monat: Kalender, Summen und Trainings. Die letzten 12 Monate, der laufende zuletzt.
@MainActor
final class TrainingTrendData: ObservableObject {
    @Published var months: [TrainingMonth] = []
    @Published var days: [String: String] = [:]          // Datum: k gemacht, t geplant
    @Published var list: [TrainingSessionRow] = []
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        let js = """
        (function(){try{var td=today(),t0=parseISO(td),ms=[],days={},list=[],nd=+td.slice(8);
          for(var k=11;k>=0;k--){var a=iso(new Date(t0.getFullYear(),t0.getMonth()-k,1)),b=iso(new Date(t0.getFullYear(),t0.getMonth()-k+1,0)),m={n:0,min:0,vol:0,sets:0,kcal:0,td:0};
            trSessions(a,b).forEach(function(x){var s=x[1],r=trSess(s);m.n++;m.min+=r.min;m.vol+=r.vol;m.sets+=r.sets;m.kcal+=r.kcal;if(+s.date.slice(8)<=nd)m.td++;days[s.date]='k';list.push([s.date,dayName(s.day,s.date),r.min,r.sets,r.vol]);});
            ms.push([a.slice(0,7),m.n,m.min,m.vol,m.sets,m.kcal,m.td]);
            if(k===0)for(var d=td;d<=b;d=addDays(d,1))if(!days[d]&&dayTrains(d))days[d]='t';}
          list.sort(function(p,q){return p[0]<q[0]?1:-1;});
          return JSON.stringify({ms:ms,days:days,list:list});
        }catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ a: [Any], _ i: Int) -> Double { i < a.count ? (a[i] as? NSNumber)?.doubleValue ?? 0 : 0 }
        months = (o["ms"] as? [[Any]] ?? []).map { a in
            TrainingMonth(id: a.first as? String ?? "", n: n(a, 1), min: n(a, 2), vol: n(a, 3), sets: n(a, 4), kcal: n(a, 5), toDay: n(a, 6))
        }
        days = o["days"] as? [String: String] ?? [:]
        list = (o["list"] as? [[Any]] ?? []).enumerated().map { i, a in
            TrainingSessionRow(id: i, day: a.first as? String ?? "", title: a.count > 1 ? a[1] as? String ?? "" : "", min: n(a, 2), sets: n(a, 3), vol: n(a, 4))
        }
        loaded = true
    }
}

// Bild passend zum Namen des Trainings: Ganzkörper als Skulptur mit Langhantel, ohne Geräte im Liegestütz, sonst die Station
enum TrainingPicture {
    static func full(gear: Bool) -> String {
        let sex: String = MuscleFigure.resolve(UserDefaults.standard.string(forKey: MuscleFigure.key) ?? "auto")
        return (gear ? "ganzkoerper_" : "ohnegeraete_") + sex
    }
    static func image(_ title: String) -> String {
        let t: String = title.lowercased()
        func has(_ w: [String]) -> Bool { w.contains { t.contains($0) } }
        // zuerst: „Ganzkörper · Beine“ ist Ganzkörper, keine Beinpresse (Jonas 2026-12-25)
        if has(["ganzkörper", "ganzer körper", "full body", "fullbody"]) { return full(gear: !t.contains("ohne geräte")) }
        if has(["push", "brust", "drücken"]) { return HomeSculpture.brust.gear }
        if has(["pull", "rücken", "ziehen"]) { return HomeSculpture.ruecken.gear }
        if has(["bein", "leg", "po", "unterkörper"]) { return HomeSculpture.beine.gear }
        if has(["arm"]) { return HomeSculpture.arm.gear }
        if has(["schulter", "oberkörper"]) { return HomeSculpture.schulter.gear }
        if has(["bauch", "rumpf", "core"]) { return HomeSculpture.bauch.gear }
        return full(gear: true)
    }
}

// Kleines Bild in der Schale, links in Zeilen
struct RowPicture: View {
    let name: String
    var size: CGFloat = 54
    var body: some View {
        Image(name).resizable().scaledToFit().padding(6)
            .frame(width: size, height: size)
            .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct TrainingTrendDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = TrainingTrendData()
    @State private var back = 0            // Monate zurück

    private var index: Int { data.months.count - 1 - back }
    private var month: TrainingMonth? { data.months.indices.contains(index) ? data.months[index] : nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if let m = month {
                    PageSay(fact: say(m).0, meaning: say(m).1)
                    calendar(m)
                    HomeTileRow {
                        tile(m.n > 0 ? "\(Int((m.min / m.n).rounded()))" : "–", "min", "im Schnitt", m) { $0.n > 0 ? $0.min / $0.n : 0 }
                        tile(VolumeText.parts(m.vol).0, VolumeText.parts(m.vol).1, "bewegt", m) { $0.vol }
                    }
                    HomeTileRow {
                        tile("\(Int(m.sets))", "", Int(m.sets) == 1 ? "Satz" : "Sätze", m) { $0.sets }
                        tile(CoachMath.thousands(m.kcal), "kcal", "verbraucht", m) { $0.kcal }
                    }
                    let list = data.list.filter { $0.day.hasPrefix(m.id) }
                    if !list.isEmpty {
                        HomeSectionTitle(text: back == 0 ? "Letzte Trainings" : "Trainings im \(m.name)")
                        RowCard(list) { row($0) }
                    }
                    FactRows(topics: [.strength])
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
        .trendPage("Training")
    }

    private func say(_ m: TrainingMonth) -> (String, String) {
        let n = Int(m.n)
        let fact: String = n == 0 ? "\(back == 0 ? "Noch kein" : "Kein") Training im \(m.name)." : n == 1 ? "Ein Training im \(m.name)." : "\(CountWord.of(n, start: true)) Trainings im \(m.name)."
        guard index > 0 else { return (fact, "") }
        let old = data.months[index - 1]
        let others: Double = data.months.enumerated().filter { $0.offset != index }.map(\.element.n).max() ?? 0
        if n > 0, others > 0, m.n > others { return (fact, "Dein fleißigster Monat bisher.") }
        if old.n == 0 { return (fact, n > 0 ? "Im \(old.name) waren es noch keine." : "") }
        let d = Int(m.n - (back == 0 ? old.toDay : old.n))
        let when: String = back == 0 ? "im \(old.name) um diese Zeit" : "im \(old.name)"
        if d == 0 { return (fact, "So viele wie \(when).") }
        return (fact, "\(CountWord.of(abs(d), start: true) == "1" ? "Eins" : CountWord.of(abs(d), start: true)) \(d > 0 ? "mehr" : "weniger") als \(when).")
    }

    private func tile(_ value: String, _ unit: String, _ label: String, _ m: TrainingMonth, _ pick: (TrainingMonth) -> Double) -> some View {
        let part: [TrainingMonth] = Array(data.months[max(0, index - 3)...max(0, index)])
        let bars: [DayBars.Bar] = part.map { DayBars.Bar(id: $0.id, label: "", value: pick($0)) }
        return ValueTile(value: value, unit: unit, label: label) { DayBars(bars: bars, on: m.id, height: 40) }
    }

    // Kreis voll = gemacht, Ring = geplant
    private func calendar(_ m: TrainingMonth) -> some View {
        let count: Int = GlowrepShared.date(m.first, time: "12:00").flatMap { Calendar.current.range(of: .day, in: .month, for: $0)?.count } ?? 30
        let lead: Int = GlowrepShared.date(m.first, time: "12:00").map { (Calendar.current.component(.weekday, from: $0) + 5) % 7 } ?? 0
        return VStack(spacing: 10) {
            HStack {
                Button { withAnimation(GlowMotion.swap) { back += 1 } } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .disabled(index <= 0).accessibilityLabel("Monat davor")
                Spacer()
                Text(TrendFmt.date(m.first, "MMMM yyyy")).font(.headline)
                Spacer()
                Button { withAnimation(GlowMotion.swap) { back -= 1 } } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .disabled(back == 0).accessibilityLabel("Monat danach")
            }
            .font(.body.weight(.semibold)).foregroundStyle(Glow.ink).buttonStyle(.plain)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 10) {
                // Jede Zelle braucht im Raster ihre eigene id: Kopf, Lücken und Tage zählten alle ab 0 oder 1, darum fehlten die Tage 1 bis 6 (KI-Tester 2026-12-28)
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { w in
                    Text(w).font(.caption).foregroundStyle(Glow.sub).fixedSize()
                }
                ForEach((0..<lead).map { "leer\($0)" }, id: \.self) { _ in Color.clear.frame(height: 1) }
                ForEach((1...count).map { m.id + String(format: "-%02d", $0) }, id: \.self) { day in dot(day, Int(day.suffix(2)) ?? 0) }
            }
        }
        .modifier(TileBack())
        .accessibilityElement(children: .contain)
    }

    private func dot(_ day: String, _ d: Int) -> some View {
        let state: String = data.days[day] ?? ""
        let today: Bool = day == HealthDay.today
        return VStack(spacing: 5) {
            ZStack {
                if state == "k" { Circle().fill(Glow.ink) } else if state == "t" { Circle().strokeBorder(Glow.ink, lineWidth: 2) } else { Circle().fill(HomeTile.track) }
            }
            .frame(width: 15, height: 15)
            Text("\(d)").font(.caption.weight(today ? .bold : .regular)).foregroundStyle(today ? Color.primary : Glow.sub).monospacedDigit().fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrendFmt.date(day, "d. MMMM") + (state == "k" ? ", trainiert" : state == "t" ? ", geplant" : ""))
        .accessibilityHidden(state.isEmpty)
    }

    private func row(_ s: TrainingSessionRow) -> some View {
        HStack(spacing: 13) {
            RowPicture(name: TrainingPicture.image(s.title))
            LineRow(title: s.title, sub: "\(HealthDay.label(s.day)), \(HomeDuration.short(Int(s.min.rounded())))") {
                Text(s.vol > 0 ? VolumeText.short(s.vol) : "\(Int(s.sets)) \(Int(s.sets) == 1 ? "Satz" : "Sätze")").font(.body).monospacedDigit().fixedSize()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 3 · Fortschritt: alle trainierten Übungen mit Verlauf

struct ExerciseProgress: Identifiable {
    let id: String
    let name: String
    let type: String
    let unit: String
    let baseline: Double?
    let goal: Double?
    let points: [(String, Double)]      // Datum, bester Wert der Einheit

    var last: String { points.last?.0 ?? "" }

    // Steigerung im Zeitraum: bester Wert im Zeitraum gegen den letzten Wert davor (sonst Startwert / erster Wert)
    func change(from: String?) -> (start: Double, now: Double, inRange: [(String, Double)])? {
        let inR = from.map { f in points.filter { $0.0 >= f } } ?? points
        guard !inR.isEmpty else { return nil }
        let before = from.map { f in points.filter { $0.0 < f } } ?? []
        let firstAll: Double = points.first?.1 ?? 0
        let firstIn: Double = inR.first?.1 ?? 0
        let fallback: Double = baseline ?? (from == nil ? firstAll : firstIn)
        let start: Double = before.last?.1 ?? fallback
        let now = inR.map(\.1).max() ?? start
        return (start, now, Array(before.suffix(1)) + inR)
    }
}

@MainActor
final class ProgressData: ObservableObject {
    @Published var items: [ExerciseProgress] = []
    @Published var thumbs: [String: UIImage] = [:]
    @Published var loaded = false
    private var dark = false        // Farben, in denen `thumbs` gezeichnet ist

    func load(_ engine: GlowrepEngine) async {
        let js = """
        (function(){try{var o=[];Object.keys(TRACK).forEach(function(ex){var t=TRACK[ex].type;if(t==='cardio'||!EX[ex])return;var h=exHistory(ex);if(!h.length)return;
          o.push({ex:ex,n:EX[ex].n,t:t,u:t==='iso'?'s':t==='bw'?'Wdh.':'kg',b:metricOf(baselineOf(ex),t),g:goalOf(ex),p:h.map(function(x){return [x.date,metricOf(x.best,t)||0];})});});
          return JSON.stringify(o);}catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { loaded = true; return }
        items = o.map { x in
            ExerciseProgress(id: x["ex"] as? String ?? "", name: x["n"] as? String ?? "", type: x["t"] as? String ?? "w",
                             unit: x["u"] as? String ?? "kg", baseline: (x["b"] as? NSNumber)?.doubleValue,
                             goal: (x["g"] as? NSNumber)?.doubleValue,
                             points: (x["p"] as? [[Any]] ?? []).map { ($0.first as? String ?? "", ($0.count > 1 ? $0[1] as? NSNumber : nil)?.doubleValue ?? 0) })
        }
        loaded = true
        let look: Bool = engine.dark
        let missing = items.map(\.id).filter { thumbs[$0] == nil || dark != look }
        guard !missing.isEmpty else { return }
        let list = missing.map { jsString($0) }.joined(separator: ",")
        guard let t = await engine.json("GW.thumbs([\(list)])") as? [String: Any] else { return }
        var m = thumbs
        for (k, v) in t { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { m[k] = img } }
        thumbs = m
        dark = look
    }
}

struct ExerciseRoute: Hashable {
    let id: String
    let name: String
}

struct ExerciseThumb: View {
    let image: UIImage?
    var size: CGFloat = 54
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        ZStack {
            shape.fill(HomeTile.tray)
            if let img = image {
                Image(uiImage: img).resizable().scaledToFill().frame(width: size, height: size).clipShape(shape)
            } else {
                Image(systemName: "figure.strengthtraining.traditional").font(.system(size: size * 0.42)).foregroundStyle(Glow.sub)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ProgressOverview: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = ProgressData()
    @State private var period = 30
    @AppStorage("glowrep.progress.sort") private var sort = "gain"

    private struct Row: Identifiable {
        let ex: ExerciseProgress
        let start: Double
        let now: Double
        let line: [Double]
        var id: String { ex.id }
        var delta: Double { now - start }
        var pct: Double { start > 0 ? delta / start : 0 }
    }

    private var from: String? { period == 0 ? nil : CoachMath.addDays(HealthDay.today, -(period - 1)) }

    private var rows: [Row] {
        let r: [Row] = data.items.compactMap { e in
            guard let c = e.change(from: from) else { return nil }
            return Row(ex: e, start: c.start, now: c.now, line: c.inRange.map(\.1))
        }
        switch sort {
        case "az": return r.sorted { $0.ex.name.localizedCompare($1.ex.name) == .orderedAscending }
        case "last": return r.sorted { $0.ex.last > $1.ex.last }
        default: return r.sorted { ($0.pct, $0.delta) > ($1.pct, $1.delta) }
        }
    }

    var body: some View {
        let list = rows
        let slow: [Row] = list.filter { $0.delta <= 0.0001 && $0.line.count >= 4 }
        let slowIDs = Set(slow.map(\.id))
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if data.loaded { PageSay(fact: say(list).0, meaning: say(list).1) }
                SpanPicker(days: $period, spans: Array(TrendsSpan.all.prefix(3)) + [(0, "Alles")])
                if !data.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                } else if !list.isEmpty {
                    let main = list.filter { !slowIDs.contains($0.id) }
                    if !main.isEmpty { RowCard(main) { link($0) } }
                    if !slow.isEmpty {
                        HomeSectionTitle(text: "Hier geht gerade wenig")
                        RowCard(slow) { link($0) }
                        NoteTile(title: "Vorschlag", text: "Bleib beim Gewicht und mach in jedem Satz eine Wiederholung mehr. Schaffst du überall zwei mehr, nimm die nächste Gewichtsstufe.")
                    }
                }
                Button("Alle Übungen in der Bibliothek") { engine.js("openLib()") }.buttonStyle(PlainLinkStyle())
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .navigationDestination(for: ExerciseRoute.self) { r in
            ExerciseProgressDetail(ex: r.id, name: r.name, thumb: data.thumbs[r.id]).environmentObject(engine)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sortieren", selection: $sort) {
                        Text("Größte Steigerung").tag("gain")
                        Text("Zuletzt trainiert").tag("last")
                        Text("A bis Z").tag("az")
                    }
                } label: { Image(systemName: "arrow.up.arrow.down") }
                .accessibilityLabel("Sortieren")
            }
        }
        .task(id: "\(engine.ready)|\(engine.dark)") { if engine.ready { await data.load(engine) } }
        .trendPage("Fortschritt")
    }

    private func say(_ list: [Row]) -> (String, String) {
        if list.isEmpty {
            return period == 0 ? ("Hier wächst dein Fortschritt.", "Nach dem ersten Training siehst du jede Übung.") : ("Noch keine Übung in diesem Zeitraum.", "Wähle oben einen längeren.")
        }
        let up = list.filter { $0.delta > 0.0001 }
        guard let best = up.max(by: { ($0.pct, $0.delta) < ($1.pct, $1.delta) }) else {
            return ("Du hältst deine Werte.", list.count == 1 ? "Eine Übung trainiert." : "\(CountWord.of(list.count, start: true)) Übungen trainiert.")
        }
        let more = "Am meisten \(best.ex.name), plus \(TrendFmt.num(best.delta))\u{00A0}\(best.ex.unit)."
        if up.count == list.count { return (list.count == 1 ? "Deine Übung wird stärker." : "Alle \(CountWord.of(list.count)) werden stärker.", more) }
        return (up.count == 1 ? "Eine von \(CountWord.of(list.count)) Übungen wird stärker." : "\(CountWord.of(up.count, start: true)) von \(CountWord.of(list.count)) werden stärker.", more)
    }

    private func link(_ r: Row) -> some View {
        NavigationLink(value: ExerciseRoute(id: r.ex.id, name: r.ex.name)) { row(r) }.buttonStyle(.plain)
    }

    private func row(_ r: Row) -> some View {
        let same: Bool = abs(r.delta) < 0.0001
        let sub: String = same ? "gleich geblieben" : TrendFmt.signed(r.delta, TrendFmt.num(abs(r.delta)) + "\u{00A0}" + r.ex.unit)
        return HStack(spacing: 13) {
            ExerciseThumb(image: data.thumbs[r.ex.id])
            LineRow(title: r.ex.name, sub: sub) {
                // Kurve unter dem Wert statt daneben: sonst bleiben dem Namen gut 100 pt und „Trizepsdrücken“ bricht mitten im Wort
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(TrendFmt.num(r.now))\u{00A0}\(r.ex.unit)").font(.body).monospacedDigit().fixedSize()
                    if r.line.count >= 2, !Glow.largeText { MiniLine(values: r.line).frame(width: 60, height: 20) }
                }
                .frame(minWidth: 66, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 4 · Verlauf einer Übung

struct ExerciseSession: Identifiable {
    let id: Int
    let day: String
    let sets: [(kg: Double?, reps: Double?, sec: Double?)]
}

@MainActor
final class ExerciseHistoryData: ObservableObject {
    @Published var name = ""
    @Published var type = "w"
    @Published var bar: Double?          // Gewicht der Stange, wenn die Übung eine hat
    @Published var goal: Double?
    @Published var baseline: Double?
    @Published var sessions: [ExerciseSession] = []
    @Published var loaded = false

    func load(_ engine: GlowrepEngine, ex: String) async {
        let js = """
        (function(ex){try{var t=TRACK[ex].type,h=exHistory(ex);return JSON.stringify({n:EX[ex].n,t:t,bar:barOf(ex),g:goalOf(ex),b:metricOf(baselineOf(ex),t),
          h:h.map(function(x){return [x.date,x.sets.map(function(s){return [num(s.kg),num(s.reps),num(s.sec)];})];})});}catch(e){return '';}})(\(jsString(ex)))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        name = o["n"] as? String ?? ""
        type = o["t"] as? String ?? "w"
        bar = n(o["bar"])
        goal = n(o["g"])
        baseline = n(o["b"])
        sessions = (o["h"] as? [[Any]] ?? []).enumerated().map { i, a in
            let sets = (a.count > 1 ? a[1] as? [[Any]] ?? [] : []).map { s in
                (kg: n(s.first), reps: n(s.count > 1 ? s[1] : nil), sec: n(s.count > 2 ? s[2] : nil))
            }
            return ExerciseSession(id: i, day: a.first as? String ?? "", sets: sets)
        }
        loaded = true
    }
}

struct ExerciseProgressDetail: View {
    let ex: String
    let name: String
    let thumb: UIImage?
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = ExerciseHistoryData()
    @State private var mode = "kg"
    @State private var poster: UIImage?          // größeres Bild derselben Übung
    @State private var sel: Date?
    @State private var plates: PlateTarget?
    @State private var film: FormTarget?

    private var weighted: Bool { data.type == "w" || data.type == "carry" }
    private var unit: String { data.type == "iso" ? "s" : data.type == "bw" ? "Wdh." : "kg" }

    private static func e1(_ kg: Double, _ r: Double) -> Double { kg * (1 + r / 30) }

    // Wert einer Einheit je nach Ansicht
    private func value(_ s: ExerciseSession) -> Double? {
        switch data.type {
        case "iso": return s.sets.compactMap(\.sec).max()
        case "bw": return s.sets.compactMap(\.reps).max()
        default:
            switch mode {
            case "e1": return s.sets.compactMap { e1Of($0) }.max()
            case "vol":
                var v: Double = 0
                for x in s.sets { v += (x.kg ?? 0) * (x.reps ?? 0) }
                return v
            default: return s.sets.compactMap(\.kg).max()
            }
        }
    }

    private func setText(_ s: (kg: Double?, reps: Double?, sec: Double?)) -> String {
        if let sec = s.sec, data.type == "iso" { return "\(TrendFmt.num(sec)) s" }
        if let kg = s.kg, let r = s.reps { return "\(Int(r)) × \(TrendFmt.num(kg))\u{00A0}kg" }
        if let r = s.reps { return "\(Int(r)) Wdh." }
        if let kg = s.kg { return "\(TrendFmt.num(kg)) kg" }
        return "–"
    }

    private struct Pt: Identifiable { let id: Int; let date: Date; let v: Double; let day: String }

    var body: some View {
        let pts: [Pt] = data.sessions.compactMap { s in value(s).map { Pt(id: s.id, date: HealthDay.date(s.day), v: $0, day: s.day) } }
        let best = pts.max { $0.v < $1.v }
        let selP: Pt? = Self.nearest(pts, sel)
        let start = pts.first?.v
        let recordIDs = recordSessions()
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                let d: Double = (best?.v ?? 0) - (start ?? 0)
                PageSay(fact: say(d, pts.count).0, meaning: say(d, pts.count).1)
                picture
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        ValueText(value: Self.numText((selP ?? best)?.v), unit: unit, size: 40)
                        Text(selP.map { TrendFmt.weekdayShort($0.day) } ?? modeName).font(.subheadline).foregroundStyle(Glow.sub)
                    }
                    if pts.count >= 2 { chart(pts, best: best, sel: selP) } else if data.loaded {
                        Text("Nach der zweiten Einheit siehst du hier deine Kurve.").font(.subheadline).foregroundStyle(Glow.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .modifier(TileBack())
                .sensoryFeedback(.selection, trigger: selP?.id)
                if weighted {
                    // Antippen zeigt diesen Wert oben als Kurve
                    HomeTileRow {
                        modeTile("e1", bestE1.map { TrendFmt.num($0.rounded()) } ?? "–", "kg", "Kraft für 1 Wdh.")
                        modeTile("vol", Self.volume(data.sessions.last).0, Self.volume(data.sessions.last).1, "zuletzt bewegt")
                    }
                }
                if data.goal != nil || !records.isEmpty {
                    HomeSectionTitle(text: "Rekorde und Ziel")
                    VStack(spacing: 0) {
                        ForEach(records, id: \.0) { r in
                            LineRow(title: r.0, sub: TrendFmt.date(r.2, "d. MMMM")) { Text(r.1).font(.body).monospacedDigit().fixedSize() }
                            RowLine()
                        }
                        Button { engine.js("openStat(\(jsString(ex)))") } label: {
                            LineRow(title: "Dein Ziel", sub: "Startwert und Ziel ändern", chevron: true) {
                                Text(data.goal.map { "\(TrendFmt.num($0))\u{00A0}\(unit)" } ?? "Offen").font(.body).monospacedDigit().fixedSize()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                }
                if let b = data.bar {
                    let last: Double? = data.sessions.last?.sets.compactMap(\.kg).max()
                    LineCard {
                        OpenRow(title: "Hantelscheiben", sub: last.map { "Für \(TrendFmt.num($0))\u{00A0}kg wie zuletzt" } ?? "Was auf jede Seite kommt", symbol: "circle.circle") {
                            plates = PlateTarget(kg: last ?? b, bar: b)
                        }
                    }
                    .modifier(PlateHost(target: $plates))
                }
                if FormTarget.can(ex) {
                    let kg: Double? = data.sessions.last?.sets.compactMap(\.kg).max()
                    LineCard {
                        OpenRow(title: "Satz filmen und prüfen", sub: "Wertung je Wiederholung, nur auf dem iPhone", symbol: "video") {
                            film = FormTarget(ex: ex, name: data.name.isEmpty ? name : data.name, kg: kg)
                        }
                    }
                    .formCheck($film)
                }
                if !data.sessions.isEmpty {
                    HomeSectionTitle(text: "Letzte Male")
                    RowCard(Array(data.sessions.reversed())) { s in
                        LineRow(title: TrendFmt.date(s.day, "EEEE, d. MMMM"), sub: s.sets.map(setText).joined(separator: ", ")) {
                            if recordIDs.contains(s.id) { Text("Rekord").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize() }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { engine.js("openStat(\(jsString(ex)))") } label: { Image(systemName: "slider.horizontal.3").symbolA11y("slider.horizontal.3") }
                    .accessibilityLabel("Startwert und Ziel bearbeiten")
            }
        }
        .task(id: "\(engine.ready)|\(engine.dark)") {
            guard engine.ready else { return }
            await data.load(engine, ex: ex)
            if let u = await engine.json("GW.poster(\(jsString(ex)))") as? String { poster = GlowrepEngine.image(fromDataURL: u) }
        }
        .onChange(of: mode) { sel = nil }
        .trendPage(data.name.isEmpty ? name : data.name)
    }

    private var modeName: String {
        guard weighted else { return "Bester Wert" }
        return mode == "vol" ? "Meistes Gewicht in einem Training" : mode == "e1" ? "Kraft für 1 Wiederholung, geschätzt" : "Bestes Gewicht"
    }

    private func say(_ d: Double, _ n: Int) -> (String, String) {
        let title: String = data.name.isEmpty ? name : data.name
        guard n >= 2 else { return (title + ".", "Dein Verlauf beginnt mit dem zweiten Training.") }
        if d < 0.01 { return (title + ".", "Seit \(n) Trainings gleich stark.") }
        return ("\(title), plus \(TrendFmt.num(d))\u{00A0}\(unit).", "So viel mehr als beim ersten Mal.")
    }

    @ViewBuilder private var picture: some View {
        if let img = poster ?? thumb {
            Image(uiImage: img).resizable().scaledToFit()
                .frame(maxWidth: .infinity).frame(height: 208)
                .background(HomeTile.tray)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                .modifier(TileBack(inset: 6))
                .accessibilityHidden(true)
        }
    }

    private static func volume(_ s: ExerciseSession?) -> (String, String) {
        var v: Double = 0
        for x in s?.sets ?? [] { v += (x.kg ?? 0) * (x.reps ?? 0) }
        return VolumeText.parts(v)
    }

    private func modeTile(_ m: String, _ value: String, _ u: String, _ label: String) -> some View {
        let vals: [Double] = data.sessions.suffix(12).compactMap { s in
            m == "e1" ? s.sets.compactMap { e1Of($0) }.max() : s.sets.reduce(0) { $0 + ($1.kg ?? 0) * ($1.reps ?? 0) }
        }
        return Button { withAnimation(GlowMotion.swap) { mode = mode == m ? "kg" : m } } label: {
            VStack(alignment: .leading, spacing: 1) {
                ValueText(value: value, unit: u)
                Text(label).font(.subheadline).foregroundStyle(Glow.sub).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 14)
                MiniLine(values: vals).frame(height: 36)
            }
            .modifier(TileBack(selected: mode == m))
        }
        .buttonStyle(TilePress())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Zeigt diesen Wert oben als Kurve")
        .accessibilityAddTraits(mode == m ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: mode)
    }

    private func chart(_ pts: [Pt], best: Pt?, sel selP: Pt?) -> some View {
        Chart {
            ForEach(pts) { p in
                LineMark(x: .value("Tag", p.date), y: .value(unit, p.v))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Glow.ink)
            }
            if let p = pts.last {
                PointMark(x: .value("Tag", p.date), y: .value(unit, p.v)).symbolSize(60).foregroundStyle(Glow.ink)
            }
            if mode == "kg" || !weighted, let g = data.goal {
                RuleMark(y: .value("Ziel", g))
                    .foregroundStyle(Glow.sub.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .annotation(position: .top, alignment: .leading) { Text("Ziel").font(.caption).foregroundStyle(Glow.sub) }
            }
        }
        .chartXSelection(value: $sel)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartYAxis(.hidden)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
        .modifier(CurveEnd(at: selP?.date, value: selP?.v))
        .frame(height: 170)
    }

    private static func nearest(_ pts: [Pt], _ sel: Date?) -> Pt? {
        guard let s = sel else { return nil }
        var out: Pt?
        var gap: TimeInterval = .infinity
        for p in pts {
            let g: TimeInterval = abs(p.date.timeIntervalSince(s))
            if g < gap { gap = g; out = p }
        }
        return out
    }

    private func e1Of(_ x: (kg: Double?, reps: Double?, sec: Double?)) -> Double? {
        guard let kg = x.kg else { return nil }
        let r: Double = data.type == "carry" ? 1 : (x.reps ?? 0)
        return Self.e1(kg, r)
    }

    private static func numText(_ v: Double?) -> String {
        guard let v = v else { return "–" }
        return TrendFmt.num(v)
    }

    private var bestE1: Double? {
        data.sessions.flatMap { s in s.sets.compactMap { e1Of($0) } }.max()
    }

    // Einheiten, in denen der Hauptwert (Gewicht, Wdh. oder Sekunden) einen neuen Bestwert gesetzt hat (ab der 2. Einheit)
    private func recordSessions() -> Set<Int> {
        var out = Set<Int>(), top: Double?
        for s in data.sessions {
            let v: Double?
            switch data.type {
            case "iso": v = s.sets.compactMap(\.sec).max()
            case "bw": v = s.sets.compactMap(\.reps).max()
            default: v = s.sets.compactMap { e1Of($0) }.max()
            }
            guard let v else { continue }
            if let t = top, v > t + 0.001 { out.insert(s.id) }
            top = max(top ?? v, v)
        }
        return out
    }

    private var records: [(String, String, String)] {
        var out: [(String, String, String)] = []
        var heavy: (Double, Double, String)?, reps: (Double, Double, String)?
        for s in data.sessions {
            for x in s.sets {
                switch data.type {
                case "iso":
                    let top: Double = heavy?.0 ?? -1
                    if let sec = x.sec, sec > top { heavy = (sec, 0, s.day) }
                case "bw":
                    let top: Double = heavy?.0 ?? -1
                    if let r = x.reps, r > top { heavy = (r, 0, s.day) }
                default:
                    if let kg = x.kg {
                        let r = x.reps ?? 0
                        let hKg: Double = heavy?.0 ?? -1
                        let hR: Double = heavy?.1 ?? 0
                        if kg > hKg || (kg == hKg && r > hR) { heavy = (kg, r, s.day) }
                        let rKg: Double = reps?.0 ?? 0
                        let rR: Double = reps?.1 ?? -1
                        if r > rR || (r == rR && kg > rKg) { reps = (kg, r, s.day) }
                    }
                }
            }
        }
        switch data.type {
        case "iso": if let h = heavy { out.append(("Längster Satz", "\(TrendFmt.num(h.0)) s", h.2)) }
        case "bw": if let h = heavy { out.append(("Meiste Wdh.", "\(Int(h.0)) Wdh.", h.2)) }
        default:
            if let h = heavy { out.append(("Schwerster Satz", "\(Int(h.1)) × \(TrendFmt.num(h.0))\u{00A0}kg", h.2)) }
            if let r = reps, r.2 != heavy?.2 || r.1 != heavy?.1 { out.append(("Meiste Wdh.", "\(Int(r.1)) × \(TrendFmt.num(r.0))\u{00A0}kg", r.2)) }
        }
        return out
    }
}

// MARK: - Muskelbalance: Sätze je Muskelgruppe gegen den Richtwert

@MainActor
final class BalanceData: ObservableObject {
    @Published var groups: [(String, Double)] = []
    @Published var prev: [String: Double] = [:]
    @Published var loaded = false
    @Published var since: Double = 0     // Tage seit dem ersten Training

    // Wochen, durch die geteilt wird: höchstens der Zeitraum, nie Zeit vor dem ersten Training (KI-Tester 2026-12-28)
    func weeks(_ days: Int) -> Double {
        let span: Double = days == 7 ? 7 : days == 30 ? 30 : 91
        return max(7, min(span, since)) / 7
    }
    // Unter einer Woche sagt „zu kurz“ noch nichts
    var early: Bool { since < 7 }

    func load(_ engine: GlowrepEngine, period: String) async {
        let first = "(function(){var l=sessionsSorted().filter(function(x){return trSess(x[1]).sets>0;}).map(function(x){return x[1].date;}).sort();return l.length?Math.round((parseISO(today())-parseISO(l[0]))/864e5)+1:0;})()"
        since = (await engine.json(first) as? NSNumber)?.doubleValue ?? 0
        let js = """
        (function(p){try{return JSON.stringify(radarData(p,'s').map(function(a){return [a.label,a.v];}));}catch(e){return '';}})(\(jsString(period)))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [[Any]] else { loaded = true; return }
        groups = o.map { ($0.first as? String ?? "", ($0.count > 1 ? $0[1] as? NSNumber : nil)?.doubleValue ?? 0) }
        loaded = true
    }
}

extension BalanceData {
    // Richtwert nach Schoenfeld et al. 2017: 10 bis 20 Sätze pro Woche. Nennt die Gruppe, die am weitesten darunter liegt.
    func weakest(weeks: Double) -> String? {
        groups.map { ($0.0, $0.1 / weeks) }.filter { $0.1 < 10 }.min { $0.1 < $1.1 }?.0
    }
}

// Muskelgruppen im Satz: „Beine kommen“, „Rücken kommt“
enum MuscleNoun {
    static func many(_ name: String) -> Bool { ["Schultern", "Arme", "Beine"].contains(name) }
}

struct MuscleBalanceDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = BalanceData()
    @State private var days = 30

    private var weeks: Double { data.weeks(days) }

    var body: some View {
        let perWeek: [(String, Double)] = data.groups.map { ($0.0, $0.1 / weeks) }
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if data.loaded { PageSay(fact: say(perWeek).0, meaning: say(perWeek).1) }
                SpanPicker(days: $days, spans: Array(TrendsSpan.all.prefix(3)))
                RowCard(data: perWeek, id: \.0) { m in row(m.0, m.1, turn: perWeek.firstIndex { $0.0 == m.0 } ?? 0) }
                SmallPrint("Sätze pro Woche. Graues Stück: 10 bis 20, der Bereich, in dem Muskeln gut wachsen.")
                if let t = tip(perWeek) { NoteTile(title: "Vorschlag", text: t) }
                SmallPrint("Hilfsmuskeln zählen anteilig. Richtwert nach Schoenfeld et al. 2017.")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(days)-\(engine.ready)") { if engine.ready { await data.load(engine, period: "\(days)") } }
        .trendPage("Muskelbalance")
    }

    private func row(_ name: String, _ v: Double, turn: Int) -> some View {
        let n = Int(v.rounded())
        let bar = OwnRange(pos: v / 30, lo: 10.0 / 30, hi: 20.0 / 30, turn: turn)
        let count = Text("\(n) \(n == 1 ? "Satz" : "Sätze")").font(.body).monospacedDigit().fixedSize()
        let title = Text(name).font(.body.weight(.semibold)).fixedSize()
        return Group {
            if Glow.largeText {
                // Balken unter Name und Zahl: der Text darunter erklärt ihn, er darf nicht fehlen
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { title; Spacer(minLength: 4); count }
                        VStack(alignment: .leading, spacing: 2) { title; count }
                    }
                    bar
                }
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 12) {
                    title.frame(minWidth: 88, alignment: .leading)
                    bar
                    count.frame(minWidth: 74, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(n) Sätze pro Woche, \(v < 10 ? "unter dem" : v > 20 ? "über dem" : "im") Richtwert")
    }

    private func say(_ p: [(String, Double)]) -> (String, String) {
        guard p.contains(where: { $0.1 > 0 }) else { return ("Noch keine Sätze.", "Nach dem ersten Training siehst du, was zu kurz kommt.") }
        if data.early { return ("Deine erste Woche läuft.", "Nach sieben Tagen siehst du, was zu kurz kommt.") }
        let low = p.filter { $0.1 < 10 }.sorted { $0.1 < $1.1 }
        if low.count == p.count { return ("Da geht überall noch mehr.", "Ab 10 Sätzen pro Woche wachsen Muskeln am besten.") }
        if let l = low.first {
            let more = Int((10 - l.1).rounded(.up))
            return ("\(l.0) \(MuscleNoun.many(l.0) ? "kommen" : "kommt") zu kurz.", more == 1 ? "Ein Satz mehr pro Woche gleicht es aus." : "\(CountWord.of(more, start: true)) Sätze mehr pro Woche gleichen es aus.")
        }
        if let h = p.filter({ $0.1 > 20 }).max(by: { $0.1 < $1.1 }) { return ("\(h.0) \(MuscleNoun.many(h.0) ? "bekommen" : "bekommt") am meisten.", "Achte hier auf genug Erholung.") }
        return ("Gut ausgeglichen.", "Jeder Bereich bekommt genug Sätze.")
    }

    private func tip(_ p: [(String, Double)]) -> String? {
        if data.early { return nil }
        // Dieselbe Gruppe wie im Satz oben: ganz ohne Sätze hilft nur eine neue Übung
        let none: [String] = p.filter { $0.1 <= 0 }.map(\.0)
        if !none.isEmpty, none.count < p.count { return "Nimm für \(MuscleRecoveryData.list(Array(none.prefix(2)))) eine Übung in deinen Plan auf." }
        let low = p.filter { $0.1 < 10 && $0.1 > 0 }.sorted { $0.1 < $1.1 }.map(\.0)
        guard !low.isEmpty, low.count < p.count else { return nil }
        return "Häng bei \(MuscleRecoveryData.list(Array(low.prefix(2)))) an zwei Übungen je einen Satz an. Das kostet etwa fünf Minuten."
    }
}

// MARK: - Ziel & Gewicht

struct GoalRow: Identifiable {
    let id: String
    let name: String
    let base: Double
    let cur: Double
    let goal: Double
    let unit: String
    let frac: Double
}

@MainActor
final class GoalData: ObservableObject {
    @Published var weights: [(Date, Double)] = []
    @Published var bwGoal: Double?
    @Published var bwStart: Double?
    @Published var goals: [GoalRow] = []
    @Published var overall: Double?
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        let js = """
        (function(){try{var bw=(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}).map(function(x){return [x.d,+x.kg];});
          var g=[];Object.keys(TRACK).forEach(function(ex){var f=goalFrac(ex),v=goalVals(ex);if(f==null||!v||!EX[ex])return;var t=TRACK[ex].type;
            g.push([ex,EX[ex].n,v.base,v.cur,v.goal,t==='iso'?'s':t==='bw'?'Wdh.':'kg',f]);});
          g.sort(function(a,b){return b[6]-a[6];});return JSON.stringify({bw:bw,goal:bwGoalVal(),start:num(S.profile.bwStart),g:g,ov:overall().pct});}catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        weights = (o["bw"] as? [[Any]] ?? []).compactMap { a in
            guard let day = a.first as? String, let date = GlowrepShared.date(day, time: "12:00"), let kg = n(a.count > 1 ? a[1] : nil) else { return nil }
            return (date, kg)
        }
        bwGoal = n(o["goal"])
        bwStart = n(o["start"])
        overall = n(o["ov"])
        goals = (o["g"] as? [[Any]] ?? []).map { a in
            GoalRow(id: a.first as? String ?? "", name: a.count > 1 ? a[1] as? String ?? "" : "",
                    base: n(a.count > 2 ? a[2] : nil) ?? 0, cur: n(a.count > 3 ? a[3] : nil) ?? 0, goal: n(a.count > 4 ? a[4] : nil) ?? 0,
                    unit: a.count > 5 ? a[5] as? String ?? "" : "", frac: n(a.count > 6 ? a[6] : nil) ?? 0)
        }
        loaded = true
    }
}

struct GoalWeightDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = GoalData()
    @State private var days = 90
    @State private var addWeight = false     // Blatt „Messung eintragen“ (KI-Tester 2026-12-24: Seite bat ums Eintragen, hatte aber keinen Knopf)
    @State private var all = false
    @State private var editing: WeighIn?

    private struct WeighIn: Identifiable { let date: Date; let kg: Double; var id: Date { date } }

    private var now: Double? { data.weights.last?.1 }
    private var start: Double? { data.bwStart ?? data.weights.first?.1 }

    var body: some View {
        let since: Date = days == 0 ? .distantPast : (Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? .distantPast)
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if data.loaded { PageSay(fact: say.0, meaning: say.1) }
                SpanPicker(days: $days, spans: Array(TrendsSpan.all.dropFirst()) + [(0, "Alles")])
                WeightOutlook(all: data.weights, goal: data.bwGoal, from: since)
                .modifier(TileBack())
                Button("Messung eintragen") { addWeight = true }.buttonStyle(NowPrimaryStyle()).padding(.vertical, 4)
                tiles
                if !data.weights.isEmpty { list }
                if !data.goals.isEmpty { goals }
                FactRows(topics: [.food])
                Button("Ziel ändern") { engine.show("setup") }.buttonStyle(PlainLinkStyle())
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
        .sheet(isPresented: $addWeight) {
            WeightEntrySheet(start: now ?? data.bwStart, weights: data.weights) { day, kg in
                Task {
                    await GlowrepHealth.shared.addManualWeight(engine, day: day, kilograms: kg)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await data.load(engine)
                }
            }
            .presentationDetents([.large])
        }
        .sheet(item: $editing) { w in
            let day: String = WeightEntrySheet.day(w.date)
            WeightEntrySheet(weights: data.weights, edit: (w.date, w.kg), onDelete: { Task { await GlowrepHealth.shared.removeWeight(engine, day: day) } }) { d, kg in
                Task { await GlowrepHealth.shared.changeWeight(engine, old: day, day: d, kilograms: kg) }
            }
        }
        .trendPage("Ziel und Gewicht")
    }

    private var say: (String, String) {
        guard let n = now else { return ("Dein Gewicht fehlt noch.", "Mit der ersten Messung beginnt deine Kurve.") }
        guard let g = data.bwGoal else { return ("Du wiegst \(ProfileEditor.fmt(n))\u{00A0}kg.", "Mit einem Ziel siehst du hier den Weg dorthin.") }
        let left: Double = abs(n - g)
        if left < 0.3 { return ("Ziel erreicht.", "Jetzt geht es ums Halten.") }
        let fact = "Noch \(TrendFmt.num(left))\u{00A0}kg bis \(ProfileEditor.fmt(g))."
        if let e = WeightCurve.arrival(data.weights, goal: g) { return (fact, "Bei diesem Tempo bist du im \(WeightCurve.month(e)) da.") }
        guard let p = WeightPace.perWeek(data.weights) else { return (fact, "Mit mehr Messungen siehst du, wann du da bist.") }
        return (fact, abs(p) < 0.05 ? "Dein Gewicht hält sich gerade." : "Gerade geht es in die andere Richtung.")
    }

    @ViewBuilder private var tiles: some View {
        if let s = start, let n = now, let g = data.bwGoal, abs(s - g) > 0.1 {
            let done: Double = (n - s) / (g - s)
            let end: Date? = WeightCurve.arrival(data.weights, goal: g)
            HomeTileRow {
                // Noch nichts geschafft: „0 kg geschafft“ half niemandem, dann der heutige Stand
                if done > 0.005 {
                    ValueTile(value: TrendFmt.num(abs(n - s)), unit: "kg", label: "geschafft seit \(ProfileEditor.fmt(s))\u{00A0}kg") { MeterBar(share: done) }
                } else {
                    ValueTile(value: ProfileEditor.fmt(n), unit: "kg", label: abs(n - s) < 0.05 ? "dein Start" : "heute, Start \(ProfileEditor.fmt(s))\u{00A0}kg") { MeterBar(share: 0) }
                }
                if let e = end {
                    ValueTile(value: TrendFmt.date(GlowrepShared.day(e), "d."), unit: WeightCurve.month(e), label: "Ziel erreicht") {
                        Text("Bei gleichem Tempo").font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ValueTile(value: ProfileEditor.fmt(g), unit: "kg", label: "dein Ziel")
                }
            }
        }
    }

    private var list: some View {
        let rows: [(Date, Double)] = Array(data.weights.reversed())
        return VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: "Messungen")
            RowCard(data: Array(rows.prefix(all ? 60 : 3)), id: \.0) { m in
                Button { editing = WeighIn(date: m.0, kg: m.1) } label: {
                    LineRow(title: HealthDay.label(GlowrepShared.day(m.0)), chevron: true) {
                        Text("\(ProfileEditor.fmt(m.1))\u{00A0}kg").font(.body).monospacedDigit().foregroundStyle(.primary).fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Ändern oder löschen")
            }
            if rows.count > 3 { Button(all ? "Weniger zeigen" : "Mehr zeigen") { withAnimation(GlowMotion.swap) { all.toggle() } }.buttonStyle(PlainLinkStyle()) }
        }
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: "Kraftziele")
            RowCard(data.goals) { g in
                Button { engine.js("openStat(\(jsString(g.id)))") } label: {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(g.name).font(.body.weight(.semibold)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if g.frac >= 1 { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Glow.ink).accessibilityLabel("Erreicht") }
                            Text("\(TrendFmt.num(g.cur)) von \(TrendFmt.num(g.goal))\u{00A0}\(g.unit)").font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit().fixedSize()
                        }
                        MeterBar(share: g.frac)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            SmallPrint("Bestwert, umgerechnet auf die Wiederholungen in deinem Plan. Der Balken zeigt den Weg seit dem Start.")
        }
    }
}
