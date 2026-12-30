import Charts
import SwiftUI

// MARK: - Bausteine für alle Seiten im Stil von Home (Jonas 2026-12-25: „Du kannst alles bauen“)
// Jede Seite beginnt mit einem Satz: schwarz steht, was ist, grau, was es heißt. Bei Blättern ist der Satz die Frage.
// Darunter Kacheln: eine Sache je Kachel, Zahl zuerst, kleine Grafik unten. Farbe nur für den heutigen Wert.

// MARK: Satz

struct PageSay: View {
    let fact: String
    var meaning = ""
    var size: CGFloat = 28
    var soft: Color = Glow.sub      // auf der Seitenfarbe dunkler: PageTint.text
    var body: some View {
        let a: Text = Text(fact).foregroundStyle(Color.primary)
        let b: Text = Text(meaning.isEmpty ? "" : (fact.isEmpty ? "" : " ") + meaning).foregroundStyle(soft)
        (a + b)
            .scaledFont(size: size, weight: .semibold)
            .tracking(-0.4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .padding(.bottom, 8)
            .contentTransition(.opacity)
            .accessibilityAddTraits(.isHeader)
    }
}

// Kleiner Name der Seite über dem Satz
struct PageName: View {
    let title: String
    var sub = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.headline)
            if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(Glow.sub) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 6)
    }
}

// MARK: Zahl

struct ValueText: View {
    let value: String
    var unit = ""
    var size: CGFloat = 26
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).scaledFont(size: size, weight: .semibold).monospacedDigit().contentTransition(.numericText())
            if !unit.isEmpty { Text(unit).font(size > 30 ? .body : .footnote).foregroundStyle(Glow.sub) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

// MARK: Kachel

struct TileBack: ViewModifier {
    var inset: CGFloat = 16
    var selected = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous)
        content
            .padding(inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HomeTile.face, in: shape)
            .overlay { if selected { shape.strokeBorder(Glow.ink, lineWidth: 2) } }
            .contentShape(shape)
    }
}

// Zahl, Etikett, Grafik unten
struct ValueTile<Graphic: View>: View {
    let value: String
    var unit = ""
    let label: String
    @ViewBuilder let graphic: () -> Graphic
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ValueText(value: value, unit: unit)
            Text(label).font(.subheadline).foregroundStyle(Glow.sub)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 14)
            graphic()
        }
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }
}

extension ValueTile where Graphic == EmptyView {
    init(value: String, unit: String = "", label: String) {
        self.init(value: value, unit: unit, label: label) { EmptyView() }
    }
}

// Zwei Spalten, bei großer Schrift untereinander
struct TileGrid<Content: View>: View {
    var spacing: CGFloat = HomeTile.gap
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let n: Int = typeSize >= .xxxLarge ? 1 : 2
        TileColumns(count: n, spacing: spacing) { content() }
    }
}

// Gleich breite Spalten, Kacheln einer Reihe gleich hoch. Bewusst kein LazyVGrid: das kennt seine Höhe erst, wenn alles
// einmal zu sehen war. In einer Listenzeile ändert sich dann beim Scrollen die Zeilenhöhe und die Seite springt.
struct TileColumns: Layout {
    let count: Int
    let spacing: CGFloat

    private func column(_ width: CGFloat) -> CGFloat { max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count)) }

    private func rows(_ width: CGFloat, _ views: Subviews) -> [CGFloat] {
        let ask = ProposedViewSize(width: column(width), height: nil)
        var out: [CGFloat] = []
        for start in stride(from: 0, to: views.count, by: count) {
            let row = views[start..<min(start + count, views.count)]
            let heights: [CGFloat] = row.map { $0.sizeThatFits(ask).height }
            out.append(heights.max() ?? 0)
        }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 350, height: 0)).width
        let list = rows(width, subviews)
        let gaps: CGFloat = spacing * CGFloat(max(0, list.count - 1))
        return CGSize(width: width, height: list.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w: CGFloat = column(bounds.width)
        var y: CGFloat = bounds.minY
        for (r, h) in rows(bounds.width, subviews).enumerated() {
            for c in 0..<count where r * count + c < subviews.count {
                let x: CGFloat = bounds.minX + CGFloat(c) * (w + spacing)
                subviews[r * count + c].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w, height: h))
            }
            y += h + spacing
        }
    }
}

// Bild in der Schale, darunter Name und Zustand. Als Auswahl mit Rahmen.
struct PictureTile<Picture: View>: View {
    let title: String
    var sub = ""
    var height: CGFloat = 112
    var selected = false
    @ViewBuilder let picture: () -> Picture
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture()
                .frame(maxWidth: .infinity).frame(height: height)
                .background(HomeTile.tray)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(Glow.sub) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
        }
        .modifier(TileBack(inset: 6, selected: selected))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: Zeilen

// Karte mit Zeilen und feinen Trennlinien
struct RowCard<Items: RandomAccessCollection, ID: Hashable, Row: View>: View {
    let data: Items
    let id: KeyPath<Items.Element, ID>
    @ViewBuilder let row: (Items.Element) -> Row
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(data.enumerated()), id: \.offset) { i, e in
                row(e).overlay(alignment: .top) { if i > 0 { RowLine() } }
            }
        }
        .padding(.horizontal, 16)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
    }
}

extension RowCard where Items.Element: Identifiable, ID == Items.Element.ID {
    init(_ data: Items, @ViewBuilder row: @escaping (Items.Element) -> Row) {
        self.init(data: data, id: \.id, row: row)
    }
}

// Eine Zeile: Strichsymbol, Name und Zusatz, rechts frei
struct LineRow<Trailing: View>: View {
    let title: String
    var sub = ""
    var symbol = ""
    var chevron = false
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var size
    // Sehr große Schrift: Wert oder Knopf unter den Text, sonst bleibt für beide zu wenig Platz („Tau-schen“)
    private var stacked: Bool { size.isAccessibilitySize && Trailing.self != EmptyView.self }
    var body: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 0) {
                line(inner: false)
                trailing().padding(.leading, symbol.isEmpty ? 0 : 37).padding(.bottom, 13)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        } else { line(inner: true) }
    }

    private func line(inner: Bool) -> some View {
        HStack(spacing: 13) {
            if !symbol.isEmpty {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Glow.sub)
                    .frame(width: 24).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(Glow.sub) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if inner { trailing() }
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 13)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }
}

extension LineRow where Trailing == EmptyView {
    init(title: String, sub: String = "", symbol: String = "", chevron: Bool = false) {
        self.init(title: title, sub: sub, symbol: symbol, chevron: chevron) { EmptyView() }
    }
}

// MARK: Grafiken

// Waagrechter Balken, optional mit Zielbereich
struct MeterBar: View {
    let share: Double                       // 0…1
    var color: Color = Glow.ink
    var height: CGFloat = 6
    var zone: ClosedRange<Double>? = nil    // Ziel, 0…1
    var body: some View {
        GeometryReader { g in
            let w: CGFloat = g.size.width
            let s: CGFloat = CGFloat(min(1, max(0, share)))
            ZStack(alignment: .leading) {
                Capsule().fill(HomeTile.track)
                if let z = zone {
                    let a: CGFloat = CGFloat(min(1, max(0, z.lowerBound))), b: CGFloat = CGFloat(min(1, max(0, z.upperBound)))
                    Capsule().fill(color.opacity(0.38)).frame(width: max(height, (b - a) * w)).offset(x: a * w)
                }
                if s > 0 { Capsule().fill(color).frame(width: max(height, s * w)) }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// Skala aus feinen Strichen, optional mit Marke für den eigenen Normalwert
struct TickBar: View {
    let share: Double
    var color: Color = Glow.ink
    var count = 20
    var height: CGFloat = 20
    var body: some View {
        Canvas { c, size in
            let step: CGFloat = (size.width - 3) / CGFloat(count - 1)
            for i in 0..<count {
                let on: Bool = Double(i) + 0.5 < share * Double(count)
                let x: CGFloat = 1.5 + CGFloat(i) * step
                var line = Path()
                line.move(to: CGPoint(x: x, y: 1.5))
                line.addLine(to: CGPoint(x: x, y: size.height - 1.5))
                c.stroke(line, with: .color(on ? color : HomeTile.track), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// Eigener Normalbereich (graues Stück) und heutiger Wert (Punkt). Alles 0…1.
struct OwnRange: View {
    let pos: Double
    var lo = 0.32
    var hi = 0.68
    var color: Color = .primary
    var dot: CGFloat = 10
    var turn = 0                    // mehrere untereinander: der Reihe nach
    @State private var seen = false // erst wenn die Skala zu sehen ist, sonst läuft es weiter unten ungesehen ab
    @State private var out = false

    // Der Punkt startet in der Mitte des Normalbereichs und gleitet an seinen Platz: So sieht man, wie weit er davon weg ist
    var body: some View {
        let still: Bool = GlowMotion.calm
        GeometryReader { g in
            let w: CGFloat = g.size.width, h: CGFloat = g.size.height
            let at: Double = out || still ? pos : (lo + hi) / 2
            let p: CGFloat = CGFloat(min(1, max(0, at)))
            ZStack(alignment: .leading) {
                Capsule().fill(HomeTile.track).frame(height: 4)
                Capsule().fill(Color.secondary.opacity(0.55)).frame(width: CGFloat(hi - lo) * w, height: 4).offset(x: CGFloat(lo) * w)
                Circle().fill(color).frame(width: dot, height: dot)
                    .scaleEffect(seen || still ? 1 : 0.01)
                    .offset(x: p * (w - dot))
            }
            .frame(height: h)
        }
        .frame(height: max(12, dot))
        .animation(GlowMotion.card, value: pos)
        .modifier(FirstSeen { start() })
        .accessibilityHidden(true)
    }

    private func start() {
        guard !seen else { return }
        let wait: Double = 0.25 + Double(turn) * 0.09
        withAnimation(.easeOut(duration: 0.2).delay(wait)) { seen = true }
        withAnimation(.spring(duration: 0.75, bounce: 0.14).delay(wait + 0.25)) { out = true }
    }

    // Lage eines Werts auf der Skala, wenn der Normalbereich die Mitte füllt
    static func place(_ v: Double, _ band: ClosedRange<Double>) -> Double {
        let width: Double = max(0.0001, band.upperBound - band.lowerBound)
        let t: Double = (v - band.lowerBound) / width
        return min(1, max(0, 0.32 + t * 0.36))
    }
}

// Meldet, dass etwas in einer Seite zum ersten Mal zu sehen ist
struct FirstSeen: ViewModifier {
    let action: () -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            // Meldet iOS nichts, kommt es nach zwei Sekunden trotzdem: Der Wert darf nie fehlen
            content.onScrollVisibilityChange(threshold: 0.5) { v in if v { action() } }
                .task { try? await Task.sleep(nanoseconds: 2_000_000_000); action() }
        } else {
            content.onAppear(perform: action)
        }
    }
}

// Hebt den Wert: Balken nach rechts. Senkt ihn: Balken nach links. −1…1
struct EffectBar: View {
    let effect: Double
    var body: some View {
        GeometryReader { g in
            let half: CGFloat = g.size.width / 2
            let e: CGFloat = CGFloat(min(1, max(-1, effect)))
            let w: CGFloat = max(6, abs(e) * half)
            ZStack(alignment: .leading) {
                Rectangle().fill(HomeTile.track).frame(width: 1.5, height: 20).offset(x: half - 0.75)
                if e == 0 {
                    Circle().fill(Color.secondary.opacity(0.6)).frame(width: 7, height: 7).offset(x: half - 3.5)
                } else {
                    Capsule().fill(e > 0 ? Glow.ink : Color.secondary)
                        .frame(width: w, height: 6)
                        .offset(x: e > 0 ? half : half - w)
                }
            }
            .frame(height: g.size.height)
        }
        .frame(width: 88, height: 22)
        .accessibilityHidden(true)
    }
}

// Balken je Tag, der gewählte in Farbe
struct DayBars: View {
    struct Bar: Identifiable { let id: String; let label: String; let value: Double? }
    let bars: [Bar]
    var on: String? = nil
    var color: Color = Glow.ink
    var height: CGFloat = 40
    var top: Double? = nil
    var body: some View {
        let peak: Double = max(0.0001, top ?? (bars.compactMap(\.value).max() ?? 1))
        HStack(alignment: .bottom, spacing: bars.count > 5 ? 5 : 10) {
            ForEach(bars) { b in
                let share: CGFloat = CGFloat(min(1, max(0, (b.value ?? 0) / peak)))
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(b.id == on && b.value != nil ? color : HomeTile.track)
                        .frame(height: 3 + (height - 3) * share)
                    if !b.label.isEmpty {
                        Text(b.label).font(.caption2.weight(b.id == on ? .bold : .regular)).foregroundStyle(b.id == on ? Color.primary : Glow.sub).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    // Die 7 Tage bis `day` mit Anfangsbuchstaben
    static func week(_ day: String, _ by: [String: Double]) -> [Bar] {
        (0..<7).map { i in
            let d: String = CoachMath.addDays(day, i - 6)
            return Bar(id: d, label: String(ScoreDetail.weekday(d).prefix(1)), value: by[d])
        }
    }
}

// Beschriftung unter einer Grafik, gleichmäßig verteilt
struct AxisLabels: View {
    let labels: [String]
    init(_ labels: String...) { self.labels = labels }
    init(list: [String]) { labels = list }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(labels.enumerated()), id: \.offset) { i, l in
                if i > 0 { Spacer(minLength: 2) }
                Text(l).font(.footnote).foregroundStyle(Glow.sub).fixedSize()
            }
        }
        .padding(.top, 6)
        .accessibilityHidden(true)
    }
}

// MARK: Knöpfe

// Zweiter, leiser Weg unter dem Hauptknopf
struct PlainLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(Glow.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .fixedSize(horizontal: false, vertical: true)   // nach frame, sonst wird der Knopf gestaucht; umbrechen statt „…“ bei großer Schrift
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// Schließen oben links in jedem Blatt
// Ein Blatt auf einmal: Dieselbe Seite steht allein in ihrem Blatt oder wird in einem schon offenen Blatt weitergeschoben
// (`pushed`). Dann bringt sie keinen eigenen Stapel und kein X mit, „Zurück“ oben links kommt vom System.
struct PageStack<Content: View>: View {
    let pushed: Bool
    @ViewBuilder let content: () -> Content
    var body: some View {
        if pushed { content() } else { NavigationStack { content() } }
    }
}

struct SheetClose: ToolbarContent {
    let action: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(action: action) { Image(systemName: "xmark") }.accessibilityLabel("Schließen")
        }
    }
}

// MARK: Kurven und Auswahl

// Ruhige kleine Kurve mit Punkt am heutigen Wert. Zeichnet erst ab 2 Werten.
struct MiniLine: View {
    let values: [Double]
    var color: Color = Glow.ink
    var body: some View {
        GeometryReader { g in
            let pts: [CGPoint] = Self.place(values, in: g.size)
            if let end = pts.last, pts.count >= 2 {
                Self.path(pts).stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                Circle().fill(color).frame(width: 8, height: 8).position(end)
            }
        }
        .accessibilityHidden(true)
    }

    private static func place(_ v: [Double], in size: CGSize) -> [CGPoint] {
        guard v.count >= 2, let lo = v.min(), let hi = v.max() else { return [] }
        let span: Double = hi - lo
        let w: CGFloat = max(1, size.width - 10), h: CGFloat = max(1, size.height - 10)
        return v.enumerated().map { i, x in
            let share: Double = span > 0.0001 ? (x - lo) / span : 0.5
            return CGPoint(x: 1 + w * CGFloat(i) / CGFloat(v.count - 1) + (i == v.count - 1 ? 3 : 0), y: 5 + h * CGFloat(1 - share))
        }
    }

    private static func path(_ p: [CGPoint]) -> Path {
        var out = Path()
        out.move(to: p[0])
        for i in 1..<p.count {
            let a = p[i - 1], b = p[i], mid: CGFloat = (a.x + b.x) / 2
            out.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
        }
        return out
    }
}

// Zeitraum, überall gleich benannt
struct SpanPicker: View {
    @Binding var days: Int
    var spans: [(Int, String)] = TrendsSpan.all
    var body: some View {
        Picker("Zeitraum", selection: $days) {
            ForEach(spans, id: \.0) { Text($0.1).tag($0.0) }
        }
        .modifier(SegmentStyle())
        .sensoryFeedback(.selection, trigger: days)
        .padding(.vertical, 2)
    }
}

// Kurzer Hinweis mit Überschrift, z. B. „Vorschlag“
struct NoteTile: View {
    let title: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.body.weight(.semibold))
            Text(LocalizedStringKey(text)).font(.subheadline).foregroundStyle(Glow.sub)
        }
        .fixedSize(horizontal: false, vertical: true)
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }
}

// Seite ohne Titel in der Leiste: iOS legt dort keinen Grund unter Zurück und Schließen, der Inhalt lief darunter durch.
// Die Leiste bekommt die Seitenfarbe, oben fällt sie dadurch nicht auf.
extension View {
    func calmBar() -> some View {
        inlineBar().toolbarBackground(Glow.bg, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
    }

    // Kleiner Titel in der Leiste. Blätter erben WholeWords nicht von NativeRootView, deshalb steht es auch hier
    func inlineBar() -> some View {
        navigationBarTitleDisplayMode(.inline).modifier(WholeWords())
    }
}

// Deutsche Silbentrennung aus: iOS trennte „Muskel-kater“ und „Start-wert“, statt eine neue Zeile zu beginnen.
// Ganz große Schrift behält sie, dort passt ein langes Wort sonst in keine Zeile. Gilt ab NativeRootView für die Tabs, in Blättern über inlineBar() und calmBar().
struct WholeWords: ViewModifier {
    @Environment(\.dynamicTypeSize) private var size
    func body(content: Content) -> some View {
        content.typesettingLanguage(.explicit(Locale.Language(identifier: "tr")), isEnabled: !size.isAccessibilitySize)
            // Erst zurücksetzen (gilt außen zuerst): Ein Blatt übernimmt denselben Wert wie die Seite darunter sonst nicht
            .typesettingLanguage(.automatic)
    }
}

// „Abbrechen“ in Rückfragen: iOS 26 blendet Knöpfe mit der Rolle .cancel in confirmationDialog aus (KI-Tester 2026-12-28)
struct DialogCancel: View {
    var title = "Abbrechen"
    var action: () -> Void = {}
    var body: some View {
        if #available(iOS 26, *) { Button(title, action: action) } else { Button(title, role: .cancel, action: action) }
    }
}

// Leiser Fließtext unter Kacheln
struct SmallPrint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Glow.sub)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
    }
}

// Zahlen in Sätzen: bis zwölf als Wort
enum CountWord {
    private static let words = ["kein", "ein", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf"]
    static func of(_ n: Int, start: Bool = false) -> String {
        guard n >= 2, n < words.count else { return "\(n)" }
        return start ? words[n].prefix(1).uppercased() + words[n].dropFirst() : words[n]
    }
}

// Gewicht: gemessener Weg, dazu grau die Aussicht bis zum Ziel bei gleichem Tempo
struct WeightCurve: View {
    let all: [(Date, Double)]
    let goal: Double?
    var from: Date = .distantPast
    var height: CGFloat = 130
    var scale = false        // Werte am Rand, auf der großen Kurve der Detailseite
    var look: CurveLook? = nil   // bedienbar: Finger zeigt Tage, Fahne spielt ein Zieldatum durch (WeightOutlook)

    // Wann das Ziel bei gleichem Tempo erreicht ist, höchstens anderthalb Jahre voraus
    static func arrival(_ all: [(Date, Double)], goal: Double?) -> Date? {
        guard let g = goal, let now = all.last, let pace = WeightPace.perWeek(all) else { return nil }
        let left: Double = g - now.1
        guard abs(left) >= 0.1, abs(pace) >= 0.05, (left < 0) == (pace < 0) else { return nil }
        let weeks: Double = left / pace
        return weeks <= 78 ? now.0.addingTimeInterval(weeks * 7 * 86400) : nil
    }

    var body: some View {
        let inside = all.filter { $0.0 >= from }
        let pts = inside.count >= 2 ? inside : Array(all.suffix(8))
        if let first = pts.first, let last = pts.last, pts.count >= 2 {
            let end: Date? = look == nil ? Self.arrival(all, goal: goal) : look?.end
            let until: Date? = look?.until ?? end
            let values: [Double] = pts.map(\.1) + (goal.map { [$0] } ?? [])
            let lo: Double = values.min() ?? 0, hi: Double = values.max() ?? 1
            let pad: Double = max(0.4, (hi - lo) * 0.08)
            VStack(spacing: 0) {
                Chart {
                    if let g = goal {
                        RuleMark(y: .value("Ziel", g))
                            .foregroundStyle(Glow.sub.opacity(0.55))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    }
                    if let e = end, let g = goal {
                        ForEach([last, (e, g)], id: \.0) { p in
                            LineMark(x: .value("Tag", p.0), y: .value("kg", p.1), series: .value("Linie", "Aussicht"))
                                .foregroundStyle(look == nil ? HomeTile.track : Glow.ink.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: look == nil ? 2.4 : 4, lineCap: .round, dash: look == nil ? [] : [0.1, 8]))
                        }
                    }
                    // Große Kurve: immer alle Messungen, der Zeitraum ist nur der Ausschnitt (zoomPlot)
                    ForEach(look == nil ? pts : all, id: \.0) { p in
                        LineMark(x: .value("Tag", p.0), y: .value("kg", p.1), series: .value("Linie", "Gemessen"))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Glow.ink)
                            .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    }
                    PointMark(x: .value("Tag", last.0), y: .value("kg", last.1)).foregroundStyle(Glow.ink).symbolSize(60)
                }
                .chartXAxis(.hidden).chartLegend(.hidden)
                .chartYAxis {
                    if scale {
                        AxisMarks(position: .trailing, values: hi - lo < 0.5 ? [hi] : [lo, (lo + hi) / 2, hi]) { v in
                            AxisGridLine().foregroundStyle(HomeTile.track)
                            AxisValueLabel { if let n = v.as(Double.self) { Text(ProfileEditor.fmt(n)).font(.caption).foregroundStyle(Glow.sub) } }
                        }
                    }
                }
                .chartYScale(domain: (lo - pad)...(hi + pad))
                .chartXScale(domain: first.0...(until ?? last.0.addingTimeInterval(86400)))
                .zoomPlot()
                .modifier(CurveEnd(at: look?.mark?.0, value: look?.mark?.1, ring: look?.ahead == true))
                .modifier(CurveTouch(look: look, goal: goal))
                .animation(look == nil ? nil : GlowMotion.zoom, value: GlowrepShared.day(from))   // Tag, nicht Zeitpunkt: `from` ändert sich bei jedem Zeichnen
                .frame(height: height)
                marks(first.0, last.0, until)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Gewicht von \(ProfileEditor.fmt(first.1)) auf \(ProfileEditor.fmt(last.1)) Kilogramm")
        } else {
            Text(all.isEmpty ? "Trag dein Gewicht ein oder verbinde eine Waage mit Apple Health." : "Ab der zweiten Messung siehst du hier deine Kurve.")
                .font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
        }
    }

    // Beschriftung genau unter dem Punkt der letzten Messung. Liegt er nah am Rand, fällt der Monat daneben weg.
    @ViewBuilder private func marks(_ first: Date, _ last: Date, _ end: Date?) -> some View {
        let now: String = Calendar.current.isDateInToday(last) ? "Heute" : TrendFmt.date(GlowrepShared.day(last), "d. MMM")
        if let e = end {
            let at: Double = last.timeIntervalSince(first) / max(1, e.timeIntervalSince(first))
            SpotRow(at: at) {
                if at >= 0.32 { Text(Self.month(first)) }
                Text(now).layoutValue(key: SpotRow.Spot.self, value: true)
                if at <= 0.68 { Text(Self.month(e)) }
            }
            .font(.footnote).foregroundStyle(Glow.sub).lineLimit(1)
            .padding(.top, 6)
            .accessibilityHidden(true)
        } else {
            AxisLabels(Self.month(first), now)
        }
    }

    static func month(_ d: Date) -> String { TrendFmt.date(GlowrepShared.day(d), "MMMM") }
}

// Eine Zeile Beschriftung: erster Text links, letzter rechts, der markierte mittig unter `at` (0 bis 1)
struct SpotRow: Layout {
    struct Spot: LayoutValueKey { static let defaultValue = false }
    let at: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes: [CGSize] = subviews.map { $0.sizeThatFits(.unspecified) }
        let need: CGFloat = sizes.map(\.width).reduce(0, +)
        return CGSize(width: proposal.width ?? need, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let spot = subviews.firstIndex(where: { $0[Spot.self] }) else { return }
        let widths: [CGFloat] = subviews.map { $0.sizeThatFits(.unspecified).width }
        var lo: CGFloat = 0, hi: CGFloat = bounds.width
        for i in subviews.indices where i != spot {
            let x: CGFloat = i < spot ? 0 : bounds.width - widths[i]
            if i < spot { lo = widths[i] + 8 } else { hi = x - 8 }
            subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: .unspecified)
        }
        let want: CGFloat = bounds.width * CGFloat(at) - widths[spot] / 2
        let x: CGFloat = max(lo, min(hi - widths[spot], want))
        subviews[spot].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: .unspecified)
    }
}

// Zweiter Knopf in voller Breite, wenn es keinen dringenden Hauptweg gibt
struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Glow.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .fixedSize(horizontal: false, vertical: true)   // nach frame, sonst wird der Knopf gestaucht; umbrechen statt „…“ bei großer Schrift
            .background(HomeTile.button, in: RoundedRectangle(cornerRadius: 27, style: .continuous))   // einzeilig eine Kapsel, mehrzeilig bleibt der Text in der Form
            .contentShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
            .modifier(GlowPress(on: configuration.isPressed))
    }
}

// Ein Strich je Satz, gruppiert nach Übung. Bricht um, wenn es viele sind.
struct SetTicks: View {
    let groups: [(done: Int, total: Int)]
    var height: CGFloat = 18
    var body: some View {
        Canvas { c, size in
            let ticks: Int = groups.reduce(0) { $0 + $1.total }
            guard ticks > 0 else { return }
            let gaps: CGFloat = CGFloat(max(0, groups.count - 1))
            let unit: CGFloat = min(5, size.width / (CGFloat(ticks) * 1.8 + gaps * 1.6))
            var x: CGFloat = 0
            for g in groups {
                for k in 0..<g.total {
                    let r = CGRect(x: x, y: 0, width: unit, height: size.height)
                    c.fill(Path(roundedRect: r, cornerRadius: unit / 2), with: .color(k < g.done ? Glow.ink : HomeTile.track))
                    x += unit * 1.8
                }
                x += unit * 1.6
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// Vorschaubild einer Übung aus der 3D-Figur, einmal geladen
struct ExercisePicture: View {
    let ex: String
    var size: CGFloat = 54
    @EnvironmentObject private var engine: GlowrepEngine
    @State private var image: UIImage?
    @MainActor private static var cache: [String: UIImage] = [:]

    var body: some View {
        ExerciseThumb(image: image, size: size)
            .task(id: "\(ex)|\(engine.dark)|\(engine.ready)") {
                let key: String = "\(engine.dark)|\(ex)"
                if let c = Self.cache[key] { image = c; return }
                guard !ex.isEmpty, engine.ready else { return }
                for _ in 0..<6 {
                    if let img = await TodayAlt.thumbs(engine, [ex])[ex] { Self.cache[key] = img; image = img; return }
                    try? await Task.sleep(nanoseconds: 700_000_000)   // das 3D-Modul lädt noch
                    if Task.isCancelled { return }
                }
            }
    }
}

// Auswahl rechts in einer Zeile: Haken im gefüllten Kreis oder leerer Kreis
struct PickMark: View {
    let on: Bool
    var body: some View {
        IconSwap(on) { on in
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(on ? Glow.ink : Color(uiColor: .tertiaryLabel))
        }
        .accessibilityHidden(true)
    }
}

// Kapsel zum Antippen, gewählt in Schieferblau
struct ChoicePill: View {
    let title: String
    var on = false
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(on ? .semibold : .regular))
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: !size.isAccessibilitySize, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, size.isAccessibilitySize ? 8 : 0).frame(minHeight: 44)
                .background(on ? Glow.ink : HomeTile.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// Graues Strichsymbol vor Zeilen in Einstellungen und Listen
// Strichstärke wie die Schrift daneben: halbfett, bei normaler Schrift `.regular` mitgeben
struct LineSymbol: View {
    let name: String
    var weight: Font.Weight = .semibold
    var body: some View {
        Image(systemName: name).font(.system(size: 18, weight: weight)).foregroundStyle(Glow.sub).frame(width: 28).accessibilityHidden(true)
    }
}

// Löschen und Entfernen: gleiche Form wie der Zweitknopf, rote Schrift
struct DangerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(.red).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Color.red.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// Zwei Knopf-Stile in einem Ausdruck
struct AnyButtonStyle: ButtonStyle {
    private let make: @MainActor (Configuration) -> AnyView
    init<S: ButtonStyle>(_ s: S) { make = { AnyView(s.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
