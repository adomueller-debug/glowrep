import Charts
import CoreLocation
import HealthKit
import MapKit
import SwiftUI

// MARK: - Eine Sporteinheit ansehen (Lauf, Rad, Ski …), dazu Zeile, Tagesliste und Trends-Seite
// Alles kommt aus Apple Health. Was dort fehlt (Route, Puls, Strecke), lässt die Seite weg.
// Die Route wird nur zum Zeichnen geladen und nie gespeichert, höchstens bis zum Beenden der App im Speicher gehalten. Gerechnet wird in GlowrepSportMath.swift.

private struct OpenSportKey: EnvironmentKey {
    static let defaultValue: (SportSession) -> Void = { _ in }
}

extension EnvironmentValues {
    // Öffnet die Detailseite im Stapel des Tabs (Listenzeilen lösen mehrere NavigationLinks gleichzeitig aus)
    var openSport: (SportSession) -> Void {
        get { self[OpenSportKey.self] }
        set { self[OpenSportKey.self] = newValue }
    }
}

// Am Tab: macht openSport verfügbar und zeigt die Seite im Stapel (eigener Modifier, damit die lange Kette baubar bleibt)
struct SportPages: ViewModifier {
    @State private var open: SportSession?
    @EnvironmentObject var engine: GlowrepEngine
    func body(content: Content) -> some View {
        content
            .environment(\.openSport) { open = $0 }
            .navigationDestination(item: $open) { SportDetailPage(session: $0).environmentObject(engine) }
    }
}

extension SportSession {
    var title: String { SportMath.noun(name).one }
    // Ski und Snowboard: Abfahrten statt Kilometer. Langlauf hat denselben Schlüssel, ist aber eine Strecke
    var downhill: Bool { sport == "ski" && name != "Langlauf" }
    // Zahlen aus Apple Health, sonst aus den gemessenen Abfahrten
    func facts(runs: [SportSplit] = []) -> [SportFact] {
        let d = runs.compactMap(\.down), m = runs.compactMap(\.meters)
        return SportMath.facts(sport: sport == "ski" && !downhill ? "wandern" : sport, minutes: minutes,
                               meters: meters ?? (m.isEmpty ? nil : m.reduce(0, +)), kcal: kcal, avgHR: avgHR,
                               down: down ?? (d.isEmpty ? nil : d.reduce(0, +)), runs: runs.count)
    }
    // „10,2 km, 1:00 h“
    var line: String { facts().prefix(2).map(\.text).joined(separator: ", ") }
}

// MARK: - Daten einer Einheit

@MainActor
final class SportDetailModel: ObservableObject {
    struct Alt: Identifiable { let id: Int; let t: Date; let alt: Double }
    struct Drawn {
        var path: [CLLocationCoordinate2D] = []
        var profile: [Alt] = []
        var lines: [(id: Int, pts: [Alt])] = []
        var splits: [SportSplit] = []
        var done = false   // Apple Health hat geantwortet, mit oder ohne Route
    }

    // Schon gezeichnete Routen: beim nächsten Öffnen ist die Karte sofort da
    private(set) static var seen: [UUID: Drawn] = [:]

    @Published var drawn = Drawn()
    @Published var pulse: [(Date, Double)] = []
    @Published var compare: String?
    private var points: [SportPoint] = []

    func load(_ s: SportSession) async {
        async let p: Void = loadPulse(s)
        async let c: Void = loadCompare(s)
        async let g: Void = giveUp()
        // Gleichzeitig, nicht danach: loadRoute endet erst, wenn die Seite zugeht
        await loadWorkout(s)
        _ = await (p, c, g)
    }

    private func loadWorkout(_ s: SportSession) async {
        guard let w = await SportStore.shared.workout(s.id) else {
            if !Task.isCancelled { drawn.done = true }
            return
        }
        let segments = s.downhill ? Self.segments(w) : []
        // Mit Tempo bleiben sie auch nach dem Laden der Route stehen (siehe draw)
        if !drawn.done, segments.contains(where: { $0.topSpeed != nil }) { drawn.splits = segments }
        await loadRoute(w, s, segments)
    }

    // Ohne Antwort nicht ewig eine leere Fläche zeigen. Kommt die Route später, erscheint sie trotzdem
    private func giveUp() async {
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled { drawn.done = true }
    }

    private func noRoute(_ segments: [SportSplit]) {
        guard drawn.path.isEmpty else { return }
        drawn.splits = segments
        drawn.done = true
    }

    private func loadPulse(_ s: SportSession) async {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: s.start, end: s.end)),
            options: .discreteAverage, anchorDate: s.start, intervalComponents: DateComponents(minute: 1))
        guard let r = try? await q.result(for: SportStore.shared.store) else { return }
        var out: [(Date, Double)] = []
        r.enumerateStatistics(from: s.start, to: s.end) { x, _ in
            if let v = x.averageQuantity()?.doubleValue(for: bpm) { out.append((x.startDate, v)) }
        }
        pulse = out
    }

    private func loadCompare(_ s: SportSession) async {
        guard let from = Calendar.current.date(byAdding: .day, value: -365, to: s.start) else { return }
        let old = await SportStore.shared.sessions(from: from, to: s.start).filter { $0.name == s.name && $0.id != s.id && $0.start < s.start }
        compare = SportMath.compare(meters: SportMath.byDistance(s.sport) ? s.meters : nil, minutes: s.minutes, before: old.map { ($0.meters, $0.minutes) }, many: SportMath.noun(s.name).many)
    }

    // Die Route kann Minuten nach der Einheit ankommen: die Abfrage bleibt offen, solange die Seite offen ist
    private func loadRoute(_ w: HKWorkout, _ s: SportSession, _ segments: [SportSplit]) async {
        points = []   // die Seite lädt beim Zurückkommen noch einmal
        let q = HKAnchoredObjectQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: w))], anchor: nil)
        do {
            for try await r in q.results(for: SportStore.shared.store) {
                guard !r.addedSamples.isEmpty else { noRoute(segments); continue }
                for route in r.addedSamples {
                    for try await l in HKWorkoutRouteQueryDescriptor(route).results(for: SportStore.shared.store) {
                        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy <= 50 else { continue }
                        points.append(SportPoint(t: l.timestamp, lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                                 alt: l.verticalAccuracy > 0 ? l.altitude : nil, speed: l.speed >= 0 ? l.speed : nil))
                    }
                }
                guard !Task.isCancelled else { return }
                let raw = points, meters = s.meters, ski = s.downhill
                // Kilometerzeiten nur, wo sie etwas sagen (nicht bei Fußball, Schwimmen, Rudern)
                let km = ["joggen", "spazieren", "wandern", "rad", "ski"].contains(s.sport)
                drawn = await Task.detached(priority: .userInitiated) { Self.draw(raw, meters: meters, ski: ski, kilometers: km, segments: segments) }.value
                if drawn.path.count > 1 { Self.seen[s.id] = drawn }
            }
        } catch {
            guard !Task.isCancelled else { return }
            print("celado Sport: Route", error)
            noRoute(segments)
        }
    }

    nonisolated private static func draw(_ raw: [SportPoint], meters: Double?, ski: Bool, kilometers: Bool, segments: [SportSplit]) -> Drawn {
        var d = Drawn()
        d.done = true
        // Ski: die Strecke in Health zählt nur Abfahrten, die Route auch den Lift: deshalb nicht angleichen
        let p = SportMath.measured(raw, total: ski ? nil : meters)
        d.path = SportMath.thin(p, 500).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        guard ski else { d.splits = kilometers ? SportMath.kilometers(p) : []; return d }
        let runs = SportMath.descents(p), alt = SportMath.smooth(p)
        // Abschnitte ohne Tempo sagen weniger als die aus der Route berechneten Abfahrten
        d.splits = segments.isEmpty || (!runs.isEmpty && segments.allSatisfy { $0.topSpeed == nil }) ? runs : segments
        guard !runs.isEmpty else { return d }
        d.profile = SportMath.thin(alt, 300).enumerated().map { Alt(id: $0.offset, t: $0.element.t, alt: $0.element.alt) }
        d.lines = runs.map { r in
            (r.index, SportMath.thin(alt.filter { $0.t >= r.start && $0.t <= r.end }, 40).enumerated().map { Alt(id: $0.offset, t: $0.element.t, alt: $0.element.alt) })
        }
        return d
    }

    // Abfahrten, die die aufzeichnende App selbst als Abschnitte an Apple Health gibt
    nonisolated private static func segments(_ w: HKWorkout) -> [SportSplit] {
        let speed = HKUnit.meter().unitDivided(by: .second())
        let found = (w.workoutEvents ?? []).filter { $0.type == .segment }.sorted { $0.dateInterval.start < $1.dateInterval.start }
        var out: [SportSplit] = []
        for e in found {
            guard let q = e.metadata?[HKMetadataKeyElevationDescended] as? HKQuantity, q.is(compatibleWith: .meter()) else { continue }
            let down = q.doubleValue(for: .meter())
            guard down >= 10 else { continue }
            var top: Double?
            if let v = e.metadata?[HKMetadataKeyMaximumSpeed] as? HKQuantity, v.is(compatibleWith: speed) { top = v.doubleValue(for: speed) }
            out.append(SportSplit(index: out.count + 1, start: e.dateInterval.start, end: e.dateInterval.end,
                                  seconds: e.dateInterval.duration, meters: nil, down: down, topSpeed: top))
        }
        return out
    }
}

// MARK: - Detailseite

struct SportDetailPage: View {
    let session: SportSession
    @StateObject private var model = SportDetailModel()

    private var ski: Bool { session.downhill }
    private var drawn: SportDetailModel.Drawn {
        model.drawn.path.isEmpty ? SportDetailModel.seen[session.id] ?? model.drawn : model.drawn
    }

    var body: some View {
        let d = drawn
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                // Ski: erst zeigen, wenn die Abfahrten gezählt sind, sonst wechselt der Satz vor den Augen
                PageSay(fact: say.0, meaning: say.1)
                    .opacity(ski && !d.done && d.splits.isEmpty ? 0 : 1)
                if ski {
                    // Kein Bild: das Höhenprofil ist das Bild
                    SmallPrint(Self.when(session))
                    if !d.lines.isEmpty {
                        SkiProfile(profile: d.profile, lines: d.lines, longest: d.lines.max { Self.drop($0.pts) < Self.drop($1.pts) }?.id)
                    } else if !d.done {
                        SkiProfile(profile: [], lines: [], longest: nil)
                            .opacity(0)
                            .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                            .accessibilityHidden(true)
                    }
                } else if d.path.count > 1 || (!d.done && session.meters != nil) {
                    // Mit Strecke gehört der Platz von Anfang an der Karte, das Bild kommt nur ohne Route
                    SportMap(path: d.path)
                    SmallPrint(Self.when(session))
                } else {
                    PictureTile(title: session.title, sub: Self.when(session), height: 170) {
                        Image(HomeTodayInfo.image(session.sport)).resizable().scaledToFit().padding(12)
                    }
                }
                TileGrid {
                    ForEach(facts) { f in ValueTile(value: f.value, unit: f.unit, label: f.label) }
                    if let hr = session.avgHR, !facts.contains(where: { $0.label.contains("Puls") }) {
                        ValueTile(value: "\(Int(hr.rounded()))", label: "Puls im Schnitt")
                    }
                }
                if !d.splits.isEmpty { SportSplits(session: session, splits: d.splits, ski: ski) }
                if model.pulse.count >= 10 { SportPulse(session: session, pulse: model.pulse) }
                SportMuscleEffect(session: session)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .trendPage(session.title)
        .task(id: session.id) { await model.load(session) }
    }

    private var facts: [SportFact] { session.facts(runs: ski ? drawn.splits : []) }

    // Was es war, dann der Vergleich mit den letzten Malen
    private var say: (String, String) {
        let runs = drawn.splits
        let fact: String
        if ski, runs.count > 1 {
            fact = "\(CountWord.of(runs.count, start: true)) Abfahrten."
            let top: Double? = runs.compactMap(\.topSpeed).max()
            let down: Double = session.down ?? runs.compactMap(\.down).reduce(0, +)
            let speed: String = top.map { ", die schnellste mit \(SportMath.num($0 * 3.6))\u{00A0}km/h" } ?? ""
            return (fact, down > 0 ? "\(SportMath.num(down))\u{00A0}Meter bergab\(speed)." : model.compare ?? "")
        }
        let time: String = HomeDuration.text(Int(session.minutes.rounded()))
        if let m = session.meters, m >= 1000 { fact = "\(SportMath.km(m))\u{00A0}km in \(session.minutes < 60 ? time : HomeDuration.short(Int(session.minutes.rounded())))." } else { fact = "\(time) \(session.title)." }
        if let c = model.compare { return (fact, c.hasSuffix(".") ? c : c + ".") }
        let km = runs
        if !ski, km.count >= 3, let best = km.min(by: { $0.seconds < $1.seconds }) { return (fact, best.index == km.last?.index ? "Der letzte Kilometer war der schnellste." : "Kilometer \(best.index) war der schnellste.") }
        return (fact, "")
    }

    private static func drop(_ p: [SportDetailModel.Alt]) -> Double { (p.first?.alt ?? 0) - (p.last?.alt ?? 0) }

    static func when(_ s: SportSession) -> String {
        "\(day(s.day)), \(CoachMath.clock(s.start)) bis \(CoachMath.clock(s.end)) Uhr"
    }
    static func day(_ d: String) -> String {
        let today = GlowrepShared.day(Date())
        return d == today ? "Heute" : d == CoachMath.addDays(today, -1) ? "Gestern" : TrendFmt.weekdayShort(d)
    }
}

// Solange die Route lädt, steht die Fläche schon in voller Größe da, die Karte blendet darauf ein
private struct SportMap: View {
    let path: [CLLocationCoordinate2D]
    private var ready: Bool { path.count > 1 }
    var body: some View {
        ZStack {
            Rectangle().fill(HomeTile.tray)
            if ready {
                Map(interactionModes: []) {
                    MapPolyline(coordinates: path).stroke(Glow.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.3), value: ready)
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius - 6, style: .continuous))
        .modifier(TileBack(inset: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ready ? "Karte mit deiner Strecke" : "Karte wird geladen")
    }
}

// Der Skitag als Höhenprofil: jede Abfahrt eine Linie, dazwischen gestrichelt der Lift
private struct SkiProfile: View {
    let profile: [SportDetailModel.Alt]
    let lines: [(id: Int, pts: [SportDetailModel.Alt])]
    let longest: Int?

    var body: some View {
        let lo = profile.map(\.alt).min() ?? 0, hi = max(lo + 1, profile.map(\.alt).max() ?? 1)
        VStack(alignment: .leading, spacing: 4) {
            ValueText(value: SportMath.num(hi), unit: "m")
            Text("höchster Punkt").font(.subheadline).foregroundStyle(.secondary).padding(.bottom, 10)
            chart(lo, hi)
            HStack {
                Text(profile.first.map { CoachMath.clock($0.t) } ?? "")
                Spacer()
                Text(profile.last.map { CoachMath.clock($0.t) } ?? "")
            }
            .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
            Text(lines.count > 1 ? "Jede Linie ist eine Abfahrt. Die längste ist dicker." : "Die Linie ist deine Abfahrt.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .modifier(TileBack())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Höhenprofil, höchster Punkt \(SportMath.num(hi)) Meter, \(lines.count) \(lines.count == 1 ? "Abfahrt" : "Abfahrten")")
    }

    private func chart(_ lo: Double, _ hi: Double) -> some View {
        Chart {
            ForEach(profile) { p in
                AreaMark(x: .value("Zeit", p.t), yStart: .value("Unten", lo), yEnd: .value("Höhe", p.alt))
                    .foregroundStyle(LinearGradient(colors: [Glow.ink.opacity(0.16), Glow.ink.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            }
            ForEach(profile) { p in
                LineMark(x: .value("Zeit", p.t), y: .value("Höhe", p.alt), series: .value("Linie", "Lift"))
                    .foregroundStyle(Glow.ink.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [2, 4]))
            }
            ForEach(lines, id: \.id) { l in
                ForEach(l.pts) { p in
                    LineMark(x: .value("Zeit", p.t), y: .value("Höhe", p.alt), series: .value("Linie", "Abfahrt \(l.id)"))
                        .foregroundStyle(Glow.ink)
                        .lineStyle(StrokeStyle(lineWidth: l.id == longest ? 4.5 : 2.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 170)
    }
}

// Kilometer oder Abfahrten als Balken: erst fünf, der Rest auf Wunsch
private struct SportSplits: View {
    let session: SportSession
    let splits: [SportSplit]
    let ski: Bool
    @State private var all = false

    var body: some View {
        let shown = all ? splits : Array(splits.prefix(ski ? 3 : 6))
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: ski ? "Abfahrten" : "Kilometer")
            RowCard(data: shown, id: \.index) { row($0) }
            if splits.count > shown.count || all && splits.count > 6 {
                Button(all ? "Weniger zeigen" : "Alle \(CountWord.of(splits.count)) zeigen") { withAnimation(.snappy) { all.toggle() } }
                    .buttonStyle(PlainLinkStyle())
            }
        }
    }

    private var best: Double {
        max(0.001, splits.map(weight).max() ?? 1)
    }
    // Balkenlänge: Ski nach Höhenmetern, sonst nach Tempo
    private func weight(_ s: SportSplit) -> Double { ski ? s.down ?? 0 : 1 / max(1, s.seconds) }

    private func text(_ s: SportSplit) -> String {
        if ski {
            let down = "\(SportMath.num(s.down ?? 0))\u{00A0}m"
            return s.topSpeed.map { "\(down), \(SportMath.num($0 * 3.6))\u{00A0}km/h" } ?? down
        }
        if session.sport == "rad" { return "\(SportMath.num(3600 / max(1, s.seconds), 1))\u{00A0}km/h" }
        return SportMath.clock(Int(s.seconds.rounded()))
    }

    private func row(_ s: SportSplit) -> some View {
        let top: Bool = splits.count > 1 && weight(s) == best
        return HStack(spacing: 12) {
            Text("\(s.index)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                .frame(minWidth: 22, alignment: .leading)
            if Glow.largeText {
                Spacer(minLength: 0)
            } else {
                GeometryReader { g in
                    Capsule().fill(top ? Glow.ink : HomeTile.track)
                        .frame(width: max(8, g.size.width * CGFloat(weight(s) / best)))
                }
                .frame(height: 8)
            }
            Text(text(s)).font(.body.weight(top ? .semibold : .regular)).monospacedDigit().fixedSize()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ski ? "Abfahrt" : "Kilometer") \(s.index): \(text(s))\(ski || session.sport == "rad" ? "" : " Minuten")")
    }
}

// Puls: Schnitt und Spitze, darunter die Zeit je Zone (gleiche Zonen wie bei der Belastung)
private struct SportPulse: View {
    let session: SportSession
    let pulse: [(Date, Double)]

    var body: some View {
        let avg = session.avgHR ?? CoachMath.mean(pulse.map(\.1))
        let top = session.maxHR ?? pulse.map(\.1).max() ?? avg
        let zones = split()
        VStack(alignment: .leading, spacing: 4) {
            Text("Puls").font(.body.weight(.semibold))
            Text("Im Schnitt \(Int(avg.rounded())), höchstens \(Int(top.rounded()))").font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let z = zones {
                GeometryReader { g in
                    let used = z.filter { $0.1 > 0 }, sum: Double = Double(max(1, used.map(\.1).reduce(0, +)))
                    let free: CGFloat = g.size.width - CGFloat(max(0, used.count - 1)) * 3
                    HStack(spacing: 3) {
                        ForEach(used, id: \.0) { x in
                            Capsule().fill(ScoreTile.color(.strain).opacity(x.2)).frame(width: max(3, free * CGFloat(Double(x.1) / sum)))
                        }
                    }
                }
                .frame(height: 8)
                .padding(.top, 10)
                AxisLabels(list: z.map { "\($0.0) \($0.1)\u{00A0}min" })
            }
        }
        .modifier(TileBack())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Puls im Schnitt \(Int(avg.rounded())), höchstens \(Int(top.rounded()))" + (zones.map { ". " + $0.map { "\($0.0) \($0.1) Minuten" }.joined(separator: ", ") } ?? ""))
    }

    // (Name, Minuten, Deckkraft). nil ohne Ruhepuls: dann lassen sich die Zonen nicht bestimmen
    private func split() -> [(String, Int, Double)]? {
        guard let r = ZoneBars.range(GlowrepCoach.shared.raw, day: session.day) else { return nil }
        var n = [0, 0, 0]
        for p in pulse {
            let x = (p.1 - r.0) / r.1
            n[x < 0.5 ? 0 : x < 0.7 ? 1 : 2] += 1
        }
        return [("Locker", n[0], 0.3), ("Mittel", n[1], 0.6), ("Hart", n[2], 1)]
    }
}

// MARK: - Zeile und Liste „Gemacht“ (Fitness)

struct SportRow: View {
    let session: SportSession
    var date = false           // Trends: Datum statt nur der Uhrzeit
    var body: some View {
        HStack(spacing: 13) {
            RowPicture(name: HomeTodayInfo.image(session.sport))
            LineRow(title: session.title, sub: (date ? SportDetailPage.day(session.day) + ", " : "") + "\(CoachMath.clock(session.start))\u{00A0}Uhr", chevron: !date) {
                Text(session.line).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct SportDayList: View {
    let day: String
    @ObservedObject private var store = SportStore.shared
    @Environment(\.openSport) private var openSport

    var body: some View {
        let list = store.day(day)
        VStack(alignment: .leading, spacing: 8) {
            if !list.isEmpty {
                HomeSectionTitle(text: "Gemacht")
                RowCard(list) { s in
                    Button { openSport(s) } label: { SportRow(session: s) }.buttonStyle(.plain)
                }
            }
        }
        .task(id: day) { await store.loadDay(day) }
    }
}

// MARK: - Trends: Sport im Zeitraum

struct SportTrendPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(TrendsPeriod.key) private var storedDays = 30
    @State private var list: [SportSession]?

    private var days: Int { TrendsSpan.valid(storedDays) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if let l = list { PageSay(fact: say(l).0, meaning: say(l).1) }
                SpanPicker(days: Binding(get: { days }, set: { storedDays = $0 }))
                if let l = list, !l.isEmpty {
                    hours(l)
                    let kinds = SportSum.of(l)
                    if kinds.count > 1 {
                        HomeSectionTitle(text: "Sportarten")
                        RowCard(kinds) { g in
                            LineRow(title: SportMath.count(g.n, g.id)) { Text(g.text).font(.body).monospacedDigit().fixedSize() }
                        }
                    }
                    HomeSectionTitle(text: "Einheiten")
                    RowCard(l) { s in NavigationLink(value: s) { SportRow(session: s, date: true) }.buttonStyle(.plain) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .trendPage("Sport")
        .navigationDestination(for: SportSession.self) { SportDetailPage(session: $0).environmentObject(engine) }
        .task(id: days) { list = await SportStore.shared.period(days) }
    }

    private func say(_ l: [SportSession]) -> (String, String) {
        if l.isEmpty { return ("Kein Sport in diesem Zeitraum.", "Was deine Uhr aufzeichnet, erscheint hier von selbst.") }
        let min: Double = l.map(\.minutes).reduce(0, +), h = Int((min / 60).rounded())
        let fact: String = h >= 2 ? "\(CountWord.of(h, start: true)) Stunden Sport." : "\(HomeDuration.text(Int(min.rounded()))) Sport."
        let g = SportSum.of(l)
        guard let a = g.first else { return (fact, "") }
        let b: String = g.count > 1 ? ", dazu \(SportMath.count(g[1].n, g[1].id))" : ""
        return (fact, "Vor allem \(SportMath.count(a.n, a.id))\(b).")
    }

    // Zeit je Wochentag, der stärkste in Farbe
    private func hours(_ l: [SportSession]) -> some View {
        let t = SportMath.time(l.map(\.minutes).reduce(0, +))
        var by: [Int: Double] = [:]
        for s in l { by[(Calendar.current.component(.weekday, from: s.start) + 5) % 7, default: 0] += s.minutes }
        let names: [String] = ["M", "D", "M", "D", "F", "S", "S"]
        let bars: [DayBars.Bar] = names.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: $0.element, value: by[$0.offset] ?? 0) }
        let top: Int? = by.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key   // bei Gleichstand der frühere Tag
        return ValueTile(value: t.0, unit: t.1, label: "nach Wochentag") { DayBars(bars: bars, on: top.map { "\($0)" }, height: 86) }
    }
}

struct SportSum: Identifiable {
    let id: String      // Name der Sportart
    var n = 0
    var minutes = 0.0
    var meters = 0.0
    var text: String {
        let t = SportMath.time(minutes), time = "\(t.0)\u{00A0}\(t.1)"
        return meters >= 1000 ? "\(SportMath.km(meters))\u{00A0}km, \(time)" : time
    }
    // Häufigste Sportart zuerst, bei Gleichstand die mit mehr Zeit, dann nach Name. Ein Dictionary hat keine feste
    // Reihenfolge: ohne eindeutige Regel wechselt das Ergebnis bei jedem Zeichnen.
    static func of(_ l: [SportSession]) -> [SportSum] {
        var d: [String: SportSum] = [:]
        for s in l {
            var g = d[s.name] ?? SportSum(id: s.name)
            g.n += 1; g.minutes += s.minutes; g.meters += s.meters ?? 0
            d[s.name] = g
        }
        return d.values.sorted { a, b in
            if a.n != b.n { return a.n > b.n }
            if a.minutes != b.minutes { return a.minutes > b.minutes }
            return a.id < b.id
        }
    }
    // „3 Läufe, 2 Skitage“, höchstens zwei Sportarten, dann „und mehr“
    static func line(_ l: [SportSession]) -> String {
        let g = of(l)
        return g.prefix(2).map { SportMath.count($0.n, $0.id) }.joined(separator: ", ") + (g.count > 2 ? " und mehr" : "")
    }
}
