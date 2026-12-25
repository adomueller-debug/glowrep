import Foundation

// Feste Dateien auf dem iPhone (Application Support/celado). Die Web-App schreibt darüber, was ohne Konto gilt:
// „daten“ = Trainings, Plan und Ziele, „health-…“ = Puls und Gewicht aus Apple Health, „privat-…“ = Beschwerden bei einem Konto.
// localStorage kann iOS bei Platzmangel leeren, diese Dateien nicht. Lesefehler werfen: Wer sie als „leer“ meldet, löscht Daten.
enum GlowrepStore {
    enum Failure: LocalizedError {
        case name, damaged
        var errorDescription: String? { self == .name ? "Unbekannte Datei" : "Datei nicht lesbar" }
    }

    static func folder() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("celado", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // Nur eigene Namen, nie ein Pfad aus der Web-Ansicht
    static func valid(_ name: String) -> Bool {
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard !name.isEmpty, name.count <= 80, name.unicodeScalars.allSatisfy({ ok.contains($0) }) else { return false }
        return name == "daten" || name.hasPrefix("health-") || name.hasPrefix("privat-")
    }

    private static func url(_ name: String, backup: Bool = false) throws -> URL {
        guard valid(name) else { throw Failure.name }
        return try folder().appendingPathComponent(name + (backup ? ".bak" : ".json"))
    }

    private static func isJSON(_ d: Data) -> Bool { (try? JSONSerialization.jsonObject(with: d)) != nil }

    /// Inhalt, „“ wenn es die Datei nicht gibt. Beschädigt: Tageskopie. iPhone noch gesperrt: Fehler, die Web-App fragt noch einmal.
    static func load(_ name: String) throws -> String {
        let fm = FileManager.default, main = try url(name), copy = try url(name, backup: true)
        guard fm.fileExists(atPath: main.path) || fm.fileExists(atPath: copy.path) else { return "" }
        if fm.fileExists(atPath: main.path) {
            let d = try Data(contentsOf: main)
            if isJSON(d) { return String(decoding: d, as: UTF8.self) }
        }
        guard fm.fileExists(atPath: copy.path) else { throw Failure.damaged }
        let d = try Data(contentsOf: copy)
        guard isJSON(d) else { throw Failure.damaged }
        return String(decoding: d, as: UTF8.self)
    }

    /// Leerer Text löscht. fresh = nach „Alles zurücksetzen“: auch die Tageskopie weg.
    static func save(_ name: String, _ text: String, fresh: Bool = false) throws {
        let fm = FileManager.default, main = try url(name), copy = try url(name, backup: true)
        if text.isEmpty {
            for u in [main, copy] where fm.fileExists(atPath: u.path) { try fm.removeItem(at: u) }
            return
        }
        let data = Data(text.utf8)
        guard isJSON(data) else { throw Failure.damaged }
        if fresh {
            if fm.fileExists(atPath: copy.path) { try fm.removeItem(at: copy) }
        } else if age(copy) > 86_400, let old = try? Data(contentsOf: main), isJSON(old) {
            try write(old, to: copy, name: name)
        }
        try write(data, to: main, name: name)
    }

    private static func write(_ d: Data, to target: URL, name: String) throws {
        try d.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        // Werte aus Apple Health gehören nicht ins iPhone-Backup, celado liest sie danach neu aus Health
        if name.hasPrefix("health-") {
            var u = target, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try u.setResourceValues(v)
        }
    }

    private static func date(_ u: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
    }
    private static func age(_ u: URL) -> TimeInterval { date(u).map { Date().timeIntervalSince($0) } ?? .infinity }

    /// Wann „daten“ zuletzt geschrieben wurde
    static var saved: Date? { (try? url("daten")).flatMap(date) }

    /// Konto gelöscht: was zu diesem Konto auf dem iPhone lag
    static func wipeAccounts() {
        guard let dir = try? folder(), let all = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for u in all {
            let n: String = u.deletingPathExtension().lastPathComponent
            if n != "daten", !n.hasSuffix("-local") { try? FileManager.default.removeItem(at: u) }
        }
    }
}
