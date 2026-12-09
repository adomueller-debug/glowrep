import Combine
import SwiftUI

// Farbsystem von celado: Graphit + Tagesfarbe.
// Alles Bedienbare (Knöpfe, Links, Schalter) ist Graphit. Die einzige Farbe der App ist die Tagesform
// (GlowTone in GlowrepRestAttributes.swift): Tab-Leiste, aktueller Satz, Pausen-Ring, Sperrbildschirm.
// Grün bleibt zusätzlich für „erledigt“, Rot für Warnungen. Daten-Diagramme (Ringe, Schlaf) behalten ihre Farben.
enum Glow {
    static let ink = GlowTone.graphite
    static let onInk = GlowTone.onGraphite
}

@MainActor
final class GlowTheme: ObservableObject {
    static let shared = GlowTheme()
    @Published private(set) var tone: GlowTone = .neutral
    private var bag: AnyCancellable?

    private init() {
        bag = GlowrepCoach.shared.$today
            .map { GlowTone.from(recovery: $0?.recovery.value) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] t in
                self?.tone = t
                GlowrepRest.shared.setTone(t)
            }
    }

    var day: Color { tone.color }
}

// Kleiner Punkt in der Tagesfarbe (z. B. vor dem Datum auf Home)
struct DayDot: View {
    @ObservedObject private var theme = GlowTheme.shared
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(theme.day).frame(width: size, height: size)
            .animation(.smooth, value: theme.tone)
    }
}

// Hauptknopf: Graphit mit weißer Schrift, groß und rund (Liquid Glass ab iOS 26)
struct InkButtonLabel: View {
    let title: String
    var symbol: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            if let s = symbol { Image(systemName: s) }
            Text(title)
        }
        .font(.headline)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

// MARK: - Zoom-Übergänge (ab iOS 18): eine Karte wächst in die Seite hinein, die sie öffnet.
// Vor iOS 18 bleibt der normale Übergang.

private struct GlowZoomKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var glowZoom: Namespace.ID? {
        get { self[GlowZoomKey.self] }
        set { self[GlowZoomKey.self] = newValue }
    }
}

// Merkt sich, welche Karte das nächste Sheet geöffnet hat (die Web-App öffnet es, nicht SwiftUI)
@MainActor
enum GlowZoom {
    private static var id: String?
    private static var at = Date.distantPast
    // Nur kurz gültig: öffnet sich kein Sheet, wächst ein späteres nicht aus einer alten Karte
    static var pending: String? {
        get { Date().timeIntervalSince(at) < 2 ? id : nil }
        set { id = newValue; at = newValue == nil ? .distantPast : Date() }
    }
}

extension View {
    @ViewBuilder func zoomSource(_ id: String, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let ns {
            self.matchedTransitionSource(id: id, in: ns)
        } else {
            self
        }
    }

    // Runde Quelle (Ringe auf Home): die Seite schrumpft beim Zurückwischen in einen Kreis statt in ein
    // Rechteck, das neben dem Ring landet und die Beschriftung überdeckt (Jonas-Video 2026-12-09)
    @ViewBuilder func zoomSourceCircle(_ id: String, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let ns {
            self.matchedTransitionSource(id: id, in: ns) { src in
                src.clipShape(Circle()).background(Color(uiColor: .secondarySystemGroupedBackground))
            }
        } else {
            self
        }
    }

    @ViewBuilder func zoomTarget(_ id: String?, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let ns, let id {
            self.navigationTransition(.zoom(sourceID: id, in: ns))
        } else {
            self
        }
    }
}
