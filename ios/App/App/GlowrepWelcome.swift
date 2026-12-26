import SwiftUI

// Startbildschirm (Jonas 2026-12-26, Entwurf „Schwebende Kacheln“): Hinter dem heutigen Training fächern sich Kacheln auf
// und schweben danach weiter. Die Kacheln sind nur ein Bild: ein Element für VoiceOver, keine Knöpfe, feste Schriftgröße.
// Die Knöpfe kommen wie bei der Anmeldung aus index.html (renderGate, mode „start“).

struct WelcomeScreen: View {
    let gate: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { g in
            let low: Bool = g.size.height < 700
            ScrollView {
                VStack(spacing: 0) {
                    Text("celado").font(.system(size: 22, weight: .semibold)).tracking(-1)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 40)
                        .padding(.horizontal, 24).padding(.top, low ? 4 : 10)
                        .zIndex(1)
                    WelcomeFan()
                        .frame(minHeight: typeSize.isAccessibilitySize ? 240 : 300, maxHeight: .infinity)
                        .padding(.top, -36)
                    words(low: low)
                }
                .frame(minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { WelcomeGround() }
    }

    private func words(low: Bool) -> some View {
        let submit: UINode? = gate.node("submit")
        let msg: String = gate.str("msg") ?? ""
        return VStack(spacing: 0) {
            Text("Alles, was dich fit macht, an\u{00A0}einem\u{00A0}Ort.")
                .scaledFont(size: low ? 25 : 28, weight: .semibold).tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Vier Fragen, dann steht dein Plan.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, low ? 5 : 8)
            if !msg.isEmpty {
                Text(msg).font(.subheadline).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
            if let submit {
                Button(submit.str("label") ?? "Loslegen") { engine.tap(submit.str("act")) }
                    .buttonStyle(NowPrimaryStyle())
                    .disabled(submit.bool("disabled")).opacity(submit.bool("disabled") ? 0.5 : 1)
                    .padding(.top, low ? 14 : 22)
            }
            ForEach(Array(gate.list("links").enumerated()), id: \.offset) { i, l in
                Button(l.str("label") ?? "") { engine.tap(l.str("act")) }
                    .buttonStyle(WelcomeLinkStyle(quiet: i > 0))
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 8)
        .frame(maxWidth: 440)
    }
}

// Erster Link wie überall, weitere (Datenschutz) klein und ruhig
private struct WelcomeLinkStyle: ButtonStyle {
    let quiet: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(quiet ? .footnote : .callout.weight(.semibold))
            .foregroundStyle(quiet ? AnyShapeStyle(.secondary) : AnyShapeStyle(Glow.ink))
            .frame(maxWidth: .infinity, minHeight: 44)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Farben

private enum WelcomeTone {
    static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { rgb($0.userInterfaceStyle == .dark ? dark : light) })
    }
    private static func rgb(_ h: UInt32) -> UIColor {
        UIColor(red: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
    }
    static let line = pair(0x33506F, 0xC3D5EA)
    static let faint = pair(0xDCE5F0, 0x3A4C62)
    static let soft = pair(0x8FB0D6, 0x6F90B8)
    static let sport = pair(0xF0A77F, 0xE79A72)
}

private struct WelcomeGround: View {
    var body: some View {
        let sky: [Color] = [WelcomeTone.pair(0xD3E1F1, 0x16222F), WelcomeTone.pair(0xE9EEF5, 0x101820), WelcomeTone.pair(0xF1F3F7, 0x0B0F14)]
        GeometryReader { g in
            let w: CGFloat = g.size.width, h: CGFloat = g.size.height
            ZStack {
                LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
                blob(WelcomeTone.pair(0x8FB3DF, 0x2F4E74), 420).position(x: w * 0.14, y: h * 0.33)
                blob(WelcomeTone.pair(0x6E93C2, 0x27415F), 380).position(x: w * 0.96, y: h * 0.45)
                blob(WelcomeTone.pair(0xF6D2BA, 0x4A382E), 320).position(x: w * 0.62, y: h * 0.14)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
    // Weicher Verlauf statt Weichzeichner: sieht gleich aus und kostet beim Schweben nichts
    private func blob(_ c: Color, _ size: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [c.opacity(0.95), c.opacity(0.5), c.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

// MARK: - Fächer

// x, y = Mitte der Kachel, z = Tiefe (Schweben und Mitziehen), tilt = Neigung, order = Reihenfolge beim Auffächern
private struct WelcomeTile: Identifiable {
    enum Kind: Int { case yoga, ball, moon, ski, sleep, rest, run, bike, week, weight, today }
    enum Look { case white, blue, deep, warm, glass }
    let kind: Kind
    let look: Look
    let x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
    let tilt: Double, z: Double, order: Double
    var id: Int { kind.rawValue }

    static let all: [WelcomeTile] = [
        WelcomeTile(kind: .yoga, look: .blue, x: -34, y: -186, w: 108, h: 92, tilt: -6, z: 0.5, order: 2),
        WelcomeTile(kind: .ball, look: .white, x: 62, y: -186, w: 100, h: 116, tilt: 5, z: 0.8, order: 1),
        WelcomeTile(kind: .moon, look: .deep, x: -138, y: -146, w: 96, h: 112, tilt: -9, z: 0.9, order: 4),
        WelcomeTile(kind: .ski, look: .warm, x: 140, y: -122, w: 88, h: 106, tilt: 9, z: 1, order: 3),
        WelcomeTile(kind: .sleep, look: .white, x: -139, y: -34, w: 106, h: 102, tilt: -7, z: 1.2, order: 1),
        WelcomeTile(kind: .rest, look: .white, x: 140, y: -6, w: 104, h: 104, tilt: 7, z: 1.3, order: 2),
        WelcomeTile(kind: .run, look: .blue, x: -134, y: 84, w: 104, h: 98, tilt: -8, z: 0.9, order: 3),
        WelcomeTile(kind: .bike, look: .deep, x: 136, y: 92, w: 104, h: 96, tilt: 8, z: 0.8, order: 4),
        WelcomeTile(kind: .week, look: .white, x: -46, y: 142, w: 146, h: 92, tilt: -4, z: 1.4, order: 2),
        WelcomeTile(kind: .weight, look: .white, x: 92, y: 178, w: 122, h: 92, tilt: 5, z: 1.1, order: 3),
        WelcomeTile(kind: .today, look: .glass, x: 0, y: -18, w: 226, h: 146, tilt: 0, z: 1.7, order: 0),
    ]
}

private struct WelcomePose {
    var x: CGFloat = 0, y: CGFloat = 0, turn: Double = 0, scale: CGFloat = 1, alpha: Double = 1

    init(_ k: WelcomeTile, t: Double, pull: CGSize, still: Bool) {
        if still { x = k.x; y = k.y; turn = k.tilt; return }
        let front: Bool = k.kind == .today
        let phase: Double = Double(k.id) * 1.7
        let start: Double = front ? 0.05 : 0.35 + k.order * 0.09 + phase.truncatingRemainder(dividingBy: 1) * 0.06
        let p: Double = Self.spring(t - start)
        let fly: Double = Self.ease((t - 1.2) / 1.6)          // Schweben blendet sich erst nach dem Auffächern ein
        let sway: Double = sin(t * 0.42) * 7 * Self.ease((t - 1.5) / 2)
        let a: Double = t * (0.75 + 0.13 * phase.truncatingRemainder(dividingBy: 1.3)) + phase
        let dx: Double = (Double(pull.width) + sway) * k.z + cos(a * 0.8) * 3.5 * fly
        let dy: Double = Double(pull.height) * k.z + sin(a) * (4 + 1.8 * k.z) * fly
        let baseY: Double = front ? Double(k.y) + (1 - p) * 40 : Double(k.y) * p - 18 * (1 - p)
        x = CGFloat(Double(k.x) * p + dx)
        y = CGFloat(baseY + dy)
        turn = k.tilt * p + sin(a * 0.7) * 1.3 * fly - (front ? 0 : (1 - p) * k.tilt * 2)
        scale = CGFloat(front ? 0.7 + 0.3 * p : 0.45 + 0.55 * p)
        alpha = front ? Self.ease(t / 0.35) : Self.ease((t - 0.3 - k.order * 0.09) / 0.25)
    }

    static func ease(_ v: Double) -> Double { let t: Double = min(1, max(0, v)); return 1 - pow(1 - t, 3) }
    private static func spring(_ t: Double) -> Double {
        guard t > 0 else { return 0 }
        let wave: Double = cos(6.4 * t) + 0.55 * sin(6.4 * t)
        return 1 - exp(-5.2 * t) * wave
    }
}

struct WelcomeFan: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start = Date()
    @State private var pull: CGSize = .zero

    var body: some View {
        GeometryReader { g in
            let fit: CGFloat = min(1.04, g.size.height / 500, g.size.width / 372)
            TimelineView(.animation(paused: still)) { line in
                let t: Double = line.date.timeIntervalSince(start)
                ZStack {
                    ForEach(WelcomeTile.all) { k in
                        WelcomeCard(tile: k, start: start, still: still)
                            .equatable()
                            .modifier(WelcomeFloat(pose: WelcomePose(k, t: t, pull: pull, still: still)))
                    }
                }
                .scaleEffect(fit)
                .frame(width: g.size.width, height: g.size.height)
                .offset(y: 14)
            }
        }
        .dynamicTypeSize(.large)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    let x: CGFloat = max(-46, min(46, v.translation.width * 0.3)), y: CGFloat = max(-26, min(26, v.translation.height * 0.2))
                    pull = CGSize(width: x, height: y)
                }
                .onEnded { _ in withAnimation(.spring(duration: 0.9, bounce: 0.25)) { pull = .zero } }
        )
        .onAppear { start = Date() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schwebende Kacheln: Training heute, Woche, Schlaf, Sport, Pause und Gewicht")
        .accessibilityAddTraits(.isImage)
    }
}

private struct WelcomeFloat: ViewModifier {
    let pose: WelcomePose
    func body(content: Content) -> some View {
        content
            .scaleEffect(pose.scale)
            .rotationEffect(.degrees(pose.turn))
            .offset(x: pose.x, y: pose.y)
            .opacity(pose.alpha)
    }
}

// MARK: - Kacheln

// Equatable: Beim Schweben ändert sich nur die Lage, der Inhalt wird nicht bei jedem Bild neu gerechnet
private struct WelcomeCard: View, Equatable {
    let tile: WelcomeTile
    let start: Date
    let still: Bool
    @Environment(\.colorScheme) private var scheme

    static func == (a: WelcomeCard, b: WelcomeCard) -> Bool { a.tile.id == b.tile.id && a.start == b.start && a.still == b.still }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: tile.look == .glass ? 30 : 22, style: .continuous)
        content
            .frame(width: tile.w, height: tile.h, alignment: .topLeading)
            .foregroundStyle(tile.look == .deep ? Color.white : Color.primary)
            .clipShape(shape)
            .background { ground(shape) }
    }

    @ViewBuilder private func ground(_ shape: RoundedRectangle) -> some View {
        let dark: Bool = scheme == .dark
        let shade: Color = dark ? Color.black.opacity(0.45) : Color(red: 0.12, green: 0.2, blue: 0.34).opacity(tile.look == .glass ? 0.28 : 0.17)
        let edge: Color = Color.white.opacity(dark ? 0.14 : (tile.look == .deep ? 0.3 : 0.9))
        if tile.look == .glass {
            let sheen: [Color] = dark ? [Color.white.opacity(0.16), Color.white.opacity(0.05)] : [Color.white.opacity(0.62), Color.white.opacity(0.3)]
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(LinearGradient(colors: sheen, startPoint: .topLeading, endPoint: .bottomTrailing)) }
                .overlay { shape.strokeBorder(edge, lineWidth: 1) }
                .background { shape.fill(shade).blur(radius: 24).offset(y: 20).padding(10) }
        } else {
            shape.fill(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing).shadow(.drop(color: shade, radius: 14, y: 12)))
                .overlay { shape.strokeBorder(LinearGradient(colors: [edge, edge.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1) }
        }
    }

    private var fill: [Color] {
        switch tile.look {
        case .deep: return [WelcomeTone.pair(0x4A6D98, 0x45658C), WelcomeTone.pair(0x24405F, 0x223B57)]
        case .warm: return [WelcomeTone.pair(0xFCE6D8, 0x7A5341), WelcomeTone.pair(0xF4C6AA, 0x573A2C)]
        case .blue: return [WelcomeTone.pair(0xE4F0FD, 0x34506F), WelcomeTone.pair(0xAECBEC, 0x23384F)]
        default: return [WelcomeTone.pair(0xFDFDFE, 0x2A3747), WelcomeTone.pair(0xF6F8FB, 0x212C39)]
        }
    }

    @ViewBuilder private var content: some View {
        switch tile.kind {
        case .yoga: head("Yoga").overlay(alignment: .topLeading) { form("sport_yoga", 92, 12).offset(x: 10, y: 14) }
        case .ball: head("Fußball", "Mittwoch").overlay(alignment: .topLeading) { WelcomeHop(still: still, start: start) { form("sport_fussball", 68, 14) }.offset(x: 17, y: 46) }
        case .moon:
            ZStack(alignment: .topLeading) {
                form("nacht", 62, 8).offset(x: 18, y: 8)
                VStack(alignment: .leading, spacing: 1) { title("22:45"); small("Ins Bett") }
                    .padding(.leading, 13).padding(.bottom, 11).frame(maxHeight: .infinity, alignment: .bottom)
            }
        case .ski: head("Ski").overlay(alignment: .topLeading) { form("sport_ski", 92, 10).offset(x: -4, y: 24) }
        case .sleep: head("Schlaf", "7:40\u{00A0}Std").overlay(alignment: .bottomLeading) { WelcomeBars(still: still).padding(.leading, 13).padding(.bottom, 12) }
        case .rest: WelcomeRest(start: start, still: still)
        case .run: head("Laufen", "5,2\u{00A0}km").overlay(alignment: .topLeading) { form("sport_joggen", 80, 12).offset(x: 18, y: 30) }
        case .bike: head("Rad").overlay(alignment: .topLeading) { form("sport_rad", 92, 14).offset(x: 6, y: 16) }
        case .week: head("Deine Woche").overlay(alignment: .topLeading) { WelcomeWeek(still: still).offset(x: 13, y: 38) }
        case .weight: head("78,5\u{00A0}kg", "Auf Kurs").overlay(alignment: .bottomLeading) { WelcomeCurve(still: still).padding(.leading, 12).padding(.bottom, 12) }
        case .today: today
        }
    }

    private var today: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Heute, 45\u{00A0}min").font(.system(size: 14)).foregroundStyle(.secondary)
                Text("Oberkörper").font(.system(size: 25, weight: .semibold)).tracking(-0.6)
            }
            .fixedSize().padding(.horizontal, 20).padding(.top, 17)
            form("geraet_kurzhanteln", 114, 9).offset(x: 107, y: 44)
            Text("Starten").font(.system(size: 15, weight: .semibold)).foregroundStyle(Glow.onInk).fixedSize()
                .padding(.horizontal, 17).frame(height: 36).background(Glow.ink, in: Capsule())
                .padding(.leading, 20).padding(.bottom, 18)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 14, weight: .semibold)).tracking(-0.2).fixedSize() }
    private func small(_ s: String) -> some View { Text(s).font(.system(size: 12)).opacity(tile.look == .deep ? 0.85 : 0.7).fixedSize() }
    private func head(_ a: String, _ b: String = "") -> some View {
        VStack(alignment: .leading, spacing: 1) { title(a); if !b.isEmpty { small(b) } }
            .padding(.horizontal, 13).padding(.top, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    // Auf dunklen Kacheln die helle Fassung der Form, auf hellen die schieferblaue
    private func form(_ name: String, _ width: CGFloat, _ fps: Double) -> some View {
        let light: Bool = tile.look == .deep || scheme == .dark
        return WelcomeSprite(name: name + (light ? "_hell" : "_dunkel"), fps: fps, still: still).frame(width: width, height: width * 0.9)
    }
}

// Der Ball springt
private struct WelcomeHop<Inside: View>: View {
    let still: Bool
    let start: Date
    @ViewBuilder let inside: Inside
    var body: some View {
        TimelineView(.animation(paused: still)) { line in
            let t: Double = line.date.timeIntervalSince(start)
            inside.offset(y: still ? 0 : CGFloat(-9 * abs(sin(t * 2.3))))
        }
    }
}

private struct WelcomeBars: View {
    let still: Bool
    @State private var up = false
    private static let v: [CGFloat] = [0.5, 0.8, 0.35, 0.95, 0.7, 0.45, 0.9, 0.6, 0.85, 0.4, 0.75, 1, 0.55]
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.2) {
            ForEach(Array(Self.v.enumerated()), id: \.offset) { i, b in
                Capsule().fill(b > 0.8 ? WelcomeTone.line : WelcomeTone.soft)
                    .frame(width: 4, height: up || still ? 36 * b : 4)
                    .animation(.smooth(duration: 0.6).delay(0.9 + Double(i) * 0.05), value: up)
            }
        }
        .frame(height: 36, alignment: .bottom)
        .onAppear { up = true }
    }
}

private struct WelcomeRest: View {
    let start: Date
    let still: Bool
    @State private var full = false
    var body: some View {
        TimelineView(.periodic(from: start, by: 1)) { line in
            let gone: Int = max(0, Int(line.date.timeIntervalSince(start).rounded()))
            let left: Int = still ? 72 : 90 - (gone + 12) % 90
            ZStack {
                Circle().stroke(WelcomeTone.faint, lineWidth: 7)
                Circle().trim(from: 0, to: full || still ? CGFloat(left) / 90 : 0)
                    .stroke(WelcomeTone.line, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(still ? nil : .linear(duration: 1), value: left)
                VStack(spacing: 0) {
                    Text("\(left / 60):" + String(format: "%02d", left % 60)).font(.system(size: 19, weight: .semibold)).monospacedDigit()
                    Text("Pause").font(.system(size: 12)).opacity(0.7)
                }
                .fixedSize()
            }
            .frame(width: 73, height: 73)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { withAnimation(.smooth(duration: 1).delay(0.8)) { full = true } }
    }
}

// Dunkel = Training, warm und kürzer = Sport, leer = frei
private struct WelcomeWeek: View {
    let still: Bool
    @State private var up = false
    private static let days: [(String, Int)] = [("M", 1), ("D", 0), ("M", 2), ("D", 1), ("F", 0), ("S", 1), ("S", 2)]
    var body: some View {
        HStack(spacing: 3.4) {
            ForEach(Array(Self.days.enumerated()), id: \.offset) { i, d in
                VStack(spacing: 3) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(WelcomeTone.faint)
                        if d.1 > 0 {
                            Capsule().fill(d.1 == 1 ? WelcomeTone.line : WelcomeTone.sport)
                                .frame(height: d.1 == 1 ? 27 : 19)
                                .scaleEffect(y: up || still ? 1 : 0, anchor: .bottom)
                                .animation(.smooth(duration: 0.5).delay(1.1 + Double(i) * 0.12), value: up)
                        }
                    }
                    .frame(width: 14, height: 27)
                    Text(d.0).font(.system(size: 11)).opacity(0.7).fixedSize()
                }
            }
        }
        .onAppear { up = true }
    }
}

private struct WelcomeCurve: View {
    let still: Bool
    @State private var p: CGFloat = 0
    var body: some View {
        WelcomeLine().trim(from: 0, to: still ? 1 : p)
            .stroke(WelcomeTone.line, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .frame(width: 96, height: 28)
            .overlay(alignment: .topLeading) {
                Circle().fill(WelcomeTone.line).frame(width: 11, height: 11)
                    .offset(x: 90.5, y: 18.5)
                    .opacity(still || p == 1 ? 1 : 0)
                    .animation(.smooth(duration: 0.3).delay(2.5), value: p)
            }
            .onAppear { withAnimation(.smooth(duration: 1.4).delay(1.2)) { p = 1 } }
    }
}

private struct WelcomeLine: Shape {
    func path(in r: CGRect) -> Path {
        let v: [CGFloat] = [4, 7, 6, 11, 13, 12, 18, 20, 24]
        var line = Path()
        for (i, y) in v.enumerated() {
            let at = CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(v.count - 1), y: r.minY + y)
            if i == 0 { line.move(to: at) } else { line.addLine(to: at) }
        }
        return line
    }
}

// MARK: - Bewegte Form mit durchsichtigem Grund

// Bilderbogen aus HomeDreh/start: 8 Spalten, 5 Zeilen. Die Videos in HomeDreh haben einen festen Grund und passen deshalb nicht auf Glas.
// Core Animation schaltet die Bilder selbst weiter, SwiftUI rechnet dafür nichts.
private struct WelcomeSprite: UIViewRepresentable {
    let name: String
    let fps: Double
    let still: Bool
    func makeUIView(context: Context) -> WelcomeSpriteView { WelcomeSpriteView() }
    func updateUIView(_ view: WelcomeSpriteView, context: Context) { view.show(name, fps: fps, still: still) }
}

private final class WelcomeSpriteView: UIView {
    private var key = ""
    private var turn: CAKeyframeAnimation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.contentsGravity = .resize
        layer.contentsRect = Self.cell(0)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht benutzt") }

    private static func cell(_ i: Int) -> CGRect { CGRect(x: CGFloat(i % 8) / 8, y: CGFloat(i / 8) / 5, width: 1 / 8, height: 1 / 5) }

    func show(_ name: String, fps: Double, still: Bool) {
        let next: String = "\(name)|\(still)"
        guard next != key else { return }
        key = next
        if still { turn = nil } else {
            let a = CAKeyframeAnimation(keyPath: "contentsRect")
            a.values = (0..<40).map { NSValue(cgRect: Self.cell($0)) }
            a.calculationMode = .discrete
            a.duration = 40 / fps
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false   // läuft nach dem Zurückkommen in die App weiter
            turn = a
        }
        play()
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "HomeDreh/start") else { return }
        Task { [weak self] in
            let sheet: UIImage? = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: url.path)?.preparingForDisplay() }.value
            guard let self, self.key == next else { return }
            self.layer.contents = sheet?.cgImage
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        play()
    }

    private func play() {
        layer.removeAnimation(forKey: "turn")
        if window != nil, let turn { layer.add(turn, forKey: "turn") }
    }
}
