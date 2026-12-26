import SwiftUI

// Der Anfang: Laden, Anmelden, Einrichten, Einführung, Apple Health (Entwürfe G1 bis G7, Jonas 2026-12-25).
// Texte und Schritte der Einrichtung kommen aus index.html (renderWizard, renderGA), hier stehen nur die Ansichten dazu.

// MARK: - Laden

// Kurz ein Ladekreis. Meldet sich die Web-App nach 12 s nicht (Fehler beim Laden),
// gibt es eine Erklärung und „Neu laden“ statt eines endlosen Kreisels.
struct LoadingScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var slow = false
    var body: some View {
        ZStack {
            Glow.bg.ignoresSafeArea()
            if slow {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "celado lädt nicht.", meaning: "Prüf deine Internetverbindung und versuch es noch einmal.")
                    Button("Neu laden") { slow = false; engine.reload() }.buttonStyle(NowPrimaryStyle())
                }
                .padding(16).readableWidth()
            } else {
                ProgressView()
            }
        }
        .task(id: slow) {
            guard !slow else { return }
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if !engine.ready { withAnimation { slow = true } }
        }
    }
}

// MARK: - Anmelden (G1)

struct LoginScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var typing = -1        // Feld mit dem Cursor
    @State private var ticks: [Int: Int] = [:]

    var body: some View {
        let gate: UINode? = engine.gate
        let submit: UINode? = gate?.node("submit")
        let say: (String, String) = Self.say(title: gate?.str("title") ?? "", text: gate?.str("text") ?? "", button: submit?.str("label") ?? "")
        let fields: [UINode] = gate?.list("fields") ?? []
        // iPhone SE und große Schrift: Bild klein, sonst liegt das Passwortfeld unter der Tastatur (KI-Tester 2026-12-24)
        let small: Bool = UIScreen.main.bounds.height < 700 || typeSize >= .xxxLarge
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                // Beim Tippen auf kleinen Geräten ohne Bild: sonst liegen Passwort und Knopf unter der Tastatur
                if !(small && typing >= 0) {
                    Image(HomeSculpture.ganz.image(MuscleFigure.resolve(figure))).resizable().scaledToFit()
                        .frame(maxWidth: .infinity).frame(height: small ? 96 : 230)
                        .padding(.top, small ? 8 : 40)
                        .accessibilityHidden(true)
                }
                PageSay(fact: say.0, meaning: say.1)
                ForEach(Array(fields.enumerated()), id: \.offset) { i, f in
                    let last: Bool = i == fields.count - 1
                    FieldView(node: f.with(["label": ""]), last: last, enter: {
                        if !last { ticks[i + 1, default: 0] += 1 } else if let submit, !submit.bool("disabled") { engine.tap(submit.str("act")) }
                    }, tick: ticks[i] ?? 0, typing: { on in
                        if on { typing = i } else if typing == i { typing = -1 }
                    })
                        .padding(.horizontal, 18).frame(minHeight: 54)
                        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                if let msg = gate?.str("msg"), !msg.isEmpty {
                    Text(msg).font(.subheadline).foregroundStyle(.primary).padding(.horizontal, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let submit {
                    Button(submit.str("label") ?? "Weiter") { engine.tap(submit.str("act")) }
                        .buttonStyle(NowPrimaryStyle())
                        .disabled(submit.bool("disabled")).opacity(submit.bool("disabled") ? 0.5 : 1)
                        .id("submit")
                }
                VStack(spacing: 0) {
                    ForEach(Array((gate?.list("links") ?? []).enumerated()), id: \.offset) { _, l in
                        Button(l.str("label") ?? "") { engine.tap(l.str("act")) }.buttonStyle(PlainLinkStyle())
                    }
                }
                if submit?.str("label") == "Loslegen" {
                    SmallPrint("Ohne Anmeldung. Alles bleibt auf dem iPhone.").multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
                // Der Hinweis zum Datenschutz muss beim Anlegen des Kontos sichtbar bleiben
                if submit?.str("label") == "Konto anlegen", let t = gate?.str("text") { SmallPrint(t) }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .animation(.smooth, value: typing >= 0)
        // Erst wenn die Tastatur steht, sonst rechnet die Seite noch mit der vollen Höhe
        .task(id: typing) {
            guard typing >= 0 else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { withAnimation(.smooth) { proxy.scrollTo("submit", anchor: .bottom) } }
        }
        .background(Glow.bg.ignoresSafeArea())
        }
    }

    private static func say(title: String, text: String, button: String) -> (String, String) {
        switch button {
        case "Loslegen": return ("Schön, dass du da bist.", "Vier Fragen, dann steht dein Plan.")
        case "Konto anlegen": return ("Schön, dass du da bist.", "Dein Plan ist in drei Minuten fertig.")
        case "Anmelden": return ("Schön, dass du da bist.", text)
        case "Link senden": return ("Passwort vergessen?", text)
        default: return (SheetSay.fact(title.isEmpty ? "celado" : title), text)
        }
    }
}

// MARK: - Einrichten (G2 bis G5)

// Kopf eines Blatts: bei „Schritt 2 von 8“ dazu ein dünner Fortschritt
struct StepHead: View {
    let step: String
    let title: String
    let hint: String
    private var share: Double? {
        let n: [Double] = step.split(separator: " ").compactMap { Double($0) }
        guard step.hasPrefix("Schritt") || step.hasPrefix("Frage"), n.count == 2, n[1] > 0 else { return nil }
        return n[0] / n[1]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let share { MeterBar(share: share, height: 4).animation(.smooth, value: share).padding(.horizontal, 6).accessibilityHidden(true) }
            PageSay(fact: title, meaning: hint)
        }
    }
}

// Antworten: mit Bild als Kacheln, Wochentage als Kapseln, alles andere als Zeilen mit Haken
struct PickList: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(MuscleFigure.key) private var figure = "auto"

    var body: some View {
        let items: [UINode] = node.list("items")
        let days: Bool = items.first?.str("k")?.hasPrefix("wzd:") == true
        let shown: [UINode] = items.filter { picture($0) != nil }
        let rest: [UINode] = items.filter { picture($0) == nil }
        VStack(spacing: HomeTile.gap) {
            if days {
                HStack(spacing: 6) { ForEach(Array(items.enumerated()), id: \.offset) { _, i in day(i) } }
            } else {
                if !shown.isEmpty {
                    TileGrid { ForEach(Array(shown.enumerated()), id: \.offset) { _, i in tile(i) } }
                }
                if !rest.isEmpty {
                    if shown.isEmpty { rows(rest) } else {
                        ForEach(Array(rest.enumerated()), id: \.offset) { _, i in
                            Button(i.str("title") ?? "") { engine.tap(i.str("act")) }.buttonStyle(SoftButtonStyle())
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: items.map { $0.bool("on") })
    }

    private func picture(_ i: UINode) -> String? {
        let p: [String] = (i.str("k") ?? "").split(separator: ":").map(String.init)
        guard p.count == 2 else { return nil }
        let sex: String = MuscleFigure.resolve(figure)
        switch (p[0], p[1]) {
        case ("wzg", "muscle"), ("ga", "muscle"): return HomeSculpture.arm.image(sex)
        case ("wzg", "strength"), ("ga", "strength"): return "geraet_szstange"
        case ("wzg", "fat"), ("ga", "recomp"): return HomeSculpture.bauch.image(sex)
        case ("wzg", "fit"), ("ga", "fit"): return HomeTodayInfo.image("joggen")
        case ("wzg", "health"), ("ga", "health"): return HomeTodayInfo.image("yoga")
        case ("ga", "fat"): return HomeTodayInfo.image("rad")
        case ("wzp", "gym"): return "geraet_beinpresse"
        case ("wzp", "homedb"): return "geraet_kurzhanteln"
        case ("wzp", "homebw"): return HomeTodayInfo.image("yoga")
        case ("wzp", "out"): return HomeTodayInfo.image("wandern")
        case ("wzo", "bal"): return HomeSculpture.ganz.image(sex)
        case ("wzo", "lower"): return HomeSculpture.beine.image(sex)
        case ("wzo", "upper"): return HomeSculpture.brust.image(sex)
        case ("wzo", "arms"): return HomeSculpture.arm.image(sex)
        case ("wzo", "core"): return HomeSculpture.ruecken.image(sex)
        case ("gasp", let k) where k != "+" && k != "-": return HomeTodayInfo.image(k)
        default: return nil
        }
    }

    private func tile(_ i: UINode) -> some View {
        Button { engine.tap(i.str("act")) } label: {
            PictureTile(title: i.str("title") ?? "", sub: i.str("sub") ?? "", height: 100, selected: i.bool("on")) {
                Image(picture(i) ?? "").resizable().scaledToFit().padding(8)
            }
        }
        .buttonStyle(TilePress())
        .accessibilityAddTraits(i.bool("on") ? .isSelected : [])
    }

    private func day(_ i: UINode) -> some View {
        let on: Bool = i.bool("on")
        let name: String = i.str("title") ?? ""
        return Button { engine.tap(i.str("act")) } label: {
            Text(String(name.prefix(2))).font(.body.weight(.semibold)).fixedSize()
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(on ? Glow.ink : HomeTile.card, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TilePress())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // sieben Tage müssen nebeneinander passen
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func rows(_ list: [UINode]) -> some View {
        LineCard {
            ForEach(Array(list.enumerated()), id: \.offset) { n, i in
                if n > 0 { RowLine() }
                Button { engine.tap(i.str("act")) } label: {
                    LineRow(title: i.str("title") ?? "", sub: i.str("sub") ?? "") { PickMark(on: i.bool("on")) }
                }
                .buttonStyle(TilePress())
                .accessibilityAddTraits(i.bool("on") ? .isSelected : [])
            }
        }
    }
}

// „Dein Plan ist bereit“: die Trainingstage als Bildkacheln
struct TrainTiles: View {
    let node: UINode
    var body: some View {
        TileGrid {
            ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, i in
                PictureTile(title: i.str("title") ?? "", sub: i.str("sub") ?? "", height: 92) {
                    Image(TrainingPicture.image(i.str("title") ?? "")).resizable().scaledToFit().padding(8)
                }
            }
        }
    }
}

// MARK: - Einführung (G6)

struct GlowrepTour: View {
    let short: Bool
    let done: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @State private var page = 0
    @State private var days: [TourDay] = TourDay.sample   // Beispiele aus dem eigenen Plan, sonst Ganzkörper

    private struct Slide { let fact: String; let meaning: String; let art: Int }
    private let all: [Slide] = [
        Slide(fact: "Jeden Morgen ein Satz.", meaning: "Er sagt dir, was heute dran ist und warum.", art: 0),
        Slide(fact: "Ein Tipp je Satz.", meaning: "Gewicht anpassen, „Satz\u{00A0}fertig“ tippen, die Pause läuft von selbst.", art: 1),
        Slide(fact: "Du siehst, ob du stärker wirst.", meaning: "Trends zeigt jede Übung, dein Gewicht und deinen Schlaf.", art: 2),
        Slide(fact: "Dein Plan bleibt beweglich.", meaning: "Tippe ein Training an und verschiebe, tausche oder ändere es.", art: 3),
    ]
    private var slides: [Slide] { short ? Array(all.prefix(3)) : all }
    private var last: Bool { page == slides.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(Array(slides.enumerated()), id: \.offset) { i, s in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            PageSay(fact: s.fact, meaning: s.meaning)
                            TourArt(kind: s.art, active: page == i, days: days)
                                .padding(HomeTile.gap)
                                .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.radius + 6, style: .continuous))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Beispielbild")
                        }
                        .padding(.horizontal, 16).padding(.top, 40)
                        .readableWidth()
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 7) {
                ForEach(slides.indices, id: \.self) { i in
                    Capsule().fill(i == page ? Glow.ink : HomeTile.track).frame(width: i == page ? 20 : 7, height: 7)
                }
            }
            .animation(.snappy, value: page)
            .padding(.vertical, 16)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Seite \(page + 1) von \(slides.count)")
            VStack(spacing: 0) {
                Button(last ? "Los geht es" : "Weiter") { if last { done() } else { withAnimation { page += 1 } } }
                    .buttonStyle(NowPrimaryStyle())
                Button("Überspringen") { done() }.buttonStyle(PlainLinkStyle())
                    .opacity(last ? 0 : 1).disabled(last).accessibilityHidden(last)
            }
            .padding(.horizontal, 16).padding(.bottom, 4)
            .frame(maxWidth: 440)
        }
        .background(Glow.bg.ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: page)
        .task {
            let own: [TourDay] = TourDay.parse(await engine.json("GW_PLAN.base()"))
            if !own.isEmpty { days = own }
        }
    }
}

// Trainingstag für die Beispielbilder der Einführung
struct TourDay: Identifiable {
    let id: Int          // Wochentag, 0 = Sonntag
    let title: String
    static let sample: [TourDay] = [TourDay(id: 1, title: "Ganzkörper"), TourDay(id: 3, title: "Ganzkörper"), TourDay(id: 5, title: "Ganzkörper")]
    static func parse(_ v: Any?) -> [TourDay] {
        let list: [[String: Any]] = v as? [[String: Any]] ?? []
        let out: [TourDay] = list.compactMap { o in
            guard let t = o["title"] as? String, !t.isEmpty, let wd = (o["wd"] as? NSNumber)?.intValue else { return nil }
            return TourDay(id: wd, title: t.components(separatedBy: " · ").first ?? t)
        }
        return Array(out.prefix(3))
    }
}

// Vereinfachte Ausschnitte der echten Seiten mit Beispielwerten. Eine Bewegung beim Öffnen, danach ruhig.
struct TourArt: View {
    let kind: Int
    let active: Bool
    let days: [TourDay]
    @State private var p: Double = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        content
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .onAppear { play() }
            .onChange(of: active) { _, _ in play() }
    }

    private func play() {
        guard active else { p = 0; return }
        if still { p = 1 } else { withAnimation(.easeOut(duration: 1).delay(0.25)) { p = 1 } }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case 0: home
        case 1: set
        case 2: trend
        default: plan
        }
    }

    private var today: String { days.first?.title ?? "Ganzkörper" }

    private var home: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: "Heute \(today).", meaning: "Du bist gut erholt, trainiere wie geplant.", size: 21)
            HStack(spacing: HomeTile.gap) {
                PictureTile(title: today, sub: "Heute dran", height: 100) { Image(TrainingPicture.image(today)).resizable().scaledToFit().padding(8) }
                VStack(spacing: 12) {
                    Text("Tagesform").font(.subheadline).foregroundStyle(.secondary)
                    HomeFan(p: p, quarter: 3, color: Glow.ink).aspectRatio(1.85, contentMode: .fit)
                        .overlay(alignment: .bottom) { Text("Bereit").scaledFont(size: 20, weight: .semibold) }
                    Text("Warum?").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(TileBack())
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var set: some View {
        VStack(spacing: HomeTile.gap) {
            HStack(spacing: 8) {
                knob("minus")
                VStack(spacing: 0) {
                    ValueText(value: "42,5", unit: "kg", size: 38)
                    Text("Bankdrücken, Satz 2 von 3").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                knob("plus")
            }
            .modifier(TileBack())
            VStack(alignment: .leading, spacing: 10) {
                ValueText(value: "1:30", size: 26)
                Text("Pause").font(.subheadline).foregroundStyle(.secondary)
                MeterBar(share: p * 0.7)
            }
            .modifier(TileBack())
            Text("Satz fertig").font(.headline).foregroundStyle(Glow.onInk)
                .frame(maxWidth: .infinity, minHeight: 50).background(Glow.ink, in: Capsule())
        }
    }

    private func knob(_ s: String) -> some View {
        Image(systemName: s).font(.system(size: 18, weight: .medium)).foregroundStyle(Glow.ink)
            .frame(width: 46, height: 46).background(HomeTile.button, in: Circle())
    }

    private var trend: some View {
        VStack(spacing: HomeTile.gap) {
            VStack(alignment: .leading, spacing: 4) {
                ValueText(value: "+6", unit: "%")
                Text("stärker als vor vier Wochen").font(.subheadline).foregroundStyle(.secondary)
                MiniLine(values: [40, 41, 41, 43, 44, 46, 50]).frame(height: 60).padding(.top, 10)   // höher ragt die Karte auf dem iPhone SE unten heraus
                    .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * p + 6) } }
            }
            .modifier(TileBack())
            HStack(spacing: HomeTile.gap) {
                ValueTile(value: "7:20", unit: "h", label: "Schlaf") { MeterBar(share: p * 0.85, color: ScoreTile.color(.sleep)) }
                ValueTile(value: "78,4", unit: "kg", label: "Gewicht") { MeterBar(share: p * 0.6) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var plan: some View {
        LineCard {
            ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                if i > 0 { RowLine() }
                row(d.title, SportPick.long[d.id], TrainingPicture.image(d.title))
            }
        }
    }

    private func row(_ title: String, _ day: String, _ image: String) -> some View {
        HStack(spacing: 13) {
            RowPicture(name: image, size: 48)
            LineRow(title: title, sub: day) { Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary) }
        }
    }
}

// MARK: - Apple Health freigeben (G7)

// Einmalige Frage nach dem Einrichten bzw. beim ersten Start
struct HealthPrompt: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: "Darf celado deinen Schlaf sehen?", meaning: "Dann weiß es morgens, wie viel heute geht.").padding(.top, 40)
                LineCard {
                    LineRow(title: "Schlaf und Puls", sub: "Für Tagesform und Erholung", symbol: "moon")
                    RowLine()
                    LineRow(title: "Gewicht", sub: "Für die Kurve zu deinem Ziel, auch von deiner Waage", symbol: "scalemass")
                    RowLine()
                    LineRow(title: "Sport", sub: "Damit müde Beine zählen", symbol: "figure.run")
                }
                NoteTile(title: "Bleibt bei dir", text: "Schlaf und Puls verlassen das iPhone nicht. Deine Trainings schreibt celado in Health, damit sie für deine Ringe zählen.")
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
            .readableWidth()
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Button { busy = true; engine.healthAnswer(true) } label: {
                    if busy { ProgressView().tint(Glow.onInk) } else { Text("Apple Health verbinden") }
                }
                .buttonStyle(NowPrimaryStyle())
                Button("Später") { engine.healthAnswer(false) }.buttonStyle(PlainLinkStyle())
            }
            .disabled(busy)
            .padding(.horizontal, 16).padding(.top, 8)
            .frame(maxWidth: 440).frame(maxWidth: .infinity)
            .background(Glow.bg)
        }
        .background(Glow.bg.ignoresSafeArea())
        .interactiveDismissDisabled()
    }
}
