import SwiftUI

// MARK: - Übung tauschen (Entwurf C8, Jonas 2026-12-25)
// Die vier ähnlichsten Übungen, nur heute oder ab jetzt immer. Was ähnlich ist, rechnet GW_SWAP in index.html.

struct SwapBoard: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var pick: String?
    @State private var always = false

    private var items: [UINode] { node.list("items") }

    private var say: (String, String) {
        let name: String = node.str("name") ?? "Übung"
        if items.isEmpty { return ("\(name) tauschen.", "Ähnliche Übungen gibt es hier gerade nicht. Du kannst alle durchsuchen.") }
        let n: String = items.count == 1 ? "Diese Übung trainiert" : "Diese \(CountWord.of(items.count)) trainieren"
        return ("\(name) besetzt?", "\(n) dieselben oder ähnliche Muskeln.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: say.0, meaning: say.1)
                if !items.isEmpty {
                    RowCard(data: items, id: \.uid) { it in row(it) }
                    if node.bool("always") {
                        Picker("Wie lange", selection: $always) {
                            Text("Nur heute").tag(false)
                            Text("Ab jetzt immer").tag(true)
                        }
                        .modifier(SegmentStyle())
                        SmallPrint(always ? "Dein Trainingsplan ändert sich. Sätze und Pause bleiben." : "Dein Trainingsplan bleibt, wie er ist.")
                    }
                    Button("Tauschen") {
                        if let p = pick { engine.js("GW_SWAP.pick(\(jsString(p)),\(always))") }
                    }
                    .buttonStyle(NowPrimaryStyle())
                    .disabled(pick == nil).opacity(pick == nil ? 0.4 : 1)
                }
                LineCard {
                    if node.bool("photo") {
                        OpenRow(title: "Gerät fotografieren", sub: "celado erkennt, was frei ist", symbol: "camera") { engine.js("GW_SWAP.photo(\(always))") }
                        RowLine()
                    }
                    OpenRow(title: "Alle Übungen durchsuchen", symbol: "magnifyingglass") { engine.js("GW_SWAP.all(\(always))") }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
            .readableWidth()
        }
        .background(Glow.bg.ignoresSafeArea())
        .onAppear { if pick == nil { pick = items.first?.str("id"); always = node.bool("on") } }
        .sensoryFeedback(.selection, trigger: pick)
    }

    // Prozent sagten nichts, alle standen auf „100 % gleich“ (Test neuer Nutzer 2026-12-26)
    private static func near(_ like: Int) -> String {
        like >= 90 ? "gleiche Muskeln" : like >= 60 ? "fast gleiche Muskeln" : "ähnliche Muskeln"
    }

    private func row(_ it: UINode) -> some View {
        let id: String = it.str("id") ?? ""
        let like: Int = Int(it.num("like") ?? 0)
        let eq: String = it.str("eq") ?? ""
        let sub: String = it.bool("plan") ? "\(eq), steht in deinem Plan" : "\(eq), \(Self.near(like))"
        return Button { pick = id } label: {
            HStack(spacing: 12) {
                ExercisePicture(ex: id)
                LineRow(title: it.str("name") ?? "", sub: sub) { PickMark(on: pick == id) }
            }
        }
        .buttonStyle(TilePress())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(pick == id ? .isSelected : [])
    }
}
