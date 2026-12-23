import SwiftUI

// Trends: bewegtes Gewicht der letzten vier Wochen als Stapel aus Hantelscheiben (Jonas 2026-12-23, Entwurf celado/sapientaste).
// Zugeklappt nur ein Satz, ein Tipp klappt die Stapel an Ort und Stelle auf.

struct VolumeWeek: Identifiable, Equatable {
    let id: String      // Montag der Woche, „2026-12-21“
    let kg: Double
}

enum VolumeText {
    /// „8,5 Tonnen“, „1 Tonne“, „850 kg“
    static func amount(_ kg: Double) -> String {
        if kg.rounded() < 1000 { return "\(Int(kg.rounded())) kg" }
        let t = tons(kg)
        return t == "1" ? "1 Tonne" : "\(t) Tonnen"
    }
    static func short(_ kg: Double) -> String {
        kg.rounded() < 1000 ? "\(Int(kg.rounded())) kg" : "\(tons(kg)) t"
    }
    private static func tons(_ kg: Double) -> String {
        let s = String(format: "%.1f", kg / 1000)
        return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s).replacingOccurrences(of: ".", with: ",")
    }
    /// Gewicht einer Scheibe: so groß, dass der höchste Stapel in die Karte passt
    static func plate(_ top: Double) -> Double {
        let sizes: [Double] = [50, 100, 250, 500, 1000, 2500, 5000]
        return sizes.first { top / $0 <= 18 } ?? (top / 18).rounded(.up)
    }
    /// Vergleich mit der Vorwoche bis zum selben Wochentag: sonst stünde montags immer „weniger“
    static func compare(now: Double, before: Double, last: Double) -> String {
        if now <= 0 { return last > 0 ? "Letzte Woche waren es \(amount(last))" : "Die letzten vier Wochen ansehen" }
        if before <= 0 { return last > 0 ? "Letzte Woche insgesamt \(amount(last))" : "Die letzten vier Wochen ansehen" }
        let d = now - before
        if abs(d) < max(50, before * 0.02) { return "So viel wie letzte Woche um diese Zeit" }
        return "\(amount(abs(d))) \(d > 0 ? "mehr" : "weniger") als letzte Woche um diese Zeit"
    }
}

struct VolumeCard: View {
    let weeks: [VolumeWeek]     // vier Wochen, die letzte ist die laufende
    let before: Double          // Vorwoche bis zum selben Wochentag
    @State private var open = false
    @State private var stacked = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var now: Double { weeks.last?.kg ?? 0 }
    private var last: Double { weeks.count > 1 ? weeks[weeks.count - 2].kg : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Bewegtes Gewicht").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text(now > 0 ? "\(VolumeText.amount(now)) diese Woche" : "Diese Woche noch kein Gewicht bewegt")
                        .scaledFont(size: 22, weight: .bold).tracking(-0.3)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                    HStack(spacing: 10) {
                        Text(VolumeText.compare(now: now, before: before, last: last))
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.footnote.weight(.bold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                    .foregroundStyle(Glow.onSoft)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .background(Glow.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.top, 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? "ausgeklappt" : "eingeklappt")
            .sensoryFeedback(.selection, trigger: open)
            if open { stacks.padding(.top, 18).transition(.opacity) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .clipped()
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .snappy) { open.toggle() }
        stacked = reduceMotion && open
        guard open, !reduceMotion else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            stacked = open
        }
    }

    private var stacks: some View {
        let unit = VolumeText.plate(weeks.map(\.kg).max() ?? 0)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(weeks.enumerated()), id: \.element.id) { i, w in
                    stack(w, i, unit)
                }
            }
            Text("Eine Scheibe steht für \(VolumeText.amount(unit)).")
                .font(.footnote).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stack(_ w: VolumeWeek, _ i: Int, _ unit: Double) -> some View {
        let isNow = i == weeks.count - 1
        let n = w.kg > 0 ? max(1, Int((w.kg / unit).rounded())) : 0
        let date = isNow ? "Diese Woche" : TrendFmt.date(w.id, "d.M.")
        return VStack(spacing: 8) {
            Text(w.kg > 0 ? VolumeText.short(w.kg) : "–").font(.subheadline.weight(.semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            VStack(spacing: 2) {
                ForEach(0..<n, id: \.self) { k in
                    let fromBottom = n - 1 - k
                    // Scheiben unterschiedlich groß, wie auf einem echten Stapel
                    plate(isNow, width: [60, 54, 60, 48, 60][fromBottom % 5])
                        .offset(y: stacked ? 0 : -22)
                        .opacity(stacked ? 1 : 0)
                        .animation(stacked && !reduceMotion ? .spring(duration: 0.35, bounce: 0.3).delay(Double(i) * 0.07 + Double(fromBottom) * 0.022) : nil, value: stacked)
                }
            }
            Text(date).font(.caption).foregroundStyle(isNow ? .primary : .secondary)
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(isNow ? "Diese Woche" : "Woche ab \(TrendFmt.date(w.id, "d. MMMM"))"): \(VolumeText.amount(w.kg))")
    }

    private func plate(_ isNow: Bool, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(isNow ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(Color.secondary.opacity(0.4)))
            .frame(maxWidth: width).frame(height: 8)
    }
}
