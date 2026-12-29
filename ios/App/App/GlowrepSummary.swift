import HealthKit
import SwiftUI

// MARK: - Nach dem Training (Jonas 2026-12-26, schwebender Fächer wie auf dem Startbildschirm)
// Oben fliegen die Übungen um das bewegte Gewicht ein, darunter Anstrengung, Werte, Übungen zum Wischen, Muskeln.
// Sehr große Schrift: statt des Fächers das große Bild des Trainings.
// Die Daten kommen aus woPage() und openWorkout() in index.html. Dieselbe Seite zeigt auch ältere Trainings.

struct SummaryPage: View {
    let node: UINode
    let rest: [UINode]          // Sätze im Einzelnen und Verläufe, aus index.html
    @EnvironmentObject var engine: GlowrepEngine
    @State private var score: CoachKind?

    var body: some View {
        // Knopf statt NavigationLink: In einer Listenzeile stellt iOS sonst einen Pfeil daneben und die Kachel wird schmaler
        NodeList(nodes: rest, eyebrow: nil, showModeSwitch: false, head: AnyView(SummaryHead(node: node) { score = .strain }))
            .scrollContentBackground(.hidden)
            .fanSheet()
            .navigationDestination(item: $score) { k in
                ScoreDetail(kind: k, day: GlowrepCoach.shared.today?.carryDay).environmentObject(engine)
            }
            // Beim Öffnen einer Detailseite verschwindet die Seite auch, dann ist sie noch nicht zu
            .onDisappear { if score == nil { ReviewAsk.afterSummary(node) } }
    }
}

struct SummaryHead: View {
    let node: UINode
    let openStrain: () -> Void
    @ObservedObject private var coach = GlowrepCoach.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let s: (String, String) = say
        let recs: [UINode] = node.list("recs")
        let big: Bool = typeSize >= .xxxLarge
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            if big {
                when
                PageSay(fact: s.0, meaning: s.1)
                SummaryHero(node: node, picture: true)
            } else {
                FanSay(fact: s.0, meaning: s.1)
                SummaryFan(node: node)
            }
            if let sid = node.str("sid"), let day = node.str("date") {
                EffortPicker(sid: sid, day: day, initial: node.num("rpe").map { Int($0) })
            }
            if !big {
                when
                SummaryHero(node: node, picture: false)
            }
            if !recs.isEmpty { records(recs) }
            SummaryExercises(list: node.list("exs"))
            SummaryTiles(node: node, coach: coach, openStrain: openStrain)
            if let p = node.num("pain") {
                NoteTile(title: "Schmerz \(Int(p)) von 10", text: p <= 2 ? "Unauffällig. Beim nächsten Mal darfst du steigern."
                         : p <= 4 ? "Halte beim nächsten Mal das Gewicht." : "Nimm beim nächsten Mal 20 bis 30 Prozent weniger und sprich mit deiner Physio.")
            }
            if node.has("note") { TrainingNote(node: node) }
        }
        // Jeder Teil so hoch wie sein Inhalt, sonst verteilt die Listenzeile Höhe um: Bilder verschwinden, Kacheln werden leer
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 6)
    }

    private var when: some View {
        Text(node.str("whenL") ?? node.str("when") ?? "").font(.subheadline).foregroundStyle(Glow.sub)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
    }

    // „Push geschafft. 16 Sätze und eine Bestleistung.“ Der Vergleich zum letzten Mal steht auf der Glas-Karte, bei großer Schrift hier
    private var say: (String, String) {
        let n: Int = node.list("recs").count
        let fresh: Bool = node.bool("fresh")
        let day: String = node.str("day") ?? "Training"
        let fact: String = fresh ? day + " geschafft." : day + "."
        let count: Int = Int(node.num("sets") ?? 0)
        if typeSize < .xxxLarge, count > 0 {
            let sets: String = "\(count)\u{00A0}\(count == 1 ? "Satz" : "Sätze")"
            if n > 0 { return (fact, "\(sets) und \(n == 1 ? "eine Bestleistung" : "\(CountWord.of(n)) Bestleistungen").") }
            let two: [String] = Array(SummaryMuscles.names(node).main.prefix(2))
            return (fact, two.isEmpty ? sets + "." : "\(sets) für \(MuscleRecoveryData.list(two)).")
        }
        let now: Double = node.num("vol") ?? 0
        let before: Double = node.node("cmp")?.num("vol") ?? node.num("pvol") ?? 0
        if now > 0, before > 0 {
            let d: Double = now - before
            if abs(d) < max(20, before * 0.01) { return (fact, "So viel bewegt wie beim letzten Mal.") }
            let v = VolumeText.parts(abs(d))
            return (fact, "\(v.0)\u{00A0}\(v.1) \(d > 0 ? "mehr" : "weniger") bewegt als beim letzten Mal.")
        }
        let main: [String] = Array(SummaryMuscles.names(node).main.prefix(3))
        guard !main.isEmpty else {
            let sets: Int = Int(node.num("sets") ?? 0)
            return (fact, "\(HomeDuration.text(SummaryHero.minutes(node))) und \(sets)\u{00A0}\(sets == 1 ? "Satz" : "Sätze").")
        }
        let many: Bool = main.count > 1 || main == ["Schultern"] || main == ["Oberschenkel"] || main == ["Waden"]
        return (fact, "\(MuscleRecoveryData.list(main)) \(many ? "haben" : "hat") \(node.str("date") == HealthDay.today ? "heute " : "")gearbeitet.")
    }

    private func records(_ rows: [UINode]) -> some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: rows.count == 1 ? "Bestleistung" : "Bestleistungen")
            RowCard(data: rows, id: \.uid) { r in
                HStack(spacing: 12) {
                    ExercisePicture(ex: r.str("ex") ?? "")
                    LineRow(title: r.str("n") ?? "") {
                        Text((r.str("v") ?? "").replacingOccurrences(of: " ", with: "\u{00A0}")).monospacedDigit().fixedSize()
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Fächer: bewegtes Gewicht auf Glas, darum Übungen, Bestleistung und Puls

struct SummaryFan: View {
    let node: UINode

    // Dunkel hat das Übungsbild einen neutralen Grund, der Text darunter bekommt denselben. Hell bleibt er weiß
    private static let night = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(HomeTile.tray).resolvedColor(with: $0) : UIColor.clear })

    private static let spots: [FanPlace: (x: CGFloat, y: CGFloat, tilt: Double)] = [
        .topLeft: (-126, -140, -9), .top: (-6, -158, 3), .topRight: (120, -136, 9), .right: (139, 18, 7),
        .bottomLeft: (-128, 128, -7), .bottom: (0, 164, 3), .bottomRight: (128, 146, 7),
    ]

    var body: some View {
        FanStage(front: glass, items: items, spots: Self.spots, center: CGPoint(x: -24, y: 4), label: label)
    }

    private var exs: [UINode] { node.list("exs") }
    private var vol: Double { node.num("vol") ?? 0 }
    private var before: Double { node.node("cmp")?.num("vol") ?? node.num("pvol") ?? 0 }
    private var sets: Int { Int(node.num("sets") ?? 0) }

    // Höchstens sieben Kacheln: erst Bestleistung und Puls, dann die Übungen, bei wenigen Übungen dazu Kalorien und Sätze
    private var items: [FanItem] {
        var values: [FanItem] = []
        if let r = node.list("recs").first { values.append(record(r)) }
        if let hr = node.num("hr"), hr >= 40 { values.append(pulse(Int(hr.rounded()))) }
        if let k = node.num("kcal"), k >= 20, values.count < 2 || exs.count < 4 { values.append(kcal(Int(k.rounded()))) }
        let work: [Double] = (node.raw["setv"] as? [NSNumber] ?? []).map(\.doubleValue)
        if work.count > 2, values.count < 2 || exs.count < 3 { values.append(perSet(work)) }
        let shown: Int = min(5, 7 - values.count, exs.count)
        let count: Int = shown + values.count
        let cards: [FanItem] = exs.prefix(shown).enumerated().map { exercise($0.offset, $0.element, full: count >= 7) }
        return cards + values
    }

    private func exercise(_ i: Int, _ e: UINode, full: Bool) -> FanItem {
        let homes: [FanPlace] = [.topLeft, .top, .topRight, .bottomLeft, .right]
        let name: String = Self.short(e.str("n") ?? "")
        let sub: String = Self.load(e)
        let ex: String = e.str("ex") ?? ""
        let right: Bool = i == 4 && full             // Platz rechts, halb hinter dem Glas: Text deshalb rechts
        let view = VStack(spacing: 0) {
            ExerciseShot(ex: ex).aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HomeTile.tray)                 // dieselbe Farbe wie der Grund des Übungsbilds
            VStack(alignment: right ? .trailing : .leading, spacing: 1) {
                Text(name).font(.system(size: FanWord.size(name, 13, .semibold, in: 98), weight: .semibold)).tracking(-0.2).lineLimit(3).minimumScaleFactor(0.75)
                if !sub.isEmpty { Text(sub).font(.system(size: 12)).opacity(0.7).lineLimit(2).minimumScaleFactor(0.8) }
            }
            .multilineTextAlignment(right ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: right ? .trailing : .leading)
            .padding(.horizontal, 10).padding(.top, 7).padding(.bottom, 9)
        }
        .background(Self.night)
        return FanItem(id: 1 + i, look: .white, home: homes[min(i, 4)], w: 118, h: 146, key: "\(ex)|\(name)|\(sub)|\(right)", view: AnyView(view))
    }

    private func record(_ r: UINode) -> FanItem {
        // „+2 kg“, wenn es ein letztes Mal gibt, sonst der neue Wert selbst
        let up: String = exs.first { $0.str("ex") == r.str("ex") }?.str("up") ?? ""
        let v: String = (up.isEmpty ? r.str("v") ?? "" : up).replacingOccurrences(of: " ", with: "\u{00A0}")
        let name: String = Self.short(r.str("n") ?? "")
        return FanItem(id: 10, look: .warm, home: .bottomRight, w: 126, h: 108, key: v + name,
                       view: AnyView(FanText(value: v, lines: [name, "Bestleistung"], size: 22, room: 102)))
    }

    private func pulse(_ hr: Int) -> FanItem {
        let view = FanText(value: "\(hr)", lines: ["Puls im Schnitt"], size: 22)
            .overlay(alignment: .bottomLeading) { FanBeat().stroke(FanTone.line, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)).frame(width: 104, height: 24).offset(x: 12, y: 32) }
        return FanItem(id: 11, look: .white, home: .bottom, w: 128, h: 98, key: "\(hr)", view: AnyView(view))
    }

    private func kcal(_ k: Int) -> FanItem {
        let view = ZStack(alignment: .bottomTrailing) {
            Image(systemName: "flame.fill").font(.system(size: 44)).foregroundStyle(FanTone.line.opacity(0.85)).padding(.trailing, 12).padding(.bottom, 10)
            FanText(value: "\(k)\u{00A0}kcal", lines: [node.bool("est") ? "geschätzt" : "verbraucht"]).frame(maxHeight: .infinity, alignment: .top)
        }
        return FanItem(id: 12, look: .blue, home: .bottom, w: 112, h: 108, key: "\(k)", view: AnyView(view))
    }

    private func perSet(_ work: [Double]) -> FanItem {
        let view = VStack(alignment: .leading, spacing: 10) {
            FanText(value: "\(sets)\u{00A0}Sätze", lines: ["Bewegt je Satz"])
            FanBars(values: work.map { Optional($0) }).padding(.horizontal, 12)
        }
        return FanItem(id: 13, look: .white, home: .bottomRight, w: 126, h: 106, key: "\(sets)|\(work.count)", view: AnyView(view))
    }

    // „48 min / 5,6 t / bewegt, 0,3 t mehr“, darunter der Balken gegen das letzte Mal. Ohne Gewichte die Wiederholungen
    private var glass: FanItem {
        let min: String = HomeDuration.short(SummaryHero.minutes(node))
        let w = VolumeText.parts(vol)
        let reps: Int = Int(node.num("reps") ?? 0)
        let value: String = vol > 0 ? "\(w.0)\u{00A0}\(w.1)" : reps > 0 ? "\(reps)" : "\(sets)"
        let sub: String = vol > 0 ? moved : reps > 0 ? (reps == 1 ? "Wiederholung" : "Wiederholungen") : sets == 1 ? "Satz" : "Sätze"
        let compare: Bool = vol > 0 && before > 0
        let ticks: [(done: Int, total: Int)] = exs.map { e in
            let n: Int = Swift.max(1, e.strings("sets").count)
            return (done: n, total: n)
        }
        let view = VStack(alignment: .leading, spacing: 0) {
            Text(min).font(.system(size: 14)).foregroundStyle(Glow.sub)
            Text(value).font(.system(size: 36, weight: .semibold)).tracking(-1).lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 14)).foregroundStyle(Glow.sub).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            if compare { FanCompare(now: vol, before: before) } else { SetTicks(groups: ticks, height: 14) }
        }
        .padding(.horizontal, 18).padding(.top, 15).padding(.bottom, 16)
        return FanItem(id: 0, look: .glass, home: .top, w: 188, h: 140, key: min + value + sub, view: AnyView(view))
    }

    var moved: String {
        guard before > 0 else { return "bewegt" }
        let d: Double = vol - before
        if abs(d) < Swift.max(20, before * 0.01) { return "bewegt wie zuletzt" }
        let v = VolumeText.parts(abs(d))
        return "bewegt, \(v.0)\u{00A0}\(v.1) \(d > 0 ? "mehr" : "weniger")"
    }

    private var label: String {
        let v = VolumeText.parts(vol)
        let what: String = vol > 0 ? ", \(v.0) \(v.1) \(moved)" : ""
        let names: String = exs.compactMap { $0.str("n") }.joined(separator: ", ")
        return "\(HomeDuration.text(SummaryHero.minutes(node)))\(what). Übungen: \(names)."
    }

    // Name ohne Zusatz in Klammern oder nach dem Komma, der ganze steht auf der Karte darunter
    static func short(_ n: String) -> String {
        let a: String = n.components(separatedBy: " (").first ?? n
        return a.components(separatedBy: ", ").first ?? a
    }

    // „3 Sätze, 30 kg“ (mit „mal“ sind sonst überall Wiederholungen gemeint), sonst „3 Sätze“
    static func load(_ e: UINode) -> String {
        let n: Int = e.strings("sets").count
        let kg: String = (e.str("kg") ?? "").replacingOccurrences(of: " kg", with: "\u{00A0}kg")
        if n == 0 { return kg }
        if kg.isEmpty { return "\(n)\u{00A0}\(n == 1 ? "Satz" : "Sätze")" }
        return kg.contains("bis") || n == 1 ? kg : "\(n)\u{00A0}Sätze, \(kg)"
    }
}

// Heute gegen das letzte Mal: der längere Balken füllt die Breite, der Strich zeigt das letzte Mal
private struct FanCompare: View {
    let now: Double
    let before: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var grown = false
    var body: some View {
        let peak: Double = max(now, before, 1)
        GeometryReader { g in
            let mine: CGFloat = g.size.width * CGFloat(now / peak)
            ZStack(alignment: .leading) {
                Capsule().fill(FanTone.faint)
                Capsule().fill(FanTone.soft).frame(width: g.size.width * CGFloat(before / peak))
                Capsule().fill(FanTone.line).frame(width: grown || still ? mine : 0, height: now < before ? 5 : 9)
                    .animation(still ? nil : .smooth(duration: 1).delay(0.8), value: grown)
            }
        }
        .frame(height: 9)
        .onAppear { grown = true }
    }
}

// Herzschlag als Zeichen, keine Messkurve
private struct FanBeat: Shape {
    func path(in r: CGRect) -> Path {
        let p: [(CGFloat, CGFloat)] = [(0, 0.6), (0.26, 0.6), (0.34, 0.4), (0.42, 0.6), (0.5, 0.05), (0.58, 1), (0.65, 0.6), (0.76, 0.42), (0.84, 0.6), (1, 0.6)]
        var line = Path()
        for (i, q) in p.enumerated() {
            let at = CGPoint(x: r.minX + r.width * q.0, y: r.minY + r.height * q.1)
            if i == 0 { line.move(to: at) } else { line.addLine(to: at) }
        }
        return line
    }
}

// MARK: - Dauer, Sätze und Puls, bei sehr großer Schrift mit dem großen Bild

struct SummaryHero: View {
    let node: UINode
    let picture: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    static func minutes(_ n: UINode) -> Int { max(1, Int((n.num("min") ?? 0).rounded())) }

    var body: some View {
        let big: Bool = typeSize >= .xxxLarge
        let lay: AnyLayout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        VStack(alignment: .leading, spacing: 0) {
            if picture {
                HomeTray(picture: FitHead.picture(node))
                    .frame(maxWidth: .infinity).frame(height: 250)
                    .background(HomeTile.tray)
                    .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
            }
            lay {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    if i > 0, !big { Spacer(minLength: 0) }
                    VStack(alignment: .leading, spacing: 0) {
                        ValueText(value: v.value, unit: v.unit, size: 30)
                        Text(v.label).font(.subheadline).foregroundStyle(Glow.sub).lineLimit(1).minimumScaleFactor(big ? 0.7 : 1)
                    }
                    .fixedSize(horizontal: !big, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 10).padding(.top, picture ? 14 : 8).padding(.bottom, picture ? 10 : 8)
        }
        .modifier(TileBack(inset: 6))
    }

    private struct Value { let value: String; var unit = ""; let label: String }

    // Dauer und Sätze immer, dazu der Puls. Ohne Uhr: Wiederholungen
    private var values: [Value] {
        let sets: Int = Int(node.num("sets") ?? 0)
        var out: [Value] = [Value(value: "\(Self.minutes(node))", unit: "min", label: "Dauer"), Value(value: "\(sets)", label: sets == 1 ? "Satz" : "Sätze")]
        let reps: Int = Int(node.num("reps") ?? 0)
        if let hr = node.num("hr"), hr >= 40 { out.append(Value(value: "\(Int(hr.rounded()))", label: "Puls im Schnitt")) }
        else if reps > 0 { out.append(Value(value: "\(reps)", label: reps == 1 ? "Wiederholung" : "Wiederholungen")) }
        return out
    }
}

// MARK: - Übungen zum Wischen

struct SummaryExercises: View {
    let list: [UINode]
    @Environment(\.dynamicTypeSize) private var typeSize

    // So breit, dass das längste Wort hineinpasst („Ausfallkniebeuge“), alle Karten gleich
    private var width: CGFloat {
        let words: [CGFloat] = list.map { NameValueRow.word($0.str("n") ?? "", typeSize) }
        let w: CGFloat = min(230, max(148, (words.max() ?? 0) + 32))
        return w > 156 && w < 188 ? 188 : w      // sonst füllen zwei Karten genau die Breite und die dritte fällt nicht auf
    }

    var body: some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                HomeSectionTitle(text: list.count == 1 ? "Deine Übung" : "Deine Übungen")
                if list.count == 1, let one = list.first, typeSize < .xxxLarge {
                    SummaryExercise(node: one, wide: true)
                } else if list.count == 1 || typeSize >= .xxxLarge {
                    ForEach(list, id: \.uid) { SummaryExercise(node: $0) }
                } else if list.count == 2 {
                    TileGrid { ForEach(list, id: \.uid) { SummaryExercise(node: $0) } }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: HomeTile.gap) {
                            ForEach(list, id: \.uid) { SummaryExercise(node: $0).frame(width: width) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .modifier(EdgeFade())
                    .fixedSize(horizontal: false, vertical: true)   // ohne feste Höhe wird die Seite unscharf (118)
                }
            }
        }
    }
}

// Die Listenzeile schneidet seitlich ab, noch vor dem Bildschirmrand. Weich ausblenden, wo es weitergeht, statt harter Kante.
struct EdgeFade: ViewModifier {
    @State private var before = false
    @State private var after = true

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .onScrollGeometryChange(for: [Bool].self) { g in
                    [g.contentOffset.x > 2, g.contentOffset.x + g.containerSize.width < g.contentSize.width - 2]
                } action: { _, v in
                    withAnimation(.easeOut(duration: 0.15)) { before = v[0]; after = v[1] }
                }
                .mask { fade }
        } else {
            content.mask { fade }
        }
    }

    // Ein Zehntel der Breite, nur auf der Seite, auf der es weitergeht
    private var fade: some View {
        GeometryReader { g in
            let edge: CGFloat = g.size.width * 0.1
            HStack(spacing: 0) {
                LinearGradient(colors: [before ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing).frame(width: edge)
                Color.black
                LinearGradient(colors: [.black, after ? .clear : .black], startPoint: .leading, endPoint: .trailing).frame(width: edge)
            }
        }
    }

}

struct SummaryExercise: View {
    let node: UINode
    var wide = false            // einzige Übung: Bild links, Text rechts. Das Bild ist quadratisch und bleibt so immer ganz
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let sets: [String] = node.strings("sets")
        let top: Int = Int(node.num("top") ?? -1)
        let lay: AnyLayout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 4)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
        lay {
            ExerciseShot(ex: node.str("ex") ?? "")
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: wide ? 150 : 420)
                .fixedSize(horizontal: false, vertical: true)
                .background(HomeTile.tray)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(node.str("n") ?? "").font(.body.weight(.semibold))
                Text(sub).font(.footnote).foregroundStyle(Glow.sub)
                if let l = gain {
                    Label(l, systemImage: node.bool("rec") ? "trophy.fill" : "arrow.up").font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink)
                }
                FlowLayout(spacing: 6) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { i, r in
                        Text(r).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(i == top ? Color(uiColor: .systemBackground) : Glow.ink)
                            .padding(.horizontal, 8).frame(minWidth: 32, minHeight: 28)
                            .background(i == top ? Glow.ink : scheme == .dark ? HomeTile.track : HomeTile.button, in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                    }
                }
                .padding(.top, 7)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
        }
        .modifier(TileBack(inset: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([node.str("n") ?? "", sub, sets.joined(separator: ", "), gain ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    // „30 kg“ oder, ohne Gewicht, was die Zahlen heißen
    private var sub: String {
        let kg: String = (node.str("kg") ?? "").replacingOccurrences(of: " kg", with: "\u{00A0}kg")
        return kg.isEmpty ? node.str("what") ?? "" : kg
    }

    private var gain: String? {
        if node.bool("rec") { return "Bestleistung" }
        return node.str("up").map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") + " zum letzten Mal" }
    }
}

// Bild der Übung über die ganze Breite der Kachel
struct ExerciseShot: View {
    let ex: String
    @EnvironmentObject private var engine: GlowrepEngine
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?
    // Dieselbe Übung steht im Fächer und auf der Karte darunter
    @MainActor private static let cache: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 24; return c }()

    var body: some View {
        GeometryReader { g in
            if let img = image {
                Image(uiImage: img).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
            }
        }
        .accessibilityHidden(true)
        .task(id: "\(ex)|\(scheme == .dark)|\(engine.ready)") {
            guard !ex.isEmpty, engine.ready else { return }
            let key = "\(ex)|\(scheme == .dark)" as NSString
            if let c = Self.cache.object(forKey: key) { image = c; return }
            // Hell/Dunkel gewechselt: Die Webseite dahinter stellt ihre Farben erst kurz danach um
            if image != nil { try? await Task.sleep(nanoseconds: 600_000_000) }
            for _ in 0..<6 {
                let code: String = "window.glowThumb?{u:glowThumb(\(jsString(ex)),480)}:null"
                let o: [String: Any]? = await engine.json(code) as? [String: Any]
                if let u = o?["u"] as? String, let img = GlowrepEngine.image(fromDataURL: u) { Self.cache.setObject(img, forKey: key); image = img; return }
                try? await Task.sleep(nanoseconds: 700_000_000)   // das 3D-Modul lädt noch
                if Task.isCancelled { return }
            }
        }
    }
}

// MARK: - Muskeln, Belastung, Gewicht, Kalorien, Dauer

struct SummaryTiles: View {
    let node: UINode
    @ObservedObject var coach: GlowrepCoach
    let openStrain: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hours: [Double] = []      // Kalorien je Stunde dieses Tages, nur aus Apple Health

    private enum Kind: Hashable { case strain, volume, kcal, time }

    private var kinds: [Kind] {
        var out: [Kind] = []
        if node.str("date") == HealthDay.today, coach.today?.strain.value != nil { out.append(.strain) }
        if (node.num("vol") ?? 0) > 0 { out.append(.volume) }
        // Unter 20 kcal sagt der Wert nichts aus. Kacheln nur mit Grafik, sonst bleibt neben der Figur eine leere Fläche
        if (node.num("kcal") ?? 0) >= 20, hasHours || bars("kcals").count > 2 { out.append(.kcal) }
        if out.count < 2, bars("mins").count > 2 { out.append(.time) }
        return out
    }

    var body: some View {
        let all: [Kind] = kinds
        let names = SummaryMuscles.names(node)
        let body: Bool = !(names.main.isEmpty && names.help.isEmpty)
        let side: [Kind] = body ? Array(all.prefix(2)) : []
        let more: [Kind] = Array(all.dropFirst(side.count))
        let tall: Bool = typeSize >= .xxxLarge
        VStack(spacing: HomeTile.gap) {
            if body {
                if side.isEmpty {
                    SummaryMuscles(node: node)
                } else {
                    TileGrid {
                        SummaryMuscles(node: node)
                        VStack(spacing: HomeTile.gap) { ForEach(side, id: \.self) { tile($0, height: side.count == 1 ? 150 : 48) } }
                    }
                }
            }
            if more.count == 1 || tall { ForEach(more, id: \.self) { tile($0) } } else if !more.isEmpty { TileGrid { ForEach(more, id: \.self) { tile($0) } } }
        }
        .task(id: node.str("sid") ?? "") {
            guard !node.bool("est"), let day = node.str("date") else { return }
            hours = (try? await GlowrepHeart.shared.energyByHour(day: HealthDay.date(day))) ?? []
        }
    }

    private var hasHours: Bool { hours.count > 1 && (hours.max() ?? 0) > 0 }

    private func bars(_ key: String) -> [Double] { (node.raw[key] as? [NSNumber] ?? []).map(\.doubleValue) }

    @ViewBuilder private func tile(_ k: Kind, height: CGFloat = 48) -> some View {
        switch k {
        case .strain:
            Button(action: openStrain) { StrainTile(value: coach.today?.strain.value ?? 0, target: coach.today?.strainTarget) }
                .buttonStyle(TilePress())
                .accessibilityHint("Öffnet die Belastung")
        case .volume:
            let v = VolumeText.parts(node.num("vol") ?? 0)
            // Erst ab drei Trainings sind Balken zum Vergleichen da, vorher das Gewicht je Satz
            let list: [Double] = bars("hist"), sets: [Double] = bars("setv")
            if list.count > 2 {
                ValueTile(value: v.0, unit: v.1, label: "bewegt") { past(list, height) }
            } else {
                ValueTile(value: v.0, unit: v.1, label: "bewegt") {
                    if sets.count > 1 { SetBars(values: sets, height: height) }
                }
            }
        case .kcal:
            ValueTile(value: "\(Int(node.num("kcal") ?? 0))", unit: "kcal", label: node.bool("est") ? "geschätzt" : "verbraucht") {
                if hasHours { HourBars(hours: hours, on: trained, height: height) } else { past(bars("kcals"), height) }
            }
        case .time:
            ValueTile(value: "\(SummaryHero.minutes(node))", unit: "min", label: duration) { past(bars("mins"), height) }
        }
    }

    // die letzten Male, dieses Training dunkel
    @ViewBuilder private func past(_ list: [Double], _ height: CGFloat) -> some View {
        if list.count > 2 {
            DayBars(bars: list.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: "", value: $0.element) }, on: "\(list.count - 1)", height: height)
        }
    }

    // Stunden, in denen trainiert wurde: „… 16:50 bis 17:35 Uhr“
    private var trained: ClosedRange<Int>? {
        let marks: [Int] = (node.str("whenL") ?? "").split(whereSeparator: { $0 == " " }).compactMap { w in
            let p = w.split(separator: ":")
            return p.count == 2 ? Int(p[0]) : nil
        }
        guard let a = marks.first else { return nil }
        return a...max(a, marks.last ?? a)
    }

    private var duration: String {
        guard let p = node.node("cmp")?.num("min"), p > 0 else { return "Dauer" }
        let d: Int = SummaryHero.minutes(node) - Int(p.rounded())
        return abs(d) < 2 ? "so lang wie zuletzt" : "\(abs(d))\u{00A0}min \(d < 0 ? "kürzer" : "länger") als zuletzt"
    }
}

// Bewegtes Gewicht je Satz in der Reihenfolge des Trainings, der schwerste Satz dunkel
struct SetBars: View {
    let values: [Double]
    let height: CGFloat
    var body: some View {
        let peak: Double = max(1, values.max() ?? 1)
        let best: Int? = values.firstIndex(of: peak)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: values.count > 10 ? 3 : 5) {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(i == best ? Glow.ink : HomeTile.track)
                        .frame(maxWidth: .infinity).frame(height: 3 + (height - 3) * CGFloat(v / peak))
                }
            }
            Text("je Satz").font(.caption).foregroundStyle(Glow.sub)
        }
        .accessibilityHidden(true)
    }
}

// Kalorien über den Tag, die Stunden des Trainings dunkel
struct HourBars: View {
    let hours: [Double]           // ab 0 Uhr
    let on: ClosedRange<Int>?
    var height: CGFloat = 48
    var body: some View {
        let first: Int = min(8, on?.lowerBound ?? 8, max(0, hours.count - 2))
        let list: [(Int, Double)] = Array(hours.enumerated().map { ($0.offset, $0.element) }.dropFirst(first))
        let peak: Double = max(1, list.map { $0.1 }.max() ?? 1)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: list.count > 10 ? 3 : 5) {
                ForEach(list, id: \.0) { h, v in
                    let mine: Bool = on?.contains(h) ?? false
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(mine ? Glow.ink : HomeTile.track)
                        .frame(maxWidth: .infinity).frame(height: 3 + (height - 7) * CGFloat(v / peak))
                }
            }
            .frame(height: height - 4, alignment: .bottom)
            HStack {
                Text("\(first)\u{00A0}Uhr")
                Spacer(minLength: 4)
                Text("\(first + list.count)\u{00A0}Uhr")
            }
            .font(.caption).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityHidden(true)
    }
}

// Belastung als Bogen wie die Tagesform, das Ziel zart dahinter
struct StrainTile: View {
    let value: Int
    let target: ClosedRange<Int>?
    @State private var p: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            Text("Belastung heute").font(.subheadline).foregroundStyle(Glow.sub)
            StrainArc(share: Double(value) / 100 * p, zone: target.map { Double($0.lowerBound) / 100...Double($0.upperBound) / 100 })
                .aspectRatio(1.85, contentMode: .fit).frame(maxWidth: 146)
                .overlay(alignment: .bottom) { ValueText(value: "\(value)", unit: "%") }
                .padding(.top, 10)
            if !state.isEmpty { Text(state).font(.subheadline).foregroundStyle(Glow.sub).padding(.top, 12) }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(TileBack())
        .modifier(HomeEnter(p: $p, delay: 0.3))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Belastung heute: \(value) Prozent" + (state.isEmpty ? "" : ", \(state)"))
        .accessibilityAddTraits(.isButton)
    }

    private var state: String {
        guard let t = target else { return "" }
        if value > t.upperBound { return "Über dem Ziel" }
        return value >= t.lowerBound ? "Im Ziel für heute" : "Ziel ab \(t.lowerBound)\u{00A0}%"
    }
}

struct StrainArc: View, Animatable {
    var share: Double
    let zone: ClosedRange<Double>?
    var animatableData: Double { get { share } set { share = newValue } }

    var body: some View {
        let color: Color = ScoreTile.color(.strain)
        Canvas { c, size in
            let n = 40
            let r: CGFloat = min(size.width / 2, size.height) - 2
            let mid = CGPoint(x: size.width / 2, y: size.height - 2)
            for i in 0..<n {
                let at: Double = Double(i) / Double(n - 1)
                let a: Double = Double.pi * (1 + at)
                let dx = CGFloat(cos(a)), dy = CGFloat(sin(a))
                var line = Path()
                line.move(to: CGPoint(x: mid.x + dx * (r - 14), y: mid.y + dy * (r - 14)))
                line.addLine(to: CGPoint(x: mid.x + dx * r, y: mid.y + dy * r))
                let on: Bool = share > 0 && at <= share
                let goal: Bool = zone?.contains(at) ?? false
                let tint: Color = on ? color : goal ? color.opacity(0.38) : HomeTile.track
                c.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

extension GlowrepHeart {
    // Aktive Kalorien je Stunde ab 0 Uhr, heute bis zur laufenden Stunde
    func energyByHour(day: Date) async throws -> [Double] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let cal = Calendar.current
        let start: Date = cal.startOfDay(for: day)
        let end: Date = min(Date(), cal.date(byAdding: .day, value: 1, to: start) ?? start)
        guard end > start else { return [] }
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(hour: 1))
        let result = try await q.result(for: HKHealthStore())
        var out: [Double] = []
        result.enumerateStatistics(from: start, to: end) { s, _ in
            out.append(s.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0)
        }
        return Array(out.prefix(24))
    }
}

// MARK: - Trainierte Muskeln auf der Figur (Mann oder Frau). Hauptarbeit dunkel, mitgeholfen heller.

struct SummaryMuscles: View {
    let node: UINode
    @AppStorage(MuscleFigure.key) private var figure = "auto"

    static func names(_ node: UINode) -> (main: [String], help: [String]) {
        let m: Set<String> = ids(node, "main"), h: Set<String> = ids(node, "help").subtracting(m)
        let order = MuscleRecoveryData.order
        // Am meisten trainierte Muskeln zuerst, bei Gleichstand die feste Reihenfolge
        let load: [String: Any] = node.raw["mus"] as? [String: Any] ?? [:]
        func rank(_ ids: Set<String>) -> [String] {
            let rows: [(name: String, load: Double, at: Int)] = order.enumerated().compactMap { i, o in
                guard ids.contains(o.0) else { return nil }
                let most: Double = o.2.compactMap { (load[$0] as? NSNumber)?.doubleValue }.max() ?? 0
                return (name: o.1, load: most, at: i)
            }
            return rows.sorted { $0.load != $1.load ? $0.load > $1.load : $0.at < $1.at }.map(\.name)
        }
        return (rank(m), rank(h))
    }

    private static func ids(_ node: UINode, _ key: String) -> Set<String> {
        let raw: [String] = node.strings(key)
        return Set(MuscleRecoveryData.order.filter { o in o.2.contains { raw.contains($0) } }.map { $0.0 })
    }

    var body: some View {
        let main = Self.ids(node, "main"), help = Self.ids(node, "help").subtracting(main)
        let groups: [MuscleGroupRecovery] = MuscleRecoveryData.order.compactMap { id, name, _ in
            guard main.contains(id) || help.contains(id) else { return nil }
            return MuscleGroupRecovery(id: id, name: name, pct: main.contains(id) ? 0 : 60, hours: 0, trained: true)
        }
        let n = Self.names(node)
        VStack(alignment: .leading, spacing: 0) {
            // Das Bild füllt die Höhe der Kacheln daneben, damit unten nichts leer bleibt
            MuscleBodyMap(groups: groups, sex: MuscleFigure.resolve(figure))
                .frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity)
                .background(HomeTile.tray)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(n.main.isEmpty ? "Muskeln" : n.main.prefix(3).joined(separator: ", ")).font(.headline)
                if !sub(n.help).isEmpty { Text(sub(n.help)).font(.subheadline).foregroundStyle(Glow.sub) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
        }
        .modifier(TileBack(inset: 6))
        .accessibilityElement(children: .combine)
    }

    private func sub(_ help: [String]) -> String {
        node.str("ready") ?? (help.isEmpty ? "" : "Dazu " + help.prefix(3).joined(separator: ", "))
    }
}

// MARK: - Trainingsnotiz nach dem Training (Jonas 2026-12-19)
// Drei Sätze, die nur zu dieser Einheit passen: ein Meilenstein, der Vergleich zum letzten Mal, ein Tipp fürs nächste Mal.
// Feste Regeln liefern die Fakten, die Apple-KI darf sie höchstens umformulieren (gleiche Zahlen, sonst fester Text).
// Darunter „Deine Woche“ mit einem Punkt je Tag.
struct TrainingNote: View {
    let node: UINode
    @State private var text: String?
    @State private var byAI = false
    @MainActor private static var cache: [String: String] = [:]

    private var note: UINode? { node.node("note") }

    private var facts: String {
        var out: [String] = []
        let recs = node.list("recs")
        if let r = recs.first, let n = r.str("n"), let v = r.str("v") {
            out.append("\(n) zum ersten Mal mit \(v).")
            if recs.count > 1 { out.append(recs.count == 2 ? "Dazu ein weiterer Bestwert." : "Dazu \(recs.count - 1) weitere Bestwerte.") }
        } else if let u = node.node("cmp")?.list("ups").first, let n = u.str("n"), let v = u.str("v") {
            out.append("\(n): \(v) gegenüber dem letzten Mal.")
        }
        let ups = node.node("cmp")?.list("ups").count ?? 0
        if ups >= 2 { out.append("Bei \(ups) Übungen warst du stärker als beim letzten Mal.") }
        if let t = note?.node("tip"), let n = t.str("n"), let kg = t.num("kg") {
            let w = t.str("wd").map { "am \($0)" } ?? "nächstes Mal"
            out.append("\(n): \(w) \(ProfileEditor.fmt(kg)) kg versuchen, du hast alle Sätze geschafft.")
        }
        return out.joined(separator: " ")
    }

    // Punkte und Zahl aus denselben Tagen wie auf Home, damit sie sich nie widersprechen. Ältere Wochen: nur der Satz
    private func week(_ n: UINode) -> some View {
        let days: [WeekPlanDay] = node.list("week").map { WeekPlanDay($0) }
        let plan: [WeekPlanDay] = days.filter { $0.train && !$0.pause }
        let need: Int = days.isEmpty ? Int(n.num("wn") ?? 0) : plan.count
        let done: Int = days.isEmpty ? Int(n.num("wd") ?? 0) : plan.filter { $0.done || $0.act }.count
        let wr: Int = Int(n.num("wr") ?? 0), st: Int = Int(n.num("st") ?? 0)
        let word: String = need == 1 ? "Training" : "Trainings"
        let count: String = need == 0 ? "Kein Training geplant" : need == 1 && done >= 1 ? "Dein Training ist geschafft" : done >= need ? "Alle \(CountWord.of(need)) \(word) geschafft" : "\(done == 1 ? "Eins" : done == 0 ? "Noch keins" : CountWord.of(done, start: true)) von \(CountWord.of(need)) \(word) geschafft"
        let extra: String = wr > 1 ? ", \(wr)\u{00A0}Bestwerte" : !days.isEmpty && st > 1 ? ", \(st)\u{00A0}Wochen am Stück" : ""
        return VStack(alignment: .leading, spacing: 4) {
            Text(days.isEmpty ? "Die Woche" : "Deine Woche").font(.body.weight(.semibold))
            Text(count + extra + ".").font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
            if !days.isEmpty {
                HStack(spacing: 0) {
                    ForEach(days) { d in
                        VStack(spacing: 5) {
                            HomeWeekDot(day: d)
                            Text(String(d.label.prefix(1))).font(.caption2.weight(d.today ? .bold : .regular))
                                .foregroundStyle(d.today ? Color.primary : Glow.sub)
                        }
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 12)
                .accessibilityHidden(true)
            }
        }
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            if !facts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fürs nächste Mal").font(.body.weight(.semibold))
                    Text(text ?? facts).font(.subheadline).foregroundStyle(Glow.sub).contentTransition(.opacity)
                    if byAI { Text("Von deinem iPhone formuliert").font(.caption).foregroundStyle(Glow.sub).padding(.top, 2) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .modifier(TileBack())
            }
            if let n = note {
                week(n)
            }
        }
        .task(id: node.str("sid") ?? "") {
            guard !facts.isEmpty else { return }
            let key = (node.str("sid") ?? "") + "|" + facts
            if let c = Self.cache[key] { text = c; byAI = true; return }
            if let r = await CeladoAI.rephrase(facts) {
                Self.cache[key] = r
                withAnimation(GlowMotion.swap) { text = r; byAI = true }
            }
        }
    }
}
