import Charts
import CoreLocation
import HealthKit
import MapKit
import SwiftUI

// MARK: - Eine Sporteinheit ansehen (Lauf, Rad, Ski …), dazu Zeile, Tagesliste und Trends-Seite
// Alles kommt aus Apple Health. Was dort fehlt (Route, Puls, Strecke), lässt die Seite weg.
// Die Route wird nur zum Zeichnen geladen und nirgends gespeichert. Gerechnet wird in GlowrepSportMath.swift.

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
    }

    @Published var drawn = Drawn()
    @Published var pulse: [(Date, Double)] = []
    @Published var compare: String?
    private var points: [SportPoint] = []

    func load(_ s: SportSession) async {
        async let p: Void = loadPulse(s)
        async let c: Void = loadCompare(s)
        _ = await (p, c)
        guard let w = await SportStore.shared.workout(s.id) else { return }
        let segments = s.downhill ? Self.segments(w) : []
        if !segments.isEmpty { drawn.splits = segments }
        await loadRoute(w, s, segments)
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
        compare = SportMath.compare(meters: s.meters, minutes: s.minutes, before: old.map { ($0.meters, $0.minutes) }, many: SportMath.noun(s.name).many)
    }

    // Die Route kann Minuten nach der Einheit ankommen: die Abfrage bleibt offen, solange die Seite offen ist
    private func loadRoute(_ w: HKWorkout, _ s: SportSession, _ segments: [SportSplit]) async {
        let q = HKAnchoredObjectQueryDescriptor(predicates: [.workoutRoute(HKQuery.predicateForObjects(from: w))], anchor: nil)
        do {
            for try await r in q.results(for: SportStore.shared.store) {
                guard !r.addedSamples.isEmpty else { continue }
                for route in r.addedSamples {
                    for try await l in HKWorkoutRouteQueryDescriptor(route).results(for: SportStore.shared.store) {
                        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy <= 50 else { continue }
                        points.append(SportPoint(t: l.timestamp, lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                                 alt: l.verticalAccuracy > 0 ? l.altitude : nil, speed: l.speed >= 0 ? l.speed : nil))
                    }
                }
                let raw = points, meters = s.meters, ski = s.downhill
                // Kilometerzeiten nur, wo sie etwas sagen (nicht bei Fußball, Schwimmen, Rudern)
                let km = ["joggen", "spazieren", "wandern", "rad", "ski"].contains(s.sport)
                drawn = await Task.detached(priority: .userInitiated) { Self.draw(raw, meters: meters, ski: ski, kilometers: km, segments: segments) }.value
            }
        } catch { print("celado Sport: Route", error) }
    }

    nonisolated private static func draw(_ raw: [SportPoint], meters: Double?, ski: Bool, kilometers: Bool, segments: [SportSplit]) -> Drawn {
        var d = Drawn()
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

    var body: some View {
        let d = model.drawn
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: session.title, sub: Self.when(session))
                SportFactsRow(facts: facts)
                if !d.lines.isEmpty {
                    SkiProfile(profile: d.profile, lines: d.lines, longest: d.lines.max { Self.drop($0.pts) < Self.drop($1.pts) }?.id)
                } else if d.path.count > 1 {
                    SportMap(path: d.path)
                }
                if !d.splits.isEmpty { SportSplits(session: session, splits: d.splits, ski: ski) }
                if model.pulse.count >= 10 { SportPulse(session: session, pulse: model.pulse) }
                SportMuscleEffect(session: session)
                if let c = model.compare {
                    Text(c).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .trendPage(session.title)
        .task(id: session.id) { await model.load(session) }
    }

    private var facts: [SportFact] { session.facts(runs: ski ? model.drawn.splits : []) }

    private static func drop(_ p: [SportDetailModel.Alt]) -> Double { (p.first?.alt ?? 0) - (p.last?.alt ?? 0) }

    static func when(_ s: SportSession) -> String {
        "\(day(s.day)), \(CoachMath.clock(s.start)) bis \(CoachMath.clock(s.end)) Uhr"
    }
    static func day(_ d: String) -> String {
        let today = GlowrepShared.day(Date())
        return d == today ? "Heute" : d == CoachMath.addDays(today, -1) ? "Gestern" : TrendFmt.weekdayShort(d)
    }
}

// Drei große Zahlen nebeneinander, bei großer Schrift untereinander
struct SportFactsRow: View {
    let facts: [SportFact]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) { items.frame(maxWidth: .infinity, alignment: .leading) }
            VStack(alignment: .leading, spacing: 10) { items }
        }
        .padding(.horizontal, 4)
    }
    private var items: some View {
        ForEach(facts) { f in
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(f.value).font(.title.weight(.bold)).monospacedDigit()
                    Text(f.unit).font(.footnote.weight(.semibold))
                }
                .fixedSize()
                Text(f.label).font(.footnote).foregroundStyle(.secondary).fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(f.label): \(f.text)")
        }
    }
}

private struct SportMap: View {
    let path: [CLLocationCoordinate2D]
    var body: some View {
        Map(interactionModes: []) {
            MapPolyline(coordinates: path).stroke(Glow.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Karte mit deiner Strecke")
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
            Text("\(SportMath.num(hi))\u{00A0}m").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            chart(lo, hi)
            HStack {
                Text(profile.first.map { CoachMath.clock($0.t) } ?? "")
                Spacer()
                Text(profile.last.map { CoachMath.clock($0.t) } ?? "")
            }
            .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            Text(lines.count > 1 ? "Jede Linie ist eine Abfahrt. Die längste ist dicker." : "Die Linie ist deine Abfahrt.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .padding(.horizontal, 4)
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
        let shown = all ? splits : Array(splits.prefix(5))
        HomeCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(ski ? "Abfahrten" : "Kilometer").font(.headline)
                ForEach(shown) { s in row(s) }
                if splits.count > 5 {
                    Button { withAnimation(.snappy) { all.toggle() } } label: {
                        Text(all ? "Weniger anzeigen" : "Alle \(splits.count) anzeigen")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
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
        let avg = splits.map(weight).reduce(0, +) / Double(max(1, splits.count))
        let strong = ski ? weight(s) == best : weight(s) >= avg
        return HStack(spacing: 10) {
            Text("\(s.index)").font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
                .frame(minWidth: 22, alignment: .leading)
            if Glow.largeText {
                Spacer(minLength: 0)
            } else {
                GeometryReader { g in
                    Capsule().fill(Glow.ink.opacity(strong ? 1 : 0.4))
                        .frame(width: max(8, g.size.width * CGFloat(weight(s) / best)))
                }
                .frame(height: 8)
            }
            Text(text(s)).font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
        }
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
        HomeCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Puls").font(.headline)
                Text("Im Schnitt \(Int(avg.rounded())), höchstens \(Int(top.rounded()))").font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let z = zones {
                    GeometryReader { g in
                        let used = z.filter { $0.1 > 0 }, sum = Double(max(1, used.map(\.1).reduce(0, +)))
                        let free = g.size.width - CGFloat(max(0, used.count - 1)) * 3
                        HStack(spacing: 3) {
                            ForEach(used, id: \.0) { x in
                                Capsule().fill(Glow.ink.opacity(x.2)).frame(width: max(3, free * CGFloat(Double(x.1) / sum)))
                            }
                        }
                    }
                    .frame(height: 10)
                    ForEach(z, id: \.0) { x in
                        HStack(spacing: 8) {
                            Circle().fill(Glow.ink.opacity(x.2)).frame(width: 9, height: 9)
                            Text(x.0).font(.subheadline)
                            Spacer(minLength: 8)
                            Text("\(x.1)\u{00A0}min").font(.subheadline.weight(.semibold)).monospacedDigit().fixedSize()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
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
        HStack(spacing: 12) {
            Image(systemName: session.symbol).font(.body.weight(.semibold)).foregroundStyle(Glow.onSoft)
                .frame(width: 40, height: 40)
                .background(Glow.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(.body.weight(.semibold))
                Text((date ? SportDetailPage.day(session.day) + ", " : "") + CoachMath.clock(session.start) + " Uhr").font(.footnote).foregroundStyle(.secondary)
                Text(session.line).font(.footnote).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 12).padding(.horizontal, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct SportDayList: View {
    let day: String
    @ObservedObject private var store = SportStore.shared
    @Environment(\.openSport) private var openSport
    @State private var old: [SportSession] = []     // Tage vor den geladenen 30

    var body: some View {
        let list = (store.recent.filter { $0.day == day } + old.filter { o in o.day == day && !store.recent.contains { $0.id == o.id } }).sorted { $0.start < $1.start }
        VStack(alignment: .leading, spacing: 8) {
            if !list.isEmpty {
                HomeSectionTitle(text: "Gemacht")
                VStack(spacing: 0) {
                    ForEach(list) { s in
                        if s.id != list.first?.id { Divider().padding(.leading, 68) }
                        Button { openSport(s) } label: { SportRow(session: s) }.buttonStyle(.plain)
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .task(id: day) {
            old = []
            guard day < CoachMath.addDays(GlowrepShared.day(Date()), -29), let from = GlowrepShared.date(day, time: "00:00") else { return }
            old = await store.sessions(from: from, to: from.addingTimeInterval(86400))
        }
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
            VStack(alignment: .leading, spacing: 14) {
                TrendHeader(title: "Sport", sub: "Alles außer deinen Trainings in celado")
                Picker("Zeitraum", selection: Binding(get: { days }, set: { storedDays = $0 })) {
                    ForEach(TrendsSpan.all, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
                if let l = list {
                    if l.isEmpty {
                        Text("In diesem Zeitraum hat Apple Health keinen Sport aufgezeichnet.").font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                    } else {
                        sums(l)
                        HomeSectionTitle(text: "Alle Einheiten")
                        LazyVStack(spacing: 0) {
                            ForEach(l) { s in
                                if s.id != l.first?.id { Divider().padding(.leading, 68) }
                                NavigationLink(value: s) { SportRow(session: s, date: true) }.buttonStyle(.plain)
                            }
                        }
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
            .padding(16)
        }
        .trendPage("Sport")
        .navigationDestination(for: SportSession.self) { SportDetailPage(session: $0).environmentObject(engine) }
        .task(id: days) { list = await SportStore.shared.period(days) }
    }

    private func sums(_ l: [SportSession]) -> some View {
        HomeCard {
            VStack(spacing: 14) {
                ForEach(SportSum.of(l)) { g in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(SportMath.count(g.n, g.id)).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(g.text).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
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
    // Häufigste Sportart zuerst
    static func of(_ l: [SportSession]) -> [SportSum] {
        var d: [String: SportSum] = [:]
        for s in l {
            var g = d[s.name] ?? SportSum(id: s.name)
            g.n += 1; g.minutes += s.minutes; g.meters += s.meters ?? 0
            d[s.name] = g
        }
        return d.values.sorted { $0.n != $1.n ? $0.n > $1.n : $0.id < $1.id }
    }
    // „3 Läufe, 2 Skitage“, höchstens zwei Sportarten, dann „und mehr“
    static func line(_ l: [SportSession]) -> String {
        let g = of(l)
        return g.prefix(2).map { SportMath.count($0.n, $0.id) }.joined(separator: ", ") + (g.count > 2 ? " und mehr" : "")
    }
}
