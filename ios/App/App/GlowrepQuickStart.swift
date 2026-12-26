import SwiftUI

// Schneller Start (Jonas 2026-12-25, Entwürfe B1 bis B5): Ziel, Tage, Ort, dann steht der Plan.
// Erfahrung und Gewicht kommen erst vor dem ersten Training. Den Plan baut index.html (GW_QUICK).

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
    }
    let split: String
    let minutes: Int           // echte Dauer der Trainings, gerundet
    let wanted: Int            // gewählte Zeit
    let days: [Day]

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any], let list = o["days"] as? [[String: Any]], !list.isEmpty else { return nil }
        split = o["split"] as? String ?? ""
        minutes = (o["min"] as? NSNumber)?.intValue ?? 45
        wanted = (o["want"] as? NSNumber)?.intValue ?? minutes
        days = list.map { d in
            Day(id: d["k"] as? String ?? "", wd: (d["wd"] as? NSNumber)?.intValue ?? 1, title: d["title"] as? String ?? "Training",
                ex: d["ex"] as? String ?? "", names: (d["names"] as? [String] ?? []).joined(separator: ", "))
        }
    }

    // „Dreimal pro Woche der ganze Körper, je 45 Minuten.“
    var line: String {
        let often: String = ["", "Einmal", "Zweimal", "Dreimal", "Viermal", "Fünfmal", "Sechsmal"][min(max(days.count, 1), 6)]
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

struct QuickStart: View {
    private struct Option { let key: String; let title: String; let sub: String }
    private static let goals: [Option] = [
        Option(key: "muscle", title: "Muskeln aufbauen", sub: "Langsam mehr"),
        Option(key: "fat", title: "Fett verlieren", sub: "Muskeln halten"),
        Option(key: "strength", title: "Stärker werden", sub: "Schwere Sätze"),
        Option(key: "fit", title: "Fit bleiben", sub: "Kraft und Ausdauer")
    ]
    private static let places: [Option] = [
        Option(key: "gym", title: "Fitnessstudio", sub: "Geräte und Hanteln"),
        Option(key: "homedb", title: "Mit Hanteln", sub: "Zu Hause"),
        Option(key: "homebw", title: "Ohne Geräte", sub: "Zu Hause"),
        Option(key: "out", title: "Draußen", sub: "Park und Bank")
    ]
    private static let lengths = [20, 30, 45, 60, 75]
    private static let week = [1, 2, 3, 4, 5, 6, 0]

    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(MuscleFigure.key) private var figure = "auto"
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

    private var daysOK: Bool { days.count >= 2 && days.count <= 6 }

    var body: some View {
        ZStack {
            // Eins von beiden, nie übereinander: Sonst liest VoiceOver die Einrichtung unter der Einführung mit
            if tour { GlowrepTour(short: true) { engine.tourDone(); close() }.transition(.opacity) } else { questions.transition(.opacity) }
        }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, 24) }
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
                    MeterBar(share: Double(step + 1) / 3, height: 4).animation(.smooth, value: step).padding(.horizontal, 6).accessibilityHidden(true)
                    switch step {
                    case 0: goalStep
                    case 1: dayStep
                    default: placeStep
                    }
                }
            }
            .id(plan == nil ? step : 9)      // jede Frage beginnt oben
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Der Hauptknopf bleibt sichtbar: auf dem iPhone SE lag er unter dem Rand (2026-12-25)
                mainButton.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8).background { ButtonGround() }
            }
            .toolbar {
                if plan == nil {
                    if step > 0 {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { withAnimation(.smooth) { step -= 1 } } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Zurück")
                        }
                    }
                    ToolbarItem(placement: .principal) { Text("\(step + 1) von 3").font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
                }
            }
        }
    }

    @ViewBuilder private var mainButton: some View {
        if plan != nil {
            Button("Los geht es") { Task { await finish() } }.buttonStyle(NowPrimaryStyle())
        } else if step == 0 {
            Button("Weiter") { withAnimation(.smooth) { step = 1 } }.buttonStyle(NowPrimaryStyle())
        } else if step == 1 {
            Button("Weiter") { withAnimation(.smooth) { step = 2 } }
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
        TileGrid { ForEach(Self.goals, id: \.key) { tile($0, on: goal == $0.key) { goal = $1 } } }
            .sensoryFeedback(.selection, trigger: goal)
        LineCard {
            Button { goal = "health" } label: {
                HStack(spacing: 12) {
                    RowPicture(name: picture("health"), size: 48)
                    LineRow(title: "Gesund und beweglich", sub: "Rücken, Gelenke, Alltag") { PickMark(on: goal == "health") }
                }
            }
            .buttonStyle(TilePress()).accessibilityAddTraits(goal == "health" ? .isSelected : [])
        }
        Button("Sicherung einspielen") { picking = true }.buttonStyle(PlainLinkStyle())
    }

    // MARK: 2 Tage und Zeit

    private var dayHint: String {
        if days.count < 2 { return "Wähle mindestens zwei Tage." }
        if days.count > 6 { return "Ein Tag in der Woche ist zum Ausruhen da." }
        return days.count <= 4 ? "Jeder Muskel kommt jedes Mal dran" : "Die Muskeln wechseln sich ab"   // wie bkSplit
    }

    @ViewBuilder private var dayStep: some View {
        PageSay(fact: "Wann hast du Zeit?", meaning: "Drei Tage reichen für den Anfang.")
        HStack(spacing: 6) { ForEach(Self.week, id: \.self) { day($0) } }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // sieben Tage müssen nebeneinander passen
            .sensoryFeedback(.selection, trigger: days)
        BigStepper(value: "\(minutes)" + (minutes == 75 ? "+" : ""), label: "Minuten pro Training",
                   less: minutes == Self.lengths.first ? nil : { move(-1) }, more: minutes == Self.lengths.last ? nil : { move(1) })
        ValueTile(value: "\(days.count)", unit: days.count == 1 ? "Tag" : "Tage", label: dayHint)
    }

    private func move(_ by: Int) {
        let i: Int = (Self.lengths.firstIndex(of: minutes) ?? 2) + by
        if Self.lengths.indices.contains(i) { minutes = Self.lengths[i] }
    }

    private func day(_ wd: Int) -> some View {
        let on: Bool = days.contains(wd)
        let name: String = CalendarSettings.dayName(wd)
        return Button { if on { days.remove(wd) } else { days.insert(wd) } } label: {
            Text(String(name.prefix(2))).font(.body.weight(.semibold)).fixedSize()
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(on ? Glow.ink : HomeTile.card, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TilePress()).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: 3 Ort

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
        let raw = await engine.json("GW_QUICK.save({goal:\(jsString(goal)),days:[\(list)],min:\(minutes),place:\(jsString(place))})")
        busy = false
        guard let p = QuickPlan(raw) else { failed = true; return }
        withAnimation(.smooth) { plan = p }
    }

    // MARK: Ergebnis

    @ViewBuilder private func result(_ p: QuickPlan) -> some View {
        PageSay(fact: "Dein Plan steht.", meaning: p.line)
        if p.minutes + 10 <= p.wanted {
            SmallPrint("Am Anfang reichen weniger Sätze. Vor dem ersten Training fragt celado nach deiner Erfahrung und passt sie an.")
        }
        RowCard(p.days) { d in
            NavigationLink { QuickDayPage(day: d).environmentObject(engine) } label: {
                HStack(spacing: 12) {
                    ExercisePicture(ex: d.ex)
                    LineRow(title: CalendarSettings.dayName(d.wd), sub: d.names, chevron: true)
                }
            }
            .buttonStyle(TilePress())
        }
        LineCard {
            PageRow(title: "Tut dir etwas weh?", sub: "Dann kommen passende Reha-Übungen dazu", symbol: "cross") { RehaSettings() }
            RowLine()
            PageRow(title: "Machst du noch anderen Sport?", sub: "celado plant drumherum", symbol: "figure.run") { SportsPage() }
        }
        Button("Noch etwas ändern") {
            close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { engine.js("openWizard(true)") }
        }
        .buttonStyle(PlainLinkStyle())
    }

    // Die Einführung läuft gleich hier weiter. Als eigene Ansicht danach blitzte dazwischen kurz Home auf.
    private func finish() async {
        let open: Bool = await engine.json("!S.profile.tour&&!localStorage.getItem('glowrep.tour.'+DB.uid)") as? Bool ?? false
        if open { withAnimation(.smooth) { tour = true } } else { close() }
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
                Text(label).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: typed == nil ? .combine : .contain)
            knob("plus", "Mehr", more)
        }
        .animation(.snappy, value: value)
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

    // Eingetippt: nur ein Wert zwischen 30 und 250 zählt
    private var typed: Double? {
        guard let n = ProfileEditor.num(text), n >= 30, n <= 250 else { return nil }
        return (n * 10).rounded() / 10
    }

    var body: some View {
        NavigationStack {
            SettingsPage {
                PageSay(fact: "Wie schwer fangen wir an?", meaning: "Zwei Angaben, dann schlägt celado Gewichte vor.")
                // Das Gewicht zuerst: Auf dem iPhone SE lag die Frage unter dem Knopf, und die 75 kg galten ungesehen
                HomeSectionTitle(text: "Was wiegst du?")
                BigStepper(value: text, label: fromHealth ? "kg, aus Apple Health" : "kg",
                           less: kg <= 30 ? nil : { step(-1) }, more: kg >= 250 ? nil : { step(1) },
                           typed: Binding(get: { text }, set: { type($0) }), field: "Gewicht in Kilogramm")
                if typed == nil { SmallPrint("Bitte ein Gewicht zwischen 30 und 250\u{00A0}kg eingeben, zum Beispiel 72,5.") }
                HomeSectionTitle(text: "Hast du schon mit Gewichten trainiert?").padding(.top, 8)
                LineCard {
                    ForEach(Self.levels, id: \.0) { l in
                        if l.0 > 1 { RowLine() }
                        Button { level = l.0 } label: { LineRow(title: l.1) { PickMark(on: level == l.0) } }
                            .buttonStyle(TilePress()).accessibilityAddTraits(level == l.0 ? .isSelected : [])
                    }
                }
                .sensoryFeedback(.selection, trigger: level)
                Button("Ohne Vorschlag starten") { start("GW_QUICK.first(0,null)") }.buttonStyle(PlainLinkStyle())
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Training starten") { start("GW_QUICK.first(\(level),\(kg),\(fromHealth))") }.buttonStyle(NowPrimaryStyle())
                    .disabled(typed == nil).opacity(typed == nil ? 0.5 : 1)
                    .padding(.horizontal, 16).padding(.vertical, 8).background { ButtonGround() }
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
