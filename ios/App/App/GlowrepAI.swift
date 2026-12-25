import Foundation
import CoreGraphics
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Apples Modell auf dem Gerät (Jonas 2026-12-15)
// Grundsatz: Das Modell versteht nur Sprache und füllt feste Felder aus. Rechnen, Entscheiden und Speichern
// macht die App selbst, und alles wird gegen den eigenen Katalog geprüft. Ohne Apple Intelligence
// (ältere iPhones, iOS < 26) übernimmt eine einfache Wort-Erkennung in der Web-App (smartPick, voiceParse).
// Die Web-App fragt über glowrepAsk {type: "extra", action: "ai…"} an (GlowrepExtras.handle).

// Was die Apple-KI darf, einzeln abschaltbar (Einstellungen, Entwurf F10)
enum AIUse: String, CaseIterable {
    case ask, photo, plan, voice, pain
    var key: String { "glowrep.ai.off." + rawValue }     // true = aus, damit neue Nutzer ohne Eintrag alles haben
    var on: Bool { !UserDefaults.standard.bool(forKey: key) }
}

enum CeladoAI {
    static func on(_ use: AIUse) -> Bool { available && use.on }

    static var available: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    // Klartext für die Einstellungen: läuft das Modell auf diesem iPhone, und wenn nicht, warum nicht
    static var status: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return "Aktiv. Texte mit Funken-Zeichen hat dein iPhone formuliert."
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Aus. Schalte Apple Intelligence in den iPhone-Einstellungen ein, dann formuliert dein iPhone die Texte."
            case .unavailable(.deviceNotEligible):
                return "Dieses iPhone unterstützt Apple Intelligence nicht. celado nutzt feste Texte."
            case .unavailable(.modelNotReady):
                return "Das Sprachmodell wird gerade geladen. Das kann nach dem Einschalten einige Zeit dauern."
            default:
                return "Gerade nicht verfügbar. celado nutzt feste Texte."
            }
        }
        #endif
        return "Braucht iOS 26 und Apple Intelligence. celado nutzt feste Texte."
    }

    // Kurzform für die Kachel in den Einstellungen
    static var short: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return "Aktiv"
            case .unavailable(.appleIntelligenceNotEnabled): return "Aus"
            case .unavailable(.modelNotReady): return "Lädt"
            default: return "Nicht verfügbar"
            }
        }
        #endif
        return "Nicht verfügbar"
    }

    // Kommagetrennte Antwort des Modells auf die erlaubten Werte begrenzen (Groß-/Kleinschreibung egal)
    static func keep(_ raw: String, in allowed: [String]) -> [String] {
        let parts = raw.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        return allowed.filter { a in parts.contains(a.lowercased()) }
    }

    // MARK: Übungssuche in Alltagssprache
    // „etwas für den unteren Rücken ohne Geräte“ → {cats: ["Rücken"], eq: ["Körpergewicht"]}. Die Web-App filtert dann ihren Katalog.
    static func pick(_ body: [String: Any]) async -> Any {
        let q = (body["q"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cats = body["cats"] as? [String] ?? [], eq = body["eq"] as? [String] ?? []
        guard !q.isEmpty, q.count <= 200, available else { return false }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = CeladoAI.session(instructions: """
            Du hilfst in einer Fitness-App, Übungen zu finden. Du liest, was die Person sucht, und wählst passende \
            Werte aus festen Listen. Wenn etwas nicht erwähnt wird, lass die Liste leer.
            """)
            let prompt = """
            Suche: \(q)
            Ohne Geräte, zu Hause oder mit eigenem Körpergewicht bedeutet Körpergewicht.
            """
            // Feste Auswahllisten: das Modell kann nur Werte aus dem Katalog liefern (Apple: Guided Generation)
            if let r = try? await choose(session, prompt: prompt, lists: [
                ("muskeln", "Gesuchte Muskelgruppen", cats, 3),
                ("geraete", "Gewünschte Geräte, leer wenn egal", eq, 3)
            ]) {
                return ["cats": r.lists["muskeln"] ?? [], "eq": r.lists["geraete"] ?? []]
            }
            return false
        }
        #endif
        return false
    }

    // MARK: Kurzen Text natürlicher formulieren (Trainingsnotiz, Jonas 2026-12-19)
    // Zahlen, Namen und Wochentage bleiben: die Antwort zählt nur, wenn sie genau dieselben Zahlen enthält.
    static func rephrase(_ text: String) async -> String? {
        guard available, !text.isEmpty else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let s = CeladoAI.session(instructions: """
            Du formulierst kurze Trainingsnotizen in einer Fitness-App auf Deutsch um: freundlich, direkt, per du, \
            höchstens drei Sätze, keine Emojis. Behalte alle Zahlen, Einheiten, Übungsnamen und Wochentage genau bei. \
            Erfinde nichts dazu und lass nichts weg.
            """)
            guard let r = try? await s.respond(to: text) else { return nil }
            let out = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty, out.count <= text.count * 2, numbers(out) == numbers(text), dayWords(out) == dayWords(text) else { return nil }
            return out
        }
        #endif
        return nil
    }

    // Wochentage und „morgen“ müssen gleich bleiben: die KI machte aus „am Freitag“ „Morgen ist wieder Montag“ (KI-Tester 2026-12-24)
    static func dayWords(_ s: String) -> [String] {
        let words = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag", "morgen", "übermorgen", "heute", "gestern", "woche"]
        let low = s.lowercased()
        return words.filter { w in low.components(separatedBy: CharacterSet.letters.inverted).contains(w) }
    }

    static func numbers(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        for ch in s {
            if ch.isNumber || (ch == "," && !cur.isEmpty) { cur.append(ch) } else if !cur.isEmpty { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out.map { $0.hasSuffix(",") ? String($0.dropLast()) : $0 }.sorted()
    }

    // Einmal vorwärmen, wenn eine KI-Ansicht aufgeht: Apples Modell lädt schon, während die Person tippt oder spricht
    nonisolated(unsafe) private static var warmed = Date.distantPast
    static func warm() {
        guard available, Date().timeIntervalSince(warmed) > 60 else { return }
        warmed = Date()
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { LanguageModelSession().prewarm() }
        #endif
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
extension CeladoAI {
    // MARK: Ein Ort für die Modellwahl (Vorbereitung Pro, Jonas 2026-12-16)
    // Alle KI-Funktionen holen ihre Session hier. Heute immer Apples Modell auf dem iPhone (gratis, privat).
    // Später für Pro: ab iOS 27 nimmt LanguageModelSession jedes Modell nach Apples LanguageModel-Protokoll,
    // z. B. Apples großes Server-Modell (Private Cloud Compute) oder Claude. Dann nur hier umschalten,
    // Werkzeuge, Prüfungen und Oberfläche bleiben gleich. Was das kostet, entscheidet Jonas vorher.
    static func session(tools: [any Tool] = [], instructions: String) -> LanguageModelSession {
        LanguageModelSession(model: SystemLanguageModel.default, tools: tools, instructions: instructions)
    }

    // Antwort mit festen Auswahllisten (DynamicGenerationSchema, anyOf): jede Liste nur mit erlaubten Werten,
    // dazu höchstens ein Ja/Nein-Feld. Leere Listen werden weggelassen.
    struct Choice { var lists: [String: [String]] = [:]; var flag = false }

    static func choose(_ session: LanguageModelSession, prompt: String,
                       lists: [(name: String, desc: String, from: [String], max: Int)],
                       flag: (name: String, desc: String)? = nil) async throws -> Choice {
        var props: [DynamicGenerationSchema.Property] = []
        for l in lists where !l.from.isEmpty {
            let item = DynamicGenerationSchema(name: l.name + "_wert", anyOf: l.from)
            let arr = DynamicGenerationSchema(arrayOf: item, minimumElements: 0, maximumElements: l.max)
            props.append(DynamicGenerationSchema.Property(name: l.name, description: l.desc, schema: arr))
        }
        if let f = flag {
            props.append(DynamicGenerationSchema.Property(name: f.name, description: f.desc, schema: DynamicGenerationSchema(type: Bool.self)))
        }
        guard !props.isEmpty else { return Choice() }
        let schema = try GenerationSchema(root: DynamicGenerationSchema(name: "auswahl", properties: props), dependencies: [])
        let c = try await session.respond(to: prompt, schema: schema).content
        var out = Choice()
        for l in lists where !l.from.isEmpty {
            let got = (try? c.value([String].self, forProperty: l.name)) ?? []
            out.lists[l.name] = l.from.filter { got.contains($0) }
        }
        if let f = flag { out.flag = (try? c.value(Bool.self, forProperty: f.name)) ?? false }
        return out
    }
}
#endif

extension CeladoAI {
    // MARK: Training per Sprache
    // „Bankdrücken 3 mal 8 mit 60 Kilo, dann Rudern …“ → [{uebung, saetze, wdh, kg, sek}]. Zuordnung zum Katalog
    // und Plausibilität prüft die Web-App (voiceResolve). nil = Modell nicht da, dann Wort-Erkennung.
    static func voice(_ text: String) async -> [[String: Any]]? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 600, on(.voice) else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = CeladoAI.session(instructions: """
            Du liest, was eine Person nach dem Krafttraining sagt, und schreibst jede genannte Übung als Eintrag auf.             Übernimm Zahlen genau so, wie sie gesagt wurden. Erfinde nichts. Unbekannte Zahlen sind 0.             „3 mal 8“ heißt 3 Sätze mit je 8 Wiederholungen. Gewicht in Kilogramm, Haltezeit in Sekunden.
            """)
            do {
                let r = try await session.respond(to: t, generating: AIVoiceLog.self)
                return r.content.eintraege.prefix(8).map {
                    ["uebung": $0.uebung, "saetze": $0.saetze, "wdh": $0.wiederholungen, "kg": $0.kilogramm, "sek": $0.sekunden]
                }
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

extension CeladoAI {
    // MARK: Beschwerden in eigenen Worten
    // „Schulter zwickt beim Drücken“ → Bereich(e) aus der Reha-Liste + Warnzeichen. Die Web-App ergänzt mit Wort-Erkennung (painResolve).
    static func pain(_ text: String, areas: [[String]]) async -> [String: Any]? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 400, on(.pain) else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let names = areas.compactMap { $0.count > 1 ? $0[1] : nil }
            let session = CeladoAI.session(instructions: """
            Eine Person beschreibt Beschwerden beim Training. Ordne sie Körperbereichen aus einer festen Liste zu. \
            Warnzeichen sind: Unfall oder Sturz, Schwellung, Taubheit oder Kribbeln, Kraftverlust, sehr starke oder \
            nächtliche Schmerzen, Fieber, Schmerzen in der Brust, Atemnot, Schwindel. Stelle keine Diagnose.
            """)
            do {
                let r = try await choose(session, prompt: "Beschreibung: \(t)",
                                         lists: [("bereiche", "Betroffene Körperbereiche", names, 3)],
                                         flag: ("warnzeichen", "true, wenn ein Warnzeichen genannt wird"))
                let hit = r.lists["bereiche"] ?? []
                let keys = areas.filter { $0.count > 1 && hit.contains($0[1]) }.map { $0[0] }
                return ["keys": keys, "red": r.flag]
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

extension CeladoAI {
    // MARK: Übung per Foto (iOS 27: Apples Modell versteht Bilder)
    // Bild eines Geräts oder Screenshot → {name, sign, cats, eq}. Die Zuordnung zum Katalog macht die Web-App (photoMatch).
    // nil = kein Apple Intelligence oder iOS < 27, dann zählt nur die Texterkennung des Schilds.
    static func see(_ image: CGImage, cats: [String], eq: [String]) async -> [String: Any]? {
        guard on(.photo) else { return nil }
        #if canImport(FoundationModels) && compiler(>=6.4)  // Bilder im Prompt erst ab iOS-27-SDK (Xcode 27); Xcode 26 der KI-Tester überspringt das
        if #available(iOS 27.0, *) {
            let session = CeladoAI.session(instructions: """
            Du erkennst auf Fotos aus dem Fitnessstudio, welches Trainingsgerät oder welche Übung zu sehen ist. \
            Nenne den üblichen deutschen Namen, zum Beispiel Beinpresse, Latzug, Brustpresse, Beinstrecker, Rudern am Kabel. \
            Schreib Text auf einem Schild am Gerät genau so ab, wie er dort steht. Erfinde nichts. \
            Wenn du etwas nicht erkennst, lass das Feld leer.
            """)
            do {
                let r = try await session.respond(generating: AIPhotoRead.self, options: GenerationOptions(samplingMode: .greedy)) {
                    """
                    Welches Gerät oder welche Übung zeigt dieses Foto?
                    Muskelgruppen (Liste): \(cats.joined(separator: ", "))
                    Geräte (Liste): \(eq.joined(separator: ", "))
                    """
                    Attachment(image)
                }
                let c = r.content
                return ["name": c.uebung, "sign": c.schild, "cats": keep(c.muskeln, in: cats), "eq": keep(c.geraet, in: eq)]
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AIVoiceEntry {
    @Guide(description: "Name der Übung, so wie gesagt")
    var uebung: String
    @Guide(description: "Anzahl Sätze, 0 wenn nicht gesagt")
    var saetze: Int
    @Guide(description: "Wiederholungen pro Satz, 0 wenn nicht gesagt")
    var wiederholungen: Int
    @Guide(description: "Gewicht in Kilogramm, 0 wenn nicht gesagt")
    var kilogramm: Double
    @Guide(description: "Haltezeit in Sekunden, 0 wenn nicht gesagt")
    var sekunden: Int
}

@available(iOS 26.0, *)
@Generable
struct AIVoiceLog {
    @Guide(description: "Ein Eintrag pro genannter Übung")
    var eintraege: [AIVoiceEntry]
}

@available(iOS 27.0, *)
@Generable
struct AIPhotoRead {
    @Guide(description: "Üblicher deutscher Name des Geräts oder der Übung, z. B. Beinpresse. Leer, wenn unklar.")
    var uebung: String
    @Guide(description: "Text auf dem Schild am Gerät, genau abgeschrieben. Leer, wenn kein Schild zu sehen ist.")
    var schild: String
    @Guide(description: "Trainierte Muskelgruppen, kommagetrennt, nur Werte aus der Liste der Muskelgruppen. Höchstens zwei.")
    var muskeln: String
    @Guide(description: "Art des Geräts, ein Wert aus der Liste der Geräte. Leer, wenn unklar.")
    var geraet: String
}
#endif
