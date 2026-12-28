import SwiftUI
import UIKit

// Einführung (Jonas 2026-12-28): vier Szenen, die ineinander übergehen. Eine Karte und dieselbe Figur gehen durch alle Seiten:
// der Satz des Tages, ein Tipp je Satz (Scheiben stapeln sich unter der Figur), aus den Scheiben wird die Kurve, am Ende der Plan.
// Alles sind Beispielwerte. Jede Seite spielt einmal und bleibt dann stehen; bei „Bewegung reduzieren“ steht sofort das Endbild.

struct GlowrepTour: View {
    let short: Bool
    let done: () -> Void
    @State private var page = 0
    @State private var clock = TourClock()
    @State private var film = TourFilm()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Slide { let fact: String; let meaning: String }
    private let all: [Slide] = [
        Slide(fact: "Jeden Morgen ein Satz.", meaning: "Er sagt dir, was heute dran ist und warum."),
        Slide(fact: "Ein Tipp je Satz.", meaning: "Gewicht anpassen, „Satz\u{00A0}fertig“ tippen, die Pause läuft von selbst."),
        Slide(fact: "Du siehst, ob du stärker wirst.", meaning: "Trends zeigt jede Übung, dein Gewicht und deinen Schlaf."),
        Slide(fact: "Dein Plan bleibt beweglich.", meaning: "Tippe ein Training an und verschiebe, tausche oder ändere es."),
    ]
    private var slides: [Slide] { short ? Array(all.prefix(3)) : all }
    private var last: Bool { page == slides.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            marks.padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 12)
            // Bild so hoch wie möglich; bei sehr großer Schrift scrollt die Seite, statt etwas abzuschneiden
            ViewThatFits(in: .vertical) {
                scene
                ScrollView { scene }
            }
            .frame(maxWidth: 440, maxHeight: .infinity, alignment: .top)
            .modifier(HSwipe(minDistance: 14, changed: { _, _ in }, ended: { dx, far in
                if min(dx, far) < -50, !last { go(page + 1) } else if max(dx, far) > 50, page > 0 { go(page - 1) }
            }))
            VStack(spacing: 0) {
                Button(last ? "Los geht es" : "Weiter") { if last { done() } else { go(page + 1) } }
                    .buttonStyle(NowPrimaryStyle())
                Button(last ? "Zurück" : "Überspringen") { if last { go(page - 1) } else { done() } }
                    .buttonStyle(PlainLinkStyle())
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
            .frame(maxWidth: 440)
        }
        .frame(maxWidth: .infinity)
        .background(Glow.bg.ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: page)
        .task(id: scheme) {
            film = await TourFilm.load(light: scheme == .dark)
            if !clock.begun { clock.play(0, from: 0, still: still) }     // erst mit der Figur loslegen
        }
        .task(id: clock.run) {
            guard clock.moving else { return }
            try? await Task.sleep(for: .seconds(clock.length + 0.1))
            if !Task.isCancelled { clock.moving = false }                // steht, kostet nichts mehr
        }
    }

    private func go(_ to: Int) {
        let now: Double = clock.time(Date())
        let start: Double = to == 0 ? 0 : TourClock.ends[to - 1]
        withAnimation(GlowMotion.swap) { page = to }
        clock.play(to, from: to == 0 || now > start ? start : now, still: still)
    }

    private var marks: some View {
        HStack(spacing: 6) {
            ForEach(slides.indices, id: \.self) { i in
                Capsule().fill(i <= page ? Glow.ink : HomeTile.track).frame(height: 4)
            }
        }
        .frame(maxWidth: 440)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Seite \(page + 1) von \(slides.count)")
    }

    private var scene: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.animation(paused: !clock.moving)) { line in
                let t: Double = clock.time(line.date)
                Canvas { c, size in TourScene.draw(c, size, t: t, film: film) }
            }
            .frame(minHeight: 312, maxHeight: 470)
            .background(HomeTile.tray)
            .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius + 6, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Beispielbild")
            .accessibilityAddTraits(.isImage)
            // Alle Texte liegen übereinander, damit das Bild beim Weiterblättern gleich hoch bleibt
            ZStack(alignment: .top) {
                ForEach(slides.indices, id: \.self) { i in
                    PageSay(fact: slides[i].fact, meaning: slides[i].meaning, size: 26)
                        .opacity(i == page ? 1 : 0)
                        .accessibilityHidden(i != page)
                }
            }
        }
        .padding(.horizontal, 16)
    }
}

// Läuft vom Ende der letzten Seite bis zum Ende dieser und bleibt stehen. Wer früher weitertippt, sieht den Rest im Schnelldurchlauf.
struct TourClock {
    static let ends: [Double] = [3.2, 7.6, 10.8, 14.2]
    private static let quick: Double = 0.3
    var moving = false
    private(set) var run = 0
    private(set) var begun = false
    private var began = Date()
    private var from: Double = 0
    private var gap: Double = 0       // was von der vorigen Seite noch fehlt
    private var end: Double = 0

    var length: Double { (gap > 0 ? Self.quick : 0) + end - from - gap }

    mutating func play(_ page: Int, from t: Double, still: Bool) {
        let start: Double = page == 0 ? 0 : Self.ends[page - 1]
        begun = true
        began = Date()
        end = Self.ends[page]
        from = t
        gap = max(0, start - t)
        moving = !still
        run += 1
    }

    func time(_ now: Date) -> Double {
        guard moving else { return end }
        let e: Double = max(0, now.timeIntervalSince(began))
        if gap > 0, e < Self.quick { return from + gap * e / Self.quick }
        return min(end, from + gap + e - (gap > 0 ? Self.quick : 0))
    }
}

// Figur mit Langhantel: 40 Bilder auf einem Bogen, 8 mal 5. Der Bogen wird einmal neu gezeichnet und für die Zeilen im Plan
// verkleinert: Ausschnitte des rohen Bogens bremsten die letzte Seite auf rund 23 Bilder je Sekunde (iPhone SE, 2026-12-28).
struct TourFilm {
    var large: [Image] = []
    var small: [Image] = []

    static func load(light: Bool) async -> TourFilm {
        let sex: String = MuscleFigure.resolve(UserDefaults.standard.string(forKey: MuscleFigure.key) ?? "auto")
        let name: String = "ganzkoerper_\(sex)_\(light ? "hell" : "dunkel")"
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "HomeDreh/tour") else { return TourFilm() }
        let cut: (large: [UIImage], small: [UIImage]) = await Task.detached(priority: .userInitiated) {
            guard let sheet = UIImage(contentsOfFile: url.path)?.preparingForDisplay() else { return ([], []) }
            return (cells(sheet, tall: sheet.size.height / 5), cells(sheet, tall: 170))
        }.value
        return TourFilm(large: cut.large.map { Image(uiImage: $0) }, small: cut.small.map { Image(uiImage: $0) })
    }

    // Den Bogen je Größe einmal in Standardfarben zeichnen und dann schneiden: 40 einzelne Bilder zu zeichnen dauerte 1,7 Sekunden
    private static func cells(_ sheet: UIImage, tall: CGFloat) -> [UIImage] {
        let h: CGFloat = tall.rounded()
        let w: CGFloat = (sheet.size.width / 8 * h * 5 / sheet.size.height).rounded()
        let whole = CGSize(width: w * 8, height: h * 5)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let drawn: UIImage = UIGraphicsImageRenderer(size: whole, format: format).image { _ in sheet.draw(in: CGRect(origin: .zero, size: whole)) }
        guard let cg = drawn.cgImage else { return [] }
        return (0..<40).compactMap { i in
            let cell = CGRect(x: CGFloat(i % 8) * w, y: CGFloat(i / 8) * h, width: w, height: h)
            return cg.cropping(to: cell).map { UIImage(cgImage: $0) }
        }
    }
}

// MARK: - Zeichnen

// Alles in einem Feld von 390 Breite gerechnet, die Höhe ergibt sich aus der Ansicht (mindestens 330)
struct TourScene {
    private let c: GraphicsContext
    private let h: CGFloat
    private let t: Double
    private let film: TourFilm

    private static let act = Glow.ink
    private static let stacks: [Int] = [3, 4, 4, 5, 6, 6, 8]     // Scheiben je Woche
    private static let taps: [Double] = [4.35, 5.55, 6.75]
    private static let thick: CGFloat = 17

    static func draw(_ context: GraphicsContext, _ size: CGSize, t: Double, film: TourFilm) {
        guard size.width > 10 else { return }
        var c = context
        let k: CGFloat = size.width / 390
        c.scaleBy(x: k, y: k)
        let s = TourScene(c: c, h: size.height / k, t: t, film: film)
        s.sentence()
        s.sharedCard()
        let lift = s.plates()
        s.figure(lift)
        s.form()
        s.setDone()
        s.curve()
        s.plan()
    }

    // Übergänge zwischen den Seiten
    private var toSet: Double { seg(3.2, 3.8) }
    private var b: CGFloat { CGFloat(Self.inOut(toSet)) }
    private var toTrend: CGFloat { CGFloat(Self.inOut(seg(7.6, 8.3))) }
    private var toPlan: CGFloat { CGFloat(Self.inOut(seg(10.8, 11.5))) }

    // 1: der Satz des Tages, Wort für Wort
    private func sentence() {
        guard toSet < 1 else { return }
        let p: CGFloat = CGFloat(Self.back(seg(0.15, 0.6), 0.8))
        var g = c
        g.opacity = Self.clamp(seg(0.15, 0.35) * (1 - Double(b) * 1.6))
        g.translateBy(x: 0, y: (1 - p) * 26 - b * 60)
        card(g, CGRect(x: 14, y: 14, width: 362, height: 112), 24)
        let lines: [(String, CGFloat, Bool, Int)] = [("Heute Ganzkörper.", 51, true, 0), ("Du bist gut erholt,", 79, false, 3), ("trainiere wie geplant.", 107, false, 7)]
        for (line, y, strong, first) in lines {
            var x: CGFloat = 32
            for (j, word) in line.split(separator: " ").enumerated() {
                let at: Double = 0.45 + Double(first + j) * 0.09
                let a: Double = seg(at, at + 0.25)
                let color: Color = strong ? Color.primary : Glow.sub
                x += text(g, String(word) + "\u{00A0}", x, y + CGFloat(1 - Self.out(a)) * 7, 22, color: color, alpha: a)
            }
        }
    }

    // Die Karte, die von Seite zu Seite wächst
    private func sharedCard() {
        let a: Double = seg(1.35, 1.55) * (1 - Double(toPlan))
        guard a > 0 else { return }
        var g = c
        g.opacity = a
        g.translateBy(x: 0, y: CGFloat(1 - Self.back(seg(1.35, 1.85), 0.9)) * 40)
        card(g, CGRect(x: 14, y: Self.mix(138, 14, b), width: 362, height: Self.mix(h - 152, h - 28, b)), 26)
    }

    // Scheiben: erst je Satz eine, dann je Woche ein Stapel, dann je Tag. Gibt zurück, wie hoch die Figur steht
    private func plates() -> CGFloat {
        var level: Double = 0, hop: Double = 0
        guard b > 0, t < 11.6 else { return 0 }
        var g = c
        g.clip(to: Path(roundedRect: CGRect(x: 14, y: 14, width: 362, height: h - 28), cornerRadius: 26, style: .continuous))
        let base: CGFloat = h - Self.mix(26, 100, b) + 4
        let row: CGFloat = (h - 28) / 5
        let fade: Double = (1 - seg(11.1, 11.5)) * Double(b)
        for i in 0..<7 {
            let count: Int = Self.stacks[i]
            let grow: Double = i == 0 ? 1 : seg(7.7 + Double(i) * 0.09, 8.3 + Double(i) * 0.09)
            let x: CGFloat = Self.mix(246, column(i), toTrend)
            let foot: CGFloat = Self.mix(base, h - 46, toTrend)
            let radius: CGFloat = Self.mix(82, 21, toTrend) * (1 - 0.35 * toPlan)
            let rowY: CGFloat = 14 + CGFloat(min(i, 4)) * row + row / 2 + 6
            for j in 0..<count {
                var side: CGFloat = 0
                var p: Double
                if i == 0 {
                    p = seg(Self.taps[j] + 0.08, Self.taps[j] + 0.34)
                    guard p > 0 else { continue }
                    let q: Double = Self.out(p)
                    side = CGFloat(1 - q) * (j % 2 == 1 ? -260 : 260)
                    if toTrend == 0 {
                        level = p >= 1 ? Double(j + 1) : max(level, Double(j) + q)
                        hop = p >= 1 ? hop : sin(Double.pi * p) * 18
                    }
                    p = 1
                } else {
                    p = Self.out(Self.clamp(grow * Double(count) - Double(j)))
                    guard p > 0 else { continue }
                }
                let y: CGFloat = foot - CGFloat(j) * Self.thick
                let at = CGPoint(x: Self.mix(x + side, 60, toPlan), y: Self.mix(y, rowY - CGFloat(j) * 2, toPlan))
                plate(g, at, radius, Self.thick * 0.93, warm: i == 6 && j == count - 1, alpha: p * fade)
            }
        }
        return CGFloat(level) * Self.thick + CGFloat(hop)
    }

    private func figure(_ lift: CGFloat) {
        let a: Double = seg(1.55, 1.85) * (1 - seg(7.6, 7.95))
        guard a > 0 else { return }
        let tall: CGFloat = Self.mix(min(248, h - 172), min(214, h - 176), b)
        let foot: CGFloat = h - Self.mix(26, 92, b) - lift + CGFloat(1 - Self.out(seg(1.5, 1.95))) * 30
        sprite(c, film.large, Int(t * 13.8), CGPoint(x: Self.mix(268, 248, b), y: foot), tall, alpha: a)
    }

    // 1: Tagesform und Dauer neben der Figur
    private func form() {
        let a: Double = Self.clamp(seg(1.7, 2) * (1 - toSet * 2))
        guard a > 0 else { return }
        text(c, "Ganzkörper", 32, h - 52, 21, alpha: a)
        text(c, "45\u{00A0}Minuten", 32, h - 30, 15, weight: .medium, color: Glow.sub, alpha: a)
        let mid = CGPoint(x: 82, y: 230)
        let q: Double = seg(2, 2.7)
        var g = c
        g.opacity = a
        for i in 0..<4 {
            let from: Double = 180 + Double(i) * 45 + 5
            var arc = Path()
            arc.addArc(center: mid, radius: 42, startAngle: .degrees(from), endAngle: .degrees(from + 35), clockwise: false)
            let on: Bool = i < 3 && q > Double(i) / 3
            g.stroke(arc, with: .color(on ? Self.act : FanTone.faint), style: StrokeStyle(lineWidth: 9, lineCap: .round))
        }
        text(c, "Bereit", mid.x, mid.y + 2, 17, align: 0.5, alpha: a)
    }

    // 2: „Satz fertig“ tippen, die Pause läuft von selbst
    private func setDone() {
        let a: Double = seg(3.6, 3.95) * (1 - seg(7.6, 7.9))
        guard a > 0 else { return }
        let n: Int = Self.taps.filter { t >= $0 }.count
        text(c, n >= 3 ? "Drei Sätze" : "Satz\u{00A0}\(n + 1) von 3", 32, 46, 16, weight: .medium, color: Glow.sub, alpha: a)
        let w: CGFloat = text(c, "42,5", 32, 92, 44, alpha: a)
        text(c, "kg", 38 + w, 92, 22, weight: .medium, color: Glow.sub, alpha: a)
        text(c, "Schulterdrücken", 32, 118, 16, weight: .medium, color: Glow.sub, alpha: a)

        let top: CGFloat = h - 78
        let since: Double = n > 0 ? t - Self.taps[n - 1] : 0
        let resting: Bool = n > 0 && n < 3 && since > 0.18 && since < 1.02
        let press: Double = Self.taps.map { bump($0 - 0.06, 0.24) }.max() ?? 0
        var g = c
        g.opacity = a
        g.translateBy(x: 195, y: top + 26 + CGFloat(1 - Self.out(a)) * 20)
        let z: CGFloat = 1 - 0.045 * CGFloat(press)
        g.scaleBy(x: z, y: z)
        let pill = CGRect(x: -165, y: -26, width: 330, height: 52)
        let shape = Path(roundedRect: pill, cornerRadius: 26, style: .continuous)
        if resting {
            let done: Double = Self.clamp((since - 0.3) / 0.65)
            let left: Int = Int((90 * (1 - done)).rounded())
            g.fill(shape, with: .color(FanTone.faint))
            var inside = g
            inside.clip(to: shape)
            inside.fill(Path(CGRect(x: -165, y: -26, width: 330 * CGFloat(done), height: 52)), with: .color(FanTone.pair(0xB9CCE2, 0x55708F)))
            text(g, "Pause \(left / 60):" + String(format: "%02d", left % 60), 0, 6, 17, align: 0.5)
        } else {
            g.fill(shape, with: .color(Self.act))
            text(g, n >= 3 ? "Geschafft" : "Satz\u{00A0}fertig", 0, 6, 17, color: Glow.onInk, align: 0.5)
        }
        for tap in Self.taps {
            let q: CGFloat = CGFloat(Self.out(seg(tap - 0.3, tap - 0.05)))
            let show: Double = seg(tap - 0.3, tap - 0.08) * (1 - seg(tap + 0.2, tap + 0.4))
            finger(CGPoint(x: Self.mix(300, 262, q), y: Self.mix(h + 10, top + 30, q)), bump(tap - 0.06, 0.24), show)
        }
    }

    // 3: Kurve über den Stapeln
    private func curve() {
        let a: Double = seg(8.3, 8.6) * (1 - seg(10.8, 11))
        guard a > 0 else { return }
        text(c, "+6\u{00A0}%", 32, 74, 44, alpha: a)
        text(c, "stärker als vor vier Wochen", 32, 102, 16, weight: .medium, color: Glow.sub, alpha: a)
        let points: [CGPoint] = Self.stacks.enumerated().map { i, n in CGPoint(x: column(i), y: h - 64 - CGFloat(n) * Self.thick) }
        let q: Double = Self.inOut(seg(8.9, 10)) * 6
        if q > 0 {
            var line = Path()
            line.move(to: points[0])
            var tip: CGPoint = points[0]
            for i in 0..<6 where q > Double(i) {
                let part: Double = min(1, q - Double(i))
                for step in 1...10 {
                    let u: Double = part * Double(step) / 10
                    tip = Self.between(points[i], points[i + 1], CGFloat(u))
                    line.addLine(to: tip)
                }
            }
            var g = c
            g.opacity = a
            g.stroke(line, with: .color(Self.act), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            let dot = Path(ellipseIn: CGRect(x: tip.x - 7, y: tip.y - 7, width: 14, height: 14))
            g.fill(dot, with: .color(HomeTile.card))
            g.stroke(dot, with: .color(Self.act), lineWidth: 4)
        }
        text(c, "40\u{00A0}kg", column(0), h - 20, 13, weight: .medium, color: Glow.sub, align: 0.5, alpha: a)
        text(c, "42,5\u{00A0}kg", column(6), h - 20, 13, align: 0.5, alpha: a * seg(9.6, 9.9))
    }

    // 4: Der Mittwoch wird zum Donnerstag
    private func plan() {
        guard toPlan > 0 else { return }
        let row: CGFloat = (h - 28) / 5
        let drag: CGFloat = CGFloat(Self.inOut(seg(12.3, 13.05)))
        let lift: Double = seg(12, 12.2) * (1 - seg(13.05, 13.3))
        for (i, day) in ["Mo", "Di", "Mi", "Do", "Fr"].enumerated() {
            let a: Double = seg(11 + Double(i) * 0.07, 11.3 + Double(i) * 0.07)
            text(c, day, 41, 14 + CGFloat(i) * row + row / 2 + 6, 17, color: Glow.sub, align: 0.5, alpha: a)
        }
        free(14 + row, row, seg(11.2, 11.5))
        free(14 + Self.mix(3, 2, CGFloat(Self.inOut(seg(12.6, 13)))) * row, row, seg(11.3, 11.6))
        training(0, 14, row, 0, 0)
        training(4, 14 + 4 * row, row, 0, 0)
        training(2, 14 + Self.mix(2, 3, drag) * row, row, lift, drag)
        let y: CGFloat = 14 + Self.mix(2.5, 3.5, drag) * row + CGFloat(1 - Self.out(seg(11.7, 12))) * 40
        finger(CGPoint(x: 240, y: y), lift, seg(11.7, 11.95) * (1 - seg(13.3, 13.5)))
    }

    private func free(_ y: CGFloat, _ row: CGFloat, _ a: Double) {
        guard a > 0 else { return }
        var g = c
        g.opacity = a
        let box = Path(roundedRect: CGRect(x: 70, y: y + 5, width: 306, height: row - 10), cornerRadius: HomeTile.inner, style: .continuous)
        g.stroke(box, with: .color(FanTone.pair(0xB4C4D7, 0x4A5A6E)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 6]))
        text(g, "frei", 94, y + row / 2 + 6, 16, weight: .medium, color: Glow.sub)
    }

    private func training(_ i: Int, _ y: CGFloat, _ row: CGFloat, _ lift: Double, _ drag: CGFloat) {
        let at: Double = 11 + Double(i) * 0.08
        let a: Double = seg(at, at + 0.3)
        guard a > 0 else { return }
        var g = c
        g.opacity = a
        g.translateBy(x: 223, y: y + row / 2 + CGFloat(1 - Self.back(seg(at, at + 0.5), 0.8)) * 18)
        g.rotate(by: .radians(-0.025 * lift))
        let z: CGFloat = 1 + 0.035 * CGFloat(lift)
        g.scaleBy(x: z, y: z)
        card(g, CGRect(x: -153, y: -row / 2 + 5, width: 306, height: row - 10), HomeTile.inner, lift: lift)
        text(g, "Ganzkörper", -128, 0, 18)
        text(g, "45\u{00A0}Minuten", -128, 20, 14, weight: .medium, color: Glow.sub)
        sprite(g, film.small, i * 9 + Int(drag * 20), CGPoint(x: 112, y: row / 2 - 8), row - 18, alpha: 1)
    }

    // MARK: Bausteine

    private func column(_ i: Int) -> CGFloat { 52 + CGFloat(i) * 48 }

    // `align`: 0 links, 0.5 Mitte. y ist die Grundlinie. Gibt die Breite zurück
    @discardableResult
    private func text(_ g: GraphicsContext, _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, weight: Font.Weight = .semibold,
                      color: Color = .primary, align: CGFloat = 0, alpha: Double = 1) -> CGFloat {
        let t: Text = Text(s).font(.system(size: size, weight: weight)).tracking(-size * 0.022).foregroundStyle(color)
        let r = g.resolve(t)
        let box: CGSize = r.measure(in: CGSize(width: 1000, height: 200))
        guard alpha > 0 else { return box.width }
        var one = g
        one.opacity = g.opacity * alpha
        one.draw(r, at: CGPoint(x: x - box.width * align, y: y - r.firstBaseline(in: box)), anchor: .topLeading)
        return box.width
    }

    private func card(_ g: GraphicsContext, _ r: CGRect, _ radius: CGFloat, lift: Double = 0) {
        var one = g
        one.addFilter(.shadow(color: Color(red: 0.12, green: 0.2, blue: 0.34).opacity(0.1 + 0.16 * lift), radius: 8 + 8 * CGFloat(lift), x: 0, y: 5 + 9 * CGFloat(lift)))
        one.fill(Path(roundedRect: r, cornerRadius: radius, style: .continuous), with: .color(HomeTile.card))
    }

    private func sprite(_ g: GraphicsContext, _ cells: [Image], _ frame: Int, _ foot: CGPoint, _ tall: CGFloat, alpha: Double) {
        guard !cells.isEmpty, tall > 0 else { return }
        var one = g
        one.opacity = g.opacity * alpha
        let r = one.resolve(cells[frame % cells.count])
        let w: CGFloat = tall * r.size.width / max(1, r.size.height)
        one.draw(r, in: CGRect(x: foot.x - w / 2, y: foot.y - tall, width: w, height: tall))
    }

    private func finger(_ at: CGPoint, _ press: Double, _ alpha: Double) {
        guard alpha > 0 else { return }
        var g = c
        g.opacity = alpha
        let r: CGFloat = 19 - 5 * CGFloat(press)
        let dot = Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2))
        g.fill(dot, with: .color(FanTone.pair(0x0C1420, 0xFFFFFF).opacity(0.28)))
        g.stroke(dot, with: .color(.white.opacity(0.9)), lineWidth: 2)
    }

    // Liegende Hantelscheibe. at = Mitte der Unterkante
    private func plate(_ g: GraphicsContext, _ at: CGPoint, _ rx: CGFloat, _ tall: CGFloat, warm: Bool, alpha: Double) {
        guard alpha > 0 else { return }
        let ry: CGFloat = rx * 0.2
        let hex: [UInt32] = warm ? [0xB9653A, 0xF0A77F, 0xFFD0B2, 0xDE8756, 0xF6B692] : [0x1F3650, 0x4C6F9A, 0x7FA3CD, 0x37567B, 0x5E83AE]
        let tone: [Color] = hex.map { FanTone.pair($0, $0) }
        var one = g
        one.opacity = g.opacity * alpha
        let up: CGFloat = at.y - tall
        var side = Path()
        side.move(to: CGPoint(x: at.x - rx, y: up))
        side.addLine(to: CGPoint(x: at.x - rx, y: at.y))
        let k: CGFloat = 0.5523
        side.addCurve(to: CGPoint(x: at.x, y: at.y + ry), control1: CGPoint(x: at.x - rx, y: at.y + ry * k), control2: CGPoint(x: at.x - rx * k, y: at.y + ry))
        side.addCurve(to: CGPoint(x: at.x + rx, y: at.y), control1: CGPoint(x: at.x + rx * k, y: at.y + ry), control2: CGPoint(x: at.x + rx, y: at.y + ry * k))
        side.addLine(to: CGPoint(x: at.x + rx, y: up))
        side.closeSubpath()
        let round: [Gradient.Stop] = [.init(color: tone[0], location: 0), .init(color: tone[1], location: 0.2), .init(color: tone[2], location: 0.34),
                                      .init(color: tone[1], location: 0.52), .init(color: tone[0], location: 1)]
        one.fill(side, with: .linearGradient(Gradient(stops: round), startPoint: CGPoint(x: at.x - rx, y: 0), endPoint: CGPoint(x: at.x + rx, y: 0)))
        func ring(_ f: CGFloat) -> Path { Path(ellipseIn: CGRect(x: at.x - rx * f, y: up - ry * f, width: rx * f * 2, height: ry * f * 2)) }
        let face = Gradient(colors: [tone[2], tone[4], tone[3]])
        one.fill(ring(1), with: .linearGradient(face, startPoint: CGPoint(x: at.x - rx, y: up - ry), endPoint: CGPoint(x: at.x + rx, y: up + ry)))
        one.stroke(ring(0.985), with: .color(.white.opacity(0.55)), lineWidth: 1)
        let groove: Color = Color(red: 0.05, green: 0.09, blue: 0.16).opacity(0.22)
        one.stroke(ring(0.78), with: .color(groove), lineWidth: max(1, rx * 0.02))
        one.stroke(ring(0.3), with: .color(groove), lineWidth: max(1, rx * 0.02))
        one.fill(ring(0.12), with: .color(tone[0]))
    }

    // MARK: Zeit und Kurven

    private func seg(_ a: Double, _ b: Double) -> Double { Self.clamp((t - a) / (b - a)) }
    private func bump(_ a: Double, _ d: Double) -> Double { sin(Double.pi * seg(a, a + d)) }
    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func mix(_ a: CGFloat, _ b: CGFloat, _ p: CGFloat) -> CGFloat { a + (b - a) * p }
    private static func out(_ p: Double) -> Double { 1 - pow(1 - clamp(p), 3) }
    private static func inOut(_ x: Double) -> Double {
        let p: Double = clamp(x)
        return p < 0.5 ? 4 * p * p * p : 1 - pow(2 - 2 * p, 3) / 2
    }
    private static func back(_ x: Double, _ s: Double) -> Double {
        let p: Double = clamp(x) - 1
        return 1 + (s + 1) * p * p * p + s * p * p
    }
    // Weiche Verbindung zweier Punkte, waagrecht an beiden Enden
    private static func between(_ a: CGPoint, _ b: CGPoint, _ u: CGFloat) -> CGPoint {
        let m: CGFloat = 1 - u, half: CGFloat = (a.x + b.x) / 2
        let k0: CGFloat = m * m * m, k1: CGFloat = 3 * m * m * u, k2: CGFloat = 3 * m * u * u, k3: CGFloat = u * u * u
        return CGPoint(x: (k0 * a.x) + (k1 * half) + (k2 * half) + (k3 * b.x), y: ((k0 + k1) * a.y) + ((k2 + k3) * b.y))
    }
}
