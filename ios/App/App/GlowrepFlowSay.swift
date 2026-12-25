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
    private static func doing(_ x: FlowItem) -> String {
        switch x.sport {
        case "padel", "tennis", "fussball", "basketball", "volleyball", "handball", "hockey", "badminton", "tischtennis": return "spielst du \(x.name)"
        case "ski": return "fährst du Ski"
        case "rad": return "fährst du Rad"
        case "joggen": return "gehst du joggen"
        case "wandern": return "gehst du wandern"
        case "schwimmen": return "gehst du schwimmen"
        default: return "steht \(x.name) an"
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
