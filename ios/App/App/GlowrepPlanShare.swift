import SwiftUI
import UIKit

// Plan teilen und bekommen (Jonas 2026-12-25, Entwürfe E1 bis E3). Die Datei „.celado“ enthält Tage und Übungen,
// nie Gewichte, Notizen oder Beschwerden. Prüfen, Ersatz und Übernehmen rechnet index.html (GW_SHARE).

// MARK: - Teilen

struct PlanShareRow: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var open = false
    var body: some View {
        OpenRow(title: "Plan teilen", sub: "Ohne deine Gewichte", symbol: "square.and.arrow.up") { open = true }
            .sheet(isPresented: $open) { PlanShareSheet().environmentObject(engine).presentationDragIndicator(.visible) }
    }
}

struct PlanShareSheet: View {
    struct Day: Identifiable { let id: String; let wd: Int; let title: String; let count: Int }
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var days: [Day] = []
    @State private var picked: Set<String> = []

    private var button: String {
        switch picked.count {
        case 0: return "Training wählen"
        case 1: return "Ein Training teilen"
        default: return "\(CountWord.of(picked.count, start: true)) Trainings teilen"
        }
    }

    var body: some View {
        NavigationStack {
            SettingsPage {
                PageSay(fact: "Schick deinen Plan weiter.", meaning: "Deine Gewichte und Beschwerden bleiben bei dir.")
                if !days.isEmpty {
                    RowCard(days) { d in
                        Button { if picked.contains(d.id) { picked.remove(d.id) } else { picked.insert(d.id) } } label: {
                            HStack(spacing: 12) {
                                RowPicture(name: TrainingPicture.image(d.title))
                                LineRow(title: d.title, sub: "\(CalendarSettings.dayName(d.wd)), \(d.count == 1 ? "1 Übung" : "\(d.count) Übungen")") { PickMark(on: picked.contains(d.id)) }
                            }
                        }
                        .buttonStyle(TilePress()).accessibilityAddTraits(picked.contains(d.id) ? .isSelected : [])
                    }
                    .sensoryFeedback(.selection, trigger: picked)
                }
                NoteTile(title: "Das kommt an", text: (GlowrepUser.name.isEmpty ? "Eine Plan-Datei für celado" : "Eine Plan-Datei für celado mit deinem Namen") + ", dazu alles als Text. So kann auch jemand ohne celado mitlesen.")
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { Task { await share() } } label: { Label(button, systemImage: "square.and.arrow.up") }
                    .buttonStyle(NowPrimaryStyle())
                    .disabled(picked.isEmpty).opacity(picked.isEmpty ? 0.4 : 1)
                    .padding(.horizontal, 16).padding(.vertical, 8).background { ButtonGround() }
            }
            .toolbar { SheetClose { dismiss() } }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56) }
        .task {
            days = (await engine.json("GW_SHARE.list()") as? [[String: Any]] ?? []).map { d in
                Day(id: d["k"] as? String ?? "", wd: (d["wd"] as? NSNumber)?.intValue ?? 1, title: d["title"] as? String ?? "Training", count: (d["n"] as? NSNumber)?.intValue ?? 0)
            }
            picked = Set(days.map(\.id))
        }
    }

    private func share() async {
        let keys: String = days.filter { picked.contains($0.id) }.map { jsString($0.id) }.joined(separator: ",")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Trainingsplan.celado")
        guard let o = await engine.json("GW_SHARE.make([\(keys)])") as? [String: Any],
              let json = o["json"] as? String, let text = o["text"] as? String,
              (try? Data(json.utf8).write(to: url, options: .atomic)) != nil,
              let top = GlowrepExtras.topController() else {
            engine.receive(["type": "toast", "text": "Der Plan ließ sich gerade nicht teilen"])
            return
        }
        let vc = UIActivityViewController(activityItems: [url, text], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(vc, animated: true)
    }
}

// Nach dem Übernehmen eines Plans: der vorige bleibt einmal liegen
struct PlanBackRow: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var day: String?
    @State private var count = 0
    @State private var ask = false
    var body: some View {
        Group {
            if let d = day {
                RowLine()
                OpenRow(title: "Vorigen Plan zurückholen", sub: "\(count == 1 ? "1 Training" : "\(count) Trainings"), ersetzt am \(d)", symbol: "arrow.uturn.backward") { ask = true }
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task(id: engine.dataRev) { await load() }
        .confirmationDialog("Vorigen Plan zurückholen?", isPresented: $ask, titleVisibility: .visible) {
            Button("Plan zurückholen") {
                Task {
                    if await engine.json("GW_SHARE.back()") as? Bool == true { engine.receive(["type": "toast", "text": "Voriger Plan ist zurück"]) }
                    await load()
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die beiden Pläne tauschen den Platz. Deine Trainings bleiben erhalten.")
        }
    }

    private func load() async {
        let o = await engine.json("GW_SHARE.old()") as? [String: Any]
        day = o?["d"] as? String
        count = (o?["n"] as? NSNumber)?.intValue ?? 0
    }
}

// MARK: - Bekommen

// Geöffnete Plan-Datei, bis die App bereit ist
@MainActor
final class PlanInbox: ObservableObject {
    static let shared = PlanInbox()
    @Published var text: String?

    func take(_ contexts: Set<UIOpenURLContext>) {
        guard let url = contexts.map(\.url).first(where: { $0.isFileURL && $0.pathExtension.lowercased() == "celado" }) else { return }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let size: Int = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        // Ein Plan hat wenige Kilobyte. Unlesbares meldet das Blatt
        text = size <= 1_000_000 ? ((try? String(contentsOf: url, encoding: .utf8)) ?? "-") : "-"
    }
}

struct PlanInboxHost: ViewModifier {
    @ObservedObject var engine: GlowrepEngine
    @ObservedObject private var inbox = PlanInbox.shared
    @State private var open = false

    private var ready: Bool { inbox.text != nil && engine.ready && !engine.gated && engine.live == nil }

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear.sheet(isPresented: $open, onDismiss: { inbox.text = nil }) {
                    PlanInboxSheet(text: inbox.text ?? "").environmentObject(engine).presentationDragIndicator(.visible)
                }
            }
            .onChange(of: ready, initial: true) { _, r in
                guard r else { return }
                Task {
                    // Ganz neu: der Plan aus der Datei kommt vor der Einrichtung
                    try? await Task.sleep(for: .milliseconds(600))
                    if engine.quickOpen { engine.quickOpen = false; try? await Task.sleep(for: .milliseconds(700)) }
                    open = inbox.text != nil
                }
            }
    }
}

struct SharedPlan {
    struct Day: Identifiable { let id: Int; let wd: Int; let title: String; let count: Int }
    struct Swap: Identifiable { let day: Int; let item: Int; let ex: String; let name: String; let from: String; var id: String { "\(day)-\(item)" } }
    let sender: String
    let days: [Day]
    let all: Int
    let ok: Int
    let swaps: [Swap]
    let hasPlan: Bool

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any], let list = o["days"] as? [[String: Any]], !list.isEmpty else { return nil }
        func n(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
        sender = o["n"] as? String ?? ""
        days = list.enumerated().map { i, d in Day(id: i, wd: n(d["wd"]), title: d["title"] as? String ?? "Training", count: n(d["c"])) }
        all = n(o["all"])
        ok = n(o["ok"])
        swaps = (o["swap"] as? [[String: Any]] ?? []).map { s in
            Swap(day: n(s["d"]), item: n(s["i"]), ex: s["ex"] as? String ?? "", name: s["n"] as? String ?? "", from: s["from"] as? String ?? "")
        }
        hasPlan = o["has"] as? Bool ?? false
    }

    var meaning: String {
        let d: String = days.count == 1 ? "Ein Tag" : "\(CountWord.of(days.count, start: true)) Tage"
        let u: String = all == 1 ? "einer Übung" : "\(CountWord.of(all)) Übungen"
        let fit: String = ok == all ? "alles passt zu deinen Geräten" : swaps.contains { $0.from.isEmpty } ? "nicht alles passt zu deinen Geräten" : "Fehlendes ist schon ersetzt"
        return "\(d) mit \(u), \(fit)."
    }
}

struct PlanInboxSheet: View {
    let text: String
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var plan: SharedPlan?
    @State private var failed = false
    @State private var week = false
    @State private var wds: [Int] = []
    @State private var change: SharedPlan.Swap?
    @State private var taken = false

    var body: some View {
        NavigationStack {
            SettingsPage {
                if let p = plan {
                    if week { weekStep(p) } else { look(p) }
                } else if failed {
                    PageSay(fact: "Das ist kein celado-Plan.", meaning: "Bitte lass dir die Datei noch einmal schicken.")
                    Button("Schließen") { dismiss() }.buttonStyle(NowPrimaryStyle()).padding(.top, 8)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .glowStep(week ? 1 : 0)
            .toolbar {
                if week {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { withAnimation(GlowMotion.swap) { week = false } } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Zurück")
                    }
                } else {
                    SheetClose { dismiss() }
                }
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56) }
        .sheet(item: $change) { s in
            ExercisePickSheet(query: "") { id, _ in Task { _ = await engine.json("GW_SHARE.put(\(s.day),\(s.item),\(jsString(id)))"); await reload() } }
                .environmentObject(engine)
        }
        .task {
            guard plan == nil else { return }
            let p = SharedPlan(await engine.json("GW_SHARE.read(\(jsString(text)))"))
            plan = p
            failed = p == nil
            wds = p?.days.map(\.wd) ?? []
        }
        .onDisappear { if !taken { engine.js("GW_SHARE.drop()") } }
    }

    private func reload() async {
        if let p = SharedPlan(await engine.json("GW_SHARE.view()")) { withAnimation(GlowMotion.swap) { plan = p } }
    }

    // E2: was kommt da an?
    @ViewBuilder private func look(_ p: SharedPlan) -> some View {
        PageSay(fact: p.sender.isEmpty ? "Du hast einen Plan bekommen." : "\(p.sender) schickt dir einen Plan.", meaning: p.meaning)
        TileGrid {
            ForEach(p.days) { d in
                PictureTile(title: d.title, sub: d.count == 1 ? "1 Übung" : "\(d.count) Übungen") {
                    Image(TrainingPicture.image(d.title)).resizable().scaledToFit().padding(8)
                }
            }
        }
        if p.ok < p.all {
            HomeSectionTitle(text: "\(p.ok) von \(p.all) passen zu deinen Geräten").padding(.top, 8)
            RowCard(p.swaps) { s in
                HStack(spacing: 12) {
                    ExercisePicture(ex: s.ex)
                    LineRow(title: s.name, sub: s.from.isEmpty ? "Dafür fehlt dir das Gerät" : "Statt \(s.from)")
                    Button("Ändern") { change = s }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                        .frame(minHeight: 44).contentShape(Rectangle()).buttonStyle(.plain)
                        .accessibilityLabel("\(s.name) ändern")
                }
            }
        }
        Button("Weiter") { withAnimation(GlowMotion.swap) { week = true } }.buttonStyle(NowPrimaryStyle()).padding(.top, 8)
        Button("Verwerfen") { dismiss() }.buttonStyle(PlainLinkStyle())
    }

    // E3: welcher Tag für welches Training?
    @ViewBuilder private func weekStep(_ p: SharedPlan) -> some View {
        PageSay(fact: "Wann passt es dir?", meaning: "Gewichte schlägt celado passend zu dir vor.")
        ForEach(p.days) { d in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    RowPicture(name: TrainingPicture.image(d.title), size: 44)
                    Text(d.title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 5) { ForEach(CalendarSettings.order, id: \.self) { w in day(w, for: d) } }
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)   // sieben Tage müssen nebeneinander passen
            }
            .modifier(TileBack())
        }
        .sensoryFeedback(.selection, trigger: wds)
        if p.hasPlan { NoteTile(title: "Dein jetziger Plan", text: "Er wird ersetzt. Deine Trainings bleiben, und du kannst ihn unter Plan zurückholen.") }
        Button("Plan übernehmen") { Task { await take() } }.buttonStyle(NowPrimaryStyle()).padding(.top, 8)
        Button("Abbrechen") { dismiss() }.buttonStyle(PlainLinkStyle())
    }

    // Ein belegter Tag tauscht mit dem anderen Training
    private func day(_ w: Int, for d: SharedPlan.Day) -> some View {
        let on: Bool = wds.indices.contains(d.id) && wds[d.id] == w
        let name: String = CalendarSettings.dayName(w)
        return Button {
            guard wds.indices.contains(d.id) else { return }
            if let other = wds.firstIndex(of: w) { wds[other] = wds[d.id] }
            wds[d.id] = w
        } label: {
            Text(String(name.prefix(2))).font(.subheadline.weight(.semibold)).fixedSize()
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Glow.ink : HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(TilePress()).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func take() async {
        let list: String = wds.map(String.init).joined(separator: ",")
        guard await engine.json("GW_SHARE.take([\(list)])") as? Bool == true else {
            engine.receive(["type": "toast", "text": "Der Plan ließ sich gerade nicht übernehmen"])
            return
        }
        taken = true
        dismiss()
        engine.show("setup")
        engine.receive(["type": "toast", "text": "Plan übernommen"])
    }
}
