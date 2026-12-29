import SwiftUI
import Charts

// Vier Gesten (Jonas 2026-12-29, Prototyp „Fünf Gesten für celado“): Gewicht schieben, Pause drehen,
// Gewichtskurve mit Blick nach vorn, Schlafzeiten auf einem Zifferblatt.
// Alle vier lassen sich auch ohne Ziehen bedienen: VoiceOver stellt sie mit Wischen nach oben und unten.

// MARK: - Drehen an einem Ring

private struct RingBand: Shape {
    let inner: CGFloat      // Radius, ab dem der Finger zählt
    func path(in r: CGRect) -> Path {
        var p = Path(ellipseIn: r)
        let d: CGFloat = inner * 2
        p.addEllipse(in: CGRect(x: r.midX - inner, y: r.midY - inner, width: d, height: d))
        return p
    }
}

/// Nur das Band am Rand nimmt den Finger an, in der Mitte scrollt die Seite weiter. Winkel in Umdrehungen, 0 ist oben.
struct RingTurn: ViewModifier {
    let side: CGFloat
    let inner: CGFloat
    let began: (Double) -> Void
    let moved: (Double) -> Void      // gedrehter Anteil seit dem letzten Mal
    let ended: () -> Void
    @GestureState private var active = false
    @State private var last: Double?

    func body(content: Content) -> some View {
        content
            .contentShape(RingBand(inner: inner), eoFill: true)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($active) { _, on, _ in on = true }
                    .onChanged { v in
                        let a: Double = angle(v.location)
                        if let l = last { moved(Self.way(from: l, to: a)) } else { began(a) }
                        last = a
                    }
            )
            // Auch wenn iOS die Geste abbricht, endet das Drehen
            .onChange(of: active) { _, on in if !on, last != nil { last = nil; ended() } }
    }

    private func angle(_ p: CGPoint) -> Double {
        let m: CGFloat = side / 2
        let a: Double = atan2(Double(p.x - m), Double(m - p.y)) / (2 * Double.pi)
        return a < 0 ? a + 1 : a
    }

    static func way(from: Double, to: Double) -> Double {
        let d: Double = to - from
        return d > 0.5 ? d - 1 : d < -0.5 ? d + 1 : d
    }

    static func point(_ turn: Double, radius: CGFloat, side: CGFloat) -> CGPoint {
        let a: Double = turn * 2 * Double.pi
        return CGPoint(x: side / 2 + radius * CGFloat(sin(a)), y: side / 2 - radius * CGFloat(cos(a)))
    }
}

// MARK: - Gewicht schieben

/// Das Gewicht liegt auf einem Lineal: ziehen oder werfen, es rastet im Gewichtsschritt der Übung ein.
/// Ein Tipp auf die Zahl öffnet den Ziffernblock, ein Tipp aufs Lineal springt zu diesem Gewicht.
struct WeightRuler: View {
    let kg: Double
    let inc: Double
    let last: Double?
    let best: Double?
    let unit: String
    let tight: Bool          // iPhone SE: Zahl links, Lineal rechts, so hoch wie die Kachel darunter
    let set: (Double) -> Void
    let edit: () -> Void

    @State private var pos: CGFloat
    @State private var base: Double
    @State private var shown: Int
    @State private var from: CGFloat?
    @State private var sent: (kg: Double, at: Date)?
    @State private var live = RulerSpot()

    static let step: CGFloat = 40

    init(kg: Double, inc: Double, last: Double?, best: Double?, unit: String, tight: Bool, set: @escaping (Double) -> Void, edit: @escaping () -> Void) {
        self.kg = kg; self.inc = max(0.25, inc); self.last = last; self.best = best
        self.unit = unit; self.tight = tight; self.set = set; self.edit = edit
        let g = Self.grid(kg, max(0.25, inc))
        _base = State(initialValue: g.base)
        _pos = State(initialValue: CGFloat(g.index))
        _shown = State(initialValue: g.index)
    }

    // Das Raster geht vom eingetragenen Wert aus, wie − und +: 14,5 plus 2 ist 16,5
    static func grid(_ kg: Double, _ inc: Double) -> (base: Double, index: Int) {
        let n: Double = (kg / inc + 0.0001).rounded(.down)
        let rest: Double = ((kg - n * inc) * 100).rounded() / 100
        return (rest < 0.01 ? 0 : rest, Int(n))
    }

    private var low: Int { base > 0 ? 0 : 1 }
    private var high: Int {
        let top: Double = max(kg, max(last ?? 0, best ?? 0))
        return Int(min(500, max(100, top * 1.6)) / inc)
    }
    private func weight(_ i: Int) -> Double { ((base + Double(i) * inc) * 100).rounded() / 100 }

    var body: some View {
        Group {
            if tight {
                HStack(spacing: 6) {
                    number.frame(width: 104)
                    scale
                }
            } else {
                VStack(spacing: 8) {
                    number
                    scale
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .sensoryFeedback(.selection, trigger: shown)
        .onChange(of: kg) { _, v in follow(v) }
    }

    private var number: some View {
        Button(action: edit) {
            VStack(spacing: 0) {
                Text(ProfileEditor.fmt(weight(shown)))
                    .scaledFont(size: 38, weight: .semibold).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                Text(tight ? unit : unit + compare).font(.footnote).foregroundStyle(Glow.sub)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(unit), \(ProfileEditor.fmt(weight(shown)))")
        .accessibilityHint("Öffnet den Ziffernblock")
    }

    private var compare: String {
        let w: Double = weight(shown)
        if let b = best, w > b + 0.01 { return ", so viel wie noch nie" }
        guard let l = last else { return "" }
        let d: Double = w - l
        if abs(d) < 0.01 { return ", wie letztes Mal" }
        return ", \(ProfileEditor.fmt(abs(d)))\u{00A0}kg \(d > 0 ? "mehr" : "weniger") als letztes Mal"
    }

    private var scale: some View {
        GeometryReader { g in
            RulerScale(pos: pos, base: base, inc: inc, low: low, high: high, last: last, best: best, tight: tight, live: live) { shown = $0 }
                .contentShape(Rectangle())
                .onTapGesture { p in tap(p.x - g.size.width / 2) }
                .modifier(HSwipe(changed: { dx, _ in drag(dx) }, ended: { dx, far in drop(dx, far) }))
        }
        .frame(height: tight ? 74 : 86)
        .accessibilityElement()
        .accessibilityLabel("Gewicht")
        .accessibilityValue("\(ProfileEditor.fmt(weight(shown))) Kilogramm")
        .accessibilityAdjustableAction { d in
            MainActor.assumeIsolated { go(Int(pos.rounded()) + (d == .increment ? 1 : -1)) }
        }
    }

    private func drag(_ dx: CGFloat) {
        if from == nil { from = live.pos }     // mitten im Ausrollen gefangen: dort geht es weiter
        let x: CGFloat = (from ?? pos) - dx / Self.step
        let lo = CGFloat(low), hi = CGFloat(high)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            pos = x < lo ? lo - GlowMotion.rubber(lo - x, limit: 1.2) : x > hi ? hi + GlowMotion.rubber(x - hi, limit: 1.2) : x
        }
    }

    private func drop(_ dx: CGFloat, _ far: CGFloat) {
        guard let f = from else { return }
        from = nil
        let speed: CGFloat = (far - dx) * 4    // HSwipe schätzt 0,25 s voraus
        go(Int((f - far / Self.step).rounded()), speed: -speed)
    }

    private func tap(_ x: CGFloat) {
        let near: Int = (-6...6).min { abs(RulerScale.x(CGFloat($0)) - x) < abs(RulerScale.x(CGFloat($1)) - x) } ?? 0
        go(Int(pos.rounded()) + near)
    }

    private func go(_ i: Int, speed: CGFloat = 0) {
        let goal: Int = min(high, max(low, i))
        withAnimation(GlowMotion.release(from: pos * Self.step, to: CGFloat(goal) * Self.step, velocity: speed)) { pos = CGFloat(goal) }
        let w: Double = weight(goal)
        guard abs(w - (sent?.kg ?? kg)) > 0.001 else { return }
        sent = (w, Date())
        set(w)
    }

    // Wert von außen (Ziffernblock, Sprache, Uhr). Die Antwort auf einen älteren Zug zählt nicht, sonst springt das Lineal zurück.
    private func follow(_ v: Double) {
        if let s = sent {
            if abs(s.kg - v) < 0.001 { sent = nil; return }
            if Date().timeIntervalSince(s.at) < 1.5 { return }
            sent = nil
        }
        guard from == nil, abs(weight(Int(pos.rounded())) - v) > 0.001 else { return }
        let g = Self.grid(v, inc)
        base = g.base
        shown = g.index
        withAnimation(GlowMotion.swap) { pos = CGFloat(g.index) }
    }
}

/// Wo das Lineal gerade wirklich steht, auch mitten in der Bewegung
final class RulerSpot { var pos: CGFloat = 0 }

private struct RulerScale: View, Animatable {
    var pos: CGFloat
    let base: Double
    let inc: Double
    let low: Int
    let high: Int
    let last: Double?
    let best: Double?
    let tight: Bool
    let live: RulerSpot
    let passed: (Int) -> Void

    var animatableData: CGFloat {
        get { pos }
        set { pos = newValue }
    }

    // In der Mitte ist mehr Platz, dort steht die Zahl größer
    static func x(_ d: CGFloat) -> CGFloat { 36 * d + 22 * CGFloat(tanh(Double(d) * 1.4)) }

    var body: some View {
        live.pos = pos
        let now: Int = min(high, max(low, Int(pos.rounded())))
        return Canvas { c, size in
            let mid: CGFloat = size.width / 2
            let line: CGFloat = tight ? 28 : 38      // Höhe des höchsten Strichs
            let top: CGFloat = 12
            for i in max(low, Int(pos) - 6)...max(low, min(high, Int(pos) + 7)) {
                let d: CGFloat = CGFloat(i) - pos
                let x: CGFloat = mid + Self.x(d)
                guard x > -20, x < size.width + 20 else { continue }
                let near: CGFloat = CGFloat(exp(-Double(d * d) * 1.6))
                var g = c
                g.opacity = Double(min(1, max(0, 1.2 - abs(x - mid) / (mid * 0.95))))
                let h: CGFloat = line * (0.4 + 0.6 * near)
                let bar = CGRect(x: x - 1.5, y: top + (line - h) / 2, width: 3, height: h)
                g.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(near > 0.5 ? Glow.ink : Glow.sub.opacity(0.6)))
                let w: Double = ((base + Double(i) * inc) * 100).rounded() / 100
                let text = Text(ProfileEditor.fmt(w)).font(.system(size: 12 + 4 * near, weight: near > 0.5 ? .semibold : .regular)).monospacedDigit()
                g.draw(text.foregroundStyle(near > 0.5 ? Color.primary : Glow.sub), at: CGPoint(x: x, y: top + line + 11))
            }
            mark(c, best, "Bestwert", y: 5, mid: mid, width: size.width)
            mark(c, last, "zuletzt", y: top + line + 25, mid: mid, width: size.width)
        }
        .onChange(of: now) { _, i in passed(i) }
    }

    private func mark(_ c: GraphicsContext, _ kg: Double?, _ name: String, y: CGFloat, mid: CGFloat, width: CGFloat) {
        guard let kg else { return }
        let d: CGFloat = CGFloat((kg - base) / inc) - pos
        let x: CGFloat = mid + Self.x(d)
        var g = c
        g.opacity = Double(min(1, max(0, 1.2 - abs(x - mid) / (mid * 0.95))))
        guard g.opacity > 0 else { return }
        g.draw(Text(name).font(.system(size: 11)).foregroundStyle(Glow.sub), at: CGPoint(x: x, y: y))
    }
}

// MARK: - Pause drehen

/// Wächst aus dem Knopf „Satz fertig“ zum Ring
private struct RestGrow: View, Animatable {
    var p: CGFloat
    let from: CGRect
    let side: CGFloat
    var animatableData: CGFloat {
        get { p }
        set { p = newValue }
    }
    var body: some View {
        let w: CGFloat = from.width + (side - from.width) * p
        let h: CGFloat = from.height + (side - from.height) * p
        let x: CGFloat = from.midX + (side / 2 - from.midX) * p
        let y: CGFloat = from.midY + (side / 2 - from.midY) * p
        RoundedRectangle(cornerRadius: min(w, h) / 2, style: .continuous)
            .fill(Glow.ink)
            .frame(width: max(1, w), height: max(1, h))
            .position(x: x, y: y)
            .opacity(Double(min(1, max(0, (1 - p) * 2))))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Satzpause als Ring. Am Griff drehen macht sie länger oder kürzer, in Schritten von 5 Sekunden.
struct RestDial: View {
    let node: UINode
    var width: CGFloat = 250
    let button: CGRect?                  // wo „Satz fertig“ eben stand (Bildschirm)
    @Binding var turning: Bool
    let set: (Int) -> Void               // neue Restzeit in Sekunden
    let save: () -> Void                 // Pause für diese Übung merken

    @Environment(\.dynamicTypeSize) private var size
    @State private var held: Double?
    @State private var raw: Double = 0
    @State private var ahead: Date?      // eben eingestellt, die Web-App hat es noch nicht zurückgemeldet
    @State private var full: Double = 180
    @State private var grown: CGFloat = 0
    @State private var turned = false

    private var end: Double { (node.num("end") ?? 0) / 1000 }
    private var total: Double { max(1, node.num("total") ?? 1) }

    // Eine Umdrehung: immer Luft zum Verlängern
    static func round(for total: Double) -> Double { total <= 150 ? 180 : total <= 270 ? 300 : max(600, total + 60) }

    private func left(_ now: Date) -> Double {
        if let h = held { return h }
        if let a = ahead { return max(0, a.timeIntervalSince(now)) }
        return max(0, end - now.timeIntervalSince1970)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left: Double = left(ctx.date)
            VStack(spacing: 6) {
                if size.isAccessibilitySize {
                    // Sehr große Schrift passt nicht in den Ring: Zeit, Text und Balken untereinander
                    VStack(spacing: 8) {
                        time(left).scaledFont(size: 40, weight: .semibold).fixedSize()
                        of(left).fixedSize(horizontal: false, vertical: true)
                        MeterBar(share: left / total)
                    }
                } else {
                    ring(left)
                    foot
                }
            }
            .frame(maxWidth: .infinity)
            .sensoryFeedback(trigger: left <= 0) { _, over in over ? .impact(weight: .heavy, intensity: 1) : nil }
        }
        .sensoryFeedback(.selection, trigger: held) { _, new in new != nil }
        .onAppear {
            full = Self.round(for: total)
            if button == nil || GlowMotion.calm { grown = 1 } else { withAnimation(GlowMotion.card) { grown = 1 } }
        }
        .onChange(of: end) { _, _ in ahead = nil }
        .onDisappear { turning = false }
    }

    private func time(_ left: Double) -> some View {
        Text(restText(Int(left.rounded(.up)))).monospacedDigit().foregroundStyle(.primary)
            .contentTransition(.numericText(countsDown: true))
    }

    private func of(_ left: Double) -> some View {
        Text("noch von \(Self.clock(held == nil ? total : max(15, total + left - max(0, end - Date().timeIntervalSince1970))))")
            .font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit().multilineTextAlignment(.center)
    }

    private func ring(_ left: Double) -> some View {
        ZStack {
            RestTicks(share: left / full, held: held != nil)
            VStack(spacing: 0) {
                time(left).scaledFont(size: width * 0.21, weight: .semibold).fixedSize()
                of(left)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .opacity(Double(grown))
        .overlay {
            if let b = button, grown < 1 || !GlowMotion.calm {
                GeometryReader { g in
                    let o: CGPoint = g.frame(in: .global).origin
                    RestGrow(p: grown, from: b.offsetBy(dx: -o.x, dy: -o.y), side: width)
                }
            }
        }
        .frame(width: width, height: width)
        .modifier(RingTurn(side: width, inner: width / 2 - 46, began: { _ in begin() }, moved: { turn($0) }, ended: finish))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pause")
        .accessibilityValue("noch \(Self.clock(left))")
        .accessibilityAdjustableAction { d in
            MainActor.assumeIsolated {
                let now: Double = self.left(Date())
                commit(min(full - 5, max(5, now + (d == .increment ? 15 : -15))))
            }
        }
        .accessibilityAction(named: "Pause für diese Übung merken") { MainActor.assumeIsolated { save() } }
    }

    @ViewBuilder private var foot: some View {
        Group {
            if turned {
                Button("Für diese Übung merken") { save(); withAnimation(GlowMotion.swap) { turned = false } }.buttonStyle(PlainLinkStyle())
            } else {
                Text("Dreh am Ring für mehr oder weniger Zeit").font(.footnote).foregroundStyle(Glow.sub).multilineTextAlignment(.center)
            }
        }
        .frame(minHeight: 44)
        .accessibilityHidden(!turned)
    }

    private func begin() {
        raw = left(Date())
        held = raw
        turning = true
        // Wer lange festhält, verliert die Pause nicht: kurz vor dem Ende die gehaltene Zeit setzen
        var until: Double = end
        Task { @MainActor in
            while held != nil {
                try? await Task.sleep(for: .milliseconds(400))
                guard let h = held else { return }
                if until - Date().timeIntervalSince1970 < 1.5 { set(Int(h)); until = Date().timeIntervalSince1970 + h }
            }
        }
    }

    private func turn(_ way: Double) {
        raw = min(full - 5, max(5, raw + way * full))
        let step: Double = (raw / 5).rounded() * 5
        if step != held { held = step }
    }

    private func finish() {
        let h: Double? = held
        held = nil
        turning = false
        if let h, h == (h / 5).rounded() * 5 { commit(h) }     // nur angetippt: nichts ändern
    }

    private func commit(_ sec: Double) {
        ahead = Date().addingTimeInterval(sec)
        withAnimation(GlowMotion.swap) { turned = true }
        set(Int(sec))
        Task { @MainActor in try? await Task.sleep(for: .seconds(2)); ahead = nil }
    }

    static func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}

private struct RestTicks: View {
    let share: Double
    let held: Bool
    var body: some View {
        Canvas { c, size in
            let n = 60
            let side: CGFloat = min(size.width, size.height)
            let r: CGFloat = side / 2 - 12
            for i in 0..<n {
                let at: Double = (Double(i) + 0.5) / Double(n)
                var line = Path()
                line.move(to: RingTurn.point(at, radius: r - 7, side: side))
                line.addLine(to: RingTurn.point(at, radius: r + 7, side: side))
                c.stroke(line, with: .color(at < share ? Glow.ink : HomeTile.track), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
            }
            let k: CGPoint = RingTurn.point(min(1, max(0, share)), radius: r, side: side)
            let s: CGFloat = held ? 11 : 9.5
            let knob = Path(ellipseIn: CGRect(x: k.x - s, y: k.y - s, width: s * 2, height: s * 2))
            c.fill(knob, with: .color(HomeTile.card))
            c.stroke(knob, with: .color(Glow.ink), lineWidth: 4)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Gewichtskurve mit Blick nach vorn

/// Finger über die Kurve: links gemessene Tage, rechts der Ausblick beim jetzigen Tempo. Die Fahne spielt ein anderes Zieldatum
/// durch, sie ändert nichts am Plan. Ohne genug Messungen (WeightPace) gibt es keinen Ausblick.
struct WeightOutlook: View {
    let all: [(Date, Double)]
    let goal: Double?
    let from: Date
    @State private var pick: Date?
    @State private var flag: Date?
    @State private var room: Date?        // rechter Rand, steht beim Ziehen fest

    private var own: Date? { WeightCurve.arrival(all, goal: goal) }
    private var end: Date? { own == nil ? nil : flag ?? own }

    private func edge(_ end: Date?) -> Date? {
        guard let e = end, let l = all.last?.0 else { return nil }
        return e.addingTimeInterval(max(21 * 86400, e.timeIntervalSince(l) * 0.3))
    }

    private var mark: (at: Date, kg: Double, ahead: Bool)? {
        guard let p = pick, let now = all.last else { return nil }
        if p <= now.0 || end == nil {
            guard let m = all.min(by: { abs($0.0.timeIntervalSince(p)) < abs($1.0.timeIntervalSince(p)) }) else { return nil }
            return (m.0, m.1, false)
        }
        guard let e = end, let g = goal else { return nil }
        let d: Date = min(p, e)
        let share: Double = d.timeIntervalSince(now.0) / max(1, e.timeIntervalSince(now.0))
        return (d, now.1 + (g - now.1) * share, true)
    }

    var body: some View {
        let m = mark
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                ValueText(value: headline(m), unit: "kg", size: 40)
                Spacer(minLength: 8)
                if let s = side(m) {
                    Text(s).font(.subheadline).foregroundStyle(Glow.sub).multilineTextAlignment(.trailing).fixedSize()
                }
            }
            WeightCurve(all: all, goal: goal, from: from, height: 180, scale: true,
                        look: CurveLook(mark: m.map { ($0.at, $0.kg) }, ahead: m?.ahead ?? false, end: end, until: room ?? edge(end), pick: $pick,
                                        flag: { move($0) }, drop: { withAnimation(GlowMotion.card) { room = nil } }))
                .accessibilityValue(own == nil ? "" : foot)
                .accessibilityAdjustableAction { d in
                    MainActor.assumeIsolated { if let e = end { move(e.addingTimeInterval(d == .increment ? 7 * 86400 : -7 * 86400)); room = nil } }
                }
            if own != nil {
                Text(foot).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                if flag != nil {
                    Button("Zurück auf dein Tempo") { withAnimation(GlowMotion.card) { flag = nil; room = nil } }.buttonStyle(PlainLinkStyle())
                }
            }
        }
        .sensoryFeedback(.selection, trigger: m.map { GlowrepShared.day($0.at) })
        .sensoryFeedback(.selection, trigger: flag.map { GlowrepShared.day($0) })
    }

    private func headline(_ m: (at: Date, kg: Double, ahead: Bool)?) -> String {
        if let m { return m.ahead ? "≈\u{00A0}\(TrendFmt.num(m.kg))" : ProfileEditor.fmt(m.kg) }
        return all.last.map { ProfileEditor.fmt($0.1) } ?? "–"
    }

    private func side(_ m: (at: Date, kg: Double, ahead: Bool)?) -> String? {
        if let m { return Self.day(m.at) + (m.ahead ? "\nAusblick" : "\ngemessen") }
        guard let d = WeightPace.perWeek(all) else { return nil }
        return TrendFmt.signed(d, TrendFmt.num(abs(d)) + "\u{00A0}kg") + "\npro Woche"
    }

    private static func day(_ d: Date) -> String { TrendFmt.date(GlowrepShared.day(d), "d. MMMM") }

    private func move(_ d: Date) {
        guard let l = all.last?.0 else { return }
        if room == nil { room = edge(end) }
        let lo: Date = max(l, Date()).addingTimeInterval(14 * 86400), hi: Date = l.addingTimeInterval(78 * 7 * 86400)
        flag = min(hi, max(lo, d))
    }

    private var foot: String {
        guard let f = flag, let now = all.last, let g = goal else { return "Zieh die Fahne, um ein anderes Zieldatum durchzuspielen." }
        let weeks: Double = f.timeIntervalSince(now.0) / (7 * 86400)
        let need: Double = abs(g - now.1) / max(0.5, weeks)
        let pace: Double = abs(WeightPace.perWeek(all) ?? 0)
        var s = "Ziel am \(Self.day(f)): Dafür brauchst du \(TrendFmt.num(need))\u{00A0}kg pro Woche, gerade sind es \(TrendFmt.num(pace))."
        // Mehr als etwa 1 % des Gewichts pro Woche gilt beim Abnehmen als zu schnell
        if g < now.1, need / now.1 > 0.01 { s += " Das ist sehr schnell, dabei gehen leicht Muskeln verloren." }
        return s
    }
}

/// Zusätze für die große, bedienbare Kurve
struct CurveLook {
    let mark: (Date, Double)?
    let ahead: Bool
    let end: Date?
    let until: Date?
    let pick: Binding<Date?>
    let flag: (Date) -> Void
    let drop: () -> Void
}

struct CurveTouch: ViewModifier {
    let look: CurveLook?
    let goal: Double?
    @State private var grab: CGFloat?
    @GestureState private var active = false

    func body(content: Content) -> some View {
        if let l = look {
            content
                .chartXSelection(value: l.pick)
                .chartOverlay { proxy in
                    GeometryReader { g in
                        if let e = l.end, let kg = goal, let plot = proxy.plotFrame, let x = proxy.position(forX: e), let y = proxy.position(forY: kg) {
                            let f: CGRect = g[plot]
                            handle
                                .gesture(drag(l, proxy, at: x))
                                .position(x: f.minX + x, y: f.minY + y)
                        }
                    }
                }
                .onChange(of: active) { _, on in if !on { grab = nil; l.drop() } }
        } else {
            content
        }
    }

    private var handle: some View {
        Image(systemName: "flag.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Glow.onInk)
            .frame(width: 32, height: 32).background(Glow.ink, in: Circle())
            .scaleEffect(active ? 1.15 : 1).animation(GlowMotion.press, value: active)
            .frame(width: 48, height: 48).contentShape(Circle())
    }

    private func drag(_ l: CurveLook, _ proxy: ChartProxy, at x: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($active) { _, on, _ in on = true }
            .onChanged { v in
                let start: CGFloat = grab ?? x
                if grab == nil { grab = x }
                guard abs(v.translation.width) > 2 else { return }
                let to: CGFloat = min(proxy.plotSize.width - 16, max(0, start + v.translation.width))
                if let d: Date = proxy.value(atX: to) { l.flag(d) }
            }
    }
}

// MARK: - Schlafzeiten auf dem Zifferblatt

/// 24 Stunden, Mitternacht oben. Sonne oder blauer Bogen: wann du aufstehst, die ganze Nacht wandert mit.
/// Mond: wie viel Schlaf du brauchst. Gespeichert wird erst beim Loslassen.
struct SleepDial: View {
    @Binding var wake: Int          // Minuten ab Mitternacht
    @Binding var base: Double       // Grundbedarf in Minuten
    let extra: Double               // Zuschlag für heute (fehlender Schlaf, Anstrengung)
    let wind: Int                   // Abschalten, Minuten vorher
    var side: CGFloat = 280
    let exact: () -> Void           // genaue Uhrzeit wählen

    private enum Part { case sun, moon }
    @State private var part: Part?
    @State private var newWake: Int?
    @State private var newBase: Double?
    @State private var raw: Double = 0

    static let needs: ClosedRange<Double> = 360...600
    private var up: Int { newWake ?? wake }
    private var need: Double { (newBase ?? base) + extra }
    private var bed: Double { Self.wrap(Double(up) - need) }

    static func wrap(_ m: Double) -> Double { let r: Double = m.truncatingRemainder(dividingBy: 1440); return r < 0 ? r + 1440 : r }
    static func clock(_ m: Double) -> String { let i: Int = Int(wrap(m.rounded())) % 1440; return String(format: "%d:%02d", i / 60, i % 60) }

    var body: some View {
        let b: Double = bed / 1440, w: Double = Double(up) / 1440
        let r: CGFloat = side / 2 - 22
        VStack(spacing: 14) {
            ZStack {
                face(bed: b, wake: w, r: r)
                VStack(spacing: 0) {
                    ValueText(value: CoachMath.hm(need), size: 26)
                    Text("Schlaf").font(.subheadline).foregroundStyle(Glow.sub)
                }
                .frame(width: side * 0.46)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                knob("moon.fill", on: part == .moon).position(RingTurn.point(b, radius: r, side: side))
                    .accessibilityElement().accessibilityLabel("Schlafbedarf").accessibilityValue(CoachMath.hm(newBase ?? base))
                    .accessibilityAdjustableAction { d in MainActor.assumeIsolated { base = Self.clamp(base + (d == .increment ? 15 : -15)) } }
                knob("sun.max.fill", on: part == .sun).position(RingTurn.point(w, radius: r, side: side))
                    .accessibilityElement().accessibilityLabel("Aufstehen").accessibilityValue(Self.clock(Double(up)))
                    .accessibilityAdjustableAction { d in MainActor.assumeIsolated { wake = (wake + (d == .increment ? 15 : 1425)) % 1440 } }
            }
            .frame(width: side, height: side)
            .modifier(RingTurn(side: side, inner: side / 2 - 52, began: { begin($0) }, moved: { turn($0) }, ended: finish))
            // Laufen beim Ziehen mit
            HStack(alignment: .top) {
                time("Ins Bett", bed, .leading).accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                Button(action: exact) { time("Aufstehen", Double(up), .trailing).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Genaue Uhrzeit wählen")
            }
        }
        .sensoryFeedback(.selection, trigger: up)
        .sensoryFeedback(.selection, trigger: newBase ?? base)
    }

    private func time(_ name: String, _ m: Double, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 1) {
            ValueText(value: Self.clock(m))
            Text(name).font(.subheadline).foregroundStyle(Glow.sub)
        }
    }

    private static func clamp(_ v: Double) -> Double { min(needs.upperBound, max(needs.lowerBound, v)) }

    private func face(bed: Double, wake: Double, r: CGFloat) -> some View {
        let color: Color = ScoreTile.color(.sleep)
        let s: CGFloat = side
        let night: Double = need / 1440, before: Double = Double(wind) / 1440
        return Canvas { c, _ in
            let mid = CGPoint(x: s / 2, y: s / 2)
            func arc(_ from: Double, _ len: Double) -> Path {
                var p = Path()
                p.addArc(center: mid, radius: r, startAngle: .degrees(from * 360 - 90), endAngle: .degrees((from + len) * 360 - 90), clockwise: false)
                return p
            }
            c.stroke(Path(ellipseIn: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2)), with: .color(HomeTile.tray), lineWidth: 40)
            let round = StrokeStyle(lineWidth: 40, lineCap: .round)
            if before > 0 { c.stroke(arc(bed - before, before), with: .color(color.opacity(0.35)), style: round) }
            c.stroke(arc(bed, night), with: .color(color), style: round)
            for h in 0..<24 {
                let main: Bool = h % 6 == 0
                var line = Path()
                line.move(to: RingTurn.point(Double(h) / 24, radius: r - 28, side: s))
                line.addLine(to: RingTurn.point(Double(h) / 24, radius: r - (main ? 35 : 32), side: s))
                c.stroke(line, with: .color(Glow.sub.opacity(main ? 0.9 : 0.4)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                if main { c.draw(Text("\(h)").font(.system(size: 13)).foregroundStyle(Glow.sub), at: RingTurn.point(Double(h) / 24, radius: r - 47, side: s)) }
            }
        }
        .accessibilityHidden(true)
    }

    private func knob(_ symbol: String, on: Bool) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(GlowTone.knobInk)
            .frame(width: 34, height: 34).background(Color.white, in: Circle())
            .scaleEffect(on ? 1.12 : 1).animation(GlowMotion.press, value: on)
    }

    private func begin(_ a: Double) {
        let toBed: Double = abs(RingTurn.way(from: bed / 1440, to: a)), toWake: Double = abs(RingTurn.way(from: Double(up) / 1440, to: a))
        part = toBed < toWake && toBed < 0.045 ? .moon : .sun
        raw = part == .moon ? base : Double(wake)
    }

    private func turn(_ way: Double) {
        if part == .moon {
            raw -= way * 1440              // später ins Bett heißt weniger Schlaf
            newBase = (Self.clamp(raw) / 15).rounded() * 15
        } else {
            raw += way * 1440
            newWake = Int(Self.wrap((raw / 15).rounded() * 15)) % 1440
        }
    }

    private func finish() {
        if let w = newWake { wake = w }
        if let b = newBase { base = b }
        part = nil; newWake = nil; newBase = nil
    }
}

private extension GlowTone {
    // Auf den weißen Griffen in beiden Modi gleich
    static let knobInk = Color(red: 0.29, green: 0.416, blue: 0.561)
}
