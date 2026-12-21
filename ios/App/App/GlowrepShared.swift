import Foundation
import Security

// Gemeinsam für App und Widget: Daten, die celado fürs Widget bereitlegt,
// und Supplements, die im Widget oder in einer Mitteilung abgehakt wurden.
// Geteilt wird über eine App Group (bezahltes Apple-Konto) oder, mit dem kostenlosen
// Konto, über den gemeinsamen Schlüsselbund (Keychain Sharing). Geht beides nicht,
// bleibt alles in der App und das Widget zeigt einen Hinweis.

enum GlowrepShared {
    static let groupID = "group.com.adomueller.glowrep"
    static let snapshotKey = "glowrep.widget.snapshot"
    static let pendingKey = "glowrep.supp.pending"

    static var groupDefaults: UserDefaults? {
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) != nil else { return nil }
        return UserDefaults(suiteName: groupID)
    }

    // Können App und Widget Daten teilen?
    static var canShare: Bool { groupDefaults != nil || Keychain.usable }

    // MARK: Speicher (App Group > Schlüsselbund > nur App)

    private static func read(_ key: String) -> Data? {
        if let g = groupDefaults { return g.data(forKey: key) }
        if Keychain.usable { return Keychain.read(key) }
        return UserDefaults.standard.data(forKey: key)
    }

    private static func write(_ key: String, _ data: Data?) {
        if let g = groupDefaults { g.set(data, forKey: key); return }
        if Keychain.usable { Keychain.write(key, data); return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func loadSnapshot() -> WidgetSnapshot? {
        guard let data = read(snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func saveSnapshot(_ snap: WidgetSnapshot) {
        if let data = try? JSONEncoder().encode(snap) { write(snapshotKey, data) }
    }

    private static func pendingList() -> [[String: Any]] {
        guard let data = read(pendingKey) else { return [] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }

    // Abgehakt außerhalb der App: wird beim nächsten Öffnen in die celado-Daten übernommen
    static func addPending(date: String, keys: [String], taken: Bool) {
        var list = pendingList()
        for key in keys {
            list.removeAll { ($0["date"] as? String) == date && ($0["key"] as? String) == key }
            list.append(["date": date, "key": key, "v": taken ? 1 : 0])
        }
        write(pendingKey, safeJSONData(list))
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
        let list = pendingList()
        guard !list.isEmpty else { return list }
        // Nur die gelesenen Einträge entfernen: hakt das Widget genau jetzt etwas ab, bleibt das stehen
        func same(_ a: [String: Any], _ b: [String: Any]) -> Bool {
            (a["date"] as? String) == (b["date"] as? String) && (a["key"] as? String) == (b["key"] as? String)
                && (a["v"] as? Int) == (b["v"] as? Int)
        }
        let rest = pendingList().filter { e in !list.contains { same($0, e) } }
        write(pendingKey, rest.isEmpty ? nil : safeJSONData(rest))
        return list
    }

    /// Konto gelöscht oder abgemeldet: alles, was die App und das Widget auf dem Gerät gemerkt haben, entfernen
    static func wipeLocal() {
        let prefixes = ["glowrep.", "celado.", "glow."]
        for d in [UserDefaults.standard, groupDefaults].compactMap({ $0 }) {
            for k in d.dictionaryRepresentation().keys where prefixes.contains(where: { k.hasPrefix($0) }) {
                d.removeObject(forKey: k)
            }
        }
        Keychain.wipe()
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

// Gemeinsamer Schlüsselbund von App und Widget. Die Gruppe ("<Team-ID>.com.adomueller.glowrep.shared")
// steht in beiden Info.plist als GlowrepKeychainGroup, die Freigabe in den *-Keychain.entitlements.
enum Keychain {
    private static let service = "glowrep.shared"
    private static var group: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "GlowrepKeychainGroup") as? String,
              !g.hasPrefix("$"), g.contains(".") else { return nil }
        return g
    }

    // Einmal prüfen, ob die gemeinsame Gruppe erlaubt ist (fehlt die Freigabe, meldet iOS einen Fehler)
    static let usable: Bool = {
        guard group != nil else { return false }
        return write("glowrep.probe", Data([1]))
    }()

    private static func query(_ key: String) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        if let g = group { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func read(_ key: String) -> Data? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    /// Alle Einträge von celado im Schlüsselbund löschen (Konto löschen/abmelden)
    static func wipe() {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let g = group { q[kSecAttrAccessGroup as String] = g }
        SecItemDelete(q as CFDictionary)
    }

    @discardableResult
    static func write(_ key: String, _ data: Data?) -> Bool {
        let q = query(key)
        guard let data else { return SecItemDelete(q as CFDictionary) == errSecSuccess }
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        var status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(q.merging(attrs) { $1 } as CFDictionary, nil) }
        return status == errSecSuccess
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

/// JSON-Daten ohne Absturz: JSONSerialization wirft bei NaN/Unendlich oder fremden Typen eine
/// Objective-C-Ausnahme, die `try?` nicht abfängt. Darum vorher prüfen.
func safeJSONData(_ object: Any) -> Data? {
    guard JSONSerialization.isValidJSONObject(object) else { return nil }
    return try? JSONSerialization.data(withJSONObject: object)
}
