import Foundation

// „Gut zu wissen“ (Jonas 2026-12-24): geprüfte Fakten mit Quelle. Nur Foundation, deshalb einzeln testbar.
// Regeln: Jede Zahl steht so in der Quelle. Reine Zusammenhänge heißen auch so. Apple KI schreibt hier nie etwas dazu.
// Ansicht, Speicher und Auswahl des Tages: GlowrepFacts.swift. Test der Sammlung: node tests/fakten.test.js

enum FactTopic: String, CaseIterable {
    case sleep, recovery, strength, endurance, food, daily
    var title: String {
        switch self {
        case .sleep: return "Schlaf"
        case .recovery: return "Erholung"
        case .strength: return "Krafttraining"
        case .endurance: return "Ausdauer"
        case .food: return "Ernährung"
        case .daily: return "Alltag"
        }
    }
}

// Wann ein Fakt besonders gut passt
enum FactWhen { case training, rest, shortNight, losing }

struct Fact: Identifiable, Equatable {
    let id: String
    let topic: FactTopic
    let title: String          // Zeile auf Home
    let text: String           // zwei bis drei Sätze im Blatt
    let tip: String            // was man damit anfängt, wenn nichts Persönliches vorliegt
    let source: String         // „Übersicht aus 23 Studien, 2019“
    let url: String
    var when: [FactWhen] = []
    var sports: [String] = []  // nur zeigen, wenn eine dieser Sportarten gewählt ist
    var pause: String? = nil   // ein Satz für die Satzpause
    var words: [String] = []   // Satzpause: nur bei Übungen mit einem dieser Wörter im Namen
    var except: [String] = []  // aber nicht bei diesen
}

struct FactContext: Equatable {
    var day = 0                // Tagesnummer: um Mitternacht kommt der nächste Fakt
    var bed: Date?             // empfohlene Schlafenszeit, nil bei Tagschlaf
    var training: String?      // heute geplantes Training
    var time: String?          // selbst gewählte Uhrzeit, „16:30“
    var next: String?          // Training morgen
    var shortNight = false
    var weight: Double?        // letzte Messung, nur auf dem Gerät
    var losing = false
    var sports: Set<String>?   // nil: nichts gewählt, alles zeigen
}

enum FactRules {
    static let gap = 28        // Tage, bis ein Fakt wiederkommt

    // Fester Zufall: am selben Tag immer dieselbe Reihenfolge (hashValue wechselt bei jedem Start)
    static func roll(_ s: String) -> UInt32 {
        s.utf8.reduce(2_166_136_261 as UInt32) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }

    static func allowed(_ f: Fact, _ c: FactContext) -> Bool {
        if f.when.contains(.losing), !c.losing { return false }
        guard !f.sports.isEmpty, let mine = c.sports else { return true }
        return f.sports.contains(where: mine.contains)
    }

    static func fit(_ f: Fact, _ c: FactContext) -> Int {
        f.when.reduce(0) { n, w in
            switch w {
            case .training: return n + (c.training != nil ? 2 : 0)
            case .rest: return n + (c.training == nil ? 2 : 0)
            case .shortNight: return n + (c.shortNight ? 3 : 0)
            case .losing: return n + (c.losing ? 1 : 0)
            }
        }
    }

    // seen: Fakt -> Tagesnummer der letzten Anzeige. less: Thema -> wie oft „Interessiert mich nicht“
    static func pick(_ pool: [Fact], _ c: FactContext, day: Int, seen: [String: Int], hidden: Set<String>, less: [String: Int]) -> Fact? {
        let all = pool.filter { allowed($0, c) && !hidden.contains($0.id) }
        let fresh = all.filter { day - (seen[$0.id] ?? -10_000) >= gap }
        // Alles schon gezeigt: den nehmen, der am längsten her ist
        if fresh.isEmpty { return all.min { (seen[$0.id] ?? 0, $0.id) < (seen[$1.id] ?? 0, $1.id) } }
        // Abwechslung: nicht an zwei Tagen hintereinander dasselbe Thema
        let last = Set(all.filter { day - (seen[$0.id] ?? -10_000) == 1 }.map(\.topic))
        func score(_ f: Fact) -> Int { fit(f, c) - (last.contains(f.topic) ? 3 : 0) - 3 * (less[f.topic.rawValue] ?? 0) }
        return fresh.max { a, b in
            let x = score(a), y = score(b)
            return x != y ? x < y : roll("\(day)|\(a.id)") < roll("\(day)|\(b.id)")
        }
    }

    // Satzpause: erst ein Fakt zu genau dieser Übung, dann ein allgemeiner. Nichts wiederholen, lieber still bleiben
    static func pause(_ name: String, day: Int, seen: [String: Int], hidden: Set<String>) -> Fact? {
        let low = name.lowercased()
        let open = Fact.all.filter { $0.pause != nil && !hidden.contains($0.id) && day - (seen["p|" + $0.id] ?? -10_000) >= gap }
        let own = open.filter { f in f.words.contains { low.contains($0) } && !f.except.contains { low.contains($0) } }
        let pool = own.isEmpty ? open.filter(\.words.isEmpty) : own
        return pool.max { roll("\(day)|\($0.id)") < roll("\(day)|\($1.id)") }
    }

    // Einheit und Zahl nicht trennen
    static func glue(_ s: String) -> String {
        s.replacingOccurrences(of: #"(\d) (?=(kg|g|h|min|Wdh|°C|%|Uhr|Stunden?|Minuten?|Tage|Studien|Schritte|Wochen)\b|%)"#, with: "$1\u{00A0}", options: .regularExpression)
    }

    // „Für dich heute“ aus eigenen Werten. nil: nichts Passendes da, dann steht der allgemeine Tipp
    static func personal(_ f: Fact, _ c: FactContext, clock: (Date) -> String) -> String? {
        func before(_ h: Double) -> String? { c.bed.map { clock($0.addingTimeInterval(-h * 3600)) } }
        switch f.id {
        case "dusche":
            guard let b = c.bed, let t = before(1.5) else { return nil }
            return "Du solltest um \(clock(b)) Uhr ins Bett. Dusche dafür gegen \(t) Uhr warm."
        case "kaffee":
            guard let b = c.bed, let t = before(9) else { return nil }
            return "Für \(clock(b)) Uhr im Bett trinkst du den letzten Kaffee am besten bis \(t) Uhr."
        case "licht":
            guard let t = before(3) else { return nil }
            return "Dimme das Licht heute ab etwa \(t) Uhr."
        case "regelmaessig":
            guard let b = c.bed else { return nil }
            return "Nach deinem Schlafplan geht es heute um \(clock(b)) Uhr ins Bett. Bleib auch am Wochenende in der Nähe."
        case "eiweiss":
            guard let w = c.weight, w >= 40, w <= 200 else { return nil }
            return "Bei deinem Gewicht sind das etwa \(Int((w * 1.6 / 5).rounded()) * 5) g Eiweiß am Tag."
        case "nachtaufbau":
            guard let n = c.next else { return nil }
            return "Morgen steht \(n) an. Eine gute Nacht vorher lohnt sich."
        case "koffeintraining":
            guard let t = c.training, let at = c.time, let m = minutes(at), m >= 60, m <= 17 * 60 else { return nil }
            return "\(t) ist um \(at) Uhr geplant. Der Kaffee passt gegen \(hhmm(m - 60)) Uhr."
        default: return nil
        }
    }

    static func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }
    static func hhmm(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
}

extension Fact {
    static func == (a: Fact, b: Fact) -> Bool { a.id == b.id }

    // Home: ohne die Fakten zu einzelnen Übungen, die gehören in deren Satzpause und auf die Seite Training
    static let home: [Fact] = all.filter(\.words.isEmpty)
    static let all: [Fact] = sleep + recovery + strength + muscles + other

    static let sleep: [Fact] = [
        Fact(id: "dusche", topic: .sleep, title: "Warm duschen hilft beim Einschlafen",
             text: "Wer 1 bis 2 Stunden vor dem Schlafen warm duscht oder badet, schläft im Schnitt etwa 10 Minuten schneller ein. Danach kühlt der Körper schneller ab, und genau das macht müde.",
             tip: "Dusche 1 bis 2 Stunden vor dem Schlafen warm, bei etwa 40 °C.",
             source: "Übersichtsarbeit, 2019", url: "https://pubmed.ncbi.nlm.nih.gov/31102877/", when: [.shortNight]),
        Fact(id: "warmzimmer", topic: .sleep, title: "Zu warme Zimmer stören den Schlaf",
             text: "Steigt die Temperatur im Schlafzimmer von 25 auf 30 °C, sinkt der Anteil der Zeit, die man wirklich schläft, um 5 bis 10 %. Gemessen wurde das bei älteren Menschen über fast 11.000 Nächte. Wie warm es sein darf, ist aber bei jedem anders.",
             tip: "Lüfte vor dem Schlafen. Für die meisten Erwachsenen sind 16 bis 18 °C ein guter Start.",
             source: "Messung bei 50 älteren Menschen, 2023", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC10529213/", when: [.shortNight]),
        Fact(id: "licht", topic: .sleep, title: "Gedimmtes Licht macht müde",
             text: "Fachleute empfehlen, das Licht schon 3 Stunden vor dem Schlafen stark zu dimmen. Helles Licht am Abend stellt die innere Uhr nach hinten.",
             tip: "Schalte abends die Deckenlampe aus und nimm eine kleine, warme Lampe.",
             source: "Empfehlung von Schlafforschern, 2022", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC8929548/"),
        Fact(id: "bildschirm", topic: .sleep, title: "Das Handy im Bett kostet Schlaf",
             text: "In einer Umfrage unter 45.202 Studierenden ging jede Stunde Bildschirm im Bett mit 24 Minuten weniger Schlaf einher. Ob das Handy die Ursache ist, zeigt eine Umfrage nicht.",
             tip: "Lade das Handy heute Nacht außerhalb des Betts.",
             source: "Umfrage in Norwegen, 2025", url: "https://www.frontiersin.org/articles/10.3389/fpsyt.2025.1548273/full", when: [.shortNight]),
        Fact(id: "kaffee", topic: .sleep, title: "Kaffee am Nachmittag wirkt bis in die Nacht",
             text: "Viel Koffein (400 mg, etwa vier Tassen) kostete in einer Studie noch 6 Stunden vor dem Schlafen über eine Stunde Schlaf. Die 12 Teilnehmer merkten das selbst kaum.",
             tip: "Trink den letzten Kaffee am frühen Nachmittag.",
             source: "Studie mit 12 Personen, 2013", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC3805807/", when: [.shortNight]),
        Fact(id: "regelmaessig", topic: .sleep, title: "Regelmäßig schlafen zählt mehr als lange schlafen",
             text: "Bei rund 61.000 Menschen hing ein regelmäßiger Schlaf stärker mit einem längeren Leben zusammen als die Schlafdauer. Die Messung dauerte eine Woche und zeigt einen Zusammenhang, keine Ursache.",
             tip: "Geh möglichst jeden Tag zur ähnlichen Zeit ins Bett, auch am Wochenende.",
             source: "Langzeitstudie, 2024", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC10782501/", when: [.rest]),
        Fact(id: "alkohol", topic: .sleep, title: "Schon zwei Gläser verändern den Schlaf",
             text: "Alkohol verkürzt den Traumschlaf (REM). Das beginnt bei etwa zwei Getränken und nimmt mit jeder weiteren Menge zu. Dass man schneller einschläft, gleicht das nicht aus.",
             tip: "Nach einem Abend mit Alkohol darf das Training am nächsten Tag leichter sein.",
             source: "Übersicht aus 27 Studien, 2025", url: "https://research.monash.edu/en/publications/the-effect-of-alcohol-on-subsequent-sleep-in-healthy-adults-a-sys/"),
        Fact(id: "abendsport", topic: .sleep, title: "Abends trainieren stört den Schlaf meist nicht",
             text: "Sport in den 4 Stunden vor dem Schlafen verschlechterte den Schlaf im Schnitt nicht. Nur sehr hartes Training in der letzten Stunde kann das Einschlafen verzögern.",
             tip: "Lass nach einem harten Training mindestens eine Stunde bis zum Schlafen.",
             source: "Übersicht aus 23 Studien, 2018", url: "https://pubmed.ncbi.nlm.nih.gov/30374942/", when: [.training]),
        Fact(id: "tiefschlaf", topic: .sleep, title: "Tiefschlaf kommt vor allem früh in der Nacht",
             text: "Der meiste Tiefschlaf liegt in der ersten Hälfte der Nacht. Gegen Morgen werden dafür die Traumphasen länger. Wer zu früh aufsteht, verliert deshalb vor allem Traumschlaf.",
             tip: "Plane genug Zeit ein, damit beide Hälften der Nacht hineinpassen.",
             source: "Fachbuch-Kapitel, StatPearls", url: "https://www.ncbi.nlm.nih.gov/books/NBK526132/")
    ]

    static let recovery: [Fact] = [
        Fact(id: "nachtaufbau", topic: .recovery, title: "Schlechter Schlaf bremst den Muskelaufbau",
             text: "Nach einer Nacht ganz ohne Schlaf bauten 13 junge Erwachsene 18 % weniger Muskeleiweiß auf als nach normalem Schlaf. Eine einzelne kurze Nacht ist damit nicht gleichzusetzen, die Richtung ist aber klar.",
             tip: "Schlaf zählt zum Training dazu. Plane ihn genauso fest ein.",
             source: "Studie mit 13 Personen, 2021", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7785053/", when: [.shortNight, .rest]),
        Fact(id: "eisbad", topic: .recovery, title: "Eisbad direkt nach dem Krafttraining? Besser nicht",
             text: "Wer nach jedem Krafttraining kalt badet, baut wahrscheinlich etwas weniger Muskeln auf. Der Unterschied ist klein, und die Studien dazu sind nicht besonders stark.",
             tip: "Leg kalte Bäder lieber auf Tage ohne Krafttraining.",
             source: "Übersicht aus 8 Studien, 2024", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC11235606/", when: [.training]),
        Fact(id: "massage", topic: .recovery, title: "Massage hilft am besten gegen Muskelkater",
             text: "Im Vergleich vieler Methoden senkte Massage den Muskelkater und die Müdigkeit am stärksten. Kompressionskleidung und Bäder halfen auch, aber weniger.",
             tip: "Schon ein paar Minuten mit den Händen an den schweren Stellen sind einen Versuch wert.",
             source: "Übersicht aus 99 Studien, 2018", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5932411/", when: [.rest]),
        Fact(id: "locker", topic: .recovery, title: "Lockere Bewegung lindert Muskelkater",
             text: "Ruhiges Bewegen nach dem Sport senkte den Muskelkater spürbar. Gegen die Müdigkeit half es dagegen nicht.",
             tip: "Ein Spaziergang oder lockeres Radeln genügt.",
             source: "Übersicht aus 99 Studien, 2018", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5932411/", when: [.rest]),
        Fact(id: "dehnkater", topic: .recovery, title: "Dehnen hilft nicht gegen Muskelkater",
             text: "Dehnen nach dem Training senkte den Muskelkater in Studien nicht. Für die Beweglichkeit ist es trotzdem sinnvoll.",
             tip: "Dehne, weil du beweglicher werden willst, nicht wegen des Muskelkaters.",
             source: "Übersicht aus 99 Studien, 2018", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5932411/", when: [.training]),
        Fact(id: "mittagsschlaf", topic: .recovery, title: "Ein Mittagsschlaf macht schneller",
             text: "Nach 25 bis 90 Minuten Mittagsschlaf schnitten Sportler in Sprinttests besser ab. Auf die reine Kraft hatte er keinen klaren Einfluss.",
             tip: "Plane nach dem Aufwachen etwa eine Stunde ein, bis du hart trainierst.",
             source: "Übersicht aus 18 Studien, 2023", url: "https://link.springer.com/article/10.1007/s40279-023-01920-2", when: [.shortNight]),
        Fact(id: "pause10", topic: .recovery, title: "Eine Trainingspause ist schnell aufgeholt",
             text: "Eine Gruppe trainierte 20 Wochen am Stück, die andere machte mittendrin 10 Wochen Pause. Am Ende waren beide ähnlich stark, denn nach der Pause ging es besonders schnell voran. Alle waren Anfänger.",
             tip: "Fällt eine Woche aus, mach einfach weiter.",
             source: "Studie mit 42 Personen, 2024", url: "https://pubmed.ncbi.nlm.nih.gov/39364857/", when: [.rest])
    ]

    static let strength: [Fact] = [
        Fact(id: "langepause", topic: .strength, title: "Lange Satzpausen machen stärker",
             text: "Trainierte Männer pausierten 8 Wochen lang entweder 1 oder 3 Minuten. Mit 3 Minuten wurden sie bei Kniebeuge und Bankdrücken stärker, und auch die Oberschenkel wuchsen mehr.",
             tip: "Nimm dir bei den schweren Übungen 2 bis 3 Minuten.",
             source: "Studie mit 21 Personen, 2016", url: "https://pubmed.ncbi.nlm.nih.gov/26605807/", when: [.training],
             pause: "Nicht hetzen: Mit 3 statt 1 Minute Pause wurden Trainierte in einer Studie stärker."),
        Fact(id: "limit", topic: .strength, title: "Muskeln wachsen nah am Limit",
             text: "Je näher ein Satz ans Ende der Kraft geht, desto mehr wachsen die Muskeln. Für reine Kraft ist das nicht nötig, da zählt eher schweres Gewicht.",
             tip: "Hör für Muskelaufbau auf, wenn noch höchstens 5 saubere Wiederholungen gehen würden.",
             source: "Übersicht aus 55 Studien, 2024", url: "https://www.eurekalert.org/news-releases/1053119", when: [.training],
             pause: "Für Muskelaufbau reicht es, wenn am Satzende noch 0 bis 5 Wiederholungen möglich wären."),
        Fact(id: "leichtschwer", topic: .strength, title: "Auch leichte Gewichte bauen Muskeln auf",
             text: "Mit leichten, mittleren und schweren Gewichten wuchsen die Muskeln ähnlich, wenn die Sätze anstrengend waren. Stärker wurde man aber mit schwereren Gewichten.",
             tip: "Ist ein Gewicht besetzt, nimm ein leichteres und mach mehr Wiederholungen.",
             source: "Übersicht aus 28 Studien, 2020", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC8126497/", when: [.training],
             pause: "Gewicht besetzt? Leichter mit mehr Wiederholungen baut ähnlich viel Muskel auf."),
        Fact(id: "aufteilen", topic: .strength, title: "Zwei oder drei Tage pro Muskel sind gleich gut",
             text: "Bei gleicher Zahl an Sätzen brachten zwei und drei Trainingstage pro Muskel ähnlich viel Kraft und Muskelmasse. Wichtiger ist, wie viele Sätze in der Woche zusammenkommen.",
             tip: "Verteile deine Sätze so, wie es in deine Woche passt.",
             source: "Studie mit 28 Personen, 2019", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC6724585/"),
        Fact(id: "kurzdehnen", topic: .strength, title: "Kurzes Dehnen vor dem Training ist in Ordnung",
             text: "Bis 60 Sekunden Dehnen pro Muskel kosten nur 1 bis 2 % Kraft. Wer länger dehnt, verliert für kurze Zeit 4 bis 7,5 %.",
             tip: "Dehne vor schweren Sätzen kurz, langes Dehnen passt besser danach.",
             source: "Übersichtsarbeit, 2019", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC6895680/", when: [.training]),
        Fact(id: "beweglich", topic: .strength, title: "Krafttraining macht so beweglich wie Dehnen",
             text: "Im direkten Vergleich verbesserten Krafttraining und Dehnen die Beweglichkeit ähnlich gut.",
             tip: "Bewege die Gewichte kontrolliert über den ganzen Weg, den du ohne Schmerzen schaffst.",
             source: "Übersicht aus 11 Studien, 2021", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC8067745/",
             pause: "Krafttraining macht im Vergleich ähnlich beweglich wie Dehnen."),
        Fact(id: "verletzung", topic: .strength, title: "Krafttraining schützt vor Sportverletzungen",
             text: "In Studien mit 7.738 Sportlern gab es mit Krafttraining im Schnitt 66 % weniger Verletzungen als ohne. Die Teilnehmer waren 12 bis 40 Jahre alt.",
             tip: "Lass das Krafttraining auch dann drin, wenn dein anderer Sport gerade Saison hat.",
             source: "Übersicht aus 6 Studien, 2018", url: "https://pubmed.ncbi.nlm.nih.gov/30131332/",
             pause: "Mit Krafttraining gab es in Studien im Schnitt 66 % weniger Sportverletzungen."),
        Fact(id: "supersatz", topic: .strength, title: "Supersätze sparen über ein Drittel der Zeit",
             text: "Zwei Übungen im Wechsel verkürzten das Training um etwa 37 %. Kraft und Muskeln entwickelten sich ähnlich, es fühlt sich aber anstrengender an.",
             tip: "Wenig Zeit? Zieh im Plan eine Übung auf eine andere, dann wird ein Supersatz daraus.",
             source: "Übersicht aus 19 Studien, 2025", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC12011898/", when: [.training]),
        Fact(id: "musik", topic: .strength, title: "Musik macht Training leichter",
             text: "Mit Musik leisteten Menschen etwas mehr, und die Anstrengung fühlte sich geringer an. Schnelle Musik half mehr als langsame.",
             tip: "Heb dir deine schnellste Musik für die schweren Sätze auf.",
             source: "Übersicht aus 139 Studien, 2020", url: "https://research.usq.edu.au/item/q57x6/effects-of-music-in-exercise-and-sport-a-meta-analytic-review", when: [.training],
             pause: "Schnelle Musik hilft: Das Training fühlt sich leichter an, und man leistet etwas mehr."),
        Fact(id: "eineStunde", topic: .strength, title: "Schon 30 bis 60 Minuten Kraft pro Woche zählen",
             text: "Menschen mit Muskeltraining hatten ein um 10 bis 20 % geringeres Sterberisiko. Am deutlichsten war das bei 30 bis 60 Minuten pro Woche. Das ist ein Zusammenhang, kein Beweis.",
             tip: "Auch eine kurze Einheit ist besser als keine.",
             source: "Übersicht aus 16 Studien, 2022", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC9209691/")
    ]

    // Zu einzelnen Übungen: vor allem für die Satzpause
    static let muscles: [Fact] = [
        Fact(id: "bizepsdenken", topic: .strength, title: "An den Muskel denken lässt ihn wachsen",
             text: "Anfänger sollten sich beim Training entweder auf den Muskel oder auf das Gewicht konzentrieren. Der Armbeuger wuchs mit Blick auf den Muskel um 12,4 %, sonst um 6,9 %.",
             tip: "Spann bei Curls bewusst den Bizeps an, statt nur das Gewicht zu heben.",
             source: "Studie mit 30 Personen, 2018", url: "https://pubmed.ncbi.nlm.nih.gov/29533715/", when: [.training],
             pause: "Denk beim Beugen an den Bizeps: In einer Studie wuchs er so fast doppelt so stark.", words: ["bizeps", "bayesian", "scott", "sz-curl", "hammer", "konzentrationscurl", "schrägbank-curl", "langhantel-curl", "spider", "curls am kabel"]),
        Fact(id: "trizepskopf", topic: .strength, title: "Trizeps wächst über Kopf besser",
             text: "Derselbe Mensch trainierte einen Arm über Kopf, den anderen am Körper. Nach 12 Wochen war der Trizeps über Kopf um 19,9 % gewachsen, am Körper um 13,9 %.",
             tip: "Nimm eine Trizeps-Übung über Kopf in deinen Plan.",
             source: "Studie mit 21 Personen, 2022", url: "https://pubmed.ncbi.nlm.nih.gov/35819335/", when: [.training],
             pause: "Über Kopf wuchs der Trizeps in einer Studie stärker als mit den Armen am Körper.", words: ["trizeps", "french press"]),
        Fact(id: "beinbeuger", topic: .strength, title: "Beinbeuger wachsen im Sitzen stärker",
             text: "Im Sitzen ist die Oberschenkelrückseite stärker gedehnt. Nach 12 Wochen war sie dort um 14 % gewachsen, im Liegen um 9 %.",
             tip: "Hast du die Wahl, nimm die Maschine zum Sitzen.",
             source: "Studie mit 20 Personen, 2021", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7969179/", when: [.training],
             pause: "Im Sitzen wuchs die Oberschenkelrückseite um 14 %, im Liegen um 9 %.", words: ["beinbeuger"]),
        Fact(id: "waden", topic: .strength, title: "Waden trainierst du besser im Stehen",
             text: "Im Stehen wuchs der äußere Wadenmuskel in 12 Wochen um 12,4 %, im Sitzen nur um 1,7 %. Der tiefe Wadenmuskel wuchs in beiden Fällen ähnlich.",
             tip: "Mach Wadenheben vor allem mit gestreckten Knien.",
             source: "Studie mit 14 Personen, 2023", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC10753835/", when: [.training],
             pause: "Im Stehen wuchs der äußere Wadenmuskel um 12 %, im Sitzen nur um 2 %.", words: ["wadenheben"]),
        Fact(id: "po", topic: .strength, title: "Hip Thrust oder Kniebeuge? Für den Po gleich gut",
             text: "Nach 9 Wochen war der große Pomuskel mit beiden Übungen ähnlich gewachsen. Die Kniebeuge trainierte dazu die Oberschenkel stärker.",
             tip: "Nimm die Übung, die sich für dich besser anfühlt.",
             source: "Studie mit 34 Personen, 2023", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC10593473/", when: [.training],
             pause: "Hip Thrust und Kniebeuge lassen den Po ähnlich stark wachsen.", words: ["hip thrust", "kniebeuge"]),
        Fact(id: "schraegbank", topic: .strength, title: "Die Schrägbank stärkt die obere Brust",
             text: "Nach 8 Wochen war die obere Brust mit Schrägbankdrücken stärker gewachsen als mit flachem Bankdrücken. In der Mitte und unten gab es keinen klaren Unterschied.",
             tip: "Willst du oben mehr aufbauen, tausch ein flaches Drücken gegen ein schräges.",
             source: "Studie mit 47 Anfängern, 2020", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7449336/", when: [.training],
             pause: "Die obere Brust wächst mit der Schrägbank stärker als mit der Flachbank.", words: ["bankdrücken", "schrägbankdrücken", "schrägbank-brust", "brustpresse"]),
        Fact(id: "seitheben", topic: .strength, title: "Seitheben: Kabel und Kurzhantel sind gleich gut",
             text: "Trainierte machten 8 Wochen lang mit einem Arm Seitheben am Kabel, mit dem anderen mit Kurzhantel. Die Schulter wuchs auf beiden Seiten gleich.",
             tip: "Nimm, was gerade frei ist.",
             source: "Studie mit 24 Personen, 2025", url: "https://www.frontiersin.org/journals/physiology/articles/10.3389/fphys.2025.1611468/full", when: [.training],
             pause: "Seitheben am Kabel oder mit Kurzhantel: Die Schulter wuchs in einer Studie gleich.", words: ["seitheben"], except: ["vorgebeugt"]),
        Fact(id: "latzug", topic: .strength, title: "Beim Latzug ist der mittlere Griff ein guter Start",
             text: "Mit engem und mittlerem Griff schafften Trainierte etwas mehr Gewicht als mit sehr weitem. Der breite Rückenmuskel arbeitete bei mittlerem und weitem Griff ähnlich stark.",
             tip: "Greif etwa eineinhalbmal so breit wie deine Schultern.",
             source: "Messung der Muskelaktivität, 2014", url: "https://pubmed.ncbi.nlm.nih.gov/24662157/", when: [.training],
             pause: "Mittlerer und weiter Griff fordern den Rücken beim Latzug ähnlich stark.", words: ["latzug"]),
        Fact(id: "tief", topic: .strength, title: "Tiefer beugen bringt den Beinen mehr",
             text: "An den Beinen wuchsen die Muskeln mit dem vollen Bewegungsweg meist stärker als mit halben Wiederholungen. Für Arme und Oberkörper ist das noch unklar.",
             tip: "Geh so tief, wie du es sauber und ohne Schmerzen schaffst.",
             source: "Übersicht aus 6 Studien, 2020", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC6977096/", when: [.training],
             pause: "Der volle Weg lohnt sich: Beine wachsen damit meist stärker als mit halben Wiederholungen.", words: ["squat", "beinpresse", "beinstrecker", "ausfallschritt"]),
        Fact(id: "bauchfett", topic: .strength, title: "Bauchübungen verbrennen kein Bauchfett",
             text: "Training an einer Stelle lässt das Fett nicht gezielt dort verschwinden. Das zeigen Studien mit 1.158 Menschen. Die Bauchmuskeln werden trotzdem stärker.",
             tip: "Weniger Bauchfett kommt über die Ernährung und Bewegung insgesamt.",
             source: "Übersicht aus 13 Studien, 2022", url: "https://doi.org/10.5114/HM.2022.110373",
             pause: "Bauchübungen machen den Bauch stark, das Fett darüber verschwindet nicht gezielt.", words: ["crunch", "bauchmaschine", "sit-up", "beinheben hängend", "beinheben liegend", "unterarmstütz", "hollow", "v-ups"])
    ]

    static let other: [Fact] = [
        Fact(id: "laufkraft", topic: .endurance, title: "Schweres Krafttraining macht das Laufen leichter",
             text: "Läufer mit schwerem Krafttraining verbrauchten beim gleichen Tempo etwas weniger Energie. Der Effekt ist klein, zeigte sich aber über viele Geschwindigkeiten.",
             tip: "Behalte in der Laufsaison ein bis zwei schwere Beinübungen im Plan.",
             source: "Übersicht aus 31 Studien, 2024", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC11052887/", sports: ["joggen"]),
        Fact(id: "kohlenhydrate", topic: .endurance, title: "Lange Touren brauchen Nachschub",
             text: "Bei 2 bis 3 Stunden Ausdauer helfen etwa 60 g Kohlenhydrate pro Stunde. Bei rund einer Stunde reichen kleine Mengen. Bist du gemütlich unterwegs, brauchst du weniger.",
             tip: "60 g stecken zum Beispiel in zwei bis drei Bananen.",
             source: "Übersichtsarbeit, 2014", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC4008807/", sports: ["rad", "ski", "wandern", "joggen"]),
        Fact(id: "schritte", topic: .daily, title: "7.000 Schritte bringen schon viel",
             text: "Bei etwa 7.000 Schritten am Tag war das Sterberisiko um 47 % geringer als bei sehr wenig Bewegung. Auch 4.000 waren besser als 2.000. Das ist ein Zusammenhang, kein Beweis.",
             tip: "10.000 sind kein Muss. Jeder zusätzliche Weg zählt.",
             source: "Übersicht aus 57 Studien, 2025", url: "https://pubmed.ncbi.nlm.nih.gov/40713949/", when: [.rest]),
        Fact(id: "kurzkraeftig", topic: .daily, title: "Dreimal eine Minute außer Atem zählt",
             text: "Menschen ohne Sport, die im Alltag etwa dreimal am Tag kurz kräftig außer Atem kamen, hatten ein um 38 bis 40 % geringeres Sterberisiko. Ob das die Ursache ist, bleibt offen.",
             tip: "Nimm heute eine Treppe zügig.",
             source: "Langzeitstudie mit 25.241 Personen, 2022", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC9800274/", when: [.rest]),
        Fact(id: "nachdemessen", topic: .daily, title: "Kurz gehen nach dem Essen hilft",
             text: "Schon 2 bis 5 Minuten lockeres Gehen nach dem Essen dämpfen den Anstieg des Blutzuckers. Stehen hilft auch, aber weniger.",
             tip: "Geh nach der nächsten Mahlzeit eine kleine Runde.",
             source: "Übersicht aus 7 Studien, 2022", url: "https://link.springer.com/article/10.1007/s40279-022-01649-4", when: [.rest]),
        Fact(id: "eiweiss", topic: .food, title: "1,6 g Eiweiß pro Kilo reichen den meisten",
             text: "Zusätzliches Eiweiß half beim Muskelaufbau bis etwa 1,6 g pro Kilo Körpergewicht am Tag. Darüber war im Schnitt kaum noch ein Vorteil zu sehen.",
             tip: "Verteile das Eiweiß auf deine Mahlzeiten, so wie es dir passt.",
             source: "Übersicht aus 49 Studien, 2018", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5867436/"),
        Fact(id: "eiweisszeit", topic: .food, title: "Den Shake musst du nicht sofort trinken",
             text: "Eiweiß direkt vor oder direkt nach dem Training machte über 10 Wochen keinen Unterschied. Die kleine Studie lief mit trainierten Männern.",
             tip: "Achte auf die Menge am ganzen Tag, nicht auf die Minute.",
             source: "Studie mit 21 Personen, 2017", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC5214805/", when: [.training],
             pause: "Kein Stress mit dem Shake: Eiweiß vor oder nach dem Training wirkte in einer Studie gleich."),
        Fact(id: "abnehmeneiweiss", topic: .food, title: "Beim Abnehmen schützt Eiweiß die Muskeln",
             text: "40 junge Männer aßen 4 Wochen lang deutlich weniger und trainierten hart. Mit 2,4 g Eiweiß pro Kilo gewannen sie 1,2 kg fettfreie Masse, mit 1,2 g fast nichts. Auch Fett ging mehr weg.",
             tip: "Iss zu jeder Mahlzeit etwas mit viel Eiweiß.",
             source: "Studie mit 40 Personen, 2016", url: "https://pubmed.ncbi.nlm.nih.gov/26817506/", when: [.losing]),
        Fact(id: "kreatin", topic: .food, title: "Kreatin wirkt mit Krafttraining nachweislich",
             text: "Mit Kreatin und Krafttraining stieg die Kraft im Oberkörper um gut 4 kg mehr als ohne, in den Beinen um gut 11 kg. Bei Frauen ist das noch kaum untersucht.",
             tip: "Bei Nierenproblemen oder Medikamenten frag vorher ärztlich nach.",
             source: "Übersicht aus 23 Studien, 2024", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC11547435/"),
        Fact(id: "koffeintraining", topic: .food, title: "Kaffee vor dem Training kann helfen",
             text: "Koffein verbessert die Leistung bei 3 bis 6 mg pro Kilo Körpergewicht, manchen reichen schon 2 mg. Üblich ist die Einnahme etwa eine Stunde vorher. Wie stark es wirkt, ist sehr unterschiedlich.",
             tip: "Trainierst du abends, lass den Kaffee lieber weg, sonst leidet der Schlaf.",
             source: "Stellungnahme einer Fachgesellschaft, 2021", url: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7777221/", when: [.training])
    ]
}
