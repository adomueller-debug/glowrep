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
                .zIndex(1)      // sonst liegt die abgehende Zahl hinter der Fläche und das Bild ist kurz leer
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
                    // nur knapp über die Fläche: 5 pt daneben beginnen schon die Texte der Achsen
                    let rest: CGFloat = max(0, f.width - x + 4)
                    Rectangle().fill(HomeTile.card.opacity(0.8))
                        .frame(width: rest, height: f.height + 13)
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

// MARK: - Schlaf-Frage: „Aufgeladen“ (Jonas 2026-12-30)

/// Schlaf lädt auf: Je besser die Nacht, desto höher steht das Wasser. Bei jeder Antwort steigt oder fällt es und schwappt nach.
struct SleepWater: View {
    let quality: Int                // 1 mies … 5 super
    var height: CGFloat = 190
    @State private var swing: Swing?

    var body: some View {
        let still: Bool = GlowMotion.calm
        let goal: Double = Self.share(quality)
        let color: Color = ScoreTile.color(.sleep)
        TimelineView(.animation(paused: still)) { line in
            let now: (at: Double, speed: Double) = still ? (at: goal, speed: 0) : swing?.state(line.date) ?? (at: goal, speed: 0)
            let phase: Double = still ? 0 : line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 86_400) * 1.6
            Canvas { c, size in Self.draw(&c, size, level: now.at, speed: now.speed, phase: phase, color: color) }
        }
        .frame(height: height)
        .background(HomeTile.tray)
        .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .onChange(of: quality) { old, new in
            let t = Date()
            let was: (at: Double, speed: Double) = swing?.state(t) ?? (at: Self.share(old), speed: 0)
            swing = Swing(from: was.at, speed: was.speed, goal: Self.share(new), start: t)
        }
        .accessibilityHidden(true)      // die Antwort steht auf den Knöpfen
    }

    private static func share(_ q: Int) -> Double { Double(min(5, max(1, q)) - 1) / 4 }

    /// Gedämpfte Feder als Formel: Lage und Tempo zu jeder Zeit. Ein neuer Tipp übernimmt beides, nichts springt.
    private struct Swing {
        let from: Double, speed: Double, goal: Double
        let start: Date
        func state(_ now: Date) -> (at: Double, speed: Double) {
            let damp: Double = 2.3, beat: Double = 4.55
            let t: Double = max(0, now.timeIntervalSince(start))
            let a: Double = from - goal
            let b: Double = (speed + damp * a) / beat
            let fade: Double = exp(-damp * t), co: Double = cos(beat * t), si: Double = sin(beat * t)
            let off: Double = fade * (a * co + b * si)
            let v: Double = fade * (beat * (b * co - a * si)) - damp * off
            return (goal + off, v)
        }
    }

    private static func draw(_ c: inout GraphicsContext, _ size: CGSize, level: Double, speed: Double, phase: Double, color: Color) {
        let w: Double = size.width, h: Double = size.height
        let top: Double = h * (0.86 - level * 0.68)
        let tempo: Double = speed * 4                   // Stufen je Sekunde
        let high: Double = 5 + min(3, abs(tempo)) * 4   // Wellen höher, solange es steigt oder fällt
        for back in [true, false] {
            var p = Path()
            p.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: 0.0, through: w + 4, by: 4) {
                let u: Double = x / w
                let wave: Double = sin(u * 6.5 + phase * 1.1 + (back ? 1.9 : 0)) * high
                let tilt: Double = (u - 0.5) * tempo * 16
                p.addLine(to: CGPoint(x: x, y: top - (back ? 9 : 0) + wave + tilt))
            }
            p.addLine(to: CGPoint(x: w + 4, y: h))
            p.closeSubpath()
            c.fill(p, with: .color(color.opacity(back ? 0.32 : 1)))
        }
        for i in 0..<9 {
            let n = Double(i), kind = Double(i % 3)
            let rise: Double = (phase * 0.09 * (1 + kind * 0.3) + n * 0.137).truncatingRemainder(dividingBy: 1)
            let y: Double = h - rise * (h - top - 14)
            guard y > top + 14 else { continue }
            let x: Double = w * (n * 0.283 + 0.09).truncatingRemainder(dividingBy: 1) + sin(phase + n) * 4
            let r: Double = 1.6 + kind * 0.9
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.5)))
        }
    }
}
