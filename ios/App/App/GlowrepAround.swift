import SwiftUI

// MARK: - Sport passt nicht zum Plan (Entwurf 2b, Jonas 2026-12-26)
// Später eingetragener Sport ändert den Plan nie von selbst: celado zeigt, was es ändern würde. Gerechnet in index.html (GW_AROUND).

struct AroundPlan: Identifiable {
    struct Row: Identifiable { let id: Int; let title: String; let sub: String }
    let id = UUID()
    let say: String
    let sub: String
    let rows: [Row]

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any], let list = o["rows"] as? [[String: Any]], !list.isEmpty else { return nil }
        say = o["say"] as? String ?? ""
        sub = o["sub"] as? String ?? ""
        rows = list.enumerated().map { Row(id: $0.offset, title: $0.element["t"] as? String ?? "", sub: $0.element["s"] as? String ?? "") }
    }
}

struct AroundSheet: View {
    let plan: AroundPlan
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SettingsPage {
                PageSay(fact: plan.say, meaning: plan.sub)
                RowCard(plan.rows) { r in
                    LineRow(title: r.title, sub: r.sub, symbol: "arrow.left.arrow.right") { EmptyView() }
                        .accessibilityElement(children: .combine)
                }
                Button("Plan so ändern") { done("GW_AROUND.apply()") }.buttonStyle(NowPrimaryStyle()).padding(.top, 4)
                Button("So lassen") { done("GW_AROUND.skip()") }.buttonStyle(SoftButtonStyle())
            }
            .toolbar { SheetClose { dismiss() } }
        }
        .presentationDragIndicator(.visible)
    }

    private func done(_ js: String) {
        Task {
            _ = await engine.json(js)
            dismiss()
        }
    }
}

// Bleibender Weg zum Vorschlag auf der Seite der Sportart, auch nach „So lassen“
struct AroundHint: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var prefs = SportPrefs.shared
    @State private var plan: AroundPlan?
    @State private var open: AroundPlan?

    var body: some View {
        VStack(spacing: 0) {
            if let plan {
                Button { open = plan } label: {
                    LineCard { LineRow(title: "Passt noch nicht zum Plan", sub: "Vorschlag ansehen", symbol: "arrow.left.arrow.right", chevron: true) { EmptyView() } }
                }
                .buttonStyle(TilePress())
            }
        }
        .task(id: prefs.picks) { await load() }
        .sheet(item: $open, onDismiss: { Task { await load() } }) { AroundSheet(plan: $0).environmentObject(engine) }
    }

    private func load() async { plan = AroundPlan(await engine.json("GW_AROUND.look(true)")) }
}
