import SwiftUI

// Bausteine für das Live-Training (Jonas 2026-12-23, Entwurf celado/sapientaste): fertige Karte fliegt weg,
// Figur tritt in der Pause zurück, eigener Ziffernblock statt iPhone-Tastatur.

// MARK: - Kartenwechsel

private struct CardFlight: ViewModifier {
    let away: Bool
    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(away ? -7 : 0)).offset(y: away ? -760 : 0)
    }
}

extension AnyTransition {
    /// Die bisherige Karte fliegt nach oben weg, die neue rückt von hinten vor.
    static func workoutCard(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(
            insertion: .scale(scale: 0.93, anchor: .top).combined(with: .opacity),
            removal: .modifier(active: CardFlight(away: true), identity: CardFlight(away: false)))
    }
}

// Neue Übung: nach oben, sonst blieb die Seite gescrollt und die Figur war angeschnitten (KI-Tester 2026-12-24)
struct ScrollToNow: ViewModifier {
    static let top = "lw-top"
    let card: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: card) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { proxy.scrollTo(Self.top, anchor: .top) }
            }
        }
    }
}

// MARK: - Ziffernblock

struct PadTarget: Equatable {
    let key: String          // „ex:2:1“ = Übung und Satz; passt er nicht mehr, schließt der Block
    let index: Int
    let row: Int
    let title: String
    let fields: [String]     // kg, Wdh, Sek, Min, m
    let values: [String]
    let start: Int           // angetippter Wert
}

/// Was ein Tastendruck aus dem Text macht. `fresh`: der alte Wert ist noch „markiert“, die erste Ziffer ersetzt ihn.
enum PadInput {
    static let delete = "⌫"
    static func allowsComma(_ field: String) -> Bool { field == "kg" || field == "Min" }

    static func press(_ key: String, on text: String, fresh: Bool, field: String) -> String {
        if key == delete { return fresh ? "" : String(text.dropLast()) }
        let t = fresh ? "" : text
        if key == "," {
            guard allowsComma(field), !t.contains(",") else { return t }
            return t.isEmpty ? "0," : t + ","
        }
        let parts = t.split(separator: ",", omittingEmptySubsequences: false)
        if parts.count > 1 { return parts[1].count < 2 ? t + key : t }
        if t == "0" { return key }
        return t.count < 3 ? t + key : t
    }
}

struct SetPad: View {
    let target: PadTarget
    let resting: Bool                          // Pause läuft: nur übernehmen, noch keinen Satz abhaken
    let close: ([Int: String], Bool) -> Void   // geänderte Werte, Satz fertig?
    @State private var texts: [String]
    @State private var active: Int
    @State private var fresh = true
    @State private var presses = 0

    init(target: PadTarget, resting: Bool, close: @escaping ([Int: String], Bool) -> Void) {
        self.target = target
        self.resting = resting
        self.close = close
        _texts = State(initialValue: target.values)
        _active = State(initialValue: target.start)
    }

    private var isLast: Bool { active >= target.fields.count - 1 }
    private var changed: [Int: String] {
        var out: [Int: String] = [:]
        for (i, t) in texts.enumerated() where !t.isEmpty && t != target.values[i] { out[i] = t }
        return out
    }

    var body: some View {
        GeometryReader { g in
            // Kleine iPhones: Tasten schrumpfen, damit alles ohne Scrollen passt
            let h = max(40, min(60, (g.size.height - 284) / 5))
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close(changed, false) }
                    .accessibilityHidden(true)
                VStack(spacing: 12) {
                    valueCard
                    keys(h)
                    mainKey(h)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 8)
                .frame(maxWidth: 480)
                // Deckende Fläche: durch den halb durchsichtigen Grund schien der Text zwischen den Tasten durch (KI-Tester 2026-12-24).
                // Ein Tipp zwischen zwei Tasten schließt den Block nicht.
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34, style: .continuous)
                        .fill(Glow.bg)
                        .ignoresSafeArea(edges: .bottom)
                        .onTapGesture { }
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sensoryFeedback(.selection, trigger: presses)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close(changed, false) }
    }

    private var valueCard: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(target.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { close(changed, false) } label: {
                    Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary).tapArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ziffernblock schließen, Werte übernehmen")
            }
            .padding(.horizontal, 6)
            HStack(spacing: 10) {
                ForEach(target.fields.indices, id: \.self) { valueTile($0) }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func valueTile(_ i: Int) -> some View {
        let on = i == active
        let unit = LiveWorkout.unitName(target.fields[i])
        return Button { select(i) } label: {
            VStack(spacing: 0) {
                Text(texts[i].isEmpty ? "–" : texts[i])
                    .scaledFont(size: 48, weight: .bold, design: .rounded).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(unit).font(.footnote).opacity(0.75).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? Glow.onSoft : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8).padding(.horizontal, 6)
            .background(on ? Glow.soft : Color.clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(unit), \(texts[i].isEmpty ? "leer" : texts[i])")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func keys(_ h: CGFloat) -> some View {
        let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [",", "0", PadInput.delete]]
        return VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) { ForEach(row, id: \.self) { key($0, h) } }
            }
        }
    }

    private func key(_ k: String, _ h: CGFloat) -> some View {
        let off = k == "," && !PadInput.allowsComma(target.fields[active])
        return Button { press(k) } label: {
            Group {
                if k == PadInput.delete { Image(systemName: "delete.left").symbolA11y("delete.left") } else { Text(k) }
            }
            .font(.system(size: 26, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity).frame(height: h)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
        .buttonRepeatBehavior(k == PadInput.delete ? .enabled : .disabled)
        .disabled(off)
        .opacity(off ? 0.35 : 1)
        .accessibilityLabel(k == PadInput.delete ? "Löschen" : k == "," ? "Komma" : k)
    }

    private func mainKey(_ h: CGFloat) -> some View {
        Button(action: advance) {
            Group {
                if !isLast { Text("Weiter zu \(LiveWorkout.unitName(target.fields[active + 1]))") }
                else if resting { Text("Übernehmen") }
                else { Label("Satz fertig", systemImage: "checkmark") }
            }
            .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(Glow.onInk)
            .frame(maxWidth: .infinity).frame(height: h)
            .background(Glow.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
        .disabled(texts[active].isEmpty)
        .opacity(texts[active].isEmpty ? 0.4 : 1)
    }

    private func select(_ i: Int) { active = i; fresh = true; presses += 1 }

    private func press(_ k: String) {
        texts[active] = PadInput.press(k, on: texts[active], fresh: fresh, field: target.fields[active])
        fresh = false
        presses += 1
    }

    private func advance() {
        if !isLast { select(active + 1) }
        else if !resting, let empty = texts.firstIndex(where: \.isEmpty) { select(empty) }   // z. B. noch kein Gewicht
        else { close(changed, !resting) }
    }
}
