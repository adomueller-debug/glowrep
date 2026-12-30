import Foundation

// MARK: - Mitteilungen ordnen (Jonas 2026-12-30: abends kamen drei kurz hintereinander, Listen endeten mit „…“)
// Alle geplanten Mitteilungen gehen durch NotePlan: Was nah beieinander liegt, wird eine, sonst liegen 90 Minuten dazwischen.
// Supplemente fallen nie weg. Nur Foundation, deshalb einzeln prüfbar: bash tests/swift/mitteilungen.sh

struct NoteSupp: Equatable {
    let id: String, name: String, dose: String
    let day: String, time: String        // „2026-12-30“, „21:00“
    let at: Date
    var key: String { "\(id)_\(time)" }  // Schlüssel im Protokoll der Web-App
    var told: String { "supp.\(day).\(time)" }
}

struct NoteTrain {
    let day: String, title: String
    let count: Int, minutes: Int
    let at: Date
    let own: Bool                        // Uhrzeit selbst gewählt. Sonst nie eine nennen (Vorgabe ist keine Angabe des Nutzers)
    var told: String { "train.\(day).\(NotePlan.clock(at))" }
}

struct NoteBed {
    let day: String
    let remind: Date, bed: Date
    let minutes: Double                  // Schlaf bis zum Aufstehen
    var told: String { "bed.\(day)" }
}

struct NoteInput {
    var supps: [NoteSupp] = []
    var trains: [NoteTrain] = []
    var beds: [NoteBed] = []
    var back: Date?                      // Morgen nach einer Ausnahme
    var week: Date?                      // Wochenrückblick
}

struct Note: Equatable {
    enum Target: String { case supp, train, bed, back, week }
    let at: Date
    let title: String, body: String
    let target: Target                   // was ein Tipp öffnet
    let told: [String]                   // was damit gesagt ist (kommt nicht noch einmal)
    let supps: [NoteSupp]
}

enum NotePlan {
    static let gap: TimeInterval = 90 * 60      // Abstand zwischen zwei Mitteilungen
    static let near: TimeInterval = 30 * 60     // Supplemente so dicht hintereinander gehören zusammen
    static let lead: TimeInterval = 30 * 60     // Training: so lange vorher
    static let titleMax = 30, listMax = 60

    private struct Draft {
        var at: Date
        var supps: [NoteSupp] = []
        var train: NoteTrain?
        var bed: NoteBed?
        var back: String?
        var week: String?
    }

    // told: was schon angekündigt wurde. Sonst käme die Schlafenszeit nach „Supplemente, dann ins Bett“ beim nächsten Planen noch einmal
    static func build(_ x: NoteInput, now: Date, told: Set<String> = []) -> [Note] {
        var out: [Draft] = []
        for s in x.supps.filter({ $0.at > now && !told.contains($0.told) }).sorted(by: { ($0.at, $0.name) < ($1.at, $1.name) }) {
            if let i = out.indices.last, out[i].supps[0].day == s.day, s.at.timeIntervalSince(out[i].at) <= near { out[i].supps.append(s) }
            else { out.append(Draft(at: s.at, supps: [s])) }
        }
        for t in x.trains.sorted(by: { $0.at < $1.at }) where !told.contains(t.told) { place(t, now, &out) }
        for b in x.beds.sorted(by: { $0.remind < $1.remind }) where !told.contains(b.told) { place(b, now, &out) }
        if let d = x.back, d > now {
            let key = "back.\(day(d))"
            if !told.contains(key) {
                if let i = nearest(out, d, { _ in true }) { out[i].back = key } else { out.append(Draft(at: d, back: key)) }
            }
        }
        if let d = x.week, d > now {
            let key = "week.\(day(d))"
            if !told.contains(key) { place(week: key, d, &out) }
        }
        return out.filter { $0.at > now }.sorted { $0.at < $1.at }.map(note)
    }

    // Nächstliegende Mitteilung, näher als 90 Minuten
    private static func nearest(_ out: [Draft], _ at: Date, _ ok: (Draft) -> Bool) -> Int? {
        out.indices.filter { abs(out[$0].at.timeIntervalSince(at)) < gap && ok(out[$0]) }
            .min { abs(out[$0].at.timeIntervalSince(at)) < abs(out[$1].at.timeIntervalSince(at)) }
    }

    private static func place(_ t: NoteTrain, _ now: Date, _ out: inout [Draft]) {
        var want: Date = t.own ? t.at.addingTimeInterval(-lead) : t.at
        guard want > now else { return }
        let last: Date = t.own ? t.at : t.at.addingTimeInterval(gap)   // spätestens zum Beginn
        let fits = { (d: Draft) -> Bool in !d.supps.isEmpty && d.train == nil && d.at <= last }
        if let i = nearest(out, want, fits) { out[i].train = t; return }
        // Supplemente kurz nach dem Beginn: lieber früher ans Training erinnern
        if let next = out.filter({ $0.at > last && $0.at.timeIntervalSince(want) < gap }).map(\.at).min() {
            let early = next.addingTimeInterval(-gap)
            if early > now { want = early }
            if let i = nearest(out, want, fits) { out[i].train = t; return }
        }
        out.append(Draft(at: want, train: t))
    }

    private static func place(_ b: NoteBed, _ now: Date, _ out: inout [Draft]) {
        guard b.remind > now else { return }
        var at = b.remind
        for _ in 0..<4 {
            // Näher als 90 Minuten und noch vor dem Hinlegen: danach muss Platz sein
            let slide = { (o: [Draft]) -> Date? in
                o.map(\.at).filter { $0 <= b.bed && abs($0.timeIntervalSince(at)) < gap }.max()?.addingTimeInterval(gap)
            }
            if let i = nearest(out, at, { !$0.supps.isEmpty && $0.train == nil && $0.bed == nil }) {
                if out[i].at > b.bed {   // nach dem Hinlegen nimmt niemand mehr etwas
                    let others: [Draft] = out.indices.filter { $0 != i }.map { out[$0] }
                    let t: Date = slide(others) ?? at
                    guard t <= b.bed else { return }
                    out[i].at = t
                }
                out[i].bed = b
                return
            }
            guard let later = slide(out) else { break }
            guard later <= b.bed else { return }
            at = later
        }
        if out.contains(where: { $0.train != nil && $0.at > at && $0.at.timeIntervalSince(at) < gap }) { return }   // erst wird noch trainiert
        out.append(Draft(at: at, bed: b))
    }

    private static func place(week key: String, _ d: Date, _ out: inout [Draft]) {
        var at = d
        let after = { (o: [Draft]) -> Int? in
            o.indices.filter { o[$0].at >= at && o[$0].at.timeIntervalSince(at) < gap }.min { o[$0].at < o[$1].at }
        }
        if after(out) == nil, let prev = out.map(\.at).filter({ $0 < d && d.timeIntervalSince($0) < gap }).max() { at = prev.addingTimeInterval(gap) }
        if let i = after(out) { out[i].week = key } else { out.append(Draft(at: at, week: key)) }
    }

    // MARK: Texte: Titel höchstens 30 Zeichen, damit er neben der Uhrzeit ganz zu lesen ist

    private static func note(_ d: Draft) -> Note {
        var told: [String] = []
        for s in d.supps where !told.contains(s.told) { told.append(s.told) }
        told += [d.train?.told, d.bed?.told, d.back, d.week].compactMap { $0 }
        var title = "", body = "", extra: [String] = []
        let short: Bool = d.back != nil || d.week != nil
        let target: Note.Target
        if !d.supps.isEmpty {
            target = .supp
            (title, body) = supps(d.supps, d.train, d.bed, short)
        } else if let t = d.train {
            target = .train
            (title, body) = train(t)
        } else if let b = d.bed {
            target = .bed
            (title, body) = ("Bald ins Bett", bedLine(b, short))
        } else if d.back != nil {
            target = .back
            (title, body) = ("Dein Plan geht weiter", "Schau, was heute ansteht.")
        } else {
            target = .week
            (title, body) = ("Dein Wochenrückblick ist da", "Schau dir an, wie deine Woche lief.")
        }
        if d.back != nil, target != .back { extra.append("Dein Plan geht heute weiter.") }
        if d.week != nil, target != .week { extra.append("Dein Wochenrückblick ist da.") }
        return Note(at: d.at, title: title, body: ([body] + extra).joined(separator: " "), target: target, told: told, supps: d.supps)
    }

    // Auch für „In 15 Minuten erinnern“
    static func supps(_ list: [NoteSupp], _ t: NoteTrain? = nil, _ b: NoteBed? = nil, _ short: Bool = false) -> (String, String) {
        let one: Bool = list.count == 1
        let what: String = one ? "Supplement" : "Supplemente"
        let name: String = one ? label(list[0]) : what
        func fit(_ rest: String) -> String { (name + rest).count <= titleMax ? name + rest : what + rest }
        if let t {
            let first: String = one ? (name.count <= 40 ? "\(name)." : "Eins ist jetzt dran.") : (names(list, 40).map { $0 + "." } ?? "\(list.count) sind jetzt dran.")
            let go: String = t.title.count <= titleMax ? "Danach \(t.title)." : "Danach dein Training."
            return (fit(t.own ? ", Training um \(clock(t.at))" : " und Training"), first + " " + go)
        }
        if let b {
            let n: String = one ? "Eins ist jetzt dran." : "\(list.count) sind jetzt dran."
            return (fit(", dann ins Bett"), n + " " + bedLine(b, short))
        }
        if one {
            let dose = clean(list[0].dose)
            let tail: String = dose.isEmpty || dose.count > listMax ? "Zeit, es zu nehmen." : dose + ", jetzt nehmen."
            return name.count <= titleMax ? (name, tail) : ("Ein Supplement ist dran", name.count <= 2 * listMax ? name : "Tippe, um es zu sehen.")
        }
        return ("\(list.count) Supplemente \(part(list[0].time))", names(list, listMax).map { $0 + "." } ?? "Tippe, um sie zu sehen.")
    }

    private static func train(_ t: NoteTrain) -> (String, String) {
        let n: String = t.count == 1 ? "Eine Übung" : "\(t.count) Übungen"
        let what: String = t.count < 1 ? "" : t.minutes > 0 ? "\(n), etwa \(t.minutes) Minuten." : n + "."
        let title: String = t.own ? "\(t.title) um \(clock(t.at))" : "Heute: \(t.title)"
        if title.count <= titleMax { return (title, what.isEmpty ? "Schau, was heute ansteht." : what) }
        let name: String = t.title.count <= listMax ? t.title + "." : ""
        let body: String = [name, what].filter { !$0.isEmpty }.joined(separator: " ")
        return (t.own ? "Training um \(clock(t.at))" : "Dein Training heute", body.isEmpty ? "Schau, was heute ansteht." : body)
    }

    private static func bedLine(_ b: NoteBed, _ short: Bool) -> String {
        let to = "Leg dich um \(clock(b.bed)) hin"
        return short ? to + "." : "\(to), dann schläfst du \(hours(b.minutes))."
    }

    // Auf halbe Stunden gerundet: der Schlaf ist eine Schätzung
    static func hours(_ m: Double) -> String {
        let h: Double = (m / 30).rounded() / 2
        let t: String = h == h.rounded() ? "\(Int(h))" : "\(Int(h)),5"
        return (abs(h * 60 - m) < 1 ? "" : "rund ") + t + "\u{00A0}Stunden"
    }

    // „Kreatin, Vitamin D und 3 weitere“, nie abgeschnitten. nil: nicht einmal ein Name passt
    static func names(_ list: [NoteSupp], _ limit: Int) -> String? {
        let all: [String] = list.map(label)
        for k in stride(from: all.count, through: 1, by: -1) {
            let rest: Int = all.count - k
            var head: [String] = Array(all.prefix(k))
            head.append(rest == 0 ? head.removeLast() : rest == 1 ? "ein weiteres" : "\(rest) weitere")
            let s: String = head.count == 1 ? head[0] : head.dropLast().joined(separator: ", ") + " und " + head[head.count - 1]
            if s.count <= limit { return s }
        }
        return nil
    }

    private static func clean(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func label(_ s: NoteSupp) -> String {
        let n = clean(s.name)
        return n.isEmpty ? "Supplement" : n
    }

    private static func part(_ t: String) -> String {   // Grenzen wie SuppEditor.part
        let h: Int = Int(t.prefix(2)) ?? 0
        return h < 11 ? "am Morgen" : h < 15 ? "am Mittag" : h < 18 ? "am Nachmittag" : "am Abend"
    }

    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
