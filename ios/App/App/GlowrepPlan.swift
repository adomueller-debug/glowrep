import SwiftUI

// MARK: - Plan im Stil von Home: Satz, Ziel mit Kurve, Woche, Trainingsplan als Bildkacheln, Einstellungen als Zeilen

// Karte mit frei gewählten Zeilen. Trennlinien setzt der Aufrufer mit RowLine().
struct LineCard<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 16)
            .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
    }
}

struct RowLine: View {
    var body: some View { Rectangle().fill(Glow.line).frame(height: 1).accessibilityHidden(true) }
}

// Zeile in einer System-Liste: gleiche Linien wie auf Karten, die erste mit der hellen Oberkante
struct ListFace: ViewModifier {
    let first: Bool
    func body(content: Content) -> some View {
        content
            .listRowBackground(HomeTile.card.overlay(alignment: .top) { if first { HomeTile.rimLine } })
            .listRowSeparatorTint(Glow.line)
    }
}

// Zeile, die etwas öffnet
struct OpenRow: View {
    let title: String
    var sub = ""
    var symbol = ""
    let action: () -> Void
    var body: some View {
        Button(action: action) { LineRow(title: title, sub: sub, symbol: symbol, chevron: true) }
            .buttonStyle(TilePress())
    }
}

// Zeile mit Schalter
struct SwitchRow: View {
    let title: String
    var sub = ""
    var symbol = ""
    @Binding var on: Bool
    var body: some View {
        Toggle(isOn: $on) { LineRow(title: title, sub: sub, symbol: symbol) }
            .tint(Glow.toggle)
    }
}

struct PlanBoard: View {
    let tiles: [UINode]
    var assistant: UINode? = nil   // Fragen neu beantworten, erreichbar im Ziel-Blatt
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var d = PlanBoardData()
    @AppStorage("glowrep.plan.painScale") private var scale = "pain"
    @State private var hkAsk = false         // Gewicht aus Apple Health ist noch nicht freigegeben
    @State private var addWeight = false
    @State private var phaseRev = 0          // beide PhaseCards laden neu, wenn eine etwas geändert hat
    @State private var rehaOn = false
    @State private var showGoal = false
    @State private var showTpl = false
    @State private var showChat = false
    @State private var openTrain: TrainCard?
    @State private var openNew: TrainCard?   // neues Training, startet im Bearbeiten
    @State private var trainings: [TrainCard] = []
    @State private var addDay = false
    @State private var freeDays: [Int] = []
    @State private var week: (left: Int, done: Int, all: Int)?

    private func act(_ title: String) -> String? { tiles.first { ($0.str("title") ?? "").hasPrefix(title) }?.str("act") }

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            if d.loaded { PageSay(fact: fact, meaning: meaning) }
            PhaseCard(place: .running, rev: phaseRev) { phaseRev += 1; await reload() }
            goal
            PlanWeekBoard(compact: true) { day in if let k = day.key { openTrain = TrainCard(["key": k, "wd": day.wd]) } }
            PhaseCard(place: .entry, rev: phaseRev) { phaseRev += 1; await reload() }
            plan
            more
            FormCard()
        }
        .task(id: "\(engine.app?.str("title") ?? "")|\(engine.dataRev)") { await reload() }
        .onChange(of: rehaOn) { _, v in
            guard d.loaded, v != d.reha else { return }
            engine.saveProfile("rehaSwitch(\(v));syncCopen()")
            Task { try? await Task.sleep(nanoseconds: 300_000_000); await reload() }
        }
        .modifier(sheets)
    }

    private var sheets: PlanSheets {
        PlanSheets(weight: $addWeight, goal: $showGoal, template: $showTpl, chat: $showChat, adding: $addDay, train: $openTrain, fresh: $openNew,
                   start: d.bw, weights: d.trend, free: freeDays, again: assistant?.str("goalAct"), reload: { await reload() })
    }

    private func reload() async {
        // Neue Messungen der Waage zuerst übernehmen, damit immer das neueste Gewicht dasteht
        await GlowrepHealth.shared.syncWeights(engine)
        hkAsk = await GlowrepHealth.shared.weightNeedsAccess()
        await d.load(engine)
        trainings = TrainCard.parse(await engine.json("GW_TRAIN.list()"))
        freeDays = (await engine.json("GW_EDIT.free()") as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        let days: [PlanDay] = (await engine.json("GW_PLAN.week(0)") as? [[String: Any]] ?? []).map { PlanDay($0, base: false) }
        let mine: [PlanDay] = days.filter { $0.key != nil }
        week = (left: mine.filter { !$0.past && !$0.logged }.count, done: mine.filter(\.logged).count, all: mine.count)
        rehaOn = d.reha
    }

    // MARK: Satz

    private var weekNow: Int? {
        guard d.planStart != nil, d.weeks > 0 else { return nil }
        return min(max(d.planWeek, 1), d.weeks)
    }
    private func kg(_ v: Double) -> String { "\(ProfileEditor.fmt(v))\u{00A0}kg" }

    private var fact: String {
        guard !d.goal.isEmpty else { return "Noch kein Ziel." }
        if let g = d.goalW, let b = d.bw, abs(g - b) < 0.2 { return "\(kg(g)) sind erreicht." }
        // Steht darunter eine Kurve bis zum Ziel, kommt die Zahl aus ihr, sonst widersprechen sich Satz und Bild
        if let g = d.goalW, let end = WeightCurve.arrival(d.trend, goal: g) {
            let n: Int = Int((end.timeIntervalSinceNow / (7 * 86400)).rounded(.up))
            return n <= 1 ? "Noch etwa eine Woche bis \(kg(g))." : "Noch etwa \(CountWord.of(n)) Wochen bis \(kg(g))."
        }
        guard let w = weekNow else { return "\(d.goal)." }
        let left: Int = d.weeks - w + 1
        let until: String = d.goalW.map { " bis \(kg($0))" } ?? ""
        if left <= 1 { return "Die letzte Woche\(until)." }
        return "Noch \(CountWord.of(left)) Wochen\(until)."
    }

    private var meaning: String {
        if d.goal.isEmpty { return "Sag, was du erreichen willst, dann rechnet celado deinen Weg aus." }
        guard let w = week else { return "" }
        if w.all == 0 { return "Diese Woche ist kein Training geplant." }
        if w.left == 0 { return w.done == w.all ? "Für diese Woche ist alles erledigt." : "Diese Woche steht kein Training mehr an." }
        if w.left == 1 { return "Ein Training steht diese Woche noch an." }
        return "\(CountWord.of(w.left, start: true)) Trainings stehen diese Woche noch an."
    }

    // MARK: Ziel

    @ViewBuilder private var goal: some View {
        if d.loaded {
            if d.goal.isEmpty {
                Button(goalStart) {
                    if let a = assistant?.str("goalAct"), !a.isEmpty { engine.tap(a) } else { showGoal = true }
                }
                .buttonStyle(NowPrimaryStyle())
            }
            Button { showGoal = true } label: { goalTile }
                .buttonStyle(TilePress())
                .accessibilityHint("Ziel ändern")
            if d.trend.count < 2 {
                Button("Gewicht eintragen") { addWeight = true }.buttonStyle(SoftButtonStyle())
            }
            if hkAsk {
                Button("Gewicht aus Apple Health übernehmen") {
                    Task { await GlowrepHealth.shared.requestWeightAccess(); await reload() }
                }
                .buttonStyle(PlainLinkStyle())
            }
        }
    }

    private var goalStart: String {
        let l: String = assistant?.str("goalLabel") ?? ""
        return l.isEmpty ? "Ziel festlegen" : l
    }

    private var goalTile: some View {
        let from: Date = d.planStart?.addingTimeInterval(-7 * 86400) ?? .distantPast
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                ValueText(value: d.bw.map(ProfileEditor.fmt) ?? "–", unit: "kg")
                Spacer(minLength: 8)
                if let g = d.goalW { Text("Ziel \(kg(g))").font(.subheadline).foregroundStyle(Glow.sub).fixedSize() }
            }
            if let p = pace { Text(p).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true) }
            WeightCurve(all: d.trend, goal: d.goalW, from: from, height: 96).padding(.top, 12)
        }
        .multilineTextAlignment(.leading)
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }

    private var pace: String? {
        guard let p = WeightPace.perWeek(d.trend) else { return nil }
        if abs(p) < 0.05 { return "Bleibt gleich" }
        let v: String = ProfileEditor.fmt((abs(p) * 10).rounded() / 10)
        return "\(v)\u{00A0}kg \(p < 0 ? "weniger" : "mehr") pro Woche"
    }

    // MARK: Trainingsplan

    @ViewBuilder private var plan: some View {
        HomeSectionTitle(text: "Dein Trainingsplan")
        TileGrid {
            ForEach(trainings) { t in
                Button { openTrain = t } label: {
                    PictureTile(title: t.title, sub: CalendarSettings.dayName(t.wd) + (t.min > 0 ? ", \(HomeDuration.short(t.min))" : ", noch leer")) {
                        Image(decorative: t.picture).resizable().scaledToFit().padding(12)
                    }
                }
                .buttonStyle(TilePress())
                .accessibilityHint("Training öffnen")
            }
            if !freeDays.isEmpty { addTile }
        }
    }

    private var addTile: some View {
        let shape = RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous)
        return Button { addDay = true } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.title3.weight(.semibold)).accessibilityHidden(true)
                Text("Training hinzufügen").font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Glow.ink)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity)
            .overlay(shape.strokeBorder(Glow.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .contentShape(shape)
        }
        .buttonStyle(TilePress())
    }

    // MARK: Zeilen

    private var planNames: String {
        var seen: [String] = []
        for t in trainings where !seen.contains(t.title) { seen.append(t.title) }
        return seen.isEmpty ? "Ganzkörper, Push, Pull, Beine und mehr" : "Jetzt " + seen.joined(separator: ", ")
    }

    private var more: some View {
        LineCard {
            OpenRow(title: "Mit celado anpassen", sub: "Sag einfach, was anders werden soll", symbol: "bubble.left") { showChat = true }
            RowLine()
            OpenRow(title: trainings.isEmpty ? "Vorlage wählen" : "Vorlage wechseln", sub: planNames, symbol: "square.grid.2x2") { showTpl = true }
            if let o = act("Ziele") {
                RowLine()
                OpenRow(title: "Ziele pro Übung", sub: d.goalsAll > 0 ? "\(d.goalsDone) von \(d.goalsAll) erreicht" : "Startwert und Ziel je Übung", symbol: "scope") { engine.tap(o) }
            }
            if !trainings.isEmpty { RowLine(); PlanShareRow() }
            PlanBackRow()
            if d.trend.count >= 2 {
                RowLine()
                OpenRow(title: "Gewicht eintragen", sub: d.bwWhen.isEmpty ? "" : "Zuletzt \(d.bwWhen)", symbol: "scalemass") { addWeight = true }
            }
            RowLine()
            SwitchRow(title: "Reha und Beschwerden", sub: rehaLine, symbol: "cross.case", on: $rehaOn)
            if d.reha, let o = act("Reha") {
                RowLine()
                OpenRow(title: "Was tut weh?", sub: d.areas.isEmpty ? "Bereiche wählen" : d.areas.joined(separator: ", "), symbol: "figure.arms.open") { engine.tap(o) }
            }
            if d.reha {
                RowLine()
                PlanPain(d: d, scale: $scale, open: act("Copenhagen"))
                RowLine()
                PhysioRow()
            }
        }
        .padding(.top, 4)
    }

    private var rehaLine: String { d.reha ? "Übungen am Ende jedes Trainings" : "Aus, kein Reha-Teil im Training" }
}

// Schmerz der letzten Trainings, bei Leiste auch die Copenhagen-Stufe
private struct PlanPain: View {
    @ObservedObject var d: PlanBoardData
    @Binding var scale: String
    let open: String?
    @EnvironmentObject var engine: GlowrepEngine

    private var copen: Bool { scale == "copen" && d.groin }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if d.groin {
                Picker("Skala", selection: $scale) {
                    Text("Schmerz").tag("pain")
                    Text("Copenhagen").tag("copen")
                }
                .modifier(SegmentStyle())
            }
            if copen { stage } else { pain }
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private var pain: some View {
        if let last = d.pains.last {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 1) {
                    ValueText(value: "\(last)", unit: "von 10")
                    Text("Schmerz, \(d.lastPainDate)").font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                // Verlauf erst ab zwei Werten
                if d.pains.count >= 2 {
                    DayBars(bars: d.pains.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: "", value: Double($0.element)) },
                            on: "\(d.pains.count - 1)", height: 44, top: 10).frame(maxWidth: 150)
                }
            }
            .accessibilityElement(children: .combine)
            Text(last <= 2 ? "Alles gut, du kannst steigern." : last <= 4 ? "Vorsichtig bleiben, das Gewicht halten." : "Nimm beim nächsten Mal weniger Gewicht.")
                .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Nach jedem Training und am Sonntag fragt celado, ob etwas wehtut. Hier siehst du dann den Verlauf.")
                .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var stage: some View {
        StepTile(value: "\(d.copen)", unit: "Stufe von 4", step: { n in
            let v: Int = min(4, max(1, d.copen + n))
            guard v != d.copen else { return }
            d.copen = v
            engine.saveProfile("S.profile.copen=\(v)")
        }, hint: open == nil ? "" : "Öffnet die Stufen", edit: { if let o = open { engine.tap(o) } })
        .padding(.horizontal, -10)
        Text("Steigern erst nach 3 Sätzen mit höchstens 2 von 10 Schmerz, auch am nächsten Morgen.")
            .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
    }
}

// Alle Blätter der Plan-Seite, ausgelagert wegen der Typprüfung
private struct PlanSheets: ViewModifier {
    @Binding var weight: Bool
    @Binding var goal: Bool
    @Binding var template: Bool
    @Binding var chat: Bool
    @Binding var adding: Bool
    @Binding var train: TrainCard?
    @Binding var fresh: TrainCard?
    let start: Double?
    let weights: [(Date, Double)]
    let free: [Int]
    let again: String?
    let reload: () async -> Void
    @EnvironmentObject var engine: GlowrepEngine

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $weight) {
                WeightEntrySheet(start: start, weights: weights) { day, kg in
                    Task {
                        await GlowrepHealth.shared.addManualWeight(engine, day: day, kilograms: kg)
                        try? await Task.sleep(nanoseconds: 300_000_000); await reload()
                    }
                }
            }
            .sheet(isPresented: $goal, onDismiss: refresh) { GoalSheet(again: again) }
            .sheet(isPresented: $template, onDismiss: refresh) { TemplateSheet() }
            .sheet(isPresented: $chat, onDismiss: refresh) { PlanChatSheet() }
            .modifier(PlanTrainingSheets(adding: $adding, train: $train, fresh: $fresh, free: free, reload: reload))
    }
    private func refresh() { Task { await reload() } }
}

private struct PlanTrainingSheets: ViewModifier {
    @Binding var adding: Bool
    @Binding var train: TrainCard?
    @Binding var fresh: TrainCard?
    let free: [Int]
    let reload: () async -> Void
    @EnvironmentObject var engine: GlowrepEngine

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $adding) {
                AddTrainingDay(free: free) { wd, name in
                    Task {
                        let n: String = name.trimmingCharacters(in: .whitespaces)
                        if let k = await engine.json("GW_EDIT.addDay(\(wd),\(jsString(n.isEmpty ? "Training" : n)))") as? String {
                            await reload()
                            try? await Task.sleep(nanoseconds: 450_000_000)
                            fresh = TrainCard(["key": k, "wd": wd])
                        }
                    }
                }
            }
            .sheet(item: $fresh, onDismiss: refresh) { t in TrainingSheet(key: t.key, wd: t.wd, editing: true) }
            .sheet(item: $train, onDismiss: refresh) { t in TrainingSheet(key: t.key, wd: t.wd) }
    }
    private func refresh() { Task { await reload() } }
}

// MARK: - Trainingstag hinzufügen

struct AddTrainingDay: View {
    let free: [Int]
    let add: (Int, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Ganzkörper"
    @State private var own = ""
    @State private var wd: Int

    private static var kinds: [(String, String, String)] { [
        ("Ganzkörper", "Von allem etwas", TrainingPicture.full(gear: true)), ("Oberkörper", "Brust, Rücken, Arme", "geraet_kurzhanteln"),
        ("Beine", "Oberschenkel und Po", "geraet_beinpresse"), ("Push", "Brust, Schultern, Trizeps", "geraet_bank"),
        ("Pull", "Rücken und Bizeps", "geraet_latzug"), ("Arme", "Bizeps und Trizeps", "geraet_szstange")] }

    init(free: [Int], add: @escaping (Int, String) -> Void) {
        self.free = free; self.add = add
        _wd = State(initialValue: free.first ?? 1)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Noch ein Trainingstag?", meaning: "Wähle den Tag und was dran ist. Die Übungen suchst du danach aus.")
                    DayPills(order: free, on: [wd]) { wd = $0 }
                    TileGrid {
                        ForEach(Self.kinds, id: \.0) { k in
                            Button { name = k.0; own = "" } label: {
                                PictureTile(title: k.0, sub: k.1, height: 96, selected: own.isEmpty && name == k.0) {
                                    Image(k.2).resizable().scaledToFit().padding(10)
                                }
                            }
                            .buttonStyle(TilePress())
                        }
                    }
                    TextField("Oder ein eigener Name", text: $own)
                        .submitLabel(.done)
                        .modifier(TileBack())
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Glow.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                Button("\(CalendarSettings.dayName(wd)) hinzufügen") { add(wd, own.trimmingCharacters(in: .whitespaces).isEmpty ? name : own); dismiss() }
                    .buttonStyle(NowPrimaryStyle())
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .sensoryFeedback(.selection, trigger: name)
    }
}

// Wochentage als Kapseln
struct DayPills: View {
    var order: [Int] = CalendarSettings.order
    let on: Set<Int>
    var note: (Int) -> String = { _ in "" }
    let tap: (Int) -> Void
    var body: some View {
        FlowLayout(spacing: 5) {   // sieben Tage passen so auch auf dem iPhone SE in eine Zeile
            ForEach(order, id: \.self) { w in
                let sel: Bool = on.contains(w)
                Button { tap(w) } label: {
                    Text(String(CalendarSettings.dayName(w).prefix(2)))
                        .font(.subheadline.weight(sel ? .semibold : .regular))
                        .foregroundStyle(sel ? Glow.onInk : Color.primary)
                        .fixedSize()
                        .frame(minWidth: 44, minHeight: 44)
                        .background(sel ? Glow.ink : HomeTile.card, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(TilePress())
                .accessibilityLabel(CalendarSettings.dayName(w) + note(w))
                .accessibilityAddTraits(sel ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // größer passt „Mo“ nicht mehr in den Kreis
        .sensoryFeedback(.selection, trigger: on)
    }
}

// MARK: - Uhrzeit

struct TimeSheet: View {
    let day: PlanDay
    let base: Bool
    let save: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var t = Date()

    private var scope: String {
        if base { return "Gilt jede Woche für \(day.key == "Y" ? "Yoga" : PlanFocus.shared.title(day.key ?? ""))." }
        return "Gilt nur am \(CalendarSettings.dayName(day.wd))\(day.d.map { ", \($0)." } ?? ".")"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: HomeTile.gap) {
                    PageSay(fact: "Wann trainierst du?", meaning: scope)
                    DatePicker("Uhrzeit", selection: $t, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel).labelsHidden()
                        .frame(maxWidth: .infinity)
                        .modifier(TileBack())
                    Button("Sichern") { save(CalendarSettings.hm(t)); dismiss() }.buttonStyle(NowPrimaryStyle())
                    if !base && day.own {
                        Button("Zurück auf die übliche Zeit") { save(nil); dismiss() }.buttonStyle(PlainLinkStyle())
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .onAppear { t = CalendarSettings.date(day.time ?? "16:30") }
    }
}

// MARK: - Kalender-Überschneidung: freie Zeiten zur Wahl

struct ClashSheet: View {
    struct Choice: Identifiable, Hashable { let date: String; let time: String; let title: String; let sub: String; var id: String { date + time } }
    let day: PlanDay
    let week: [PlanDay]
    let pick: (Choice) -> Void
    @ObservedObject private var cal = GlowrepCalendarCheck.shared
    @Environment(\.dismiss) private var dismiss
    @State private var sel: Choice?

    private var choices: [Choice] {
        var out: [Choice] = []
        let name: String = CalendarSettings.dayName(day.wd)
        let s = cal.freeSlots(day)
        if let a = s.after { out.append(Choice(date: day.id, time: a, title: "\(name), \(a)", sub: "Nach dem Termin")) }
        if let b = s.before { out.append(Choice(date: day.id, time: b, title: "\(name), \(b)", sub: "Vor dem Termin")) }
        // nächster freier Tag in dieser Woche zur gleichen Zeit
        if let t = day.time, let i = week.firstIndex(where: { $0.id == day.id }) {
            let later = week[(i + 1)...].first { $0.key == nil && !$0.locked && cal.freeAt($0.id, t, minutes: day.min) }
            let earlier = week[..<i].reversed().first { $0.key == nil && !$0.locked && cal.freeAt($0.id, t, minutes: day.min) }
            if let f = later ?? earlier { out.append(Choice(date: f.id, time: t, title: "\(CalendarSettings.dayName(f.wd)), \(t)", sub: "Freier Tag in dieser Woche")) }
        }
        return Array(out.prefix(3))
    }

    private var meaning: String {
        guard let e = cal.conflict(day) else { return "" }
        let span: String = "\(CalendarSettings.hm(e.startDate)) bis \(CalendarSettings.hm(e.endDate))"
        return "„\(e.title ?? "Termin")“ geht von \(span), dein Training dauert \(HomeDuration.text(day.min))."
    }

    var body: some View {
        let list: [Choice] = choices
        let now: Choice? = sel ?? list.first
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "\(CalendarSettings.dayName(day.wd)) um \(day.time ?? "") hast du schon etwas vor.", meaning: meaning)
                    if list.isEmpty {
                        NoteTile(title: "Kein passender Platz", text: "Diese Woche ist nichts mehr frei. Tippe auf der Plan-Seite auf die Uhrzeit, um sie selbst zu ändern.")
                    } else {
                        RowCard(list) { c in
                            Button { sel = c } label: { LineRow(title: c.title, sub: c.sub) { PickMark(on: now == c) } }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(now == c ? .isSelected : [])
                        }
                        Button("Übernehmen") { if let c = now { pick(c) }; dismiss() }.buttonStyle(NowPrimaryStyle()).padding(.top, 4)
                    }
                    Button("Bleibt so") { dismiss() }.buttonStyle(PlainLinkStyle())
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .sensoryFeedback(.selection, trigger: sel)
    }
}

// MARK: - Verschieben

struct MoveSheet: View {
    let day: PlanDay
    let week: [PlanDay]
    let base: Bool
    let title: String
    let save: (_ to: PlanDay?, _ every: Bool, _ time: String?) -> Void
    let skip: (() -> Void)?
    let showTraining: (() -> Void)?
    var pushed = false                       // Seite in einem offenen Blatt, `save` schließt es
    @Environment(\.dismiss) private var dismiss
    @State private var to: PlanDay?
    @State private var every = false
    @State private var time = ""
    @State private var wheel = false

    private var hm: String? { time.isEmpty || time == (day.time ?? "16:30") ? nil : time }
    private var changed: Bool { to != nil || hm != nil }
    private var allEvery: Bool { base || every }
    private var others: [PlanDay] { week.filter { $0.id != day.id && (allEvery || !$0.locked) } }

    private func name(_ d: PlanDay) -> String {
        let n: String = CalendarSettings.dayName(d.wd)
        guard !allEvery, let x = d.d else { return n }
        return "\(n), \(x)."
    }
    private func label(_ d: PlanDay) -> String {
        let t: String = d.key == "Y" ? "Yoga" : PlanFocus.shared.title(d.key ?? "")
        return t.components(separatedBy: " · ").first ?? t
    }

    // Freier Tag ohne Sport mit den wenigsten Trainings daneben: dort liegt am ehesten Ruhe dazwischen.
    // Steht am Tag danach Sport (Spieltag), zählt das wie ein Training (Nachttest 2026-12-26: „Sonntag ist frei und passt gut“ am Spieltag)
    private var best: PlanDay? {
        func near(_ d: PlanDay) -> Int {
            guard let i = week.firstIndex(where: { $0.id == d.id }) else { return 9 }
            return [i - 1, i + 1].filter { week.indices.contains($0) && week[$0].key != nil && week[$0].key != "Y" && week[$0].id != day.id }.count
                + (week.indices.contains(i + 1) && !week[i + 1].acts.isEmpty ? 1 : 0)
        }
        let free: [PlanDay] = others.filter { $0.key == nil && $0.acts.isEmpty }
        guard let b = free.min(by: { near($0) < near($1) }), near(b) < 2 else { return nil }
        return b
    }

    private var meaning: String {
        if let t = to {
            if t.key != nil { return "Am \(CalendarSettings.dayName(t.wd)) ist \(label(t)), die beiden tauschen die Tage." }
            if !t.acts.isEmpty { return "Am \(CalendarSettings.dayName(t.wd)) steht schon \(t.acts.joined(separator: " und ")). Dann machst du beides." }
            return "\(CalendarSettings.dayName(t.wd)) ist frei."
        }
        if let b = best { return "\(CalendarSettings.dayName(b.wd)) ist frei und passt gut." }
        return "Wähle einen Tag oder ändere nur die Uhrzeit."
    }

    private var buttonText: String {
        guard let t = to else { return "Uhrzeit sichern" }
        let n: String = CalendarSettings.dayName(t.wd)
        return t.key != nil ? "Mit \(n) tauschen" : "Auf \(n) schieben"
    }

    var body: some View {
        PageStack(pushed: pushed) {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Wohin mit \(title.components(separatedBy: " · ").first ?? title) vom \(CalendarSettings.dayName(day.wd))?", meaning: meaning)
                    TileGrid { ForEach(others) { tile($0) } }
                    StepTile(value: time, unit: "Uhrzeit", step: shift, hint: "Öffnet die Uhr", edit: { wheel = true })
                    if !base {
                        Picker("Gilt", selection: $every) {
                            Text("Nur diese Woche").tag(false)
                            Text("Jede Woche").tag(true)
                        }
                        .modifier(SegmentStyle())
                        .padding(.vertical, 4)
                    }
                    Button(buttonText) { save(to, allEvery, hm); if !pushed { dismiss() } }
                        .buttonStyle(NowPrimaryStyle()).disabled(!changed).opacity(changed ? 1 : 0.4)
                    if let skip, !allEvery {
                        Button("Diese Woche ausfallen lassen") { skip(); dismiss() }.buttonStyle(PlainLinkStyle())
                    }
                    if let showTraining, day.key != "Y" {
                        Button("Übungen ansehen") { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showTraining() } }
                            .buttonStyle(PlainLinkStyle())
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { if !pushed { SheetClose { dismiss() } } }
        }
        .onAppear { if time.isEmpty { time = day.time ?? "16:30" } }
        .onChange(of: every) { _, v in if !v, let t = to, t.locked { to = nil } }
        .sheet(isPresented: $wheel) { WheelTime(time: $time).presentationDetents([.height(320)]) }
        .sensoryFeedback(.selection, trigger: to?.id)
    }

    private func shift(_ n: Int) {
        let d: Date = CalendarSettings.date(time.isEmpty ? "16:30" : time)
        time = CalendarSettings.hm(d.addingTimeInterval(Double(n) * 15 * 60))
    }

    private func tile(_ w: PlanDay) -> some View {
        let sel: Bool = to?.id == w.id
        let sub: String = w.key != nil ? "Tage tauschen" : w.id == best?.id ? "Passt gut" : w.acts.isEmpty ? "Kein Training" : "Dann beides an einem Tag"
        return Button { to = sel ? nil : w } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(name(w)).font(.footnote).foregroundStyle(Glow.sub)
                Text(w.key != nil ? label(w) : w.acts.isEmpty ? "Frei" : w.acts.joined(separator: ", ")).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(sub).font(.footnote).foregroundStyle(Glow.sub)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(TileBack(inset: 14, selected: sel))
        }
        .buttonStyle(TilePress())
        .accessibilityAddTraits(sel ? .isSelected : [])
    }
}

// Genaue Uhrzeit per Rad
private struct WheelTime: View {
    @Binding var time: String
    @Environment(\.dismiss) private var dismiss
    @State private var t = Date()
    var body: some View {
        VStack(spacing: 8) {
            DatePicker("Uhrzeit", selection: $t, displayedComponents: .hourAndMinute).datePickerStyle(.wheel).labelsHidden()
            Button("Fertig") { time = CalendarSettings.hm(t); dismiss() }.buttonStyle(NowPrimaryStyle())
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Glow.bg.ignoresSafeArea())
        .onAppear { t = CalendarSettings.date(time.isEmpty ? "16:30" : time) }
    }
}

// MARK: - Vorlage: erst die Art, dann die Tage mit Vorschau

struct TemplateSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @State private var list: [[String: Any]] = []
    @State private var pick = ""
    @State private var days: Set<Int> = [1, 3, 5]
    @State private var step = 0
    @State private var preview: [Row] = []
    @State private var importing = false

    private struct Row: Identifiable { let id: Int; let wd: Int; let title: String; let n: Int }

    // Bild und kurzer Satz je Vorlage
    private static var look: [String: (HomeSculpture?, String, String)] { [
        "full": (nil, TrainingPicture.full(gear: true), "Jeden Tag alles"), "ul": (.brust, "", "Im Wechsel"), "ppl": (nil, "geraet_bank", "Drücken, ziehen, Beine"),
        "lower": (.beine, "", "Schwerpunkt unten"), "upper": (.schulter, "", "Schwerpunkt oben"), "empty": (nil, "geraet_szstange", "Selbst bauen")] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if step == 0 { kinds } else { when }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .glowStep(step)
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar {
                if step == 0 {
                    SheetClose { dismiss() }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { withAnimation(GlowMotion.swap) { step = 0 } } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Zurück")
                    }
                }
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast) }
        .task {
            list = await engine.json("GW_TPL.list()") as? [[String: Any]] ?? []
            pick = (list.first { $0["on"] as? Bool == true }?["id"] as? String) ?? ""
            if let d = await engine.json("GW_TPL.days()") as? [Any] { days = Set(d.compactMap { ($0 as? NSNumber)?.intValue }) }
        }
        .task(id: "\(step)|\(pick)|\(days.sorted())") { await loadPreview() }
        .sensoryFeedback(.selection, trigger: pick)
        .sheet(isPresented: $importing, onDismiss: {
            PlanImportTrigger.shared.done += 1
            if PlanImportTrigger.shared.applied { PlanImportTrigger.shared.applied = false; dismiss() }
        }) {
            PlanImportSheet().environmentObject(engine)
        }
    }

    @ViewBuilder private var kinds: some View {
        PageSay(fact: "Welcher Plan passt zu dir?", meaning: "Danach wählst du die Tage.")
        TileGrid {
            ForEach(Array(list.enumerated()), id: \.offset) { _, o in
                let id: String = o["id"] as? String ?? ""
                Button { pick = id } label: {
                    PictureTile(title: o["title"] as? String ?? "", sub: Self.look[id]?.2 ?? "", selected: pick == id) { picture(id) }
                }
                .buttonStyle(TilePress())
            }
        }
        Button("Weiter") { withAnimation(GlowMotion.swap) { step = 1 } }
            .buttonStyle(NowPrimaryStyle()).disabled(pick.isEmpty).opacity(pick.isEmpty ? 0.4 : 1).padding(.vertical, 4)
        LineCard {
            OpenRow(title: "Mit Fragen zum Plan", sub: "Ziel, Erfahrung, Zeit, Ort und Geräte", symbol: "list.bullet.clipboard") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { engine.js("openWizard(true)") }
            }
            RowLine()
            OpenRow(title: "Plan importieren", sub: "Foto, PDF oder Text", symbol: "doc") { importing = true }
        }
    }

    @ViewBuilder private func picture(_ id: String) -> some View {
        let l = Self.look[id]
        if let s = l?.0 {
            Image(s.image(MuscleFigure.resolve(figure))).resizable().scaledToFit().padding(.top, 10)
        } else {
            Image(l?.1 ?? "geraet_rack").resizable().scaledToFit().padding(12)
        }
    }

    @ViewBuilder private var when: some View {
        let ok: Bool = (2...6).contains(days.count)
        PageSay(fact: "An welchen Tagen?", meaning: ok ? "\(CountWord.of(days.count, start: true)) Trainings pro Woche, verschieben geht jederzeit." : "Wähle zwei bis sechs Tage.")
        DayPills(on: days) { w in
            if days.contains(w) { days.remove(w) } else if days.count < 6 { days.insert(w) }
        }
        if !preview.isEmpty {
            HomeSectionTitle(text: "So sieht deine Woche aus")
            RowCard(preview) { p in
                HStack(spacing: 13) {
                    RowPicture(name: TrainingPicture.image(p.title), size: 48)
                    LineRow(title: p.title, sub: CalendarSettings.dayName(p.wd)) {
                        Text(p.n == 0 ? "leer" : p.n == 1 ? "1\u{00A0}Übung" : "\(p.n)\u{00A0}Übungen").font(.subheadline).foregroundStyle(Glow.sub).fixedSize()
                    }
                }
            }
        }
        Button("Plan übernehmen") { apply() }
            .buttonStyle(NowPrimaryStyle()).disabled(!ok).opacity(ok ? 1 : 0.4).padding(.top, 4)
        SmallPrint("Deine bisherigen Trainings bleiben in Trends erhalten.")
    }

    private func loadPreview() async {
        guard step == 1, !pick.isEmpty, days.count >= 2 else { preview = []; return }
        let list: String = days.sorted().map(String.init).joined(separator: ",")
        let raw = await engine.json("GW_TPL.preview(\(jsString(pick)),[\(list)])") as? [[String: Any]] ?? []
        let rows: [Row] = raw.enumerated().map { i, p in
            Row(id: i, wd: (p["wd"] as? NSNumber)?.intValue ?? 0, title: p["title"] as? String ?? "", n: (p["n"] as? NSNumber)?.intValue ?? 0)
        }
        preview = rows.sorted { (CalendarSettings.order.firstIndex(of: $0.wd) ?? 0) < (CalendarSettings.order.firstIndex(of: $1.wd) ?? 0) }
    }

    private func apply() {
        let ds: String = days.sorted().map(String.init).joined(separator: ",")
        Task {
            _ = await engine.json("GW_TPL.apply(\(jsString(pick)),[\(ds)])")
            dismiss()
        }
    }
}

// MARK: - Ziel

struct GoalSheet: View {
    let again: String?
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @State private var goal = "recomp"
    @State private var span = "13"
    @State private var weight: Double?
    @State private var now: Double?
    @State private var touched = false
    @State private var typing = false
    @State private var text = ""
    @State private var loaded = false

    private static let goals: [(String, String, String, HomeSculpture?, String)] = [
        ("recomp", "Fett runter, Muskeln rauf", "Beides zugleich", .brust, ""),
        ("fat", "Fett verlieren", "Muskeln halten", .bauch, ""),
        ("muscle", "Muskelaufbau", "Langsam mehr", .arm, ""),
        ("strength", "Stärker werden", "Schwere Sätze", nil, "geraet_szstange"),
        ("fit", "Fitter werden", "Länger durchhalten", nil, "sport_joggen"),
        ("health", "Gesund bleiben", "Beweglich im Alltag", nil, "sport_yoga")]

    @State private var extra: String?
    private var end: Date { Date().addingTimeInterval((Double(span) ?? 13) * 7 * 86400) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Was willst du erreichen?", meaning: "Dein Plan passt sich an, deine Gewichte bleiben.")
                    TileGrid { ForEach(Self.goals, id: \.0) { tile($0) } }
                    StepTile(value: weight.map(ProfileEditor.fmt) ?? "", unit: "kg Zielgewicht", step: change, hint: "Öffnet die Eingabe") {
                        text = weight.map(ProfileEditor.fmt) ?? ""; typing = true
                    }
                    Picker("Bis wann", selection: $span) {
                        Text("7 Wochen").tag("7"); Text("3 Monate").tag("13"); Text("6 Monate").tag("26")
                        if let extra { Text("\(extra)\u{00A0}Wochen").tag(extra) }     // Dauer aus der Einrichtung, passend zum Zielgewicht
                    }
                    .modifier(SegmentStyle())
                    .padding(.vertical, 4)
                    outlook
                    Button("Sichern") { save() }.buttonStyle(NowPrimaryStyle()).padding(.top, 4)
                    if let again, !again.isEmpty {
                        Button("Alle Fragen neu beantworten") { dismiss(); Task { try? await Task.sleep(nanoseconds: 600_000_000); engine.tap(again) } }
                            .buttonStyle(PlainLinkStyle())
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .sensoryFeedback(.selection, trigger: goal)
        .task { await load() }
        .onChange(of: goal) { _, _ in suggest() }
        .onChange(of: span) { _, _ in suggest() }
        .alert("Zielgewicht", isPresented: $typing) {
            TextField("kg", text: $text).keyboardType(.decimalPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { typed() }
        } message: {
            Text("Zwischen 30 und 250 kg, zum Beispiel 72,5.")
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast) }
    }

    private func tile(_ g: (String, String, String, HomeSculpture?, String)) -> some View {
        Button { goal = g.0 } label: {
            PictureTile(title: g.1, sub: g.2, height: 96, selected: goal == g.0) {
                if let s = g.3 {
                    Image(s.image(MuscleFigure.resolve(figure))).resizable().scaledToFit().padding(.top, 8)
                } else {
                    Image(g.4).resizable().scaledToFit().padding(10)
                }
            }
        }
        .buttonStyle(TilePress())
    }

    // Wann und in welchem Tempo, wenn alles nach Plan läuft
    private var outlook: some View {
        let day: String = TrendFmt.date(GlowrepShared.day(end), "d. MMMM")
        return VStack(alignment: .leading, spacing: 2) {
            Text(day).font(.title3.weight(.semibold))
            Text(paceText).font(.subheadline).foregroundStyle(Glow.sub)
        }
        .fixedSize(horizontal: false, vertical: true)
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }

    private var paceText: String {
        guard let w = weight, let n = now else { return "Trag dein Gewicht ein, dann siehst du das Tempo." }
        let per: Double = (w - n) / (Double(span) ?? 13)
        if abs(w - n) < 0.2 { return "Dein Gewicht bleibt, wie es ist." }
        let r: Double = (abs(per) * 10).rounded() / 10
        let v: String = r < 0.1 ? "Weniger als 0,1\u{00A0}kg" : "Etwa \(ProfileEditor.fmt(r))\u{00A0}kg"
        // mehr als ein Prozent des Körpergewichts pro Woche ist sehr schnell
        let fast: Bool = abs(per) > n * 0.01
        return "\(v) \(per < 0 ? "weniger" : "mehr") pro Woche\(fast ? ", das ist sehr schnell. Nimm lieber mehr Zeit." : ".")"
    }

    private func change(_ n: Int) {
        guard let base = weight ?? now else { text = ""; typing = true; return }
        weight = min(250, max(30, ((base * 2).rounded() + Double(n)) / 2))
        touched = true
    }

    private func typed() {
        let t: String = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { weight = nil; touched = true; return }
        guard let v = ProfileEditor.num(t), v >= 30, v <= 250 else {
            engine.js("toast('Bitte ein Gewicht zwischen 30 und 250 kg eingeben')")
            return
        }
        weight = v; touched = true
    }

    private func load() async {
        if let o = await engine.json("GW_GOAL.get()") as? [String: Any] {
            if let g = o["goal"] as? String, !g.isEmpty { goal = g }
            let s: String = o["span"] as? String ?? "13"
            if !["7", "13", "26"].contains(s), (Int(s) ?? 0) > 0 { extra = s }
            span = (Int(s) ?? 0) > 0 ? s : "13"
            weight = (o["goalW"] as? NSNumber)?.doubleValue
            now = (o["bw"] as? NSNumber)?.doubleValue
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }

    // neues Zielgewicht vorschlagen, solange du es nicht selbst geändert hast
    private func suggest() {
        guard loaded, !touched else { return }
        Task {
            let v = await engine.json("GW_GOAL.suggest(\(jsString(goal)),\(jsString(span)))") as? NSNumber
            if !touched { weight = v?.doubleValue }
        }
    }

    private func save() {
        let w: String = weight.map { String($0) } ?? "null"
        Task {
            _ = await engine.json("GW_GOAL.set(\(jsString(goal)),\(jsString(span)),\(w))")
            dismiss()
        }
    }
}
