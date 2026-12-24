import SwiftUI
import Charts

// MARK: - Trends: jede Kachel öffnet ihre eigene Detailseite (Jonas 2026-12-08, Bild 10)
//
// Fehler vorher: alle Trends-Kacheln standen in EINER Listenzeile. Ein Tipp in eine Listenzeile löst jeden
// NavigationLink darin aus, deshalb gingen Schlaf, Erholung und Belastung gleichzeitig auf (oben lag Belastung,
// Zurück zeigte Erholung, dann Schlaf). Jetzt sind die Kacheln normale Knöpfe, die über openTrend genau
// eine Seite öffnen. Das navigationDestination dafür sitzt am Tab (GlowrepNativeViews.swift).

enum TrendRoute: Hashable, Identifiable {
    case health(CoachKind), training, muscles, balance, goal, progress, vitals, fitAge, sport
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
        }
    }
}

// MARK: - Körperwerte (früher auf Home): Kacheln mit Normalbereich, Tipp öffnet die Erklärung

struct VitalsTrendPage: View {
    @State private var open: HealthMetric?
    private var today: String { GlowrepShared.day(Date()) }

    var body: some View {
        let rows = VitalsSummary.metrics.map { ($0, CoachHistory.shared.series($0)) }.filter { !$0.1.isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                TrendHeader(title: "Körperwerte", sub: "Jeweils die letzte Messung, verglichen mit deinen 30 Tagen davor")
                if rows.isEmpty {
                    Text("Noch keine Körperwerte. Mit der Apple Watch erscheinen hier Ruhepuls, HRV, Atemfrequenz und mehr.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(rows, id: \.0) { item in
                    Button { open = item.0 } label: { MetricTile(metric: item.0, points: item.1, day: MetricTile.lastDay(item.1, today)) }
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .readableWidth()
        .sheet(item: $open) { m in MetricDetail(metric: m, day: today) }
        .trendPage("Körperwerte")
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

// Großer Titel oben auf jeder Detailseite (kein großer Navigationstitel: der rutscht beim Zurückwischen)
struct TrendHeader: View {
    let title: String
    let sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.largeTitle.bold())
            if !sub.isEmpty { Text(sub).font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TrendDelta: View {
    let text: String
    let up: Bool?
    var dir: Bool?? = nil   // eigene Pfeilrichtung, wenn „gut“ nicht „mehr“ heißt (Gewicht beim Abnehmen)
    var body: some View {
        let a: Bool? = dir ?? up
        HStack(spacing: 3) {
            Image(systemName: a == true ? "arrow.up.right" : a == false ? "arrow.down.right" : "arrow.right").symbolA11y(a == true ? "arrow.up.right" : a == false ? "arrow.down.right" : "arrow.right")
            Text(text)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(up == true ? Color.green : up == false ? Color.orange : Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background((up == true ? Color.green : up == false ? Color.orange : Color.secondary).opacity(0.12), in: Capsule())
    }
}

struct TrendStat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

struct TrendTip: View {
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "sparkle").symbolA11y("sparkle").foregroundStyle(.secondary)
            Text(LocalizedStringKey(text)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemFill).opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct TrendBarTitle: ViewModifier {
    let title: String
    let header: Bool
    @State private var shown = false
    func body(content: Content) -> some View {
        if #available(iOS 18, *), header {
            content
                .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y + g.contentInsets.top > 44 } action: { _, v in
                    withAnimation(.easeOut(duration: 0.2)) { shown = v }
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
    // header: die Seite zeigt den Titel selbst groß. Dann erscheint er oben erst beim Scrollen, sonst stand er doppelt da (KI-Tester 2026-12-24)
    func trendPage(_ title: String, header: Bool = true) -> some View {
        modifier(TrendBarTitle(title: title, header: header))
            .readableWidth()
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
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
        let colors = CoachColors.colors(kind, nil)
        let selP: P? = sel.flatMap { s in pts.first { Calendar.current.isDate($0.date, inSameDayAs: s) } }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: kind.title, sub: "Verlauf · " + TrendFmt.range(from, today))
                Picker("Zeitraum", selection: $days) {
                    Text("Woche").tag(7)
                    Text("Monat").tag(30)
                    Text("3 Monate").tag(90)
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: days)

                HomeCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(selP.map { TrendFmt.weekdayShort($0.day) } ?? "Durchschnitt").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(Self.headline(selP?.v, avg))
                                        .scaledFont(size: 34, weight: .bold, design: .rounded).monospacedDigit()
                                        .contentTransition(.numericText())
                                    Text(kind == .strain ? "%" : "/ 100").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let a = avg, let p = pavg {
                                let d = Int((a - p).rounded())
                                let dt: String = TrendFmt.signed(Double(d), "\(abs(d)) ggü. davor")
                                let dir: Bool? = kind == .strain ? nil : TrendFmt.trend(Double(d), 3)
                                TrendDelta(text: dt, up: dir)
                            }
                        }
                        if pts.isEmpty {
                            Text(kind == .strain ? "Noch keine Pulsdaten der Apple Watch." : "Noch keine Daten in diesem Zeitraum.")
                                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
                        } else {
                            Chart {
                                ForEach(pts) { p in
                                    BarMark(x: .value("Tag", p.date, unit: .day), y: .value(kind.title, p.v))
                                        .foregroundStyle(LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top))
                                        .opacity(selP == nil || selP?.day == p.day ? 1 : 0.35)
                                        .cornerRadius(days == 7 ? 6 : 2)
                                }
                                if let a = avg {
                                    RuleMark(y: .value("Schnitt", a))
                                        .foregroundStyle(Color.secondary.opacity(0.6))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                                }
                            }
                            .chartXSelection(value: $sel)
                            .chartYScale(domain: 0...100)
                            .chartYAxis { AxisMarks(position: .trailing, values: [0, 50, 100]) { _ in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15)); AxisValueLabel() } }
                            .chartXAxis {
                                if days == 7 {
                                    AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
                                } else {
                                    AxisMarks(values: .stride(by: .day, count: days == 30 ? 7 : 21)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
                                }
                            }
                            .chartXScale(domain: HealthDay.date(from).addingTimeInterval(-12 * 3600)...HealthDay.date(today).addingTimeInterval(12 * 3600))
                            .frame(height: 150)
                            Divider()
                            HStack(spacing: 0) {
                                TrendStat(value: TrendFmt.intText(best?.v), label: "Bester · \(best.map { ScoreDetail.weekday($0.day) } ?? "")")
                                TrendStat(value: TrendFmt.intText(low?.v), label: "Tiefster · \(low.map { ScoreDetail.weekday($0.day) } ?? "")")
                                TrendStat(value: companionAvg(from) ?? "–", label: "Ø " + companion.title)
                            }
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: selP?.day)

                if let t = tip(pts: pts, avg: avg, pavg: pavg, best: best, low: low) { TrendTip(text: t) }

                MetricTrends(kind: kind, day: today, latest: true)

                if !pts.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Tage")
                        VStack(spacing: 0) {
                            ForEach(Array(pts.reversed().enumerated()), id: \.element.id) { i, p in
                                if i > 0 { Divider().padding(.leading, 16) }
                                NavigationLink(value: HealthRoute(kind: kind, day: p.day)) {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(HealthDay.label(p.day)).font(.subheadline.weight(.semibold))
                                            if let c = companionText(p.day) { Text(c).font(.caption).foregroundStyle(.secondary) }
                                        }
                                        Spacer()
                                        Circle().fill((colors.last ?? .gray).opacity(0.85)).frame(width: 7, height: 7)
                                        Text("\(p.v)").font(.headline).monospacedDigit()
                                        Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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

    private func companionAvg(_ from: String) -> String? {
        let v = CoachHistory.shared.series(companion).filter { $0.day >= from && $0.day <= today }.map(\.v)
        guard !v.isEmpty else { return nil }
        let f = companion.format(v.reduce(0, +) / Double(v.count))
        return f.1.isEmpty ? f.0 : "\(f.0) \(f.1)"
    }

    private func companionText(_ day: String) -> String? {
        guard let p = CoachHistory.shared.series(companion).first(where: { $0.day == day }) else { return nil }
        let f = companion.format(p.v)
        return "\(companion.title) \(f.0)\(f.1.isEmpty ? "" : " " + f.1)"
    }

    // „gestern (14. Dezember)“, „Donnerstag (10. Dezember)“: mitten im Satz klein, Datum in Klammern
    static func inSentence(_ day: String) -> String {
        let today = GlowrepShared.day(Date())
        let d = TrendFmt.date(day, "d. MMMM")
        if day == today { return "heute (\(d))" }
        if day == CoachMath.addDays(today, -1) { return "gestern (\(d))" }
        return "\(TrendFmt.date(day, "EEEE")) (\(d))"
    }

    private func tip(pts: [P], avg: Double?, pavg: Double?, best: P?, low: P?) -> String? {
        guard pts.count >= 3, let a = avg else { return nil }
        var s: [String] = []
        if let p = pavg {
            let d = Int((a - p).rounded())
            if abs(d) >= 3 {
                s.append(kind == .strain
                         ? "Du hast dich im Schnitt **\(abs(d)) Punkte \(d > 0 ? "mehr" : "weniger")** belastet als im Zeitraum davor."
                         : "Dein \(kind == .sleep ? "Schlafwert" : "Erholungswert") liegt im Schnitt **\(abs(d)) Punkte \(d > 0 ? "höher" : "tiefer")** als im Zeitraum davor.")
            } else {
                s.append("Dein Schnitt ist stabil zum Zeitraum davor.")
            }
        }
        if let b = best, let l = low, b.v - l.v >= 10 {
            s.append("Der beste Tag war \(Self.inSentence(b.day)) mit \(b.v), der schwächste \(Self.inSentence(l.day)) mit \(l.v).")
        }
        return s.isEmpty ? nil : s.joined(separator: " ")
    }
}

// MARK: - 2 · Training: Verlauf

struct TrainingSessionRow: Identifiable {
    let id: Int
    let day: String
    let title: String
    let letter: String
    let min: Double
    let sets: Double
    let vol: Double
    let kcal: Double
}

@MainActor
final class TrainingTrendData: ObservableObject {
    @Published var series: [String: [Double]] = [:]
    @Published var avg: [String: Double] = [:]
    @Published var labels: [String] = []
    @Published var buckets: [String] = []
    @Published var total: [String: Double] = [:]
    @Published var prev: [String: Double]?
    @Published var list: [TrainingSessionRow] = []
    @Published var from = ""
    @Published var to = ""
    @Published var loaded = false

    func load(_ engine: GlowrepEngine, period: String) async {
        let js = """
        (function(p){try{var R=trRange(p),n=TR_P[p][1],o={td:{},lab:[],bs:[],tot:{n:0,min:0,kcal:0,vol:0,sets:0},prev:null,list:[],from:R.from,to:R.to};
          ['min','vol','sets','kcal'].forEach(function(m){var t=trendData(p,m);o.td[m]={v:t.vals,a:t.avg};o.lab=t.labels;});
          if(p==='7'||p==='30'){for(var d=R.from;d<=R.to;d=addDays(d,1))o.bs.push(d);}else if(p==='90'){var w=monday(R.from);while(w<=R.to){o.bs.push(w);w=addDays(w,7);}}else{var t0=parseISO(R.to);for(var k=11;k>=0;k--)o.bs.push(iso(new Date(t0.getFullYear(),t0.getMonth()-k,1)));}
          function add(a,r){a.n++;a.min+=r.min;a.kcal+=r.kcal;a.vol+=r.vol;a.sets+=r.sets;}
          trSessions(R.from,R.to).forEach(function(x){var s=x[1],r=trSess(s),D=DAYS[s.day]||{};add(o.tot,r);o.list.push([s.date,dayName(s.day,s.date),s.day,r.min,r.sets,r.vol,r.kcal]);});
          if(p==='7'||p==='30'){o.prev={n:0,min:0,kcal:0,vol:0,sets:0};trSessions(addDays(R.from,-n),addDays(R.from,-1)).forEach(function(x){add(o.prev,trSess(x[1]));});}
          o.list.reverse();return JSON.stringify(o);
        }catch(e){return '';}})(\(jsString(period)))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        var se: [String: [Double]] = [:], av: [String: Double] = [:]
        for (k, v) in o["td"] as? [String: Any] ?? [:] {
            let x = v as? [String: Any] ?? [:]
            se[k] = (x["v"] as? [Any] ?? []).map { n($0) }
            av[k] = n(x["a"])
        }
        series = se; avg = av
        labels = (o["lab"] as? [Any] ?? []).map { $0 as? String ?? "" }
        buckets = (o["bs"] as? [Any] ?? []).map { $0 as? String ?? "" }
        total = (o["tot"] as? [String: Any] ?? [:]).mapValues { n($0) }
        prev = (o["prev"] as? [String: Any])?.mapValues { n($0) }
        list = (o["list"] as? [[Any]] ?? []).enumerated().map { i, a in
            TrainingSessionRow(id: i, day: a.first as? String ?? "", title: a.count > 1 ? a[1] as? String ?? "" : "",
                               letter: a.count > 2 ? a[2] as? String ?? "" : "",
                               min: a.count > 3 ? n(a[3]) : 0, sets: a.count > 4 ? n(a[4]) : 0,
                               vol: a.count > 5 ? n(a[5]) : 0, kcal: a.count > 6 ? n(a[6]) : 0)
        }
        from = o["from"] as? String ?? ""
        to = o["to"] as? String ?? ""
        loaded = true
    }
}

// Balkendiagramm mit Kategorien (Index als Text): Balken haben so immer eine Breite.
// Vorher stand der Index als Zahl auf der x-Achse, .ratio-Breiten wurden dort 0 Pixel breit (leere Training-Kachel).
struct TrainingBars: View {
    let vals: [Double]
    let labels: [String]
    let avg: Double
    var selected: Binding<String?>? = nil
    var height: CGFloat = 110

    var body: some View {
        let sel = selected?.wrappedValue
        let chart = Chart {
            ForEach(Array(vals.enumerated()), id: \.offset) { i, v in
                BarMark(x: .value("Tag", String(i)), y: .value("Wert", v), width: .ratio(0.62))
                    .foregroundStyle(Glow.ink)
                    .opacity(sel == nil || sel == String(i) ? 1 : 0.3)
                    .cornerRadius(vals.count <= 12 ? 5 : 2)
            }
            if avg > 0 {
                RuleMark(y: .value("Schnitt", avg)).foregroundStyle(Color.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
        }
        .chartXAxis {
            AxisMarks(values: vals.indices.map { String($0) }) { v in
                AxisValueLabel(centered: true) {
                    if let s = v.as(String.self), let i = Int(s), i < labels.count, !labels[i].isEmpty {
                        Text(labels[i]).font(.caption2)
                    }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15)) } }
        .frame(height: height)
        if let b = selected { chart.chartXSelection(value: b) } else { chart }
    }
}

struct TrainingTrendDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = TrainingTrendData()
    @State private var period: String = { let d = UserDefaults.standard.integer(forKey: TrendsPeriod.key); return [7, 30, 90, 365].contains(d) ? "\(d)" : "30" }()
    @AppStorage("glowrep.trends.metric") private var metric = "min"
    @State private var sel: String?

    private static let metrics: [(String, String)] = [("min", "Zeit"), ("vol", "Volumen"), ("sets", "Sätze"), ("kcal", "kcal")]

    var body: some View {
        let vals = data.series[metric] ?? []
        let selI = sel.flatMap { Int($0) }.flatMap { $0 < vals.count ? $0 : nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Training", sub: data.from.isEmpty ? "" : TrendFmt.range(data.from, data.to))
                Picker("Zeitraum", selection: $period) {
                    ForEach(TrendsSpan.all, id: \.0) { Text($0.1).tag(String($0.0)) }
                }
                .pickerStyle(.segmented)

                HomeCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Wert", selection: $metric) {
                            ForEach(Self.metrics, id: \.0) { m in Text(m.1).tag(m.0) }
                        }
                        .pickerStyle(.segmented)
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(selI.map { bucketLabel($0) } ?? "Gesamt").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                Text(TrendsBoard.fmt(metric, headValue(selI, vals)))
                                    .scaledFont(size: 34, weight: .bold, design: .rounded).monospacedDigit()
                                    .contentTransition(.numericText())
                            }
                            Spacer()
                            if let p = data.prev, let cur = data.total[metric], let pv = p[metric], pv > 0 || cur > 0 {
                                let d = cur - pv
                                let dt: String = TrendFmt.signed(d, TrendsBoard.fmt(metric, abs(d)))
                                TrendDelta(text: dt, up: TrendFmt.trend(d, 0.5))
                            }
                        }
                        if vals.contains(where: { $0 > 0 }) {
                            TrainingBars(vals: vals, labels: data.labels, avg: data.avg[metric] ?? 0, selected: $sel, height: 150)
                        } else {
                            Text(data.loaded ? "In diesem Zeitraum noch kein Training." : " ").font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 90)
                        }
                        Divider()
                        HStack(spacing: 0) {
                            let n = data.total["n"] ?? 0
                            TrendStat(value: "\(Int(n))", label: Int(n) == 1 ? "Training" : "Trainings")
                            TrendStat(value: n > 0 ? TrendsBoard.fmt("min", (data.total["min"] ?? 0) / n) : "–", label: "Ø pro Training")
                            TrendStat(value: TrendsBoard.fmt("vol", data.total["vol"] ?? 0), label: "Volumen")
                            TrendStat(value: TrendsBoard.fmt("kcal", data.total["kcal"] ?? 0), label: "kcal")
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: metric)
                .sensoryFeedback(.selection, trigger: sel)

                if let t = tip { TrendTip(text: t) }
                FactRows(topics: [.strength])

                if !data.list.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Trainings")
                        VStack(spacing: 0) {
                            ForEach(Array(data.list.enumerated()), id: \.element.id) { i, s in
                                if i > 0 { Divider().padding(.leading, 66) }
                                HStack(spacing: 12) {
                                    Text(s.letter.count <= 2 ? s.letter : "•")
                                        .font(.headline).foregroundStyle(Glow.onInk)
                                        .frame(width: 40, height: 40)
                                        .background(Glow.ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                        Text("\(TrendFmt.weekdayShort(s.day)) · \(TrendsBoard.fmt("min", s.min)) · \(Int(s.sets)) \(Int(s.sets) == 1 ? "Satz" : "Sätze")")
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 6)
                                    if s.vol > 0 { Text(TrendsBoard.fmt("vol", s.vol)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit() }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(period)-\(engine.ready)") {
            sel = nil
            if engine.ready { await data.load(engine, period: period) }
        }
        .trendPage("Training")
    }

    private func headValue(_ i: Int?, _ vals: [Double]) -> Double {
        if let i = i, i < vals.count { return vals[i] }
        return data.total[metric] ?? 0
    }

    private func bucketLabel(_ i: Int) -> String {
        guard i < data.buckets.count else { return "" }
        let d = data.buckets[i]
        switch period {
        case "90": return "Woche ab " + TrendFmt.short(d)
        case "365": return TrendFmt.date(d, "MMMM yyyy")
        default: return TrendFmt.weekdayShort(d)
        }
    }

    private var tip: String? {
        let n = Int(data.total["n"] ?? 0)
        guard data.loaded else { return nil }
        if n == 0 { return nil }
        var s: [String] = []
        if let p = data.prev {
            let pn = Int(p["n"] ?? 0)
            if n > pn { s.append("**\(n - pn) Training\(n - pn == 1 ? "" : "s") mehr** als im Zeitraum davor.") }
            else if n < pn { s.append("\(pn - n) Training\(pn - n == 1 ? "" : "s") weniger als im Zeitraum davor.") }
            else { s.append("Genauso viele Trainings wie im Zeitraum davor.") }
            let v = data.total["vol"] ?? 0, pv = p["vol"] ?? 0
            if pv > 0, v > 0 {
                let pct = Int(((v - pv) / pv * 100).rounded())
                if abs(pct) >= 5 {
                    let sg: String = TrendFmt.sign(Double(pct))
                    let verb: String = pct > 0 ? "gestiegen" : "gesunken"
                    s.append("Dein Volumen ist um **\(sg)\(abs(pct)) %** \(verb).")
                }
            }
        }
        if let longest = data.list.max(by: { $0.min < $1.min }), data.list.count > 1 {
            s.append("Längstes Training: \(longest.title) am \(TrendFmt.short(longest.day)) mit \(TrendsBoard.fmt("min", longest.min)).")
        }
        return s.isEmpty ? nil : s.joined(separator: " ")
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
        let missing = items.map(\.id).filter { thumbs[$0] == nil }
        guard !missing.isEmpty else { return }
        let list = missing.map { jsString($0) }.joined(separator: ",")
        guard let t = await engine.json("GW.thumbs([\(list)])") as? [String: Any] else { return }
        var m = thumbs
        for (k, v) in t { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { m[k] = img } }
        thumbs = m
    }
}

struct ExerciseRoute: Hashable {
    let id: String
    let name: String
}

struct ExerciseThumb: View {
    let image: UIImage?
    var size: CGFloat = 42
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(RadialGradient(colors: [Color(white: 0.30), Color(white: 0.11)], center: .init(x: 0.5, y: 0.35), startRadius: 2, endRadius: size))
            if let img = image {
                Image(uiImage: img).resizable().scaledToFill().frame(width: size, height: size).accessibilityHidden(true)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            } else {
                Image(systemName: "figure.strengthtraining.traditional").symbolA11y("figure.strengthtraining.traditional").font(.system(size: size * 0.42)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .frame(width: size, height: size)
    }
}

struct MiniLine: View {
    let values: [Double]
    let up: Bool
    var body: some View {
        Chart {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                LineMark(x: .value("i", i), y: .value("v", v))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(up ? Color.green : Color.secondary)
            }
            if let l = values.last {
                PointMark(x: .value("i", values.count - 1), y: .value("v", l)).symbolSize(20).foregroundStyle(up ? Color.green : Color.secondary)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartLegend(.hidden)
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
        let up = list.filter { $0.delta > 0 }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Fortschritt", sub: data.loaded ? "\(list.count) Übungen trainiert · \(up) gesteigert" : "")
                Picker("Zeitraum", selection: $period) {
                    ForEach(TrendsSpan.all.prefix(3), id: \.0) { Text($0.1).tag($0.0) }
                    Text("Alles").tag(0)
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: period)
                HStack {
                    Text(period == 0 ? "Seit deinem Start" : "Bester Wert im Zeitraum gegen den Wert davor")
                        .font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Picker("Sortieren", selection: $sort) {
                            Text("Größte Steigerung").tag("gain")
                            Text("Zuletzt trainiert").tag("last")
                            Text("A–Z").tag("az")
                        }
                    } label: {
                        HStack(spacing: 3) { Text("Sortieren"); Image(systemName: "chevron.up.chevron.down").symbolA11y("chevron.up.chevron.down") }.font(.subheadline)
                    }
                }
                .padding(.horizontal, 4)

                if !data.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                } else if list.isEmpty {
                    HomeCard {
                        Text(period == 0 ? "Nach deinem ersten Training siehst du hier jede Übung mit ihrem Verlauf." : "In diesem Zeitraum hast du noch keine Übung trainiert.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { Divider().padding(.leading, 70) }
                            NavigationLink(value: ExerciseRoute(id: r.ex.id, name: r.ex.name)) { row(r) }
                                .buttonStyle(.plain)
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                Button { engine.js("openLib()") } label: {
                    Label("Alle Übungen in der Bibliothek", systemImage: "books.vertical.fill").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false)
                .buttonBorderShape(.capsule)
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .navigationDestination(for: ExerciseRoute.self) { r in
            ExerciseProgressDetail(ex: r.id, name: r.name, thumb: data.thumbs[r.id]).environmentObject(engine)
        }
        .task(id: engine.ready) { if engine.ready { await data.load(engine) } }
        .trendPage("Fortschritt")
    }

    private static func pctText(_ pct: Double, _ changed: Bool) -> String {
        guard changed else { return "±0" }
        let n: Int = Int((abs(pct) * 100).rounded())
        return TrendFmt.signed(pct, "\(n) %")
    }

    private func row(_ r: Row) -> some View {
        let up = r.delta > 0.0001
        let down = r.delta < -0.0001
        return HStack(spacing: 12) {
            ExerciseThumb(image: data.thumbs[r.ex.id])
            VStack(alignment: .leading, spacing: 2) {
                Text(r.ex.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("\(TrendFmt.num(r.start)) → \(TrendFmt.num(r.now)) \(r.ex.unit)").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if r.line.count >= 2 {
                MiniLine(values: r.line, up: up).frame(width: 64, height: 28)
            }
            VStack(alignment: .trailing, spacing: 1) {
                Text(Self.pctText(r.pct, up || down))
                    .font(.subheadline.weight(.bold)).monospacedDigit()
                    .foregroundStyle(up ? Color.green : Color.secondary)
                if up || down {
                    Text(TrendFmt.signed(r.delta, TrendFmt.num(abs(r.delta)) + " " + r.ex.unit)).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .frame(minWidth: 52, alignment: .trailing)
            Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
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
    @Published var goal: Double?
    @Published var baseline: Double?
    @Published var sessions: [ExerciseSession] = []
    @Published var loaded = false

    func load(_ engine: GlowrepEngine, ex: String) async {
        let js = """
        (function(ex){try{var t=TRACK[ex].type,h=exHistory(ex);return JSON.stringify({n:EX[ex].n,t:t,g:goalOf(ex),b:metricOf(baselineOf(ex),t),
          h:h.map(function(x){return [x.date,x.sets.map(function(s){return [num(s.kg),num(s.reps),num(s.sec)];})];})});}catch(e){return '';}})(\(jsString(ex)))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        name = o["n"] as? String ?? ""
        type = o["t"] as? String ?? "w"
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
    @State private var sel: Date?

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
        if let kg = s.kg, let r = s.reps { return "\(TrendFmt.num(kg))×\(Int(r))" }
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
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    ExerciseThumb(image: thumb, size: 58)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(data.name.isEmpty ? name : data.name).font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.8)
                        Text("\(data.sessions.count) Einheiten" + (data.sessions.last.map { " · zuletzt \(TrendFmt.short($0.day))" } ?? ""))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 4)

                if weighted {
                    Picker("Ansicht", selection: $mode) {
                        Text("Gewicht").tag("kg")
                        Text("1RM geschätzt").tag("e1")
                        Text("Volumen").tag("vol")
                    }
                    .pickerStyle(.segmented)
                    .sensoryFeedback(.selection, trigger: mode)
                }

                HomeCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(selP.map { TrendFmt.weekdayShort($0.day) } ?? (mode == "vol" ? "Bestes Volumen" : mode == "e1" ? "Bestes 1RM (geschätzt)" : "Bester Wert"))
                                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(Self.numText((selP ?? best)?.v))
                                        .scaledFont(size: 34, weight: .bold, design: .rounded).monospacedDigit()
                                        .contentTransition(.numericText())
                                    Text(unit).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let s = start, let b = best, pts.count >= 2 {
                                let d = b.v - s
                                let dt: String = TrendFmt.signed(d, TrendFmt.num(abs(d)) + " " + unit + " seit Start")
                                TrendDelta(text: dt, up: TrendFmt.trend(d, 0.01))
                            }
                        }
                        if pts.count >= 2 {
                            Chart {
                                ForEach(pts) { p in
                                    LineMark(x: .value("Tag", p.date), y: .value(unit, p.v))
                                        .interpolationMethod(.monotone)
                                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                                        .foregroundStyle(Glow.ink)
                                    PointMark(x: .value("Tag", p.date), y: .value(unit, p.v))
                                        .symbolSize(p.id == best?.id ? 70 : 26)
                                        .foregroundStyle(p.id == best?.id ? Color.green : Glow.ink)
                                }
                                if mode == "kg" || !weighted, let g = data.goal {
                                    RuleMark(y: .value("Ziel", g))
                                        .foregroundStyle(Color.green.opacity(0.7))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                        .annotation(position: .top, alignment: .trailing) { Text("Ziel").font(.caption2.weight(.bold)).foregroundStyle(.green) }
                                }
                                if let p = selP {
                                    RuleMark(x: .value("Tag", p.date)).foregroundStyle(Color.secondary.opacity(0.35))
                                }
                            }
                            .chartXSelection(value: $sel)
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15)); AxisValueLabel() } }
                            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                            .frame(height: 170)
                        } else if data.loaded {
                            Text("Nach der zweiten Einheit siehst du hier deine Kurve.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Divider()
                        HStack(spacing: 0) {
                            TrendStat(value: "\(data.sessions.count)", label: "Einheiten")
                            if weighted {
                                TrendStat(value: bestE1.map { "\(TrendFmt.num($0.rounded())) kg" } ?? "–", label: "1RM geschätzt")
                            } else {
                                TrendStat(value: start.map { "\(TrendFmt.num($0)) \(unit)" } ?? "–", label: "Start")
                            }
                            TrendStat(value: data.goal.map { "\(TrendFmt.num($0)) \(unit)" } ?? "–", label: "Ziel")
                        }
                    }
                }
                .sensoryFeedback(.selection, trigger: selP?.id)

                if !records.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Rekorde")
                        HStack(spacing: 10) {
                            ForEach(records, id: \.0) { r in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    Text(r.1).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                    Text(TrendFmt.short(r.2)).font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                    }
                }

                if !data.sessions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Verlauf")
                        LazyVStack(spacing: 0) {
                            ForEach(Array(data.sessions.reversed().enumerated()), id: \.element.id) { i, s in
                                if i > 0 { Divider().padding(.leading, 16) }
                                HStack(alignment: .center, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(TrendFmt.weekdayShort(s.day)).font(.subheadline.weight(.semibold))
                                        Text(s.sets.map(setText).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer()
                                    if recordIDs.contains(s.id) {
                                        Text("Rekord").font(.caption.weight(.bold)).foregroundStyle(.green)
                                            .padding(.horizontal, 8).padding(.vertical, 3)
                                            .background(Color.green.opacity(0.12), in: Capsule())
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
        .task(id: engine.ready) { if engine.ready { await data.load(engine, ex: ex) } }
        .onChange(of: mode) { sel = nil }
        .trendPage(data.name.isEmpty ? name : data.name, header: false)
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
            if let h = heavy { out.append(("Schwerster Satz", "\(TrendFmt.num(h.0)) kg × \(Int(h.1))", h.2)) }
            if let r = reps, r.2 != heavy?.2 || r.1 != heavy?.1 { out.append(("Meiste Wdh.", "\(TrendFmt.num(r.0)) kg × \(Int(r.1))", r.2)) }
        }
        return out
    }
}

// MARK: - Muskel-Erholung: alle Gruppen im Detail

struct MuscleRecoveryDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = MuscleRecoveryData()
    @AppStorage(MuscleFigure.key) private var figure = "auto"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Muskel-Erholung", sub: "Geschätzt aus deinen Sätzen der letzten 14 Tage")
                HomeCard {
                    VStack(spacing: 12) {
                        MuscleBodyMap(groups: data.groups, sex: MuscleFigure.resolve(figure))
                            .frame(height: 260)
                            .frame(maxWidth: .infinity)
                        // passt die Legende nicht in eine Zeile (große Schrift), untereinander statt „erho…“ (KI-Tester)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 14) {
                                legend(.fresh, "frisch trainiert")
                                legend(.recovering, "erholt sich")
                                legend(.ready, "bereit")
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                legend(.fresh, "frisch trainiert")
                                legend(.recovering, "erholt sich")
                                legend(.ready, "bereit")
                            }
                        }
                    }
                }
                if let t = data.tip { TrendTip(text: t) }
                if data.loaded {
                    VStack(spacing: 0) {
                        ForEach(Array(data.sorted.enumerated()), id: \.element.id) { i, g in
                            if i > 0 { Divider().padding(.leading, 58) }
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().stroke(Color(uiColor: .tertiarySystemFill), lineWidth: 4)
                                    Circle().trim(from: 0, to: Double(g.pct) / 100)
                                        .stroke(g.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                }
                                .frame(width: 30, height: 30)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(g.name).font(.subheadline.weight(.semibold))
                                    Text(g.when).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(g.pct) %").font(.headline).monospacedDigit()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                Text("So rechnet celado: Jeder Satz belastet die beteiligten Muskeln, Hilfsmuskeln zählen halb. Große Muskeln brauchen etwa 72 Stunden, kleine etwa 48 Stunden, bis sie wieder voll bereit sind.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: engine.ready) { if engine.ready { await data.load(engine) } }
        .trendPage("Muskel-Erholung")
    }

    private func legend(_ l: MuscleGroupRecovery.Level, _ t: String) -> some View {
        HStack(spacing: 4) {
            // Form statt nur Farbe (Farbsehschwäche, KI-Tester aylin): voll = frisch, halb = erholt sich, Haken = bereit
            Image(systemName: l == .fresh ? "circle.fill" : l == .recovering ? "circle.lefthalf.filled" : "checkmark.circle.fill").symbolA11y(l == .fresh ? "circle.fill" : l == .recovering ? "circle.lefthalf.filled" : "checkmark.circle.fill")
                .font(.system(size: 9, weight: .bold)).foregroundStyle(MuscleGroupRecovery.color(l))
                .accessibilityHidden(true)
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Muskelbalance: Sätze je Muskelgruppe gegen den Richtwert

@MainActor
final class BalanceData: ObservableObject {
    @Published var groups: [(String, Double)] = []
    @Published var prev: [String: Double] = [:]
    @Published var loaded = false

    func load(_ engine: GlowrepEngine, period: String) async {
        let js = """
        (function(p){try{return JSON.stringify(radarData(p,'s').map(function(a){return [a.label,a.v];}));}catch(e){return '';}})(\(jsString(period)))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [[Any]] else { loaded = true; return }
        groups = o.map { ($0.first as? String ?? "", ($0.count > 1 ? $0[1] as? NSNumber : nil)?.doubleValue ?? 0) }
        loaded = true
    }
}

struct MuscleBalanceDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = BalanceData()
    @State private var period = "30"

    private var weeks: Double { period == "7" ? 1 : period == "30" ? 30.0 / 7 : 13 }

    var body: some View {
        let perWeek = data.groups.map { ($0.0, $0.1 / weeks) }
        let mx: Double = max(22, perWeek.map(\.1).max() ?? 0)
        let low = perWeek.filter { $0.1 < 10 }.map(\.0)
        let high = perWeek.filter { $0.1 > 20 }.map(\.0)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Muskelbalance", sub: "Sätze pro Woche je Muskelgruppe")
                Picker("Zeitraum", selection: $period) {
                    ForEach(TrendsSpan.all.prefix(3), id: \.0) { Text($0.1).tag(String($0.0)) }
                }
                .pickerStyle(.segmented)
                HomeCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(perWeek, id: \.0) { m in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(m.0).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text("\(TrendFmt.num(m.1)) / Woche").font(.footnote.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(m.1 < 10 ? Color.orange : .secondary)
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color(uiColor: .tertiarySystemFill))
                                        // Richtwert 10–20 Sätze pro Woche als heller Bereich
                                        Rectangle().fill(Color.green.opacity(0.16))
                                            .frame(width: g.size.width * CGFloat(10 / mx))
                                            .offset(x: g.size.width * CGFloat(10 / mx))
                                        Capsule().fill(m.1 < 10 ? Color.orange : Glow.ink)
                                            .frame(width: max(CGFloat(6), g.size.width * CGFloat(min(m.1, mx) / mx)))
                                    }
                                    .clipShape(Capsule())
                                }
                                .frame(height: 10)
                            }
                        }
                        HStack(spacing: 6) {
                            Rectangle().fill(Color.green.opacity(0.25)).frame(width: 14, height: 8).clipShape(Capsule())
                            Text("Richtwert 10–20 Sätze pro Woche").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if data.loaded, !perWeek.isEmpty {
                    TrendTip(text: Self.balanceTip(low, high))
                }
                Text("Sätze werden der Muskelgruppe zugerechnet, die sie trainieren, Hilfsmuskeln anteilig. Richtwert nach Schoenfeld et al. 2017: etwa 10 bis 20 harte Sätze pro Woche bringen das meiste Muskelwachstum.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(period)-\(engine.ready)") { if engine.ready { await data.load(engine, period: period) } }
        .trendPage("Muskelbalance")
    }

    private static func balanceTip(_ low: [String], _ high: [String]) -> String {
        if low.isEmpty && high.isEmpty { return "Alle Muskelgruppen liegen im Richtwert. Gut ausgeglichen." }
        var parts: [String] = []
        if !low.isEmpty { parts.append("Etwas mehr vertragen: **" + low.joined(separator: ", ") + "**.") }
        if !high.isEmpty { parts.append("Viel Volumen bei " + high.joined(separator: ", ") + ". Achte hier auf genug Erholung.") }
        return parts.joined(separator: " ")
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

    var body: some View {
        let since = days == 0 ? Date.distantPast : (Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date())
        let pts = data.weights.filter { $0.0 >= since }
        let first = pts.first, last = pts.last
        let perWeek = Self.paceText(data.weights)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Ziel & Gewicht", sub: data.overall.map { "\(Int(($0 * 100).rounded())) % deiner Ziele geschafft" } ?? "")
                Picker("Zeitraum", selection: $days) {
                    ForEach(TrendsSpan.all.dropFirst(), id: \.0) { Text($0.1).tag($0.0) }
                    Text("Alles").tag(0)
                }
                .pickerStyle(.segmented)
                HomeCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Gewicht").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(Self.kgText(last?.1 ?? data.weights.last?.1))
                                        .scaledFont(size: 34, weight: .bold, design: .rounded).monospacedDigit()
                                    Text("kg").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if let f = first, let l = last, pts.count >= 2 {
                                let d = l.1 - f.1
                                let ref = data.bwStart ?? f.1
                                let wantDown = (data.bwGoal ?? ref) < ref
                                let dt: String = TrendFmt.signed(d, TrendFmt.num(abs(d)) + " kg")
                                let good: Bool? = abs(d) < 0.1 ? nil : ((d < 0) == wantDown)
                                // Pfeil zeigt die Richtung, die Farbe ob das zum Ziel passt (vorher Pfeil hoch beim Abnehmen)
                                let dir: Bool? = abs(d) < 0.1 ? nil : d > 0
                                TrendDelta(text: dt, up: good, dir: dir)
                            }
                        }
                        if pts.count >= 2 {
                            Chart {
                                ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                                    LineMark(x: .value("Tag", p.0), y: .value("kg", p.1)).interpolationMethod(.catmullRom).foregroundStyle(Glow.ink)
                                    PointMark(x: .value("Tag", p.0), y: .value("kg", p.1)).symbolSize(16).foregroundStyle(Glow.ink)
                                }
                                if let g = data.bwGoal {
                                    RuleMark(y: .value("Ziel", g)).foregroundStyle(Color.green.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                        .annotation(position: .top, alignment: .trailing) { Text("Ziel \(ProfileEditor.fmt(g)) kg").font(.caption2.weight(.bold)).foregroundStyle(.green) }
                                }
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartYAxis { AxisMarks(position: .trailing) { v in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15)); AxisValueLabel { if let kg = v.as(Double.self) { Text(ProfileEditor.fmt(kg)) } } } }
                            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.1)); AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                            .frame(height: 170)
                        } else {
                            Text(pts.isEmpty ? "Trag dein Gewicht ein oder verbinde eine Waage mit Apple Health, dann siehst du hier deine Kurve." : "Ab zwei Messungen siehst du hier deine Kurve.")
                                .font(.footnote).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button { addWeight = true } label: {
                            Label("Gewicht eintragen", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                        }
                        .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.regular)
                        Divider()
                        HStack(spacing: 0) {
                            // Start wie im Plan und auf Home: Gewicht beim Planstart, nicht die erste Messung im Zeitraum
                            TrendStat(value: (data.bwStart ?? first?.1).map { "\(ProfileEditor.fmt($0)) kg" } ?? "–", label: "Planstart")
                            TrendStat(value: perWeek, label: "pro Woche")
                            TrendStat(value: data.bwGoal.map { "\(ProfileEditor.fmt($0)) kg" } ?? "–", label: "Ziel")
                        }
                    }
                }
                FactRows(topics: [.food])
                if !data.goals.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Kraftziele")
                        Text("Links dein Bestwert, umgerechnet auf die Wiederholungen in deinem Plan, rechts dein Ziel. Der Balken zeigt den Fortschritt seit dem Start.")
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(data.goals.enumerated()), id: \.element.id) { i, g in
                                if i > 0 { Divider().padding(.leading, 16) }
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(g.name).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 8)
                                        if g.frac >= 1 {
                                            Image(systemName: "checkmark.circle.fill").symbolA11y("checkmark.circle.fill").foregroundStyle(.green)
                                        }
                                        Text("\(TrendFmt.num(g.cur)) / \(TrendFmt.num(g.goal))\u{00A0}\(g.unit)").font(.footnote.weight(.semibold)).monospacedDigit().fixedSize().foregroundStyle(.secondary)
                                    }
                                    ProgressView(value: min(1, max(0, g.frac))).tint(g.frac >= 1 ? Color.green : Glow.ink)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                                .onTapGesture { engine.js("openStat(\(jsString(g.id)))") }
                                .accessibilityAddTraits(.isButton)
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
        .sheet(isPresented: $addWeight) {
            WeightEntrySheet(start: data.weights.last?.1 ?? data.bwStart) { day, kg in
                Task {
                    await GlowrepHealth.shared.addManualWeight(engine, day: day, kilograms: kg)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await data.load(engine)
                }
            }
            .presentationDetents([.medium])
        }
        .trendPage("Ziel & Gewicht")
    }

    // gleiche Rechnung wie im Plan (vorher Plan −1,2 kg, Trends −1,1 kg)
    private static func paceText(_ all: [(Date, Double)]) -> String {
        guard let d = WeightPace.perWeek(all) else { return "–" }
        return TrendFmt.signed(d, TrendFmt.num(abs(d)) + " kg")
    }

    private static func kgText(_ v: Double?) -> String {
        guard let v = v else { return "–" }
        return ProfileEditor.fmt(v)
    }
}
