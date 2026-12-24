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

    // Grün nur im Normalbereich, Orange nur auf der ungünstigen Seite, sonst Grau
    func color(_ m: HealthMetric) -> Color {
        switch status {
        case .normal: return .green
        case .high: return m.better > 0 ? .green : .orange
        case .low: return m.better < 0 ? .green : .orange
        default: return .secondary
        }
    }

    var symbol: String {
        switch status {
        case .normal: return "checkmark.circle.fill"
        case .high: return "arrow.up.circle.fill"
        case .low: return "arrow.down.circle.fill"
        default: return "circle.dashed"
        }
    }
}

// MARK: - Trend-Kacheln

struct MetricTrends: View {
    let kind: CoachKind
    let day: String
    var latest = false      // Trends: letzter vorhandener Wert statt „Keine Daten“, wenn heute (z. B. nachts) noch nichts gemessen ist
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var open: HealthMetric?

    private struct Row: Identifiable { let metric: HealthMetric; let points: [CoachValuePoint]; var id: String { metric.rawValue } }

    var body: some View {
        let list = HealthMetric.of(kind).map { Row(metric: $0, points: CoachHistory.shared.series($0)) }.filter { !$0.points.isEmpty }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HomeSectionTitle(text: "Trends")
                ForEach(list) { row in
                    Button { open = row.metric } label: { MetricTile(metric: row.metric, points: row.points, day: latest ? MetricTile.lastDay(row.points, day) : day) }
                        .buttonStyle(.plain)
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

    // letzter Tag bis einschließlich `day`, an dem es einen Wert gibt
    static func lastDay(_ pts: [CoachValuePoint], _ day: String) -> String {
        pts.filter { $0.day <= day }.map(\.day).max() ?? day
    }

    var body: some View {
        let st = MetricStats(metric, points, day: day)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: metric.symbol).symbolA11y(metric.symbol).font(.caption.weight(.semibold)).frame(width: 16)
                Text(metric.title).font(.footnote.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if let v = st.value {
                        let f = metric.format(v)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(f.0).font(.title2.bold()).monospacedDigit()
                            if !f.1.isEmpty { Text(f.1).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                        }
                    } else {
                        Text("–").font(.title2.bold()).foregroundStyle(.secondary)
                    }
                    Label(st.text(metric), systemImage: st.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(st.color(metric))
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                Sparkline(metric: metric, points: points, day: day, band: st.band)
                    .frame(width: 128, height: 46)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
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
        let color = CoachColors.colors(metric.kind, nil).last ?? Glow.ink
        let vals = pts.map(\.v) + (band.map { [$0.lowerBound, $0.upperBound] } ?? [])
        let lo = vals.min() ?? 0, hi = vals.max() ?? 1
        let pad = max(0.0001, (hi - lo) * 0.12)
        let x0 = HealthDay.date(from).addingTimeInterval(-6 * 3600), x1 = HealthDay.date(day).addingTimeInterval(6 * 3600)
        Chart {
            if let b = band {
                RectangleMark(xStart: .value("von", x0), xEnd: .value("bis", x1),
                              yStart: .value("unten", b.lowerBound), yEnd: .value("oben", b.upperBound))
                    .foregroundStyle(Color.primary.opacity(0.07))
                    .cornerRadius(4)
            }
            ForEach(pts) { p in
                LineMark(x: .value("Tag", HealthDay.date(p.day)), y: .value(metric.title, p.v))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let last = pts.last(where: { $0.day == day }) {
                PointMark(x: .value("Tag", HealthDay.date(last.day)), y: .value(metric.title, last.v))
                    .foregroundStyle(color)
                    .symbolSize(48)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartXScale(domain: x0...x1)
        .chartYScale(domain: (lo - pad)...(hi + pad))
        // Unter 2 Werten gibt es keine Kurve: Hinweis statt leerem Band
        .opacity(pts.count >= 2 ? 1 : 0)
        .overlay {
            if pts.count < 2 {
                Text("Noch zu wenig Werte").font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityHidden(true)
    }
}

// Große Ansicht einer Kennzahl: Zeitraum wählbar, Schnitt, Spannweite, Normalbereich, Erklärung
struct MetricDetail: View {
    let metric: HealthMetric
    let day: String
    @Environment(\.dismiss) private var dismiss
    @State private var range = 30

    var body: some View {
        let all = CoachHistory.shared.series(metric)
        let from = CoachMath.addDays(day, -(range - 1))
        let pts = all.filter { $0.day >= from && $0.day <= day }
        let st = MetricStats(metric, all, day: day)
        let color = CoachColors.colors(metric.kind, nil).last ?? Glow.ink
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let v = st.value {
                            let f = metric.format(v)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(f.0).scaledFont(size: 44, weight: .bold, design: .rounded).monospacedDigit()
                                Text(f.1).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                            }
                        }
                        HStack(spacing: 8) {
                            Text(HealthDay.label(day)).foregroundStyle(.secondary)
                            Label(st.text(metric), systemImage: st.symbol).foregroundStyle(st.color(metric))
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    Picker("Zeitraum", selection: $range) {
                        Text("7 Tage").tag(7)
                        Text("30 Tage").tag(30)
                        Text("90 Tage").tag(90)
                    }
                    .pickerStyle(.segmented)
                    HomeCard {
                        if pts.count < 2 {
                            Text("Noch zu wenige Werte in diesem Zeitraum.").font(.subheadline).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 120)
                        } else {
                            Chart {
                                if let b = st.band {
                                    RectangleMark(xStart: .value("von", HealthDay.date(from).addingTimeInterval(-12 * 3600)),
                                                  xEnd: .value("bis", HealthDay.date(day).addingTimeInterval(12 * 3600)),
                                                  yStart: .value("unten", b.lowerBound), yEnd: .value("oben", b.upperBound))
                                        .foregroundStyle(Color.primary.opacity(0.07))
                                }
                                ForEach(pts) { p in
                                    LineMark(x: .value("Tag", HealthDay.date(p.day)), y: .value(metric.title, p.v))
                                        .interpolationMethod(.monotone)
                                        .foregroundStyle(color)
                                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                                    if range <= 30 {
                                        PointMark(x: .value("Tag", HealthDay.date(p.day)), y: .value(metric.title, p.v))
                                            .foregroundStyle(p.day == day ? color : color.opacity(0.45))
                                            .symbolSize(p.day == day ? 70 : 18)
                                    }
                                }
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartXAxis {
                                if range == 7 {
                                    AxisMarks(values: .stride(by: .day)) { _ in
                                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                                        AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                                    }
                                } else {
                                    AxisMarks(values: .stride(by: .day, count: range == 30 ? 7 : 21)) { _ in
                                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                                        AxisValueLabel(format: .dateTime.day().month(.defaultDigits))
                                    }
                                }
                            }
                            .frame(height: 200)
                        }
                    }
                    if pts.count >= 2 {
                        let vs = pts.map(\.v)
                        HStack(spacing: 10) {
                            stat("Schnitt", metric.format(CoachMath.mean(vs)))
                            stat("Tiefster", metric.format(vs.min() ?? 0))
                            stat("Höchster", metric.format(vs.max() ?? 0))
                        }
                    }
                    if let b = st.band {
                        HomeCard {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Dein Normalbereich").font(.headline)
                                let lo = metric.format(b.lowerBound), hi = metric.format(b.upperBound)
                                Text("\(lo.0) bis \(hi.0) \(hi.1)").font(.title3.weight(.semibold)).monospacedDigit()
                                Text("Schnitt ± Streuung deiner 30 Tage davor. Werte im grauen Band sind für dich normal.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    HomeCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Was ist das?", systemImage: "info.circle.fill").font(.headline)
                            Text(metric.about).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Aus deinen Apple-Health-Daten, direkt auf dem iPhone. Kein medizinischer Rat.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
                .padding(16)
            }
            .readableWidth()
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(metric.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    private func stat(_ label: String, _ v: (String, String)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(v.0).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Text(v.1).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Monatskalender: jeder Tag als kleiner Ring, oben die Kategorie, Monate untereinander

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

    private static let weekdays = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]

    var body: some View {
        let today = HealthDay.today
        // mindestens die letzten 3 Monate zeigen, auch wenn es noch weniger Daten gibt
        let first = min(CoachHistory.shared.firstDay, CoachMath.addDays(today, -62))
        let months = CalMonth.range(from: first, to: today)
        let scores = CoachHistory.shared.scores(kind)
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Wert", selection: $kind) {
                    ForEach(CoachKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                HStack(spacing: 0) {
                    ForEach(Self.weekdays, id: \.self) { Text($0).frame(maxWidth: .infinity) }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                            ForEach(months) { mo in
                                Section {
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 10) {
                                        ForEach(Array(mo.cells.enumerated()), id: \.offset) { _, d in
                                            if let d {
                                                dayCell(d, value: scores[d], today: today)
                                            } else {
                                                Color.clear.frame(height: 58)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .id(mo.id)
                                } header: {
                                    monthHeader(mo, scores: scores)
                                }
                            }
                        }
                        .padding(.bottom, 24)
                    }
                    .defaultScrollAnchor(.bottom)
                    .onAppear {
                        // ein älterer Tag ist gewählt: zu seinem Monat springen, sonst unten (aktueller Monat) bleiben
                        if !selected.hasPrefix(String(today.prefix(7))) { proxy.scrollTo(String(selected.prefix(7)), anchor: .center) }
                    }
                }
            }
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .navigationTitle("Verlauf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Heute") { pick(today) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .onChange(of: kind) { _, k in lastKind = k.rawValue }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func pick(_ d: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        onPick(kind, d)
        dismiss()
    }

    private func monthHeader(_ mo: CalMonth, scores: [String: Int]) -> some View {
        let vals = scores.filter { $0.key.hasPrefix(mo.id) }.map(\.value)
        return HStack(alignment: .firstTextBaseline) {
            Text(mo.title).font(.title3.bold())
            Spacer()
            if !vals.isEmpty {
                Text("Ø \(Int((Double(vals.reduce(0, +)) / Double(vals.count)).rounded())) %")
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .systemBackground))
    }

    private func dayCell(_ d: String, value: Int?, today: String) -> some View {
        let future = d > today
        let isToday = d == today, isSel = d == selected
        let num = Int(d.suffix(2)) ?? 0
        let colors = CoachColors.colors(kind, value)
        return Button { pick(d) } label: {
            // Ruhiger als die alten Ringe (Jonas 2026-12-15, Bild 6): Zahl, darunter ein kurzer Balken mit dem Wert
            VStack(spacing: 5) {
                Text("\(num)")
                    .font(.subheadline.weight(isToday || isSel ? .bold : .medium))
                    .monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(isSel ? Glow.onInk : .primary)
                    .frame(width: 32, height: 32)
                    .background { if isSel { Circle().fill(Glow.ink) } }
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                    if let v = value, v > 0 {
                        Capsule().fill(colors.last ?? Glow.ink)
                            .frame(width: max(4, 26 * CGFloat(min(100, v)) / 100))
                    }
                }
                .frame(width: 26, height: 4)
                .opacity(isToday && value == nil ? 0 : 1)
                .overlay { if isToday && value == nil { DayDot(size: 5) } }
                Text(value.map { "\($0)" } ?? " ").font(.caption2).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
        .opacity(future ? 0.3 : 1)
        .accessibilityLabel("\(HealthDay.label(d)), \(kind.title) \(value.map { "\($0) Prozent" } ?? "keine Daten")")
    }
}

// Datum mit Pfeil nach unten: öffnet den Kalender
struct DateChevron: View {
    let text: String
    var font: Font = .footnote.weight(.semibold)
    var tint: Color = .secondary
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(text).lineLimit(1)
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
    static let remindKey = "glowrep.sleep.remind"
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

    static func schedule(on: Bool, wind: Date, bed: Date) async {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ids)
        guard on else { return }
        if await c.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await c.requestAuthorization(options: [.alert, .sound])
        }
        let items: [(String, Date, String, String)] = [
            (ids[0], wind, "Zeit zum Abschalten", "Zimmer auf \(SleepTips.room), Licht dimmen, Handy weg. In \(Int(bed.timeIntervalSince(wind) / 60)) Minuten ist Schlafenszeit."),
            (ids[1], bed, "Schlafenszeit", "Jetzt ins Bett, dann bekommst du heute Nacht genug Schlaf.")
        ]
        for (id, at, title, body) in items where at > Date() {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.threadIdentifier = "glowrep.sleep"
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            try? await c.add(UNNotificationRequest(identifier: id, content: content,
                                                   trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    // Beim App-Start und nach neuen Daten neu planen (die Schlafenszeit hängt vom Bedarf ab)
    @MainActor static func refresh() {
        let d = UserDefaults.standard
        guard d.bool(forKey: remindKey) else { return }
        let wake = d.object(forKey: wakeKey) as? Int ?? 420, wind = d.object(forKey: windKey) as? Int ?? 30
        let t = times(wake: wake, wind: wind, need: tonight().total)
        Task { await schedule(on: true, wind: t.wind, bed: t.bed) }
    }
}

struct SleepPlanCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(SleepPlan.wakeKey) private var wake = 420
    @AppStorage(SleepPlan.windKey) private var wind = 30
    @AppStorage(SleepPlan.remindKey) private var remind = false
    @State private var editing = false

    private var wakeDate: Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); wake = (c.hour ?? 7) * 60 + (c.minute ?? 0) })
    }

    var body: some View {
        let need = SleepPlan.tonight()
        let t = SleepPlan.times(wake: wake, wind: wind, need: need.total)
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionTitle(text: "Schlafplan für heute Nacht")
            HomeCard {
                VStack(alignment: .leading, spacing: 14) {
                    // Große Schrift: Zeiten als Zeilen untereinander, sonst brachen Etikett und Uhrzeit (KI-Tester 2026-12-24)
                    let cols: AnyLayout = typeSize >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                    cols {
                        column("Abschalten", t.wind, symbol: "sparkles")
                        column("Schlafenszeit", t.bed, symbol: "bed.double.fill")
                        column("Aufwachen", t.wake, symbol: "alarm.fill")
                    }
                    NightBar(wind: t.wind, bed: t.bed, wake: t.wake)
                        .frame(height: 34)
                    // Tagschlaf: sagen, wo die Zeiten zur Schicht passen (KI-Tester 2026-12-24)
                    if coach.today?.night?.byDay == true {
                        Text("Du hast tagsüber geschlafen. Stell unter „Zeiten anpassen“ ein, wann du aufstehst, dann passt die Schlafenszeit zu deiner Schicht.")
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    DisclosureGroup(isExpanded: $editing) {
                        VStack(alignment: .leading, spacing: 12) {
                            DatePicker("Aufwachen um", selection: wakeDate, displayedComponents: .hourAndMinute)
                            Stepper(value: $wind, in: 0...90, step: 15) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Abschalten").font(.subheadline)
                                    Text(wind == 0 ? "ohne Vorlauf" : "\(wind) min vor dem Schlafen").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Toggle(isOn: $remind) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Erinnern").font(.subheadline)
                                    Text("Mitteilung zum Abschalten und zur Schlafenszeit").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tint(Glow.toggle)
                            Text("Die Schlafenszeit rechnet celado jeden Tag neu aus deinem Bedarf. Den Wecker selbst stellst du weiter in der Uhr-App oder im Schlafplan der Health-App.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 10)
                    } label: {
                        Text("Zeiten anpassen").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .tint(.secondary)
                }
            }
        }
        .onChange(of: wake) { _, _ in reschedule() }
        .onChange(of: wind) { _, _ in reschedule() }
        .onChange(of: remind) { _, _ in reschedule() }
    }

    private func reschedule() {
        let t = SleepPlan.times(wake: wake, wind: wind, need: SleepPlan.tonight().total)
        Task { await SleepPlan.schedule(on: remind, wind: t.wind, bed: t.bed) }
    }

    @ViewBuilder private func column(_ label: String, _ d: Date, symbol: String) -> some View {
        let time = Text(CoachMath.clock(d)).font(.title2.bold()).monospacedDigit()
            .contentTransition(.numericText())
            .animation(.snappy, value: d)
        if typeSize >= .xxxLarge {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                time.fixedSize()
            }
        } else {
            VStack(spacing: 3) {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                time
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// Zeitleiste der Nacht von 18 bis 12 Uhr: Abschalten (hell), Schlaf (Verlauf), Mond und Sonne an den Enden
struct NightBar: View {
    let wind: Date
    let bed: Date
    let wake: Date

    var body: some View {
        let cal = Calendar.current
        let start = cal.date(bySettingHour: 18, minute: 0, second: 0, of: wake.addingTimeInterval(-86400)) ?? wake
        let span = 18.0 * 3600
        func x(_ d: Date, _ w: CGFloat) -> CGFloat { w * CGFloat(min(1, max(0, d.timeIntervalSince(start) / span))) }
        let colors = CoachColors.colors(.sleep, nil)
        return GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color(uiColor: .tertiarySystemFill)).frame(height: 12).offset(y: 4)
                Capsule().fill(Color.primary.opacity(0.18))
                    .frame(width: max(6, x(bed, w) - x(wind, w)), height: 12)
                    .offset(x: x(wind, w), y: 4)
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(12, x(wake, w) - x(bed, w)), height: 12)
                    .offset(x: x(bed, w), y: 4)
                HStack {
                    Text("18 Uhr")
                    Spacer()
                    Text("0 Uhr")
                    Spacer()
                    Text("6 Uhr")
                    Spacer()
                    Text("12 Uhr")
                }
                .font(.caption2).foregroundStyle(.tertiary)
                .offset(y: 20)
            }
        }
        .accessibilityHidden(true)
    }
}

struct SleepNeedCard: View {
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var base: Double = 480
    @State private var open = false

    var body: some View {
        let n = SleepPlan.tonight()
        HomeCard {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.snappy) { open.toggle() } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Schlafbedarf heute Nacht").font(.headline)
                            Text(n.debt > 0 ? "mehr als sonst, dir fehlt Schlaf" : n.strain > 0 ? "mehr als sonst, heute war anstrengend" : "dein Grundbedarf").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(CoachMath.hm(n.total)).font(.title3.bold()).monospacedDigit()
                        Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open {
                    VStack(spacing: 10) {
                        Divider().padding(.top, 12)
                        row("Grundbedarf", "+\(CoachMath.hm(n.base))")
                        row("Schlafmangel mit letzter Nacht (ein Viertel)", n.debt > 0 ? "+\(CoachMath.hm(n.debt))" : "0 min")
                        row("Harte Belastung heute", n.strain > 0 ? "+\(CoachMath.hm(n.strain))" : "0 min")
                        Divider()
                        Stepper(value: $base, in: 360...600, step: 15) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Grundbedarf \(CoachMath.hm(base))").font(.subheadline.weight(.semibold)).monospacedDigit()
                                Text("Die meisten Erwachsenen brauchen 7–9 Stunden. Stell ein, womit du dich ausgeschlafen fühlst.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .onChange(of: base) { _, v in coach.sleepNeed = v }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .onAppear { base = coach.sleepNeed }
    }

    private func row(_ l: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(l).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(v).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }
}

// MARK: - Belastung: Pulszonen als Balken mit Pulsbereich, Trainings des Tages

struct ZoneBars: View {
    let t: CoachToday
    let day: String
    @ObservedObject private var coach = GlowrepCoach.shared

    var body: some View {
        let z = t.zones
        let zones: [(String, Int, Double, Double)] = [
            ("Locker", z.easy, 0.2, 0.5), ("Mittel", z.mid, 0.5, 0.7), ("Hart", z.hard, 0.7, 1.0)
        ]
        let maxMin = max(1, zones.map(\.1).max() ?? 1)
        let colors = CoachColors.colors(.strain, nil)
        let bpm = Self.range(coach.raw, day: day)
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionTitle(text: "Pulszonen")
            HomeCard {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(zones.enumerated()), id: \.offset) { i, zn in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(zn.0).font(.subheadline.weight(.semibold))
                                if let b = bpm {
                                    Text("\(Int((b.0 + b.1 * zn.2).rounded()))–\(Int((b.0 + b.1 * zn.3).rounded())) S/min")
                                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Spacer()
                                Text("\(zn.1) min").font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                                    Capsule().fill(colors[min(i, colors.count - 1)].opacity(0.55 + 0.2 * Double(i)))
                                        .frame(width: zn.1 == 0 ? 0 : max(8, geo.size.width * CGFloat(zn.1) / CGFloat(maxMin)))
                                }
                            }
                            .frame(height: 8)
                        }
                    }
                    // Alltag (Schritte) und, falls vorhanden, der Ausgleich fürs Krafttraining
                    ForEach(t.strain.factors.filter { $0.name.hasPrefix("Alltag") || $0.name.hasPrefix("Kraft") }) { f in
                        Divider()
                        VStack(alignment: .leading, spacing: 2) {
                            Label(f.name.hasPrefix("Alltag") ? "Alltag" : "Krafttraining", systemImage: f.name.hasPrefix("Alltag") ? "figure.walk" : "dumbbell.fill")
                                .font(.subheadline.weight(.semibold))
                            Text(f.detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    // Ruhepuls und Pulsreserve wie bei der Belastungsrechnung
    static func range(_ raw: CoachRaw?, day: String) -> (Double, Double)? {
        guard let raw else { return nil }
        let base = CoachMath.baseline(raw.rhr, before: day)
        let rest = raw.rhr[day] ?? (base.isEmpty ? 0 : CoachMath.mean(base))
        guard rest > 0 else { return nil }
        return (rest, max(40, raw.hrMax - rest))
    }
}

struct WorkoutsCard: View {
    let workouts: [CoachWorkout]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionTitle(text: "Trainings")
            HomeCard {
                VStack(spacing: 0) {
                    ForEach(Array(workouts.enumerated()), id: \.element.id) { i, w in
                        if i > 0 { Divider().padding(.vertical, 9) }
                        HStack(spacing: 12) {
                            Image(systemName: w.symbol).symbolA11y(w.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(w.name).font(.subheadline.weight(.semibold))
                                Text("\(CoachMath.clock(w.start))–\(CoachMath.clock(w.end))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            Text(CoachMath.hm(w.end.timeIntervalSince(w.start) / 60)).font(.subheadline).monospacedDigit()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Detailseite eines Werts

struct ScoreDetail: View {
    @State private var kind: CoachKind
    @State private var day: String
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var calendar = false
    @State private var scrolled = false
    @State private var editNight = false

    init(kind: CoachKind, day: String? = nil) {
        _kind = State(initialValue: kind)
        _day = State(initialValue: day ?? HealthDay.today)
    }

    var body: some View {
        let t = CoachHistory.shared.day(day)
        let isToday = day == HealthDay.today
        let s: CoachScore? = t.map { kind == .sleep ? $0.sleep : kind == .recovery ? $0.recovery : $0.strain }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Eigener Kopf statt großem Navigationstitel: der große Titel rutschte beim
                // halben Zurückwischen in den Ring (Jonas 2026-12-04, Bild 11)
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.title).font(.largeTitle.bold())
                    DateChevron(text: HealthDay.label(day), font: .subheadline.weight(.semibold)) { calendar = true }
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .named("scoreDetail")).maxY < 0 } action: { scrolled = $0 }

                VStack(spacing: 6) {
                    Ring3D(value: s?.value, colors: CoachColors.colors(kind, s?.value), size: 190, line: 18,
                           unit: kind == .strain ? "%" : "", band: kind == .strain ? t?.strainTarget : nil)
                    if kind != .strain, s?.estimated == true {
                        // Von Hand geschätzt (Uhr nachts nicht getragen): Hinweis + Ändern, solange es um heute geht
                        HStack(spacing: 10) {
                            Label("Von dir geschätzt · ohne Uhr", systemImage: "moon")
                                .font(.footnote.weight(.semibold)).foregroundStyle(Glow.onSoft)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Glow.soft, in: Capsule())
                                .fixedSize()
                            if CoachManual.get(day) != nil {
                                Button { editNight = true } label: {
                                    Text("Ändern").font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink)
                                        .fixedSize()
                                        .frame(minHeight: 44).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else if kind != .strain, CoachManual.missing(base: coach.base ?? CoachRaw(), day: day, skippedToo: true, anyone: true) {
                        Button { editNight = true } label: {
                            Label("Nacht nachtragen", systemImage: "moon")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.onSoft)
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(Glow.soft, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else if kind == .recovery, s?.provisional == true {
                        Label("Vorläufig · ohne HRV der Nacht", systemImage: "clock.badge.questionmark")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    if kind == .strain, let tg = t?.strainTarget {
                        Text("Zielbereich \(tg.lowerBound)–\(tg.upperBound) %").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)

                if let s = s, !s.summary.isEmpty {
                    HomeCard { Text(s.summary).font(.body).fixedSize(horizontal: false, vertical: true) }
                }
                if kind == .sleep, let n = t?.night { SleepStages(night: n) }
                if kind == .sleep, isToday {
                    SleepPlanCard()
                    SleepNeedCard()
                }
                if kind == .strain, let t = t, t.strain.value != nil {
                    ZoneBars(t: t, day: day)
                    if isToday, !t.workouts.isEmpty { WorkoutsCard(workouts: t.workouts) }
                }
                if kind != .strain, let s = s, !s.factors.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "So setzt sich der Wert zusammen")
                        HomeCard {
                            VStack(spacing: 0) {
                                ForEach(Array(s.factors.enumerated()), id: \.element.id) { i, f in
                                    if i > 0 { Divider().padding(.vertical, 9) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(f.name).font(.subheadline)
                                            Text(f.detail).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: f.effect > 0 ? "plus.circle.fill" : f.effect < 0 ? "minus.circle.fill" : "equal.circle.fill").symbolA11y(f.effect > 0 ? "plus.circle.fill" : f.effect < 0 ? "minus.circle.fill" : "equal.circle.fill")
                                            .foregroundStyle(f.effect > 0 ? Color.green : f.effect < 0 ? Color.red : Color.secondary)
                                            .font(.title3)
                                    }
                                }
                            }
                        }
                    }
                }
                if isToday { FactRows(topics: kind == .sleep ? [.sleep] : kind == .recovery ? [.recovery] : [.endurance, .daily]) }
                MetricTrends(kind: kind, day: day)
                Text(Self.method(kind)).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .coordinateSpace(name: "scoreDetail")
        .readableWidth()
        .background(Glow.bg.ignoresSafeArea())
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(kind.title).font(.headline).opacity(scrolled ? 1 : 0).animation(.easeOut(duration: 0.15), value: scrolled)
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $editNight) { NightAskSheet(day: day) }
        .sheet(isPresented: $calendar) {
            HealthCalendar(kind: kind, selected: day) { k, d in
                withAnimation(.snappy) { kind = k; day = d }
            }
        }
    }

    static func weekday(_ day: String) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00") else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EE"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    static func method(_ kind: CoachKind) -> String {
        switch kind {
        case .recovery: return "So rechnet celado: Jeder Baustein wird mit deinem eigenen Normalbereich verglichen. HRV der letzten Nacht 35 % (gegen 60 Tage), HRV-Trend der letzten 7 Nächte 15 %, Ruhepuls 20 %, Schlaf 20 %, Belastung der letzten 7 Tage im Verhältnis zu 4 Wochen 10 %. Erhöhte Atemfrequenz, Hauttemperatur oder ein deutlich höherer Ruhepuls ziehen ab (frühe Infekt-Zeichen). Ein normaler Tag liegt bei etwa 58. Über den Tag zieht deine Belastung etwas ab. Grundlagen: Plews et al. 2012/2013 (HRV-Trend), Buchheit 2014 (Ruhepuls), Williams et al. 2017 (Lastverhältnis), Mishra et al. 2020 (Infekt-Zeichen)."
        case .sleep: return "So rechnet celado: Dauer im Verhältnis zu deinem Bedarf 40 Punkte, Schlafmangel der letzten 7 Nächte 10, Effizienz 15 (ab 85 % voll), Wachzeit und Aufwachen 10 (bis 20 min voll), Tief- und REM-Anteil 10 (Tiefschlaf-Norm nach Alter), Regelmäßigkeit der Schlafzeiten 15. Grundlagen: AASM-Empfehlung 2015, National Sleep Foundation 2017 (Ohayon et al.), Van Dongen et al. 2003 (Schlafmangel), Windred et al. 2024 (Regelmäßigkeit)."
        case .strain: return "So rechnet celado: Jede Minute mit erhöhtem Puls zählt, gewichtet nach Höhe in deiner Pulsreserve (Trainingsimpuls nach Banister). Beim Krafttraining unterschätzt der Puls die Belastung, deshalb zählt eine Krafteinheit mindestens wie 60 % Pulsreserve über die ganze Dauer. Dazu kommen Schritte ohne erhöhten Puls (1.000 Schritte ≈ 1 %). Das Ziel richtet sich nach deiner Erholung und deinem typischen Trainingstag der letzten 4 Wochen und sinkt, wenn die letzten 7 Tage deutlich über deinem 4-Wochen-Schnitt lagen."
        }
    }
}
