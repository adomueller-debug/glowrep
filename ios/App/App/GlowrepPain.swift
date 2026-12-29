import SwiftUI

// MARK: - Beschwerden in eigenen Worten (Jonas 2026-12-15)
// „Schulter zwickt beim Drücken“ → erkannter Bereich, Reha-Übungen dafür, schonendere Varianten für heute.
// Nur Vorschläge: Reha-Bereich und Tausch werden erst nach einem Tipp übernommen. Bei Warnzeichen
// (Unfall, Schwellung, Taubheit …) steht der Hinweis zum Abklären ganz oben. Keine Diagnose.

struct PainResult {
    struct Reha: Identifiable { let id = UUID(); let name: String; let dose: String }
    struct Area: Identifiable { let id: String; let title: String; var on: Bool; let reha: [Reha] }
    struct Load: Identifiable { let id: Int; let ex: String; let name: String; let alt: String?; let altName: String?; let slot: Bool }
    var red = false
    var note = ""
    var areas: [Area] = []
    var load: [Load] = []
}

struct PainSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @StateObject private var rec = VoiceRecorder()
    @State private var spots: [String] = []          // gewählte Stellen (Schlüssel aus painAreas)
    @State private var names: [[String]] = []        // alle Stellen: Schlüssel, Name
    @State private var strength = 0                  // 0 leicht, 1 mittel, 2 stark
    @State private var words = false                 // lieber in eigenen Worten
    @State private var text = ""
    @State private var result: PainResult?
    @State private var busy = false
    @State private var swapped: Set<Int> = []
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if let r = result { output(r) } else { input }
                }
                .padding(16)
                .readableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { rec.stop(); dismiss() } }
            .safeAreaInset(edge: .bottom) {
                Button(result != nil ? "Fertig" : busy ? "Einen Moment" : "Übungen prüfen") {
                    rec.stop()
                    if result != nil { dismiss() } else { Task { await check() } }
                }
                .buttonStyle(NowPrimaryStyle())
                .disabled(result == nil && (busy || current.isEmpty && spots.isEmpty))
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56) }
        .task {
            CeladoAI.warm()
            names = await engine.json("painAreas()") as? [[String]] ?? []
        }
        .onDisappear { rec.stop() }
        .sensoryFeedback(.selection, trigger: spots)
    }

    private var current: String { words ? (rec.listening ? rec.text : text).trimmingCharacters(in: .whitespacesAndNewlines) : "" }
    private func name(_ k: String) -> String { names.first { $0.first == k }?.last ?? "" }
    private func toggle(_ k: String) {
        if let i = spots.firstIndex(of: k) { spots.remove(at: i) } else { spots = Array((spots + [k]).suffix(3)) }
    }

    @ViewBuilder private var input: some View {
        PageSay(fact: "Wo tut es weh?", meaning: "celado zeigt dann, was die Stelle belastet und was heute besser geht.")
        PainBody(spots: spots, tap: toggle)
        FlowLayout(spacing: 8) {
            ForEach(spots, id: \.self) { k in ChoicePill(title: name(k), on: true) { toggle(k) }.accessibilityHint("Entfernt die Stelle") }
            Menu {
                ForEach(names, id: \.self) { n in Button(n.last ?? "") { if !spots.contains(n[0]) { toggle(n[0]) } } }
            } label: {
                Label("Aus Liste wählen", systemImage: "plus").font(.subheadline).foregroundStyle(.primary).fixedSize()
                    .padding(.horizontal, 16).frame(height: 44).background(HomeTile.card, in: Capsule())
            }
            if !words { ChoicePill(title: "In eigenen Worten") { words = true; focus = true } }
        }
        if words { ownWords }
        HomeSectionTitle(text: "Wie stark?")
        Picker("Wie stark?", selection: $strength) {
            Text("Leicht").tag(0)
            Text("Mittel").tag(1)
            Text("Stark").tag(2)
        }
        .modifier(SegmentStyle())
        SmallPrint("Bei starkem oder neuem Schmerz bitte aufhören und ärztlich abklären lassen.")
    }

    @ViewBuilder private var ownWords: some View {
        HStack(alignment: .top, spacing: 10) {
            TextField("Zum Beispiel: Schulter zwickt beim Drücken", text: rec.listening ? $rec.text : $text, axis: .vertical)
                .lineLimit(2...5)
                .focused($focus)
                .padding(.vertical, 11)
            Button {
                if rec.listening { rec.stop(); text = rec.text } else { focus = false; Task { await rec.start(hints: []) } }
            } label: {
                IconSwap(rec.listening) { on in Image(systemName: on ? "stop.fill" : "mic").font(.system(size: 18, weight: .semibold)).foregroundStyle(Glow.ink) }
                    .frame(width: 44, height: 44).background(HomeTile.button, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(TilePress())
            .accessibilityLabel(rec.listening ? "Aufnahme beenden" : "Sprechen")
        }
        .modifier(TileBack(inset: 12))
        .onChange(of: rec.listening) { _, on in if !on && !rec.text.isEmpty { text = rec.text } }
        if let p = rec.problem { SmallPrint(p) }
    }

    @ViewBuilder private func output(_ r: PainResult) -> some View {
        let s = say(r)
        PageSay(fact: s.0, meaning: s.1)
        if r.areas.isEmpty {
            Button("Stelle wählen") { withAnimation(GlowMotion.swap) { result = nil } }.buttonStyle(SoftButtonStyle())
        }
        if !r.load.isEmpty && !r.red {
            RowCard(r.load) { l in
                HStack(spacing: 12) {
                    ExercisePicture(ex: swapped.contains(l.id) ? (l.alt ?? l.ex) : l.ex)
                    if swapped.contains(l.id) {
                        LineRow(title: l.altName ?? l.name, sub: "statt \(l.name)") {
                            Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Glow.ink).accessibilityLabel("Getauscht")
                        }
                    } else {
                        LineRow(title: l.name, sub: l.altName.map { "Sanfter: \($0)" } ?? "") {
                            if let alt = l.alt, l.slot {
                                Button { swap(l.id, alt) } label: { Text("Tauschen").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize().tapTall() }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(l.name) tauschen")
                            }
                        }
                    }
                }
            }
        }
        if !r.areas.isEmpty && !r.red { PainPlanCard(keys: r.areas.map(\.id)) }
        ForEach(r.areas) { a in
            HomeSectionTitle(text: "Gut für \(a.title)")
            if !a.reha.isEmpty {
                RowCard(a.reha) { x in LineRow(title: x.name) { Text(x.dose).foregroundStyle(Glow.sub).font(.subheadline).multilineTextAlignment(.trailing) } }
            }
            if a.on { SmallPrint("Diese Übungen sind schon in deiner Reha.") }
            else if !r.red { Button("Zur Reha hinzufügen") { add(a.id) }.buttonStyle(SoftButtonStyle()) }
        }
        SmallPrint(r.note)
    }

    private func say(_ r: PainResult) -> (String, String) {
        if r.red { return ("Lass das erst abklären.", "Belaste die Stelle nicht, bis eine Ärztin, ein Arzt oder deine Physio darauf geschaut hat.") }
        if r.areas.isEmpty { return ("Diese Stelle kenne ich nicht.", "Tippe sie am Körper an oder nenn den Körperteil.") }
        let n: Int = r.load.count, k: Int = swapped.count
        if n == 0 { return ("Heute belastet nichts diese Stelle.", "Du kannst trainieren wie geplant.") }
        if k > 0 { return (k == 1 ? "Eine Übung ist getauscht." : "\(CountWord.of(k, start: true)) Übungen sind getauscht.", "Das gilt nur für heute.") }
        return (n == 1 ? "Eine Übung belastet die Stelle." : "\(CountWord.of(n, start: true)) Übungen belasten die Stelle.", "Eine geführte Variante ist meist angenehmer.")
    }

    private func check() async {
        let t = current
        guard !t.isEmpty || !spots.isEmpty else { return }
        if words { text = t }
        busy = true
        defer { busy = false }
        // Angetippte Stellen zählen immer, Worte ergänzen sie. „Stark“ heißt: erst abklären.
        let ai: [String: Any]? = t.isEmpty ? nil : await CeladoAI.pain(t, areas: names)
        let hint: [String: Any] = ["keys": spots + (ai?["keys"] as? [String] ?? []), "red": strength == 2 || ai?["red"] as? Bool == true]
        let aiJS = Optional(hint).flatMap { safeJSONData($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        guard let o = await engine.json("painResolve(\(jsString(t)),\(aiJS))") as? [String: Any] else { return }
        var r = PainResult(red: o["red"] as? Bool ?? false, note: o["note"] as? String ?? "")
        r.areas = (o["areas"] as? [[String: Any]] ?? []).map { a in
            PainResult.Area(id: a["k"] as? String ?? "", title: a["t"] as? String ?? "", on: a["on"] as? Bool ?? false,
                            reha: (a["reha"] as? [[String: Any]] ?? []).map { PainResult.Reha(name: $0["n"] as? String ?? "", dose: $0["dose"] as? String ?? "") })
        }
        r.load = (o["load"] as? [[String: Any]] ?? []).map { l in
            PainResult.Load(id: (l["i"] as? NSNumber)?.intValue ?? 0, ex: l["ex"] as? String ?? "", name: l["n"] as? String ?? "",
                            alt: l["alt"] as? String, altName: l["altN"] as? String, slot: l["slot"] as? Bool ?? false)
        }
        withAnimation(GlowMotion.swap) { result = r }
    }

    private func add(_ k: String) {
        engine.js("painAddArea(\(jsString(k)))")
        if let i = result?.areas.firstIndex(where: { $0.id == k }) { withAnimation(GlowMotion.swap) { result?.areas[i].on = true } }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        engine.dataRev += 1
    }

    private func swap(_ i: Int, _ id: String) {
        engine.js("painSwap(\(i),\(jsString(id)))")
        withAnimation(GlowMotion.swap) { _ = swapped.insert(i) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        engine.dataRev += 1
    }
}

// Was celado im Trainingsplan tauschen würde (Jonas 2026-12-28: „Vorschlagen, ich entscheide“).
// Der Plan ändert sich erst mit dem Tipp auf „Tauschen“, „Zurück“ stellt die alte Übung wieder her. Rechnet GW_PAINPLAN in index.html.
struct PainPlanCard: View {
    let keys: [String]
    var body: some View {
        PlanSwapCard(expr: "GW_PAINPLAN.list([\(keys.sorted().map { jsString($0) }.joined(separator: ","))])", gear: false)
    }
}

// Vorschläge zum Tauschen im Plan: bei Beschwerden und für Geräte, die im Studio fehlen
struct PlanSwapCard: View {
    let expr: String
    let gear: Bool
    var rev = 0                 // zählt hoch, wenn neu gerechnet werden soll
    @EnvironmentObject var engine: GlowrepEngine
    @State private var rows: [Tip] = []
    @State private var hit = 0          // Übungen im Plan, die eine der Stellen belasten
    @State private var plan = false
    @State private var done: Set<String> = []

    struct Tip: Identifiable { let id: String; let name: String; let alt: String; let altName: String; let days: String }

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            if plan, !gear || hit > 0 {
                HomeSectionTitle(text: gear ? "Ohne Gerät im Plan" : "In deinem Trainingsplan")
                if !rows.isEmpty { RowCard(rows) { t in row(t) } }
                SmallPrint(note)
            }
        }
        .task(id: "\(rev)|\(expr)") { await load() }
    }

    private func row(_ t: Tip) -> some View {
        let on: Bool = done.contains(t.id)
        return HStack(spacing: 12) {
            ExercisePicture(ex: on ? t.alt : t.id)
            LineRow(title: on ? t.altName : t.name, sub: on ? "Ersetzt: \(t.name)" : "\(gear ? "Ähnlich" : "Sanfter"): \(t.altName)\n\(t.days)") {
                Button { on ? back(t) : swap(t) } label: {
                    Text(on ? "Zurück" : "Tauschen").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize().tapTall()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(on ? "\(t.altName) wieder durch \(t.name) ersetzen" : "\(t.name) im Trainingsplan tauschen")
            }
        }
    }

    private var note: String {
        if gear {
            let open: Int = hit - rows.count
            let more: String = open == 0 ? "" : open == 1 ? "Für eine Übung kenne ich nichts Ähnliches. " : "Für \(CountWord.of(open)) Übungen kenne ich nichts Ähnliches. "
            return more + (rows.isEmpty ? "Tausche sie beim nächsten Training selbst." : "Dein Plan ändert sich erst, wenn du auf „Tauschen“ tippst.")
        }
        if hit == 0 { return "Keine Übung in deinem Plan belastet das stark." }
        let rest: Int = hit - rows.count
        if rows.isEmpty { return hit == 1 ? "Eine Übung belastet das, eine sanftere kenne ich dafür nicht. Nimm weniger Gewicht oder lass sie aus." : "\(CountWord.of(hit, start: true)) Übungen belasten das, sanftere kenne ich dafür nicht. Nimm weniger Gewicht oder lass sie aus." }
        let base = "celado ändert deinen Plan erst, wenn du auf „Tauschen“ tippst. Es gilt dann ab jetzt."
        if rest == 0 { return base }
        return base + (rest == 1 ? " Eine weitere Übung belastet das auch, dafür kenne ich keine sanftere." : " \(CountWord.of(rest, start: true)) weitere Übungen belasten das auch, dafür kenne ich keine sanfteren.")
    }

    private func load() async {
        guard let o = await engine.json(expr) as? [String: Any], !Task.isCancelled else { return }
        let items: [[String: Any]] = o["items"] as? [[String: Any]] ?? []
        rows = items.map { i in
            Tip(id: i["ex"] as? String ?? "", name: i["n"] as? String ?? "", alt: i["alt"] as? String ?? "", altName: i["altN"] as? String ?? "", days: i["days"] as? String ?? "")
        }
        hit = (o["hit"] as? NSNumber)?.intValue ?? 0
        plan = o["plan"] as? Bool ?? false
        done = []
    }

    private func swap(_ t: Tip) {
        engine.js("GW_PAINPLAN.swap(\(jsString(t.id)),\(jsString(t.alt)))")
        withAnimation(GlowMotion.swap) { _ = done.insert(t.id) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        engine.dataRev += 1
    }

    private func back(_ t: Tip) {
        engine.js("GW_PAINPLAN.undo(\(jsString(t.alt)))")
        withAnimation(GlowMotion.swap) { _ = done.remove(t.id) }
        engine.dataRev += 1
    }
}

// Körper von vorn und hinten zum Antippen. Der Tipp sucht die nächste Stelle, Lagen in Anteilen des Bilds (mr_<m|w>_body_base).
struct PainBody: View {
    let spots: [String]
    let tap: (String) -> Void
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    private static let ratio: CGFloat = 800.0 / 1040.0
    // Schlüssel aus REHA (index.html)
    private static let map: [(String, CGFloat, CGFloat)] = [
        ("shoulder", 0.10, 0.21), ("shoulder", 0.40, 0.21), ("chest", 0.19, 0.245), ("chest", 0.31, 0.245), ("abs", 0.25, 0.37),
        ("biceps", 0.09, 0.30), ("biceps", 0.41, 0.30), ("elbowm", 0.07, 0.365), ("elbowm", 0.435, 0.365), ("wrist", 0.05, 0.48), ("wrist", 0.455, 0.48),
        ("hand", 0.05, 0.56), ("hand", 0.455, 0.56), ("hipflex", 0.185, 0.46), ("hipflex", 0.315, 0.46), ("groin", 0.25, 0.51),
        ("quad", 0.17, 0.59), ("quad", 0.33, 0.59), ("knee", 0.15, 0.70), ("knee", 0.35, 0.70), ("shin", 0.12, 0.82), ("shin", 0.38, 0.82),
        ("ankle", 0.105, 0.92), ("ankle", 0.395, 0.92), ("foot", 0.10, 0.97), ("foot", 0.40, 0.97),
        ("neck", 0.75, 0.145), ("upback", 0.75, 0.26), ("back", 0.75, 0.40), ("shoulder", 0.60, 0.21), ("shoulder", 0.90, 0.21),
        ("triceps", 0.58, 0.29), ("triceps", 0.92, 0.29), ("elbowl", 0.56, 0.365), ("elbowl", 0.94, 0.365), ("wrist", 0.55, 0.48), ("wrist", 0.95, 0.48),
        ("hand", 0.55, 0.56), ("hand", 0.95, 0.56), ("hip", 0.685, 0.47), ("hip", 0.815, 0.47), ("ham", 0.67, 0.59), ("ham", 0.83, 0.59),
        ("calf", 0.63, 0.79), ("calf", 0.87, 0.79), ("foot", 0.61, 0.96), ("foot", 0.89, 0.96),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("mr_\(MuscleFigure.resolve(figure))_body_base").resizable().aspectRatio(Self.ratio, contentMode: .fit)
                .overlay { GeometryReader { g in marks(g.size) } }
                .frame(maxWidth: .infinity).frame(height: 330)
                .padding(.vertical, 10)
                .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
            Text("Tippe auf die Stelle").font(.subheadline).foregroundStyle(Glow.sub).padding(.horizontal, 10).padding(.vertical, 12)
        }
        .modifier(TileBack(inset: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Körper zum Antippen. Mit VoiceOver geht es einfacher über „Aus Liste wählen“.")
    }

    private func marks(_ s: CGSize) -> some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in
                    let hit = Self.map.min { Self.far($0, v.location, s) < Self.far($1, v.location, s) }
                    if let h = hit, Self.far(h, v.location, s) < s.width * 0.14 { tap(h.0) }
                })
            ForEach(Array(Self.map.enumerated()), id: \.offset) { _, m in
                if spots.contains(m.0) {
                    Circle().fill(Glow.ink.opacity(0.35)).overlay(Circle().strokeBorder(Glow.ink, lineWidth: 2))
                        .frame(width: 26, height: 26)
                        .position(x: m.1 * s.width, y: m.2 * s.height)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private static func far(_ m: (String, CGFloat, CGFloat), _ p: CGPoint, _ s: CGSize) -> CGFloat { hypot(m.1 * s.width - p.x, m.2 * s.height - p.y) }
}
