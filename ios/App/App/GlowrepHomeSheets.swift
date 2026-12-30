import SwiftUI

// Blätter der Home-Seite im selben Aufbau wie Home: Satz, Kacheln, Zeilen (Entwurf celado/alle-seiten, Teil B)

// MARK: - Warum? Worauf die Tagesform beruht

struct NowWhySheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject var train: HomeTraining
    @ObservedObject var state: NowState
    @ObservedObject private var coach = GlowrepCoach.shared
    @ObservedObject private var theme = GlowTheme.shared
    @StateObject private var muscles = MuscleRecoveryData()
    @Environment(\.dismiss) private var dismiss
    @State private var feel = false
    @State private var height: PresentationDetent = .medium

    private struct Row: Identifiable { let id: String; let symbol: String; let title: String; let text: String; let value: String }

    private var stufe: TagesStufe? { TagesStufe.from(coach.today) }

    private var fact: String {
        switch stufe {
        case .vollekraft?: return "Volle Kraft."
        case .bereit?: return "Bereit, nicht volle Kraft."
        case .locker?: return "Heute lieber locker."
        case .schonen?: return "Heute lieber schonen."
        case nil: return "Noch offen."
        }
    }

    // Schwächster und stärkster Wert in Worten, passend zu den Zeilen darunter
    private var meaning: String {
        guard let t = coach.today, stufe != nil else { return "Für heute fehlen noch Werte." }
        var parts: [String] = []
        if let v = t.recovery.value {
            parts.append(v >= 67 ? "Deine Erholung ist gut." : v >= 34 ? "Deine Erholung ist mittel." : "Deine Erholung ist niedrig.")
        }
        if let n = t.night, n.asleep >= 60 {
            let gap: Double = t.sleepNeed - n.asleep
            parts.append(gap < 15 ? "Schlaf hattest du genug." : "Beim Schlaf \(gap < 45 ? "fehlt eine halbe Stunde" : "fehlen \(CoachMath.hm(gap))").")
        }
        return parts.joined(separator: " ")
    }

    private var rows: [Row] {
        guard let t = coach.today else { return [] }
        var r: [Row] = []
        if let v = t.recovery.value {
            let sub: String = t.recovery.estimated ? "Geschätzt aus deinen Antworten" : t.recovery.noHRV ? "Vorläufig, aus Ruhepuls und Schlaf" : t.recovery.provisional ? "Vorläufig, die HRV fehlt noch" : t.recovery.driver.isEmpty ? t.recovery.word : t.recovery.driver
            r.append(Row(id: "rec", symbol: "heart", title: "Erholung", text: sub, value: "\(v)\u{00A0}%"))
        }
        if let n = t.night, n.asleep >= 60 {
            r.append(Row(id: "sleep", symbol: "moon", title: "Schlaf",
                         text: (n.manual ? "Von dir geschätzt, " : "") + "Bedarf \(CoachMath.hm(t.sleepNeed))", value: CoachMath.hm(n.asleep)))
        } else {
            r.append(Row(id: "sleep", symbol: "moon", title: "Schlaf", text: "Letzte Nacht nicht gemessen", value: "–"))
        }
        if let last = t.path.last, t.path.count >= 2 {
            let sub: String = last.state == 1 ? "Mehr als gewohnt" : last.state == -1 ? "Weniger als gewohnt" : "Wie gewohnt"
            r.append(Row(id: "load", symbol: "flame", title: "Belastung der Woche", text: sub, value: ""))
        }
        if muscles.anyTrained {
            r.append(Row(id: "mus", symbol: "figure.strengthtraining.traditional", title: "Muskeln", text: muscles.waitText ?? muscles.readyText, value: ""))
        }
        if let w = state.wegWhy {
            r.append(Row(id: "weg", symbol: "flag", title: "Dein Weg", text: w, value: ""))
        }
        return r
    }

    private var canEase: Bool {
        train.dayKey != nil && train.adj == nil && !train.eased && train.started == nil && train.finished == nil && coach.today?.level == 0
    }

    private var verdict: String? {
        switch coach.today?.level {
        case .some(2): return "Du bist gut erholt. 5 % mehr Startgewicht ist drin."
        case .some(1): return "Trainier wie geplant."
        // Rat statt Behauptung: gekürzt wird erst auf Tipp (KI-Tester 2026-12-24)
        case .some(0):
            if train.adj == 0 { return "Schon angepasst: ein Satz weniger und etwa 10 % weniger Gewicht." }
            return canEase ? "Ein Satz weniger und etwa 10 % weniger Gewicht täten dir heute gut." : "Lass es heute ruhig angehen."
        case .some(-1): return "Es gibt zu viele Warnzeichen. Mach heute lieber Pause."
        default: return nil
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if state.whyNight { tips }
                    if !state.whyNight || stufe != nil { form }
                    if !rows.isEmpty || coach.today != nil { list }
                    if let v = verdict {
                        NoteTile(title: train.dayKey != nil ? "Das heißt für \(train.title ?? "dein Training")" : "Das heißt für heute", text: v)
                    }
                    if canEase { Button("Heute leichter trainieren", action: ease).buttonStyle(NowPrimaryStyle()).padding(.top, 6) }
                    moves
                    SmallPrint("celado leitet das mit festen Regeln aus diesen Werten ab. Die Apple-KI formuliert den Satz auf Home höchstens um und erfindet keine Zahlen.")
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
            .navigationDestination(isPresented: $feel) { FeelSheet(pushed: true).environmentObject(engine) }
        }
        .presentationDetents([.medium, .large], selection: $height)
        .onChange(of: feel) { _, on in if on { height = .large } }
        .task { await muscles.load(engine) }
    }

    private func ease() {
        engine.js("setDayAdj(0)")
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            await train.load(engine, force: true)
        }
    }

    @ViewBuilder private var tips: some View {
        PageSay(fact: "Gut einschlafen.", meaning: "Das hilft heute Abend am meisten.")
        RowCard(data: SleepTips.all, id: \.title) { t in LineRow(title: t.title, sub: t.text, symbol: t.symbol) { EmptyView() } }
    }

    @ViewBuilder private var form: some View {
        PageSay(fact: fact, meaning: meaning)
        VStack(spacing: 14) {
            HomeFan(p: 1, quarter: stufe.map { $0.rawValue + 1 }, color: theme.day)
                .aspectRatio(1.85, contentMode: .fit)
                .frame(maxWidth: 270)
                .overlay(alignment: .bottom) {
                    Text(stufe?.word ?? "Offen").scaledFont(size: 28, weight: .semibold)
                        .foregroundStyle(stufe == nil ? Glow.sub : Color.primary)
                        .minimumScaleFactor(0.7).frame(maxWidth: 170)
                }
            // Bei großer Schrift steht nur das Wort im Bogen
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(TagesStufe.allCases, id: \.rawValue) { s in
                        Text(s.word).font(.footnote.weight(s == stufe ? .bold : .regular))
                            .foregroundStyle(s == stufe ? Color.primary : Glow.sub).fixedSize()
                        if s != .vollekraft { Spacer(minLength: 6) }
                    }
                }
                Color.clear.frame(height: 0)
            }
        }
        .frame(maxWidth: .infinity)
        .modifier(TileBack())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tagesform: \(stufe?.word ?? "noch offen"). Die Stufen sind Schonen, Locker, Bereit und Volle Kraft.")
    }

    private var list: some View {
        LineCard {
            ForEach(rows) { r in
                LineRow(title: r.title, sub: r.text, symbol: r.symbol) {
                    if !r.value.isEmpty { Text(r.value).monospacedDigit().fixedSize() }
                }
                .accessibilityElement(children: .combine)
                RowLine()
            }
            // Bleibender Weg zur Befinden-Frage, auch wenn Home sie nicht stellt
            Button { feel = true } label: {
                LineRow(title: "Dein Befinden", sub: coach.today?.feel == nil ? "Zählt mit, wenn du es einträgst" : "Zum Ändern antippen", symbol: "person", chevron: true) {
                    Text(coach.today?.feel?.title ?? "Eintragen").fixedSize()
                }
            }
            .buttonStyle(TilePress())
        }
    }

    // Was die Tagesform hebt und was sie senkt (aus den Hinweisen der Nacht und dem Befinden)
    @ViewBuilder private var moves: some View {
        let list: [CoachChip] = (coach.today?.chips ?? []).filter { $0.tone != 0 }
        if !list.isEmpty {
            HomeSectionTitle(text: "Hebt und senkt")
            RowCard(data: list, id: \.id) { c in
                LineRow(title: c.text) { EffectBar(effect: c.tone > 0 ? 0.6 : -0.6) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(c.text), \(c.tone > 0 ? "hebt" : "senkt") die Tagesform")
            }
        }
    }
}

// MARK: - Was passt heute nicht?

struct NowAdjustSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject var train: HomeTraining
    @ObservedObject var week: HomeWeek
    let start: () -> Void
    @ObservedObject private var coach = GlowrepCoach.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    private enum Page: Hashable { case muscles, order, mini, move, phase }
    @State private var page: Page?         // geht im selben Blatt weiter, nie als zweites Blatt darüber
    @State private var height: PresentationDetent = .medium
    @State private var shorter = false     // Auswahl 10, 20 oder 30 Minuten
    @State private var time = 20
    @State private var days: [PlanDay] = []

    // Nur eine laufende Ausnahme sperrt den Tag, ein geplanter Urlaub nicht (Rundgang 2026-12-26)
    private var free: Bool { train.phase?.active != true }
    private var today: PlanDay? { days.first { $0.today && !$0.locked && $0.key != nil } }

    var body: some View {
        NavigationStack {
            ScrollViewReader { roll in
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Was passt heute nicht?", meaning: "Dein Plan bleibt, celado ändert nur heute.")
                    HomeTileRow {
                        tile("Weniger Zeit", train.mini ? "Ab 10\u{00A0}min" : "20 oder 30\u{00A0}min", .object("geraet_kurzhanteln"), on: shorter || train.adj == 3 || train.adj == 4) {
                            time = train.mini ? 10 : 20
                            withAnimation(GlowMotion.swap) { shorter.toggle() }
                        }
                        tile("Andere Muskeln", "Du wählst selbst", .object(HomeSculpture.ruecken.image(MuscleFigure.resolve(figure)))) { page = .muscles }
                    }
                    if shorter {
                        timePick.id("zeit").transition(.opacity)
                    }
                    HomeTileRow {
                        tile("Lieber Sport", "Statt Training", .object("sport_joggen")) {
                            later { engine.js("(function(){try{S.selDate=today();openAct(null,'day',true);}catch(e){}})()") }
                        }
                        tile("Es tut etwas weh", "Übungen tauschen", .object("sport_yoga")) { later { CeladoRoute.shared.go(.pain) } }
                    }
                    LineCard {
                        if train.flow != nil {
                            OpenRow(title: "Andere Reihenfolge", sub: "Was du heute zuerst machst", symbol: "arrow.up.arrow.down") { page = .order }
                            RowLine()
                        }
                        OpenRow(title: "Ich bin platt", sub: train.adj == 0 ? "Ist für heute eingestellt" : "Ein Satz weniger, etwa 10 % leichter", symbol: "battery.25percent", action: tired)
                        if free, today != nil {
                            RowLine()
                            OpenRow(title: "Auf einen anderen Tag", sub: "Du wählst Tag und Uhrzeit", symbol: "arrow.left.arrow.right") { page = .move }
                            RowLine()
                            OpenRow(title: "Heute ausruhen", sub: "Das Training fällt nur heute aus", symbol: "moon") {
                                apply { engine.js("GW_PLAN.skip(today())") }
                            }
                        }
                        RowLine()
                        OpenRow(title: free ? "Länger weg oder krank" : "Programm ändern", sub: "Urlaub, unterwegs, krank, verletzt", symbol: "sun.max") { page = .phase }
                    }
                    if train.adj != nil || train.eased {
                        Button("Doch wie geplant trainieren") { apply { engine.js(train.adj != nil ? "setDayAdj(null)" : "GW_ENDUR.unease()") } }
                            .buttonStyle(SoftButtonStyle()).padding(.top, 6)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .readableWidth()
            }
            // Die Minuten klappen auf dem iPhone SE unter dem Rand auf: hinrollen
            .onChange(of: shorter) { _, on in
                guard on else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(GlowMotion.swap) { roll.scrollTo("zeit", anchor: .bottom) } }
            }
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
            .navigationDestination(item: $page) { p in next(p).environmentObject(engine) }
        }
        .presentationDetents([.medium, .large], selection: $height)
        .onChange(of: page) { _, p in if p != nil { height = .large } }
        .task {
            await PlanFocus.shared.load(engine)
            if let a = await engine.json("GW_PLAN.week(0)") as? [[String: Any]] { days = a.map { PlanDay($0, base: false) } }
        }
    }

    @ViewBuilder private func next(_ p: Page) -> some View {
        switch p {
        case .muscles: TodayAltSheet(close: finish)
        case .order: FlowDaySheet(done: { await reload() }, close: finish)
        case .phase: PhaseSheet(close: finish)
        // Schließt das Blatt, danach öffnet das Training sein Vollbild
        case .mini: MiniSheet(train: train, week: week, ease: (coach.today?.level ?? 1) <= 0, start: { later(start) }, pushed: true)
        case .move:
            if let d = today {
                MoveSheet(day: d, week: days, base: false, title: PlanFocus.shared.title(d.key ?? ""),
                          save: { to, every, hm in save(d, to, every, hm) }, skip: nil, showTraining: nil, pushed: true)
            }
        }
    }

    // Auf der nächsten Seite fertig: das ganze Blatt schließen
    private func finish() {
        dismiss()
        Task { await reload() }
    }

    // Wie viel Zeit? 10 Minuten zeigen erst die zwei Übungen (GlowrepMini.swift), 20 und 30 kürzen gleich
    private var timePick: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Wie viel Zeit hast du?").font(.body.weight(.semibold))
            HStack(spacing: 8) {
                ForEach(train.mini ? [10, 20, 30] : [20, 30], id: \.self) { m in
                    ChoicePill(title: "\(m)\u{00A0}min", on: time == m) { time = m }
                }
                Spacer(minLength: 0)
            }
            Text(time == 10 ? "Zwei Übungen im Wechsel, der erste Satz ist zum Aufwärmen. Zählt voll für deine Woche."
                 : "Die wichtigsten Übungen bleiben, dazu kurze Pausen und kurzes Aufwärmen.").font(.footnote).foregroundStyle(Glow.sub)
                .fixedSize(horizontal: false, vertical: true)
            Button(time == 10 ? "10\u{00A0}Minuten starten" : "Auf \(time)\u{00A0}Minuten kürzen") {
                if time == 10 { page = .mini } else { let m = time; apply { engine.js("setDayAdj(3,\(m))") } }
            }
            .buttonStyle(NowPrimaryStyle())
        }
        .modifier(TileBack())
    }

    private func tile(_ title: String, _ sub: String, _ picture: HomeTodayInfo.Picture, on: Bool = false, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { PictureTile(title: title, sub: sub, height: 112, selected: on) { HomeTray(picture: picture) } }
            .buttonStyle(TilePress())
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tired() {
        apply {
            CoachFeel.set(GlowrepShared.day(Date()), .tired)
            coach.recompute()
            engine.js("setDayAdj(0)")
        }
    }

    private func save(_ from: PlanDay, _ to: PlanDay?, _ every: Bool, _ hm: String?) {
        Task {
            if let to {
                if every { _ = await engine.json("GW_PLAN.moveBase(\(from.wd),\(to.wd))") }
                else { _ = await engine.json("GW_PLAN.move(\(jsString(from.id)),\(jsString(to.id)),'swap')") }
            }
            if let hm {
                if every { _ = await engine.json("GW_PLAN.baseTime(\(jsString(from.key ?? "")),\(jsString(hm)))") }
                else { _ = await engine.json("GW_PLAN.time(\(jsString(to?.id ?? from.id)),\(jsString(hm)))") }
            }
            await reload()
            dismiss()
        }
    }

    private func reload() async {
        await train.load(engine, force: true)
        await week.load(engine)
    }

    private func apply(_ run: () -> Void) {
        run()
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            await reload()
        }
    }

    // Erst dieses Blatt schließen, dann das nächste öffnen: zwei Blätter zugleich zeigt iOS nicht
    private func later(_ run: @escaping () -> Void) {
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            run()
        }
    }
}

// MARK: - Supplemente von heute abhaken

struct NowSuppSlot: Identifiable { let time: String; var id: String { time } }

struct NowSuppSheet: View {
    let times: [String]      // mehrere, wenn eine Mitteilung dicht liegende Zeiten zusammenfasst
    @ObservedObject var supps: HomeSupps
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var note: String?

    private var all: [HomeSupp] { supps.items.sorted { ($0.time, $0.name) < ($1.time, $1.name) } }
    private var open: [HomeSupp] { all.filter { !$0.taken } }
    private var now: [HomeSupp] { open.filter { times.contains($0.time) } }

    private var fact: String {
        let n = open.count
        if n == 0 { return "Alles genommen." }
        return n == 1 ? "Eins fehlt noch heute." : "\(CountWord.of(n, start: true)) fehlen noch heute."
    }
    private var meaning: String {
        let n = all.count - open.count
        if open.isEmpty { return "Für heute bist du fertig." }
        return n == 0 ? "Tipp an, was du genommen hast." : n == 1 ? "Eins hast du schon genommen." : "\(CountWord.of(n, start: true)) hast du schon genommen."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: fact, meaning: meaning).animation(GlowMotion.swap, value: open.count)
                    RowCard(data: all, id: \.key) { x in
                        Button { Task { await supps.toggle(x, engine) } } label: {
                            LineRow(title: x.name, sub: [x.dose, "\(x.time)\u{00A0}Uhr"].filter { !$0.isEmpty }.joined(separator: ", ")) { PickMark(on: x.taken) }
                        }
                        .buttonStyle(TilePress())
                        .accessibilityValue(x.taken ? "genommen" : "offen")
                    }
                    .sensoryFeedback(.selection, trigger: open.count)
                    if !now.isEmpty {
                        Button(Set(now.map(\.time)).count == 1 ? "Alle für \(now[0].time)\u{00A0}Uhr abhaken" : "Alle jetzt fälligen abhaken") {
                            let list = now
                            Task { for x in list { await supps.toggle(x, engine) } }
                        }
                        .buttonStyle(NowPrimaryStyle()).padding(.top, 6)
                        Button(note ?? "In 30 Minuten erinnern", action: remind).buttonStyle(PlainLinkStyle()).disabled(note != nil)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar {
                SheetClose { dismiss() }
                ToolbarItem(placement: .confirmationAction) {
                    NavigationLink("Bearbeiten") { SuppEditor().environmentObject(engine) }
                }
            }
        }
    }

    private func remind() {
        let list = now
        Task {
            let ok = await GlowrepReminders.shared.remindLater(list, minutes: 30)
            withAnimation(GlowMotion.swap) { note = ok ? "Erinnerung ist gestellt" : "Mitteilungen sind in den iPhone-Einstellungen aus" }
        }
    }
}

// MARK: - Muskelkater (bleibt auf dem iPhone, zählt zwei Tage bei der Muskel-Erholung mit)

enum SoreStore {
    static let key = "glowrep.sore"
    static let groups: [(String, String, [String])] = [
        ("beine", "Beine", ["quad", "ham", "glute", "adduct", "calf"]), ("ruecken", "Rücken", ["lat", "upback", "erector"]),
        ("brust", "Brust", ["chest"]), ("schultern", "Schultern", ["delt", "rdelt"]),
        ("arme", "Arme", ["bi", "tri", "fore"]), ("bauch", "Bauch", ["abs", "oblique"]),
    ]
    // { "Tag": { "beine": Zeitpunkt } }
    private static var all: [String: [String: Double]] { UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]] ?? [:] }
    static func get(_ day: String) -> Set<String>? { all[day].map { Set($0.keys) } }
    static func set(_ day: String, _ ids: Set<String>) {
        var d = all
        let old = d[day] ?? [:], now = Date().timeIntervalSince1970
        d[day] = Dictionary(uniqueKeysWithValues: ids.map { ($0, old[$0] ?? now) })
        let keep = CoachMath.addDays(day, -3)
        UserDefaults.standard.set(d.filter { $0.key >= keep }, forKey: key)
    }
    // Letzte Angabe zählt: wer heute „Keiner“ sagt, hat auch von gestern keinen mehr
    static var json: String {
        guard let last = all.max(by: { $0.key < $1.key }) else { return "[]" }
        let list: [[String: Any]] = last.value.compactMap { id, ts in
            groups.first { $0.0 == id }.map { ["m": $0.2, "ts": ts * 1000] }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: list) else { return "[]" }
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}

// MARK: - Wie fühlst du dich?

// Vier Kacheln mit Balken. „Krank“ steht als eigener Weg darunter.
struct FeelTiles: View {
    @Binding var feel: CoachFeel?
    private let order: [CoachFeel] = [.tired, .okay, .good, .great]
    var body: some View {
        VStack(spacing: HomeTile.gap) {
            HomeTileRow { tile(.tired); tile(.okay) }
            HomeTileRow { tile(.good); tile(.great) }
        }
        .sensoryFeedback(.selection, trigger: feel?.rawValue)
    }

    private func tile(_ f: CoachFeel) -> some View {
        let level: Int = (order.firstIndex(of: f) ?? 0) + 1
        return Button { feel = f } label: {
            VStack(spacing: 12) {
                HStack(alignment: .bottom, spacing: 7) {
                    ForEach(1...4, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(i <= level ? Glow.ink : HomeTile.track)
                            .frame(width: 11, height: 4 + CGFloat(i) * 6)
                    }
                }
                Text(f.title).font(.headline).foregroundStyle(.primary).fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 70)
            .modifier(TileBack(selected: feel == f))
        }
        .buttonStyle(TilePress())
        .accessibilityLabel(f.title)
        .accessibilityAddTraits(feel == f ? .isSelected : [])
    }
}

struct FeelSheet: View {
    static let skipKey = "glowrep.feel.skip"
    var done: () async -> Void = {}
    var pushed = false
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(FeelSheet.skipKey) private var skip = ""
    @State private var feel: CoachFeel?
    @State private var sore: Set<String> = []
    @State private var none = false
    @State private var sick = false

    private var day: String { GlowrepShared.day(Date()) }

    var body: some View {
        PageStack(pushed: pushed) {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Wie fühlst du dich?", meaning: "Dein Gefühl zählt mit in die Tagesform.")
                    FeelTiles(feel: $feel)
                    HomeSectionTitle(text: "Muskelkater?").padding(.top, 8)
                    FlowLayout(spacing: 8) {
                        ChoicePill(title: "Keiner", on: none) { none = true; sore = [] }
                        ForEach(SoreStore.groups, id: \.0) { g in
                            ChoicePill(title: g.1, on: sore.contains(g.0)) {
                                if sore.contains(g.0) { sore.remove(g.0) } else { sore.insert(g.0); none = false }
                            }
                        }
                    }
                    SmallPrint("Muskeln mit Muskelkater gelten zwei Tage lang als müde.")
                    Button("Fertig", action: save)
                        .buttonStyle(NowPrimaryStyle())
                        .disabled(feel == nil && sore.isEmpty && !none)
                        .opacity(feel == nil && sore.isEmpty && !none ? 0.4 : 1)
                        .padding(.top, 12)
                    Button("Ich bin krank") { sick = true }.buttonStyle(PlainLinkStyle())
                    if coach.today?.feel == nil {
                        Button("Heute nicht") { skip = day; dismiss() }.buttonStyle(PlainLinkStyle())
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { if !pushed { SheetClose { dismiss() } } }
            .navigationDestination(isPresented: $sick) {
                PhaseSheet(kind: "krank", close: { dismiss() }, done: {
                    CoachFeel.set(day, .sick)
                    coach.recompute()
                    await done()
                })
                .environmentObject(engine)
            }
        }
        .presentationDetents(pushed ? [.medium, .large] : [.large])
        .onAppear {
            feel = coach.today?.feel ?? CoachFeel.get(day)
            if let s = SoreStore.get(day) { sore = s; none = s.isEmpty }
        }
    }

    private func save() {
        if let f = feel { CoachFeel.set(day, f) }
        if none || !sore.isEmpty { SoreStore.set(day, sore) }
        withAnimation(GlowMotion.swap) { coach.recompute() }
        Task {
            await TourBridge.push(engine)
            await done()
        }
        dismiss()
    }
}

// Zeile auf Home. Erscheint, wenn die Werte auffällig sind, oder immer bzw. nie, je nach Einstellung.
struct FeelRow: View {
    let t: CoachToday
    @ObservedObject var week: HomeWeek
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(CoachFeel.askKey) private var ask = "off"
    @AppStorage(FeelSheet.skipKey) private var skip = ""
    @State private var open = false

    private var offValues: Bool {
        (t.recovery.value ?? 100) < 34 || t.recovery.provisional || t.recovery.calibrating || (t.sleep.value ?? 100) < 60 || t.level == -1
    }
    private var show: Bool {
        guard t.pause == nil, t.carryDay == nil, ask != "never" else { return false }
        let h = Calendar.current.component(.hour, from: Date())
        guard h >= 5 && h < 21 else { return false }
        if t.feel != nil { return true }
        return skip != GlowrepShared.day(Date()) && (ask == "always" || offValues)
    }

    var body: some View {
        if show {
            Button { open = true } label: {
                LineCard {
                    LineRow(title: t.feel == nil ? "Wie fühlst du dich heute?" : "Dein Befinden",
                            sub: t.feel == nil ? "Zählt mit in die Tagesform" : "Zum Ändern antippen", symbol: "person", chevron: true) {
                        if let f = t.feel { Text(f.title).fixedSize() }
                    }
                }
            }
            .buttonStyle(TilePress())
            .sheet(isPresented: $open) { FeelSheet(done: { await week.load(engine) }).environmentObject(engine) }
        }
    }
}

// MARK: - Wochenrückblick

struct WeekReviewRow: View {
    @ObservedObject var week: HomeWeek
    @EnvironmentObject var engine: GlowrepEngine
    @State private var open = false
    var body: some View {
        LineCard { OpenRow(title: "Deine Woche im Rückblick", sub: week.label, symbol: "calendar") { open = true } }
            .sheet(isPresented: $open) { WeekReviewSheet(week: week).environmentObject(engine) }
    }
}

struct WeekReviewSheet: View {
    @ObservedObject var week: HomeWeek
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @ObservedObject private var sport = SportStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var sharing = false

    private var trained: Bool { week.cur.t > 0 }
    private var full: Bool { trained && week.cur.t >= week.goal }
    private var most: Bool { trained && week.vols.count == 4 && week.cur.v > 0 && week.vols.dropLast().allSatisfy { $0 > 0 && $0 < week.cur.v } }

    // „14. bis 20. Dezember“: ohne Datum war unklar, welche Woche gemeint ist (Test neuer Nutzer 2026-12-26)
    private var span: String {
        guard let a = GlowrepShared.date(week.reviewWeek, time: "12:00"), let b = Calendar.current.date(byAdding: .day, value: 6, to: a) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d. MMMM"
        let same: Bool = Calendar.current.component(.month, from: a) == Calendar.current.component(.month, from: b)
        let from: String = same ? "\(Calendar.current.component(.day, from: a))." : f.string(from: a)
        return "\(from) bis \(f.string(from: b))"
    }

    private var fact: String { full ? "Starke Woche." : !trained ? "Ruhige Woche." : week.cur.t * 2 >= week.goal ? "Gute Woche." : "Ein Anfang." }
    private var meaning: String {
        guard trained else { return "Kein Training. Jede Woche ist ein neuer Anfang." }
        let one: String = week.cur.t == 1 ? "Ein" : CountWord.of(week.cur.t, start: true)
        let n: String = week.cur.t == 1 && week.goal <= 1 ? "Ein Training" : "\(one) von \(CountWord.of(max(week.goal, week.cur.t))) Trainings"
        return most ? "\(n) und so viel bewegt wie seit vier Wochen nicht." : "\(n)."
    }

    // Über dem Fächer: Die Zahl der Trainings steht schon auf dem Glas
    private var fanMeaning: String {
        guard trained else { return meaning }
        return most ? "So viel bewegt wie seit vier Wochen nicht." : full ? "Alles Geplante ist geschafft." : week.cur.t == 1 ? "Ein Training ist geschafft." : "\(CountWord.of(week.cur.t, start: true)) Trainings sind geschafft."
    }

    // Sport der Woche aus Apple Health, ohne Spaziergänge und abgewählte Sportarten
    private var sessions: [SportSession] {
        let end: String = CoachMath.addDays(week.reviewWeek, 6)
        return sport.recent.filter { $0.day >= week.reviewWeek && $0.day <= end && $0.minutes >= 10 && $0.name != "Gehen" && SportPrefs.shared.on($0.sport) }
    }

    // Schlaf der Rückblick-Woche, Montag bis Sonntag
    private var nights: [DayBars.Bar] {
        let by = Dictionary((coach.today?.sleep.long ?? []).map { ($0.day, Double($0.value)) }, uniquingKeysWith: { _, b in b })
        let end: String = CoachMath.addDays(week.reviewWeek, 6)
        return DayBars.week(end, by)
    }

    private var next: String? {
        let v: [Double] = nights.compactMap(\.value)
        let mean: Double = v.isEmpty ? 100 : v.reduce(0, +) / Double(v.count)
        if v.count >= 3, mean < 70 { return "Geh an zwei Abenden eine halbe Stunde früher ins Bett. Mehr Schlaf bringt dir gerade am meisten." }
        if !full { return "Such dir jetzt schon die Tage aus, an denen es sicher klappt. Im Plan kannst du Trainings verschieben." }
        return "Mach genauso weiter. Dein Plan passt zu deinem Alltag."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if typeSize >= .xxxLarge {
                        if !span.isEmpty { Text(span).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true) }
                        PageSay(fact: fact, meaning: meaning)
                    } else {
                        FanSay(fact: fact, meaning: fanMeaning)
                        WeekFan(week: week, span: span, sessions: sessions, raw: coach.raw)
                            .padding(.horizontal, -16)      // bis an den Rand
                    }
                    Button("Nächste Woche ansehen", action: ahead).buttonStyle(NowPrimaryStyle())
                    if trained {
                        Button("Teilen") { sharing = true }.buttonStyle(PlainLinkStyle())
                            .accessibilityLabel("Rückblick teilen").padding(.bottom, 14)
                    }
                    if week.cur.v > 0 { moved }
                    HomeTileRow { trainings; weight }
                    HomeTileRow { best; sleep }
                    if let n = next { NoteTile(title: "Für nächste Woche", text: n) }
                    if week.streak > 1 { SmallPrint("Du bist seit \(week.streak) Wochen im Plan. Ruhetage und Pausen zählen mit.") }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
                .readableWidth()
            }
            .fanSheet()
            .inlineBar()
            .toolbar { SheetClose { dismiss() } }
            .task { await sport.load() }
        }
        .presentationDetents([.large])
        .sheet(isPresented: $sharing) { WeekShareSheet(week: shareWeek) }
    }

    // Sonntags liegt die nächste Woche noch vor uns, montags ist es schon die laufende
    private func ahead() {
        PlanFocus.shared.openWeek = CoachMath.addDays(week.reviewWeek, 7) == FitAgeModel.monday(Date()) ? 0 : 1
        dismiss()
        engine.show("setup")
    }

    // Fürs Teilen-Bild nur Trainings. Sport zeigt es erst, wenn man ihn dort einschaltet
    private var shareWeek: ShareWeek {
        let list: [SportSession] = sessions
        let moved: Set<String> = Set(list.map(\.day))
        let sports: [(name: String, sub: String, picture: String)] = SportSum.of(list).prefix(2).map { s in
            let key: String = list.first { $0.name == s.id }?.sport ?? "andere"
            let t = SportMath.time(s.minutes)
            let sub: String = s.meters >= 1000 ? "\(SportMath.km(s.meters))\u{00A0}km" : "\(t.0)\u{00A0}\(t.1)"
            return (name: s.id, sub: sub, picture: HomeTodayInfo.image(key))
        }
        let days: [Bool] = (0..<7).map { moved.contains(CoachMath.addDays(week.reviewWeek, $0)) }
        return ShareWeek(title: fact, span: span, trainings: week.cur.t, full: full, sets: week.cur.s, volume: week.cur.v,
                         streak: week.streak, record: week.top, dots: week.dots, sports: sports, sportDays: days)
    }

    private static func number(_ day: String) -> Int {
        Calendar(identifier: .iso8601).component(.weekOfYear, from: GlowrepShared.date(day, time: "12:00") ?? Date())
    }

    private func tons(_ v: Double) -> String { String(format: "%.1f", v / 1000).replacingOccurrences(of: ".", with: ",") }

    private var moved: some View {
        let d: Double = week.cur.v - week.prev.v
        let sub: String = week.prev.v <= 0 ? "Die erste Woche zum Vergleichen" : abs(d) < 50 ? "Gleich viel wie in der Woche davor"
            : "\(tons(abs(d)))\u{00A0}t \(d > 0 ? "mehr" : "weniger") als in der Woche davor"
        let bars: [DayBars.Bar] = week.vols.enumerated().map { i, v in
            DayBars.Bar(id: "\(i)", label: "KW \(Self.number(CoachMath.addDays(week.reviewWeek, (i - 3) * 7)))", value: v)
        }
        return VStack(alignment: .leading, spacing: 1) {
            ValueText(value: tons(week.cur.v), unit: "t bewegt", size: 42)
            Text(sub).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
            if bars.count == 4, week.vols.dropLast().contains(where: { $0 > 0 }) {
                DayBars(bars: bars, on: "3", height: 72).padding(.top, 16)
            }
        }
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }

    private var trainings: some View {
        ValueTile(value: "\(week.cur.t)", unit: week.cur.t > week.goal || week.goal == 0 ? "" : "von \(week.goal)", label: week.cur.t == 1 && week.goal == 1 ? "Training" : "Trainings") {
            HStack(spacing: 0) {
                ForEach(Array(week.dots.enumerated()), id: \.offset) { i, on in
                    VStack(spacing: 5) {
                        Circle().fill(on ? Glow.ink : HomeTile.track).frame(width: 11, height: 11)
                        Text(["M", "D", "M", "D", "F", "S", "S"][min(i, 6)]).font(.caption2).foregroundStyle(Glow.sub).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var weight: some View {
        if let d = week.kgDelta {
            let sign: String = d > 0.05 ? "+" : d < -0.05 ? "−" : "±"
            ValueTile(value: sign + NowState.num(abs(d)), unit: "kg", label: "Gewicht") {
                if week.kgs.count >= 2 { MiniLine(values: week.kgs).frame(height: 30) }
            }
        } else {
            ValueTile(value: "\(week.cur.s)", label: week.cur.s == 1 ? "Satz" : "Sätze") { EmptyView() }
        }
    }

    @ViewBuilder private var best: some View {
        if let t = week.top {
            PictureTile(title: t.0, sub: "+\(ProfileEditor.fmt(t.1))\u{00A0}\(t.2), Rekord", height: 120) {
                if week.topEx.isEmpty { HomeTray(picture: .object("geraet_kurzhanteln")) } else { ExercisePicture(ex: week.topEx, size: 116) }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var sleep: some View {
        let v: [Double] = nights.compactMap(\.value)
        if v.count >= 2 {
            let mean: Int = Int((v.reduce(0, +) / Double(v.count)).rounded())
            ValueTile(value: "\(mean)", unit: "%", label: "Schlaf im Schnitt") {
                DayBars(bars: nights, on: nights.last(where: { $0.value != nil })?.id, color: ScoreTile.color(.sleep), height: 60, top: 100)
            }
        }
    }
}

// Fächer des Wochenrückblicks: die sieben Tage auf Glas, darum die Werte der Woche. Ohne Wert fehlt die Kachel.
private struct WeekFan: View {
    @ObservedObject var week: HomeWeek
    let span: String
    let sessions: [SportSession]
    let raw: CoachRaw?

    private static let spots: [FanPlace: (x: CGFloat, y: CGFloat, tilt: Double)] = [
        .topLeft: (-122, -150, -8), .top: (4, -168, 3), .topRight: (128, -132, 8), .left: (-130, -14, -6), .right: (138, 10, 7),
        .bottomLeft: (-108, 136, -6), .bottom: (28, 162, 4), .bottomRight: (140, 130, 9),
    ]

    var body: some View {
        FanStage(front: glass, items: items, spots: Self.spots, center: CGPoint(x: -4, y: -4), label: label)
    }

    private var days: [String] { (0..<7).map { CoachMath.addDays(week.reviewWeek, $0) } }
    private var nights: [CoachNight?] { days.map { raw?.nights[$0] } }

    private var items: [FanItem] {
        var out: [FanItem] = []
        if week.cur.v > 0 { out.append(volume) }
        if let s = sleep { out.append(s) }
        for (i, s) in SportSum.of(sessions).prefix(2).enumerated() { out.append(sport(i, s)) }
        if let t = week.top { out.append(record(t)) }
        if let d = week.kgDelta, let now = week.kgs.last { out.append(weight(now, d)) }
        if let a = FitAgeModel.value(week: week.reviewWeek) { out.append(age(a)) }
        if let b = bed { out.append(b) }
        if out.count < 6, week.cur.s > 0 { out.append(sets) }
        if out.count < 6, week.streak > 1 { out.append(weeks) }
        return out
    }

    private var volume: FanItem {
        let v = VolumeText.parts(week.cur.v)
        let text: String = "\(v.0)\u{00A0}\(v.1)"
        let view = FanText(value: text, lines: ["bewegt"], size: 22)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottomTrailing) { FanForm(name: "geraet_bank", width: 84, deep: true).offset(x: -4, y: -4) }
        return FanItem(id: 1, look: .deep, home: .topLeft, w: 116, h: 114, key: text, view: AnyView(view))
    }

    private var sleep: FanItem? {
        let v: [Double?] = nights.map { $0?.asleep }
        let got: [Double] = v.compactMap { $0 }
        guard got.count >= 2 else { return nil }
        let mean: Int = Int((got.reduce(0, +) / Double(got.count)).rounded())
        let text: String = String(format: "%d:%02d", mean / 60, mean % 60) + "\u{00A0}h"
        let view = VStack(alignment: .leading, spacing: 10) {
            FanText(value: text, lines: ["Schlaf im Schnitt"])
            FanBars(values: v).padding(.horizontal, 12)
        }
        return FanItem(id: 2, look: .white, home: .top, w: 122, h: 108, key: text + "\(got.count)", view: AnyView(view))
    }

    private func sport(_ i: Int, _ s: SportSum) -> FanItem {
        let key: String = sessions.first { $0.name == s.id }?.sport ?? "andere"
        let t = SportMath.time(s.minutes)
        let sub: String = s.meters >= 1000 ? "\(SportMath.km(s.meters))\u{00A0}km" : "\(t.0)\u{00A0}\(t.1)"
        let name: String = HomeTodayInfo.image(key)
        let view = FanText(value: s.id, lines: [sub], size: 15)
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) { FanForm(name: name, width: 84, fps: 11).offset(y: -4) }
        return FanItem(id: 3 + i, look: i == 0 ? .warm : .blue, home: i == 0 ? .topRight : .left, w: 108, h: 124, key: s.id + sub, view: AnyView(view))
    }

    private func record(_ t: (String, Double, String)) -> FanItem {
        let v: String = "+\(ProfileEditor.fmt(t.1))\u{00A0}\(t.2)"
        let name: String = SummaryFan.short(t.0)
        return FanItem(id: 5, look: .warm, home: .right, w: 118, h: 100, key: v + name, view: AnyView(FanText(value: v, lines: [name, "Rekord"], trailing: true, room: 94)))
    }

    private func weight(_ now: Double, _ d: Double) -> FanItem {
        let v: String = "\(NowState.num(now))\u{00A0}kg"
        let sub: String = abs(d) < 0.05 ? "Gleich geblieben" : "\(NowState.num(abs(d)))\u{00A0}kg \(d < 0 ? "weniger" : "mehr")"
        let view = VStack(alignment: .leading, spacing: 8) {
            FanText(value: v, lines: [sub])
            MiniLine(values: week.kgs, color: FanTone.line).frame(height: 30).padding(.horizontal, 12)
        }
        return FanItem(id: 6, look: .white, home: .bottomLeft, w: 126, h: 102, key: v + sub, view: AnyView(view))
    }

    private func age(_ a: Int) -> FanItem {
        let view = FanText(value: "\(a)", lines: ["Fitnessalter"])
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottomTrailing) {
                Image(HomeSculpture.schulter.image(MuscleFigure.female ? "w" : "m")).resizable().scaledToFit().frame(width: 60, height: 62).padding(.trailing, 8).padding(.bottom, 4)
            }
        return FanItem(id: 7, look: .blue, home: .bottom, w: 112, h: 122, key: "\(a)", view: AnyView(view))
    }

    // Mittlere Zeit im Bett ab 3 Nächten, ohne Schlaf am Tag. Gerechnet ab Mittag, damit 23:30 und 0:30 zusammenpassen
    private var bed: FanItem? {
        let m: [Int] = nights.compactMap { n in
            guard let n, n.bed > .distantPast, !n.byDay else { return nil }
            let c = Calendar.current.dateComponents([.hour, .minute], from: n.bed)
            return ((c.hour ?? 0) * 60 + (c.minute ?? 0) + 720) % 1440
        }
        guard m.count >= 3 else { return nil }
        let mean: Int = (m.reduce(0, +) / m.count + 720) % 1440
        let text: String = String(format: "%d:%02d", mean / 60, mean % 60)
        let view = FanText(value: text, lines: ["Im Schnitt ins Bett"], size: 18)
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10)
            .overlay(alignment: .top) { FanForm(name: "nacht", width: 56, fps: 8, deep: true).offset(y: 6) }
        return FanItem(id: 8, look: .deep, home: .bottomRight, w: 104, h: 122, key: text, view: AnyView(view))
    }

    private var sets: FanItem {
        let v: String = "\(week.cur.s)\u{00A0}\(week.cur.s == 1 ? "Satz" : "Sätze")"
        let view = FanText(value: v, lines: ["geschafft"])
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) { FanForm(name: "geraet_kurzhanteln", width: 76, fps: 9).offset(y: -2) }
        return FanItem(id: 9, look: .blue, home: .bottom, w: 112, h: 118, key: v, view: AnyView(view))
    }

    private var weeks: FanItem {
        let v: String = "\(week.streak)\u{00A0}Wochen"
        let view = ZStack(alignment: .bottomTrailing) {
            Image(systemName: "calendar").font(.system(size: 42, weight: .light)).foregroundStyle(FanTone.line).padding(.trailing, 12).padding(.bottom, 10)
            FanText(value: v, lines: ["in Folge im Plan"]).frame(maxHeight: .infinity, alignment: .top)
        }
        return FanItem(id: 10, look: .white, home: .topRight, w: 120, h: 112, key: v, view: AnyView(view))
    }

    private var title: String {
        let t: Int = week.cur.t
        if t == 0, week.goal == 0 { return "Nichts geplant" }
        return t > week.goal ? "\(t)\u{00A0}\(t == 1 ? "Training" : "Trainings")" : "\(t) von \(week.goal) \(week.goal == 1 ? "Training" : "Trainings")"
    }

    private var marks: [WeekFanDays.Day] {
        let moved: Set<String> = Set(sessions.map(\.day))
        return days.enumerated().map { i, d in
            let act: Bool = moved.contains(d) || (i < week.acts.count && week.acts[i])
            return WeekFanDays.Day(id: i, train: i < week.dots.count && week.dots[i], sport: act)
        }
    }

    private var glass: FanItem {
        let m: [WeekFanDays.Day] = marks
        let view = VStack(alignment: .leading, spacing: 0) {
            Text(span).font(.system(size: 14)).foregroundStyle(Glow.sub).lineLimit(1).minimumScaleFactor(0.8)
            Text(title).font(.system(size: 22, weight: .semibold)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            WeekFanDays(days: m)
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
        return FanItem(id: 0, look: .glass, home: .top, w: 226, h: 150, key: span + title + m.map { "\($0.train)\($0.sport)" }.joined(), view: AnyView(view))
    }

    private var label: String {
        let s: String = SportSum.line(sessions)
        return "\(span): \(title)" + (s.isEmpty ? "" : ", dazu \(s)") + "."
    }
}

// Hoch und dunkel = Training, kurz und orange = Sport, beides = orange unten im dunklen Balken, leer = frei
private struct WeekFanDays: View {
    struct Day: Identifiable { let id: Int; let train: Bool; let sport: Bool }
    let days: [Day]
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var up = false
    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { d in
                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(FanTone.line.opacity(0.18))
                        Group {
                            if d.train { Capsule().fill(FanTone.line).frame(height: 38) }
                            if d.sport { Capsule().fill(FanTone.sport).frame(height: d.train ? 14 : 26).padding(d.train ? 3 : 0) }
                        }
                        .scaleEffect(y: up || still ? 1 : 0, anchor: .bottom)
                        .animation(still ? nil : .smooth(duration: 0.5).delay(0.9 + Double(d.id) * 0.1), value: up)
                    }
                    .frame(width: 20, height: 38)
                    Text(["M", "D", "M", "D", "F", "S", "S"][min(d.id, 6)]).font(.system(size: 12)).fixedSize()
                }
                if d.id < 6 { Spacer(minLength: 0) }
            }
        }
        .onAppear { up = true }
    }
}
