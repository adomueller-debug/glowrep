import Charts
import SwiftUI

// MARK: - Momente und Bewegungen (Jonas 2026-12-30)
// Vollbild-Momente (Countdown vor dem Training, Jubel danach), Seitenfarbe, Kurve bis zum Finger, gezeichneter Haken.

/// Zeigt eine Ansicht kurz über allem, auch über Blättern. Dafür braucht es ein eigenes Fenster:
/// Ein Overlay in der Wurzel läge hinter dem Trainings-Dialog und hinter der Seite nach dem Training.
@MainActor
enum GlowMoment {
    private static var window: UIWindow?

    /// Mit VoiceOver kein Vollbild: Es hielte nur auf und würde das Vorlesen unterbrechen.
    static func show<V: View>(_ view: V) -> Bool {
        hide()
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard !UIAccessibility.isVoiceOverRunning, let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else { return false }
        let host = UIHostingController(rootView: view)
        host.view.backgroundColor = .clear
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .normal + 1
        w.overrideUserInterfaceStyle = GlowLook.style
        w.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false          // nicht makeKey: Tastatur und Fokus bleiben bei der App
        window = w
        return true
    }

    static func hide() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    static func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
}

/// 3, 2, 1 vor dem ersten Satz. Ein Tipp überspringt.
struct CountIn: View {
    @State private var n = 3
    @State private var gone = false

    var body: some View {
        let flip: Bool = n == 2
        let calm: Bool = GlowMotion.calm
        let comes: AnyTransition = calm ? .opacity : AnyTransition.scale(scale: 1.35).combined(with: .opacity)
        let goes: AnyTransition = calm ? .opacity : AnyTransition.scale(scale: 0.7).combined(with: .opacity)
        ZStack {
            (flip ? Glow.ink : HomeTile.card).ignoresSafeArea()
            Text("\(n)")
                .font(.system(size: 260, weight: .bold)).monospacedDigit()
                .foregroundStyle(flip ? Glow.onInk : Glow.ink)
                .id(n)
                .transition(.asymmetric(insertion: comes, removal: goes))
        }
        .opacity(gone ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { Task { await leave() } }
        .accessibilityHidden(true)
        .sensoryFeedback(.impact(weight: .medium), trigger: n)
        .task {
            for k in [2, 1] {
                await GlowMoment.pause(0.8)
                if gone { return }
                withAnimation(GlowMotion.swap) { n = k }
            }
            await GlowMoment.pause(0.8)
            await leave()
        }
    }

    private func leave() async {
        guard !gone else { return }
        withAnimation(GlowMotion.swap) { gone = true }
        await GlowMoment.pause(0.3)
        GlowMoment.hide()
    }
}

/// Der Moment nach dem Training: Farbe läuft hoch, eine Linie zeichnet sich, dann kommt der Fächer (`done`).
struct PartyPage: View {
    let done: () -> Void
    @State private var up = false
    @State private var drawn = false
    @State private var word = false
    @State private var gone = false
    private static let ground = Color(red: 0.290, green: 0.416, blue: 0.561)    // Nebelblau #4A6A8F, hell wie dunkel
    private static let light = Color(red: 0.435, green: 0.561, blue: 0.710)     // #6F8FB5

    var body: some View {
        let calm: Bool = GlowMotion.calm
        GeometryReader { g in
            let tall: CGFloat = g.size.height
            ZStack {
                Self.ground
                PartyLine().trim(from: 0, to: drawn || calm ? 1 : 0)
                    .stroke(Self.light, style: StrokeStyle(lineWidth: min(g.size.width, 460) * 0.17, lineCap: .round, lineJoin: .round))
                Text("Stark\ngemacht")
                    .font(.system(size: 62, weight: .bold)).tracking(-1.5).multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .scaleEffect(word || calm ? 1 : 0.6).opacity(word || calm ? 1 : 0)
            }
            .offset(y: up || calm ? 0 : tall)
            .opacity(gone || (calm && !up) ? 0 : 1)
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { Task { await leave() } }
        .accessibilityHidden(true)
        .sensoryFeedback(.success, trigger: word)
        .task {
            withAnimation(GlowMotion.card) { up = true }
            await GlowMoment.pause(0.22)
            withAnimation(.easeInOut(duration: 1.0)) { drawn = true }
            await GlowMoment.pause(0.3)
            withAnimation(GlowMotion.party) { word = true }
            await GlowMoment.pause(calm ? 0.9 : 1.45)
            await leave()
        }
    }

    private func leave() async {
        guard !gone else { return }
        withAnimation(GlowMotion.card) { gone = true }
        done()
        await GlowMoment.pause(0.4)
        GlowMoment.hide()
    }
}

private struct PartyLine: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x / 176 * r.width, y: r.minY + y / 296 * r.height) }
        var l = Path()
        l.move(to: p(-20, 60))
        l.addCurve(to: p(150, 100), control1: p(60, 10), control2: p(190, 40))
        l.addCurve(to: p(30, 210), control1: p(110, 160), control2: p(-10, 150))
        l.addCurve(to: p(200, 270), control1: p(70, 270), control2: p(150, 230))
        return l
    }
}

// MARK: - Seitenfarbe

/// Schlaf, Erholung und Belastung tragen oben ihre Farbe. Liegt im Inhalt der Seite und scrollt mit weg.
struct PageTint: View {
    let color: Color?
    @Environment(\.colorScheme) private var scheme
    /// Grauer Text auf der Farbe: `Glow.sub` hätte dort zu wenig Kontrast
    static let text = Color.primary.opacity(0.78)

    var body: some View {
        let top: Double = color == nil ? 0 : scheme == .dark ? 0.42 : 0.5
        let c: Color = color ?? .clear
        VStack(spacing: 0) {
            c.opacity(top).frame(height: 700)          // Statusleiste und Nachziehen über den Anfang hinaus
            LinearGradient(colors: [c.opacity(top), c.opacity(top * 0.72), c.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 460)
        }
        .offset(y: -700)
        .padding(.horizontal, -600)                    // breite Bildschirme: bis an beide Ränder
        .animation(GlowMotion.card, value: color)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Kurve endet am Finger

/// Solange der Finger auf der Kurve liegt, verblasst alles danach und der Punkt sitzt auf dem gezeigten Tag.
struct CurveEnd: ViewModifier {
    let at: Date?
    let value: Double?
    var color: Color = Glow.ink
    var ring = false                // Ausblick statt Messung

    func body(content: Content) -> some View {
        content.chartOverlay { proxy in
            GeometryReader { g in
                if let d = at, let v = value, let plot = proxy.plotFrame, let x = proxy.position(forX: d), let y = proxy.position(forY: v) {
                    let f: CGRect = g[plot]
                    let rest: CGFloat = max(0, f.width - x + 8)
                    Rectangle().fill(HomeTile.card.opacity(0.8))
                        .frame(width: rest, height: f.height + 20)
                        .offset(x: f.minX + x, y: f.minY - 10)
                        .transition(.opacity)
                    Circle().fill(ring ? HomeTile.card : color).frame(width: 14, height: 14)
                        .overlay { Circle().strokeBorder(color, lineWidth: 3) }
                        .position(x: f.minX + x, y: f.minY + y)
                        .transition(.opacity)
                }
            }
            .animation(GlowMotion.swap, value: at == nil)
            .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Zeitraum wechseln: Alle Werte bleiben im Diagramm, nur der Ausschnitt ändert sich. Links endet er an der Kante,
    /// rechts darf der letzte Punkt überstehen.
    func zoomPlot() -> some View {
        chartPlotStyle { plot in
            plot.mask { Rectangle().padding(.trailing, -14).padding(.vertical, -14) }
        }
    }
}

// MARK: - Haken, der sich zeichnet

/// Offen: kleiner Ring. Erledigt: Der Ring wächst, füllt sich und der Haken zeichnet sich.
struct DrawnCheck: View {
    let done: Bool
    let size: CGFloat
    var body: some View {
        let d: CGFloat = done ? size : 13
        ZStack {
            Circle().fill(HomeTile.card).frame(width: size, height: size)
            Circle().fill(done ? Glow.ink : HomeTile.card).frame(width: d, height: d)
            Circle().strokeBorder(Glow.ink, lineWidth: 2.5).frame(width: d, height: d)
            CheckPath().trim(from: 0, to: done ? 1 : 0)
                .stroke(Glow.onInk, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
                .opacity(done ? 1 : 0)
                .animation(done && !GlowMotion.calm ? .easeOut(duration: 0.28).delay(0.2) : .easeOut(duration: 0.1), value: done)
        }
        .animation(GlowMotion.party, value: done)
    }
}

private struct CheckPath: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.29, y: r.minY + r.height * 0.52))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.minY + r.height * 0.67))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.71, y: r.minY + r.height * 0.35))
        return p
    }
}
