import SwiftUI

// Schwebender Fächer: gemeinsame Teile für Startbildschirm, „Nach dem Training“ und Wochenrückblick (Jonas 2026-12-26).
// Hinter einer Glas-Karte fächern sich Kacheln auf und schweben weiter. Auf den beiden Seiten holt ein Tipp eine Kachel nach vorn.

// MARK: - Farben

enum FanTone {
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
    static let sky = pair(0xD3E1F1, 0x16222F)
}

// Himmel hinter dem Fächer. `sheet`: beginnt unter der Leiste des Blatts in deren Farbe und endet in der Seitenfarbe,
// damit weder an der Leiste noch hinter den Knöpfen unten eine Kante entsteht.
struct FanGround: View {
    var sheet = false
    var body: some View {
        let sky: [Color] = [FanTone.sky, FanTone.pair(0xE9EEF5, 0x101820), sheet ? Glow.bg : FanTone.pair(0xF1F3F7, 0x0B0F14)]
        let warmY: CGFloat = sheet ? 0.3 : 0.14
        GeometryReader { g in
            let w: CGFloat = g.size.width, h: CGFloat = g.size.height
            ZStack {
                LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
                blob(FanTone.pair(0x8FB3DF, 0x2F4E74), 420).position(x: w * 0.14, y: sheet ? max(h * 0.33, 230) : h * 0.33)   // im Blatt ganz unter der Leiste, sonst Kante
                blob(FanTone.pair(0x6E93C2, 0x27415F), 380).position(x: w * 0.96, y: h * 0.45)
                blob(FanTone.pair(0xF6D2BA, 0x4A382E), 320).position(x: w * 0.62, y: sheet ? max(h * warmY, 180) : h * warmY)
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .ignoresSafeArea(edges: sheet ? [.bottom, .horizontal] : .all)
        .accessibilityHidden(true)
    }
    // Weicher Verlauf statt Weichzeichner: sieht gleich aus und kostet beim Schweben nichts
    private func blob(_ c: Color, _ size: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [c.opacity(0.95), c.opacity(0.5), c.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
            .frame(width: size, height: size)
    }
}

extension View {
    // Seite mit Fächer im Blatt: Himmel dahinter, Leiste in der Farbe des Himmels
    func fanSheet() -> some View {
        toolbarBackground(FanTone.sky, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .background { FanGround(sheet: true) }
            // Beim Scrollen blenden Kacheln und Schatten unter der Leiste weich aus statt mit harter Kante
            .overlay(alignment: .top) {
                LinearGradient(colors: [FanTone.sky, FanTone.sky.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16).allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}

// MARK: - Lage

enum FanLook { case white, blue, deep, warm, glass }

// x, y = Mitte der Kachel, z = Tiefe (Schweben und Mitziehen), tilt = Neigung, order = Reihenfolge beim Auffächern
struct FanSpot {
    let x: CGFloat, y: CGFloat
    let tilt: Double, z: Double, order: Double
    let seed: Int             // verschiebt das Schweben, damit nicht alle im Takt sind
    let front: Bool           // die Glas-Karte in der Mitte
}

struct FanPose {
    var x: CGFloat = 0, y: CGFloat = 0, turn: Double = 0, scale: CGFloat = 1, alpha: Double = 1

    init(_ k: FanSpot, t: Double, pull: CGSize = .zero, still: Bool) {
        if still { x = k.x; y = k.y; turn = k.tilt; return }
        let front: Bool = k.front
        let phase: Double = Double(k.seed) * 1.7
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

struct FanFloat: ViewModifier {
    let pose: FanPose
    func body(content: Content) -> some View {
        content
            .scaleEffect(pose.scale)
            .rotationEffect(.degrees(pose.turn))
            .offset(x: pose.x, y: pose.y)
            .opacity(pose.alpha)
    }
}

// Fläche einer Kachel: Glas oder Verlauf, mit Schatten und heller Kante
struct FanPlate: ViewModifier {
    let look: FanLook
    let width: CGFloat, height: CGFloat
    var near = false                  // knapper Schatten, wo der Rand der Listenzeile ihn sonst abschneidet
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: look == .glass ? 30 : 22, style: .continuous)
        content
            .frame(width: width, height: height, alignment: .topLeading)
            .foregroundStyle(look == .deep ? Color.white : Color.primary)
            .clipShape(shape)
            .background { ground(shape) }
    }

    @ViewBuilder private func ground(_ shape: RoundedRectangle) -> some View {
        let dark: Bool = scheme == .dark
        let shade: Color = dark ? Color.black.opacity(0.45) : Color(red: 0.12, green: 0.2, blue: 0.34).opacity(look == .glass ? 0.28 : 0.17)
        let edge: Color = Color.white.opacity(dark ? 0.14 : (look == .deep ? 0.3 : 0.9))
        if look == .glass {
            let sheen: [Color] = dark ? [Color.white.opacity(0.16), Color.white.opacity(0.05)] : [Color.white.opacity(0.62), Color.white.opacity(0.3)]
            shape.fill(.ultraThinMaterial)
                .overlay { shape.fill(LinearGradient(colors: sheen, startPoint: .topLeading, endPoint: .bottomTrailing)) }
                .overlay { shape.strokeBorder(edge, lineWidth: 1) }
                .background { shape.fill(shade).blur(radius: 24).offset(y: 20).padding(10) }
        } else {
            shape.fill(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing).shadow(.drop(color: shade, radius: near ? 8 : 14, y: near ? 7 : 12)))
                .overlay { shape.strokeBorder(LinearGradient(colors: [edge, edge.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1) }
        }
    }

    private var fill: [Color] {
        switch look {
        case .deep: return [FanTone.pair(0x4A6D98, 0x45658C), FanTone.pair(0x24405F, 0x223B57)]
        case .warm: return [FanTone.pair(0xFCE6D8, 0x7A5341), FanTone.pair(0xF4C6AA, 0x573A2C)]
        case .blue: return [FanTone.pair(0xE4F0FD, 0x34506F), FanTone.pair(0xAECBEC, 0x23384F)]
        default: return [FanTone.pair(0xFDFDFE, 0x2A3747), FanTone.pair(0xF6F8FB, 0x212C39)]
        }
    }
}

// MARK: - Plätze um die Glas-Karte

// Je nach Zahl der Kacheln bleiben die Plätze gleichmäßig verteilt: fehlt ein Wert, entsteht kein Loch.
enum FanPlace: Int, CaseIterable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

    static func used(_ n: Int, left: Bool) -> [FanPlace] {
        switch n {
        case ...0: return []
        case 1: return [.topRight]
        case 2: return [.topLeft, .bottomRight]
        case 3: return [.topLeft, .topRight, .bottom]
        case 4: return [.topLeft, .topRight, .bottomLeft, .bottomRight]
        case 5: return [.topLeft, .top, .topRight, .bottomLeft, .bottomRight]
        case 6: return [.topLeft, .top, .topRight, .bottomLeft, .bottom, .bottomRight]
        case 7: return [.topLeft, .top, .topRight, .right, .bottomLeft, .bottom, .bottomRight]
        default: return left ? allCases : allCases.filter { $0 != .left }
        }
    }

    // Jede Kachel behält ihren Platz, solange es ihn gibt, die übrigen füllen der Reihe nach auf
    static func assign(_ homes: [FanPlace], left: Bool) -> [FanPlace] {
        var free: [FanPlace] = used(homes.count, left: left)
        var out: [FanPlace?] = homes.map { h in
            guard let i = free.firstIndex(of: h) else { return nil }
            return free.remove(at: i)
        }
        for i in out.indices where out[i] == nil { out[i] = free.isEmpty ? nil : free.removeFirst() }
        return out.map { $0 ?? .top }
    }
}

struct FanItem: Identifiable {
    let id: Int                       // fest je Inhalt, damit eine Kachel beim Nachladen dieselbe bleibt
    let look: FanLook
    let home: FanPlace
    let w: CGFloat, h: CGFloat
    let key: String                   // ändert sich der Inhalt, wird neu gezeichnet
    let view: AnyView
}

// Der Fächer selbst: Glas-Karte `front`, darum die Kacheln. Antippen holt eine nach vorn, noch einmal legt sie zurück.
// Kein Ziehen: Eine DragGesture in einer Liste hält das Scrollen an (docs/wissen/fehler.md).
struct FanStage: View {
    let front: FanItem
    let items: [FanItem]
    let spots: [FanPlace: (x: CGFloat, y: CGFloat, tilt: Double)]
    let center: CGPoint
    let label: String                 // ganzer Fächer als ein Satz für VoiceOver, die Werte stehen darunter noch einmal
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var start: Date?
    @State private var focus: Int?
    @State private var seen = true
    static let height: CGFloat = 470

    var body: some View {
        GeometryReader { g in
            let fit: CGFloat = min(1, g.size.width / 372)
            let half: CGFloat = g.size.width / 2 / max(0.1, fit)
            let from: Date = start ?? Date()
            TimelineView(.animation(paused: still || !seen)) { line in
                let t: Double = line.date.timeIntervalSince(from)
                ZStack {
                    ForEach(laid(half)) { p in
                        FanCard(item: p.item)
                            .equatable()
                            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .onTapGesture { tap(p.item.id) }
                            .modifier(FanFocus(state: state(p.item.id), spot: p.spot, width: p.item.w, tall: p.item.h, base: p.spot.front ? 1 : boost))
                            .modifier(FanFloat(pose: FanPose(p.spot, t: t, still: still)))
                            .modifier(FanCome(state: state(p.item.id), spot: p.spot))
                            .zIndex(focus == p.item.id ? 3 : p.spot.front ? 2 : 1)
                    }
                }
                .scaleEffect(fit)
                .frame(width: g.size.width, height: g.size.height)
            }
        }
        .frame(height: Self.height)
        .dynamicTypeSize(.large)
        .modifier(FanSeen(seen: $seen))
        .sensoryFeedback(.selection, trigger: focus)
        .onAppear { if start == nil { start = Date() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isImage)
    }

    private struct Laid: Identifiable {
        let item: FanItem
        let spot: FanSpot
        var id: Int { item.id }
    }

    // Wenige Kacheln etwas größer, sonst bleibt viel leere Fläche
    private var boost: CGFloat { items.count <= 3 ? 1.22 : 1 }

    // Kacheln am Rand rücken so weit nach innen, dass sie samt Neigung und Schweben ganz zu sehen sind
    private func laid(_ half: CGFloat) -> [Laid] {
        let places: [FanPlace] = FanPlace.assign(items.map(\.home), left: spots[.left] != nil)
        var out: [Laid] = []
        for (i, item) in items.enumerated() {
            guard let s = spots[places[i]] else { continue }
            let a: Double = abs(s.tilt) * Double.pi / 180
            let reach: CGFloat = item.w / 2 * CGFloat(cos(a)) + item.h / 2 * CGFloat(sin(a))
            let limit: CGFloat = max(0, half - reach * boost - 12)
            // Größere Kacheln auch etwas weiter weg vom Glas, aber ganz auf der Fläche
            let high: CGFloat = (item.h / 2 * CGFloat(cos(a)) + item.w / 2 * CGFloat(sin(a))) * boost
            let floor: CGFloat = max(0, Self.height / 2 - high - 8)
            let y: CGFloat = boost > 1 ? min(floor, max(-floor, s.y * 1.16)) : s.y
            let depth: Double = 0.36 + 0.06 * Double(i % 5)   // wenig Tiefe: am Rand schneidet die Listenzeile ab
            out.append(Laid(item: item, spot: FanSpot(x: min(limit, max(-limit, s.x)), y: y, tilt: s.tilt, z: depth, order: Double(i + 1), seed: i + 1, front: false)))
        }
        let mid = FanSpot(x: center.x, y: center.y, tilt: 0, z: 0.9, order: 0, seed: 0, front: true)
        out.append(Laid(item: front, spot: mid))
        return out
    }

    private func state(_ id: Int) -> FanState {
        guard let f = focus, f != front.id else { return .rest }
        return id == f ? .near : id == front.id ? .glass : .far
    }

    private func tap(_ id: Int) {
        let next: Int? = id == front.id || focus == id ? nil : id
        if still { focus = next } else { withAnimation(.spring(duration: 0.5, bounce: 0.2)) { focus = next } }
    }
}

enum FanState { case rest, near, glass, far }

// Größe, Neigung und Deckkraft beim Antippen, innerhalb der schwebenden Lage
private struct FanFocus: ViewModifier {
    let state: FanState
    let spot: FanSpot
    let width: CGFloat, tall: CGFloat
    let base: CGFloat
    func body(content: Content) -> some View {
        let big: CGFloat = min(1.6, 220 / width, 220 / tall)
        let scale: CGFloat = state == .near ? big : state == .glass ? 0.8 : state == .far ? 0.86 * base : base
        let alpha: Double = state == .glass ? 0.35 : state == .far ? 0.75 : 1
        content
            .scaleEffect(scale)
            .rotationEffect(.degrees(state == .near ? -spot.tilt : 0))
            .opacity(alpha)
    }
}

// Weg zur Mitte (vorn) oder etwas nach außen (die anderen)
private struct FanCome: ViewModifier {
    let state: FanState
    let spot: FanSpot
    func body(content: Content) -> some View {
        let k: CGFloat = state == .near ? -1 : state == .far ? 0.08 : 0
        content.offset(x: spot.x * k, y: spot.y * k)
    }
}

// Weggescrollt: Der Fächer steht, bis er wieder zu sehen ist
private struct FanSeen: ViewModifier {
    @Binding var seen: Bool
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollVisibilityChange(threshold: 0.02) { v in if seen != v { seen = v } }
        } else {
            content
        }
    }
}

// Equatable: Beim Schweben ändert sich nur die Lage, der Inhalt wird nicht bei jedem Bild neu gerechnet
private struct FanCard: View, Equatable {
    let item: FanItem
    static func == (a: FanCard, b: FanCard) -> Bool { a.item.id == b.item.id && a.item.key == b.item.key && a.item.look == b.item.look }
    var body: some View { item.view.modifier(FanPlate(look: item.look, width: item.w, height: item.h, near: true)) }
}

// Satz über dem Fächer, mittig
struct FanSay: View {
    let fact: String
    let meaning: String
    var body: some View {
        VStack(spacing: 0) {
            Text(fact)
            Text(meaning).foregroundStyle(Glow.sub)
        }
        .scaledFont(size: 27, weight: .semibold).tracking(-0.6)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12).padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(fact + " " + meaning)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Inhalt der Kacheln

// Schriftgröße, bei der das längste Wort noch in die Breite passt. minimumScaleFactor hilft dafür nicht: iOS bricht lieber mitten im Wort um
enum FanWord {
    static func size(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight = .regular, in width: CGFloat) -> CGFloat {
        let font: UIFont = UIFont.systemFont(ofSize: size, weight: weight)
        let words: [CGFloat] = text.split(whereSeparator: { $0 == " " || $0 == "-" }).map { (String($0) as NSString).size(withAttributes: [.font: font]).width + 5 }
        let long: CGFloat = words.max() ?? 0
        return long > width ? size * width / long : size
    }
}

// Zahl groß, darunter ein bis zwei Zeilen
struct FanText: View {
    let value: String
    var lines: [String] = []
    var size: CGFloat = 20
    var trailing = false
    var room: CGFloat = 96            // Platz für das längste Wort
    var body: some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 1) {
            Text(value).font(.system(size: size, weight: .semibold)).tracking(-0.4).lineLimit(1).minimumScaleFactor(0.7)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                Text(l).font(.system(size: FanWord.size(l, 12, in: room))).opacity(0.75).lineLimit(3).minimumScaleFactor(0.8)
            }
        }
        .multilineTextAlignment(trailing ? .trailing : .leading)
        .padding(.horizontal, 12).padding(.top, 11)
        .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
    }
}

// Form auf einer Kachel: dreht sich, wenn es einen Bilderbogen gibt, sonst das ruhige Bild
struct FanForm: View {
    let name: String
    let width: CGFloat
    var fps: Double = 10
    var deep = false                  // auf dunkler Kachel die helle Fassung
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let light: Bool = deep || scheme == .dark
        let film: String = name + (light ? "_hell" : "_dunkel")
        if Bundle.main.url(forResource: film, withExtension: "webp", subdirectory: "HomeDreh/start") != nil {
            FanSprite(name: film, fps: fps, still: still).frame(width: width, height: width * 0.9)
        } else {
            Image(decorative: name).resizable().scaledToFit().frame(width: width * 0.85, height: width * 0.72)
                .environment(\.colorScheme, light ? .dark : .light)
        }
    }
}

// Balken, die beim Öffnen wachsen. nil = kein Wert
struct FanBars: View {
    let values: [Double?]
    var height: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var up = false
    var body: some View {
        let peak: Double = max(0.0001, values.compactMap { $0 }.max() ?? 1)
        HStack(alignment: .bottom, spacing: values.count > 10 ? 2 : 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                let share: CGFloat = CGFloat((v ?? 0) / peak)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(v == nil ? FanTone.faint : share > 0.97 ? FanTone.line : FanTone.soft)
                    .frame(maxWidth: 14)
                    .frame(height: up || still ? max(4, height * share) : 4)
                    .animation(still ? nil : .smooth(duration: 0.6).delay(0.9 + Double(i) * 0.05), value: up)
            }
        }
        .frame(height: height, alignment: .bottom)
        .onAppear { up = true }
    }
}

// MARK: - Bewegte Form mit durchsichtigem Grund

// Bilderbogen aus HomeDreh/start: 8 Spalten, 5 Zeilen. Die Videos in HomeDreh haben einen festen Grund und passen deshalb nicht auf Glas.
// Core Animation schaltet die Bilder selbst weiter, SwiftUI rechnet dafür nichts.
struct FanSprite: UIViewRepresentable {
    let name: String
    let fps: Double
    let still: Bool
    func makeUIView(context: Context) -> FanSpriteView { FanSpriteView() }
    func updateUIView(_ view: FanSpriteView, context: Context) { view.show(name, fps: fps, still: still) }
}

final class FanSpriteView: UIView {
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
