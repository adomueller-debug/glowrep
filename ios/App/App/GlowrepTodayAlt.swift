import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Heute spontan anderes Training (Jonas 2026-12-21, Entwurf A)
// Auf der Fitness-Seite unter dem heutigen Training: „Heute was anderes trainieren“ → Muskelgruppen antippen,
// Zeit wählen → Vorschlag → „Für heute übernehmen“. Nur für heute, der Plan bleibt. Das geplante Training fällt
// diese Woche weg. Logik und Speichern in index.html (window.GW_TODAY), Frag celado nutzt denselben Weg.

struct TodayGroup: Identifiable, Hashable { let id: String; let label: String; let sub: String }

enum TodayAlt {
    // gleiche IDs und Texte wie TODAY_G in index.html (Kachel-Reihenfolge)
    static let groups: [TodayGroup] = [
        TodayGroup(id: "chest", label: "Brust", sub: ""), TodayGroup(id: "back", label: "Rücken", sub: ""),
        TodayGroup(id: "shoulders", label: "Schultern", sub: ""), TodayGroup(id: "arms", label: "Arme", sub: "Bizeps, Trizeps"),
        TodayGroup(id: "legs", label: "Beine", sub: "Oberschenkel, Waden"), TodayGroup(id: "glutes", label: "Po", sub: ""),
        TodayGroup(id: "core", label: "Bauch", sub: ""), TodayGroup(id: "full", label: "Ganzer Körper", sub: "")]
    static let minutes = [20, 30, 45, 60, 75]

    static func js(_ groups: [String], _ min: Int) -> String {
        "[" + groups.map { jsString($0) }.joined(separator: ",") + "],\(min)"
    }

    struct State { var can = false, active = false, undo = false, title = "", from = "", min = 60 }

    @MainActor static func state(_ engine: GlowrepEngine) async -> State {
        guard let o = await engine.json("GW_TODAY.state()") as? [String: Any] else { return State() }
        return State(can: o["can"] as? Bool ?? false, active: o["active"] as? Bool ?? false, undo: o["undo"] as? Bool ?? false,
                     title: o["title"] as? String ?? "", from: o["from"] as? String ?? "",
                     min: (o["min"] as? NSNumber)?.intValue ?? 60)
    }

    @MainActor static func preview(_ engine: GlowrepEngine, _ groups: [String], _ min: Int) async -> TodayPreview? {
        TodayPreview(await engine.json("GW_TODAY.preview(\(js(groups, min)))") as? [String: Any])
    }

    @MainActor static func apply(_ engine: GlowrepEngine, _ groups: [String], _ min: Int) async -> Bool {
        await engine.json("GW_TODAY.apply(\(js(groups, min)))") as? Bool ?? false
    }

    @MainActor static func thumbs(_ engine: GlowrepEngine, _ ids: [String]) async -> [String: UIImage] {
        guard !ids.isEmpty, let t = await engine.json("GW.thumbs([\(ids.map { jsString($0) }.joined(separator: ","))])") as? [String: Any] else { return [:] }
        var m: [String: UIImage] = [:]
        for (k, v) in t { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { m[k] = img } }
        return m
    }
}

struct TodayPreview {
    struct Ex: Identifiable { let id: String; let name: String; let sets: Int; let reps: String; let group: String; let ss: String; let last: String }
    var title = "", from = "", min = 60
    var groups: [String] = []
    var ex: [Ex] = []

    init?(_ o: [String: Any]?) {
        guard let o, o["ok"] as? Bool == true, let t = o["title"] as? String else { return nil }
        title = t
        from = o["from"] as? String ?? ""
        min = (o["min"] as? NSNumber)?.intValue ?? 60
        groups = o["groups"] as? [String] ?? []
        ex = (o["ex"] as? [[String: Any]] ?? []).map {
            Ex(id: $0["id"] as? String ?? "", name: $0["n"] as? String ?? "", sets: ($0["sets"] as? NSNumber)?.intValue ?? 3,
               reps: $0["reps"] as? String ?? "", group: $0["g"] as? String ?? "", ss: $0["ss"] as? String ?? "", last: $0["last"] as? String ?? "")
        }
        if ex.isEmpty { return nil }
    }

    var summary: String { "\(ex.count) Übungen, etwa \(min) Minuten" }
}

// Liste der Übungen im Vorschlag (Blatt und Frag celado). limit: nur die ersten N, dann „und N weitere“.
struct TodayPreviewList: View {
    let p: TodayPreview
    var thumbs: [String: UIImage] = [:]
    var limit: Int? = nil

    var body: some View {
        let shown = limit.map { Array(p.ex.prefix($0)) } ?? p.ex
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, e in
                if i > 0 { Divider().padding(.leading, 54) }
                HStack(spacing: 12) {
                    ExerciseThumb(image: thumbs[e.id], size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(line(e)).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Text(e.group).font(.caption.weight(.semibold)).foregroundStyle(Glow.onSoft)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Glow.soft, in: Capsule())
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
            }
            if let l = limit, p.ex.count > l {
                Text(p.ex.count - l == 1 ? "und 1 weitere" : "und \(p.ex.count - l) weitere")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 6)
            }
        }
    }

    private func line(_ e: TodayPreview.Ex) -> String {
        var s = "\(e.sets) × \(e.reps)"
        if !e.ss.isEmpty { s += ", Supersatz" }
        if !e.last.isEmpty { s += ", \(e.last)" }
        return s
    }
}

struct TodayAltSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var min = 60
    @State private var from = ""
    @State private var preview: TodayPreview? = nil
    @State private var thumbs: [String: UIImage] = [:]
    @State private var busy = false
    @State private var failed = false

    private var order: [String] { TodayAlt.groups.map(\.id).filter { picked.contains($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let p = preview { result(p) } else { choose }
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if preview == nil { Button("Abbrechen") { dismiss() } }
                    else { Button("Zurück") { withAnimation(.smooth) { preview = nil } } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { if let p = preview { await apply(p) } else { await build() } }
                } label: {
                    Text(preview == nil ? "Training erstellen" : "Für heute übernehmen")
                        .font(.headline).frame(maxWidth: .infinity).frame(minHeight: 30)
                }
                .glowStyle(prominent: true, floating: true)
                .disabled(busy || picked.isEmpty)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .task {
            let st = await TodayAlt.state(engine)
            min = st.min
            from = st.from
        }
        .sensoryFeedback(.selection, trigger: picked)
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Was willst du heute trainieren?").font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                Text("Nur für heute. Dein Plan bleibt, wie er ist.").font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(TodayAlt.groups) { g in tile(g) }
            }
            Text("Wie viele Minuten hast du?").font(.headline).padding(.top, 8)
            Picker("Zeit", selection: $min) {
                ForEach(TodayAlt.minutes, id: \.self) { m in Text(m == 75 ? "75+" : "\(m)").tag(m).accessibilityLabel(m == 75 ? "75 Minuten oder mehr" : "\(m) Minuten") }
            }
            .pickerStyle(.segmented)
            Text("Vorbelegt mit deiner üblichen Zeit.").font(.footnote).foregroundStyle(.secondary)
            if failed {
                Text("Das hat gerade nicht geklappt. Versuch es bitte noch einmal.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ g: TodayGroup) -> some View {
        let on = picked.contains(g.id)
        return Button { toggle(g.id) } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.label).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !g.sub.isEmpty {
                        Text(g.sub).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(on ? Glow.ink : Color.secondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Glow.ink : .clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // „Ganzer Körper“ schließt die anderen aus und umgekehrt
    private func toggle(_ id: String) {
        failed = false
        if picked.contains(id) { picked.remove(id); return }
        if id == "full" { picked = ["full"] } else { picked.remove("full"); picked.insert(id) }
    }

    private func result(_ p: TodayPreview) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Dein Training für heute").font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                Text("\(p.title), etwa \(p.min) Minuten.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !p.from.isEmpty {
                    Text("Dein geplantes Training „\(p.from)“ fällt diese Woche dafür weg.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            TodayPreviewList(p: p, thumbs: thumbs)
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("Übungen tauschen kannst du danach wie immer in der Übung.")
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func build() async {
        busy = true
        defer { busy = false }
        guard let p = await TodayAlt.preview(engine, order, min) else { failed = true; return }
        withAnimation(.smooth) { preview = p }
        thumbs = await TodayAlt.thumbs(engine, p.ex.map(\.id))
    }

    private func apply(_ p: TodayPreview) async {
        busy = true
        defer { busy = false }
        if await TodayAlt.apply(engine, p.groups, p.min) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } else {
            failed = true
            withAnimation(.smooth) { preview = nil }
        }
    }
}

// MARK: - Frag celado: „Heute lieber Brust und Rücken, so 45 Minuten“
// Erkennt nur Muskelgruppen und Minuten; die Übungen wählt derselbe Baukasten wie beim Knopf.
enum TodayWords {
    struct Ask { var groups: [String]; var min: Int? }

    private static let words: [(String, [String])] = [
        ("chest", ["brust"]), ("back", ["rücken", "ruecken", "lat "]), ("shoulders", ["schulter"]),
        ("arms", ["arme", "arm ", "bizeps", "trizeps"]), ("legs", ["beine", "bein ", "oberschenkel", "waden"]),
        ("glutes", ["po ", "po,", "po.", "hintern", "gesäß"]), ("core", ["bauch", "rumpf", "core", "sixpack"]),
        ("full", ["ganzkörper", "ganzer körper", "ganzen körper"])]
    private static let intent = ["heute", "lieber", "statt", "stattdessen", "lust", "will", "möchte", "trainieren", "mach", "training"]
    private static let questions = ["wie ", "wann ", "was ", "wo ", "welche", "wieviel", "warum ", "hab ich", "habe ich"]
    private static let hints = ["heute", "statt", "lieber", "oberkörper", "unterkörper", "anderes training", "keine lust"]
    private static let data = ["entwickelt", "verlauf", "bestwert", "rekord", "zuletzt", "fortschritt"]

    static func minutes(_ t: String) -> Int? {
        if let m = t.range(of: #"(\d{2,3})\s*(min|minuten)"#, options: .regularExpression), let n = Int(t[m].prefix { $0.isNumber }) {
            return TodayAlt.minutes.min { abs($0 - n) < abs($1 - n) }
        }
        if t.contains("viertelstunde") || t.contains("viertel stunde"), !t.contains("dreiviertel") { return 20 }
        if t.contains("halbe stunde") { return 30 }
        if t.contains("dreiviertel stunde") { return 45 }
        if t.contains("stunde") { return 60 }
        return nil
    }

    // nil = keine Bitte um ein anderes Training (z. B. Frage nach Daten)
    static func parse(_ s: String) -> Ask? {
        let t = " " + s.lowercased() + " "
        var found = words.filter { pair in pair.1.contains { t.contains($0) } }.map { $0.0 }
        if t.contains("oberkörper") { found += ["chest", "back", "shoulders", "arms"] }
        if t.contains("unterkörper") { found += ["legs", "glutes"] }
        guard !found.isEmpty, !isQuestion(s) else { return nil }
        if data.contains(where: { t.contains($0) }) { return nil }
        guard intent.contains(where: { t.contains($0) }) else { return nil }
        let groups = found.contains("full") ? ["full"] : TodayAlt.groups.map(\.id).filter { found.contains($0) }
        return Ask(groups: groups, min: minutes(t))
    }

    static func isQuestion(_ s: String) -> Bool {
        let start = s.lowercased().trimmingCharacters(in: .whitespaces) + " "
        return questions.contains { start.hasPrefix($0) }
    }

    // Lohnt sich die Modell-Prüfung? Nur bei Worten, die nach „heute anders trainieren“ klingen
    static func maybe(_ s: String) -> Bool {
        let t = s.lowercased()
        return !isQuestion(s) && hints.contains { t.contains($0) }
    }

    // Apples Modell ergänzt Gruppen aus freien Worten („Oberkörper“ → Brust, Rücken, Schultern, Arme), nur wenn die
    // Wort-Erkennung schon eine Bitte um ein anderes Training gesehen hat oder das Modell sie klar erkennt.
    static func ai(_ s: String) async -> Ask? {
        guard CeladoAI.available, s.count <= 400 else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = CeladoAI.session(instructions: """
            Eine Person schreibt der Fitness-App. Entscheide, ob sie heute ein anderes Training als geplant machen will, \
            und welche Muskelgruppen und wie viele Minuten sie nennt. Oberkörper heißt Brust, Rücken, Schultern und Arme. \
            Unterkörper heißt Beine und Po. Lass Listen leer, wenn nichts dazu gesagt wird. Erfinde nichts.
            """)
            let lists = [
                (name: "absicht", desc: "Was die Person will", from: ["Frage zu meinen Daten", "Heute ein anderes Training machen"], max: 1),
                (name: "gruppen", desc: "Muskelgruppen für heute, nur wenn genannt", from: TodayAlt.groups.map(\.label), max: 7),
                (name: "minuten", desc: "Zeit für das Training, nur wenn genannt", from: ["20", "30", "45", "60", "75"], max: 1)]
            do {
                let c = try await CeladoAI.choose(session, prompt: s, lists: lists)
                guard c.lists["absicht"]?.first == "Heute ein anderes Training machen" else { return nil }
                let labels = c.lists["gruppen"] ?? []
                var ids = TodayAlt.groups.filter { labels.contains($0.label) }.map(\.id)
                if ids.contains("full") { ids = ["full"] }
                guard !ids.isEmpty else { return nil }
                return Ask(groups: ids, min: (c.lists["minuten"]?.first).flatMap { Int($0) })
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}
