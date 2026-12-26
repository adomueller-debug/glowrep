import Foundation

// MARK: - Reihenfolge des Tages (Jonas 2026-12-25): Daten und Sätze
// Erst Ski, dann Training: gerechnet wird in index.html (window.GW_FLOW), hier stehen die Werte und was Home dazu sagt.
// Nur Foundation, deshalb einzeln testbar. Ansichten: GlowrepFlow.swift

struct FlowItem: Identifiable, Equatable {
    enum Kind: String { case act, train, reha }
    let id: String             // 'train', 'reha' oder Sportart
    let kind: Kind
    let act: String            // Kennung der eingetragenen Sportart, sonst leer
    let sport: String
    let name: String
    var minutes: Int
    var slot: String           // m, n, a, d (direkt danach), leer = egal wann
    var time: String?          // feste Uhrzeit, wenn sie zur Reihenfolge passt
    var done = false
    var hand = false           // selbst abgehakt, lässt sich zurücknehmen
    var plus = false           // Training mit Reha direkt danach
    var days = 0               // Urlaubsblatt: an wie vielen Tagen
    var sid = ""               // fertiges Training: seine Einheit, ein Tipp öffnet die Zusammenfassung
    var did = ""               // „45 min, 7 Sätze“
    var at: Int?               // wann es wirklich war, Minuten seit Mitternacht
    var begun = false          // Training läuft

    init?(_ o: [String: Any]) {
        guard let k = o["k"] as? String, let kd = (o["kind"] as? String).flatMap(Kind.init) else { return nil }
        id = k
        kind = kd
        act = o["id"] as? String ?? ""
        sport = o["sp"] as? String ?? ""
        name = o["n"] as? String ?? ""
        minutes = (o["min"] as? NSNumber)?.intValue ?? 0
        slot = o["t"] as? String ?? ""
        time = o["time"] as? String
        done = o["done"] as? Bool ?? false
        hand = o["hand"] as? Bool ?? false
        plus = o["plus"] as? Bool ?? false
        days = (o["days"] as? NSNumber)?.intValue ?? 0
        sid = o["sid"] as? String ?? ""
        did = o["sub"] as? String ?? ""
        at = (o["at"] as? NSNumber)?.intValue
        begun = o["started"] as? Bool ?? false
    }

    var title: String { sport == "ski" ? "Ski fahren" : name }
    // „Morgens“ / „19 Uhr“
    var when: String { time.map(FlowSay.clock) ?? FlowSay.word(slot) }
    // Zeile auf Home. In der Ausnahme hat eine Sportart keine geplante Dauer, im Alltag ohne Uhrzeit steht nur die Dauer
    func info(phase: Bool) -> String {
        let len: String = HomeDuration.short(minutes) + (plus ? " mit Reha" : "")
        if time == nil, slot.isEmpty, !phase { return len }
        return kind == .act && phase && time == nil ? when : "\(when), \(len)"
    }
}

// Vorschlag nach einem harten Tag: kürzer, nur ausgeruhte Muskeln
struct FlowCut: Equatable {
    let area: String           // up = Oberkörper, low = Beine
    let title: String, lead: String, rest: String
    let minutes: Int

    init?(_ o: [String: Any]?) {
        guard let o, let t = o["title"] as? String else { return nil }
        title = t
        area = o["area"] as? String ?? "up"
        lead = o["lead"] as? String ?? ""
        rest = o["rest"] as? String ?? ""
        minutes = (o["min"] as? NSNumber)?.intValue ?? 0
    }
}

struct DayFlow: Equatable {
    var items: [FlowItem]
    var any = false            // Reihenfolge egal
    var phase = false          // in einer Ausnahme („Alltag anders?“)
    var short = false          // kurze Fassung ist übernommen
    var cut: FlowCut?

    init?(_ v: Any?) {
        guard let o = v as? [String: Any] else { return nil }
        items = (o["items"] as? [[String: Any]] ?? []).compactMap { FlowItem($0) }
        guard items.count > 1 else { return nil }
        any = o["any"] as? Bool ?? false
        phase = o["phase"] as? Bool ?? false
        short = o["short"] as? Bool ?? false
        cut = FlowCut(o["cut"] as? [String: Any])
    }

    // Ganzer Tag (GW_FLOW.day, GW_FLOW.closed): auch ein einzelner Punkt
    init?(day v: Any?) {
        guard let o = v as? [String: Any] else { return nil }
        items = (o["items"] as? [[String: Any]] ?? []).compactMap { FlowItem($0) }
        guard !items.isEmpty else { return nil }
        any = o["any"] as? Bool ?? false
        phase = o["phase"] as? Bool ?? false
    }

    var next: FlowItem? { items.first { !$0.done } }
    var train: FlowItem? { items.first { $0.kind == .train } }
    // Was groß in der Kachel steht. said: der Satz spricht über die Reihenfolge und hat den Knopf zum Abhaken.
    // Sonst (Rat, Frage, Abend) steht das Training groß und der Sport mit Kreis in der Zeile darunter
    func main(said: Bool, running: Bool) -> FlowItem? {
        let work = train ?? items.first { $0.kind != .act }
        if running { return work }
        guard let x = next else { return work }
        return said || x.kind != .act ? x : work
    }
    // Kürzer nur vorschlagen, wenn das Training jetzt dran ist
    var hard: FlowCut? { next?.kind == .train && items.contains(where: { $0.kind == .act && $0.done }) ? cut : nil }
}

// Welche Aufzeichnung zu welchem abgehakten Punkt gehört. Jede zählt einmal, was übrig bleibt, war nicht geplant (Jonas 2026-12-26)
enum FlowMatch {
    // sports: Sportart je Aufzeichnung von heute. planned: Kennung des Punkts -> Stelle in sports
    static func split(_ items: [FlowItem], _ sports: [String]) -> (planned: [String: Int], extra: [Int]) {
        var left: [Int] = Array(sports.indices)
        var planned: [String: Int] = [:]
        for x in items where x.kind == .act && x.done && x.sport != "andere" {
            guard let i = left.firstIndex(where: { sports[$0] == x.sport }) else { continue }
            planned[x.id] = left.remove(at: i)
        }
        return (planned, left)
    }
}

// Platz auf der Achse „Dein Tag“ (Jonas 2026-12-26, Entwurf B). Minuten seit Mitternacht, je kleiner der Rang, desto weiter oben
enum DayOrder {
    static let now = 50
    static func minutes(_ hm: String?) -> Int? {
        let p = (hm ?? "").split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }
    static func clock(_ m: Int) -> String { "\(m / 60):" + (m % 60 < 10 ? "0" : "") + "\(m % 60)" }

    static func rank(_ minute: Int, _ tie: Int = 0) -> Int { minute * 100 + tie }

    // Erledigtes steht, wo es war, nie nach jetzt. Offenes ohne Uhrzeit kommt nach jetzt, die Reihenfolge des Tages bleibt
    static func ranks(_ items: [FlowItem], starts: [String: Int], minute: Int) -> [String: Int] {
        var out: [String: Int] = [:]
        var last = 0
        for (i, x) in items.enumerated() {
            let tie: Int = min(i, 30)
            if x.done {
                let at: Int = starts[x.id] ?? x.at ?? minutes(x.time) ?? minute
                out[x.id] = rank(min(at, minute), tie)
            } else if let t = minutes(x.time) {
                last = max(last, rank(t, tie))
                out[x.id] = last
            } else {
                last = max(last + 1, rank(max(minute, FlowSay.due(x) ?? 0), now + 10 + tie))
                out[x.id] = last
            }
        }
        return out
    }

    // „Seit 2 Stunden offen“, in der ersten Viertelstunde noch nichts
    static func late(_ m: Int) -> String? {
        if m < 15 { return nil }
        if m < 60 { return "Seit \(m)\u{00A0}Minuten offen" }
        return m < 120 ? "Seit 1\u{00A0}Stunde offen" : "Seit \(m / 60)\u{00A0}Stunden offen"
    }
}

// Ausblick auf morgen (GW_FLOW.next), wenn für heute alles geschafft ist (Jonas 2026-12-25, Entwurf A)
struct NextDay: Equatable {
    let date: String
    let item: FlowItem?        // womit der Tag beginnt, nil: frei
    let more: Bool             // danach kommt noch etwas
    let phase: Bool
    let again: Bool            // dieselbe Sportart wie heute

    init?(_ v: Any?) {
        guard let o = v as? [String: Any], let d = o["date"] as? String else { return nil }
        date = d
        item = (o["item"] as? [String: Any]).flatMap { FlowItem($0) }
        more = o["more"] as? Bool ?? false
        phase = o["phase"] as? Bool ?? false
        again = o["again"] as? Bool ?? false
    }

    // „Morgen fährst du wieder Ski.“
    var say: String {
        guard let x = item else { return "Morgen ist frei, dein Körper holt auf." }
        switch x.kind {
        case .act: return "Morgen \(FlowSay.doing(x, again: again))."
        case .train: return "Morgen wartet \(x.name)."
        case .reha: return more ? "Morgen steht zuerst deine Reha an." : "Morgen steht nur deine Reha an."
        }
    }
    var title: String { item.map { "Morgen " + $0.name } ?? "Morgen frei" }
    // „Am Vormittag“ / „19 Uhr, 90 min“. In der Ausnahme hat eine Sportart keine geplante Dauer
    var info: String {
        guard let x = item else { return "Zeit für Erholung" }
        var when: String? = x.time.map(FlowSay.clock)
        if when == nil { when = ["m": "Am Vormittag", "n": "Am Nachmittag", "a": "Am Abend"][x.slot] }
        let long: String? = x.minutes > 0 && !(phase && x.kind == .act) ? HomeDuration.short(x.minutes) : nil
        let both: String = [when, long].compactMap { $0 }.joined(separator: ", ")
        return both.isEmpty ? "Egal wann" : both
    }
}

enum FlowSay {
    static let slots = ["m", "n", "a"]

    static func word(_ slot: String) -> String {
        switch slot {
        case "m": return "Morgens"
        case "n": return "Nachmittags"
        case "a": return "Abends"
        case "d": return "Direkt danach"
        default: return "Egal wann"
        }
    }

    // „19 Uhr“, „18:30 Uhr“
    static func clock(_ hm: String) -> String {
        let p = hm.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]) else { return hm }
        return (p[1] == "00" ? "\(h)" : "\(h):\(p[1])") + "\u{00A0}Uhr"
    }

    // „40 Minuten Ganzkörper“ / „Ski“
    static func what(_ x: FlowItem) -> String { x.kind == .act || x.minutes <= 0 ? x.name : HomeDuration.text(x.minutes) + " " + x.name }

    // „spielst du Padel“
    static func doing(_ x: FlowItem, again: Bool = false) -> String {
        let w: String = again ? "wieder " : ""
        switch x.sport {
        case "padel", "tennis", "fussball", "basketball", "volleyball", "handball", "hockey", "badminton", "tischtennis": return "spielst du \(w)\(x.name)"
        case "ski": return "fährst du \(w)Ski"
        case "rad": return "fährst du \(w)Rad"
        case "joggen": return "gehst du \(w)joggen"
        case "wandern": return "gehst du \(w)wandern"
        case "schwimmen": return "gehst du \(w)schwimmen"
        default: return "steht \(w)\(x.name) an"
        }
    }

    // Was danach kommt: „Am Nachmittag 40 Minuten Ganzkörper.“ / „Um 19 Uhr spielst du Padel.“
    static func later(_ x: FlowItem) -> String {
        if let t = x.time { return "Um \(clock(t)) " + (x.kind == .act ? doing(x) : what(x)) + "." }
        switch x.slot {
        case "m": return "Danach \(what(x))."
        case "n": return "Am Nachmittag \(what(x))."
        case "a": return "Am Abend \(what(x))."
        case "d": return "Direkt danach \(what(x))."
        default: return "Danach \(what(x))."
        }
    }

    // Ab wann der Punkt fällig ist (Minuten seit Mitternacht), damit Home am Nachmittag nicht noch vom Morgen spricht
    static func due(_ x: FlowItem) -> Int? {
        if let t = x.time {
            let p = t.split(separator: ":").compactMap { Int($0) }
            return p.count == 2 ? p[0] * 60 + p[1] : nil
        }
        switch x.slot {
        case "n": return 15 * 60
        case "a": return 18 * 60 + 30
        default: return nil
        }
    }

    // Satz für Home, nil: alles erledigt
    static func line(_ f: DayFlow, minute: Int) -> (lead: String, rest: String)? {
        guard let i = f.items.firstIndex(where: { !$0.done }) else { return nil }
        let x = f.items[i], then = f.items.dropFirst(i + 1).first { !$0.done }
        if let c = f.hard { return (c.lead, c.rest) }
        if let last = f.items.prefix(i).last {
            let lead = "\(last.name) geschafft."
            if x.kind == .act, let d = due(x), d > minute { return (lead, later(x)) }
            return (lead, "Jetzt noch \(what(x)).")
        }
        if f.any, let then { return ("Heute \(what(x)).", "\(then.name) machst du, wann es dir passt.") }
        guard let then else { return ("Heute \(what(x)).", "") }
        // Der zweite Punkt ist schon fällig, der erste aber nicht abgehakt
        if x.kind == .act, let d = due(then), minute >= d { return ("\(x.name) schon geschafft?", "Dann warten noch \(what(then)).") }
        return ("Heute zuerst \(x.name).", later(then))
    }
}
