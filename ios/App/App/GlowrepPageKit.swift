import SwiftUI

// MARK: - Bausteine für alle Seiten im Stil von Home (Jonas 2026-12-25: „Du kannst alles bauen“)
// Jede Seite beginnt mit einem Satz: schwarz steht, was ist, grau, was es heißt. Bei Blättern ist der Satz die Frage.
// Darunter Kacheln: eine Sache je Kachel, Zahl zuerst, kleine Grafik unten. Farbe nur für den heutigen Wert.

// MARK: Satz

struct PageSay: View {
    let fact: String
    var meaning = ""
    var body: some View {
        let a: Text = Text(fact).foregroundStyle(Color.primary)
        let b: Text = Text(meaning.isEmpty ? "" : " " + meaning).foregroundStyle(Color.secondary)
        (a + b)
            .scaledFont(size: 28, weight: .semibold)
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
            if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.secondary) }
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
            if !unit.isEmpty { Text(unit).font(size > 30 ? .body : .footnote).foregroundStyle(.secondary) }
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
            .background(HomeTile.card, in: shape)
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
            Text(label).font(.subheadline).foregroundStyle(.secondary)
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
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: n), spacing: spacing) { content() }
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
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius - 6, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                if !sub.isEmpty { Text(sub).font(.subheadline).foregroundStyle(.secondary) }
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
                row(e).overlay(alignment: .top) { if i > 0 { Divider() } }
            }
        }
        .padding(.horizontal, 16)
        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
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
    var body: some View {
        HStack(spacing: 13) {
            if !symbol.isEmpty {
                Image(systemName: symbol).font(.system(size: 18, weight: .regular)).foregroundStyle(.secondary)
                    .frame(width: 24).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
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
    var body: some View {
        GeometryReader { g in
            let w: CGFloat = g.size.width, h: CGFloat = g.size.height
            let p: CGFloat = CGFloat(min(1, max(0, pos)))
            ZStack(alignment: .leading) {
                Capsule().fill(HomeTile.track).frame(height: 4)
                Capsule().fill(Color.secondary.opacity(0.55)).frame(width: CGFloat(hi - lo) * w, height: 4).offset(x: CGFloat(lo) * w)
                Circle().fill(color).frame(width: dot, height: dot).offset(x: p * (w - dot))
            }
            .frame(height: h)
        }
        .frame(height: max(12, dot))
        .accessibilityHidden(true)
    }

    // Lage eines Werts auf der Skala, wenn der Normalbereich die Mitte füllt
    static func place(_ v: Double, _ band: ClosedRange<Double>) -> Double {
        let width: Double = max(0.0001, band.upperBound - band.lowerBound)
        let t: Double = (v - band.lowerBound) / width
        return min(1, max(0, 0.32 + t * 0.36))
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
                        Text(b.label).font(.caption2.weight(b.id == on ? .bold : .regular)).foregroundStyle(b.id == on ? Color.primary : Color.secondary).fixedSize()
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
                Text(l).font(.footnote).foregroundStyle(.secondary).fixedSize()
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
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// Schließen oben links in jedem Blatt
struct SheetClose: ToolbarContent {
    let action: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(action: action) { Image(systemName: "xmark") }.accessibilityLabel("Schließen")
        }
    }
}
