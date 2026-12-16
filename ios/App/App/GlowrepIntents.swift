import AppIntents
import CoreSpotlight
import SwiftUI

// MARK: - Siri, Kurzbefehle und Spotlight (Jonas 2026-12-16)
// Apple empfiehlt seit WWDC26, die eigenen Inhalte als App-Entities anzubieten und häufige Handgriffe als App-Intents.
// Übungen stehen damit in der iPhone-Suche (Spotlight) und in Siri: „Zeig Kniebeuge in celado“.
// Dazu: „Starte mein Training in celado“, „Was steht heute in celado an?“, „Frag celado“, „Etwas tut weh in celado“.
// Siri antwortet bei „heute“ direkt aus dem Widget-Stand, alles andere öffnet die App an der richtigen Stelle.

// Wohin die App nach einem Intent springt. MainTabs führt es aus, sobald die App bereit ist.
@MainActor
final class CeladoRoute: ObservableObject {
    static let shared = CeladoRoute()
    enum Target: Equatable { case train, ask(String), pain, exercise(String, String) }
    @Published var pending: Target?
    func go(_ t: Target) { pending = t }
}

// Katalog für Siri und Spotlight: beim App-Start aus der Web-App gelesen und gespeichert,
// damit Siri Übungen auch kennt, wenn die App gerade nicht läuft.
enum CeladoCatalog {
    static let key = "celado.catalog"
    struct Item: Codable, Hashable { let id: String; let n: String; let c: [String]; let e: String }

    static func items() -> [Item] {
        guard let d = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: d)) ?? []
    }

    static func entities() -> [ExerciseEntity] { items().map(ExerciseEntity.init) }

    @MainActor
    static func refresh(_ engine: GlowrepEngine) async {
        let js = """
        (function(){try{return Object.keys(EX).filter(function(id){return TRACK[id]&&id!=='copen'&&!PREP_IDS.has(id);})
          .map(function(id){return {id:id,n:EX[id].n,c:catsOf(id)||[],e:eqOf(id)||''};});}catch(e){return [];}})()
        """
        guard let list = await engine.json(js) as? [[String: Any]], !list.isEmpty else { return }
        let items = list.compactMap { o -> Item? in
            guard let id = o["id"] as? String, let n = o["n"] as? String else { return nil }
            return Item(id: id, n: n, c: o["c"] as? [String] ?? [], e: o["e"] as? String ?? "")
        }.sorted { $0.n.localizedCompare($1.n) == .orderedAscending }
        guard let data = try? JSONEncoder().encode(items) else { return }
        // Nur bei Änderung neu in Spotlight eintragen
        if UserDefaults.standard.data(forKey: key) == data, UserDefaults.standard.bool(forKey: key + ".indexed") { return }
        UserDefaults.standard.set(data, forKey: key)
        if #available(iOS 18.0, *) {
            do {
                try await CSSearchableIndex.default().indexAppEntities(entities())
                UserDefaults.standard.set(true, forKey: key + ".indexed")
            } catch {
                print("celado Spotlight:", error)
            }
        }
        CeladoShortcuts.updateAppShortcutParameters()
    }

    static func norm(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
            .replacingOccurrences(of: "ß", with: "ss")
    }
}

struct ExerciseEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Übung"
    static let defaultQuery = ExerciseQuery()

    let id: String
    @Property(title: "Name") var name: String
    @Property(title: "Muskelgruppen") var muscles: String
    @Property(title: "Gerät") var equipment: String

    init(_ i: CeladoCatalog.Item) {
        id = i.id
        name = i.n
        muscles = i.c.joined(separator: ", ")
        equipment = i.e
    }

    var displayRepresentation: DisplayRepresentation {
        let sub = [muscles, equipment].filter { !$0.isEmpty }.joined(separator: " · ")
        return DisplayRepresentation(title: "\(name)", subtitle: "\(sub)", image: .init(systemName: "dumbbell.fill"))
    }
}

@available(iOS 18.0, *)
extension ExerciseEntity: IndexedEntity {}

struct ExerciseQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [ExerciseEntity] {
        CeladoCatalog.entities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ExerciseEntity] {
        let q = CeladoCatalog.norm(string.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !q.isEmpty else { return [] }
        let all = CeladoCatalog.entities()
        // Erst Namen, die mit der Eingabe beginnen, dann alle, die sie enthalten
        let starts = all.filter { CeladoCatalog.norm($0.name).hasPrefix(q) }
        let has = all.filter { !CeladoCatalog.norm($0.name).hasPrefix(q) && CeladoCatalog.norm($0.name).contains(q) }
        return Array((starts + has).prefix(20))
    }

    func suggestedEntities() async throws -> [ExerciseEntity] {
        CeladoCatalog.entities()
    }
}

// Übung öffnen: zeigt den Verlauf (auch beim Tippen auf einen Spotlight-Treffer)
struct OpenExerciseIntent: OpenIntent {
    static let title: LocalizedStringResource = "Übung öffnen"
    static let description = IntentDescription("Zeigt den Verlauf einer Übung in celado.")

    @Parameter(title: "Übung")
    var target: ExerciseEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        CeladoRoute.shared.go(.exercise(target.id, target.name))
        return .result()
    }
}

struct StartTrainingIntent: AppIntent {
    static let title: LocalizedStringResource = "Training starten"
    static let description = IntentDescription("Öffnet das heutige Training und startet es.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CeladoRoute.shared.go(.train)
        return .result()
    }
}

// Antwortet direkt, ohne die App zu öffnen (Stand vom letzten Öffnen, wie das Widget)
struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Was steht heute an?"
    static let description = IntentDescription("Sagt, welches Training heute geplant ist.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "\(Self.text())")
    }

    static func text() -> String {
        guard let snap = GlowrepShared.loadSnapshot(), let d = snap.day(GlowrepShared.day(Date())) else {
            return "Ich kenne deinen Plan für heute noch nicht. Öffne celado einmal, dann weiß ich Bescheid."
        }
        switch d.kind {
        case "train":
            if d.done { return "Heute war \(d.title). Das hast du schon erledigt." }
            let n = d.exTotal > 0 ? (d.exTotal == 1 ? ", eine Übung" : ", \(d.exTotal) Übungen") : ""
            let left = d.exDone > 0 ? " \(d.exDone) davon hast du schon." : ""
            return "Heute steht \(d.title) an\(n).\(left)"
        case "yoga", "act":
            return d.done ? "Heute war \(d.title). Erledigt." : "Heute steht \(d.title) an."
        default:
            return "Heute ist Ruhetag. Ein Spaziergang hält dich locker in Bewegung."
        }
    }
}

struct AskCeladoIntent: AppIntent {
    static let title: LocalizedStringResource = "Frag celado"
    static let description = IntentDescription("Stellt eine Frage zu deinen Trainingsdaten.")
    static let openAppWhenRun = true

    @Parameter(title: "Frage", requestValueDialog: "Was möchtest du wissen?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult {
        CeladoRoute.shared.go(.ask(question))
        return .result()
    }
}

struct ReportPainIntent: AppIntent {
    static let title: LocalizedStringResource = "Etwas tut weh"
    static let description = IntentDescription("Öffnet die Beschwerden: Reha-Übungen und schonendere Varianten.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CeladoRoute.shared.go(.pain)
        return .result()
    }
}
