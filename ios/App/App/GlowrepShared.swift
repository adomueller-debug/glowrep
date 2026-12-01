import Foundation

// Gemeinsam für App und Widget: Daten, die Glowrep fürs Widget bereitlegt,
// und Supplements, die im Widget oder in einer Mitteilung abgehakt wurden.
// Beide teilen sich einen Speicher (App Group). Ohne App Group (kostenloses
// Apple-Konto) bleibt alles in der App, das Widget zeigt dann einen Hinweis.

enum GlowrepShared {
    static let groupID = "group.com.adomueller.glowrep"
    static let snapshotKey = "glowrep.widget.snapshot"
    static let pendingKey = "glowrep.supp.pending"

    static var groupDefaults: UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil else { return nil }
        return UserDefaults(suiteName: groupID)
    }
    static var defaults: UserDefaults { groupDefaults ?? .standard }

    static func loadSnapshot() -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func saveSnapshot(_ snap: WidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snap) { defaults.set(data, forKey: snapshotKey) }
    }

    // Abgehakt außerhalb der App: wird beim nächsten Öffnen in die Glowrep-Daten übernommen
    static func addPending(date: String, keys: [String], taken: Bool) {
        var list = defaults.array(forKey: pendingKey) as? [[String: Any]] ?? []
        for key in keys {
            list.removeAll { ($0["date"] as? String) == date && ($0["key"] as? String) == key }
            list.append(["date": date, "key": key, "v": taken ? 1 : 0])
        }
        defaults.set(list, forKey: pendingKey)
        // Widget-Daten gleich mitziehen, damit das Häkchen sofort sichtbar ist
        if var snap = loadSnapshot(), date >= snap.suppDay {
            if date != snap.suppDay { // neuer Tag: alles wieder offen
                for i in snap.supps.indices { snap.supps[i].taken = false }
                snap.suppDate = date
            }
            for i in snap.supps.indices where keys.contains(snap.supps[i].key) { snap.supps[i].taken = taken }
            saveSnapshot(snap)
        }
    }

    static func takePending() -> [[String: Any]] {
        let list = defaults.array(forKey: pendingKey) as? [[String: Any]] ?? []
        if !list.isEmpty { defaults.removeObject(forKey: pendingKey) }
        return list
    }

    static func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ day: String, time: String = "00:00") -> Date? {
        let d = day.split(separator: "-").compactMap { Int($0) }, t = time.split(separator: ":").compactMap { Int($0) }
        guard d.count == 3, t.count == 2 else { return nil }
        return Calendar.current.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: t[0], minute: t[1]))
    }
}

// Was die Web-App (native-extras.js) fürs Widget berechnet
struct WidgetSnapshot: Codable {
    struct Supp: Codable, Hashable {
        var key: String      // "<id>_<HH:MM>", wie in profile.suppLog
        var t: String        // Uhrzeit
        var n: String        // Name
        var dose: String
        var taken: Bool
    }
    struct Day: Codable, Hashable {
        var d: String        // Datum YYYY-MM-DD
        var kind: String     // train, yoga, act, rest
        var title: String    // z. B. "Oberkörper-Volumen & Kondition"
        var sub: String      // z. B. "Tag D · ca. 70 min"
        var done: Bool       // erledigt (Sätze abgehakt bzw. Yoga eingetragen)
        var exDone: Int
        var exTotal: Int
    }
    var date: String         // Tag, für den "taken" und exDone gelten
    var days: [Day]          // diese und nächste Woche, Montag bis Sonntag
    var supps: [Supp]        // Supplements des Tages, nach Uhrzeit
    var suppDate: String?    // Tag, für den "taken" gilt (nach Abhaken im Widget evtl. neuer als date)
    var updated: Double

    var suppDay: String { suppDate ?? date }
    func day(_ d: String) -> Day? { days.first { $0.d == d } }
    // Supplements für einen Tag: abgehakt zählt nur am selben Tag
    func suppsFor(_ d: String) -> [Supp] {
        supps.map { var s = $0; if suppDay != d { s.taken = false }; return s }
    }
}
