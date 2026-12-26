import SwiftUI

// „Nur 10 Minuten“ (Jonas 2026-12-25, Entwürfe C1 bis C4): zwei Übungen im Wechsel statt absagen.
// Auswahl, Gewichte und Rücknahme rechnet index.html (GW_MINI). Ohne „Starten“ bleibt der Tag, wie er war.

extension NowSession {
    var miniLine: String {
        let time: String = HomeDuration.text(max(1, minutes))
        return ease ? "\(time) an einem schweren Tag, und die Woche läuft weiter." : "\(time), das zählt voll für deine Woche."
    }
}

@MainActor
struct MiniPlan {
    struct Item: Identifiable {
        let id: String
        let name: String
        let dose: String
        let kg: String?
    }
    let items: [Item]
    let groups: [String]
    let ease: Bool
    let next: String?
    let more: Bool
    let reha: Bool

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any], let list = o["items"] as? [[String: Any]], !list.isEmpty else { return nil }
        items = list.map { x in
            let sets: Int = (x["sets"] as? NSNumber)?.intValue ?? 2
            let reps: String = x["reps"] as? String ?? ""
            var dose = "\(sets) mal \(reps)"
            if x["iso"] as? Bool == true, !reps.contains("s") { dose += "\u{00A0}Sekunden" }
            if x["side"] as? Bool == true, !reps.contains("Seite") { dose += " pro Seite" }
            if x["warm"] as? Bool == true { dose = "1 leichter Satz, dann " + dose }
            return Item(id: x["ex"] as? String ?? "", name: x["n"] as? String ?? "Übung", dose: dose,
                        kg: (x["kg"] as? NSNumber).map { NowState.num($0.doubleValue) + "\u{00A0}kg" })
        }
        groups = o["groups"] as? [String] ?? []
        ease = o["ease"] as? Bool ?? false
        next = o["next"] as? String
        more = o["more"] as? Bool ?? false
        reha = o["reha"] as? Bool ?? false
    }
}

struct MiniSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject var train: HomeTraining
    @ObservedObject var week: HomeWeek
    let ease: Bool                 // schwache Tagesform: 10 Prozent weniger Gewicht
    let start: () -> Void          // schließt die Blätter und startet das Training
    var pushed = false             // Seite in einem offenen Blatt
    @Environment(\.dismiss) private var dismiss
    @State private var plan: MiniPlan?
    @State private var turn = 0
    @State private var busy = false
    @State private var go = false
    @State private var failed = false

    private var meaning: String {
        guard let p = plan, !p.groups.isEmpty else { return "Der erste Satz ist zum Aufwärmen." }
        let names: String = p.groups.joined(separator: " und ")
        return turn == 0 ? "Die wichtigsten für \(names)." : "Heute für \(names)."
    }

    private func note(_ p: MiniPlan) -> String {
        var s: [String] = []
        if p.ease { s.append("Heute 10\u{00A0}Prozent weniger Gewicht.") }
        if p.reha { s.append("Aufwärmen steckt im ersten Satz, deine Reha ist heute nicht dabei.") }
        if let n = p.next { s.append("Am \(n) geht es normal weiter.") }
        return s.joined(separator: " ")
    }

    var body: some View {
        PageStack(pushed: pushed) {
            SettingsPage {
                PageSay(fact: "Zwei Übungen im Wechsel.", meaning: meaning)
                if let p = plan {
                    LineCard {
                        ForEach(Array(p.items.enumerated()), id: \.element.id) { i, x in
                            if i > 0 { RowLine() }
                            row(x)
                        }
                    }
                    .opacity(busy ? 0.5 : 1)
                    let text: String = note(p)
                    if !text.isEmpty { NoteTile(title: p.ease ? "Etwas leichter als sonst" : "Nur für heute", text: text) }
                    Button("Starten") { go = true; start() }.buttonStyle(NowPrimaryStyle()).padding(.top, 8).disabled(busy)
                    if p.more { Button("Andere Übungen") { Task { await load(turn + 1) } }.buttonStyle(PlainLinkStyle()).disabled(busy) }
                } else if failed {
                    NoteTile(title: "Das geht heute nicht", text: "Für zehn Minuten braucht dein Training mindestens zwei Übungen, und es darf noch nicht begonnen haben.")
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .toolbar { if !pushed { SheetClose { dismiss() } } }
        }
        .task { if plan == nil { await load(0) } }
        // Ohne „Starten“ geschlossen: alles wie geplant
        .onDisappear {
            guard !go else { return }
            Task {
                _ = await engine.json("GW_MINI.off()")
                await train.load(engine, force: true)
                await week.load(engine)
            }
        }
    }

    private func row(_ x: MiniPlan.Item) -> some View {
        HStack(spacing: 12) {
            ExercisePicture(ex: x.id)
            VStack(alignment: .leading, spacing: 2) {
                Text(x.name).font(.body.weight(.semibold))
                Text(x.dose).font(.subheadline).foregroundStyle(Glow.sub)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let kg = x.kg { Text(kg).font(.body.weight(.semibold)).monospacedDigit().fixedSize() }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func load(_ n: Int) async {
        busy = true
        let ok = await engine.json("GW_MINI.on(\(ease),\(n))") as? Bool ?? false
        let p = ok ? MiniPlan(await engine.json("GW_MINI.info()")) : nil
        withAnimation(GlowMotion.swap) { if let p { plan = p; turn = n } else if plan == nil { failed = true } }
        busy = false
    }
}
