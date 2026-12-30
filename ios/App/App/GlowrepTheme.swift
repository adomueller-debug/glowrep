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
    // Im Dunkelmodus Graphit hell, Schalter grün, Grund fast schwarz.
    static let toggle = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor.systemGreen
        : UIColor(red: 0.357, green: 0.510, blue: 0.690, alpha: 1) })  // #5B82B0
    static let bg = Color(uiBg)
    // Erklärtexte: Blaugrau #5E6672 (5,3 zu 1 auf dem Grund). Apples Grau hat dort nur 3,1 zu 1. Im Dunkeln bleibt Apples Grau.
    // Immer Glow.sub statt .secondary für Schrift und Symbole.
    static let sub = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor.secondaryLabel.resolvedColor(with: $0)
        : UIColor(red: 0.369, green: 0.400, blue: 0.447, alpha: 1) })
    // Der Grund der ganzen App, auch hinter der Web-App. Dunkel kein reines Schwarz, Blätter bleiben eine Stufe heller (System).
    static let uiBg = UIColor {
        guard $0.userInterfaceStyle == .dark else { return UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1) }  // #F2F4F8
        return $0.userInterfaceLevel == .elevated
            ? UIColor.systemGroupedBackground.resolvedColor(with: $0)
            : UIColor(red: 0.055, green: 0.059, blue: 0.067, alpha: 1)  // #0E0F11
    }
    // Rahmen und Trennlinien: durchsichtig, damit sie auf jeder Fläche passen. Nie ein festes Grau.
    static let line = Color(UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 1 : 0, alpha: 0.12) })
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

    var day: Color { tone.color }          // Flächen und Ringe
    var dayText: Color { tone.textColor }  // Schrift, Symbole, gewählter Tab
}

// MARK: - Bewegung
// Vier Bewegungen für die ganze App. Neue Animationen nehmen eine davon statt eigener Zahlen; nur Diagramme, die sich
// aufbauen, und der schwebende Fächer haben eigene Zeiten. „Bewegung reduzieren“ ist hier schon eingerechnet.
@MainActor
enum GlowMotion {
    static var calm: Bool { UIAccessibility.isReduceMotionEnabled }
    private static func pick(_ a: Animation) -> Animation { calm ? .easeOut(duration: 0.18) : a }

    static var press: Animation { pick(.snappy(duration: 0.18)) }               // Knopf gibt nach, Wert springt um
    static var swap: Animation { pick(.smooth(duration: 0.28)) }                // Inhalt wechselt, klappt auf, ordnet sich
    static var card: Animation { pick(.smooth(duration: 0.38)) }                // eine ganze Karte kommt oder geht
    static var zoom: Animation { pick(.smooth(duration: 0.55)) }                // Diagramm wechselt den Zeitraum
    static var party: Animation { pick(.spring(duration: 0.5, bounce: 0.22)) }  // Bestwert, Ziel erreicht

    /// Loslassen nach dem Wischen: Die Feder übernimmt das Tempo des Fingers (pt/s).
    static func release(from: CGFloat, to: CGFloat, velocity: CGFloat) -> Animation {
        let way: CGFloat = to - from
        guard !calm, abs(way) > 1 else { return swap }
        let v: CGFloat = min(14, max(-6, velocity / way))
        return .interpolatingSpring(duration: 0.34, bounce: 0.08, initialVelocity: Double(v))
    }

    /// Über das Ende hinaus gibt es nach, aber immer schwerer (nie mehr als `limit`).
    static func rubber(_ over: CGFloat, limit: CGFloat = 60) -> CGFloat {
        guard over > 0 else { return 0 }
        return limit * (1 - 1 / (over * 0.55 / limit + 1))
    }
}

struct GlowPress: ViewModifier {
    let on: Bool
    var scale: CGFloat = 0.97
    func body(content: Content) -> some View {
        content.scaleEffect(on && !GlowMotion.calm ? scale : 1).opacity(on && GlowMotion.calm ? 0.7 : 1).animation(GlowMotion.press, value: on)
    }
}

/// Runder Knopf oder Zeile ohne eigenen Stil: gibt beim Drücken nach wie alle anderen.
struct GlowPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(GlowPress(on: configuration.isPressed, scale: scale))
    }
}

/// Abläufe mit mehreren Schritten: Weiter kommt von rechts, Zurück von links. Der alte Schritt blendet nur aus,
/// denn SwiftUI nimmt für das Entfernen die Richtung vom letzten Zeichnen, die wäre beim Umkehren falsch.
struct GlowStep: ViewModifier {
    let step: Int
    @State private var seen: Int?

    func body(content: Content) -> some View {
        let back: Bool = step < (seen ?? step)
        let way: CGFloat = GlowMotion.calm ? 0 : back ? -28 : 28
        let into: AnyTransition = AnyTransition.offset(x: way).combined(with: .opacity)
        content
            .id(step)
            .transition(AnyTransition.asymmetric(insertion: into, removal: AnyTransition.opacity))
            .onChange(of: step, initial: true) { _, s in seen = s }
    }
}

extension View {
    func glowStep(_ step: Int) -> some View { modifier(GlowStep(step: step)) }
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

    // Kachel mit runden Ecken: Der Zoom beginnt genau in ihrer Form
    @ViewBuilder func zoomTile(_ id: String, in ns: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let ns {
            self.matchedTransitionSource(id: id, in: ns) { $0.clipShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous)) }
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
    /// Name für VoiceOver im Label eines Menüs. Außen am `Menu` angehängt ging er verloren, das Menü blieb namenlos (KI-Tester 2026-12-28).
    func menuName(_ name: String, value: String = "") -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(value)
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

// Auswahl nebeneinander. Die Segmente des Systems wachsen nicht mit der Schrift: bei sehr großer Schrift ein Menü daraus machen.
struct SegmentStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View {
        if size.isAccessibilitySize {
            content.pickerStyle(.menu).labelsHidden().tint(Glow.ink)
                .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
        } else {
            content.pickerStyle(.segmented)
        }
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
