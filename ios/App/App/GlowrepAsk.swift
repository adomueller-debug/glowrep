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
        @Guide(description: "Zeitraum", .anyOf(["woche", "monat", "jahr"]))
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
enum AskModel {
    static func answer(_ q: String) async -> String? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let today = GlowrepShared.day(Date())
        let session = LanguageModelSession(tools: [AskExTool(), AskBwTool(), AskStatsTool(), AskRecordsTool()], instructions: """
        Du bist der ruhige Coach der Fitness-App celado und beantwortest Fragen zu den eigenen Trainingsdaten. \
        Hol dir die Zahlen immer über die Werkzeuge. Nenn nur Zahlen, die ein Werkzeug geliefert hat, und rechne nicht selbst. \
        Antworte auf Deutsch in Du-Form, in höchstens drei kurzen Sätzen, ohne Ausrufezeichen. \
        Wenn die Werkzeuge keine passenden Daten liefern, sag das ehrlich. Keine medizinischen Ratschläge.
        """)
        do {
            let r = try await session.respond(to: "Heute ist \(today). Frage: \(q)")
            return r.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            print("celado Frag:", error)
            return nil
        }
    }

    // Vorschlag: Daten sind schon geholt, das Modell formuliert nur (ohne Werkzeuge, weniger Fehlerquellen)
    static func phrase(_ q: String, facts: String) async -> String? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(instructions: """
        Du bist der ruhige Coach der Fitness-App celado. Beantworte die Frage nur mit den gegebenen Daten, \
        auf Deutsch in Du-Form, in höchstens drei kurzen Sätzen, ohne Ausrufezeichen. Nenn nur Zahlen aus den Daten und rechne nicht.
        """)
        do {
            let r = try await session.respond(to: "Frage: \(q)\nDaten: \(facts)")
            return r.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            print("celado Frag:", error)
            return nil
        }
    }
}
#endif

struct AskSheet: View {
    var tab = "home"   // Tab, auf dem Frag celado geöffnet wurde: Vorschläge passen dazu
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var data = AskData.shared
    @ObservedObject private var theme = GlowTheme.shared
    @State private var question = ""
    @State private var asked = ""
    @State private var answer: String?
    @State private var busy = false
    @FocusState private var focus: Bool

    // Vorschläge aus den eigenen Daten (askIdeas): eine Übung, die du wirklich trainierst, Gewicht nur mit Messungen
    struct Idea: Hashable { let q: String; let expr: String }
    @State private var ideas: [Idea] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if busy {
                        HStack(spacing: 10) { ProgressView(); Text("Schaue in deine Daten …").foregroundStyle(.secondary) }
                    } else if let a = answer {
                        result(a)
                    } else {
                        Text(context)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(ideas, id: \.self) { i in
                                Button(i.q) { question = i.q; Task { await ask(direct: i.expr) } }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Glow.onSoft)
                                    .padding(.horizontal, 14).frame(minHeight: 40)
                                    .background(Glow.soft, in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Frag celado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    TextField("Deine Frage", text: $question, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($focus)
                        .submitLabel(.send)
                        .onSubmit { Task { await ask() } }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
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
        .onAppear { AskData.shared.engine = engine }
        .task { await loadIdeas() }
    }

    private var context: String {
        switch tab {
        case "today": return "Du bist gerade bei Fitness. Diese Fragen passen dazu:"
        case "progress": return "Du bist gerade bei Trends. Diese Fragen passen dazu:"
        case "setup": return "Du bist gerade im Plan. Diese Fragen passen dazu:"
        default: return "Frag nach deinen Trainings, Bestwerten oder deinem Gewicht:"
        }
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
            case "bw": return Idea(q: q, expr: "askBw()")
            case "rec": return Idea(q: q, expr: "askRecords(\(jsString(a)))")
            default: return nil
            }
        }
    }

    @ViewBuilder private func result(_ a: String) -> some View {
        Text(asked).font(.subheadline).foregroundStyle(.secondary)
        Text(a).font(.system(.title3, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        if data.series.count >= 2 {
            VStack(alignment: .leading, spacing: 6) {
                Text(data.seriesName).font(.subheadline.weight(.semibold))
                Chart(data.series) { p in
                    LineMark(x: .value("Datum", p.date), y: .value(data.unit, p.v))
                        .foregroundStyle(Glow.ink).interpolationMethod(.monotone)
                    PointMark(x: .value("Datum", p.date), y: .value(data.unit, p.v))
                        .foregroundStyle(p.id == data.series.last?.id ? theme.day : Glow.ink).symbolSize(p.id == data.series.last?.id ? 60 : 18)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 160)
                .accessibilityLabel("Verlauf \(data.seriesName)")
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        Button("Neue Frage") { withAnimation(.smooth) { answer = nil; question = ""; focus = true } }
            .font(.subheadline.weight(.semibold))
    }

    // direct: Vorschlag angetippt, die Daten holt die App selbst (kein Raten des Modells, welches Werkzeug passt)
    private func ask(direct: String? = nil) async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        AskData.shared.engine = engine
        focus = false
        busy = true
        asked = q
        data.reset()
        var out: String?
        if let expr = direct {
            _ = await data.run(expr)
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *), let f = data.facts.last { out = await AskModel.phrase(q, facts: f) }
            #endif
        } else {
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) { out = await AskModel.answer(q) }
            #endif
        }
        busy = false
        if let o = out, !o.isEmpty, data.trusted(o, question: q) {
            withAnimation(.smooth) { answer = o }
        } else if let say = data.says.last {
            // Satz aus den eigenen Zahlen statt Rohdaten (vorher wirkte das wie ein Fehler)
            withAnimation(.smooth) { answer = say }
        } else {
            withAnimation(.smooth) { answer = "Dazu habe ich in deinen Daten nichts gefunden. Frag zum Beispiel nach einer Übung, deinem Gewicht oder deinen Bestwerten." }
        }
        question = ""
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
