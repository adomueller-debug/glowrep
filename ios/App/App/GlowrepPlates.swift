import SwiftUI

// Hantelscheiben: was auf jede Seite der Stange kommt (Entwurf D7, Jonas 2026-12-25)
enum Plates {
    static let sizes: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]

    // Bis zwei Stellen: eine 1,25er Scheibe darf nicht als 1,3 dastehen
    static func num(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "de_DE"))) }
    static func kg(_ v: Double) -> String { num(v) + "\u{00A0}kg" }

    // Schwerste Scheibe zuerst. rest = was sich mit üblichen Scheiben nicht stecken lässt (je Seite)
    static func perSide(_ total: Double, bar: Double, sizes own: [Double] = sizes) -> (list: [Double], rest: Double) {
        var left: Double = max(0, (total - bar) / 2)
        var out: [Double] = []
        for p in own.sorted(by: >) {
            while left >= p - 0.001 { out.append(p); left -= p }
        }
        return (out, left < 0.01 ? 0 : left)
    }
}

// Welche Scheiben es im Studio gibt (bleibt auf dem iPhone)
@MainActor
final class PlateStore: ObservableObject {
    static let shared = PlateStore()
    private static let key = "glowrep.plates"
    @Published private(set) var have: [Double]
    init() {
        let l: [Double] = UserDefaults.standard.array(forKey: Self.key) as? [Double] ?? []
        have = l.isEmpty ? Plates.sizes : l
    }
    func set(_ p: Double, _ on: Bool) {
        let l: [Double] = Plates.sizes.filter { $0 == p ? on : have.contains($0) }
        guard !l.isEmpty else { return }          // ohne Scheiben lässt sich nichts rechnen
        have = l
        UserDefaults.standard.set(l, forKey: Self.key)
    }
    var text: String {
        guard let lo = have.min(), let hi = have.max() else { return "" }
        if have.count == Plates.sizes.count || have.count > 3 { return "Von \(Plates.kg(lo)) bis \(Plates.kg(hi)), \(have.count) Größen" }
        return have.map(Plates.kg).joined(separator: ", ")
    }
}

struct PlateSettings: View {
    @ObservedObject private var store = PlateStore.shared
    var body: some View {
        SettingsPage {
            PageSay(fact: "Welche Scheiben gibt es?", meaning: "celado rechnet nur mit denen, die an sind.")
            RowCard(data: Plates.sizes, id: \.self) { p in
                SwitchRow(title: Plates.kg(p), on: Binding(get: { store.have.contains(p) }, set: { store.set(p, $0) }))
                    .disabled(store.have == [p])
            }
        }
    }
}

struct PlateTarget: Identifiable {
    let kg: Double
    let bar: Double
    var id: String { "\(kg)|\(bar)" }
}

struct PlateSheet: View {
    let start: PlateTarget
    @State private var kg: Double
    @State private var bar: Double
    @ObservedObject private var store = PlateStore.shared
    @Environment(\.dismiss) private var dismiss

    init(start: PlateTarget) {
        self.start = start
        _bar = State(initialValue: start.bar)
        _kg = State(initialValue: max(start.kg, start.bar))
    }

    private var plan: (list: [Double], rest: Double) { Plates.perSide(kg, bar: bar, sizes: store.have) }

    // Gleiche Scheiben zusammengefasst: „2 mal 20 kg“
    private var groups: [(kg: Double, n: Int)] {
        var out: [(kg: Double, n: Int)] = []
        for p in plan.list {
            if let l = out.last, l.kg == p { out[out.count - 1].n += 1 } else { out.append((kg: p, n: 1)) }
        }
        return out
    }

    private func num(_ v: Double) -> String { Plates.num(v) }
    private func text(_ v: Double) -> String { Plates.kg(v) }

    private var fact: String { plan.list.isEmpty ? "Nur die Stange." : "Je Seite \(text((kg - bar) / 2))." }
    private var meaning: String { plan.list.isEmpty ? "Sie wiegt \(text(bar))." : "Mit der Stange sind das \(text(kg))." }
    private var words: String {
        groups.map { $0.n == 1 ? text($0.kg) : "\($0.n)\u{00A0}mal \(text($0.kg))" }.joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: fact, meaning: meaning)
                    VStack(alignment: .leading, spacing: 14) {
                        PlateBar(list: plan.list).frame(height: 134)
                        Text(plan.list.isEmpty ? "Keine Scheiben" : words).font(.subheadline).foregroundStyle(Glow.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .modifier(TileBack())
                    .accessibilityElement(children: .combine)
                    StepTile(value: num(kg), unit: "kg gesamt", step: { d in kg = min(500, max(bar, kg + Double(d) * max(0.5, (store.have.min() ?? 1.25) * 2))) }, hint: "Zurück zum Gewicht aus dem Training", edit: { kg = max(start.kg, bar) })
                    Picker("Gewicht der Stange", selection: $bar) {
                        Text("Stange 20\u{00A0}kg").tag(20.0)
                        Text("15\u{00A0}kg").tag(15.0)
                        Text("10\u{00A0}kg").tag(10.0)
                    }
                    .modifier(SegmentStyle())
                    .onChange(of: bar) { _, b in kg = max(kg, b) }
                    if plan.rest > 0 { SmallPrint("Mit diesen Scheiben bleiben je Seite \(text(plan.rest)) übrig.") }
                    LineCard {
                        PageRow(title: "Scheiben in deinem Studio", sub: store.text, symbol: "mappin.and.ellipse") { PlateSettings() }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .readableWidth()
                .animation(GlowMotion.swap, value: kg)
            }
            .background(Glow.bg.ignoresSafeArea())
            .inlineBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .presentationDetents([.large])
    }
}

// Eine Seite der Stange, Scheiben nach Größe
private struct PlateBar: View {
    let list: [Double]
    private static func size(_ p: Double) -> CGSize {
        switch p {
        case 25: return CGSize(width: 24, height: 132)
        case 20: return CGSize(width: 22, height: 132)
        case 15: return CGSize(width: 19, height: 118)
        case 10: return CGSize(width: 17, height: 102)
        case 5: return CGSize(width: 13, height: 78)
        case 2.5: return CGSize(width: 12, height: 60)
        default: return CGSize(width: 10, height: 46)
        }
    }
    private static func tint(_ p: Double) -> Double { p >= 20 ? 1 : p >= 15 ? 0.88 : p >= 10 ? 0.76 : p >= 5 ? 0.62 : 0.5 }

    var body: some View {
        GeometryReader { g in
            // Viele Scheiben: enger zusammenrücken, nie über die Stange hinaus
            let need: CGFloat = list.reduce(0) { $0 + Self.size($1).width + 4 }
            let room: CGFloat = max(60, g.size.width - 84)
            let k: CGFloat = need > room ? room / need : 1
            ZStack(alignment: .leading) {
                Capsule().fill(Color(uiColor: .systemGray3)).frame(height: 9)
                HStack(spacing: 4 * k) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(uiColor: .systemGray)).frame(width: 10, height: 40)
                    ForEach(Array(list.enumerated()), id: \.offset) { _, p in
                        let s: CGSize = Self.size(p)
                        ZStack {
                            RoundedRectangle(cornerRadius: HomeTile.mini, style: .continuous).fill(HomeTile.card)
                            RoundedRectangle(cornerRadius: HomeTile.mini, style: .continuous).fill(Glow.ink.opacity(Self.tint(p)))
                        }
                        .frame(width: s.width * k, height: s.height)
                    }
                }
                .padding(.leading, 56)
            }
            .frame(height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

struct PlateHost: ViewModifier {
    @Binding var target: PlateTarget?
    func body(content: Content) -> some View {
        content.sheet(item: $target) { PlateSheet(start: $0) }
    }
}
