import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Heute spontan anderes Training (Jonas 2026-12-21, Entwurf A)
// Auf der Fitness-Seite unter dem heutigen Training: „Heute was anderes trainieren“ → Muskelgruppen antippen,
// Zeit wählen → Vorschlag → „Für heute übernehmen“. Nur für heute, der Plan bleibt. Das geplante Training fällt
// diese Woche weg. Logik und Speichern in index.html (window.GW_TODAY), Frag celado nutzt denselben Weg.

struct TodayGroup: Identifiable, Hashable { let id: String; let label: String; let part: HomeSculpture; let muscles: [String] }

enum TodayAlt {
    // gleiche IDs und Namen wie TODAY_G in index.html
    static let groups: [TodayGroup] = [
        TodayGroup(id: "full", label: "Ganzer Körper", part: .ganz, muscles: []),
        TodayGroup(id: "chest", label: "Brust", part: .brust, muscles: ["chest"]),
        TodayGroup(id: "back", label: "Rücken", part: .ruecken, muscles: ["back", "erector"]),
        TodayGroup(id: "shoulders", label: "Schultern", part: .schulter, muscles: ["delt"]),
        TodayGroup(id: "arms", label: "Arme", part: .arm, muscles: ["bi", "tri"]),
        TodayGroup(id: "legs", label: "Beine", part: .bein, muscles: ["quad", "ham", "calf"]),
        TodayGroup(id: "glutes", label: "Po", part: .beine, muscles: ["glute"]),
        TodayGroup(id: "core", label: "Bauch", part: .bauch, muscles: ["abs"])]
    static let minutes = [20, 30, 45, 60, 75]

    static func js(_ groups: [String], _ min: Int, _ skip: [String]) -> String {
        func list(_ l: [String]) -> String { "[" + l.map { jsString($0) }.joined(separator: ",") + "]" }
        return "\(list(groups)),\(min),\(list(skip))"
    }

    struct State { var can = false, active = false, undo = false, title = "", from = "", min = 60 }

    @MainActor static func state(_ engine: GlowrepEngine) async -> State {
        guard let o = await engine.json("GW_TODAY.state()") as? [String: Any] else { return State() }
        return State(can: o["can"] as? Bool ?? false, active: o["active"] as? Bool ?? false, undo: o["undo"] as? Bool ?? false,
                     title: o["title"] as? String ?? "", from: o["from"] as? String ?? "",
                     min: (o["min"] as? NSNumber)?.intValue ?? 60)
    }

    @MainActor static func preview(_ engine: GlowrepEngine, _ groups: [String], _ min: Int, skip: [String] = []) async -> TodayPreview? {
        TodayPreview(await engine.json("GW_TODAY.preview(\(js(groups, min, skip)))") as? [String: Any])
    }

    @MainActor static func apply(_ engine: GlowrepEngine, _ groups: [String], _ min: Int, skip: [String] = []) async -> Bool {
        await engine.json("GW_TODAY.apply(\(js(groups, min, skip)))") as? Bool ?? false
    }

    @MainActor static func thumbs(_ engine: GlowrepEngine, _ ids: [String]) async -> [String: UIImage] {
        guard !ids.isEmpty, let t = await engine.json("GW.thumbs([\(ids.map { jsString($0) }.joined(separator: ","))])") as? [String: Any] else { return [:] }
        var m: [String: UIImage] = [:]
        for (k, v) in t { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { m[k] = img } }
        return m
    }
}

struct TodayPreview {
    struct Ex: Identifiable { let id: String; let name: String; let sets: Int; let plan: String; let kg: String; let group: String; let ss: String }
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
               plan: $0["plan"] as? String ?? "", kg: $0["kg"] as? String ?? "", group: $0["g"] as? String ?? "", ss: $0["ss"] as? String ?? "")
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
                HStack(spacing: 12) {
                    ExerciseThumb(image: thumbs[e.id])
                    LineRow(title: e.name, sub: e.ss.isEmpty ? e.plan : e.plan + ", im Wechsel") {
                        if !e.kg.isEmpty { Text("\(e.kg)\u{00A0}kg").monospacedDigit().fixedSize() }
                    }
                }
                .overlay(alignment: .top) { if i > 0 { RowLine() } }
                .accessibilityElement(children: .combine)
            }
            if let l = limit, p.ex.count > l {
                Text(p.ex.count - l == 1 ? "und 1 weitere" : "und \(p.ex.count - l) weitere")
                    .font(.footnote).foregroundStyle(Glow.sub).padding(.vertical, 6)
            }
        }
    }
}

// Zwei Schritte: worauf, dann wie lange. Der Vorschlag steht sofort da und ändert sich mit der Zeit.
struct TodayAltSheet: View {
    var close: (() -> Void)? = nil         // gesetzt: Seite in einem offenen Blatt, schließt am Ende das ganze Blatt
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @StateObject private var muscles = MuscleRecoveryData()
    @State private var picked: Set<String> = []
    @State private var min = 60
    @State private var from = ""
    @State private var second = false
    @State private var preview: TodayPreview?
    @State private var skip: [String] = []
    @State private var thumbs: [String: UIImage] = [:]
    @State private var busy = false
    @State private var failed = false

    private var order: [String] { TodayAlt.groups.map(\.id).filter { picked.contains($0) } }

    var body: some View {
        PageStack(pushed: close != nil) {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if second { result } else { choose }
                }
                .padding(16)
                .readableWidth()
            }
            .glowStep(second ? 1 : 0)
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar {
                if second {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { withAnimation(GlowMotion.swap) { second = false } } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Zurück")
                    }
                } else if close == nil {
                    SheetClose { dismiss() }
                }
            }
            .navigationBarBackButtonHidden(second)
            .safeAreaInset(edge: .bottom) {
                Button(second ? "Training starten" : "Weiter") {
                    if second { Task { await apply(start: true) } } else { skip = []; preview = nil; withAnimation(GlowMotion.swap) { second = true } }
                }
                .buttonStyle(NowPrimaryStyle())
                .disabled(busy || picked.isEmpty || second && preview == nil)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56) }
        .task {
            let st = await TodayAlt.state(engine)
            min = st.min
            from = st.from
            await muscles.load(engine)
        }
        .task(id: "\(second)|\(min)|\(skip.joined())") { if second { await build() } }
        .sensoryFeedback(.selection, trigger: picked)
    }

    // MARK: Worauf

    @ViewBuilder private var choose: some View {
        PageSay(fact: "Worauf hast du Lust?", meaning: tired)
        TileGrid {
            ForEach(TodayAlt.groups) { g in
                Button { toggle(g.id) } label: {
                    PictureTile(title: g.label, sub: state(g), selected: picked.contains(g.id)) {
                        Image(g.part.image(MuscleFigure.resolve(figure))).resizable().scaledToFit().padding(.vertical, 8)
                    }
                }
                .buttonStyle(TilePress())
            }
        }
        LineCard {
            OpenRow(title: "Lieber Sport", sub: "Zum Beispiel Joggen, Rad oder Schwimmen", symbol: "figure.run") {
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    engine.js("(function(){try{S.selDate=today();openAct(null,'day',true);}catch(e){}})()")
                }
            }
            RowLine()
            OpenRow(title: "In Worten beschreiben", sub: "Zum Beispiel: heute lieber kurz und nur Arme", symbol: "text.bubble") { leave(.ask("")) }
        }
        SmallPrint("Gilt nur für heute, dein Plan bleibt, wie er ist.")
    }

    private var tired: String {
        let l: [String] = TodayAlt.groups.filter { !$0.muscles.isEmpty && !ready($0) }.map(\.label)
        if l.isEmpty { return muscles.loaded ? "Deine Muskeln sind bereit." : "" }
        if l.count > 3 { return "Vieles ist noch müde." }
        let many: Bool = l.count > 1 || ["Schultern", "Arme", "Beine"].contains(l[0])
        return "\(MuscleRecoveryData.list(l)) \(many ? "sind" : "ist") noch müde."
    }

    private func ready(_ g: TodayGroup) -> Bool {
        muscles.groups.filter { g.muscles.contains($0.id) }.allSatisfy { $0.level == .ready }
    }

    private func state(_ g: TodayGroup) -> String {
        if g.muscles.isEmpty { return "Von allem etwas" }
        return !muscles.loaded ? " " : ready(g) ? "Bereit" : "Noch müde"
    }

    // „Ganzer Körper“ schließt die anderen aus und umgekehrt
    private func toggle(_ id: String) {
        failed = false
        if picked.contains(id) { picked.remove(id); return }
        if id == "full" { picked = ["full"] } else { picked.remove("full"); picked.insert(id) }
    }

    // MARK: Wie lange

    @ViewBuilder private var result: some View {
        let n: Int = preview?.ex.count ?? 0
        PageSay(fact: "Wie viel Zeit hast du?", meaning: preview.map { "\($0.title), \(n == 1 ? "eine Übung" : CountWord.of(n) + " Übungen")." } ?? "")
        Picker("Zeit", selection: $min) {
            ForEach(TodayAlt.minutes, id: \.self) { m in
                Text(m == 75 ? "75+" : "\(m)").tag(m).accessibilityLabel(m == 75 ? "75 Minuten oder mehr" : "\(m) Minuten")
            }
        }
        .modifier(SegmentStyle())
        SmallPrint("Minuten")
        if let p = preview {
            TodayPreviewList(p: p, thumbs: thumbs)
                .task(id: engine.dark) {
                    let t = await TodayAlt.thumbs(engine, p.ex.map(\.id))
                    thumbs.merge(t) { _, new in new }
                }
                .padding(.horizontal, 16)
                .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            Button("Neu mischen") { skip = p.ex.map(\.id) }.buttonStyle(PlainLinkStyle())
            Button("Nur eintragen, später starten") { Task { await apply(start: false) } }.buttonStyle(PlainLinkStyle())
            if !p.from.isEmpty { SmallPrint("\(p.from) fällt diese Woche dafür weg.") }
        }
        if failed { SmallPrint("Das hat gerade nicht geklappt. Versuch es bitte noch einmal.") }
    }

    private func build() async {
        busy = true
        defer { busy = false }
        guard let p = await TodayAlt.preview(engine, order, min, skip: skip), !Task.isCancelled else { if !Task.isCancelled { failed = true }; return }
        failed = false
        withAnimation(GlowMotion.swap) { preview = p }
        let t = await TodayAlt.thumbs(engine, p.ex.map(\.id))
        thumbs.merge(t) { _, new in new }
    }

    private func apply(start: Bool) async {
        guard let p = preview else { return }
        busy = true
        defer { busy = false }
        guard await TodayAlt.apply(engine, p.groups, p.min, skip: skip) else { failed = true; return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if start { leave(.train) } else { end() }
    }

    private func end() { if let close { close() } else { dismiss() } }

    // Erst dieses Blatt schließen, dann das nächste öffnen, sonst zeigt iOS keines von beiden
    private func leave(_ to: CeladoRoute.Target) {
        end()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            CeladoRoute.shared.go(to)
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
        guard CeladoAI.on(.plan), s.count <= 400 else { return nil }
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
