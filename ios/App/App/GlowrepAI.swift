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

enum CeladoAI {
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
            let session = LanguageModelSession(instructions: """
            Du hilfst in einer Fitness-App, Übungen zu finden. Du liest, was die Person sucht, und ordnest es festen \
            Listen zu. Antworte nur mit Werten aus den Listen. Wenn etwas nicht erwähnt wird, lass das Feld leer.
            """)
            let prompt = """
            Suche: \(q)
            Muskelgruppen (Liste): \(cats.joined(separator: ", "))
            Geräte (Liste): \(eq.joined(separator: ", "))
            Ohne Geräte, zu Hause oder mit eigenem Körpergewicht bedeutet Körpergewicht.
            """
            do {
                let r = try await session.respond(to: prompt, generating: AIPickWish.self)
                return ["cats": keep(r.content.muskeln, in: cats), "eq": keep(r.content.geraete, in: eq)]
            } catch {
                return false
            }
        }
        #endif
        return false
    }
}

extension CeladoAI {
    // MARK: Training per Sprache
    // „Bankdrücken 3 mal 8 mit 60 Kilo, dann Rudern …“ → [{uebung, saetze, wdh, kg, sek}]. Zuordnung zum Katalog
    // und Plausibilität prüft die Web-App (voiceResolve). nil = Modell nicht da, dann Wort-Erkennung.
    static func voice(_ text: String) async -> [[String: Any]]? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 600, available else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: """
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
        guard !t.isEmpty, t.count <= 400, available else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let names = areas.compactMap { $0.count > 1 ? $0[1] : nil }
            let session = LanguageModelSession(instructions: """
            Eine Person beschreibt Beschwerden beim Training. Ordne sie Körperbereichen aus einer festen Liste zu.             Antworte nur mit Namen aus der Liste. Warnzeichen sind: Unfall oder Sturz, Schwellung, Taubheit oder Kribbeln,             Kraftverlust, sehr starke oder nächtliche Schmerzen, Fieber, Schmerzen in der Brust, Atemnot. Stelle keine Diagnose.
            """)
            do {
                let r = try await session.respond(to: "Beschreibung: \(t)\nBereiche (Liste): \(names.joined(separator: ", "))", generating: AIPainRead.self)
                let hit = keep(r.content.bereiche, in: names)
                let keys = areas.filter { $0.count > 1 && hit.contains($0[1]) }.map { $0[0] }
                return ["keys": keys, "red": r.content.warnzeichen]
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
        guard available else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 27.0, *) {
            let session = LanguageModelSession(instructions: """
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
struct AIPainRead {
    @Guide(description: "Betroffene Bereiche, kommagetrennt, nur Namen aus der Liste. Höchstens drei.")
    var bereiche: String
    @Guide(description: "true, wenn ein Warnzeichen genannt wird")
    var warnzeichen: Bool
}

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

@available(iOS 26.0, *)
@Generable
struct AIPickWish {
    @Guide(description: "Gesuchte Muskelgruppen, kommagetrennt, nur Werte aus der Liste der Muskelgruppen. Leer, wenn keine genannt.")
    var muskeln: String
    @Guide(description: "Gewünschte Geräte, kommagetrennt, nur Werte aus der Liste der Geräte. Leer, wenn egal.")
    var geraete: String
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
