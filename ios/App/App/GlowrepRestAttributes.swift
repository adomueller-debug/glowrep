import ActivityKit
import AppIntents
import Foundation

// Pausen-Timer und laufendes Training als Live Activity (Sperrbildschirm und Dynamic Island).
// Diese Datei gehört zu App und Widget: die App startet die Activity, das Widget zeichnet sie.
struct GlowrepRestAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date      // Beginn der Pause (für den Fortschrittsbalken)
        var end: Date        // Ende der Pause
        var exercise: String // z. B. "Beinpresse"
        var next: String?    // z. B. "Satz 2 von 3"
        var workoutStart: Date? = nil // Start des laufenden Trainings (zählt hoch)
        var resting: Bool? = nil      // false: keine Pause, nur das laufende Training zeigen
        var canTick: Bool? = nil      // true: nächster Satz kann im Sperrbildschirm abgehakt werden
    }
    var day: String          // z. B. "Tag B"
}

// "Satz erledigt" im Sperrbildschirm. Ein LiveActivityIntent läuft im Prozess der App,
// auch wenn sie im Hintergrund liegt; die App hakt den Satz dann in der Web-App ab.
struct TickSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Satz abhaken"
    static let isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await GlowrepLockTick.run()
        return .result()
    }
}

// "Nächster Satz" im Sperrbildschirm: beendet die Pause (auch in der Minus-Zeit),
// danach zeigt die Activity den Satz mit "Satz erledigt".
struct NextSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Nächsten Satz starten"
    static let isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await GlowrepLockTick.runNext()
        return .result()
    }
}

// Verbindung zur App: die App setzt die handler (GlowrepTabs.swift). Im Widget bleiben sie leer.
@MainActor
enum GlowrepLockTick {
    static var handler: (() -> Void)?
    static var nextHandler: (() -> Void)?
    static func run() { handler?() }
    static func runNext() { nextHandler?() }
}
