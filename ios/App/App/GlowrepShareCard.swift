import LinkPresentation
import SwiftUI
import UIKit

// Teilen-Bilder (Jonas 2026-12-28, Entwurf A „Fächer“): nach dem Training und für den Wochenrückblick, 1080 mal 1350 Pixel, immer hell.
// Kein Puls, keine Kalorien, kein Gewicht, kein Schlaf und kein Fitnessalter. Sport kommt aus Apple Health und ist nur dabei, wenn man ihn einschaltet.
// ImageRenderer zeichnet nur fertige Ansichten: kein Material (Glas), keine UIKit-Ansicht (FanSprite), nichts, was erst mit `task` oder `onAppear` kommt.

struct ShareTile: Identifiable {
    let id: Int
    let look: FanLook
    let view: AnyView
}

struct ShareCard: View {
    static let size = CGSize(width: 360, height: 450)
    let title: String
    let sub: String
    let tiles: [ShareTile]           // höchstens sechs
    let tileHeight: CGFloat
    let front: AnyView
    let frontSize: CGSize

    // Ohne Loch: oben die größere Hälfte, unten der Rest, je Reihe gleichmäßig verteilt und umso breiter, je weniger es sind
    private var rows: (top: [ShareTile], bottom: [ShareTile]) {
        let all: [ShareTile] = Array(tiles.prefix(6))
        let n: Int = (all.count + 1) / 2
        return (Array(all.prefix(n)), Array(all.dropFirst(n)))
    }

    static func width(_ n: Int) -> CGFloat { n >= 3 ? 104 : n == 2 ? 146 : 190 }
    static func width(of i: Int, count: Int) -> CGFloat {
        let n: Int = (min(6, count) + 1) / 2
        return width(i < n ? n : min(6, count) - n)
    }

    var body: some View {
        let r = rows
        let mid: CGFloat = r.bottom.isEmpty ? 288 : 244          // ohne untere Reihe rückt alles in die Mitte
        let away: CGFloat = frontSize.height / 2 + tileHeight / 2 - 4
        ZStack {
            FanGround()
            VStack(spacing: 3) {
                Text(title).font(.system(size: 28, weight: .semibold)).tracking(-0.7).foregroundStyle(Color.primary)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(sub).font(.system(size: 15, weight: .medium)).foregroundStyle(Glow.sub)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 320)
            .position(x: 180, y: 54)
            row(r.top, y: mid - away, tilts: [-5, 1.5, 5])
            row(r.bottom, y: mid + away + 5, tilts: [-4, 1.5, 4.5])
            front
                .modifier(FanPlate(look: .white, width: frontSize.width, height: frontSize.height))
                .rotationEffect(.degrees(-0.7))
                .position(x: 180, y: mid)
            ShareBrand().position(x: 180, y: 424)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .dynamicTypeSize(.large)
        .environment(\.colorScheme, .light)
    }

    private func row(_ list: [ShareTile], y: CGFloat, tilts: [Double]) -> some View {
        let n: Int = list.count
        let w: CGFloat = Self.width(n)
        let step: CGFloat = n >= 3 ? 112 : 160
        let first: CGFloat = 180 - step * CGFloat(n - 1) / 2
        return ForEach(Array(list.enumerated()), id: \.element.id) { i, t in
            let tilt: Double = n == 1 ? 1.5 : n == 2 ? (i == 0 ? tilts[0] * 0.6 : tilts[2] * 0.6) : tilts[i]
            t.view
                .modifier(FanPlate(look: t.look, width: w, height: tileHeight))
                .rotationEffect(.degrees(tilt))
                .position(x: first + step * CGFloat(i), y: y + (n >= 3 && i == 1 ? -3 : 0))
        }
    }
}

// Zeichen und Name: Herzschlag, Funke, „celado“
private struct ShareBrand: View {
    var body: some View {
        HStack(spacing: 2) {
            ZStack(alignment: .leading) {
                ShareBeat().stroke(Color.black.opacity(0.92), style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)).frame(width: 14, height: 9.2)
                ShareSpark().fill(Color(red: 0.18, green: 0.36, blue: 1)).frame(width: 6.8, height: 6.8).offset(x: 15.4)
            }
            .frame(width: 22.5, alignment: .leading)
            Text("celado").font(.system(size: 16.5, weight: .semibold)).tracking(-0.6).foregroundStyle(Color.black.opacity(0.92)).fixedSize()
        }
    }
}

private struct ShareBeat: Shape {
    func path(in r: CGRect) -> Path {
        let p: [(CGFloat, CGFloat)] = [(0, 0.5), (0.395, 0.5), (0.535, 0), (0.744, 1), (0.884, 0.5), (1, 0.5)]
        var line = Path()
        for (i, q) in p.enumerated() {
            let at = CGPoint(x: r.minX + r.width * q.0, y: r.minY + r.height * q.1)
            if i == 0 { line.move(to: at) } else { line.addLine(to: at) }
        }
        return line
    }
}

private struct ShareSpark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), k: CGFloat = r.width * 0.09
        var s = Path()
        s.move(to: CGPoint(x: r.midX, y: r.minY))
        s.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: c.x + k, y: c.y - k))
        s.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: c.x + k, y: c.y + k))
        s.addQuadCurve(to: CGPoint(x: r.minX, y: r.midY), control: CGPoint(x: c.x - k, y: c.y + k))
        s.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: c.x - k, y: c.y - k))
        return s
    }
}

// Zahl oben, Bild unten rechts. `picture` ist ein Bild aus dem Katalog
private struct ShareValue: View {
    let value: String
    let lines: [String]
    var picture = ""
    var deep = false
    let width: CGFloat
    let height: CGFloat
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if !picture.isEmpty {
                Image(picture).resizable().scaledToFit()
                    .frame(width: width * (width < 120 ? 0.5 : 0.62), height: height * (width < 120 ? 0.4 : 0.46))   // schmal: sonst liegt das Wort auf dem Bild
                    .environment(\.colorScheme, deep ? .dark : .light)
                    .padding(.trailing, 7).padding(.bottom, 7)
            }
            FanText(value: value, lines: lines, size: FanWord.size(value, 21, .semibold, in: width - 24), room: width - 24)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: width, height: height)
    }
}

// MARK: - Nach dem Training

enum ShareTraining {
    // `pics`: Übungsbilder als Daten-URL, hell gezeichnet von glowSharePics() in index.html
    @MainActor static func image(_ node: UINode, pics: [String: String]) -> UIImage? {
        ShareShot.render(card(node, pics: pics))
    }

    @MainActor static func card(_ node: UINode, pics: [String: String]) -> ShareCard {
        let height: CGFloat = 112
        let exs: [UINode] = node.list("exs")
        let rec: UINode? = node.list("recs").first
        let sets: Int = Int(node.num("sets") ?? 0)
        let reps: Int = Int(node.num("reps") ?? 0)
        let shown: [UINode] = Array(exs.prefix(rec == nil ? 6 : 5))
        // Bei ein, zwei Übungen füllen die Wiederholungen den Platz
        let base: Int = shown.count + (rec == nil ? 0 : 1)
        let withReps: Bool = base < 4 && reps > 0 && (node.num("vol") ?? 0) > 0
        let withSets: Bool = base + (withReps ? 1 : 0) < 2
        let count: Int = base + (withReps ? 1 : 0) + (withSets ? 1 : 0)
        func w(_ i: Int) -> CGFloat { ShareCard.width(of: i, count: count) }

        var tiles: [ShareTile] = []
        for (i, e) in shown.enumerated() {
            let pic: UIImage? = pics[e.str("ex") ?? ""].flatMap { GlowrepEngine.image(fromDataURL: $0) }
            tiles.append(ShareTile(id: i, look: .white, view: AnyView(exercise(e, pic, width: w(i), height: height))))
        }
        if withReps {
            let v = ShareValue(value: "\(reps)", lines: [reps == 1 ? "Wiederholung" : "Wiederholungen"], picture: "geraet_kurzhanteln", width: w(tiles.count), height: height)
            tiles.append(ShareTile(id: 20, look: .blue, view: AnyView(v)))
        }
        if withSets {
            let v = ShareValue(value: "\(sets)", lines: [sets == 1 ? "Satz" : "Sätze"], picture: "geraet_kurzhanteln", width: w(tiles.count), height: height)
            tiles.append(ShareTile(id: 21, look: .blue, view: AnyView(v)))
        }
        if let r = rec {
            let up: String = exs.first { $0.str("ex") == r.str("ex") }?.str("up") ?? ""
            let v: String = (up.isEmpty ? r.str("v") ?? "" : up).replacingOccurrences(of: " ", with: "\u{00A0}")
            let view = ShareValue(value: v, lines: [SummaryFan.short(r.str("n") ?? ""), "Bestleistung"], width: w(tiles.count), height: height)
            tiles.append(ShareTile(id: 22, look: .warm, view: AnyView(view)))
        }

        let day: String = node.str("day") ?? "Training"
        let name: String = day.count > 30 ? "Training" : day
        let time: String = HomeDuration.text(SummaryHero.minutes(node))
        let sub: String = "\(sets)\u{00A0}\(sets == 1 ? "Satz" : "Sätze"), \(time)"
        return ShareCard(title: name + " geschafft.", sub: sub, tiles: tiles, tileHeight: height,
                         front: AnyView(front(node, day: day, sets: sets, reps: reps)), frontSize: CGSize(width: 212, height: 80))
    }

    @MainActor private static func exercise(_ e: UINode, _ pic: UIImage?, width: CGFloat, height: CGFloat) -> some View {
        let name: String = SummaryFan.short(e.str("n") ?? "")
        let load: String = SummaryFan.load(e)
        let size: CGFloat = name.count > 24 && width < 120 ? 10.5 : 12       // lange Namen: drei Zeilen statt „…“
        return VStack(spacing: 0) {
            ZStack {
                Color(red: 0.933, green: 0.941, blue: 0.953)          // derselbe Grund wie im Übungsbild
                if let pic { Image(uiImage: pic).resizable().scaledToFit().padding(.top, 9) } else { Image("geraet_kurzhanteln").resizable().scaledToFit().padding(8) }
            }
            .frame(width: width)
            .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.system(size: FanWord.size(name, size, .semibold, in: width - 20), weight: .semibold)).tracking(-0.2)
                    .lineLimit(width < 120 ? 3 : 2).minimumScaleFactor(0.7)
                if !load.isEmpty { Text(load).font(.system(size: 11)).foregroundStyle(Glow.sub).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width - 20, alignment: .leading)
            .padding(.top, 5).padding(.bottom, 8)
        }
        .frame(width: width, height: height)
        .background(Color.white)
    }

    @MainActor private static func front(_ node: UINode, day: String, sets: Int, reps: Int) -> some View {
        let vol: Double = node.num("vol") ?? 0
        let v = VolumeText.parts(vol)
        let value: String = vol > 0 ? "\(v.0)\u{00A0}\(v.1)" : reps > 0 ? "\(reps)" : "\(sets)"
        let sub: String = vol > 0 ? SummaryFan(node: node).moved : reps > 0 ? (reps == 1 ? "Wiederholung" : "Wiederholungen") : sets == 1 ? "Satz" : "Sätze"
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 34, weight: .semibold)).tracking(-1).lineLimit(1).minimumScaleFactor(0.6)
                Text(sub).font(.system(size: 13, weight: .medium)).foregroundStyle(Glow.sub).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Image(TrainingPicture.image(day)).resizable().scaledToFit().frame(width: 58, height: 60)
        }
        .padding(.leading, 17).padding(.trailing, 11)
        .frame(width: 212, height: 80)
    }
}

// MARK: - Wochenrückblick

struct ShareWeek {
    let title: String                // „Starke Woche.“
    let span: String                 // „21. bis 27. Dezember“
    let trainings: Int
    let full: Bool                   // alles Geplante geschafft
    let sets: Int
    let volume: Double
    let streak: Int
    let record: (String, Double, String)?
    let dots: [Bool]
    let sports: [(name: String, sub: String, picture: String)]
    let sportDays: [Bool]

    @MainActor func card(sport: Bool) -> ShareCard {
        let height: CGFloat = 104
        typealias Part = (look: FanLook, value: String, lines: [String], picture: String)
        var parts: [Part] = []
        if volume > 0 {
            let v = VolumeText.parts(volume)
            parts.append((.deep, "\(v.0)\u{00A0}\(v.1)", ["bewegt"], "geraet_bank"))
        }
        if sets > 0 { parts.append((.blue, "\(sets)", [sets == 1 ? "Satz" : "Sätze"], "geraet_kurzhanteln")) }
        if sport { for (i, s) in sports.prefix(2).enumerated() { parts.append((i == 0 ? .white : .blue, s.name, [s.sub], s.picture)) } }
        if let r = record { parts.append((.warm, "+\(ProfileEditor.fmt(r.1))\u{00A0}\(r.2)", [SummaryFan.short(r.0), "Rekord"], "")) }
        if streak > 1 { parts.append((.white, "\(streak)\u{00A0}Wochen", ["in Folge im Plan"], "")) }
        parts = Array(parts.prefix(6))
        let tiles: [ShareTile] = parts.enumerated().map { i, p in
            let w: CGFloat = ShareCard.width(of: i, count: parts.count)
            return ShareTile(id: i, look: p.look, view: AnyView(ShareValue(value: p.value, lines: p.lines, picture: p.picture, deep: p.look == .deep, width: w, height: height)))
        }
        return ShareCard(title: title, sub: span, tiles: tiles, tileHeight: height, front: AnyView(front(sport)), frontSize: CGSize(width: 236, height: 104))
    }

    @MainActor private func front(_ sport: Bool) -> some View {
        let head: String = "\(trainings)\u{00A0}\(trainings == 1 ? "Training" : "Trainings")"
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(head).font(.system(size: 22, weight: .semibold)).tracking(-0.5)
                Spacer(minLength: 6)
                if full { Text("wie geplant").font(.system(size: 13, weight: .medium)).foregroundStyle(Glow.sub) }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let train: Bool = i < dots.count && dots[i]
                    let act: Bool = sport && i < sportDays.count && sportDays[i]
                    VStack(spacing: 3) {
                        ZStack(alignment: .bottom) {
                            Capsule().fill(FanTone.faint)
                            if train { Capsule().fill(FanTone.line) }
                            if act { Capsule().fill(FanTone.sport).frame(height: train ? 12 : 22).padding(train ? 3 : 0) }
                        }
                        .frame(width: 19, height: 32)
                        Text(["M", "D", "M", "D", "F", "S", "S"][i]).font(.system(size: 11)).foregroundStyle(Glow.sub).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 11).padding(.bottom, 9)
        .frame(width: 236, height: 104)
    }
}

// Vorschau vor dem Teilen: Man sieht genau, was hinausgeht
struct WeekShareSheet: View {
    let week: ShareWeek
    @Environment(\.dismiss) private var dismiss
    @State private var sport = false          // aus Apple Health, deshalb erst nach dem Einschalten
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: HomeTile.gap) {
                    ZStack {
                        RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous).fill(FanTone.sky)
                        if let image { Image(uiImage: image).resizable().scaledToFit() }
                    }
                    .aspectRatio(ShareCard.size.width / ShareCard.size.height, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                    .frame(maxWidth: 290)          // auf dem iPhone SE passt der Hinweis darunter noch ins Bild
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Vorschau des Bilds: \(week.title) \(week.span), \(week.trainings) \(week.trainings == 1 ? "Training" : "Trainings")")
                    .accessibilityAddTraits(.isImage)
                    if !week.sports.isEmpty {
                        Toggle(isOn: $sport) {
                            Text("Sport mitzeigen").fixedSize(horizontal: false, vertical: true)
                        }
                        .tint(Glow.toggle)
                        .modifier(TileBack())
                        .padding(.top, 6)
                    }
                    SmallPrint("Schlaf, Puls und Gewicht sind nie dabei.")
                    if failed { Text("Das Bild ließ sich nicht erstellen. Versuch es noch einmal.").font(.subheadline).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 20)
                .readableWidth()
            }
            .safeAreaInset(edge: .bottom) {
                Button("Teilen") { send() }.buttonStyle(NowPrimaryStyle())
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
                    .frame(maxWidth: 440).frame(maxWidth: .infinity)
                    .background(Glow.bg)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Woche teilen")
            .inlineBar()
            .toolbar { SheetClose { dismiss() } }
            .onAppear { draw() }
            .onChange(of: sport) { _, _ in draw() }
        }
        .presentationDetents([.large])
    }

    private func draw() { image = ShareShot.render(week.card(sport: sport)) }

    private func send() {
        if image == nil { draw() }
        guard let image else { failed = true; return }
        failed = !ShareShot.present(image, title: "Meine Woche")
    }
}

// MARK: - Zeichnen und das iOS-Teilen-Blatt öffnen

@MainActor
enum ShareShot {
    static func render(_ card: ShareCard) -> UIImage? {
        let r = ImageRenderer(content: card)
        r.proposedSize = ProposedViewSize(ShareCard.size)
        r.scale = 3
        r.isOpaque = true
        return r.uiImage
    }

    static func present(_ image: UIImage, title: String) -> Bool {
        guard let top = GlowrepExtras.topController() else { return false }
        let vc = UIActivityViewController(activityItems: [ShareItem(image, title)], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(vc, animated: true)
        return true
    }
}

// Bild mit Titel und Vorschau, sonst steht oben im Teilen-Blatt ein leerer Platzhalter
private final class ShareItem: NSObject, UIActivityItemSource {
    private let image: UIImage
    private let title: String
    init(_ image: UIImage, _ title: String) { self.image = image; self.title = title }

    func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { image }
    func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { image }
    func activityViewControllerLinkMetadata(_ controller: UIActivityViewController) -> LPLinkMetadata? {
        let m = LPLinkMetadata()
        m.title = title
        m.imageProvider = NSItemProvider(object: image)
        m.iconProvider = NSItemProvider(object: image)
        return m
    }
}
