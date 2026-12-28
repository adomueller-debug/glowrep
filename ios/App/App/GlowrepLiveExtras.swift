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
    /// Übung fertig: Die Karte fliegt nach oben weg, die neue rückt von hinten vor. Sonst (`fly` aus) blendet sie nur um.
    static func workoutCard(reduceMotion: Bool, fly: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let into: AnyTransition = .scale(scale: 0.96, anchor: .top).combined(with: .opacity)
        let out: AnyTransition = fly ? .modifier(active: CardFlight(away: true), identity: CardFlight(away: false)) : .opacity
        return .asymmetric(insertion: into, removal: out)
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
                withAnimation(reduceMotion ? nil : GlowMotion.card) { proxy.scrollTo(Self.top, anchor: .top) }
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
    var last: [String] = []  // derselbe Satz beim letzten Mal
    var inc: Double? = nil   // Gewichtsschritt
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
            let h = max(40, min(60, (g.size.height - 330) / 5))
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { close(changed, false) }
                    .accessibilityHidden(true)
                VStack(spacing: 12) {
                    valueCard
                    chips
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
                Text(target.title).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { close(changed, false) } label: {
                    Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.subheadline.weight(.bold))
                        .foregroundStyle(Glow.sub).tapArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ziffernblock schließen, Werte übernehmen")
            }
            .padding(.horizontal, 6)
            HStack(spacing: 10) {
                ForEach(target.fields.indices, id: \.self) { valueTile($0) }
            }
        }
    }

    // Schnellwahl: Wert vom letzten Mal, beim Gewicht ein Schritt mehr
    @ViewBuilder private var chips: some View {
        let field: String = target.fields[active]
        let before: String = target.last.indices.contains(active) ? target.last[active] : ""
        HStack(spacing: 8) {
            if !before.isEmpty { chip("Letztes Mal \(before)") { set(before) } }
            if field == "kg", let inc = target.inc {
                chip("+\u{00A0}\(ProfileEditor.fmt(inc))") {
                    let now: Double = Double(texts[active].replacingOccurrences(of: ",", with: ".")) ?? 0
                    set(ProfileEditor.fmt(now + inc))
                }
                .accessibilityLabel("\(ProfileEditor.fmt(inc)) Kilogramm mehr")
            }
            Spacer(minLength: 0)
        }
        .frame(height: 44)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)       // „Letztes Mal 82,5“ und „+ 2,5“ bleiben nebeneinander lesbar
    }

    private func chip(_ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.subheadline).monospacedDigit().foregroundStyle(.primary).fixedSize()
                .padding(.horizontal, 16).frame(height: 44)
                .background(HomeTile.card, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TilePress())
    }

    private func set(_ v: String) { texts[active] = v; fresh = true; presses += 1 }

    private func valueTile(_ i: Int) -> some View {
        let on = i == active
        let unit = LiveWorkout.unitName(target.fields[i])
        return Button { select(i) } label: {
            VStack(spacing: 0) {
                Text(texts[i].isEmpty ? "–" : texts[i])
                    .scaledFont(size: 40, weight: .semibold).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(unit).font(.footnote).opacity(0.75).lineLimit(1).minimumScaleFactor(0.5).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12).padding(.horizontal, 6)
            .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            .overlay { if on { RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous).strokeBorder(Glow.ink, lineWidth: 2) } }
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
            .scaledFont(size: 24, weight: .medium)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity).frame(height: h)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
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
            .font(.headline).lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)       // „Weiter zu Wiederholungen“ in einer Zeile
            .padding(.horizontal, 14)
            .foregroundStyle(Glow.onInk)
            .frame(maxWidth: .infinity).frame(height: h)
            .background(Glow.ink, in: Capsule())
            .contentShape(Capsule())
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

// MARK: - Pause

// Bogen aus feinen Strichen: läuft mit der Pause leer, in der Mitte die Restzeit
struct RestDial: View {
    let node: UINode
    var width: CGFloat = 300
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let end: Double = (node.num("end") ?? 0) / 1000
        let total: Double = max(1, node.num("total") ?? 1)
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left: Double = max(0, end - ctx.date.timeIntervalSince1970)
            VStack(spacing: 0) {
                if size.isAccessibilitySize {
                    // Sehr große Schrift passt nicht in den Bogen: Zeit, Text und Balken untereinander
                    VStack(spacing: 8) {
                        RestLeft(node: node).scaledFont(size: 40, weight: .semibold).fixedSize()
                        Text("noch von \(Self.clock(total))").font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit()
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        MeterBar(share: left / total)
                    }
                } else {
                Ticks(share: left / total)
                    .aspectRatio(1.9, contentMode: .fit)
                    // Mindesthöhe: sonst drückt die Seite den Bogen zusammen und die Zahl liegt auf den Strichen
                    .frame(maxWidth: width, minHeight: 96)
                    .overlay {
                        // Auf dem iPhone SE ist der Bogen flacher: Die Zahl wächst mit ihm, sonst ragt sie über die Striche
                        GeometryReader { g in
                            VStack(spacing: 0) {
                                RestLeft(node: node).scaledFont(size: min(56, max(24, g.size.height * 0.36)), weight: .semibold).fixedSize()
                                Text("noch von \(Self.clock(total))").font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit()
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .sensoryFeedback(trigger: left <= 0) { _, over in over ? .impact(weight: .heavy, intensity: 1) : nil }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pause")
    }

    static func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private struct Ticks: View {
        let share: Double
        var body: some View {
            Canvas { c, size in
                let n = 46
                let r: CGFloat = min(size.width / 2, size.height) - 2
                let mid = CGPoint(x: size.width / 2, y: size.height - 2)
                for i in 0..<n {
                    let at: Double = Double(i) / Double(n - 1)
                    let a: Double = Double.pi * (1 + at)
                    let dx: CGFloat = CGFloat(cos(a)), dy: CGFloat = CGFloat(sin(a))
                    var line = Path()
                    line.move(to: CGPoint(x: mid.x + dx * (r - 13), y: mid.y + dy * (r - 13)))
                    line.addLine(to: CGPoint(x: mid.x + dx * r, y: mid.y + dy * r))
                    c.stroke(line, with: .color(at < share ? Glow.ink : HomeTile.track), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                }
            }
            .accessibilityHidden(true)
        }
    }
}

struct SoftPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.body.weight(.semibold)).foregroundStyle(Glow.ink)
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(HomeTile.knob, in: Capsule())
            .contentShape(Capsule())
    }
}

// „Wie schwer war der Satz?“ merkt die Wiederholungen in Reserve
struct SetEffort: View {
    let last: LWLast
    let pick: (Int) -> Void
    @State private var value = -1
    @Environment(\.dynamicTypeSize) private var size
    private static let steps: [(Int, String)] = [(4, "Leicht"), (2, "Passend"), (1, "Schwer"), (0, "Am Limit")]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Wie schwer war der Satz?").font(.body.weight(.semibold))
            if size.isAccessibilitySize {
                FlowLayout(spacing: 8) {
                    ForEach(Self.steps, id: \.0) { s in ChoicePill(title: s.1, on: value == s.0) { value = s.0; pick(s.0) } }
                }
            } else {
                Picker("Wie schwer war der Satz?", selection: Binding(get: { value }, set: { v in value = v; pick(v) })) {
                    ForEach(Self.steps, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
            }
        }
        .modifier(TileBack())
        .onAppear { value = last.rir.map { $0 == 3 ? 2 : min(4, $0) } ?? -1 }
        .sensoryFeedback(.selection, trigger: value)
    }
}

// Aufwärmen und Reha: Restzeit der Übung, läuft ab dem Moment, in dem sie dran ist
struct PrepClock: View {
    let start: Date
    let total: Double
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let gone: Double = max(0, ctx.date.timeIntervalSince(start))
            let left: Double = max(0, total - gone)
            VStack(alignment: .leading, spacing: 12) {
                if left > 0 { ValueText(value: RestDial.clock(left.rounded(.up)), unit: "übrig", size: 32) }
                else { Text("Zeit geschafft").scaledFont(size: 26, weight: .semibold) }
                MeterBar(share: min(1, gone / max(1, total)))
            }
            .modifier(TileBack())
        }
        .accessibilityElement(children: .combine)
    }
}
