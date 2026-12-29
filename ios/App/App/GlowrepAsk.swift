import Charts
import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Fragen an deine Daten (Jonas 2026-12-15)
// „Wie hat sich meine Kniebeuge seit Oktober entwickelt?“ Apples Modell ruft Werkzeuge auf, die echte Zahlen aus
// der Web-App holen (askEx, askBw, askStats, askRecords). Die Antwort wird nur gezeigt, wenn alle Zahlen darin auch
// in diesen Daten vorkommen; sonst zeigt die App die Daten selbst. Nur mit Apple Intelligence.

struct AskPoint: Identifiable { let id = UUID(); let date: Date; let v: Double }

@MainActor
final class AskData: ObservableObject {
    static let shared = AskData()
    weak var engine: GlowrepEngine?
    @Published var series: [AskPoint] = []
    @Published var seriesName = ""
    @Published var unit = ""
    private(set) var facts: [String] = []
    private(set) var says: [String] = []   // fertige Sätze aus der Web-App (Antwort ohne Modell)

    func reset() { series = []; seriesName = ""; unit = ""; facts = []; says = [] }
    // Neue Frage im selben Gespräch: Grafik und fertige Sätze neu, bekannte Zahlen bleiben (Rückfragen dürfen sie nennen)
    func newTurn() { series = []; seriesName = ""; unit = ""; says = [] }

    // Werkzeug ruft die Web-App; Text geht ans Modell, eine Reihe (falls da) in die Grafik
    func run(_ expr: String) async -> String {
        guard let e = engine, let o = await e.json(expr) as? [String: Any] else { return "Keine Daten." }
        let text = o["text"] as? String ?? "Keine Daten."
        facts.append(text)
        if let say = o["say"] as? String, !say.isEmpty { says.append(say) }
        if let s = o["series"] as? [[String: Any]], !s.isEmpty {
            series = s.compactMap { p in
                guard let d = p["d"] as? String, let date = GlowrepShared.date(d, time: "12:00"), let v = (p["v"] as? NSNumber)?.doubleValue else { return nil }
                return AskPoint(date: date, v: v)
            }
            seriesName = o["name"] as? String ?? ""
            unit = o["unit"] as? String ?? ""
        }
        return text
    }

    // Daten, die nicht aus der Web-App kommen (Wochenplan), zählen auch als bekannte Zahlen
    func note(_ text: String) { facts.append(text) }

    // Zahlen der Antwort müssen in Frage oder Daten vorkommen (Zahlen als Ziffernfolgen, 81,4 → 81 und 4)
    func trusted(_ answer: String, question: String) -> Bool {
        let known = NowPhrase.numbers(question + " " + facts.joined(separator: " "))
        return NowPhrase.numbers(answer).isSubset(of: known)
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
struct AskExTool: Tool {
    let name = "uebungsverlauf"
    let description = "Liefert den Verlauf einer Kraftübung: bestes Gewicht oder beste Wiederholungen pro Training mit Datum."
    @Generable struct Arguments {
        @Guide(description: "Name der Übung, zum Beispiel Kniebeuge oder Bankdrücken")
        var uebung: String
    }
    func call(arguments: Arguments) async throws -> String {
        await AskData.shared.run("askEx(\(jsString(arguments.uebung)))")
    }
}

@available(iOS 26.0, *)
struct AskBwTool: Tool {
    let name = "koerpergewicht"
    let description = "Liefert Start-, Ziel- und gemessenes Körpergewicht mit Datum."
    @Generable struct Arguments {
        @Guide(description: "Immer leer lassen")
        var hinweis: String
    }
    func call(arguments: Arguments) async throws -> String {
        await AskData.shared.run("askBw()")
    }
}

@available(iOS 26.0, *)
struct AskStatsTool: Tool {
    let name = "trainingsumfang"
    let description = "Liefert Anzahl Trainings, Sätze und bewegte Kilogramm in einem Zeitraum."
    @Generable struct Arguments {
        @Guide(description: "Zeitraum", .anyOf(["heute", "woche", "monat", "jahr"]))
        var zeitraum: String
    }
    func call(arguments: Arguments) async throws -> String {
        await AskData.shared.run("askStats(\(jsString(arguments.zeitraum)))")
    }
}

@available(iOS 26.0, *)
struct AskRecordsTool: Tool {
    let name = "bestwerte"
    let description = "Liefert neue Bestwerte (persönliche Rekorde) in einem Zeitraum."
    @Generable struct Arguments {
        @Guide(description: "Zeitraum", .anyOf(["woche", "monat", "jahr"]))
        var zeitraum: String
    }
    func call(arguments: Arguments) async throws -> String {
        await AskData.shared.run("askRecords(\(jsString(arguments.zeitraum)))")
    }
}

@available(iOS 26.0, *)
struct AskLogTool: Tool {
    let name = "trainingstagebuch"
    let description = "Liefert die eingetragenen Trainings in einem Zeitraum mit Datum, Trainingsname und Übungen, optional nur mit einer Muskelgruppe oder Übung. Für Fragen wie: Wann habe ich zuletzt Beine trainiert? Was habe ich letzten Montag gemacht?"
    @Generable struct Arguments {
        @Guide(description: "Erster Tag als JJJJ-MM-TT. Leer für die letzten 30 Tage.")
        var von: String
        @Guide(description: "Letzter Tag als JJJJ-MM-TT. Leer für heute.")
        var bis: String
        @Guide(description: "Muskelgruppe wie Beine, Brust, Rücken, Schultern, Arme oder Bauch. Leer, wenn nicht gefragt.")
        var muskelgruppe: String
        @Guide(description: "Name einer Übung, nur wenn nach einer bestimmten Übung gefragt wird. Sonst leer.")
        var uebung: String
    }
    func call(arguments: Arguments) async throws -> String {
        await AskData.shared.run("askLog(\(jsString(arguments.von)),\(jsString(arguments.bis)),\(jsString(arguments.muskelgruppe)),\(jsString(arguments.uebung)))")
    }
}

// Geplante Tage dieser und nächster Woche aus dem Widget-Stand (was kommt, was ist erledigt)
@available(iOS 26.0, *)
struct AskPlanTool: Tool {
    let name = "wochenplan"
    let description = "Liefert den Trainingsplan dieser und nächster Woche: pro Tag Datum, Art (Training, Yoga, Sport, Ruhetag), Name und ob erledigt. Für Fragen wie: Wann ist mein nächstes Beintraining? Was steht morgen an?"
    @Generable struct Arguments {
        @Guide(description: "Immer leer lassen")
        var hinweis: String
    }
    func call(arguments: Arguments) async throws -> String {
        guard let snap = GlowrepShared.loadSnapshot(), !snap.days.isEmpty else { return "Kein Plan gespeichert." }
        let kind = ["train": "Training", "yoga": "Yoga", "act": "Sport", "rest": "Ruhetag"]
        let text = "Plan: " + snap.days.map { d in
            "\(AskDate.long(d.d)) \(kind[d.kind] ?? d.kind)" + (d.kind == "rest" ? "" : " \(d.title)") + (d.done ? " (erledigt)" : d.kind == "rest" ? "" : d.d < GlowrepShared.day(Date()) ? " (nicht gemacht)" : " (geplant, noch nicht gemacht)")
        }.joined(separator: "; ")
        await MainActor.run { AskData.shared.note(text) }
        return text
    }
}

// Ein Gespräch pro geöffnetem „Frag celado“: Rückfragen wie „und im Monat davor?“ verstehen sich aus dem Verlauf.
// Antworten kommen Wort für Wort (Streaming). Wird der Verlauf zu lang für das Modell, beginnt es leise neu.
@available(iOS 26.0, *)
@MainActor
final class AskChat {
    private var session: LanguageModelSession?

    private static let instructions = """
    Du bist der ruhige Coach der Fitness-App celado und beantwortest Fragen zu den eigenen Trainingsdaten. \
    Hol dir Zahlen über die Werkzeuge, außer sie stehen schon als Daten in der Frage. Nenn nur Zahlen aus Werkzeugen, \
    Daten oder früheren Antworten und rechne nicht selbst. Datumsangaben für Werkzeuge leitest du aus dem heutigen Datum ab. \
    Rückfragen beziehen sich auf das bisherige Gespräch. \
    Antworte auf Deutsch in Du-Form, in höchstens drei kurzen Sätzen, ohne Ausrufezeichen. \
    Wenn nach Zahlen gefragt wird und keine da sind, sag das ehrlich. \
    Allgemeine Trainingsfragen, zum Beispiel zu Muskelkater oder einer Ersatzübung, beantwortest du kurz auch ohne Daten. \
    Bei Schmerzen rätst du, die Übung abzubrechen, verweist auf „Etwas tut weh“ im Training und bei starken oder anhaltenden Schmerzen auf einen Arzt. \
    Den Plan kannst du nicht ändern, das geht im Tab Plan. Keine medizinischen Ratschläge.
    """

    private func make() -> LanguageModelSession {
        let s = CeladoAI.session(tools: [AskExTool(), AskBwTool(), AskStatsTool(), AskRecordsTool(), AskLogTool(), AskPlanTool()], instructions: Self.instructions)
        session = s
        return s
    }

    // Modell schon laden, während die Person die Frage tippt
    func warm() {
        guard case .available = SystemLanguageModel.default.availability else { return }
        (session ?? make()).prewarm()
    }

    func reset() { session = nil }

    // partial: bisheriger Text, während das Modell schreibt
    func stream(_ prompt: String, partial: (String) -> Void) async -> String? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        for attempt in 0..<2 {
            let s = session ?? make()
            do {
                var last = ""
                for try await snap in s.streamResponse(to: prompt) {
                    last = snap.content
                    partial(last.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                return last.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch LanguageModelSession.GenerationError.exceededContextWindowSize(_) {
                session = nil
                if attempt == 1 { return nil }
            } catch {
                print("celado Frag:", error)
                return nil
            }
        }
        return nil
    }
}
#endif

// Rückmeldungen zu KI-Texten (Daumen hoch/runter), nur auf dem iPhone gespeichert. In Einstellungen > Apple-KI
// lassen sie sich ansehen und teilen (Apple-Richtlinie: Feedback freiwillig und ohne Unterbrechung anbieten).
enum AIFeedback {
    static let key = "celado.ai.feedback"
    static var all: [[String: String]] { UserDefaults.standard.array(forKey: key) as? [[String: String]] ?? [] }

    static func add(_ place: String, question: String = "", answer: String, good: Bool) {
        var list = all
        list.append(["wo": place, "q": question, "a": answer, "gut": good ? "1" : "0", "t": GlowrepShared.day(Date())])
        UserDefaults.standard.set(Array(list.suffix(40)), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }

    static var text: String {
        all.map { e in
            let mark = e["gut"] == "1" ? "Gut" : "Passt nicht"
            let q = (e["q"] ?? "").isEmpty ? "" : "Frage: \(e["q"] ?? "")\n"
            return "\(e["t"] ?? "") · \(e["wo"] ?? "") · \(mark)\n\(q)Antwort: \(e["a"] ?? "")"
        }.joined(separator: "\n\n")
    }
}

// „2026-12-26“ aus Daten oder vom Modell wird „Samstag, 26. Dezember“ bzw. im Satz „26. Dezember“
enum AskDate {
    private static func format(_ day: String, _ f: String) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00") else { return day }
        let x = DateFormatter()
        x.locale = Locale(identifier: "de_DE")
        x.dateFormat = f
        return x.string(from: d)
    }
    static func long(_ day: String) -> String { format(day, "EEEE, d. MMMM") }
    static func readable(_ text: String) -> String {
        var out = text
        while let r = out.range(of: #"\b\d{4}-\d{2}-\d{2}\b"#, options: .regularExpression) {
            let day = String(out[r]), nice = format(day, "d. MMMM")
            if nice == day { break }
            out.replaceSubrange(r, with: nice)
        }
        return out
    }
}

struct AskTurn: Identifiable {
    let id = UUID()
    let q: String
    var a = ""
    var done = false
    var ai = false        // vom Modell formuliert (Funken), sonst fester Satz aus den eigenen Zahlen
    var vote = 0          // 1 gut, -1 passt nicht
    var series: [AskPoint] = []
    var seriesName = ""
    var unit = ""
    var direct: String?   // Vorschlag angetippt: Daten holt die App selbst
    var today: TodayPreview? = nil   // Vorschlag „Training nur für heute“ (Jonas 2026-12-21)
    var todayDone = false
    var stall: AskStall? = nil       // „Wo komme ich gerade nicht voran?“ (Entwurf G9)
    var stallDone = false
    var page: String? = nil          // passende Seite zur Antwort: apps oder sports (askHelp)
    var phase: String? = nil         // „Alltag anders?“: erkannter Anlass (GlowrepPhase.swift)
}

final class AskChatBox { var raw: AnyObject? }

// Übung, bei der das Gewicht stehen bleibt, mit Vorschlag (GW_STALL in index.html)
struct AskStall {
    let ex: String, name: String, why: String, now: String, then: String
    let weeks: Int
    let kg: Double, to: Double
    let up: Bool
    let points: [(day: String, v: Double)]
    init?(_ v: Any?) {
        guard let o = v as? [String: Any], let n = o["name"] as? String else { return nil }
        func num(_ k: String) -> Double { (o[k] as? NSNumber)?.doubleValue ?? 0 }
        name = n
        ex = o["ex"] as? String ?? ""
        why = o["why"] as? String ?? ""
        now = o["now"] as? String ?? ""
        then = o["then"] as? String ?? ""
        weeks = Int(num("weeks"))
        kg = num("kg"); to = num("to")
        up = o["up"] as? Bool ?? false
        points = (o["points"] as? [[String: Any]] ?? []).compactMap { p in
            guard let d = p["d"] as? String, let v = (p["v"] as? NSNumber)?.doubleValue else { return nil }
            return (day: d, v: v)
        }
    }
    // „Vier Sätze mit 7 bis 9 statt drei Sätze mit 8 bis 12, dafür 22,5 kg.“
    var proposal: String {
        let a: String = then.prefix(1).uppercased() + then.dropFirst()
        return "\(a) statt \(now)\(up ? ", dafür \(ProfileEditor.fmt(to))\u{00A0}kg" : "")."
    }
}

struct AskSheet: View {
    var tab = "home"   // Tab, auf dem Frag celado geöffnet wurde: Vorschläge passen dazu
    var preset: String? = nil   // Frage von Siri: gleich stellen
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var data = AskData.shared
    @State private var question = ""
    @State private var turns: [AskTurn] = []
    @State private var busy = false
    @State private var box = AskChatBox()
    @State private var todayThumbs: [String: UIImage] = [:]
    @State private var phaseKind: PhaseKind?
    @State private var size: PresentationDetent = .medium   // mit der ersten Antwort ganz offen, halbhoch lag sie unter dem Eingabefeld
    @FocusState private var focus: Bool

    // Vorschläge aus den eigenen Daten (askIdeas): eine Übung, die du wirklich trainierst, Gewicht nur mit Messungen
    struct Idea: Hashable {
        let q: String, expr: String
        var symbol: String {
            let m: [(String, String)] = [("askEx", "chart.line.uptrend.xyaxis"), ("askStats", "chart.bar"), ("askBw", "scalemass"), ("askRecords", "trophy"), ("stall", "arrow.right.to.line")]
            return m.first { expr.hasPrefix($0.0) }?.1 ?? "clock"
        }
    }
    @State private var ideas: [Idea] = []

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        if turns.isEmpty {
                            VStack(alignment: .leading, spacing: HomeTile.gap) {
                                PageSay(fact: "Was willst du wissen?", meaning: context)
                                TileGrid {
                                    ForEach(ideas, id: \.self) { i in
                                        Button { question = i.q; Task { await ask(direct: i.expr) } } label: { ideaTile(i) }
                                            .buttonStyle(TilePress())
                                    }
                                }
                                SmallPrint("Kein Ersatz für ärztlichen Rat.")
                            }
                        }
                        ForEach(turns) { t in turnView(t).id(t.id) }
                    }
                    .padding(16)
                    .readableWidth()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: turns.count) { _, _ in
                    if let last = turns.last { withAnimation(GlowMotion.swap) { proxy.scrollTo(last.id, anchor: .top) } }
                }
            }
            .background(Glow.bg.ignoresSafeArea())
            .sheet(item: $phaseKind) { k in PhaseSheet(kind: k.id).environmentObject(engine) }
            .navigationTitle(turns.isEmpty ? "" : "Frag celado")
            .inlineBar()
            .toolbar {
                SheetClose { dismiss() }
                if !turns.isEmpty && !busy {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Neu") { newChat() }.accessibilityLabel("Neues Gespräch")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    TextField(turns.isEmpty ? "Deine Frage" : "Rückfrage", text: $question, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focus)
                        .submitLabel(.send)
                        .onSubmit { Task { await ask() } }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                        // Weiß auf fast Weiß: ohne Rand war das Feld kaum zu sehen (KI-Tester 2026-12-28)
                        .overlay { RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous).strokeBorder(Glow.line, lineWidth: 1).allowsHitTesting(false) }
                    Button { Task { await ask() } } label: {
                        Image(systemName: "arrow.up").font(.headline).frame(width: 30, height: 30)
                    }
                    .glowStyle(prominent: true)
                    .buttonBorderShape(.circle)
                    .disabled(busy || question.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Fragen")
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(.bar)
            }
        }
        .presentationDetents([.medium, .large], selection: $size)
        .presentationDragIndicator(.visible)
        .onChange(of: turns.count) { _, n in if n > 0 { size = .large } }
        .onAppear {
            AskData.shared.engine = engine
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) { chat()?.warm() }
            #endif
        }
        .task {
            if let p = preset, turns.isEmpty { question = p; await ask() }
            await loadIdeas()
        }
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func chat() -> AskChat? {
        guard CeladoAI.on(.ask) else { return nil }
        if let c = box.raw as? AskChat { return c }
        let c = AskChat()
        box.raw = c
        return c
    }
    #endif

    private var context: String {
        switch tab {
        case "today": return "Ich kenne dein Training von heute."
        case "progress": return "Ich kenne deine letzten Wochen."
        case "setup": return "Ich kenne deinen Plan."
        default: return "Ich kenne deinen Plan und deine letzten Wochen."
        }
    }

    private func ideaTile(_ i: Idea) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: i.symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Glow.ink).frame(height: 24).accessibilityHidden(true)
            Text(i.q).font(.body.weight(.semibold)).foregroundStyle(.primary)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 96, alignment: .topLeading)
        .modifier(TileBack())
    }

    // Antwort wie überall als Satz: der erste schwarz, der Rest grau. Bei „3. Dezember“, „z. B.“ und „ca. 5“ nicht trennen.
    private static func split(_ a: String) -> (String, String) {
        let c: [Character] = Array(a)
        for i in c.indices where i > 1 && i + 1 < c.count && ".!?".contains(c[i]) && c[i + 1].isWhitespace {
            let next: Character? = c[(i + 1)...].first { !$0.isWhitespace }
            guard let next, next.isUppercase || next == "„" else { continue }   // „ca. 5“, „Dez. 2026“
            if c[i] != "." || (c[i - 1].isLetter && c[i - 2].isLetter) || "“)%".contains(c[i - 1]) {
                return (String(c[0...i]), String(c[(i + 1)...]).trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        return (a, "")
    }

    private func answer(_ a: String) -> some View {
        let p: (String, String) = Self.split(a)
        let long: Bool = a.count > 220
        return PageSay(fact: p.0, meaning: p.1, size: long ? 19 : 24)
            .contentTransition(.opacity)
            .animation(GlowMotion.swap, value: a)
            .textSelection(.enabled)
    }

    private func loadIdeas() async {
        AskData.shared.engine = engine
        guard let list = await engine.json("askIdeas(\(jsString(tab)))") as? [[String: Any]] else { return }
        ideas = list.compactMap { o in
            guard let q = o["q"] as? String, let k = o["k"] as? String else { return nil }
            let a = o["a"] as? String ?? ""
            switch k {
            case "ex": return Idea(q: q, expr: "askEx(\(jsString(a)))")
            case "stats": return Idea(q: q, expr: "askStats(\(jsString(a)))")
            case "stall": return Idea(q: q, expr: "stall")
            case "bw": return Idea(q: q, expr: "askBw()")
            case "rec": return Idea(q: q, expr: "askRecords(\(jsString(a)))")
            case "log": return Idea(q: q, expr: "askLog('','',\(jsString(a)),'')")
            default: return nil
            }
        }
    }

    @ViewBuilder private func turnView(_ t: AskTurn) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t.q).foregroundStyle(Glow.onInk).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Glow.ink, in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22, style: .continuous))
                .padding(.leading, 56)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("Du fragst: \(t.q)")
            if t.a.isEmpty && !t.done {
                // Konkret sagen, was gerade passiert
                HStack(spacing: 10) { ProgressView(); Text(t.direct == nil ? "Ich schaue in deine Daten" : "Ich formuliere die Antwort").foregroundStyle(Glow.sub) }
            } else {
                answer(t.a)
            }
            if t.done, let p = t.today { todayCard(t, p) }
            if t.done, let s = t.stall { stallCard(t, s) }
            if let p = t.page {
                LineCard {
                    if p == "sports" { PageRow(title: "Deine Sportarten", sub: "Tage und Uhrzeit wählen", symbol: "figure.run") { SportsPage() } }
                    else { PageRow(title: "Deine Apps und Uhren", sub: "Schritt für Schritt verbinden", symbol: "link") { ConnectAppsPage() } }
                }
            }
            if let k = t.phase {
                Button("Zeitraum wählen") { phaseKind = PhaseKind.of(k) }.buttonStyle(NowPrimaryStyle())
            }
            if t.done && t.series.count >= 2 {
                VStack(alignment: .leading, spacing: 6) {
                    Text(t.seriesName).font(.subheadline.weight(.semibold))
                    Chart(t.series) { p in
                        LineMark(x: .value("Datum", p.date), y: .value(t.unit, p.v))
                            .foregroundStyle(Glow.ink).interpolationMethod(.monotone)
                        PointMark(x: .value("Datum", p.date), y: .value(t.unit, p.v))
                            .foregroundStyle(Glow.ink).symbolSize(p.id == t.series.last?.id ? 60 : 18)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 160)
                    .accessibilityLabel("Verlauf \(t.seriesName)")
                }
                .modifier(TileBack())
            }
            // Nochmal + Daumen: nur an der letzten, fertigen Antwort des Modells
            if t.done && t.ai && t.id == turns.last?.id {
                HStack(spacing: 6) {
                    Button { Task { await ask(again: true) } } label: {
                        Label("Nochmal", systemImage: "arrow.clockwise").font(.subheadline.weight(.semibold))
                    }
                    .disabled(busy)
                    Spacer(minLength: 0)
                    vote(t, good: true)
                    vote(t, good: false)
                }
                .foregroundStyle(Glow.sub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // Kurve, Vorschlag, Übernehmen; „Warum das hilft“ klappt auf
    @ViewBuilder private func stallCard(_ t: AskTurn, _ s: AskStall) -> some View {
        if s.points.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(s.name).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text("\(ProfileEditor.fmt(s.kg))\u{00A0}kg").foregroundStyle(Glow.sub).fixedSize()
                }
                MiniLine(values: s.points.map(\.v)).frame(height: 64)
                HStack {
                    Text(TrendFmt.date(s.points.first?.day ?? "", "d. MMMM"))
                    Spacer(minLength: 8)
                    Text("Zuletzt")
                }
                .font(.footnote).foregroundStyle(Glow.sub)
            }
            .modifier(TileBack())
            .accessibilityElement(children: .combine)
        }
        NoteTile(title: "Mein Vorschlag", text: s.proposal)
        if t.stallDone {
            Label("Steht jetzt in deinem Plan.", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Button("In den Plan übernehmen") { Task { await takeStall(t) } }.buttonStyle(NowPrimaryStyle()).disabled(busy)
        }
        DisclosureGroup {
            Text(s.why).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
        } label: { Text("Warum das hilft").font(.body.weight(.semibold)).foregroundStyle(Color.primary) }
            .tint(Glow.ink)
            .modifier(TileBack())
    }

    private func takeStall(_ t: AskTurn) async {
        busy = true
        let ok: Bool = await engine.json("GW_STALL.apply()") as? Bool ?? false
        busy = false
        guard let i = turns.firstIndex(where: { $0.id == t.id }) else { return }
        if ok {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(GlowMotion.swap) { turns[i].stallDone = true }
        } else {
            turns[i].a = "Das hat gerade nicht geklappt. Du kannst die Sätze auch auf der Plan-Seite ändern."
            turns[i].stall = nil
        }
    }

    // Gerechnet wird in index.html, das Modell rät hier nicht mit
    private func answerStall(_ q: String) async {
        var t = AskTurn(q: q)
        if let s = AskStall(await engine.json("GW_STALL.find()")) {
            t.a = "Bei \(s.name). Seit \(CountWord.of(s.weeks)) Wochen sind es \(ProfileEditor.fmt(s.kg))\u{00A0}kg."
            t.stall = s
        } else {
            t.a = "Gerade steht nichts still. Um das zu erkennen, brauche ich von einer Übung mindestens drei Trainings in drei Wochen."
        }
        t.done = true
        withAnimation(GlowMotion.swap) { turns.append(t) }
    }

    private static func asksStall(_ q: String) -> Bool {
        let s: String = q.lowercased()
        return ["nicht voran", "nicht weiter", "stagnier", "stillstand", "steht still", "kein fortschritt", "keine fortschritte", "plateau"].contains { s.contains($0) }
    }

    // Vorschlag „Nur für heute“: erst der Tipp trägt ihn ein
    private func todayCard(_ t: AskTurn, _ p: TodayPreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Nur für heute").font(.footnote.weight(.semibold)).foregroundStyle(Glow.sub)
                Text(p.title).font(.headline).fixedSize(horizontal: false, vertical: true)
                Text(p.summary).font(.footnote).foregroundStyle(Glow.sub)
            }
            TodayPreviewList(p: p, thumbs: todayThumbs, limit: 3)
                .task(id: engine.dark) {
                    let t = await TodayAlt.thumbs(engine, p.ex.map(\.id))
                    todayThumbs.merge(t) { _, new in new }
                }
            if t.todayDone {
                Label("Eingetragen. Du findest es bei Fitness.", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Button("Für heute übernehmen") { Task { await takeToday(t, p) } }
                .buttonStyle(NowPrimaryStyle())
                .disabled(busy)
            }
        }
        .modifier(TileBack())
    }

    private func takeToday(_ t: AskTurn, _ p: TodayPreview) async {
        guard let i = turns.firstIndex(where: { $0.id == t.id }) else { return }
        busy = true
        let ok = await TodayAlt.apply(engine, p.groups, p.min)
        busy = false
        if ok {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(GlowMotion.swap) { turns[i].todayDone = true }
        } else {
            turns[i].today = nil
            turns[i].a = "Das hat gerade nicht geklappt. Schau auf der Fitness-Seite, ob heute schon ein Training läuft."
        }
    }

    // „Ich bin ab Montag im Urlaub“: Blatt mit passendem Anlass öffnen, gespeichert wird erst dort mit „Übernehmen“
    private func answerPhase(_ q: String, _ kind: String) {
        var t = AskTurn(q: q)
        t.a = kind == "krank" ? "Gute Besserung. Sag mir kurz, bis wann, dann ruht dein Training und deine Serie bleibt."
            : "Klar. Sag mir kurz, bis wann und was du trotzdem machst, dann passe ich die Tage an."
        t.phase = kind
        t.done = true
        withAnimation(GlowMotion.swap) { turns.append(t) }
        phaseKind = PhaseKind.of(kind)
    }

    // „Heute lieber Brust und Rücken, 45 Minuten“: Training nur für heute statt einer Datenfrage
    private func todayRequest(_ q: String) async -> TodayWords.Ask? {
        if let r = TodayWords.parse(q) { return r }
        return TodayWords.maybe(q) ? await TodayWords.ai(q) : nil
    }

    private func answerToday(_ q: String, _ r: TodayWords.Ask) async {
        var t = AskTurn(q: q)
        withAnimation(GlowMotion.swap) { turns.append(t) }
        let i = turns.count - 1
        let st = await TodayAlt.state(engine)
        if st.active {
            t.a = "Heute steht schon dein eigenes Training „\(st.title)“. Wenn du es ändern willst, nimm es auf der Fitness-Seite zurück und wähl neu."
        } else if !st.can {
            t.a = st.from.isEmpty
                ? "Heute steht kein Plan-Training an, das ich ersetzen kann. Bei Fitness kannst du ein freies Training starten."
                : "Du hast heute schon Sätze gemacht, deshalb lasse ich dein Training so."
        } else if let p = await TodayAlt.preview(engine, r.groups, r.min ?? st.min) {
            t.a = "Klar. Ich hab dir ein Training nur für heute gebaut. Dein Plan bleibt gleich, „\(p.from)“ fällt diese Woche weg."
            t.today = p
            todayThumbs = await TodayAlt.thumbs(engine, p.ex.map(\.id))
        } else {
            t.a = "Das hat gerade nicht geklappt. Versuch es bitte noch einmal."
        }
        guard i < turns.count else { return }
        turns[i].a = t.a
        turns[i].today = t.today
        withAnimation(GlowMotion.swap) { turns[i].done = true }
    }

    private func vote(_ t: AskTurn, good: Bool) -> some View {
        let on = t.vote == (good ? 1 : -1)
        return Button {
            guard let i = turns.firstIndex(where: { $0.id == t.id }), turns[i].vote == 0 else { return }
            turns[i].vote = good ? 1 : -1
            AIFeedback.add("Frag celado", question: t.q, answer: t.a, good: good)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            IconSwap(on) { on in
                Image(systemName: good ? (on ? "hand.thumbsup.fill" : "hand.thumbsup") : (on ? "hand.thumbsdown.fill" : "hand.thumbsdown"))
            }
                .font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(t.vote != 0)
        .accessibilityLabel(good ? "Gute Antwort" : "Antwort passt nicht")
    }

    // „Mittwoch, 2026-12-16“: mit Wochentag, damit „letzten Montag“ oder „morgen“ ein Datum bekommt
    private static func todayLine() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE"
        return f.string(from: Date()) + ", " + GlowrepShared.day(Date())
    }

    private func newChat() {
        withAnimation(GlowMotion.swap) { turns = [] }
        question = ""
        data.reset()
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { chat()?.reset() }
        #endif
        focus = true
    }

    // direct: Vorschlag angetippt, die Daten holt die App selbst (kein Raten des Modells, welches Werkzeug passt)
    // again: letzte Antwort neu formulieren lassen
    private func ask(direct: String? = nil, again: Bool = false) async {
        let prev = again ? turns.last : nil
        let q = again ? (prev?.q ?? "") : question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        AskData.shared.engine = engine
        focus = false
        busy = true
        defer { busy = false }
        if !again { question = "" }
        if direct == nil && !again, let k = PhaseWords.kind(q) { answerPhase(q, k); return }
        if direct == "stall" || (direct == nil && !again && Self.asksStall(q)) { await answerStall(q); return }
        if direct == nil && !again, let o = await engine.json("askHelp(\(jsString(q)))") as? [String: Any], let say = o["say"] as? String {
            var t = AskTurn(q: q, a: say, done: true)
            t.page = o["page"] as? String
            withAnimation(GlowMotion.swap) { turns.append(t) }
            data.note(say)
            return
        }
        if direct == nil && !again, let o = await engine.json("askDays(\(jsString(q)))") as? [String: Any], let say = o["say"] as? String {
            withAnimation(GlowMotion.swap) { turns.append(AskTurn(q: q, a: say, done: true)) }
            data.note(say)
            return
        }
        if direct == nil && !again, let r = await todayRequest(q) { await answerToday(q, r); return }
        data.newTurn()
        var t = AskTurn(q: q, direct: direct ?? prev?.direct)
        if let p = prev { t.series = p.series; t.seriesName = p.seriesName; t.unit = p.unit; turns.removeLast() }
        withAnimation(GlowMotion.swap) { turns.append(t) }
        let i = turns.count - 1
        if let expr = direct { _ = await data.run(expr) }
        var out: String?
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), let c = chat() {
            let today = Self.todayLine()
            data.note("Heute ist \(today).")
            let prompt: String
            if again {
                prompt = "Beantworte die letzte Frage noch einmal, mit anderen Worten und denselben Zahlen. Frage: \(q)"
            } else if direct != nil, let f = data.facts.last {
                prompt = "Heute ist \(today). Frage: \(q)\nDaten: \(f)"
            } else {
                prompt = "Heute ist \(today). Frage: \(q)"
            }
            // Während des Schreibens nur zeigen, was sich mit den Daten deckt (keine erfundenen Zahlen, auch nicht kurz)
            out = await c.stream(prompt) { part in
                guard i < turns.count, !part.isEmpty, data.trusted(part, question: q) else { return }
                turns[i].a = AskDate.readable(part)
            }
        }
        #endif
        guard i < turns.count else { return }
        if !data.series.isEmpty { turns[i].series = data.series; turns[i].seriesName = data.seriesName; turns[i].unit = data.unit }
        if let o = out, !o.isEmpty, data.trusted(o, question: q) {
            turns[i].a = AskDate.readable(o)
            turns[i].ai = true
        } else if let say = data.says.last {
            // Satz aus den eigenen Zahlen statt Rohdaten (vorher wirkte das wie ein Fehler)
            turns[i].a = say
            turns[i].ai = false
        } else if let p = prev {
            turns[i].a = p.a
            turns[i].ai = p.ai
        } else {
            turns[i].a = "Dazu habe ich in deinen Daten nichts gefunden. Frag zum Beispiel nach einer Übung, deinem Gewicht oder deinen Bestwerten."
            turns[i].ai = false
        }
        withAnimation(GlowMotion.swap) { turns[i].done = true }
    }
}

// Runder Knopf über der Tab-Leiste, mittig zwischen Fitness und Trends (Jonas 2026-12-15, Entwurf A)
struct AskFab: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            NowSpark().fill(Color.white)
                .frame(width: 22, height: 22)
                .frame(width: 56, height: 56)
                .background(Glow.ink, in: Circle())
                .overlay(Circle().stroke(Glow.bg, lineWidth: 4))
                .shadow(color: Glow.ink.opacity(0.35), radius: 10, y: 6)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Frag celado")
        .accessibilityHint("Fragen zu deinen Trainingsdaten")
    }
}
