import Combine
import SwiftUI

// Farbsystem von celado: Graphit + Tagesfarbe.
// Alles Bedienbare (Knöpfe, Links, Schalter) ist Graphit. Die einzige Farbe der App ist die Tagesform
// (GlowTone in GlowrepRestAttributes.swift): Tab-Leiste, aktueller Satz, Pausen-Ring, Sperrbildschirm.
// Grün bleibt zusätzlich für „erledigt“, Rot für Warnungen. Daten-Diagramme (Ringe, Schlaf) behalten ihre Farben.
enum Glow {
    static let ink = GlowTone.graphite
    static let onInk = GlowTone.onGraphite
    // Light Mode „Nebelblau“ (Jonas 2026-12-14): Graphit war im Hellen zu dunkel und bedrückend.
    // Knöpfe und Symbole Nebelblau #4A6A8F, Symbol-Kacheln hell #E3EAF3, Schalter #5B82B0, Grund #F2F4F8.
    // Der Dunkelmodus bleibt wie er war (Graphit hell, Schalter grün, Systemgrund).
    static let soft = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.949, green: 0.949, blue: 0.969, alpha: 1)
        : UIColor(red: 0.890, green: 0.918, blue: 0.953, alpha: 1) })  // #E3EAF3
    static let onSoft = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1)
        : UIColor(red: 0.290, green: 0.416, blue: 0.561, alpha: 1) })  // #4A6A8F
    static let toggle = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor.systemGreen
        : UIColor(red: 0.357, green: 0.510, blue: 0.690, alpha: 1) })  // #5B82B0
    static let bg = Color(uiBg)
    static let uiBg = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor.systemGroupedBackground.resolvedColor(with: $0)
        : UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1) }  // #F2F4F8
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

    @ViewBuilder func zoomTarget(_ id: String?, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let ns, let id {
            self.navigationTransition(.zoom(sourceID: id, in: ns))
        } else {
            self
        }
    }
}

// MARK: - VoiceOver und SF-Symbole (Apple-Design-Prüfung 2026-12-14)
// VoiceOver las bei vielen Symbolen den technischen Namen vor („dumbbell.fill“, „figure.arms.open“, KI-Tester 13.12.2026).
// HIG accessibility.md › VoiceOver: jedes Bild, das etwas bedeutet, braucht eine Beschreibung; reine Deko wird ausgeblendet.
// Symbole mit eigener Bedeutung (Bestwert, erledigt …) bekommen einen deutschen Namen, alle anderen stehen neben Text
// und werden für VoiceOver ausgeblendet. Reine Symbol-Knöpfe tragen ihren Namen am Knopf (.accessibilityLabel).
enum SymbolA11y {
    static func label(_ name: String) -> String? {
        switch name {
        case "trophy", "trophy.fill": return "Bestwert"
        case "checkmark.circle.fill", "checkmark.seal.fill": return "Erledigt"
        case "checkmark": return "Ausgewählt"
        case "exclamationmark", "exclamationmark.circle.fill", "exclamationmark.triangle.fill": return "Achtung"
        case "questionmark.circle.fill": return "Nicht zugeordnet"
        case "wifi.exclamationmark": return "Keine Verbindung"
        default: return nil
        }
    }
}

struct SymbolA11yModifier: ViewModifier {
    let name: String
    func body(content: Content) -> some View {
        if let l = SymbolA11y.label(name) {
            content.accessibilityLabel(l)
        } else {
            content.accessibilityHidden(true)
        }
    }
}

extension View {
    /// Für `Image(systemName:)`: deutscher Name für bedeutungstragende Symbole, sonst für VoiceOver ausgeblendet.
    func symbolA11y(_ name: String) -> some View { modifier(SymbolA11yModifier(name: name)) }
}

extension View {
    /// Vergrößert nur die Tippfläche um `inset` pt je Seite, ohne das Layout zu verschieben
    /// (HIG accessibility.md › Controls: Standard 44 × 44 pt). Im Label eines Buttons anwenden.
    func tapArea(_ inset: CGFloat = 8) -> some View {
        padding(inset).contentShape(Rectangle()).padding(-inset)
    }
    // Nur nach oben und unten größer: für flache Knöpfe, die eng nebeneinander stehen
    func tapTall(_ inset: CGFloat = 8) -> some View {
        padding(.vertical, inset).contentShape(Rectangle()).padding(.vertical, -inset)
    }
}

// MARK: - Große Schrift (Bedienungshilfen-Größen ab AX1)
// HIG typography.md › Supporting Dynamic Type: bei großer Schrift Layout umstellen statt abschneiden.
// Kacheln, die sonst nebeneinander stehen, rücken dann untereinander bzw. in halb so viele Spalten.
extension Glow {
    @MainActor static var largeText: Bool { UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory }
    @MainActor static func columns(_ n: Int, spacing: CGFloat) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: largeText ? max(1, n / 2) : n)
    }
}

// Feste Schriftgrößen (große Zahlen, Symbole) wachsen mit der Systemschrift mit, aber gebremst,
// damit 76-pt-Zahlen bei AX3 nicht den Bildschirm sprengen.
struct ScaledSystemFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    func body(content: Content) -> some View {
        let cap: CGFloat = size >= 28 ? 1.35 : size >= 18 ? 1.6 : 2.0
        content.font(.system(size: size * min(scale, cap), weight: weight, design: design))
    }
}

extension View {
    func scaledFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design))
    }
}
