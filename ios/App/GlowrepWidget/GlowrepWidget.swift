import AppIntents
import SwiftUI
import WidgetKit

// Glowrep-Widgets für Home- und Sperrbildschirm:
// Heutiges Training, Wochenfortschritt und Supplements (mit Abhaken direkt im Widget).
// Die Daten legt die App bereit (GlowrepShared.swift), das Widget liest sie nur.

@main
struct GlowrepWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        WeekWidget()
        SuppWidget()
        RestActivityWidget() // Pausen-Timer (GlowrepRestActivity.swift)
    }
}

// MARK: - Daten

struct GlowEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
    let group: Bool

    var today: String { GlowrepShared.day(date) }
    var day: WidgetSnapshot.Day? { snap?.day(today) }
    var dayDone: Int { snap?.date == today ? (day?.exDone ?? 0) : 0 }
    // Heute fertig: alle Übungen geschafft (bzw. Yoga eingetragen)
    var finished: Bool {
        guard let d = day, snap?.date == today else { return false }
        return d.kind == "train" ? d.exTotal > 0 && d.exDone >= d.exTotal : d.done
    }
    var supps: [WidgetSnapshot.Supp] { snap?.suppsFor(today) ?? [] }
    var nextSupp: WidgetSnapshot.Supp? { supps.first { !$0.taken } }

    // Montag bis Sonntag der aktuellen Woche
    var week: [WidgetSnapshot.Day] {
        let cal = Calendar.current, start = cal.startOfDay(for: date)
        let wd = (cal.component(.weekday, from: start) + 5) % 7 // Montag = 0
        guard let mon = cal.date(byAdding: .day, value: -wd, to: start) else { return [] }
        return (0..<7).map { i in
            let d = GlowrepShared.day(cal.date(byAdding: .day, value: i, to: mon) ?? mon)
            return snap?.day(d) ?? .init(d: d, kind: "rest", title: "", sub: "", done: false, exDone: 0, exTotal: 0)
        }
    }
    var weekPlanned: Int { week.filter { $0.kind == "train" }.count }
    var weekDone: Int { week.filter { $0.kind == "train" && $0.done }.count }

    // Nächstes Training ab morgen
    var nextTraining: (String, WidgetSnapshot.Day)? {
        let cal = Calendar.current
        for i in 1...7 {
            guard let d = cal.date(byAdding: .day, value: i, to: date), let x = snap?.day(GlowrepShared.day(d)), x.kind == "train" else { continue }
            let label = i == 1 ? "Morgen" : d.formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "de_DE")))
            return (label, x)
        }
        return nil
    }
}

struct GlowProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlowEntry { GlowEntry(date: Date(), snap: .sample, group: true) }

    func getSnapshot(in context: Context, completion: @escaping (GlowEntry) -> Void) {
        let snap = GlowrepShared.loadSnapshot()
        completion(GlowEntry(date: Date(), snap: context.isPreview && snap == nil ? .sample : snap, group: GlowrepShared.canShare))
    }

    // Neu zeichnen zu jeder Supplement-Uhrzeit und um Mitternacht
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlowEntry>) -> Void) {
        let snap = GlowrepShared.loadSnapshot(), group = GlowrepShared.canShare
        let now = Date(), cal = Calendar.current
        let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(3600)
        var dates = [now, midnight]
        for t in Set(snap?.supps.map(\.t) ?? []) {
            if let d = GlowrepShared.date(GlowrepShared.day(now), time: t), d > now { dates.append(d) }
        }
        let entries = dates.sorted().map { GlowEntry(date: $0, snap: snap, group: group) }
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(60))))
    }
}

// MARK: - Abhaken im Widget

struct ToggleSuppIntent: AppIntent {
    static var title: LocalizedStringResource = "Supplement abhaken"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Supplement") var key: String
    @Parameter(title: "Tag") var date: String

    init() {}
    init(key: String, date: String) { self.key = key; self.date = date }

    func perform() async throws -> some IntentResult {
        let snap = GlowrepShared.loadSnapshot()
        let taken = snap?.suppsFor(date).first { $0.key == key }?.taken ?? false
        GlowrepShared.addPending(date: date, keys: [key], taken: !taken)
        return .result()
    }
}

// MARK: - Bausteine

private let accent = Color.orange
private let suppGreen = Color.green

struct NeedsSetup: View {
    let entry: GlowEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: entry.group ? "arrow.up.forward.app" : "lock.circle")
                .font(.title2).foregroundStyle(accent)
            Text(entry.group ? "Öffne Glowrep einmal" : "Widgets brauchen noch einen Schritt")
                .font(.headline)
            Text(entry.group ? "Dann erscheinen hier deine Daten." : "Siehe Anleitung: Widgets einschalten.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct Header: View {
    let icon: String, text: String, color: Color
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .labelStyle(.titleAndIcon)
    }
}

struct WeekStrip: View {
    let entry: GlowEntry
    private let letters = ["M", "D", "M", "D", "F", "S", "S"]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(entry.week.enumerated()), id: \.offset) { i, d in
                VStack(spacing: 4) {
                    Text(letters[i]).font(.caption2.weight(d.d == entry.today ? .bold : .regular))
                        .foregroundStyle(d.d == entry.today ? .primary : .secondary)
                    dot(d)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private func dot(_ d: WidgetSnapshot.Day) -> some View {
        let size: CGFloat = 18
        switch (d.kind, d.done) {
        case ("train", true), ("yoga", true), ("act", true):
            Circle().fill(d.kind == "train" ? accent : Color.purple).frame(width: size, height: size)
                .overlay(Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white))
        case ("train", false):
            Circle().strokeBorder(d.d < entry.today ? Color.secondary.opacity(0.5) : accent, lineWidth: 2).frame(width: size, height: size)
        case ("yoga", false), ("act", false):
            Circle().strokeBorder(Color.purple.opacity(0.7), lineWidth: 2).frame(width: size, height: size)
        default:
            Circle().fill(Color.secondary.opacity(0.25)).frame(width: 6, height: 6).frame(width: size, height: size)
        }
    }
}

struct SuppRow: View {
    let s: WidgetSnapshot.Supp, date: String
    var body: some View {
        Button(intent: ToggleSuppIntent(key: s.key, date: date)) {
            HStack(spacing: 8) {
                Image(systemName: s.taken ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(s.taken ? suppGreen : .secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.n).strikethrough(s.taken, color: .secondary)
                        .font(.footnote.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(s.taken ? .secondary : .primary)
                    Text(s.dose.isEmpty ? s.t : "\(s.t) · \(s.dose)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Heutiges Training

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlowrepToday", provider: GlowProvider()) { TodayView(entry: $0) }
            .configurationDisplayName("Heutiges Training")
            .description("Was heute dran ist und wie weit du bist.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct TodayView: View {
    let entry: GlowEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        content.containerBackground(for: .widget) { Color(.systemBackground) }
    }

    @ViewBuilder var content: some View {
        if entry.snap == nil { NeedsSetup(entry: entry) }
        else {
            switch family {
            case .accessoryInline: Text(inline)
            case .accessoryRectangular: rect
            case .systemMedium:
                HStack(alignment: .top, spacing: 16) {
                    main
                    VStack(alignment: .leading, spacing: 10) {
                        Header(icon: "calendar", text: "\(entry.weekDone) von \(entry.weekPlanned) diese Woche", color: .secondary)
                        WeekStrip(entry: entry)
                        Spacer(minLength: 0)
                        if let s = entry.nextSupp {
                            Label("\(s.t) \(s.n)", systemImage: "pills.fill").font(.caption).foregroundStyle(suppGreen).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            default: main
            }
        }
    }

    private var inline: String {
        guard let d = entry.day, d.kind != "rest" else { return "Ruhetag" }
        return entry.finished ? "\(d.title) ✓" : d.title
    }

    private var rect: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let d = entry.day, d.kind != "rest" {
                Label(entry.finished ? "Erledigt" : "Heute", systemImage: d.kind == "yoga" ? "figure.yoga" : "dumbbell.fill").font(.caption.weight(.semibold))
                Text(d.title).font(.headline).lineLimit(1)
                if d.kind == "train" && d.exTotal > 0 { ProgressView(value: Double(entry.dayDone), total: Double(d.exTotal)) }
            } else {
                Label("Ruhetag", systemImage: "moon.zzz.fill").font(.caption.weight(.semibold))
                if let nt = entry.nextTraining { Text("\(nt.0): \(nt.1.title)").font(.headline).lineLimit(2) }
            }
        }
    }

    @ViewBuilder private var main: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let d = entry.day, d.kind != "rest" {
                Header(icon: d.kind == "yoga" ? "figure.yoga" : d.kind == "act" ? "figure.run" : "dumbbell.fill",
                       text: entry.finished ? "Erledigt" : "Heute", color: entry.finished ? suppGreen : accent)
                Text(d.title).font(.headline).lineLimit(3).minimumScaleFactor(0.85)
                if !d.sub.isEmpty { Text(d.sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 0)
                if d.kind == "train" && d.exTotal > 0 {
                    let done = entry.dayDone
                    Text(done >= d.exTotal ? "Alle Übungen geschafft" : "\(done) von \(d.exTotal) Übungen")
                        .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    ProgressView(value: Double(min(done, d.exTotal)), total: Double(d.exTotal)).tint(accent)
                }
            } else {
                Header(icon: "moon.zzz.fill", text: "Ruhetag", color: .indigo)
                Text("Erholen ist Teil des Trainings").font(.headline).lineLimit(3)
                Spacer(minLength: 0)
                if let nt = entry.nextTraining {
                    Text(nt.0).font(.caption2).foregroundStyle(.secondary)
                    Text(nt.1.title).font(.caption.weight(.semibold)).lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Wochenfortschritt

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlowrepWeek", provider: GlowProvider()) { WeekView(entry: $0) }
            .configurationDisplayName("Wochenfortschritt")
            .description("Deine Trainings dieser Woche auf einen Blick.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

struct WeekView: View {
    let entry: GlowEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        content.containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private var frac: Double { entry.weekPlanned > 0 ? Double(entry.weekDone) / Double(entry.weekPlanned) : 0 }

    @ViewBuilder var content: some View {
        if entry.snap == nil { NeedsSetup(entry: entry) }
        else {
            switch family {
            case .accessoryCircular:
                Gauge(value: frac) { Image(systemName: "dumbbell.fill") } currentValueLabel: { Text("\(entry.weekDone)/\(entry.weekPlanned)") }
                    .gaugeStyle(.accessoryCircularCapacity)
            case .systemMedium:
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Header(icon: "flame.fill", text: "Diese Woche", color: accent)
                        Spacer()
                        Text("\(entry.weekDone) von \(entry.weekPlanned) Trainings").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    WeekStrip(entry: entry)
                    Spacer(minLength: 0)
                    Text(message).font(.subheadline.weight(.semibold)).lineLimit(2)
                }
            default:
                VStack(spacing: 8) {
                    ZStack {
                        Circle().stroke(accent.opacity(0.18), lineWidth: 12)
                        Circle().trim(from: 0, to: max(0.001, frac)).stroke(accent, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text("\(entry.weekDone)").font(.system(size: 30, weight: .bold, design: .rounded))
                            Text("von \(entry.weekPlanned)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .padding(4)
                    Text("Trainings diese Woche").font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
    }

    private var message: String {
        let left = entry.weekPlanned - entry.weekDone
        if entry.weekPlanned == 0 { return "Diese Woche ist kein Training geplant." }
        if left <= 0 { return "Woche geschafft. Stark!" }
        if let d = entry.day, d.kind == "train", !entry.finished { return "Heute ist Training. Noch \(left) diese Woche." }
        return left == 1 ? "Noch ein Training diese Woche." : "Noch \(left) Trainings diese Woche."
    }
}

// MARK: - Supplements

struct SuppWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlowrepSupps", provider: GlowProvider()) { SuppView(entry: $0) }
            .configurationDisplayName("Supplements")
            .description("Heutige Supplements, direkt im Widget abhaken.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct SuppView: View {
    let entry: GlowEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        content.containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private var done: Int { entry.supps.filter(\.taken).count }

    @ViewBuilder var content: some View {
        if entry.snap == nil { NeedsSetup(entry: entry) }
        else if entry.supps.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Header(icon: "pills.fill", text: "Supplements", color: suppGreen)
                Text("Noch keine Supplements eingerichtet").font(.subheadline.weight(.semibold))
                Text("In Glowrep unter Ziele").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(done), in: 0...Double(entry.supps.count)) { Image(systemName: "pills.fill") } currentValueLabel: { Text("\(done)/\(entry.supps.count)") }
                    .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label("Supplements \(done)/\(entry.supps.count)", systemImage: "pills.fill").font(.caption.weight(.semibold))
                    if let s = entry.nextSupp { Text("\(s.t) \(s.n)").font(.headline).lineLimit(1) } else { Text("Alles genommen").font(.headline) }
                }
            default:
                let list = visible(family == .systemMedium ? 6 : 3)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Header(icon: "pills.fill", text: "Supplements", color: suppGreen)
                        Spacer()
                        Text("\(done)/\(entry.supps.count)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                    if done == entry.supps.count {
                        Spacer(minLength: 0)
                        Label("Alles genommen", systemImage: "checkmark.seal.fill").font(.subheadline.weight(.semibold)).foregroundStyle(suppGreen)
                        Spacer(minLength: 0)
                    } else if family == .systemMedium {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                            ForEach(list, id: \.key) { SuppRow(s: $0, date: entry.today) }
                        }
                        Spacer(minLength: 0)
                    } else {
                        ForEach(list, id: \.key) { SuppRow(s: $0, date: entry.today) }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    // Offene zuerst (nach Uhrzeit), dann die abgehakten
    private func visible(_ n: Int) -> [WidgetSnapshot.Supp] {
        Array((entry.supps.filter { !$0.taken } + entry.supps.filter(\.taken)).prefix(n))
    }
}

// MARK: - Beispiel für die Widget-Galerie

extension WidgetSnapshot {
    static var sample: WidgetSnapshot {
        let cal = Calendar.current, now = Date()
        let wd = (cal.component(.weekday, from: now) + 5) % 7
        let mon = cal.date(byAdding: .day, value: -wd, to: cal.startOfDay(for: now)) ?? now
        let kinds = ["train", "rest", "train", "yoga", "train", "rest", "train"]
        let days = (0..<14).map { i -> Day in
            let d = GlowrepShared.day(cal.date(byAdding: .day, value: i, to: mon) ?? mon), k = kinds[i % 7]
            return Day(d: d, kind: k, title: k == "train" ? "Ganzkörper Kraft" : k == "yoga" ? "Yoga" : "", sub: k == "train" ? "Tag A · ca. 60 min" : "",
                       done: i < wd && k != "rest", exDone: 3, exTotal: 7)
        }
        return WidgetSnapshot(date: GlowrepShared.day(now), days: days,
                              supps: [.init(key: "a_08:00", t: "08:00", n: "Kreatin", dose: "5 g", taken: true),
                                      .init(key: "b_08:00", t: "08:00", n: "Vitamin D", dose: "1 Tablette", taken: false),
                                      .init(key: "c_20:00", t: "20:00", n: "Magnesium", dose: "300 mg", taken: false)],
                              suppDate: nil, updated: now.timeIntervalSince1970)
    }
}
