import ActivityKit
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
    }
    var day: String          // z. B. "Tag B"
}
