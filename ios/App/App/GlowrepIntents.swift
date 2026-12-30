import AppIntents
import CoreImage
import CoreSpotlight
import SwiftUI
#if canImport(VisualIntelligence)
import VisualIntelligence
#endif

// MARK: - Siri, Kurzbefehle und Spotlight (Jonas 2026-12-16)
// Apple empfiehlt seit WWDC26, die eigenen Inhalte als App-Entities anzubieten und häufige Handgriffe als App-Intents.
// Übungen stehen damit in der iPhone-Suche (Spotlight) und in Siri: „Zeig Kniebeuge in celado“.
// Dazu: „Starte mein Training in celado“, „Was steht heute in celado an?“, „Frag celado“, „Etwas tut weh in celado“.
// Siri antwortet bei „heute“ direkt aus dem Widget-Stand, alles andere öffnet die App an der richtigen Stelle.

// Wohin die App nach einem Intent springt. MainTabs führt es aus, sobald die App bereit ist.
@MainActor
final class CeladoRoute: ObservableObject {
    static let shared = CeladoRoute()
    enum Target: Equatable { case train, ask(String), pain, exercise(String, String), fitness, note(NoteTargets.Open) }
    @Published var pending: Target?
    func go(_ t: Target) { pending = t }

    // Tipp auf eine Mitteilung. Das Studio startet das Training, die Erinnerung davor zeigt es nur
    func open(note target: String, keys: [String]) {
        switch target {
        case "supp": go(.note(.supps(Array(Set(keys.map { String($0.suffix(5)) })).sorted())))   // Schlüssel „id_21:00“
        case "bed": go(.note(.bed))
        case "week": go(.note(.week))
        case "train", "back": go(.fitness)
        case "studio": go(.train)
        default: break
        }
    }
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

// MARK: - Visual Intelligence: Gerät im Studio mit der Kamera-Suche des iPhones erkennen (Jonas 2026-12-16)
// Kamera-Taste bzw. Screenshot → „Suchen“: das iPhone fragt celado nach passenden Übungen. Wir lesen das Schild
// (Texterkennung), lassen Apples Modell das Bild beschreiben (iOS 27) und nehmen die englischen Begriffe der
// Kamera-Suche dazu. Zugeordnet wird nativ gegen den gespeicherten Katalog, ohne die Web-App (läuft evtl. nicht).
// Antippen eines Treffers öffnet den Verlauf der Übung (OpenExerciseIntent).

#if canImport(VisualIntelligence)
@available(iOS 26.0, *)
struct ExerciseVisualQuery: IntentValueQuery {
    func values(for input: SemanticContentDescriptor) async throws -> [ExerciseEntity] {
        let items = CeladoCatalog.items()
        guard !items.isEmpty else { return [] }
        var strong = ""
        var weak: String = input.labels.joined(separator: " ")
        var cats: [String] = [], eq: [String] = []
        if let pb = input.pixelBuffer {
            // CVReadOnlyPixelBuffer → CGImage (der Puffer ist nur innerhalb von withUnsafeBuffer gültig)
            let cg: CGImage? = pb.withUnsafeBuffer { (buf: CVPixelBuffer) -> CGImage? in
                let img = CIImage(cvPixelBuffer: buf)
                return CIContext().createCGImage(img, from: img.extent)
            }
            if let cg {
                let allCats: [String] = Array(Set(items.flatMap { $0.c })).sorted()
                let allEq: [String] = Array(Set(items.map { $0.e }.filter { !$0.isEmpty })).sorted()
                let text: String = await ImportReader.text(from: cg)
                let seen: [String: Any]? = await CeladoAI.see(cg, cats: allCats, eq: allEq)
                let name: String = seen?["name"] as? String ?? ""
                let sign: String = seen?["sign"] as? String ?? ""
                strong = name + " " + sign
                weak += " " + String(text.prefix(400))
                cats = seen?["cats"] as? [String] ?? []
                eq = seen?["eq"] as? [String] ?? []
            }
        }
        return CeladoMatch.best(items, strong: strong, weak: weak, cats: cats, eq: eq).map(ExerciseEntity.init)
    }
}
#endif

// Einfache Zuordnung wie photoMatch in der Web-App: Namenswörter zählen, Gerät und Muskelgruppe geben etwas dazu
enum CeladoMatch {
    static let en: [(String, String)] = [
        (#"leg ?press"#, "beinpresse"),
        (#"chest ?press|bench ?press"#, "brustpresse"),
        (#"incline"#, "schragbank"),
        (#"lat ?pull|pull ?down|pulldown"#, "latzug"),
        (#"high ?row"#, "high row"),
        (#"low ?row|seated ?row|\brow(ing)?\b"#, "rudern"),
        (#"leg ?ext"#, "beinstrecker"),
        (#"seated ?leg ?curl"#, "beinbeuger sitzend"),
        (#"lying ?leg ?curl|prone ?leg ?curl"#, "beinbeuger liegend"),
        (#"leg ?curl"#, "beinbeuger"),
        (#"shoulder ?press|overhead ?press"#, "schulterpresse"),
        (#"rear ?delt|reverse ?fly"#, "reverse butterfly"),
        (#"pec ?(fly|deck)|butterfly|chest ?fly"#, "butterfly"),
        (#"abduct"#, "abduktoren"),
        (#"adduct"#, "adduktoren"),
        (#"hip ?thrust|glute ?drive"#, "hip thrust"),
        (#"glute ?kick"#, "glute kickback"),
        (#"standing ?calf"#, "wadenheben stehend"),
        (#"seated ?calf"#, "wadenheben sitzend"),
        (#"calf"#, "wadenheben"),
        (#"hack ?squat"#, "hackenschmidt"),
        (#"smith"#, "multipresse"),
        (#"assisted ?(chin|pull|dip)|chin ?dip|dip ?chin"#, "assistiert"),
        (#"\bdips?\b"#, "dip"),
        (#"back ?ext|lower ?back|hyperext"#, "ruckenstrecker hyperextensions"),
        (#"lateral ?raise"#, "seitheben"),
        (#"triceps|tricep"#, "trizeps"),
        (#"biceps|bicep|arm ?curl|preacher"#, "curl bizeps"),
        (#"abdominal|ab ?crunch|crunch"#, "crunch"),
        (#"cable ?cross|crossover"#, "cable flys"),
        (#"pullover"#, "uberzug"),
        (#"treadmill"#, "laufband"),
        (#"elliptical|cross ?trainer"#, "crosstrainer"),
        (#"stair|stepper|step ?mill"#, "stepper"),
        (#"\bbike\b|cycle|ergometer"#, "ergometer"),
        (#"rower|rowing ?machine"#, "rudergerat"),
        (#"torso|rotation"#, "rotation"),
        (#"squat"#, "kniebeuge")
    ]

    static func words(_ s: String) -> [String] {
        var t = " " + CeladoCatalog.norm(s) + " "
        for (re, de) in en {
            if let r = try? NSRegularExpression(pattern: re), r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil {
                t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: " \(de) ")
            }
        }
        let stop: Set<String> = ["und", "mit", "der", "die", "das", "fur", "machine", "maschine", "gerat", "station", "the", "and", "for", "with", "kg", "lbs"]
        return t.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init).filter { $0.count >= 3 && !stop.contains($0) }
    }

    static func best(_ items: [CeladoCatalog.Item], strong: String, weak: String, cats: [String], eq: [String]) -> [CeladoCatalog.Item] {
        let generic = Set(items.map { CeladoCatalog.norm($0.e) } + ["korpergewicht", "kabelzug", "hantel", "hantelbank", "bank"])
        let s = Array(Set(words(strong))).filter { !generic.contains($0) }
        let w = Array(Set(words(weak))).filter { !generic.contains($0) && !s.contains($0) }
        guard !s.isEmpty || !w.isEmpty else { return [] }
        var scored: [(CeladoCatalog.Item, Double)] = []
        for it in items {
            let n = CeladoCatalog.norm(it.n)
            let nw = n.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
            func hit(_ x: String) -> Double {
                if nw.contains(x) { return 2 }
                if n.contains(x) || nw.contains(where: { $0.count >= 5 && x.contains($0) }) { return 1 }
                return 0
            }
            var v = s.reduce(0) { $0 + hit($1) * 1.5 } + w.reduce(0) { $0 + hit($1) * 0.5 }
            guard v > 0 else { continue }
            if !eq.isEmpty, eq.contains(it.e) { v += 0.8 }
            if !cats.isEmpty, it.c.contains(where: { cats.contains($0) }) { v += 0.6 }
            scored.append((it, v - Double(nw.count) * 0.05))
        }
        // nur echte Namens-Treffer, höchstens vier
        return scored.filter { $0.1 >= 1.5 }.sorted { $0.1 > $1.1 }.prefix(4).map(\.0)
    }
}
