import SwiftUI

// Einrichtung (Jonas 2026-12-26, Entwurf 2a): Ziel, anderer Sport, passende Tage, Ort, dann steht der Plan.
// Das Gewicht kommt spätestens vor dem ersten Training. Den Plan baut index.html (GW_QUICK).

struct QuickStartHost: ViewModifier {
    @ObservedObject var engine: GlowrepEngine

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear.fullScreenCover(isPresented: Binding(get: { engine.quickOpen && !engine.gated }, set: { if !$0 { engine.quickOpen = false } })) {
                    QuickStart().environmentObject(engine)
                }
            }
            .background {
                Color.clear.sheet(isPresented: $engine.firstStart) { FirstStartSheet().environmentObject(engine) }
            }
    }
}

struct QuickPlan {
    struct Day: Identifiable {
        let id: String
        let wd: Int
        let title: String
        let ex: String
        let names: String
        let note: String       // „morgen ist Spiel“
        let minutes: Int
        let sport: String      // leer = Training
    }
    let split: String
    let minutes: Int           // echte Dauer der Trainings, gerundet
    let wanted: Int            // gewählte Zeit
    let days: [Day]            // die ganze Woche, Training und fester Sport
    let say: String            // „Dreimal Studio, zweimal Fußball.“
    var trainings: [Day] { days.filter { $0.sport.isEmpty } }

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any], let list = o["week"] as? [[String: Any]], !list.isEmpty else { return nil }
        split = o["split"] as? String ?? ""
        minutes = (o["min"] as? NSNumber)?.intValue ?? 45
        wanted = (o["want"] as? NSNumber)?.intValue ?? minutes
        say = o["say"] as? String ?? ""
        days = list.enumerated().map { i, d in
            let sport: String = d["sp"] as? String ?? ""
            return Day(id: sport.isEmpty ? d["k"] as? String ?? "" : "\(sport)-\(i)", wd: (d["wd"] as? NSNumber)?.intValue ?? 1, title: d["title"] as? String ?? "Training",
                ex: d["ex"] as? String ?? "", names: (d["names"] as? [String] ?? []).joined(separator: ", "),
                note: d["note"] as? String ?? "", minutes: (d["min"] as? NSNumber)?.intValue ?? 0, sport: sport)
        }
    }

    // „Dreimal pro Woche der ganze Körper, je 45 Minuten.“
    var line: String {
        if !say.isEmpty { return say }
        let often: String = ["", "Einmal", "Zweimal", "Dreimal", "Viermal", "Fünfmal", "Sechsmal"][min(max(trainings.count, 1), 6)]
        let what: String
        switch split {
        case "full": what = " der ganze Körper"
        case "ul": what = ", Ober- und Unterkörper im Wechsel"
        case "ppl": what = ", aufgeteilt in Drücken, Ziehen und Beine"
        default: what = ""
        }
        return "\(often) pro Woche\(what), je rund \(minutes)\u{00A0}Minuten."
    }
}

// Ein gewählter Sport in der Einrichtung
struct QuickSport: Identifiable, Equatable {
    // Hier gibt es Spiele. Bei Mannschaften ist das Wochenende meistens eins
    static let play: Set<String> = ["fussball", "handball", "basketball", "volleyball", "hockey", "tennis", "padel", "badminton"]
    static let team: Set<String> = ["fussball", "handball", "basketball", "volleyball", "hockey"]
    let id: String
    let name: String
    var days: Set<Int> = []
    var games: Set<Int> = []

    var sub: String {
        let d: [String] = SportPick.week.filter { days.contains($0) }.map { SportPick.short[$0] }
        guard d.count > 1 else { return d.first ?? "Ab und zu" }
        return d.dropLast().joined(separator: ", ") + " und " + d[d.count - 1]
    }
    var js: String {
        let list: [String] = days.sorted().map { "{wd:\($0),game:\(games.contains($0))}" }
        return "{k:\(jsString(id)),days:[\(list.joined(separator: ","))]}"
    }
}

struct QuickStart: View {
    private struct Option { let key: String; let title: String; let sub: String }
    private static let goals: [Option] = [
        Option(key: "muscle", title: "Muskeln aufbauen", sub: ""),
        Option(key: "fat", title: "Fett verlieren", sub: ""),
        Option(key: "both", title: "Beides", sub: "Aufbauen und etwas Fett verlieren"),
        Option(key: "strength", title: "Stärker werden", sub: ""),
        Option(key: "fit", title: "Fit bleiben", sub: "Kraft und Ausdauer"),
        Option(key: "health", title: "Gesund und beweglich", sub: "Rücken, Gelenke, Alltag")
    ]
    private static let places: [Option] = [
        Option(key: "gym", title: "Fitnessstudio", sub: "Geräte und Hanteln"),
        Option(key: "homedb", title: "Mit Hanteln", sub: "Zu Hause"),
        Option(key: "homebw", title: "Ohne Geräte", sub: "Zu Hause"),
        Option(key: "out", title: "Draußen", sub: "Park und Bank")
    ]
    private static let lengths = [20, 30, 45, 60, 75]
    private static let week = [1, 2, 3, 4, 5, 6, 0]
    private static let years: [(Int, String)] = [(1, "Neu"), (2, "Unter 1"), (3, "1 bis 3"), (4, "Über 3")]
    private static let last = 3

    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var step = 0
    @State private var goal = "muscle"
    @State private var days: Set<Int> = [1, 3, 5]
    @State private var minutes = 45
    @State private var place = "gym"
    @State private var plan: QuickPlan?
    @State private var busy = false
    @State private var failed = false
    @State private var picking = false
    @State private var backup: String?
    @State private var tour = false
    @ObservedObject private var prefs = SportPrefs.shared
    @State private var sports: [QuickSport] = []
    @State private var allSports = false
    @State private var level = 1
    @State private var asked = ""                // Sport, zu dem die Tage vorgeschlagen sind
    @State private var head = ""                 // „Mittwoch und Sonntag bleiben für Fußball frei.“
    @State private var why = ""
    @State private var marks: [Int: String] = [:]
    @State private var weight: QuickWeight?

    private var daysOK: Bool { days.count >= 2 && days.count <= 6 }

    var body: some View {
        ZStack {
            // Eins von beiden, nie übereinander: Sonst liest VoiceOver die Einrichtung unter der Einführung mit
            if tour { GlowrepTour(short: true) { engine.tourDone(); close() }.transition(.opacity) } else { questions.transition(.opacity) }
        }
        .overlay(alignment: .bottom) { ToastView(edge: .bottom).padding(.bottom, 24) }
        .interactiveDismissDisabled()
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { r in
            guard case .success(let url) = r else { return }
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url), let s = String(data: d, encoding: .utf8) { restore(s) }
            else { engine.receive(["type": "toast", "text": "Die Datei ließ sich nicht öffnen"]) }
        }
    }

    private var questions: some View {
        NavigationStack {
            SettingsPage {
                if let plan { result(plan) } else {
                    MeterBar(share: Double(step + 1) / Double(Self.last + 1), height: 4).animation(GlowMotion.swap, value: step).padding(.horizontal, 6).accessibilityHidden(true)
                    switch step {
                    case 0: goalStep
                    case 1: sportStep
                    case 2: dayStep
                    default: placeStep
                    }
                }
            }
            .glowStep(plan == nil ? step : 9)      // jede Frage beginnt oben
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Der Hauptknopf bleibt sichtbar: auf dem iPhone SE lag er unter dem Rand (2026-12-25)
                mainButton.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8).background { ButtonGround() }
            }
            .toolbar {
                if plan == nil {
                    if step > 0 {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { withAnimation(GlowMotion.swap) { step -= 1 } } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Zurück")
                        }
                    }
                    ToolbarItem(placement: .principal) { Text("\(step + 1) von \(Self.last + 1)").font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit() }
                }
            }
        }
    }

    @ViewBuilder private var mainButton: some View {
        if plan != nil {
            Button("Los geht es") { Task { await finish() } }.buttonStyle(NowPrimaryStyle())
        } else if step == 0 {
            Button("Weiter") { withAnimation(GlowMotion.swap) { step = 1 } }.buttonStyle(NowPrimaryStyle())
        } else if step == 1 {
            Button(sports.isEmpty ? "Kein anderer Sport" : "Weiter") { Task { await sportsDone() } }.buttonStyle(NowPrimaryStyle()).disabled(busy)
        } else if step == 2 {
            Button("Weiter") { withAnimation(GlowMotion.swap) { step = 3 } }
                .buttonStyle(NowPrimaryStyle()).disabled(!daysOK).opacity(daysOK ? 1 : 0.5)
        } else {
            Button { Task { await build() } } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView() }
                    Text("Plan zeigen")
                }
            }
            .buttonStyle(NowPrimaryStyle()).disabled(busy)
        }
    }

    // MARK: 1 Ziel

    @ViewBuilder private var goalStep: some View {
        PageSay(fact: "Was willst du erreichen?", meaning: "Du kannst es jederzeit ändern.")
        RowCard(data: Self.goals, id: \.key) { o in
            Button { goal = o.key } label: {
                HStack(spacing: 12) {
                    RowPicture(name: picture(o.key), size: 48)
                    LineRow(title: o.title, sub: o.sub) { PickMark(on: goal == o.key) }
                }
            }
            .buttonStyle(TilePress()).accessibilityAddTraits(goal == o.key ? .isSelected : [])
        }
        .sensoryFeedback(.selection, trigger: goal)
        Button("Sicherung einspielen") { picking = true }.buttonStyle(PlainLinkStyle())
    }

    // MARK: 2 Anderer Sport

    private var shownSports: [SportName] {
        let list: [SportName] = prefs.all
        guard !allSports else { return list }
        let on: Set<String> = Set(sports.map(\.id))
        return Array(list.prefix(8)) + list.dropFirst(8).filter { on.contains($0.id) }
    }

    @ViewBuilder private var sportStep: some View {
        PageSay(fact: "Machst du noch anderen Sport?", meaning: "Dann legt celado dein Training drumherum.")
        // Gewählte zuerst mit ihren Tagen: unter den Kacheln lägen sie auf kleinen iPhones außer Sicht
        ForEach(sports) { s in sportDays(s) }
        TileGrid {
            ForEach(shownSports) { s in
                let pick: QuickSport? = sports.first { $0.id == s.id }
                Button { withAnimation(GlowMotion.swap) { toggle(s) } } label: { SportTile(id: s.id, name: s.name, sub: pick?.sub ?? "", on: pick != nil) }
                    .buttonStyle(TilePress()).accessibilityAddTraits(pick != nil ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: sports.count)
        .task { if prefs.all.isEmpty { await prefs.load(engine) } }
        if !allSports, prefs.all.count > shownSports.count {
            Button("Alle \(prefs.all.count) zeigen") { withAnimation(GlowMotion.swap) { allSports = true } }.buttonStyle(PlainLinkStyle())
        }
    }

    @ViewBuilder private func sportDays(_ s: QuickSport) -> some View {
        HomeSectionTitle(text: "\(s.name): an welchen Tagen?")
        DayPills(on: s.days) { wd in edit(s.id) { x in
            if x.days.contains(wd) { x.days.remove(wd); x.games.remove(wd) } else {
                x.days.insert(wd)
                if QuickSport.team.contains(x.id), wd == 0 || wd == 6 { x.games.insert(wd) }
            }
        } }
        if s.days.isEmpty {
            SmallPrint("Ohne feste Tage zählt, was du wirklich machst.")
        } else if QuickSport.play.contains(s.id) {
            let list: [Int] = SportPick.week.filter { s.days.contains($0) }
            LineCard {
                ForEach(list, id: \.self) { wd in
                    if wd != list.first { RowLine() }
                    SwitchRow(title: "\(SportPick.long[wd]) ist ein Spiel", sub: s.games.contains(wd) ? "Am Tag davor keine schweren Beine" : "",
                              on: Binding(get: { s.games.contains(wd) }, set: { v in edit(s.id) { x in if v { x.games.insert(wd) } else { x.games.remove(wd) } } }))
                }
            }
        }
    }

    private func edit(_ id: String, _ change: (inout QuickSport) -> Void) {
        guard let i = sports.firstIndex(where: { $0.id == id }) else { return }
        change(&sports[i])
    }

    private func toggle(_ s: SportName) {
        if sports.contains(where: { $0.id == s.id }) { sports.removeAll { $0.id == s.id } } else { sports.insert(QuickSport(id: s.id, name: s.name), at: 0) }
    }

    // Sport merken, dann passende Tage vorschlagen. Selbst gewählte Tage bleiben, solange sich am Sport nichts ändert
    private func sportsDone() async {
        busy = true
        let list: String = "[" + sports.map(\.js).joined(separator: ",") + "]"
        _ = await engine.json("GW_QUICK.sports(\(list))")
        if sports.isEmpty { prefs.declineRest() }
        if list != asked {
            asked = list
            read(await engine.json("GW_QUICK.suggest(\(min(max(days.count, 2), 5)))"), days: true)
        }
        busy = false
        withAnimation(GlowMotion.swap) { step = 2 }
    }

    private func read(_ raw: Any?, days take: Bool = false) {
        guard let o = raw as? [String: Any] else { return }
        head = o["head"] as? String ?? ""
        why = o["why"] as? String ?? ""
        var m: [Int: String] = [:]
        for (k, v) in o["marks"] as? [String: String] ?? [:] { if let wd = Int(k) { m[wd] = v } }
        marks = m
        if take, let d = o["days"] as? [NSNumber], d.count >= 2 { days = Set(d.map(\.intValue)) }
    }

    // MARK: 3 Tage und Zeit

    private var dayHint: String {
        if days.count < 2 { return "Wähle mindestens zwei Tage." }
        if days.count > 6 { return "Ein Tag in der Woche ist zum Ausruhen da." }
        return days.count <= 4 ? "Jeder Muskel kommt jedes Mal dran." : "Die Muskeln wechseln sich ab."   // wie bkSplit
    }

    @ViewBuilder private var dayStep: some View {
        PageSay(fact: head.isEmpty ? "Wann hast du Zeit?" : "Diese Tage passen zu dir.", meaning: marks.isEmpty ? "Drei Tage reichen für den Anfang." : head)
        HStack(spacing: 6) { ForEach(Self.week, id: \.self) { day($0) } }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // sieben Tage müssen nebeneinander passen
            .sensoryFeedback(.selection, trigger: days)
            .onChange(of: days) { _, d in
                let list: String = d.sorted().map(String.init).joined(separator: ",")
                Task { read(await engine.json("GW_QUICK.explain([\(list)])")) }
            }
        BigStepper(value: "\(minutes)" + (minutes == 75 ? "+" : ""), label: "Minuten pro Training",
                   less: minutes == Self.lengths.first ? nil : { move(-1) }, more: minutes == Self.lengths.last ? nil : { move(1) })
        VStack(alignment: .leading, spacing: 10) {
            Text("Wie viele Jahre trainierst du schon?").font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 6) { ForEach(Self.years, id: \.0) { year($0.0, $0.1) } }
        }
        .modifier(TileBack())
        .sensoryFeedback(.selection, trigger: level)
        NoteTile(title: daysOK && !why.isEmpty ? "Warum diese Tage?" : "\(days.count) \(days.count == 1 ? "Tag" : "Tage") pro Woche", text: daysOK && !why.isEmpty ? why : dayHint)
    }

    private func year(_ v: Int, _ title: String) -> some View {
        Button { level = v } label: {
            Text(title).font(.subheadline.weight(level == v ? .semibold : .regular)).fixedSize()
                .foregroundStyle(level == v ? Glow.onInk : Color.primary)
                .padding(.horizontal, 13).frame(minHeight: 44)
                .background(level == v ? Glow.ink : HomeTile.tray, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(TilePress()).accessibilityLabel(v == 1 ? "Ganz neu" : v == 2 ? "Unter einem Jahr" : title + " Jahre").accessibilityAddTraits(level == v ? .isSelected : [])
    }

    private func move(_ by: Int) {
        let i: Int = (Self.lengths.firstIndex(of: minutes) ?? 2) + by
        if Self.lengths.indices.contains(i) { minutes = Self.lengths[i] }
    }

    // Muss bei 11 pt in 44 pt passen, sonst steht dort „Sport“
    private static func fits(_ s: String) -> Bool {
        (s as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 11, weight: .medium)]).width <= 42
    }

    private func day(_ wd: Int) -> some View {
        let on: Bool = days.contains(wd)
        let name: String = CalendarSettings.dayName(wd)
        return Button { if on { days.remove(wd) } else { days.insert(wd) } } label: {
            VStack(spacing: 2) {
                Text(String(name.prefix(2))).font(.body.weight(.semibold)).fixedSize()
                if let m = marks[wd] { Text(Self.fits(m) ? m : "Sport").font(.system(size: 11, weight: .medium)).fixedSize() }
            }
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(on ? Glow.ink : HomeTile.card, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TilePress()).accessibilityLabel(name + (marks[wd].map { ", " + $0 } ?? "")).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 4 Ort

    @ViewBuilder private var placeStep: some View {
        PageSay(fact: "Wo trainierst du?", meaning: "Danach steht dein Plan.")
        TileGrid { ForEach(Self.places, id: \.key) { tile($0, on: place == $0.key) { place = $1 } } }
            .sensoryFeedback(.selection, trigger: place)
        if failed { SmallPrint("Der Plan ließ sich gerade nicht erstellen. Versuch es noch einmal.") }
    }

    private func tile(_ o: Option, on: Bool, pick: @escaping (Option, String) -> Void) -> some View {
        Button { pick(o, o.key) } label: {
            PictureTile(title: o.title, sub: o.sub, height: 84, selected: on) {
                Image(picture(o.key)).resizable().scaledToFit().padding(8)
            }
        }
        .buttonStyle(TilePress()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func picture(_ key: String) -> String {
        let sex: String = MuscleFigure.resolve(figure)
        switch key {
        case "muscle": return HomeSculpture.arm.image(sex)
        case "fat": return HomeSculpture.bauch.image(sex)
        case "both": return HomeSculpture.ganz.image(sex)
        case "strength": return "geraet_szstange"
        case "fit": return HomeTodayInfo.image("joggen")
        case "gym": return "geraet_latzug"
        case "homedb": return "geraet_kurzhanteln"
        case "out": return HomeTodayInfo.image("wandern")
        default: return HomeTodayInfo.image("yoga")
        }
    }

    private func build() async {
        busy = true
        failed = false
        let list: String = days.sorted().map(String.init).joined(separator: ",")
        let raw = await engine.json("GW_QUICK.save({goal:\(jsString(goal)),days:[\(list)],min:\(minutes),place:\(jsString(place)),exp:\(level)})")
        weight = QuickWeight(await engine.json("GW_QUICK.goal()"))
        busy = false
        guard let p = QuickPlan(raw) else { failed = true; return }
        withAnimation(GlowMotion.swap) { plan = p }
    }

    // MARK: Ergebnis

    @ViewBuilder private func result(_ p: QuickPlan) -> some View {
        PageSay(fact: "Dein Plan steht.", meaning: p.line)
        if p.minutes + 10 <= p.wanted { SmallPrint("Am Anfang reichen weniger Sätze. Mit der Zeit werden es mehr.") }
        RowCard(p.days) { d in
            if d.sport.isEmpty {
                NavigationLink { QuickDayPage(day: d).environmentObject(engine) } label: {
                    dayRow {
                        ExercisePicture(ex: d.ex)
                        LineRow(title: CalendarSettings.dayName(d.wd), sub: daySub(d), chevron: true) { long(d.minutes) }
                    }
                }
                .buttonStyle(TilePress())
            } else {
                dayRow {
                    RowPicture(name: HomeTodayInfo.image(d.sport))
                    LineRow(title: CalendarSettings.dayName(d.wd), sub: daySub(d)) { long(d.minutes) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        LineCard {
            if let w = weight {
                PageRow(title: w.title, sub: w.sub, symbol: "scalemass") { QuickWeightPage(weight: $weight).environmentObject(engine) }
                RowLine()
            }
            PageRow(title: "Tut dir etwas weh?", sub: "Dann kommen passende Reha-Übungen dazu", symbol: "cross") { RehaSettings() }
        }
        Button("Etwas ändern") { withAnimation(GlowMotion.swap) { plan = nil; step = 0 } }
        .buttonStyle(PlainLinkStyle())
    }

    // Sehr große Schrift: Bild darüber, Dauer im Text darunter. Daneben blieb für „Donnerstag“ kein Platz.
    @ViewBuilder private func dayRow<V: View>(@ViewBuilder _ row: () -> V) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0, content: row).padding(.top, 13)
        } else {
            HStack(spacing: 12, content: row)
        }
    }

    private func daySub(_ d: QuickPlan.Day) -> String {
        let text: String = d.note.isEmpty ? d.title : "\(d.title), \(d.note)"
        return typeSize.isAccessibilitySize ? "\(text), \(d.minutes)\u{00A0}min" : text
    }

    @ViewBuilder private func long(_ minutes: Int) -> some View {
        if !typeSize.isAccessibilitySize {
            Text("\(minutes)\u{00A0}min").font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit().fixedSize()
        }
    }

    // Die Einführung läuft gleich hier weiter. Als eigene Ansicht danach blitzte dazwischen kurz Home auf.
    private func finish() async {
        let open: Bool = await engine.json("!S.profile.tour&&!localStorage.getItem('glowrep.tour.'+DB.uid)") as? Bool ?? false
        if open { withAnimation(GlowMotion.swap) { tour = true } } else { close() }
    }

    private func close() {
        engine.js("GW_QUICK.close()")
        engine.quickOpen = false
    }

    // Neues iPhone ohne Backup, aber mit Sicherungsdatei: Fragen überspringen, wenn ein Plan darin steht
    private func restore(_ text: String) {
        engine.js("importBackup(new Blob([\(jsString(text))]))")
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            if await engine.json("!needsSetup()") as? Bool == true { close() }
        }
    }
}

// Zielgewicht nach der Einrichtung (GW_QUICK.goal), nur wenn das Ziel Fett verlieren heißt
struct QuickWeight: Equatable {
    var now: Double?
    var goal: Double?
    var weeks: Int?
    var rate = 0.5       // Prozent pro Woche

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any] else { return nil }
        now = (o["kg"] as? NSNumber)?.doubleValue
        goal = (o["to"] as? NSNumber)?.doubleValue
        weeks = (o["weeks"] as? NSNumber)?.intValue
        rate = (o["rate"] as? NSNumber)?.doubleValue ?? 0.5
    }
    var title: String { goal.map { "Zielgewicht \(ProfileEditor.fmt($0))\u{00A0}kg" } ?? "Zielgewicht" }
    var sub: String {
        guard let now else { return "Trag dein Gewicht ein, dann rechnet celado es aus" }
        let a: String = "Heute \(ProfileEditor.fmt(now))\u{00A0}kg"
        return weeks.map { "\(a), rund \($0)\u{00A0}\($0 == 1 ? "Woche" : "Wochen")" } ?? a
    }
    // Vorschlag wie bwGoalFrom: 13 Wochen im gewählten Tempo, auf halbe Kilo
    func suggest(_ kg: Double) -> Double { (kg * (1 - rate / 100 * 13) * 2).rounded() / 2 }
}

struct QuickWeightPage: View {
    @Binding var weight: QuickWeight?
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var kg = "75"
    @State private var goal = ""
    @State private var own = false          // Ziel selbst gewählt, dann rechnet celado es nicht mehr mit
    @State private var health = false

    private func value(_ s: String) -> Double? {
        guard let n = ProfileEditor.num(s), n >= 30, n <= 250 else { return nil }
        return (n * 10).rounded() / 10
    }
    private var ok: Bool { value(kg) != nil && value(goal) != nil }

    var body: some View {
        SettingsPage {
            PageSay(fact: "Wo willst du hin?", meaning: "Ein Ziel in kleinen Schritten hält am längsten.")
            HomeSectionTitle(text: "Was wiegst du heute?")
            BigStepper(value: kg, label: health ? "kg, aus Apple Health" : "kg", less: { setNow(-1) }, more: { setNow(1) },
                       typed: Binding(get: { kg }, set: { typeNow($0) }), field: "Gewicht heute in Kilogramm")
            HomeSectionTitle(text: "Zielgewicht")
            BigStepper(value: goal, label: "kg", less: { setGoal(-0.5) }, more: { setGoal(0.5) },
                       typed: Binding(get: { goal }, set: { if $0 != goal { goal = $0; own = true } }), field: "Zielgewicht in Kilogramm")
            if !ok { SmallPrint("Bitte Werte zwischen 30 und 250\u{00A0}kg eingeben, zum Beispiel 72,5.") }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Übernehmen") { Task { await save() } }.buttonStyle(NowPrimaryStyle())
                .disabled(!ok).opacity(ok ? 1 : 0.5)
                .padding(.horizontal, 16).padding(.vertical, 8).background { ButtonGround() }.modifier(HideWhileTyping())
        }
        .modifier(KeyboardDone())
        .task { await load() }
    }

    private func propose() {
        if !own, let n = value(kg), let w = weight { goal = ProfileEditor.fmt(w.suggest(n)) }
    }
    private func setNow(_ by: Double) {
        kg = ProfileEditor.fmt(min(250, max(30, (value(kg) ?? 75).rounded() + by)))
        health = false
        propose()
    }
    private func typeNow(_ s: String) {
        guard s != kg else { return }
        kg = s
        health = false
        propose()
    }
    private func setGoal(_ by: Double) {
        goal = ProfileEditor.fmt(min(250, max(30, (value(goal) ?? 75) + by)))
        own = true
    }
    private func load() async {
        if let n = weight?.now { kg = ProfileEditor.fmt(n) }
        else if let h = await GlowrepCoach.shared.bodyMass(), h.1 >= 30, h.1 <= 250 { kg = ProfileEditor.fmt((h.1 * 10).rounded() / 10); health = true }
        if let g = weight?.goal { goal = ProfileEditor.fmt(g); own = true } else { propose() }
    }
    private func save() async {
        guard let a = value(kg), let b = value(goal) else { return }
        weight = QuickWeight(await engine.json("GW_QUICK.weight(\(a),\(b),\(health))")) ?? weight
        dismiss()
    }
}

// Ein Tag des neuen Plans: alle Übungen zum Nachsehen
struct QuickDayPage: View {
    struct Row: Identifiable { let id: String; let name: String; let sets: String }
    let day: QuickPlan.Day
    @EnvironmentObject var engine: GlowrepEngine
    @State private var rows: [Row] = []

    var body: some View {
        SettingsPage {
            PageSay(fact: CalendarSettings.dayName(day.wd) + ".", meaning: day.title + ".")
            if !rows.isEmpty {
                RowCard(rows) { r in
                    HStack(spacing: 12) {
                        ExercisePicture(ex: r.id)
                        LineRow(title: r.name, sub: r.sets)
                    }
                }
            }
            SmallPrint("Übungen tauschst du später im Plan oder direkt im Training.")
        }
        .task {
            let expr = "((S.profile.myPlan.days[\(jsString(day.id))]||{}).items||[]).filter(function(i){return EX[i.ex];}).map(function(i){return [i.ex,EX[i.ex].n,i.type==='cardio'?'':i.sets+' × '+i.reps+(i.type==='iso'?' Sekunden':'')];})"
            let raw: [[String]] = await engine.json(expr) as? [[String]] ?? []
            rows = raw.map { Row(id: $0[0], name: $0[1], sets: $0[2]) }
        }
    }
}

// Große Zahl mit Minus und Plus. Halten zählt weiter.
struct BigStepper: View {
    let value: String
    let label: String
    let less: (() -> Void)?
    let more: (() -> Void)?
    var typed: Binding<String>? = nil     // Zahl auch zum Eintippen
    var field = ""                        // Name des Felds für VoiceOver

    var body: some View {
        HStack(spacing: 8) {
            knob("minus", "Weniger", less)
            VStack(spacing: 0) {
                if let typed {
                    TextField("–", text: typed).scaledFont(size: 40, weight: .semibold).monospacedDigit()
                        .multilineTextAlignment(.center).keyboardType(.decimalPad).selectsAllOnFocus()
                        .accessibilityLabel(field)
                } else {
                    Text(value).scaledFont(size: 40, weight: .semibold).monospacedDigit().contentTransition(.numericText())
                }
                Text(label).font(.subheadline).foregroundStyle(Glow.sub).multilineTextAlignment(.center)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: typed == nil ? .combine : .contain)
            knob("plus", "Mehr", more)
        }
        .animation(GlowMotion.swap, value: value)
        .sensoryFeedback(.selection, trigger: value)
        .modifier(TileBack())
    }

    private func knob(_ symbol: String, _ name: String, _ action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Glow.ink)
                .frame(width: 48, height: 48).background(HomeTile.tray, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(TilePress()).buttonRepeatBehavior(.enabled)
        .disabled(action == nil).opacity(action == nil ? 0.35 : 1).accessibilityLabel(name)
    }
}

// MARK: - Vor dem ersten Training (B5)

struct FirstStartSheet: View {
    private static let levels: [(Int, String)] = [(1, "Ganz neu"), (2, "Ein paar Monate"), (3, "1 bis 3 Jahre"), (4, "Länger als 3 Jahre")]
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var level = 1
    @State private var kg: Double = 75
    @State private var fromHealth = false
    @State private var text = "75"
    @State private var known = false        // Erfahrung kam schon in der Einrichtung

    // Eingetippt: nur ein Wert zwischen 30 und 250 zählt
    private var typed: Double? {
        guard let n = ProfileEditor.num(text), n >= 30, n <= 250 else { return nil }
        return (n * 10).rounded() / 10
    }

    var body: some View {
        NavigationStack {
            SettingsPage {
                PageSay(fact: "Wie schwer fangen wir an?", meaning: known ? "Dein Gewicht, dann schlägt celado passende Hanteln vor." : "Zwei Angaben, dann schlägt celado Gewichte vor.")
                // Das Gewicht zuerst: Auf dem iPhone SE lag die Frage unter dem Knopf, und die 75 kg galten ungesehen
                HomeSectionTitle(text: "Was wiegst du?")
                BigStepper(value: text, label: fromHealth ? "kg, aus Apple Health" : "kg",
                           less: kg <= 30 ? nil : { step(-1) }, more: kg >= 250 ? nil : { step(1) },
                           typed: Binding(get: { text }, set: { type($0) }), field: "Gewicht in Kilogramm")
                if typed == nil { SmallPrint("Bitte ein Gewicht zwischen 30 und 250\u{00A0}kg eingeben, zum Beispiel 72,5.") }
                if !known {
                HomeSectionTitle(text: "Hast du schon mit Gewichten trainiert?").padding(.top, 8)
                LineCard {
                    ForEach(Self.levels, id: \.0) { l in
                        if l.0 > 1 { RowLine() }
                        Button { level = l.0 } label: { LineRow(title: l.1) { PickMark(on: level == l.0) } }
                            .buttonStyle(TilePress()).accessibilityAddTraits(level == l.0 ? .isSelected : [])
                    }
                }
                .sensoryFeedback(.selection, trigger: level)
                }
                Button("Ohne Vorschlag starten") { start("GW_QUICK.first(0,null)") }.buttonStyle(PlainLinkStyle())
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Training starten") { start("GW_QUICK.first(\(known ? 0 : level),\(kg),\(fromHealth))") }.buttonStyle(NowPrimaryStyle())
                    .disabled(typed == nil).opacity(typed == nil ? 0.5 : 1)
                    .padding(.horizontal, 16).padding(.vertical, 8).background { ButtonGround() }.modifier(HideWhileTyping())
            }
            .toolbar { SheetClose { dismiss() } }
            .modifier(KeyboardDone())
        }
        .presentationDragIndicator(.visible)
        .task { await load() }
    }

    private func step(_ by: Double) {
        kg = min(250, max(30, kg.rounded() + by))
        text = ProfileEditor.fmt(kg)
        fromHealth = false
    }

    private func type(_ s: String) {
        guard s != text else { return }
        text = s
        if let n = typed { kg = n; fromHealth = false }
    }

    private func load() async {
        known = await engine.json("!!(S.profile.quick||{}).xp") as? Bool ?? false
        if let w = (await engine.json("num(bwNow())") as? NSNumber)?.doubleValue, w >= 30, w <= 250 { kg = w }
        else if let h = await coach.bodyMass(), h.1 >= 30, h.1 <= 250 { kg = (h.1 * 10).rounded() / 10; fromHealth = true }
        text = ProfileEditor.fmt(kg)
    }

    // Erst das Blatt schließen, dann starten: das Training öffnet sein eigenes Vollbild
    private func start(_ js: String) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { engine.js(js) }
    }
}
