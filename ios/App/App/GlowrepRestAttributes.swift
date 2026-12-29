import ActivityKit
import AppIntents
import Foundation
import SwiftUI
import UIKit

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
        var tone: Int? = nil          // Tagesfarbe (GlowTone.rawValue), damit der Sperrbildschirm zur App passt
        var tickLabel: String? = nil  // Text des Knopfs: „Satz fertig“ oder beim Aufwärmen „Erledigt“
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

// "+15 s" im Sperrbildschirm: verlängert die laufende Pause
struct PlusRestIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause verlängern"
    static let isDiscoverable: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        await GlowrepLockTick.runPlus()
        return .result()
    }
}

// Verbindung zur App: die App setzt die handler (GlowrepTabs.swift). Im Widget bleiben sie leer.
@MainActor
enum GlowrepLockTick {
    static var handler: (() -> Void)?
    static var nextHandler: (() -> Void)?
    static var plusHandler: (() -> Void)?
    static func run() { handler?() }
    static func runNext() { nextHandler?() }
    static func runPlus() { plusHandler?() }
}

// MARK: - Tagesfarbe (App und Widget)
// celado ist fast schwarz-weiß. Die einzige Farbe ist die Tagesform aus der Erholung:
// Grün an guten Tagen, Bernstein an mittleren, Koralle an Tagen mit wenig Erholung.
// Ohne Health-Daten bleibt alles neutral (Graphit).
enum GlowTone: Int, Codable {
    case neutral = 0, good = 1, mid = 2, low = 3

    static func from(recovery: Int?) -> GlowTone {
        guard let r = recovery else { return .neutral }
        return r >= 67 ? .good : r >= 34 ? .mid : .low
    }

    var color: Color {
        switch self {
        case .good: return Color(red: 0.247, green: 0.639, blue: 0.420)      // #3FA36B
        case .mid: return Color(red: 0.878, green: 0.643, blue: 0.169)       // #E0A42B
        case .low: return Color(red: 0.894, green: 0.439, blue: 0.353)       // #E4705A
        case .neutral: return GlowTone.graphite
        }
    }

    // Dieselbe Farbe für Schrift und Symbole: im Hellen dunkler, sonst wäre sie auf Weiß zu blass (2,0 bis 3,1 statt über 4,5 zu 1)
    var textColor: Color {
        switch self {
        case .good: return GlowTone.text(0.169, 0.478, 0.310, dark: color)      // #2B7A4F
        case .mid: return GlowTone.text(0.561, 0.384, 0.0, dark: color)         // #8F6200
        case .low: return GlowTone.text(0.722, 0.271, 0.184, dark: color)       // #B8452F
        case .neutral: return GlowTone.graphite
        }
    }
    private static func text(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, dark: Color) -> Color {
        let night = UIColor(dark), day = UIColor(red: r, green: g, blue: b, alpha: 1)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? night : day })
    }

    // Graphit: im hellen Modus fast schwarz, im dunklen fast weiß (wie die Schrift), darauf die Gegenfarbe
    static let graphite = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.949, green: 0.949, blue: 0.969, alpha: 1)   // #F2F2F7
        : UIColor(red: 0.290, green: 0.416, blue: 0.561, alpha: 1) }) // Nebelblau #4A6A8F (Light Mode, Jonas 2026-12-14)
    static let onGraphite = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1)
        : UIColor.white })

    // Schrift auf einem Knopf in dieser Farbe
    // Immer dunkel: Weiß hätte auf Grün, Bernstein und Koralle nur 2,2 bis 3,2 zu 1 Kontrast
    var onColor: Color {
        switch self {
        case .neutral: return GlowTone.onGraphite
        case .good, .mid, .low: return Color(red: 0.110, green: 0.110, blue: 0.118)
        }
    }

    var label: String {
        switch self {
        case .good: return "guter Tag"
        case .mid: return "mittlerer Tag"
        case .low: return "ruhiger Tag"
        case .neutral: return ""
        }
    }
}
