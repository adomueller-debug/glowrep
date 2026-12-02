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

// Verbindung zur App: die App setzt den handler (GlowrepTabs.swift). Im Widget bleibt er leer.
@MainActor
enum GlowrepLockTick {
    static var handler: (() -> Void)?
    static func run() { handler?() }
}
