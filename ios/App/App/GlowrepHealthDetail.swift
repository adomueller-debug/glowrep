import SwiftUI
import UIKit
import Charts
import UserNotifications

// Detailseiten für Schlaf, Erholung und Belastung, der Monatskalender (Datum oben antippen),
// Trend-Kacheln mit Normalbereich, Schlafplan (Abschalten, Schlafenszeit, Aufwachen) und Schlafbedarf für heute Nacht.
// Gerechnet wird weiter in GlowrepCoach.swift. Hier wird nur für andere Tage nachgerechnet und angezeigt.

// MARK: - Tag + Ziel einer Detailseite

struct HealthRoute: Hashable, Identifiable {
    let kind: CoachKind
    let day: String
    var id: String { "\(kind.rawValue)-\(day)" }
}

enum HealthDay {
    static var today: String { GlowrepShared.day(Date()) }

    static func date(_ day: String) -> Date { GlowrepShared.date(day, time: "12:00") ?? Date() }

    static func label(_ day: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d. MMMM"
        let d = date(day), s = f.string(from: d)
        if day == today { return "Heute, \(s)" }
        if day == CoachMath.addDays(today, -1) { return "Gestern, \(s)" }
        f.dateFormat = "EEEE, d. MMMM"
        return f.string(from: d)
    }
}

// MARK: - Verlauf: rechnet vergangene Tage nach und merkt sich das Ergebnis, bis neue Health-Daten kommen

@MainActor
final class CoachHistory {
    static let shared = CoachHistory()
    private let coach = GlowrepCoach.shared
    private var stamp = ""
    private var days: [String: CoachToday] = [:]
    private var scoreCache: [CoachKind: [String: Int]]?
    private var seriesCache: [HealthMetric: [CoachValuePoint]] = [:]

    private func check() {
        let s = "\(coach.raw?.loadedAt.timeIntervalSince1970 ?? 0)-\(coach.sleepNeed)-\(CoachManual.stamp)"
        if s != stamp { stamp = s; days = [:]; scoreCache = nil; seriesCache = [:] }
    }

    // Heute kommt live aus dem Coach, andere Tage werden einmal gerechnet
    func day(_ d: String) -> CoachToday? {
        // Nachts zeigt coach.today noch gestern (carryDay): dann gehört er zu gestern, heute wird normal gerechnet
        if let t = coach.today, d == (t.carryDay ?? HealthDay.today) { return t }
        check()
        if let c = days[d] { return c }
        guard let raw = coach.raw else { return nil }
        let t = CoachMath.today(raw: raw, need: coach.sleepNeed, day: d)
        days[d] = t
        return t
    }

    var firstDay: String {
        guard let raw = coach.raw else { return HealthDay.today }
        let keys = Array(raw.nights.keys) + Array(raw.hrv.keys) + Array(raw.steps.keys) + Array(raw.hrMinutes.keys)
        return keys.min() ?? HealthDay.today
    }

    func scores(_ kind: CoachKind) -> [String: Int] {
        check()
        if scoreCache == nil { scoreCache = build() }
        var out = scoreCache?[kind] ?? [:]
        if let t = coach.today {
            let s = kind == .sleep ? t.sleep : kind == .recovery ? t.recovery : t.strain
            out[t.carryDay ?? HealthDay.today] = s.value
        }
        return out
    }

    private func build() -> [CoachKind: [String: Int]] {
        guard let raw = coach.raw else { return [:] }
        var sl: [String: Int] = [:], rc: [String: Int] = [:], st: [String: Int] = [:]
        // gleiche Rechnung wie der 30-Tage-Verlauf in CoachMath.today
        let loads = CoachMath.dailyLoads(raw: raw)
        var d = firstDay
        let end = HealthDay.today
        var n = 0
        while d <= end && n < 400 {
            let s = CoachMath.sleep(raw: raw, day: d, needBase: coach.sleepNeed)?.value
            if let s { sl[d] = s }
            if let r = CoachMath.recovery(raw: raw, day: d, sleepScore: s, load: CoachMath.loadState(loads, before: d)).value { rc[d] = r }
            if let x = loads[d] { st[d] = CoachMath.percent(x) }
            d = CoachMath.addDays(d, 1)
            n += 1
        }
        return [.sleep: sl, .recovery: rc, .strain: st]
    }

    // Werte einer Kennzahl je Tag, aufsteigend
    func series(_ m: HealthMetric) -> [CoachValuePoint] {
        if let k = m.scoreKind {
            return scores(k).map { CoachValuePoint(day: $0.key, v: Double($0.value)) }.sorted { $0.day < $1.day }
        }
        check()
        if let c = seriesCache[m] { return c }
        guard let raw = coach.raw else { return [] }
        var dict: [String: Double] = [:]
        switch m {
        case .asleep: for (k, n) in raw.nights { dict[k] = n.asleep }
        case .rem: for (k, n) in raw.nights where n.hasStages { dict[k] = n.rem }
        case .deep: for (k, n) in raw.nights where n.hasStages { dict[k] = n.deep }
        case .hrDip: for k in raw.nights.keys { if let v = Self.dip(raw, k) { dict[k] = v } }
        case .sleepBalance:
            let base = coach.sleepNeed
            for k in raw.nights.keys {
                let week = (0..<7).compactMap { raw.nights[CoachMath.addDays(k, -$0)] }
                if week.count >= 3 { dict[k] = week.reduce(0) { $0 + $1.asleep - base } }
            }
        case .hrv: dict = raw.hrv
        case .rhr: dict = raw.rhr
        case .resp: dict = raw.resp
        case .spo2: dict = raw.spo2
        case .temp:
            for (k, v) in raw.temp {
                let b = CoachMath.baseline(raw.temp, before: k)
                if b.count >= 5 { dict[k] = v - CoachMath.mean(b) }
            }
        case .activeMin:
            for k in raw.hrMinutes.keys { if let s = CoachMath.strain(raw: raw, day: k) { dict[k] = (s.mid + s.hard).rounded() } }
        case .dayHR:
            let cal = Calendar.current
            for (k, mins) in raw.hrMinutes {
                let v = mins.filter { (9..<21).contains(cal.component(.hour, from: $0.0)) }.map(\.1)
                if v.count >= 30 { dict[k] = CoachMath.mean(v) }
            }
        case .energy: dict = raw.energy.filter { $0.value > 0 }
        case .steps: dict = raw.steps.filter { $0.value > 0 }
        default: break
        }
        let out = dict.map { CoachValuePoint(day: $0.key, v: $0.value) }.sorted { $0.day < $1.day }
        seriesCache[m] = out
        return out
    }

    // Puls-Abfall im Schlaf: Schnitt im Schlaf gegenüber dem Schnitt am Vortag (9–21 Uhr)
    static func dip(_ raw: CoachRaw, _ d: String) -> Double? {
        guard let n = raw.nights[d] else { return nil }
        let prev = CoachMath.addDays(d, -1)
        let all = (raw.hrMinutes[prev] ?? []) + (raw.hrMinutes[d] ?? [])
        let asleep = all.filter { $0.0 >= n.bed && $0.0 <= n.wake }.map(\.1)
        let cal = Calendar.current
        let awake = (raw.hrMinutes[prev] ?? []).filter { (9..<21).contains(cal.component(.hour, from: $0.0)) && $0.0 < n.bed }.map(\.1)
        guard asleep.count >= 30, awake.count >= 30 else { return nil }
        let a = CoachMath.mean(awake)
        return a > 0 ? (1 - CoachMath.mean(asleep) / a) * 100 : nil
    }
}

// MARK: - Kennzahlen für die Trend-Kacheln

enum HealthMetric: String, CaseIterable, Identifiable {
    case sleepScore, asleep, rem, deep, hrDip, sleepBalance
    case recovery, hrv, rhr, resp, spo2, temp
    case strain, activeMin, dayHR, energy, steps

    var id: String { rawValue }

    static func of(_ kind: CoachKind) -> [HealthMetric] {
        switch kind {
        case .sleep: return [.sleepScore, .asleep, .rem, .deep, .hrDip, .sleepBalance]
        case .recovery: return [.recovery, .hrv, .rhr, .resp, .spo2, .temp]
        case .strain: return [.strain, .activeMin, .dayHR, .energy, .steps]
        }
    }

    var kind: CoachKind {
        switch self {
        case .sleepScore, .asleep, .rem, .deep, .hrDip, .sleepBalance: return .sleep
        case .recovery, .hrv, .rhr, .resp, .spo2, .temp: return .recovery
        default: return .strain
        }
    }

    var scoreKind: CoachKind? {
        switch self {
        case .sleepScore: return .sleep
        case .recovery: return .recovery
        case .strain: return .strain
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .sleepScore: return "Schlafwert"
        case .asleep: return "Schlafdauer"
        case .rem: return "REM-Schlaf"
        case .deep: return "Tiefschlaf"
        case .hrDip: return "Puls-Abfall im Schlaf"
        case .sleepBalance: return "Schlafbilanz 7 Tage"
        case .recovery: return "Erholungswert"
        case .hrv: return "HRV in der Nacht"
        case .rhr: return "Ruhepuls"
        case .resp: return "Atemfrequenz"
        case .spo2: return "Sauerstoffsättigung"
        case .temp: return "Handgelenk-Temperatur"
        case .strain: return "Belastungswert"
        case .activeMin: return "Aktive Minuten"
        case .dayHR: return "Puls am Tag"
        case .energy: return "Aktive Energie"
        case .steps: return "Schritte"
        }
    }

    var symbol: String {
        switch self {
        case .sleepScore: return "moon.zzz.fill"
        case .asleep: return "clock.fill"
        case .rem: return "moon.fill"
        case .deep: return "moon.haze.fill"
        case .hrDip: return "arrow.down.heart.fill"
        case .sleepBalance: return "scalemass.fill"
        case .recovery: return "leaf.fill"
        case .hrv: return "waveform.path.ecg"
        case .rhr: return "heart.fill"
        case .resp: return "lungs.fill"
        case .spo2: return "drop.fill"
        case .temp: return "thermometer.medium"
        case .strain: return "flame.fill"
        case .activeMin: return "figure.run"
        case .dayHR: return "heart.text.square.fill"
        case .energy: return "bolt.fill"
        case .steps: return "shoeprints.fill"
        }
    }

    // +1 mehr ist besser, −1 weniger ist besser, 0 nur Abweichungen zählen
    var better: Int {
        switch self {
        case .rhr: return -1
        case .resp, .temp, .strain, .dayHR: return 0
        default: return 1
        }
    }

    var minSD: Double {
        switch self {
        case .sleepScore: return 5
        case .asleep: return 20
        case .rem: return 10
        case .deep: return 8
        case .hrDip: return 3
        case .sleepBalance: return 30
        case .recovery: return 8
        case .hrv: return 3
        case .rhr: return 1.5
        case .resp: return 0.4
        case .spo2: return 0.8
        case .temp: return 0.2
        case .strain: return 8
        case .activeMin: return 5
        case .dayHR: return 2
        case .energy: return 50
        case .steps: return 500
        }
    }

    // Wert und Einheit getrennt, damit die Einheit kleiner dargestellt werden kann
    func format(_ v: Double) -> (String, String) {
        func dec(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",") }
        switch self {
        case .sleepScore, .recovery, .strain: return ("\(Int(v.rounded()))", "%")
        case .asleep, .rem, .deep: return (CoachMath.hm(v), "")
        case .activeMin: return ("\(Int(v.rounded()))", "min")
        case .sleepBalance: return ((v >= 0 ? "+" : "−") + CoachMath.hm(abs(v)), "")
        case .hrDip: return ("\(Int(v.rounded()))", "%")
        case .hrv: return ("\(Int(v.rounded()))", "ms")
        case .rhr, .dayHR: return ("\(Int(v.rounded()))", "S/min")
        case .resp: return (dec(v), "/min")
        case .spo2: return (dec(v), "%")
        case .temp: return ((v >= 0 ? "+" : "−") + dec(abs(v)), "°C")
        case .energy: return (CoachMath.thousands(v), "kcal")
        case .steps: return (CoachMath.thousands(v), "")
        }
    }

    var about: String {
        switch self {
        case .sleepScore: return "Der Schlafwert der Nacht: Dauer im Verhältnis zum Bedarf, Tief- und REM-Schlaf, Effizienz, Regelmäßigkeit und Unterbrechungen."
        case .asleep: return "Wie lange du wirklich geschlafen hast, ohne die Wachphasen im Bett."
        case .rem: return "Im REM-Schlaf verarbeitet das Gehirn den Tag und festigt Gelerntes. Meist 20–25 % der Nacht, vor allem gegen Morgen."
        case .deep: return "Im Tiefschlaf repariert der Körper Muskeln und schüttet Wachstumshormon aus. Meist 13–23 % der Nacht, vor allem in der ersten Hälfte."
        case .hrDip: return "Um wie viel Prozent dein Puls im Schlaf unter dem Puls des Vortags liegt. Ein deutlicher Abfall (oft 10–20 %) zeigt erholsamen Schlaf. Spätes Essen, Alkohol oder Training am Abend machen ihn kleiner."
        case .sleepBalance: return "Summe der letzten 7 Nächte im Vergleich zu deinem Grundbedarf. Minus heißt Schlafmangel, den du in den nächsten Nächten mit etwas früher ins Bett ausgleichen kannst."
        case .recovery: return "Der Erholungswert des Morgens aus HRV, Ruhepuls und Schlaf, verglichen mit deinen letzten 30 Tagen."
        case .hrv: return "Die Herzratenvariabilität in der Nacht. Höher als dein Schnitt heißt: Das Nervensystem ist entspannt und erholt. Nur der Vergleich mit dir selbst zählt."
        case .rhr: return "Dein Ruhepuls des Tages. Liegt er über deinem Normalbereich, ist der Körper oft noch mit Erholung beschäftigt (hartes Training, wenig Schlaf, Alkohol, Infekt)."
        case .resp: return "Atemzüge pro Minute im Schlaf. Sehr stabil, darum fällt ein Anstieg früh auf, oft vor einem Infekt."
        case .spo2: return "Sauerstoff im Blut, von der Apple Watch nachts gemessen. Meist 95–100 %. Einzelne tiefere Werte sind normal, dauerhaft unter 92 % solltest du ärztlich abklären lassen."
        case .temp: return "Abweichung der Hauttemperatur im Schlaf von deinem Schnitt. Mehr als etwa +0,5 °C kann auf einen Infekt, Alkohol oder ein warmes Schlafzimmer hinweisen."
        case .strain: return "Die Belastung des Tages aus Puls (Trainingslast nach Banister) und Schritten. Wie viel gut ist, hängt von deiner Erholung ab."
        case .activeMin: return "Minuten mit mittlerem oder hartem Puls (ab 50 % deiner Pulsreserve). Für Herz und Fettabbau sind etwa 150 Minuten pro Woche ein gutes Ziel."
        case .dayHR: return "Dein durchschnittlicher Puls tagsüber (9–21 Uhr). Steigt er ohne Grund über Tage an, ist oft Stress, wenig Schlaf oder ein Infekt im Spiel."
        case .energy: return "Kalorien, die du durch Bewegung verbrannt hast, ohne den Grundumsatz. Aus Apple Health."
        case .steps: return "Schritte des Tages. Für Fettabbau und Herz sind 8.000–10.000 am Tag ein gutes Ziel."
        }
    }
}

// Wert eines Tages im Vergleich zum Normalbereich (Schnitt ± Streuung der 30 Tage davor)
struct MetricStats {
    enum Status { case normal, high, low, learning, none }
    var value: Double?
    var band: ClosedRange<Double>?
    var status: Status = .none

    init(_ m: HealthMetric, _ pts: [CoachValuePoint], day: String) {
        value = pts.first { $0.day == day }?.v
        let from = CoachMath.addDays(day, -30)
        let base = pts.filter { $0.day < day && $0.day >= from }.map(\.v)
        if base.count >= 5 {
            let mean = CoachMath.mean(base), sd = max(m.minSD, CoachMath.sd(base))
            band = (mean - sd)...(mean + sd)
        }
        guard let v = value else { return }
        guard let b = band else { status = .learning; return }
        status = v > b.upperBound ? .high : v < b.lowerBound ? .low : .normal
    }

    func text(_ m: HealthMetric) -> String {
        switch status {
        case .normal: return "Im Normalbereich"
        case .high: return "Über normal"
        case .low: return "Unter normal"
        case .learning: return "Normalbereich folgt"
        case .none: return "Keine Daten"
        }
    }
}

// MARK: - Trend-Kacheln

struct MetricTrends: View {
    let kind: CoachKind
    let day: String
    var skipScore = false   // Detailseite: der Wert selbst steht schon oben
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var open: HealthMetric?

    private struct Row: Identifiable { let metric: HealthMetric; let points: [CoachValuePoint]; var id: String { metric.rawValue } }

    var body: some View {
        let metrics: [HealthMetric] = HealthMetric.of(kind).filter { !skipScore || $0.scoreKind == nil }
        let list: [Row] = metrics.map { Row(metric: $0, points: CoachHistory.shared.series($0)) }.filter { !$0.points.isEmpty }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                HomeSectionTitle(text: "Verlauf")
                TileGrid {
                    ForEach(list) { row in
                        Button { open = row.metric } label: { MetricTile(metric: row.metric, points: row.points, day: MetricTile.lastDay(row.points, day), asked: day) }
                            .buttonStyle(TilePress())
                    }
                }
            }
            .sheet(item: $open) { m in MetricDetail(metric: m, day: day) }
        }
    }
}

struct MetricTile: View {
    let metric: HealthMetric
    let points: [CoachValuePoint]
    let day: String
    var asked: String? = nil      // gewünschter Tag: Fehlt dort der Wert, steht der letzte da, mit „Zuletzt …“

    // letzter Tag bis einschließlich `day`, an dem es einen Wert gibt
    static func lastDay(_ pts: [CoachValuePoint], _ day: String) -> String {
        pts.filter { $0.day <= day }.map(\.day).max() ?? day
    }

    var body: some View {
        let st = MetricStats(metric, points, day: day)
        let f: (String, String) = st.value.map { metric.format($0) } ?? ("–", "")
        ValueTile(value: f.0, unit: f.1, label: metric.title) {
            VStack(alignment: .leading, spacing: 8) {
                Sparkline(metric: metric, points: points, day: day, band: st.band).frame(height: 36)
                Text(asked == nil || asked == day ? st.text(metric) : "Zuletzt \(TrendFmt.weekdayShort(day))").font(.footnote).foregroundStyle(Glow.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// Kleine Kurve der letzten 3 Wochen bis zum gewählten Tag, Normalbereich als ruhiges Band
struct Sparkline: View {
    let metric: HealthMetric
    let points: [CoachValuePoint]
    let day: String
    let band: ClosedRange<Double>?
    var days = 21

    var body: some View {
        let from = CoachMath.addDays(day, -(days - 1))
        let pts = points.filter { $0.day >= from && $0.day <= day }
        let color = ScoreTile.color(metric.kind)
        let vals = pts.map(\.v) + (band.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let lo = vals.min() ?? 0, hi = vals.max() ?? 1
        let pad = max(0.0001, (hi - lo) * 0.12)
        let x0 = HealthDay.date(from).addingTimeInterval(-6 * 3600), x1 = HealthDay.date(day).addingTimeInterval(20 * 3600)
        Chart {
            if let b = band {
                RectangleMark(xStart: .value("von", x0), xEnd: .value("bis", x1),
                              yStart: .value("unten", b.lowerBound), yEnd: .value("oben", b.upperBound))
                    .foregroundStyle(HomeTile.tray)
                    .cornerRadius(5)
            }
            ForEach(pts) { p in
                LineMark(x: .value("Tag", HealthDay.date(p.day)), y: .value(metric.title, p.v))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            }
            if let last = pts.last(where: { $0.day == day }) {
                PointMark(x: .value("Tag", HealthDay.date(last.day)), y: .value(metric.title, last.v))
                    .foregroundStyle(color)
                    .symbolSize(56)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXScale(domain: x0...x1)
        .chartYScale(domain: (lo - pad)...(hi + pad))
        // Unter 2 Werten gibt es keine Kurve: Hinweis statt leerem Band
        .opacity(pts.count >= 2 ? 1 : 0)
        .overlay(alignment: .bottomLeading) {
            if pts.count < 2 {
                Text("Kurve ab 2 Werten").font(.caption2).foregroundStyle(Glow.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityHidden(true)
    }
}

// Große Ansicht einer Kennzahl: Satz, Zeitraum, Kurve, Schnitt und Spannweite, Normalbereich, Erklärung
struct MetricDetail: View {
    let metric: HealthMetric
    let day: String
    @Environment(\.dismiss) private var dismiss
    @State private var range = 30
    @State private var sel: Date?

    var body: some View {
        let all = CoachHistory.shared.series(metric)
        let from = CoachMath.addDays(day, -(range - 1))
        let pts = all.filter { $0.day >= from && $0.day <= day }
        // Heute noch nichts gemessen: der letzte vorhandene Wert zählt
        let at = MetricTile.lastDay(all, day)
        let st = MetricStats(metric, all, day: at)
        let color = ScoreTile.color(metric.kind)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: Self.fact(metric, st), meaning: Self.meaning(metric, st, at: at, today: day))
                    Picker("Zeitraum", selection: $range) {
                        Text("Woche").tag(7)
                        Text("Monat").tag(30)
                        Text("3 Monate").tag(90)
                    }
                    .modifier(SegmentStyle())
                    HomeCard {
                        if pts.count < 2 {
                            Text("Noch zu wenige Werte in diesem Zeitraum.").font(.subheadline).foregroundStyle(Glow.sub)
                                .frame(maxWidth: .infinity, minHeight: 120)
                        } else {
                            let p: CoachValuePoint = Self.nearest(pts, sel) ?? pts[pts.count - 1]
                            let first: String = CoachMath.addDays(day, -89)
                            let whole: [CoachValuePoint] = all.filter { $0.day >= first && $0.day <= day }
                            VStack(alignment: .leading, spacing: 12) {
                                VStack(alignment: .leading, spacing: 1) {
                                    ValueText(value: metric.format(p.v).0, unit: metric.format(p.v).1, size: 40)
                                    Text(HealthDay.label(p.day)).font(.subheadline).foregroundStyle(Glow.sub)
                                }
                                .accessibilityElement(children: .combine)
                                chart(whole, shown: pts, on: sel == nil ? nil : p, from: from, band: st.band, color: color)
                            }
                            .sensoryFeedback(.selection, trigger: sel == nil ? nil : p.day)
                        }
                    }
                    if pts.count >= 2 {
                        let vs = pts.map(\.v)
                        HomeTileRow {
                            stat("Schnitt", metric.format(CoachMath.mean(vs)))
                            stat("Tiefster", metric.format(vs.min() ?? 0))
                            stat("Höchster", metric.format(vs.max() ?? 0))
                        }
                    }
                    if let b = st.band, let v = st.value {
                        let lo = metric.format(b.lowerBound), hi = metric.format(b.upperBound)
                        ValueTile(value: "\(lo.0) bis \(hi.0)", unit: hi.1, label: "Dein Normalbereich der letzten 30 Tage") {
                            OwnRange(pos: OwnRange.place(v, b), color: color, dot: 16)
                        }
                    }
                    HomeCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Was ist das?").font(.body.weight(.semibold))
                            Text(metric.about).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Aus deinen Apple-Health-Daten, direkt auf dem iPhone. Kein Ersatz für ärztlichen Rat.")
                        .font(.footnote).foregroundStyle(Glow.sub).padding(.horizontal, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .readableWidth()
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(metric.title)
            .inlineBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .presentationDetents([.large])
    }

    private static func fact(_ m: HealthMetric, _ st: MetricStats) -> String {
        guard let v = st.value else { return "\(m.title): noch keine Messung." }
        let f = m.format(v)
        return m.title + ": " + f.0 + (f.1.isEmpty ? "" : "\u{00A0}" + f.1) + "."
    }

    private static func meaning(_ m: HealthMetric, _ st: MetricStats, at: String, today: String) -> String {
        guard let v = st.value else { return "Sobald ein Wert da ist, siehst du hier deinen Verlauf." }
        let when: String = at == today ? "" : " Gemessen am \(TrendFmt.date(at, "d. MMMM"))."
        guard let b = st.band else { return "Dein Normalbereich folgt nach ein paar Messungen." + when }
        let d: Double = v - (b.lowerBound + b.upperBound) / 2
        // Werte mit Vorzeichen (Bilanz, Temperatur) tragen den Abstand schon in sich
        let signed: Bool = m == .temp || m == .sleepBalance
        let f = m.format(abs(d))
        let gap: String = signed || f.0 == "0" || f.0 == "0,0" || f.0 == "0 h" ? "" : ", \(f.0)\(f.1.isEmpty ? "" : "\u{00A0}" + f.1) \(d > 0 ? "mehr" : "weniger") als dein Schnitt"
        switch st.status {
        case .high: return "Über deinem Normalbereich\(gap)." + when
        case .low: return "Unter deinem Normalbereich\(gap)." + when
        default: return "Das ist für dich normal." + when
        }
    }

    private static func nearest(_ pts: [CoachValuePoint], _ sel: Date?) -> CoachValuePoint? {
        guard let s = sel else { return nil }
        return pts.min { abs(HealthDay.date($0.day).timeIntervalSince(s)) < abs(HealthDay.date($1.day).timeIntervalSince(s)) }
    }

    // Höhe aus den sichtbaren Werten und dem Normalbereich
    private static func height(_ pts: [CoachValuePoint], _ band: ClosedRange<Double>?) -> ClosedRange<Double> {
        let vs: [Double] = pts.map(\.v) + (band.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let lo: Double = vs.min() ?? 0, hi: Double = vs.max() ?? 1
        let pad: Double = max((hi - lo) * 0.1, abs(hi) * 0.005, 0.05)
        return (lo - pad)...(hi + pad)
    }

    // `pts`: alle 90 Tage, `shown`: der gewählte Zeitraum. Beim Wechsel zoomt der Ausschnitt, statt dass die Kurve neu erscheint
    private func chart(_ pts: [CoachValuePoint], shown: [CoachValuePoint], on: CoachValuePoint?, from: String, band: ClosedRange<Double>?, color: Color) -> some View {
        let left: Date = HealthDay.date(from).addingTimeInterval(-12 * 3600), right: Date = HealthDay.date(day).addingTimeInterval(12 * 3600)
        return Chart {
            if let b = band {
                RectangleMark(xStart: .value("von", left), xEnd: .value("bis", right),
                              yStart: .value("unten", b.lowerBound), yEnd: .value("oben", b.upperBound))
                    .foregroundStyle(HomeTile.tray)
                    .cornerRadius(8)
            }
            ForEach(pts) { p in
                LineMark(x: .value("Tag", HealthDay.date(p.day)), y: .value(metric.title, p.v))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            }
            if let last = pts.last {
                PointMark(x: .value("Tag", HealthDay.date(last.day)), y: .value(metric.title, last.v))
                    .foregroundStyle(color).symbolSize(90)
            }
        }
        .chartXSelection(value: $sel)
        .chartXScale(domain: left...right)
        .chartYScale(domain: Self.height(shown, band))
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisValueLabel() } }
        .chartXAxis {
            if range == 7 {
                AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) }
            } else {
                AxisMarks(values: .stride(by: .day, count: range == 30 ? 7 : 21)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) }
            }
        }
        .zoomPlot()
        .modifier(CurveEnd(at: on.map { HealthDay.date($0.day) }, value: on?.v, color: color))
        .frame(height: 200)
        .animation(GlowMotion.zoom, value: range)
        .onChange(of: range) { sel = nil }
    }

    private func stat(_ label: String, _ v: (String, String)) -> some View {
        ValueTile(value: v.0, unit: v.1, label: label)
    }
}

// MARK: - Monatskalender: jeder Tag mit kleinem Balken, der neueste Monat oben, ältere klappen auf

struct CalMonth: Identifiable {
    let year: Int
    let month: Int
    var id: String { String(format: "%04d-%02d", year, month) }

    var title: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "LLLL yyyy"
        let d = Calendar.current.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
        return f.string(from: d)
    }

    // Tage im Raster, Montag zuerst; nil = leeres Feld
    var cells: [String?] {
        let cal = Calendar.current
        guard let first = cal.date(from: DateComponents(year: year, month: month, day: 1)),
              let n = cal.range(of: .day, in: .month, for: first)?.count else { return [] }
        let lead = (cal.component(.weekday, from: first) + 5) % 7
        return Array(repeating: nil, count: lead) + (1...n).map { String(format: "%04d-%02d-%02d", year, month, $0) }
    }

    static func range(from: String, to: String) -> [CalMonth] {
        let a = from.split(separator: "-").compactMap { Int($0) }, b = to.split(separator: "-").compactMap { Int($0) }
        guard a.count == 3, b.count == 3 else { return [] }
        var out: [CalMonth] = []
        var y = a[0], m = a[1]
        while (y, m) <= (b[0], b[1]) && out.count < 36 {
            out.append(CalMonth(year: y, month: m))
            m += 1
            if m > 12 { m = 1; y += 1 }
        }
        return out
    }
}

struct HealthCalendar: View {
    @State var kind: CoachKind
    let selected: String
    let onPick: (CoachKind, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage("glowrep.calendar.kind") private var lastKind = CoachKind.recovery.rawValue
    @State private var open: Set<String> = []

    private static let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    var body: some View {
        let today = HealthDay.today
        // mindestens die letzten 3 Monate zeigen, auch wenn es noch weniger Daten gibt
        let first = min(CoachHistory.shared.firstDay, CoachMath.addDays(today, -62))
        let months: [CalMonth] = CalMonth.range(from: first, to: today).reversed()
        let scores = CoachHistory.shared.scores(kind)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: fact(months, scores), meaning: meaning(months, scores))
                    Picker("Wert", selection: $kind) {
                        ForEach(CoachKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .modifier(SegmentStyle())
                    ForEach(months) { mo in month(mo, scores: scores, today: today) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .readableWidth()
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Verlauf")
            .inlineBar()
            .toolbar {
                SheetClose { dismiss() }
                ToolbarItem(placement: .confirmationAction) { Button("Heute") { pick(today) } }
            }
            .onChange(of: kind) { _, k in lastKind = k.rawValue }
            .onAppear { open = [String(today.prefix(7)), String(selected.prefix(7))] }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func pick(_ d: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        onPick(kind, d)
        dismiss()
    }

    private func average(_ mo: CalMonth?, _ scores: [String: Int]) -> Int? {
        guard let mo else { return nil }
        let vals: [Int] = scores.filter { $0.key.hasPrefix(mo.id) }.map(\.value)
        guard !vals.isEmpty else { return nil }
        return Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())
    }

    private func name(_ mo: CalMonth) -> String { mo.title.split(separator: " ").first.map(String.init) ?? mo.title }

    private func fact(_ months: [CalMonth], _ scores: [String: Int]) -> String {
        guard let now = months.first else { return "Noch kein Verlauf." }
        guard let a = average(now, scores) else { return "\(name(now)), noch kein Wert." }
        return "\(name(now)), im Schnitt \(a)\u{00A0}%."
    }

    private func meaning(_ months: [CalMonth], _ scores: [String: Int]) -> String {
        guard months.count > 1, let a = average(months[0], scores), let b = average(months[1], scores) else { return "Tippe auf einen Tag, um ihn zu öffnen." }
        let last: String = name(months[1])
        if abs(a - b) < 2 { return "Etwa so wie im \(last)." }
        switch kind {
        case .sleep: return "Du schläfst \(a > b ? "besser" : "schlechter") als im \(last)."
        case .recovery: return "Du erholst dich \(a > b ? "besser" : "schlechter") als im \(last)."
        case .strain: return "\(a > b ? "Mehr" : "Weniger") Belastung als im \(last)."
        }
    }

    private func month(_ mo: CalMonth, scores: [String: Int], today: String) -> some View {
        let isOpen: Bool = open.contains(mo.id)
        let avg: Int? = average(mo, scores)
        return HomeCard {
            VStack(spacing: 14) {
                Button {
                    withAnimation(GlowMotion.swap) { if isOpen { open.remove(mo.id) } else { open.insert(mo.id) } }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(mo.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Spacer(minLength: 8)
                        if let avg { Text("Schnitt \(avg)\u{00A0}%").font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit() }
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                    }
                    .tapTall(12)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isOpen ? "aufgeklappt" : "zugeklappt")
                if isOpen {
                    HStack(spacing: 4) {
                        ForEach(Self.weekdays, id: \.self) { Text($0).font(.footnote).foregroundStyle(Glow.sub).frame(maxWidth: .infinity) }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                        ForEach(Array(mo.cells.enumerated()), id: \.offset) { _, d in
                            if let d { dayCell(d, value: scores[d], today: today) } else { Color.clear.frame(height: 54) }
                        }
                    }
                }
            }
        }
    }

    private func barColor(_ v: Int) -> Color {
        kind == .recovery ? GlowTone.from(recovery: v).color : ScoreTile.color(kind)
    }

    private func dayCell(_ d: String, value: Int?, today: String) -> some View {
        let future = d > today
        let isToday = d == today, isSel = d == selected
        let num = Int(d.suffix(2)) ?? 0
        return Button { pick(d) } label: {
            VStack(spacing: 4) {
                Text("\(num)")
                    .font(.subheadline.weight(isToday || isSel ? .bold : .regular))
                    .monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(isSel ? Glow.onInk : .primary)
                    .frame(width: 28, height: 28)
                    .background { if isSel { Circle().fill(Glow.ink) } }
                MeterBar(share: Double(value ?? 0) / 100, color: barColor(value ?? 0), height: 5).frame(width: 30)
                Text(value.map { "\($0)" } ?? " ").font(.caption2).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(Glow.sub)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .opacity(future ? 0.3 : 1)
        .accessibilityLabel("\(HealthDay.label(d)), \(kind.title) \(value.map { "\($0) Prozent" } ?? "keine Daten")")
        .accessibilityAddTraits(isSel ? .isSelected : [])
    }
}

// Datum mit Pfeil nach unten: öffnet den Kalender
struct DateChevron: View {
    let text: String
    var font: Font = .footnote.weight(.semibold)
    var tint: Color = Glow.sub
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(text).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.caption2.weight(.bold))
            }
            .font(font)
            .foregroundStyle(tint)
            .tapArea(12)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Öffnet den Kalender")
    }
}

// MARK: - Schlafplan: Abschalten, Schlafenszeit, Aufwachen + Erinnerungen

enum SleepPlan {
    static let wakeKey = "glowrep.sleep.wake"      // Minuten ab Mitternacht
    static let windKey = "glowrep.sleep.wind"      // Minuten vor der Schlafenszeit
    static let ids = ["glowrep.sleep.wind", "glowrep.sleep.bed"]

    // Bedarf für heute Nacht: Grundbedarf + ein Viertel des Schlafmangels der letzten 7 Nächte (max. 1 h)
    // + 15 min nach harter Belastung heute. Gleiche Regel wie der Schlafwert in GlowrepCoach.swift (CoachMath.sleep).
    struct Need { var base: Double; var debt: Double; var strain: Double; var total: Double { base + debt + strain } }

    @MainActor static func tonight() -> Need {
        let coach = GlowrepCoach.shared
        let base = coach.sleepNeed
        // die kommende Nacht gehört zu morgen früh: Schulden bis einschließlich letzter Nacht
        let debt = coach.raw.map { CoachMath.sleepDebt(raw: $0, day: CoachMath.addDays(HealthDay.today, 1), needBase: base) } ?? 0
        let strain = (coach.today?.strain.value ?? 0) >= 60 ? 15.0 : 0
        return Need(base: base, debt: min(60, debt * 0.25), strain: strain)
    }

    // Nächstes Aufwachen (morgen früh, oder heute, wenn es noch mehr als 3 h hin ist) und die Zeiten davor
    static func times(wake: Int, wind: Int, need: Double, now: Date = Date()) -> (wind: Date, bed: Date, wake: Date) {
        let cal = Calendar.current
        var w = cal.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: now) ?? now
        if w.timeIntervalSince(now) < 3 * 3600 { w = cal.date(byAdding: .day, value: 1, to: w) ?? w }
        let bed = w.addingTimeInterval(-need * 60)
        return (bed.addingTimeInterval(-Double(wind) * 60), bed, w)
    }

    // Frühere eigene Mitteilungen dieses Blatts aufräumen: Erinnert wird nur noch über NowNotes (sonst kam sie doppelt)
    static func refresh() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }
}

// „Heute Nacht“: Ins Bett, Schlaf, Aufstehen. Tipp öffnet das Blatt zum Anpassen.
struct SleepPlanCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(SleepPlan.wakeKey) private var wake = 420
    @AppStorage(SleepPlan.windKey) private var wind = 30
    @State private var editing = false

    var body: some View {
        let need = SleepPlan.tonight()
        let t = SleepPlan.times(wake: wake, wind: wind, need: need.total)
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: "Heute Nacht")
            Button { editing = true } label: {
                VStack(alignment: .leading, spacing: 0) {
                    let tall: Bool = typeSize >= .xxxLarge
                    let cols: AnyLayout = tall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    cols {
                        column("Ins Bett", CoachMath.clock(t.bed), .leading)
                        if !tall { Spacer(minLength: 0) }
                        column("Schlaf", CoachMath.hm(need.total).replacingOccurrences(of: "\u{00A0}min", with: ""), tall ? .leading : .center)
                        if !tall { Spacer(minLength: 0) }
                        column("Aufstehen", CoachMath.clock(t.wake), tall ? .leading : .trailing)
                    }
                    NightBar(wind: t.wind, bed: t.bed, wake: t.wake).padding(.top, 18)
                    Text(note(need, t.wind)).font(.subheadline).foregroundStyle(Glow.sub)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
                .modifier(TileBack())
            }
            .buttonStyle(TilePress())
            .accessibilityHint("Zeiten, Schlafbedarf und Erinnerung anpassen")
        }
        .sheet(isPresented: $editing) { SleepPlanSheet() }
    }

    private func note(_ n: SleepPlan.Need, _ wind: Date) -> String {
        // Tagschlaf: sagen, wo die Zeiten zur Schicht passen (KI-Tester 2026-12-24)
        if coach.today?.night?.byDay == true { return "Du hast tagsüber geschlafen. Stell hier ein, wann du aufstehst, dann passt die Zeit zu deiner Schicht." }
        let start: String = self.wind > 0 ? "Ab \(CoachMath.clock(wind)) abschalten. " : ""
        let more: Double = n.total - n.base
        if more < 5 { return start + "Das ist dein Grundbedarf." }
        let why: String = n.debt > 0 && n.strain > 0 ? "weil dir Schlaf fehlt und heute anstrengend war" : n.debt > 0 ? "weil dir Schlaf fehlt" : "weil heute anstrengend war"
        return start + "\(HomeDuration.short(Int(more.rounded()))) länger als sonst, \(why)."
    }

    private func column(_ label: String, _ value: String, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            ValueText(value: value)
            Text(label).font(.subheadline).foregroundStyle(Glow.sub)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

// Zeitleiste der Nacht von 20 bis 8 Uhr (bei Schicht um die Aufstehzeit): Abschalten hell, Schlaf kräftig
struct NightBar: View {
    let wind: Date
    let bed: Date
    let wake: Date

    var body: some View {
        let hour: Double = 3600
        let cal = Calendar.current
        let night: Date = cal.date(bySettingHour: 20, minute: 0, second: 0, of: wake.addingTimeInterval(-86400)) ?? wake
        // passt die Nacht nicht in 20 bis 8 Uhr, wandert die Leiste mit
        let fits: Bool = wind >= night && wake <= night.addingTimeInterval(12 * hour)
        let from: Date = fits ? night : Date(timeIntervalSince1970: (wind.timeIntervalSince1970 / hour).rounded(.down) * hour)
        let span: Double = fits ? 12 * hour : max(12 * hour, ((wake.timeIntervalSince(from) / hour).rounded(.up)) * hour)
        let color: Color = ScoreTile.color(.sleep)
        let labels: [String] = (0...3).map { i in
            let h: Int = cal.component(.hour, from: from.addingTimeInterval(span * Double(i) / 3))
            return i == 0 || i == 3 ? "\(h) Uhr" : "\(h)"
        }
        VStack(spacing: 0) {
            GeometryReader { g in
                let w: CGFloat = g.size.width
                let a: CGFloat = place(wind, from, span) * w, b: CGFloat = place(bed, from, span) * w, c: CGFloat = place(wake, from, span) * w
                ZStack(alignment: .leading) {
                    Capsule().fill(HomeTile.track)
                    Capsule().fill(color.opacity(0.35)).frame(width: max(12, c - a)).offset(x: a)
                    Capsule().fill(color).frame(width: max(12, c - b)).offset(x: b)
                }
            }
            .frame(height: 12)
            AxisLabels(list: labels)
        }
        .accessibilityHidden(true)
    }

    private func place(_ d: Date, _ from: Date, _ span: Double) -> CGFloat {
        CGFloat(min(1, max(0, d.timeIntervalSince(from) / span)))
    }
}

// Schlafzeiten anpassen: Aufstehen, Abschalten, Schlafbedarf, Erinnerung
struct SleepPlanSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(SleepPlan.wakeKey) private var wake = 420
    @AppStorage(SleepPlan.windKey) private var wind = 30
    // Derselbe Schalter wie „Schlafenszeit“ in den Erinnerungen, vorher gab es zwei, die verschieden standen (KI-Tester 2026-12-28)
    @AppStorage(NowNotes.bedKey) private var remind = true
    @EnvironmentObject private var engine: GlowrepEngine
    @State private var allowed = false
    @State private var base: Double = 480
    @State private var typing = false
    @State private var changed = false       // „Fertig“ erst, wenn es etwas zu bestätigen gibt

    private var wakeDate: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); wake = (c.hour ?? 7) * 60 + (c.minute ?? 0) })
    }

    var body: some View {
        let need = SleepPlan.tonight()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Wann stehst du auf?", meaning: "Die Zeit fürs Bett rechnet celado jeden Tag neu.")
                    HomeCard {
                        VStack(spacing: 14) {
                            SleepDial(wake: $wake, base: $base, extra: need.debt + need.strain, wind: wind) { withAnimation(GlowMotion.swap) { typing.toggle() } }
                            Text("Zieh die Sonne auf deine Aufstehzeit. Der Mond stellt ein, wie viel Schlaf du brauchst.")
                                .font(.footnote).foregroundStyle(Glow.sub).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            if typing {
                                DatePicker("Aufstehen um", selection: wakeDate, displayedComponents: .hourAndMinute)
                                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    VStack(spacing: 0) {
                        Stepper(value: $wind, in: 0...90, step: 15) {
                            LineRow(title: "Abschalten", sub: wind == 0 ? "Ohne Vorlauf" : "\(wind) min vorher, Licht dimmen, Handy weg")
                        }
                        RowLine()
                        Stepper(value: $base, in: 360...600, step: 15) {
                            LineRow(title: "Schlafbedarf \(CoachMath.hm(base))", sub: "Womit du dich ausgeschlafen fühlst, meist 7 bis 9 Stunden")
                        }
                        RowLine()
                        SwitchRow(title: "Erinnern", sub: "Vor der Schlafenszeit, wenn du abschalten willst", on: Binding(get: { allowed && remind }, set: { v in Task { await setRemind(v) } }))
                    }
                    .padding(.horizontal, 16)
                    .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                    HomeSectionTitle(text: "So viel Schlaf brauchst du heute")
                    VStack(spacing: 0) {
                        part("Grundbedarf", need.base, first: true)
                        part("Fehlender Schlaf, ein Viertel davon", need.debt)
                        part("Anstrengender Tag", need.strain)
                    }
                    .padding(.horizontal, 16)
                    .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                    Text("Den Wecker stellst du weiter in der Uhr-App oder im Schlafplan der Health-App.")
                        .font(.footnote).foregroundStyle(Glow.sub).padding(.horizontal, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Schlafzeiten").inlineBar()
            .toolbar {
                if changed { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() }.fontWeight(.semibold) } } else { SheetClose { dismiss() } }
            }
        }
        .onAppear { base = coach.sleepNeed }
        .task { allowed = await GlowrepReminders.shared.status() == "on" }
        .onChange(of: base) { _, v in if v != coach.sleepNeed { changed = true; coach.sleepNeed = v; reschedule() } }
        .onChange(of: wake) { _, _ in changed = true; reschedule() }
        .onChange(of: wind) { _, _ in changed = true; reschedule() }
        .onChange(of: remind) { _, _ in changed = true; reschedule() }
    }

    private func part(_ name: String, _ v: Double, first: Bool = false) -> some View {
        LineRow(title: name) {
            Text(first ? CoachMath.hm(v) : v >= 1 ? "+\(HomeDuration.short(Int(v.rounded())))" : "0\u{00A0}min").monospacedDigit().foregroundStyle(.primary).fixedSize()
        }
        .overlay(alignment: .top) { if !first { RowLine() } }
        .accessibilityElement(children: .combine)
    }

    private func reschedule() {
        Task { await NowNotes.schedule(engine, force: true) }
    }

    private func setRemind(_ v: Bool) async {
        if v, !allowed {
            let was: String = await GlowrepReminders.shared.status()
            if was == "denied" { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(u) }; return }
            // Nur diese Erinnerung einschalten, nicht nebenbei die fürs Training
            if was == "ask" { UserDefaults.standard.set(false, forKey: NowNotes.trainKey) }
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            allowed = await GlowrepReminders.shared.status() == "on"
        }
        remind = v
    }
}

// Runder Knopf für mehr oder weniger
struct StepButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(Glow.ink)
                .frame(width: 46, height: 46).background(HomeTile.button, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

// Ruhepuls und Pulsreserve wie bei der Belastungsrechnung
enum ZoneBars {
    static func range(_ raw: CoachRaw?, day: String) -> (Double, Double)? {
        guard let raw else { return nil }
        let base = CoachMath.baseline(raw.rhr, before: day)
        let rest = raw.rhr[day] ?? (base.isEmpty ? 0 : CoachMath.mean(base))
        guard rest > 0 else { return nil }
        return (rest, max(40, raw.hrMax - rest))
    }
}
