import SwiftUI

// MARK: - Zeitraum im Kalender wählen (Jonas 2026-12-25, Entwurf E9)
// Erster Tipp: Anfang, zweiter Tipp: Ende. Höchstens 28 Tage, nichts in der Vergangenheit.

struct RangeCalendar: View {
    @Binding var from: Date
    @Binding var to: Date
    var changed: () -> Void = {}
    @State private var half = false          // Anfang gewählt, das Ende fehlt noch
    @State private var page = 0              // je Seite fünf Wochen
    @State private var ready = false
    static let longest = 28

    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "de_DE"); c.firstWeekday = 2; return c }
    private var today: Date { cal.startOfDay(for: Date()) }
    private var first: Date {
        let monday: Date = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        return cal.date(byAdding: .day, value: page * 35, to: monday) ?? monday
    }
    private var a: Date { cal.startOfDay(for: from) }
    private var b: Date { cal.startOfDay(for: to) }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                arrow("chevron.left", "Frühere Wochen", page > 0) { page -= 1 }
                arrow("chevron.right", "Spätere Wochen", page < 10) { page += 1 }
            }
            HStack(spacing: 0) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { d in
                    Text(d).font(.caption).foregroundStyle(Glow.sub).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ForEach(0..<5, id: \.self) { w in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { d in cell(cal.date(byAdding: .day, value: w * 7 + d, to: first) ?? first, column: d) }
                }
            }
            Text(half ? "Tippe jetzt auf den letzten Tag." : "Tippe auf den ersten und dann auf den letzten Tag.")
                .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .modifier(TileBack())
        .sensoryFeedback(.selection, trigger: "\(from)\(to)")
        .onAppear {
            guard !ready else { return }
            ready = true
            let n: Int = cal.dateComponents([.day], from: first, to: a).day ?? 0
            page = max(0, n / 35)
        }
    }

    private var title: String {
        let end: Date = cal.date(byAdding: .day, value: 34, to: first) ?? first
        let x: String = Self.month.string(from: first), y: String = Self.month.string(from: end)
        return x == y ? x : "\(x) und \(y)"
    }
    private static let month: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "LLLL"; return f }()
    private static let long: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEE, d. MMMM"; return f }()

    private func arrow(_ s: String, _ label: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(GlowMotion.swap) { go() } } label: {
            Image(systemName: s).font(.body.weight(.semibold)).foregroundStyle(on ? Glow.ink : Color(uiColor: .tertiaryLabel)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!on).accessibilityLabel(label)
    }

    private func cell(_ d: Date, column: Int) -> some View {
        let past: Bool = d < today
        let inside: Bool = d >= a && d <= b
        let l: CGFloat = d == a || column == 0 ? 20 : 0, r: CGFloat = d == b || column == 6 ? 20 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: l, bottomLeadingRadius: l, bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
        return Button { tap(d) } label: {
            Text("\(cal.component(.day, from: d))").font(.body.weight(inside || d == today ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(inside ? Glow.onInk : past ? Color(uiColor: .tertiaryLabel) : Color.primary)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background { if inside { shape.fill(Glow.ink) } }
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(past)
        .accessibilityLabel(Self.long.string(from: d))
        .accessibilityValue(d == a ? "erster Tag" : d == b ? "letzter Tag" : inside ? "im Zeitraum" : "")
        .accessibilityAddTraits(inside ? .isSelected : [])
    }

    private func tap(_ d: Date) {
        let noon: Date = cal.date(byAdding: .hour, value: 12, to: d) ?? d
        if half, d >= a {
            let last: Date = cal.date(byAdding: .day, value: Self.longest - 1, to: a) ?? d
            to = min(noon, cal.date(byAdding: .hour, value: 12, to: last) ?? noon)
            half = false
        } else {
            from = noon
            to = noon
            half = true
        }
        changed()
    }
}
