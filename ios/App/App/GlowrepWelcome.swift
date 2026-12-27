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
        .background { FanGround() }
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
                .font(.callout).foregroundStyle(Glow.sub)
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
            .foregroundStyle(quiet ? AnyShapeStyle(Glow.sub) : AnyShapeStyle(Glow.ink))
            .frame(maxWidth: .infinity, minHeight: 44)
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Fächer

// x, y = Mitte der Kachel, z = Tiefe (Schweben und Mitziehen), tilt = Neigung, order = Reihenfolge beim Auffächern
private struct WelcomeTile: Identifiable {
    enum Kind: Int { case yoga, ball, moon, ski, sleep, rest, run, bike, week, weight, today }
    let kind: Kind
    let look: FanLook
    let x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat
    let tilt: Double, z: Double, order: Double
    var id: Int { kind.rawValue }
    var spot: FanSpot { FanSpot(x: x, y: y, tilt: tilt, z: z, order: order, seed: id, front: kind == .today) }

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
                            .modifier(FanFloat(pose: FanPose(k.spot, t: t, pull: pull, still: still)))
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

// MARK: - Kacheln

// Equatable: Beim Schweben ändert sich nur die Lage, der Inhalt wird nicht bei jedem Bild neu gerechnet
private struct WelcomeCard: View, Equatable {
    let tile: WelcomeTile
    let start: Date
    let still: Bool
    @Environment(\.colorScheme) private var scheme

    static func == (a: WelcomeCard, b: WelcomeCard) -> Bool { a.tile.id == b.tile.id && a.start == b.start && a.still == b.still }

    var body: some View {
        content.modifier(FanPlate(look: tile.look, width: tile.w, height: tile.h))
    }

    @ViewBuilder private var content: some View {
        switch tile.kind {
        case .yoga: head("Yoga").overlay(alignment: .topLeading) { form("sport_yoga", 92, 12).offset(x: 10, y: 14) }
        case .ball: head("Fußball", "Mittwoch").overlay(alignment: .topLeading) { WelcomeHop(still: still, start: start) { form("sport_fussball", 68, 14) }.offset(x: 17, y: 53) }
        case .moon:
            ZStack(alignment: .topLeading) {
                form("nacht", 62, 8).offset(x: 18, y: 8)
                VStack(alignment: .leading, spacing: 1) { title("22:45"); small("Ins Bett") }
                    .padding(.leading, 13).padding(.bottom, 11).frame(maxHeight: .infinity, alignment: .bottom)
            }
        case .ski: head("Ski fahren").overlay(alignment: .topLeading) { form("sport_ski", 92, 10).offset(x: -4, y: 24) }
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
                Text("Heute, 45\u{00A0}min").font(.system(size: 14)).foregroundStyle(Glow.sub)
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
        return FanSprite(name: name + (light ? "_hell" : "_dunkel"), fps: fps, still: still).frame(width: width, height: width * 0.9)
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
                Capsule().fill(b > 0.8 ? FanTone.line : FanTone.soft)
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
                Circle().stroke(FanTone.faint, lineWidth: 7)
                Circle().trim(from: 0, to: full || still ? CGFloat(left) / 90 : 0)
                    .stroke(FanTone.line, style: StrokeStyle(lineWidth: 7, lineCap: .round))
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
                        Capsule().fill(FanTone.faint)
                        if d.1 > 0 {
                            Capsule().fill(d.1 == 1 ? FanTone.line : FanTone.sport)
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
            .stroke(FanTone.line, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .frame(width: 96, height: 28)
            .overlay(alignment: .topLeading) {
                Circle().fill(FanTone.line).frame(width: 11, height: 11)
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
