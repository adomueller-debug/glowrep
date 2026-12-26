import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Plan mit celado erstellen (Jonas 2026-12-20)
// Zusätzlich zum Assistenten (eine Frage pro Bildschirm) kann man den Plan jederzeit auf der Plan-Seite
// im Gespräch mit celado bauen. Dieselben 7 Antworten, dieselbe Baukasten-Logik (window.GW_BK in index.html).
// Antworten per Tippen auf Vorschläge oder in eigenen Worten. Eigene Worte versteht Apples Modell auf dem
// iPhone (feste Auswahllisten, nichts frei erfunden); ohne Apple Intelligence hilft eine einfache Wort-Erkennung.

struct PlanOpt: Hashable { let id: String; let label: String }

enum PlanQ: String, CaseIterable {
    case goal, exp, days, min, place, eq, focus

    var question: String {
        switch self {
        case .goal: return "Was willst du vor allem erreichen?"
        case .exp: return "Wie viel Erfahrung hast du mit Gewichten?"
        case .days: return "Wie oft pro Woche willst du trainieren?"
        case .min: return "Wie viel Zeit hast du pro Training?"
        case .place: return "Wo trainierst du?"
        case .eq: return "Womit trainierst du am liebsten? Mehreres geht."
        case .focus: return "Soll ein Bereich mehr bekommen?"
        }
    }

    var topic: String {
        switch self {
        case .goal: return "Ziel"
        case .exp: return "Erfahrung"
        case .days: return "Tage"
        case .min: return "Zeit"
        case .place: return "Ort"
        case .eq: return "Geräte"
        case .focus: return "Schwerpunkt"
        }
    }

    // gleiche Werte und Texte wie BK_GOALS, BK_XP, BK_PLACES, BK_EQS, BK_FOCI in index.html
    var options: [PlanOpt] {
        switch self {
        case .goal: return [PlanOpt(id: "muscle", label: "Muskeln aufbauen"), PlanOpt(id: "strength", label: "Stärker werden"), PlanOpt(id: "fat", label: "Abnehmen und straffen"), PlanOpt(id: "fit", label: "Fit und ausdauernd"), PlanOpt(id: "health", label: "Gesund und beweglich")]
        case .exp: return [PlanOpt(id: "1", label: "Ganz neu"), PlanOpt(id: "2", label: "Ein paar Monate"), PlanOpt(id: "3", label: "1 bis 3 Jahre"), PlanOpt(id: "4", label: "Länger als 3 Jahre")]
        case .days: return (2...6).map { PlanOpt(id: "\($0)", label: "\($0)-mal") }
        case .min: return [PlanOpt(id: "20", label: "20 Minuten"), PlanOpt(id: "30", label: "30 Minuten"), PlanOpt(id: "45", label: "45 Minuten"), PlanOpt(id: "60", label: "60 Minuten"), PlanOpt(id: "75", label: "75 Minuten oder mehr")]
        case .place: return [PlanOpt(id: "gym", label: "Fitnessstudio"), PlanOpt(id: "homedb", label: "Zuhause mit Hanteln"), PlanOpt(id: "homebw", label: "Zuhause ohne Geräte"), PlanOpt(id: "out", label: "Draußen")]
        case .eq: return [PlanOpt(id: "free", label: "Freie Gewichte"), PlanOpt(id: "machine", label: "Maschinen"), PlanOpt(id: "cable", label: "Kabelzug"), PlanOpt(id: "kb", label: "Kettlebell"), PlanOpt(id: "bw", label: "Eigengewicht"), PlanOpt(id: "any", label: "Egal, misch es")]
        case .focus: return [PlanOpt(id: "bal", label: "Alles gleich"), PlanOpt(id: "lower", label: "Beine und Po"), PlanOpt(id: "upper", label: "Oberkörper"), PlanOpt(id: "arms", label: "Arme und Schultern"), PlanOpt(id: "core", label: "Bauch und Rücken")]
        }
    }

    func label(_ id: String) -> String { options.first { $0.id == id }?.label ?? id }
}

struct PlanAnswers {
    var goal = "muscle", exp = 2, days: [Int] = [1, 3, 5], min = 60, place = "gym", eq: [String] = [], focus = "bal"
    var split = "auto", load = "std", ss = true

    var noEq: Bool { place == "homebw" || place == "out" }

    func value(_ q: PlanQ) -> [String] {
        switch q {
        case .goal: return [goal]
        case .exp: return ["\(exp)"]
        case .days: return ["\(days.count)"]
        case .min: return ["\(min)"]
        case .place: return [place]
        case .eq: return eq.isEmpty ? ["any"] : eq
        case .focus: return [focus]
        }
    }

    // Wochentage zu einer Anzahl: bisherige Tage behalten, wenn die Zahl passt, sonst übliche Verteilung mit Pausentagen
    static func weekdays(_ n: Int, keep: [Int]) -> [Int] {
        if keep.count == n { return keep }
        switch n {
        case 2: return [1, 4]
        case 3: return [1, 3, 5]
        case 4: return [1, 2, 4, 5]
        case 5: return [1, 2, 3, 5, 6]
        default: return [1, 2, 3, 4, 5, 6]
        }
    }

    var js: String {
        let o: [String: Any] = ["goal": goal, "exp": exp, "days": days, "min": min, "place": place, "eq": noEq ? ["bw"] : eq,
                                "focus": focus, "split": split, "load": load, "ss": ss]
        guard let d = safeJSONData(o), let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }
}

struct PlanPreview {
    struct Day: Identifiable { let id = UUID(); let day: String; let title: String; let n: Int; let min: Int; let ex: [String] }
    var title = "", goal = "", style = "", reps = "", rest = 0, perWeek = 0, why = ""
    var days: [Day] = []
    // „Mehr zu deinem Plan“: Fachbegriffe wie Hypertrophie nur hier (Jonas 2026-12-20)
    struct InfoType: Identifiable { let id = UUID(); let t: String; let d: String; let on: Bool }
    var infoRows: [(String, String)] = []
    var types: [InfoType] = []
    var src = ""

    init?(_ o: [String: Any]?) {
        guard let o, let t = o["title"] as? String else { return nil }
        title = t
        goal = o["goal"] as? String ?? ""
        style = o["style"] as? String ?? ""
        reps = o["reps"] as? String ?? ""
        rest = (o["rest"] as? NSNumber)?.intValue ?? 0
        perWeek = (o["perWeek"] as? NSNumber)?.intValue ?? 0
        why = o["why"] as? String ?? ""
        days = (o["days"] as? [[String: Any]] ?? []).map {
            Day(day: $0["day"] as? String ?? "", title: $0["title"] as? String ?? "",
                n: ($0["n"] as? NSNumber)?.intValue ?? 0, min: ($0["min"] as? NSNumber)?.intValue ?? 0,
                ex: $0["ex"] as? [String] ?? [])
        }
        if let info = o["info"] as? [String: Any] {
            infoRows = (info["rows"] as? [[String]] ?? []).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil }
            types = (info["types"] as? [[String: Any]] ?? []).map {
                InfoType(t: $0["t"] as? String ?? "", d: $0["d"] as? String ?? "", on: $0["on"] as? Bool ?? false)
            }
            src = info["src"] as? String ?? ""
        }
    }

    var restText: String { rest >= 60 && rest % 60 == 0 ? "\(rest / 60) Minuten Pause" : "\(rest)\u{00A0}s Pause" }
}

struct PlanChatMsg: Identifiable {
    enum Kind { case celado, me, plan }
    let id = UUID()
    let kind: Kind
    var text = ""
    var plan: PlanPreview? = nil
}

struct PlanChatSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var msgs: [PlanChatMsg] = []
    @State private var a = PlanAnswers()
    @State private var keepDays: [Int] = []
    @State private var done: Set<PlanQ> = []
    @State private var ask: PlanQ? = nil
    @State private var multi: Set<String> = []
    @State private var stage = 0          // 0 Fragen, 1 Vorschlag steht, 2 übernommen
    @State private var only = false        // nur eine Antwort ändern, danach gleich wieder der Vorschlag
    @State private var text = ""
    @State private var busy = false
    @State private var loaded = false
    @State private var moved: String?     // gerade verschobener Tag: Ausdruck zum Zurücknehmen
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(msgs) { m in bubble(m).id(m.id) }
                        if busy {
                            HStack(spacing: 10) { ProgressView(); Text("celado stellt deinen Plan zusammen").foregroundStyle(.secondary) }
                        }
                        answers.id("answers")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .readableWidth()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: msgs.count) { _, _ in
                    withAnimation(.smooth) { proxy.scrollTo("answers", anchor: .bottom) }
                }
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Plan mit celado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
                if stage < 2 && !msgs.isEmpty {
                    ToolbarItem(placement: .cancellationAction) { Button("Neu") { start(again: true) }.accessibilityLabel("Gespräch neu beginnen") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if stage < 2 {
                    HStack(spacing: 10) {
                        TextField("In eigenen Worten", text: $text, axis: .vertical)
                            .lineLimit(1...3)
                            .focused($typing)
                            .submitLabel(.send)
                            .onSubmit { Task { await understand() } }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                        Button { Task { await understand() } } label: {
                            Image(systemName: "arrow.up").font(.headline).frame(width: 30, height: 30)
                        }
                        .glowStyle(prominent: true)
                        .buttonBorderShape(.circle)
                        .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel("Senden")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.bar)
                }
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            await load()
            start(again: false)
        }
        .sensoryFeedback(.selection, trigger: msgs.count)
    }

    // MARK: Ansicht

    @ViewBuilder private func bubble(_ m: PlanChatMsg) -> some View {
        switch m.kind {
        case .celado:
            // die offene Frage groß und schwarz, frühere leise
            PageSay(fact: m.id == msgs.last(where: { $0.kind == .celado })?.id ? m.text : "", meaning: m.id == msgs.last(where: { $0.kind == .celado })?.id ? "" : m.text, size: 24)
        case .me:
            HStack {
                Spacer(minLength: 48)
                Text(m.text).font(.body)
                    .foregroundStyle(Glow.onInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Glow.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case .plan:
            if let p = m.plan { planCard(p) }
        }
    }

    @ViewBuilder private func planCard(_ p: PlanPreview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.title3.weight(.semibold))
                Text([p.goal, p.style].filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text("\(p.reps) Wiederholungen, \(p.restText)\(p.perWeek > 0 ? ", \(p.perWeek) Sätze pro Muskel und Woche" : "").")
                .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            if !p.why.isEmpty {
                Text(p.why).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                ForEach(Array(p.days.enumerated()), id: \.element.id) { i, d in
                    if i > 0 { Divider() }
                    HStack(alignment: .top, spacing: 12) {
                        RowPicture(name: TrainingPicture.image(d.title), size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.title).font(.body.weight(.semibold))
                            Text("\(d.day), \(HomeDuration.short(d.min))").font(.footnote).foregroundStyle(.secondary)
                            Text(d.ex.isEmpty ? "Noch keine Übungen" : d.ex.joined(separator: ", "))
                                .font(.footnote).foregroundStyle(.secondary).padding(.top, 2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                }
            }
        }
        .modifier(TileBack())
        if !p.infoRows.isEmpty { PlanInfoFold(p: p) }
    }

    private func chip(_ title: String, on: Bool = false, prominent: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)).accessibilityHidden(true) }
                Text(title).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(prominent || on ? Glow.onInk : Color.primary)
            .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 44)
            .background(prominent || on ? Glow.ink : HomeTile.card, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var answers: some View {
        if busy {
            EmptyView()
        } else if let back = moved {
            FlowLayout(spacing: 8) {
                chip("Fertig", prominent: true) { dismiss() }
                chip("Rückgängig") { Task { await undoMove(back) } }
                chip("Plan neu zusammenstellen") { moved = nil; me("Plan neu zusammenstellen"); done = []; stage = 0; only = false; next() }
            }
        } else if let q = ask {
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 8) {
                    if q == .eq {
                        ForEach(q.options, id: \.id) { o in
                            chip(o.label, on: multi.contains(o.id)) { toggleEq(o.id) }
                        }
                    } else {
                        ForEach(q.options, id: \.id) { o in
                            chip(o.label, on: (hasPlan || only) && a.value(q).contains(o.id)) { pick(q, o.id) }
                        }
                    }
                }
                if q == .eq {
                    chip("Weiter", prominent: true) { pickEq() }.disabled(multi.isEmpty)
                }
            }
        } else if stage == 1 {
            FlowLayout(spacing: 8) {
                chip("Plan übernehmen", prominent: true) { Task { await apply() } }
                chip("Etwas ändern") { changeWhat() }
            }
        } else if stage == 3 {
            FlowLayout(spacing: 8) {
                ForEach(PlanQ.allCases.filter { !($0 == .eq && a.noEq) }, id: \.self) { q in
                    chip(q.topic) { reask(q) }
                }
            }
        } else if stage == 2 {
            chip("Fertig", prominent: true) { dismiss() }
        }
    }

    // MARK: Ablauf

    @State private var hasPlan = false

    private func load() async {
        guard let o = await engine.json("GW_BK.get()") as? [String: Any] else { return }
        if let v = o["goal"] as? String { a.goal = v }
        if let v = (o["exp"] as? NSNumber)?.intValue { a.exp = v }
        if let v = o["days"] as? [NSNumber], !v.isEmpty { a.days = v.map(\.intValue); keepDays = a.days }
        if let v = (o["min"] as? NSNumber)?.intValue { a.min = v }
        if let v = o["place"] as? String { a.place = v }
        if let v = o["eq"] as? [String] { a.eq = v }
        if let v = o["focus"] as? String { a.focus = v }
        if let v = o["split"] as? String { a.split = v }
        if let v = o["load"] as? String { a.load = v }
        if let v = o["ss"] as? Bool { a.ss = v }
        hasPlan = o["has"] as? Bool ?? false
    }

    private func say(_ s: String) { withAnimation(.smooth) { msgs.append(PlanChatMsg(kind: .celado, text: s)) } }
    private func me(_ s: String) { withAnimation(.smooth) { msgs.append(PlanChatMsg(kind: .me, text: s)) } }

    private func start(again: Bool) {
        msgs = []; done = []; stage = 0; only = false; text = ""; moved = nil
        say(hasPlan
            ? "Lass uns deinen Plan neu zusammenstellen. Ich frage kurz ein paar Dinge. Deine bisherigen Antworten sind markiert. Du kannst auch einfach schreiben, zum Beispiel „Mittwoch auf Dienstag legen“."
            : "Ich stelle dir deinen Plan zusammen. Ein paar kurze Fragen, oder schreib einfach in eigenen Worten, was du willst.")
        next()
    }

    private func next() {
        if only || PlanQ.allCases.allSatisfy({ done.contains($0) }) {
            only = false
            Task { await showPlan() }
            return
        }
        guard let q = PlanQ.allCases.first(where: { !done.contains($0) }) else { return }
        if q == .eq { multi = Set(a.eq.isEmpty ? ["any"] : a.eq) }
        ask = q
        say(q == .days && !keepDays.isEmpty ? q.question + " Die Tage kannst du danach auf der Plan-Seite verschieben." : q.question)
    }

    private func set(_ q: PlanQ, _ id: String) {
        switch q {
        case .goal: a.goal = id
        case .exp: a.exp = Int(id) ?? a.exp
        case .days: a.days = PlanAnswers.weekdays(Int(id) ?? 3, keep: keepDays)
        case .min: a.min = Int(id) ?? a.min
        case .place:
            a.place = id
            if a.noEq { a.eq = ["bw"]; done.insert(.eq) } else if a.eq == ["bw"] { a.eq = []; done.remove(.eq) }
        case .eq: a.eq = id == "any" ? [] : [id]
        case .focus: a.focus = id
        }
        done.insert(q)
    }

    private func pick(_ q: PlanQ, _ id: String) {
        ask = nil
        me(q.label(id))
        set(q, id)
        next()
    }

    private func toggleEq(_ id: String) {
        if id == "any" { multi = ["any"]; return }
        multi.remove("any")
        if multi.contains(id) { multi.remove(id) } else { multi.insert(id) }
    }

    private func pickEq() {
        ask = nil
        let ids = PlanQ.eq.options.map(\.id).filter { multi.contains($0) }
        me(ids.map { PlanQ.eq.label($0) }.joined(separator: ", "))
        a.eq = ids.contains("any") ? [] : ids
        done.insert(.eq)
        next()
    }

    private func showPlan() async {
        ask = nil
        busy = true
        let o = await engine.json("GW_BK.preview(\(a.js))") as? [String: Any]
        busy = false
        guard let p = PlanPreview(o) else {
            say("Das hat gerade nicht geklappt. Versuch es bitte noch einmal.")
            stage = 1
            return
        }
        say("So würde ich dein Training aufbauen:")
        withAnimation(.smooth) { msgs.append(PlanChatMsg(kind: .plan, plan: p)) }
        stage = 1
    }

    private func changeWhat() {
        me("Etwas ändern")
        say("Was möchtest du ändern?")
        stage = 3
    }

    private func reask(_ q: PlanQ) {
        me(q.topic)
        stage = 0
        only = true
        done.remove(q)
        if q == .eq { multi = Set(a.eq.isEmpty ? ["any"] : a.eq) }
        ask = q
        say(q.question)
    }

    private func apply() async {
        guard !busy else { return } // doppeltes Tippen: nur einmal übernehmen
        me("Plan übernehmen")
        busy = true
        let ok = await engine.json("GW_BK.apply(\(a.js))") as? Bool ?? false
        busy = false
        if ok {
            stage = 2
            say("Fertig. Dein neuer Plan steht auf der Plan-Seite. Deine bisherigen Trainings und Gewichte bleiben gespeichert.")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            say("Das hat gerade nicht geklappt. Versuch es bitte noch einmal.")
        }
    }

    private func undoMove(_ back: String) async {
        me("Rückgängig")
        _ = await engine.json(back)
        moved = nil
        say("Alles ist wieder wie vorher. Was möchtest du ändern?")
    }

    // MARK: Eigene Worte

    private func understand() async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !busy else { return }
        text = ""
        typing = false
        me(t)
        let wasAsking = ask
        ask = nil
        // „Training von Mittwoch auf Dienstag legen“: direkt ausführen, kein neuer Plan (Test neuer Nutzer 2026-12-26)
        if let o = await engine.json("GW_PLAN.wishDo(\(jsString(t)))") as? [String: Any], let answer = o["say"] as? String {
            say(answer)
            if o["ok"] as? Bool == true {
                func n(_ k: String) -> Int { (o[k] as? NSNumber)?.intValue ?? 0 }
                if let from = o["from"] as? String { moved = "GW_PLAN.undo(\(jsString(from)))" } else { moved = "GW_PLAN.moveBase(\(n("b")),\(n("a")))" }
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                ask = wasAsking
            }
            return
        }
        moved = nil
        busy = true
        var got = PlanChatWords.parse(t)
        if let ai = await PlanChatWords.ai(t) { got.merge(ai) { _, new in new } }
        busy = false
        // Zahl allein („3“) passt zur offenen Frage
        if got.isEmpty, let q = wasAsking, let n = Int(t), q == .days || q == .min || q == .exp {
            got[q] = [q == .min ? PlanChatWords.nearestMin(n) : "\(min(max(n, q == .days ? 2 : 1), q == .days ? 6 : 4))"]
        }
        guard !got.isEmpty else {
            say("Das habe ich nicht ganz verstanden. Tipp einfach eine der Antworten an.")
            ask = wasAsking
            if wasAsking == nil && stage == 0 { next() }
            return
        }
        var heard: [String] = []
        for q in PlanQ.allCases {
            guard let v = got[q], let first = v.first else { continue }
            if q == .eq {
                a.eq = v.contains("any") ? [] : v
                done.insert(.eq)
                heard.append(v.map { q.label($0) }.joined(separator: ", "))
            } else {
                set(q, first)
                heard.append(q == .days ? "\(first)-mal pro Woche" : q.label(first))
            }
        }
        say("Verstanden: " + heard.joined(separator: ", ") + ".")
        if stage == 1 || stage == 3 { stage = 0; only = true }
        next()
    }
}

// Wort-Erkennung ohne Modell und Modell-Auswahl mit festen Listen
enum PlanChatWords {
    static func nearestMin(_ n: Int) -> String { "\([20, 30, 45, 60, 75].min { abs($0 - n) < abs($1 - n) } ?? 60)" }

    static func parse(_ s: String) -> [PlanQ: [String]] {
        let t = s.lowercased()
        func has(_ w: [String]) -> Bool { w.contains { t.contains($0) } }
        var o: [PlanQ: [String]] = [:]
        if has(["abnehm", "fett", "straff", "schlank", "kilo verlieren", "gewicht verlieren"]) { o[.goal] = ["fat"] }
        else if has(["stärker", "kraft", "schwerer heben"]) { o[.goal] = ["strength"] }
        else if has(["muskel", "masse", "aufbau"]) { o[.goal] = ["muscle"] }
        else if has(["ausdauer", "kondition", "fitter", "fit werden", "fit bleiben"]) { o[.goal] = ["fit"] }
        else if has(["gesund", "beweglich", "alltag", "rückenschmerz"]) { o[.goal] = ["health"] }
        if has(["anfänger", "noch nie", "ganz neu", "einsteiger"]) { o[.exp] = ["1"] }
        else if has(["paar monate", "seit monaten", "wieder ein"]) { o[.exp] = ["2"] }
        else if has(["fortgeschritten", "seit jahren", "lange dabei", "erfahren"]) { o[.exp] = ["4"] }
        if let m = t.range(of: #"(\d)\s*(x|mal|tage|-mal)"#, options: .regularExpression),
           let n = Int(t[m].prefix { $0.isNumber }), (2...6).contains(n) { o[.days] = ["\(n)"] }
        if let m = t.range(of: #"(\d{2,3})\s*(min|minuten)"#, options: .regularExpression),
           let n = Int(t[m].prefix { $0.isNumber }) { o[.min] = [nearestMin(n)] }
        else if has(["stunde"]) && !has(["halbe stunde"]) { o[.min] = ["60"] }
        else if has(["halbe stunde"]) { o[.min] = ["30"] }
        if has(["zuhause", "zu hause", "daheim", "wohnzimmer"]) { o[.place] = has(["ohne", "keine geräte", "nichts"]) ? ["homebw"] : ["homedb"] }
        else if has(["studio", "gym", "fitnessstudio"]) { o[.place] = ["gym"] }
        else if has(["draußen", "park", "outdoor"]) { o[.place] = ["out"] }
        var eq: [String] = []
        if has(["kettlebell"]) { eq.append("kb") }
        if has(["maschine", "geräte im studio"]) { eq.append("machine") }
        if has(["kabel"]) { eq.append("cable") }
        if has(["hantel", "freie gewichte", "langhantel", "kurzhantel"]) && !has(["ohne hantel"]) { eq.append("free") }
        if has(["eigengewicht", "körpergewicht", "calisthenics"]) { eq.append("bw") }
        if !eq.isEmpty { o[.eq] = eq }
        if has(["beine", "bein ", "po ", "po,", "po.", "hintern", "glute"]) || t.hasSuffix(" po") { o[.focus] = ["lower"] }
        else if has(["oberkörper", "brust", "breiter"]) { o[.focus] = ["upper"] }
        else if has(["arme", "bizeps", "schultern"]) { o[.focus] = ["arms"] }
        else if has(["bauch", "rumpf", "core", "sixpack"]) { o[.focus] = ["core"] }
        return o
    }

    // Apples Modell: füllt nur Listen mit erlaubten Werten. nil = kein Modell oder Fehler.
    static func ai(_ s: String) async -> [PlanQ: [String]]? {
        guard CeladoAI.on(.plan), s.count <= 500 else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = CeladoAI.session(instructions: """
            Eine Person beschreibt, wie sie trainieren möchte. Ordne ihre Worte festen Auswahllisten zu. \
            Lass eine Liste leer, wenn die Person dazu nichts sagt. Erfinde nichts.
            """)
            let qs: [PlanQ] = [.goal, .exp, .days, .min, .place, .eq, .focus]
            let desc: [PlanQ: String] = [
                .goal: "Hauptziel, nur wenn genannt", .exp: "Erfahrung mit Krafttraining, nur wenn genannt",
                .days: "Trainingstage pro Woche, nur wenn genannt", .min: "Minuten pro Training, nur wenn genannt",
                .place: "Trainingsort, nur wenn genannt", .eq: "Lieblingsgeräte, nur wenn genannt",
                .focus: "Körperbereich, der mehr bekommen soll, nur wenn genannt"]
            let lists = qs.map { q in (name: q.rawValue, desc: desc[q] ?? "", from: q.options.map(\.label), max: q == .eq ? 5 : 1) }
            do {
                let c = try await CeladoAI.choose(session, prompt: s, lists: lists)
                var o: [PlanQ: [String]] = [:]
                for q in qs {
                    let ids = (c.lists[q.rawValue] ?? []).compactMap { l in q.options.first { $0.label == l }?.id }
                    if !ids.isEmpty { o[q] = ids }
                }
                return o
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

// MARK: - „Plan wird erstellt“ nach den 7 Fragen (Entwurf A, Jonas 2026-12-20)
// Deine Antworten als Kapseln, darunter hakt celado Schritt für Schritt ab und zeigt jedes Ergebnis
// (Trainingsart, Aufteilung, Übungen, Zeit, Sätze pro Muskel). Daten aus index.html bkGenData(),
// am Ende (oder beim Antippen) ruft iOS window.bkGenDone(), dann zeigt die Web-App das Ergebnis.
struct PlanBuildRun: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var shown = 0          // wie viele Schritte abgehakt sind
    @State private var finished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var chips: [String] { node.strings("chips") }
    private var steps: [(String, String)] {
        (node.raw["steps"] as? [[Any]] ?? []).compactMap { s in
            guard s.count >= 2, let t = s[0] as? String, let v = s[1] as? String else { return nil }
            return (t, v)
        }
    }
    private var per: Double { ((node.num("dur") ?? 3800) / 1000) / Double(max(1, steps.count + 1)) }
    private var done: Bool { shown >= steps.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageSay(fact: done ? "Dein Plan steht." : "celado baut deinen Plan.", meaning: done ? "" : "Aus deinen Antworten.")
                    .animation(.smooth, value: done)
                FlowLayout(spacing: 7) {
                    ForEach(Array(chips.enumerated()), id: \.offset) { _, c in
                        Text(c).font(done || shown > 0 ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                            .foregroundStyle(shown > 0 ? Glow.ink : Color.primary)
                            .padding(.horizontal, shown > 0 ? 9 : 12).padding(.vertical, shown > 0 ? 5 : 8)
                            .background(shown > 0 ? AnyShapeStyle(HomeTile.button) : AnyShapeStyle(HomeTile.card), in: Capsule())
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.45), value: shown > 0)
                VStack(spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, st in
                        if i > 0 { Divider().padding(.leading, 36) }
                        row(i, st.0, st.1)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Glow.bg.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture { finish() }   // Antippen überspringt
        .accessibilityAction(named: "Überspringen") { finish() }
        .task {
            for i in 1...max(1, steps.count) {
                try? await Task.sleep(nanoseconds: UInt64(per * 1_000_000_000))
                guard !finished else { return }
                withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.4)) { shown = i }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            finish()
        }
    }

    @ViewBuilder private func row(_ i: Int, _ title: String, _ value: String) -> some View {
        let ok = i < shown, run = i == shown && !finished
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                if ok {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Glow.ink)
                        .transition(.scale.combined(with: .opacity))
                } else if run {
                    ProgressView().controlSize(.small)
                } else {
                    Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 2)
                }
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(ok || run ? Color.primary : Color.secondary)
                Text(ok ? value : run ? "wird berechnet …" : " ")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        shown = steps.count
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { engine.js("window.bkGenDone&&bkGenDone()") }
    }
}

// Aufklappbar unter dem Plan-Vorschlag: Werte des Plans und die Trainingsarten mit Fachbegriffen
struct PlanInfoFold: View {
    let p: PlanPreview
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(p.infoRows.enumerated()), id: \.offset) { _, r in
                    (Text(r.0 + ": ").bold() + Text(r.1)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
                Text("Die Trainingsarten").font(.headline).padding(.top, 6)
                ForEach(p.types) { x in
                    (Text(x.t + (x.on ? " (deine)" : "") + ". ").bold() + Text(x.d))
                        .font(.subheadline).foregroundStyle(x.on ? Color.primary : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !p.src.isEmpty { Text(p.src).font(.footnote).foregroundStyle(.secondary).padding(.top, 4).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        } label: {
            Text("Mehr zu deinem Plan").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
        }
        .padding(16)
        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
