import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

// Einstellungen im Stil von Home (Entwürfe F1 bis F14, Jonas 2026-12-25): graue Strichsymbole, eine Karte je Thema,
// Unterseiten beginnen mit einem Satz. Die Daten liegen weiter in index.html (S.profile), diese Seiten lesen und schreiben sie per JavaScript.

// MARK: - Bausteine

// Grundgerüst einer Unterseite
struct SettingsPage<Content: View>: View {
    var title = ""
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) { content() }
                .padding(.horizontal, 16).padding(.bottom, 32)
                .readableWidth()
        }
        .background(Glow.bg.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title)
        .calmBar()
    }
}

// Zeile, die eine Unterseite öffnet
struct PageRow<Page: View>: View {
    let title: String
    var sub = ""
    var symbol = ""
    var value = ""
    @ViewBuilder let page: () -> Page
    var body: some View {
        NavigationLink { page() } label: {
            LineRow(title: title, sub: sub, symbol: symbol, chevron: true) {
                if !value.isEmpty { Text(value).foregroundStyle(Glow.sub).multilineTextAlignment(.trailing) }
            }
        }
        .buttonStyle(TilePress())
    }
}

// Zeile mit Auswahl: rechts steht die Wahl, Antippen öffnet das Menü
struct PickRow: View {
    let title: String
    var sub = ""
    var symbol = ""
    @Binding var pick: String
    let options: [[String]]          // Schlüssel, Name
    @Environment(\.dynamicTypeSize) private var size
    private var choice: some View {
        HStack(spacing: 6) {
            Text(current).modifier(WholeWords()).multilineTextAlignment(size.isAccessibilitySize ? .leading : .trailing).fixedSize(horizontal: false, vertical: true)
            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
        }
        .foregroundStyle(Glow.sub)
    }
    private var current: String { options.first { $0.first == pick }.map { $0.count > 1 ? $0[1] : $0[0] } ?? "Offen" }
    var body: some View {
        Menu {
            Picker(title, selection: $pick) {
                ForEach(options, id: \.self) { o in Text(o.count > 1 ? o[1] : o[0]).tag(o[0]) }
            }
        } label: {
            Group {
                if size.isAccessibilitySize {
                    // Name und Wahl untereinander, sonst brechen beide mitten im Wort um
                    VStack(alignment: .leading, spacing: 0) {
                        LineRow(title: title, sub: sub, symbol: symbol)
                        choice.padding(.leading, symbol.isEmpty ? 0 : 37).padding(.bottom, 13)
                    }
                    .contentShape(Rectangle())
                } else {
                    LineRow(title: title, sub: sub, symbol: symbol) { choice }
                }
            }
            .menuName(title, value: current)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(current)
    }
}

// Zeile zum Eintippen einer Zahl
struct NumberRow: View {
    let title: String
    var sub = ""
    var symbol = ""
    let unit: String
    @Binding var text: String
    var body: some View {
        LineRow(title: title, sub: sub, symbol: symbol) {
            HStack(spacing: 4) {
                TextField("Offen", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    .frame(minWidth: 60, maxWidth: 90).frame(minHeight: 44)
                    .selectsAllOnFocus().accessibilityLabel(title)
                Text(unit).foregroundStyle(Glow.sub).fixedSize()
            }
        }
    }
}

struct TimeRow: View {
    let title: String
    var sub = ""
    var symbol = ""
    @Binding var time: Date
    var body: some View {
        LineRow(title: title, sub: sub, symbol: symbol) {
            DatePicker(title, selection: $time, displayedComponents: .hourAndMinute).labelsHidden().fixedSize()
        }
    }
}

// Fester Knopf unten: verschwindet, solange getippt wird, sonst rutscht er auf dem iPhone SE über das Eingabefeld
struct HideWhileTyping: ViewModifier {
    @State private var up = false
    func body(content: Content) -> some View {
        ZStack { if !up { content } }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in up = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in up = false }
    }
}

// „Fertig“ über der Tastatur, Zahlenfelder haben sonst keinen Weg zurück
// Die Zeile schwebt über dem Inhalt: Platz dafür, sonst liegt „Fertig“ auf dem Knopf unten (KI-Tester 2026-12-28)
struct KeyboardDone: ViewModifier {
    var action: () -> Void = {}
    @State private var up = false
    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { if up { Color.clear.frame(height: 56).allowsHitTesting(false) } }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in up = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in up = false }
            .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Fertig") {
                    up = false
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    action()
                }
                .fontWeight(.semibold)
            }
        }
    }
}

// Hell, dunkel oder wie das iPhone
enum GlowLook: String, CaseIterable {
    case auto, hell, dunkel
    static let key = "glowrep.look"
    var name: String { ["auto": "Automatisch", "hell": "Hell", "dunkel": "Dunkel"][rawValue] ?? "" }
    static var style: UIUserInterfaceStyle {
        let look = GlowLook(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto
        return look == .hell ? .light : look == .dunkel ? .dark : .unspecified
    }
    @MainActor static func apply() {
        for scene in UIApplication.shared.connectedScenes {
            for w in (scene as? UIWindowScene)?.windows ?? [] { w.overrideUserInterfaceStyle = style }
        }
    }
}

// MARK: - Einstellungen

struct SettingsScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @ObservedObject private var sports = SportPrefs.shared
    @ObservedObject private var studio = NowStudio.shared
    @AppStorage(GlowrepUser.key) private var name = ""
    @AppStorage(SleepPlan.wakeKey) private var wake = 420
    @AppStorage(SleepPlan.windKey) private var wind = 30
    @AppStorage(GlowLook.key) private var look = "auto"
    @State private var info = SettingsInfo()
    @State private var leave = false

    var body: some View {
        NavigationStack {
            root
                .toolbar { SheetClose { engine.closeSettings() } }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast).environmentObject(engine) }
        .sheet(isPresented: Binding(get: { engine.settingsOpen && engine.sheetShown.wrappedValue },
                                    set: { engine.sheetShown.wrappedValue = $0 })) {
            SheetScreen().environmentObject(engine)
        }
    }

    private var root: some View {
        SettingsPage(title: "Einstellungen") {
            NavigationLink { ProfileEditor() } label: { profile }.buttonStyle(TilePress())
            HomeSectionTitle(text: "Training").padding(.top, 8)
            LineCard {
                PageRow(title: "Pausen und Aufwärmen", sub: info.rest, symbol: "timer") { PauseSettings() }
                RowLine()
                PageRow(title: "Deine Orte", sub: places, symbol: "mappin.and.ellipse") { PlacesSettings() }
                RowLine()
                PageRow(title: "Deine Sportarten", sub: sportsText, symbol: "figure.run") { SportsPage() }
                RowLine()
                PageRow(title: "Beschwerden und Reha", sub: info.reha, symbol: "cross") { PainPage() }
            }
            HomeSectionTitle(text: "Alltag").padding(.top, 8)
            LineCard {
                PageRow(title: "Supplemente", sub: info.supps == 0 ? "Noch keine" : "\(info.supps) am Tag", symbol: "pills") { SuppEditor() }
                RowLine()
                PageRow(title: "Kalender", sub: info.cal, symbol: "calendar") { CalendarSettings() }
                RowLine()
                PageRow(title: "Erinnerungen", sub: "Training, Schlaf, Supplemente", symbol: "bell") { ReminderSettings() }
                RowLine()
                PageRow(title: "Schlafzeiten", sub: sleep, symbol: "moon") { SleepSettings() }
            }
            HomeSectionTitle(text: "Verbunden").padding(.top, 8)
            LineCard {
                PageRow(title: "Apple Health", sub: coach.found.isEmpty ? "Noch keine Daten" : "Schlaf, Puls, Gewicht, Sport", symbol: "heart",
                        value: coach.found.isEmpty ? "" : "An") { HealthSetup() }
                RowLine()
                PageRow(title: "Deine Apps und Uhren", sub: "Wer Daten liefert", symbol: "link") { ConnectAppsPage() }
                RowLine()
                PageRow(title: "Apple-KI", sub: "Rechnet auf dem iPhone", symbol: "sparkles", value: CeladoAI.available ? "An" : "Aus") { AISettings() }
            }
            HomeSectionTitle(text: "App").padding(.top, 8)
            LineCard {
                PickRow(title: "Aussehen", symbol: "sun.max", pick: $look, options: GlowLook.allCases.map { [$0.rawValue, $0.name] })
                RowLine()
                PageRow(title: "Daten und Sicherung", sub: info.email.isEmpty ? "Alles auf diesem iPhone" : "In deinem Konto gesichert", symbol: "square.and.arrow.up") { DataSettings() }
                RowLine()
                Link(destination: URL(string: "https://adomueller-debug.github.io/glowrep/datenschutz.html")!) {
                    LineRow(title: "Datenschutz", symbol: "lock") {
                        Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                }
                .buttonStyle(TilePress())
                RowLine()
                OpenRow(title: "Einführung noch einmal ansehen", symbol: "play") {
                    engine.closeSettings()
                    engine.watchTour()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { engine.js("window.openTour && openTour()") }
                }
            }
            if !info.email.isEmpty {
                Button("Abmelden") { leave = true }.buttonStyle(PlainLinkStyle()).padding(.top, 8)
            }
            Text("celado \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                .font(.footnote).foregroundStyle(Glow.sub).frame(maxWidth: .infinity)
        }
        .onChange(of: look) { _, _ in GlowLook.apply() }
        .confirmationDialog("Abmelden?", isPresented: $leave, titleVisibility: .visible) {
            Button("Abmelden", role: .destructive) {
                engine.closeSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.js("window.GB&&GB.logout&&GB.logout()") }
            }
            DialogCancel()
        } message: { Text("Deine Daten bleiben in deinem Konto. Beim nächsten Anmelden sind sie wieder da. Ohne Konto beginnt celado hier leer.") }
        .task { await sports.load(engine) }
        .onAppear { Task { info = await SettingsInfo.load(engine) } }
    }

    private var profile: some View {
        HStack(spacing: 14) {
            Text(GlowrepUser.initials(of: name).isEmpty ? "?" : GlowrepUser.initials(of: name))
                .font(.title3.weight(.semibold)).foregroundStyle(Glow.ink)
                .frame(width: 56, height: 56).background(HomeTile.tray, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? "Dein Profil" : name).font(.headline)
                Text(info.goal).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }

    private var sportsText: String {
        if sports.picks.isEmpty { return sports.configured ? "Nur Fitnessstudio" : "Noch nicht gewählt" }
        let n: [String] = sports.picks.map(\.name)
        return n.prefix(3).joined(separator: ", ") + (n.count > 3 ? " und \(n.count - 3) mehr" : "")
    }
    private var places: String {
        let n = studio.studios.count
        let a: String = n == 0 ? "Noch kein Studio" : n == 1 ? "Ein Studio" : "\(CountWord.of(n, start: true)) Studios"
        return studio.hasHome ? a + ", Zuhause" : a
    }
    private var sleep: String {
        let t = SleepPlan.times(wake: wake, wind: wind, need: SleepPlan.tonight().total)
        return "\(CoachMath.clock(t.bed)) bis \(CoachMath.clock(t.wake))"
    }
}

// Kurze Zusätze unter den Zeilen
struct SettingsInfo {
    var goal = "Ziel, Körper und Konto"
    var rest = "Wie im Plan"
    var reha = "Keine"
    var supps = 0
    var cal = "Tage und Uhrzeiten"
    var email = ""

    @MainActor static func load(_ engine: GlowrepEngine) async -> SettingsInfo {
        var i = SettingsInfo()
        let js = """
        (function(){var P=S.profile.plan||{},g=GA_Q.find(function(x){return x.k==='goal';}),o=g?g.o.find(function(x){return String(x[0])===String(P.goal);}):null,T=calTimes();
          return {goal:o?o[1]:'',n:Object.keys(DAYS).length,rc:num(S.profile.restC),ri:num(S.profile.restI),
            reha:rehaOn()?rehaAreas().map(function(k){return REHA[k]?REHA[k].t:'';}).filter(Boolean):null,
            supps:suppDue(today()).length,cal:!!(S.profile.cal&&S.profile.cal.on&&calSubOK()),wk:T.wk,
            mail:window.GB&&GB.mail?GB.mail():''};})()
        """
        guard let o = await engine.json(js) as? [String: Any] else { return i }
        let days: Int = (o["n"] as? NSNumber)?.intValue ?? 0
        let goal: String = o["goal"] as? String ?? ""
        if days > 0 { i.goal = (goal.isEmpty ? "" : goal + ", ") + (days == 1 ? "ein Tag pro Woche" : "\(days) Tage pro Woche") }
        i.rest = o["rc"] is NSNumber || o["ri"] is NSNumber ? "Eigene Pausenzeiten" : "Pausen wie im Plan"
        if let r = o["reha"] as? [String] { i.reha = r.isEmpty ? "An, noch kein Bereich" : r.joined(separator: ", ") }
        i.supps = (o["supps"] as? NSNumber)?.intValue ?? 0
        i.cal = o["cal"] as? Bool == true ? "Im Kalender abonniert" : "Training um \(o["wk"] as? String ?? "16:30") Uhr"
        i.email = o["mail"] as? String ?? ""
        return i
    }
}

// MARK: - Pausen und Aufwärmen

struct PauseSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var big = ""
    @State private var small = ""
    @State private var own = 0
    @State private var sound = true
    @State private var warm = "erg"
    @State private var mob = true
    @State private var warms: [[String]] = []
    @State private var loaded = false

    private static func list(_ s: [Int]) -> [[String]] {
        [["", "Wie im Plan"]] + s.map { ["\($0)", $0 < 60 ? "\($0) s" : $0 % 60 == 0 ? "\($0 / 60) min" : "\($0 / 60):\(String(format: "%02d", $0 % 60)) min"] }
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: "Wie lange pausierst du?", meaning: "Schwere Übungen brauchen mehr Zeit als leichte.")
            LineCard {
                PickRow(title: "Große Übungen", sub: "Kniebeuge, Bankdrücken, Rudern", pick: $big, options: Self.list([90, 120, 150, 180, 240]))
                RowLine()
                PickRow(title: "Kleine Übungen", sub: "Seitheben, Curls, Waden", pick: $small, options: Self.list([45, 60, 75, 90, 120]))
                RowLine()
                SwitchRow(title: "Ton am Ende der Pause", sub: "Kurz und leise, solange celado offen ist", on: $sound)
            }
            if own > 0 {
                LineCard {
                    LineRow(title: own == 1 ? "Eine Übung mit eigener Pause" : "\(CountWord.of(own, start: true)) Übungen mit eigener Pause")
                    RowLine()
                    Button { engine.saveProfile("delete S.profile.restEx"); withAnimation(GlowMotion.swap) { own = 0 } } label: {
                        Text("Wieder wie im Plan").font(.body.weight(.semibold)).foregroundStyle(Glow.ink)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            SmallPrint("Für eine einzelne Übung hältst du in der Pause „+15 s“ gedrückt, dann merkt sich celado die Länge.")
            HomeSectionTitle(text: "Aufwärmen").padding(.top, 8)
            LineCard {
                PickRow(title: "Womit?", pick: $warm, options: warms)
                RowLine()
                SwitchRow(title: "Beweglichkeit", sub: "Kurze Übungen vor dem ersten Satz", on: $mob)
            }
        }
        .task {
            let js = "{c:String(S.profile.restC||''),i:String(S.profile.restI||''),n:Object.keys(S.profile.restEx||{}).length,s:S.profile.sound!==false,w:S.profile.warm||'erg',m:S.profile.mob!==false,o:WARM_OPT.map(function(x){return [x[0],x[1]];})}"
            guard let o = await engine.json(js) as? [String: Any] else { return }
            loaded = false
            big = o["c"] as? String ?? ""; small = o["i"] as? String ?? ""
            own = (o["n"] as? NSNumber)?.intValue ?? 0
            sound = o["s"] as? Bool ?? true
            warm = o["w"] as? String ?? "erg"; mob = o["m"] as? Bool ?? true
            warms = o["o"] as? [[String]] ?? []
            try? await Task.sleep(nanoseconds: 50_000_000)
            loaded = true
        }
        .onChange(of: big) { _, v in rest("restC", v) }
        .onChange(of: small) { _, v in rest("restI", v) }
        .onChange(of: sound) { _, v in if loaded { engine.saveProfile("S.profile.sound=\(v)") } }
        .onChange(of: warm) { _, v in if loaded { engine.saveProfile("S.profile.warm=\(jsString(v))") } }
        .onChange(of: mob) { _, v in if loaded { engine.saveProfile("S.profile.mob=\(v)") } }
    }

    private func rest(_ key: String, _ v: String) {
        guard loaded else { return }
        engine.saveProfile(Int(v).map { "S.profile.\(key)=\($0)" } ?? "delete S.profile.\(key)")
    }
}

// MARK: - Erinnerungen

struct ReminderSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var supps = SuppStore()
    @AppStorage(NowNotes.trainKey) private var train = true
    @AppStorage(NowNotes.bedKey) private var bed = true
    @AppStorage(NowNotes.weekKey) private var week = false
    @AppStorage(SleepPlan.windKey) private var wind = 30
    @State private var status = "on"
    @State private var trainTime = ""
    @State private var trainOwn = false
    @Environment(\.scenePhase) private var phase

    @AppStorage(QuietHours.onKey) private var quiet = false
    @AppStorage(QuietHours.fromKey) private var quietFrom = QuietHours.standard.from
    @AppStorage(QuietHours.toKey) private var quietTo = QuietHours.standard.to

    private func clock(_ m: Binding<Int>) -> Binding<Date> {
        Binding(get: { Calendar.current.date(bySettingHour: m.wrappedValue / 60, minute: m.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
                set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); m.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) })
    }

    private func allow() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        status = await GlowrepReminders.shared.status()
        await NowNotes.schedule(engine, force: true)
    }

    // Ohne Erlaubnis kommt keine Mitteilung: dann steht jeder Schalter auf aus. Einschalten fragt nach der Erlaubnis und
    // schaltet nur diese eine Erinnerung ein (KI-Tester 2026-12-28: Schalter an, Home „Noch aus“)
    private func gate(_ b: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { status == "on" && b.wrappedValue }, set: { v in
            guard status != "on" else { b.wrappedValue = v; return }
            guard v else { return }
            if status == "denied" {
                if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) }
                return
            }
            train = false; bed = false; week = false
            if supps.notify { supps.setNotify(false, engine) }
            b.wrappedValue = true
            Task { await allow() }
        })
    }

    private var count: Int { [train, bed, week, supps.notify && !supps.items.isEmpty].filter { $0 }.count }
    private var times: String {
        let t = Set(supps.items.flatMap(\.times)).sorted()
        return t.isEmpty ? "Noch keine eingetragen" : t.joined(separator: ", ") + "\u{00A0}Uhr"
    }

    var body: some View {
        SettingsPage {
            if status == "denied" {
                PageSay(fact: "Mitteilungen sind aus.", meaning: "Erlaube sie in den iPhone-Einstellungen, dann kann celado dich erinnern.")
                Button("iPhone-Einstellungen öffnen") {
                    if let u = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(u) }
                }
                .buttonStyle(NowPrimaryStyle()).padding(.bottom, 6)
            } else {
                if status == "ask" {
                    PageSay(fact: "Mitteilungen sind noch nicht erlaubt.", meaning: "Erst danach kann celado dich erinnern.")
                    Button("Erinnerungen erlauben") { Task { await allow() } }.buttonStyle(NowPrimaryStyle()).padding(.bottom, 6)
                } else {
                PageSay(fact: count == 0 ? "Keine Erinnerungen." : count == 1 ? "Eine Erinnerung ist an." : "\(CountWord.of(count, start: true)) Erinnerungen sind an.",
                        meaning: "Sie kommen nur, wenn noch etwas offen ist.")
                }
            }
            LineCard {
                SwitchRow(title: "Training", sub: trainTime.isEmpty ? "An Trainingstagen" : trainOwn ? "30\u{00A0}min bevor es beginnt" : "An Trainingstagen, gegen \(trainTime)\u{00A0}Uhr", symbol: "dumbbell", on: gate($train))
                RowLine()
                // Ohne Supplemente gibt es nichts zu erinnern: kein Schalter, der an aussieht
                if supps.items.isEmpty {
                    LineRow(title: "Supplemente", sub: times, symbol: "pills") { EmptyView() }
                } else {
                    SwitchRow(title: "Supplemente", sub: times, symbol: "pills", on: gate(Binding(get: { supps.notify }, set: { supps.setNotify($0, engine) })))
                }
                RowLine()
                SwitchRow(title: "Schlafenszeit", sub: wind > 0 ? "\(wind) min vorher" : "Zur Schlafenszeit", symbol: "moon", on: gate($bed))
                RowLine()
                SwitchRow(title: "Wochenrückblick", sub: "Sonntag, 18:00\u{00A0}Uhr", symbol: "chart.bar", on: gate($week))
            }
            LineCard {
                SwitchRow(title: "Ruhezeit", sub: quiet ? "Mitteilungen kommen ohne Ton" : "Nachts ohne Ton", symbol: "bell.slash", on: $quiet)
                if quiet {
                    RowLine()
                    TimeRow(title: "Von", time: clock($quietFrom))
                    RowLine()
                    TimeRow(title: "Bis", time: clock($quietTo))
                }
            }
            SmallPrint("Was zeitlich nah beieinander liegt, kommt als eine Mitteilung. Supplemente hakst du dort direkt mit „Genommen“ ab.")
        }
        .task {
            await supps.load(engine)
            status = await GlowrepReminders.shared.status()
            trainTime = await engine.json("calTimes().wk") as? String ?? ""
            trainOwn = await engine.json("GW_NOTES.own()") as? Bool ?? false
        }
        .onChange(of: phase) { _, p in if p == .active { Task { status = await GlowrepReminders.shared.status() } } }
        // Schon geplante Mitteilungen mit der neuen Ruhezeit neu anlegen
        .onChange(of: "\(quiet)\(quietFrom)|\(quietTo)") { _, _ in
            supps.setNotify(supps.notify, engine)
            SleepPlan.refresh()
            Task { await NowNotes.schedule(engine, force: true) }
        }
        .onChange(of: "\(train)\(bed)\(week)") { _, _ in
            Task {
                if status == "on" { await NowNotes.schedule(engine, force: true) }
            }
        }
    }
}

// MARK: - Schlafzeiten

struct SleepSettings: View {
    var body: some View {
        SettingsPage {
            PageSay(fact: "Wann schläfst du?", meaning: "Aus Aufstehen und Schlafbedarf rechnet celado, wann du ins Bett solltest.")
            SleepPlanCard()
            SmallPrint("Antippen zum Ändern: Aufstehen, Schlafbedarf und Abschalten.")
        }
    }
}

// MARK: - Daten und Sicherung

struct DataSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var state = "synced"
    @State private var mail = ""
    @State private var guest = false
    @State private var loaded = false
    @State private var trainings = 0
    @State private var weights = 0
    @State private var saved: Date?
    @State private var shareHealth = false      // nur Konten von vor dem 25.12.2026: Health-Werte liegen im Konto
    @State private var sharePain = false
    @State private var dropping: Drop?
    @State private var account = false
    @ObservedObject private var photos = BodyPhotos.shared
    @ObservedObject private var bodyStore = BodyStore.shared
    private var measured: Int { bodyStore.all.values.reduce(0) { $0 + $1.count } }
    @State private var picking = false
    @State private var backup: String?
    @State private var reset = false
    @State private var note: String?

    // Was aus dem Konto verschwindet, wenn man den Schalter ausschaltet
    enum Drop: String { case pain, hk }

    var body: some View {
        SettingsPage {
            PageSay(fact: say.0, meaning: say.1)
            counts
            if loaded, guest {
                NoteTile(title: "Neues iPhone?", text: "Mit deinem iPhone-Backup kommt celado samt Daten mit. Ohne Backup sind sie weg, wenn du celado löschst oder das iPhone verlierst.")
            }
            LineCard {
                if loaded, guest {
                    OpenRow(title: "Zusätzlich online sichern", sub: "Mit einem kostenlosen Konto", symbol: "icloud.and.arrow.up") { account = true }
                    RowLine()
                }
                OpenRow(title: "Sicherung als Datei", sub: "Zum Aufheben oder Verschicken", symbol: "square.and.arrow.up") { engine.js("exportBackup()") }
                RowLine()
                OpenRow(title: "Sicherung einspielen", sub: "Aus einer Datei", symbol: "doc") { picking = true }
                RowLine()
                OpenRow(title: "Als Tabelle ausgeben", sub: "Alle Trainings und Messungen", symbol: "tablecells") { engine.js("exportTable()") }
            }
            if let note { SmallPrint(note) }
            if loaded, !guest, !mail.isEmpty { inAccount }
            Button("Alles zurücksetzen") { reset = true }.buttonStyle(DangerButtonStyle()).padding(.top, 10)
            SmallPrint(guest ? "Das löscht alle Trainings, Ziele und Gewichte von diesem iPhone." : "Das löscht alle Trainings, Ziele und Gewichte. Dein Konto bleibt.")
        }
        .task(id: engine.dataRev) { await load() }
        .sheet(isPresented: $account) { AccountSheet().environmentObject(engine) }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText]) { r in
            guard case .success(let url) = r else { return }
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: url), let s = String(data: d, encoding: .utf8) { backup = s } else { note = "Die Datei ließ sich nicht öffnen." }
        }
        .modifier(DataDialogs(backup: $backup, reset: $reset, dropping: $dropping, later: later))
    }

    private var counts: some View {
        LineCard {
            LineRow(title: "Trainings") { Text("\(trainings)").monospacedDigit().foregroundStyle(Glow.sub) }
            RowLine()
            LineRow(title: "Messungen", sub: "Gewicht und Körperwerte") { Text("\(weights + measured)").monospacedDigit().foregroundStyle(Glow.sub) }
            RowLine()
            LineRow(title: "Fotos", sub: "Nur auf diesem iPhone") { Text("\(photos.shots.count)").monospacedDigit().foregroundStyle(Glow.sub) }
        }
    }

    @ViewBuilder private var inAccount: some View {
        HomeSectionTitle(text: "Was ins Konto geht").padding(.top, 8)
        LineCard {
            LineRow(title: "Trainings, Plan und Ziele", sub: "Gehört immer dazu", symbol: "dumbbell")
            RowLine()
            SwitchRow(title: "Beschwerden und Schmerz", sub: sharePain ? "Liegen im Konto" : "Bleiben auf dem iPhone", symbol: "cross",
                      on: Binding(get: { sharePain }, set: { v in if v { sharePain = true; share(.pain, true) } else { dropping = .pain } }))
            RowLine()
            if shareHealth {
                SwitchRow(title: "Puls und Gewicht aus Health", sub: "Liegen im Konto", symbol: "heart",
                          on: Binding(get: { true }, set: { v in if !v { dropping = .hk } }))
            } else {
                LineRow(title: "Puls und Gewicht aus Health", sub: "Bleiben auf dem iPhone", symbol: "heart")
            }
        }
        SmallPrint("Angemeldet als \(mail).")
    }

    private func share(_ k: Drop, _ on: Bool) {
        engine.js("PRV.set(\(jsString(k.rawValue)),\(on))")
        later()
    }

    private func later() { Task { try? await Task.sleep(for: .milliseconds(700)); await load() } }

    private func load() async {
        let expr = "{s:S.sync,g:!!GB.guest,m:GB.mail(),hk:!PRV.cutH(S.profile),p:!PRV.cutC(S.profile),n:trSessions('2000-01-01',today()).length,w:(S.profile.bw||[]).length}"
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        state = o["s"] as? String ?? ""
        guest = o["g"] as? Bool ?? false
        mail = o["m"] as? String ?? ""
        shareHealth = o["hk"] as? Bool ?? false
        sharePain = o["p"] as? Bool ?? false
        trainings = (o["n"] as? NSNumber)?.intValue ?? 0
        weights = (o["w"] as? NSNumber)?.intValue ?? 0
        saved = GlowrepStore.saved
        loaded = true
    }

    private var savedText: String {
        guard let saved else { return "Jeder Satz wird sofort gespeichert." }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        if Calendar.current.isDateInToday(saved) {
            f.dateFormat = "H:mm"
            return "Zuletzt gespeichert heute um \(f.string(from: saved))\u{00A0}Uhr."
        }
        f.dateFormat = "d. MMMM"
        return "Zuletzt gespeichert am \(f.string(from: saved))."
    }

    private var say: (String, String) {
        if guest { return ("Alles auf diesem iPhone.", savedText) }
        switch state {
        case "synced": return ("Alles gesichert.", "Plan, Trainings und Gewicht liegen in deinem Konto. Fotos, Schlaf und Werte aus Apple Health bleiben auf diesem iPhone.")
        case "nodb": return ("Gerade nicht verbunden.", "Eingaben bleiben auf diesem iPhone.")
        case "local": return ("Gerade keine Verbindung.", "celado überträgt alles, sobald du wieder online bist.")
        default: return ("Verbindung läuft.", "Eingaben sind auf dem iPhone gesichert.")
        }
    }
}

// Rückfragen der Seite „Daten und Sicherung“
struct DataDialogs: ViewModifier {
    @Binding var backup: String?
    @Binding var reset: Bool
    @Binding var dropping: DataSettings.Drop?
    let later: () -> Void
    @EnvironmentObject var engine: GlowrepEngine

    func body(content: Content) -> some View {
        content
            // Einspielen überschreibt gleichnamige Einträge: vorher fragen
            .confirmationDialog("Sicherung einspielen?", isPresented: Binding(get: { backup != nil }, set: { if !$0 { backup = nil } }), titleVisibility: .visible) {
                Button("Einspielen") {
                    if let b = backup { engine.js("importBackup(new Blob([\(jsString(b))]))") }
                    backup = nil
                    later()
                }
                DialogCancel { backup = nil }
            } message: { Text("Trainings und Einstellungen aus der Datei ersetzen gleiche Einträge in celado.") }
            .confirmationDialog("Alle Daten zurücksetzen?", isPresented: $reset, titleVisibility: .visible) {
                Button("Alles löschen", role: .destructive) { engine.js("resetAll()"); later() }
                DialogCancel()
            } message: { Text("Alle Trainings, Ziele und Gewichte werden gelöscht. Das lässt sich nicht rückgängig machen.") }
            .confirmationDialog("Aus dem Konto nehmen?", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }), titleVisibility: .visible) {
                Button("Aus dem Konto löschen", role: .destructive) {
                    if let d = dropping { engine.js("PRV.set(\(jsString(d.rawValue)),false)") }
                    dropping = nil
                    later()
                }
                DialogCancel { dropping = nil }
            } message: {
                Text(dropping == .hk ? "Puls und Gewicht aus Apple Health stehen dann nur noch auf diesem iPhone. Auf anderen Geräten fehlen sie."
                                     : "Beschwerden und Schmerzwerte stehen dann nur noch auf diesem iPhone. Auf anderen Geräten fehlen sie.")
            }
    }
}

// MARK: - Apple-KI

struct AISettings: View {
    @AppStorage(NowPhrase.offKey) private var aiOff = false
    @AppStorage(NowPhrase.logKey) private var lastLog = ""
    @State private var testing = false
    @State private var testResult: String?
    @State private var status = CeladoAI.status
    @State private var on = CeladoAI.available
    @State private var feedback = AIFeedback.all
    @Environment(\.scenePhase) private var phase

    @AppStorage(AIUse.ask.key) private var askOff = false
    @AppStorage(AIUse.photo.key) private var photoOff = false
    @AppStorage(AIUse.plan.key) private var planOff = false
    @AppStorage(AIUse.voice.key) private var voiceOff = false
    @AppStorage(AIUse.pain.key) private var painOff = false

    private func not(_ b: Binding<Bool>) -> Binding<Bool> { Binding(get: { !b.wrappedValue }, set: { b.wrappedValue = !$0 }) }

    var body: some View {
        SettingsPage {
            if on { PageSay(fact: "celado denkt auf deinem iPhone.", meaning: "Nichts davon geht ins Netz.") }
            else { PageSay(fact: "Die Apple-KI läuft gerade nicht.", meaning: status) }
            if !on {
                Button("iPhone-Einstellungen öffnen") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .buttonStyle(SoftButtonStyle())
            }
            LineCard {
                SwitchRow(title: "Sätze auf Home", sub: "Persönlich statt vorgefertigt", symbol: "text.bubble", on: not($aiOff))
                RowLine()
                SwitchRow(title: "Frag celado", sub: "Antworten aus deinen Daten", symbol: "sparkles", on: not($askOff))
                RowLine()
                SwitchRow(title: "Geräte erkennen", sub: "Per Foto im Studio", symbol: "camera", on: not($photoOff))
                RowLine()
                SwitchRow(title: "Pläne verstehen", sub: "Wenn du in Worten sagst, was du willst", symbol: "doc.text", on: not($planOff))
                RowLine()
                SwitchRow(title: "Sätze eintragen", sub: "Per Sprache", symbol: "mic", on: not($voiceOff))
                RowLine()
                SwitchRow(title: "Beschwerden", sub: "Du beschreibst, was weh tut", symbol: "bandage", on: not($painOff))
            }
            if askOff { SmallPrint("Der runde Knopf neben der Leiste unten ist damit weg. Hier schaltest du ihn wieder ein.") }
            LineCard { LineRow(title: "Mit Siri starten", sub: "„Starte mein Training in celado“", symbol: "waveform") }
            // Zeigt genau, ob und warum ein Home-Text (mit Funken) kommt oder nicht
            VStack(alignment: .leading, spacing: 10) {
                Text("Funktioniert es?").font(.body.weight(.semibold))
                Text(testResult ?? (lastLog.isEmpty ? "Noch kein Satz versucht. Öffne einmal Home." : "Letzter Satz auf Home: " + lastLog))
                    .font(.subheadline).foregroundStyle(Glow.sub).textSelection(.enabled)
                Button { Task { testing = true; testResult = await NowPhrase.shared.test(); testing = false } } label: {
                    HStack(spacing: 8) { if testing { ProgressView() }; Text(testing ? "Wird getestet" : "Jetzt testen") }
                }
                .buttonStyle(SoftButtonStyle()).disabled(testing)
            }
            .fixedSize(horizontal: false, vertical: true)
            .modifier(TileBack())
            // Rückmeldungen (Daumen in Frag celado, lange drücken auf den Home-Satz): teilen, löschen
            if !feedback.isEmpty {
                let good: Int = feedback.filter { $0["gut"] == "1" }.count
                LineCard {
                    ShareLink(item: AIFeedback.text) {
                        LineRow(title: "Deine Rückmeldungen teilen", sub: "\(good) gut, \(feedback.count - good) passt nicht", symbol: "hand.thumbsup", chevron: true)
                    }
                    .buttonStyle(TilePress())
                    RowLine()
                    Button { AIFeedback.clear(); withAnimation(GlowMotion.swap) { feedback = [] } } label: {
                        Text("Rückmeldungen löschen").font(.body.weight(.semibold)).foregroundStyle(.red)
                            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            SmallPrint("Braucht ein iPhone mit Apple Intelligence. Ohne nimmt celado fertige Sätze.")
        }
        // Zurück aus den iPhone-Einstellungen: Stand neu lesen
        .onChange(of: phase) { _, p in if p == .active { refresh() } }
        .onAppear { refresh() }
    }

    private func refresh() { status = CeladoAI.status; on = CeladoAI.available; feedback = AIFeedback.all }
}

// MARK: - Profil

struct ProfileEditor: View {
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(GlowrepUser.key) private var name = ""
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var draft = ""
    @State private var loaded = false
    @State private var weight = ""
    @State private var goalWeight = ""
    @State private var goal = ""
    @State private var span = ""
    @State private var rate = ""
    @State private var exp = ""
    @State private var focus = ""
    @State private var opts: [String: [[String]]] = [:]
    @State private var email = ""
    @State private var count = 0
    @State private var weeks = 0
    @State private var streak = 0
    @State private var per: [Double] = []
    @State private var ageText = ""
    @State private var heightText = ""
    @State private var health: (Date, Double)?
    @State private var askDelete = false
    @State private var account = false
    @State private var leave = false

    private var meaning: String {
        let t: String = count == 1 ? "ein Training geschafft" : "\(count) Trainings geschafft"
        if count == 0 { return "Dein erstes Training wartet." }
        return weeks < 1 ? "Schon \(t)." : "Seit \(weeks == 1 ? "einer Woche" : CountWord.of(weeks) + " Wochen") dabei, \(t)."
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: name.isEmpty ? "Hallo." : "Hallo \(name).", meaning: meaning)
            if count > 0 {
                HomeTileRow {
                    ValueTile(value: "\(count)", label: count == 1 ? "Training" : "Trainings") {
                        DayBars(bars: per.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: "", value: $0.element) }, on: "\(per.count - 1)", height: 34)
                    }
                    ValueTile(value: "\(streak)", unit: streak == 1 ? "Woche" : "Wochen", label: "in Folge im Plan") {
                        MeterBar(share: Double(min(streak, 12)) / 12)
                    }
                }
            }
            person
            goals
            LineCard {
                OpenRow(title: "Plan neu erstellen", sub: "Mit anderen Tagen oder anderem Schwerpunkt", symbol: "arrow.triangle.2.circlepath") {
                    engine.closeSettings()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { engine.js("openWizard(true)") }
                }
            }
            if loaded { LineCard {
                if email.isEmpty {
                    OpenRow(title: "Konto anlegen oder anmelden", sub: "Sichert deine Trainings und bringt sie auf andere Geräte", symbol: "person.crop.circle.badge.plus") { account = true }
                } else {
                    OpenRow(title: "Abmelden", sub: "Deine Daten bleiben im Konto", symbol: "rectangle.portrait.and.arrow.right") { leave = true }
                }
            } }
            if !email.isEmpty {
                Button("Konto löschen") { askDelete = true }.buttonStyle(DangerButtonStyle()).padding(.top, 10)
                SmallPrint("Angemeldet als \(email). Beim Löschen verschwinden dein Konto, alle Trainings, Ziele und Gewichte vom Server. Was in Apple Health steht, bleibt dort.")
            }
        }
        .modifier(KeyboardDone { saveName(); saveWeight(); saveBody() })
        .modifier(ProfileAccount(account: $account, leave: $leave))
        .confirmationDialog("Konto löschen?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Konto endgültig löschen", role: .destructive) {
                engine.closeSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.js("window.GB&&GB.deleteAccount&&GB.deleteAccount(true)") }
            }
            DialogCancel()
        } message: {
            Text("Dein Konto und alle Daten werden endgültig gelöscht. Das lässt sich nicht rückgängig machen.")
        }
        .task { await load() }
        .onDisappear { saveName(); saveWeight(); saveBody() }
        .modifier(ProfileSaver(loaded: loaded, goal: goal, span: span, rate: rate, exp: exp, goalWeight: goalWeight))
    }

    private var person: some View {
        LineCard {
            LineRow(title: "Name") {
                TextField("Vorname", text: $draft).multilineTextAlignment(.trailing).textContentType(.givenName).submitLabel(.done)
                    .onSubmit(saveName).frame(maxWidth: 180, minHeight: 44).accessibilityLabel("Name")
            }
            RowLine()
            if let a = coach.healthAge() {
                LineRow(title: "Alter", sub: "Aus Apple Health") { Text("\(a)\u{00A0}Jahre").foregroundStyle(Glow.sub).fixedSize() }
            } else {
                NumberRow(title: "Alter", unit: "Jahre", text: $ageText)
            }
            RowLine()
            NumberRow(title: "Größe", unit: "cm", text: $heightText)
            RowLine()
            NumberRow(title: "Gewicht", unit: "kg", text: $weight)
            if let h = health, abs(h.1 - (Self.num(weight) ?? 0)) >= 0.1 {
                Button("\(Self.fmt(h.1))\u{00A0}kg aus Apple Health übernehmen") { weight = Self.fmt(h.1); saveWeight() }.buttonStyle(PlainLinkStyle()).padding(.bottom, 8)
            }
            RowLine()
            PickRow(title: "Figur in der App", pick: $figure,
                    options: [["auto", MuscleFigure.healthFemale ? "Automatisch (Frau)" : "Automatisch"], ["m", "Mann"], ["w", "Frau"]])
        }
    }

    // Zielgewicht, Zeitraum und Tempo passen nicht zusammen (KI-Tester 2026-12-24: 8 kg in 3 Monaten bei „ca. 0,5 %“)
    private var paceHint: String? {
        guard let now = Self.num(weight), let to = Self.num(goalWeight), let weeks = Double(span), let r = Double(rate),
              now > to, weeks > 0, r > 0 else { return nil }
        let need: Double = (now - to) / weeks, pace: Double = now * r / 100
        guard need > pace * 1.2 else { return nil }
        return "Für \(Self.fmt(to))\u{00A0}kg in diesem Zeitraum wären etwa \(Self.fmt(need))\u{00A0}kg pro Woche nötig. Dein Tempo bringt etwa \(Self.fmt(pace))\u{00A0}kg."
    }

    // Muskelaufbau mit niedrigerem Zielgewicht: nachfragen statt still beides stehen lassen (Test neuer Nutzer 2026-12-26)
    private var mixHint: String? {
        guard goal == "muscle", let now = Self.num(weight), let to = Self.num(goalWeight), to < now - 0.4 else { return nil }
        let name: String = (opts["goal"] ?? []).first { $0.first == "recomp" }?.last ?? "Fett verlieren und Muskeln aufbauen"
        return "Dein Zielgewicht liegt unter deinem Gewicht. Dazu passt das Ziel „\(name)“."
    }

    @ViewBuilder private var goals: some View {
        LineCard {
            PickRow(title: "Ziel", symbol: "target", pick: $goal, options: opts["goal"] ?? [])
            RowLine()
            NumberRow(title: "Zielgewicht", symbol: "scalemass", unit: "kg", text: $goalWeight)
            RowLine()
            PickRow(title: "Zeitraum", symbol: "calendar", pick: $span, options: opts["span"] ?? [])
            if goal == "fat" || goal == "recomp" {
                RowLine()
                PickRow(title: "Tempo beim Abnehmen", symbol: "speedometer", pick: $rate, options: opts["rate"] ?? [])
            }
            RowLine()
            PickRow(title: "Erfahrung", symbol: "chart.bar", pick: $exp, options: opts["exp"] ?? [])
            RowLine()
            LineRow(title: "Schwerpunkt", symbol: "figure.strengthtraining.traditional") {
                Text((opts["focus"] ?? []).first { $0.first == focus }?.last ?? "Offen").foregroundStyle(Glow.sub).multilineTextAlignment(.trailing)
            }
        }
        if let paceHint, goal == "fat" || goal == "recomp" { NoteTile(title: "Das passt noch nicht zusammen", text: paceHint) }
        if let mixHint { NoteTile(title: "Willst du auch Fett verlieren?", text: mixHint) }
    }

    static func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }
    static func fmt(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: ",0", with: "") }

    private func saveName() {
        let n = draft.trimmingCharacters(in: .whitespaces)
        guard loaded, n != name else { return }
        name = n
        engine.saveProfile("S.profile.name=\(jsString(n))")
    }

    // Alter und Größe bleiben auf dem iPhone
    private func saveBody() {
        guard loaded else { return }
        // Unmögliche Werte nicht still verwerfen: sagen, was geht, und den alten Wert wieder zeigen (KI-Tester 2026-12-28)
        if let a = Self.num(ageText) {
            if a >= 10, a <= 100 { if Int(a) != BodyFacts.age { BodyFacts.setAge(Int(a)) } }
            else { engine.say("Bitte ein Alter zwischen 10 und 100 eintragen"); ageText = BodyFacts.age.map(String.init) ?? "" }
        }
        if let h = Self.num(heightText) {
            if h >= 100, h <= 230 { if h != BodyFacts.height { BodyFacts.setHeight(h) } }
            else { engine.say("Bitte eine Größe zwischen 100 und 230\u{00A0}cm eintragen"); heightText = BodyFacts.height.map(Self.fmt) ?? "" }
        }
    }

    private func saveWeight() {
        guard loaded, let n = Self.num(weight), n >= 30, n <= 250 else { return }
        engine.saveProfile("if(bwNow()!==\(n)){S.profile.bw=(S.profile.bw||[]).filter(function(x){return x.d!==today();}).concat([{d:today(),kg:\(n),t:Date.now()}]);if(S.profile.bwStart==null)S.profile.bwStart=\(n);}")
    }

    private func load() async {
        let expr = """
        (function(){var P=S.profile.plan||{},q=function(k){var x=GA_Q.find(function(g){return g.k===k;});return x?x.o:[];},td=today(),
          acc=window.GB_ACCOUNT?((GB_ACCOUNT().match(/<b[^>]*>([^<]*)<\\/b>/)||[])[1]||''):'',ss=trSessions('2000-01-01',td),f=ss.length?ss[0][1].date:'';
          return {bw:num(bwNow()),goalW:num(bwGoalVal()),goal:P.goal||'',span:P.span||'',rate:P.rate||'',exp:S.profile.quick&&!S.profile.quick.xp?'':String(S.profile.exp||P.exp||''),focus:S.profile.focus||'',
            email:acc,n:ss.length,wks:f?Math.floor((parseISO(td)-parseISO(f))/6048e5):0,st:streak(),
            per:[7,6,5,4,3,2,1,0].map(function(i){return weekCount(addDays(monday(td),-7*i));}),
            opts:{goal:q('goal'),span:(function(){var l=q('span'),s=String(P.span||'');return !s||l.some(function(x){return String(x[0])===s;})?l:l.concat([[s,s+' Wochen']]);})(),rate:q('rate'),exp:LVL.map(function(x){return [x[0],x[1]];}),focus:FOCUS.map(function(x){return [x[0],x[1]];})}};})()
        """
        loaded = false
        draft = name
        ageText = BodyFacts.age.map(String.init) ?? ""
        heightText = BodyFacts.height.map(Self.fmt) ?? ""
        if let o = await engine.json(expr) as? [String: Any] {
            func int(_ k: String) -> Int { (o[k] as? NSNumber)?.intValue ?? 0 }
            weight = (o["bw"] as? NSNumber).map { Self.fmt($0.doubleValue) } ?? ""
            goalWeight = (o["goalW"] as? NSNumber).map { Self.fmt($0.doubleValue) } ?? ""
            goal = o["goal"] as? String ?? ""
            span = o["span"] as? String ?? ""
            rate = o["rate"] as? String ?? ""
            exp = o["exp"] as? String ?? ""
            focus = o["focus"] as? String ?? ""
            email = o["email"] as? String ?? ""
            count = int("n"); weeks = int("wks"); streak = int("st")
            per = (o["per"] as? [NSNumber] ?? []).map(\.doubleValue)
            if let op = o["opts"] as? [String: Any] {
                var out: [String: [[String]]] = [:]
                for (k, v) in op { out[k] = (v as? [[Any]] ?? []).map { $0.map { "\($0)" } } }
                opts = out
            }
        }
        health = await coach.bodyMass()
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }
}

// Konto anlegen oder abmelden direkt im Profil. Eigener Modifier, sonst wird die Kette im Profil für Xcode 26 zu lang
struct ProfileAccount: ViewModifier {
    @Binding var account: Bool
    @Binding var leave: Bool
    @EnvironmentObject var engine: GlowrepEngine

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $account) { AccountSheet().environmentObject(engine) }
            .confirmationDialog("Abmelden?", isPresented: $leave, titleVisibility: .visible) {
                Button("Abmelden", role: .destructive) {
                    engine.closeSettings()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.js("window.GB&&GB.logout&&GB.logout()") }
                }
                DialogCancel()
            } message: { Text("Deine Daten bleiben in deinem Konto. Beim nächsten Anmelden sind sie wieder da.") }
    }
}

// Speichert Änderungen am Profil sofort
private struct ProfileSaver: ViewModifier {
    let loaded: Bool
    let goal: String, span: String, rate: String, exp: String, goalWeight: String
    @EnvironmentObject var engine: GlowrepEngine
    func body(content: Content) -> some View {
        content
            .onChange(of: goal) { _, v in set("goal", v) }
            .onChange(of: span) { _, v in set("span", v) }
            .onChange(of: rate) { _, v in set("rate", v) }
            .onChange(of: exp) { _, v in if loaded { engine.saveProfile("S.profile.exp=\(jsString(v));S.profile.plan&&(S.profile.plan.exp=\(jsString(v)))") } }
            .onChange(of: goalWeight) { _, v in
                if loaded, let n = ProfileEditor.num(v), n >= 30, n <= 250 { engine.saveProfile("S.profile.bwGoal=\(n)") }
            }
    }
    private func set(_ k: String, _ v: String) {
        guard loaded else { return }
        engine.saveProfile("S.profile.plan=Object.assign({date:today()},S.profile.plan,{\(k):\(jsString(v))})")
    }
}

// MARK: - Beschwerden und Reha

struct RehaSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @State private var on = false
    @State private var areas: Set<String> = []
    @State private var items: [[String]] = []     // Schlüssel, Name, Gruppe, Beispiel
    @State private var levels: [[String]] = []
    @State private var level = "2"
    @State private var words = false
    @State private var loaded = false

    private var groups: [(String, [[String]])] {
        var out: [(String, [[String]])] = []
        for it in items {
            let g: String = it.count > 2 ? it[2] : ""
            if let i = out.firstIndex(where: { $0.0 == g }) { out[i].1.append(it) } else { out.append((g, [it])) }
        }
        return out
    }
    // Was die gewählten Bereiche meinen, z. B. „unter der Kniescheibe“
    private var hints: [String] {
        items.filter { areas.contains($0[0]) && $0.count > 3 && !$0[3].isEmpty }.map { "\($0[1]): \($0[3])" }
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: "Worauf soll celado achten?", meaning: "Für jede Stelle kommen passende Übungen dazu.")
            MuscleBodyMap(groups: [], sex: MuscleFigure.resolve(figure))
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity).frame(height: 220)
                .background(HomeTile.tray)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                .modifier(TileBack(inset: 6))
                .accessibilityHidden(true)
            LineCard {
                SwitchRow(title: "Reha-Übungen und Schmerzskala", sub: "Kurz nach dem Training", symbol: "cross", on: $on)
                RowLine()
                OpenRow(title: "In eigenen Worten beschreiben", sub: "celado findet die passende Stelle", symbol: "text.bubble") { words = true }
            }
            ForEach(groups, id: \.0) { g in
                HomeSectionTitle(text: g.0.isEmpty ? "Stellen" : g.0).padding(.top, 8)
                FlowLayout(spacing: 8) {
                    ForEach(g.1, id: \.self) { it in
                        ChoicePill(title: it.count > 1 ? it[1] : it[0], on: on && areas.contains(it[0])) { toggle(it[0]) }
                    }
                }
            }
            if on, !hints.isEmpty { SmallPrint(hints.joined(separator: "\n")) }
            if on, !areas.isEmpty {
                LineCard { PickRow(title: "Wann spürst du es?", pick: $level, options: levels) }.padding(.top, 6)
                PainPlanCard(keys: areas.sorted()).padding(.top, 8)
            }
        }
        .sensoryFeedback(.selection, trigger: areas)
        .sheet(isPresented: $words, onDismiss: { Task { await load() } }) { PainSheet().environmentObject(engine) }
        .task { await load() }
        .onChange(of: on) { _, v in if loaded { engine.saveProfile("rehaSwitch(\(v));syncCopen()") } }
        .onChange(of: level) { _, v in if loaded { engine.js("(function(){try{S.profile.rehaLvl=\(Int(v) ?? 2);setRehaAreas(function(L){return L;});}catch(e){}})()") } }
    }

    // Eine Stelle wählen schaltet die Reha mit ein
    private func toggle(_ k: String) {
        if !on { on = true; areas.insert(k) } else if areas.contains(k) { areas.remove(k) } else { areas.insert(k) }
        let list: String = areas.sorted().map { jsString($0) }.joined(separator: ",")
        engine.js("(function(){try{setRehaAreas(function(){return [\(list)];});}catch(e){}})()")
    }

    private func load() async {
        let js = "{on:rehaOn(),a:rehaPicked(),l:String(rehaLvl()),i:Object.keys(REHA).map(function(k){return [k,REHA[k].t,(typeof rehaGrpOf==='function'?rehaGrpOf(k):''),REHA[k].s||''];}),v:REHA_LVL.map(function(x){return [String(x[0]),x[1]];})}"
        guard let o = await engine.json(js) as? [String: Any] else { return }
        loaded = false
        on = o["on"] as? Bool ?? false
        areas = Set(o["a"] as? [String] ?? [])
        level = o["l"] as? String ?? "2"
        items = (o["i"] as? [[Any]] ?? []).map { $0.map { "\($0)" } }
        levels = (o["v"] as? [[Any]] ?? []).map { $0.map { "\($0)" } }
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }
}

// MARK: - Apple Health

struct HealthSetup: View {
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(CoachFeel.askKey) private var feelAsk = "off"
    @AppStorage(GlowrepHealth.askedKey) private var asked = false
    @State private var asking = false
    @State private var reloading = false
    @State private var note: String?     // Rückmeldung nach „Freigaben anfragen“ / „Daten neu laden“

    private let kinds: [(String, String)] = [
        ("sleep", "Schlaf"), ("hrv", "Herzfrequenzvariabilität"), ("rhr", "Ruhepuls"), ("hr", "Puls"),
        ("resp", "Atmung im Schlaf"), ("temp", "Hauttemperatur im Schlaf"), ("steps", "Schritte"), ("workouts", "Sport und Trainings"),
    ]

    // Warum fehlt etwas? (Jonas 2026-12-15: Puls und Trainings fehlten)
    private func why(_ k: String) -> String {
        if coach.found.contains(k) { return k == "hrv" ? "Zeigt, wie gut du dich nachts erholst" : "" }
        if !asked { return k == "hrv" ? "Zeigt, wie gut du dich nachts erholst" : "" }
        switch k {
        case "hr": return "Kommt von der Uhr. Sonst fehlt die Freigabe „Herzfrequenz“"
        case "workouts": return "In 30 Tagen hat keine Uhr oder App etwas gespeichert"
        default: return "Noch keine Werte"
        }
    }

    var body: some View {
        SettingsPage {
            if coach.found.isEmpty && !asked {
                PageSay(fact: "Apple Health ist noch nicht verbunden.", meaning: "Verbinde es, dann kennt celado deinen Schlaf, deinen Puls und deinen Sport.")
                Button("Apple Health verbinden") { Task { await ask() } }.buttonStyle(NowPrimaryStyle()).disabled(asking)
            } else if coach.found.isEmpty { PageSay(fact: "Apple Health ist noch leer.", meaning: "Gib celado Werte frei, dann siehst du hier, was ankommt.") }
            else { PageSay(fact: "Apple Health ist verbunden.", meaning: coach.found.count >= kinds.count ? "Alle Werte kommen an." : "\(CountWord.of(coach.found.count, start: true)) von \(CountWord.of(kinds.count)) Werten kommen an.") }
            HomeSectionTitle(text: "celado liest")
            RowCard(data: kinds, id: \.0) { k in
                LineRow(title: k.1, sub: why(k.0)) { PickMark(on: coach.found.contains(k.0)) }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(coach.found.contains(k.0) ? "Daten da" : "keine Daten")
            }
            HomeSectionTitle(text: "celado schreibt").padding(.top, 8)
            LineCard {
                LineRow(title: "Krafttraining", sub: "Dauer und Kalorien, wenn du ein Training beendest")
                RowLine()
                LineRow(title: "Gewicht", sub: "Was du in celado von Hand einträgst")
            }
            LineCard {
                action("Freigaben anfragen", "checkmark.shield", asking, ask)
                RowLine()
                action("Daten neu laden", "arrow.clockwise", reloading, reload)
                RowLine()
                PageRow(title: "Deine Apps und Uhren", sub: "Touren, Puls und Schlaf von anderswo", symbol: "link") { ConnectAppsPage() }
            }
            .padding(.top, 6)
            if let note { SmallPrint(note) }
            LineCard {
                SwitchRow(title: "Nach dem Befinden fragen", sub: "Zählt mit in die Tagesform", symbol: "person",
                          on: Binding(get: { feelAsk != "never" }, set: { feelAsk = $0 ? "off" : "never" }))
                if feelAsk != "never" {
                    RowLine()
                    PickRow(title: "Wann?", pick: $feelAsk, options: [["off", "Wenn Werte auffallen"], ["always", "Jeden Tag"]])
                }
            }
            NoteTile(title: "Rechte ändern oder entfernen", text: "Öffne Health und tippe oben rechts auf dein Bild, dann auf „Apps“ und „celado“. Apple lässt Apps nicht direkt dorthin springen.")
            Button("Health öffnen") { if let u = URL(string: "x-apple-health://") { UIApplication.shared.open(u) } }.buttonStyle(SoftButtonStyle()).padding(.top, 6)
            SmallPrint("Schlaf und Puls bleiben auf deinem iPhone.")
        }
        .animation(GlowMotion.swap, value: note)
    }

    private func action(_ title: String, _ symbol: String, _ busy: Bool, _ run: @escaping () async -> Void) -> some View {
        Button { Task { await run() } } label: {
            LineRow(title: title, symbol: symbol, chevron: !busy) { if busy { ProgressView() } }
        }
        .buttonStyle(TilePress()).disabled(busy)
    }

    private func ask() async {
        asking = true
        if await coach.hasOpenRequests() {
            await coach.askAgain()
            note = "Fertig. \(coach.found.count) von \(kinds.count) Werten kommen an."
        } else {
            note = "Du hast alle Freigaben schon beantwortet, Apple zeigt das Fenster deshalb nicht noch einmal. Was fehlt, schaltest du in Health frei."
        }
        asking = false
    }

    private func reload() async {
        reloading = true
        await coach.load(force: true)
        reloading = false
        note = "Neu geladen um \(CoachMath.clock(Date()))\u{00A0}Uhr. \(coach.found.count) von \(kinds.count) Werten kommen an."
    }
}

// MARK: - Kalender

// Ein Termin im Wochenplan: Trainingstag (Tag A …) oder eigene Sportart
struct CalEvent: Identifiable, Equatable {
    let id: String        // „k:A“ oder „a:<id>“
    let title: String
    let minutes: Int
    var wd: Int           // 0 = Sonntag … 6 = Samstag
    var time: String
    var own: Bool         // eigene Uhrzeit statt Standard
}

struct CalendarSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var calCheck = GlowrepCalendarCheck.shared
    private var checkOn: Bool { GlowrepCalendarCheck.shared.on }
    @State private var wk = Date()
    @State private var we = Date()
    @State private var events: [CalEvent] = []
    @State private var on = false
    @State private var ok = false
    @State private var loaded = false
    @State private var adding = false
    @State private var toDelete: CalEvent?
    @State private var account = false
    @ObservedObject private var writer = CalendarWriter.shared

    static let days = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]

    /// Wochentag sicher (ein wd außerhalb 0…6 aus den Daten ließ die App abstürzen)

    static func dayName(_ wd: Int) -> String { days.indices.contains(wd) ? days[wd] : "" }
    static let order = [1, 2, 3, 4, 5, 6, 0]

    static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 16, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // Wochentage, an denen noch kein Trainingstag (Tag A …) liegt
    private var freeDays: [Int] {
        let used = Set(events.filter { $0.id.hasPrefix("k:") }.map(\.wd))
        return Self.order.filter { !used.contains($0) }
    }
    private var planDayCount: Int { events.filter { $0.id.hasPrefix("k:") }.count }

    var body: some View {
        SettingsPage {
            PageSay(fact: writer.on ? "Dein Training steht im Kalender." : "Wann trainierst du?",
                    meaning: writer.on ? "In einem eigenen Kalender namens celado." : "Danach richten sich Plan, Erinnerungen und Home.")
            CalendarWriteCard(linked: ok, subscribed: on) { account = true }
            if !events.isEmpty { HomeSectionTitle(text: "Deine Woche").padding(.top, 8) }
            if !events.isEmpty {
                RowCard(events) { e in
                    NavigationLink {
                        CalEventEditor(event: e, delete: e.id.hasPrefix("k:") && planDayCount <= 1 ? nil : { toDelete = e }) { changed in apply(old: e, new: changed) }
                    } label: {
                        LineRow(title: e.title, sub: "\(Self.dayName(e.wd)), \(HomeDuration.short(e.minutes))", chevron: true) {
                            Text(e.time).monospacedDigit().foregroundStyle(Glow.sub).fixedSize()
                        }
                    }
                    .buttonStyle(TilePress())
                }
            }
            if loaded, !freeDays.isEmpty {
                Button("Trainingstag hinzufügen") { adding = true }.buttonStyle(SoftButtonStyle()).padding(.vertical, 4)
            }
            LineCard {
                TimeRow(title: "Montag bis Freitag", sub: "Übliche Uhrzeit", symbol: "clock", time: $wk)
                RowLine()
                TimeRow(title: "Wochenende", sub: "Übliche Uhrzeit", symbol: "clock", time: $we)
            }
            LineCard {
                SwitchRow(title: "Bei Überschneidung fragen", sub: "Home zeigt einen Hinweis mit freien Zeiten", symbol: "calendar.badge.exclamationmark",
                          on: Binding(get: { checkOn && calCheck.allowed }, set: { v in
                              if v { Task { _ = await calCheck.enable() } } else { calCheck.on = false }
                          }))
            }
            SmallPrint("Deine Termine liest celado nur auf dem iPhone.")
        }
        .sheet(isPresented: $account) { AccountSheet().environmentObject(engine) }
        .sheet(isPresented: $adding) {
            AddTrainingDay(free: freeDays) { wd, name in addDay(wd: wd, name: name) }
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog(toDelete.map { "„\($0.title)“ löschen?" } ?? "",
                            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if let e = toDelete { delete(e) }; toDelete = nil }
            DialogCancel { toDelete = nil }
        } message: {
            Text(toDelete?.id.hasPrefix("k:") == true
                 ? "Der Tag und seine Übungen verschwinden aus dem Plan. Bisherige Trainings bleiben gespeichert."
                 : "Die Sportart wird ab heute nicht mehr wöchentlich eingeplant. Bisherige Einträge bleiben.")
        }
        .task { await load() }
        .onChange(of: wk) { _, v in if loaded { set("wk", v) } }
        .onChange(of: we) { _, v in if loaded { set("we", v) } }
    }

    private func set(_ key: String, _ d: Date) {
        engine.saveProfile("S.profile.cal=Object.assign({},S.profile.cal,{\(key):\(jsString(Self.hm(d)))})")
        reload()
    }

    private func reload() { Task { try? await Task.sleep(nanoseconds: 400_000_000); await load() } }

    // Neuer Trainingstag ohne Übungen; die Übungen kommen im Plan-Tab dazu
    private func addDay(wd: Int, name: String) {
        let t = jsString(name.trimmingCharacters(in: .whitespaces).isEmpty ? "Training" : name.trimmingCharacters(in: .whitespaces))
        engine.js("""
        (function(){try{peEdit(function(P){if(Object.keys(P.days).some(function(k){return P.days[k].wd===\(wd);}))return;
          P.days[newDayKey(P)]={wd:\(wd),title:\(t),items:[]};});toast('Trainingstag hinzugefügt');}catch(e){}})()
        """)
        reload()
    }

    // Trainingstag aus dem Plan nehmen bzw. wöchentliche Sportart austragen
    private func delete(_ e: CalEvent) {
        let id = jsString(String(e.id.dropFirst(2)))
        if e.id.hasPrefix("k:") {
            engine.js("""
            (function(){try{if(Object.keys(DAYS).length<=1){toast('Mindestens ein Trainingstag');return;}
              peEdit(function(P){delete P.days[\(id)];});toast('Tag entfernt');}catch(e){}})()
            """)
        } else {
            // Wöchentliche Sportart endet gestern: bisherige Einträge bleiben im Verlauf
            engine.saveProfile("(S.profile.acts||[]).forEach(function(a){if(String(a.id)===\(id)&&a.wd!=null)a.to=addDays(today(),-1);})")
        }
        withAnimation { events.removeAll { $0.id == e.id } }
        reload()
    }

    // Tag und Uhrzeit eines Termins speichern
    private func apply(old: CalEvent, new: CalEvent) {
        if new.wd != old.wd {
            if old.id.hasPrefix("k:") {
                let k = jsString(String(old.id.dropFirst(2)))
                engine.js("""
                (function(){try{var k=\(k),w=\(new.wd);peEdit(function(P){var d=P.days[k];if(!d)return;
                  Object.keys(P.days).forEach(function(x){if(x!==k&&P.days[x].wd===w)P.days[x].wd=d.wd;});d.wd=w;});}catch(e){}})()
                """)
            } else {
                let id = jsString(String(old.id.dropFirst(2)))
                engine.saveProfile("(S.profile.acts||[]).forEach(function(a){if(a.id===\(id)&&a.wd!=null)a.wd=\(new.wd);})")
            }
        }
        if new.own != old.own || (new.own && new.time != old.time) {
            let v = new.own ? jsString(new.time) : "undefined"
            engine.saveProfile("var c=Object.assign({},S.profile.cal);c.t=Object.assign({},c.t);c.t[\(jsString(old.id))]=\(v);if(c.t[\(jsString(old.id))]===undefined)delete c.t[\(jsString(old.id))];S.profile.cal=c")
        }
        reload()
    }

    private func load() async {
        let expr = """
        (function(){var T=calTimes();return {wk:T.wk,we:T.we,on:!!(calSubOK()&&S.profile.cal&&S.profile.cal.on&&!S.profile.cal.link),ok:!!calSubOK(),
          ev:calEvents().map(function(e){var id=e.act?'a:'+e.act:'k:'+e.k;return {id:id,wd:e.wd,title:e.act?e.lbl:dayName(e.k),mn:e.mn,own:!!calT(id),t:e.start.slice(9,11)+':'+e.start.slice(11,13)};})};})()
        """
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        loaded = false
        wk = Self.date(o["wk"] as? String ?? "16:30")
        we = Self.date(o["we"] as? String ?? "11:00")
        on = o["on"] as? Bool ?? false
        ok = o["ok"] as? Bool ?? false
        events = (o["ev"] as? [[String: Any]] ?? []).map {
            CalEvent(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "", minutes: ($0["mn"] as? NSNumber)?.intValue ?? 0,
                     wd: ($0["wd"] as? NSNumber)?.intValue ?? 1, time: $0["t"] as? String ?? "", own: $0["own"] as? Bool ?? false)
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }
}


// Einen Termin ändern: Wochentag und (eigene) Uhrzeit
struct CalEventEditor: View {
    let event: CalEvent
    let delete: (() -> Void)?
    let save: (CalEvent) -> Void
    @State private var draft: CalEvent
    @State private var time = Date()
    @Environment(\.dismiss) private var dismiss

    init(event: CalEvent, delete: (() -> Void)?, save: @escaping (CalEvent) -> Void) {
        self.event = event
        self.delete = delete
        self.save = save
        _draft = State(initialValue: event)
        _time = State(initialValue: CalendarSettings.date(event.time))
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: "\(event.title), \(CalendarSettings.dayName(draft.wd)).", meaning: "Liegt dort schon ein Training, tauschen die beiden.")
            DayPills(on: [draft.wd]) { draft.wd = $0 }
                .sensoryFeedback(.selection, trigger: draft.wd)
            LineCard {
                SwitchRow(title: "Eigene Uhrzeit", sub: draft.own ? "Nur für diesen Termin" : "Sonst gilt die übliche Uhrzeit", symbol: "clock", on: $draft.own)
                if draft.own {
                    RowLine()
                    TimeRow(title: "Beginn", time: $time)
                }
            }
            if let delete {
                Button(event.id.hasPrefix("k:") ? "Trainingstag löschen" : "Sportart entfernen") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { delete() }
                }
                .buttonStyle(DangerButtonStyle()).padding(.top, 10)
            }
        }
        .animation(GlowMotion.swap, value: draft.own)
        .onDisappear {
            var d = draft
            d.time = CalendarSettings.hm(time)
            if d != event { save(d) }
        }
    }
}

// MARK: - Supplemente

struct SuppItem: Identifiable, Equatable {
    var id: String
    var name: String
    var dose: String
    var times: [String]
    var left: Int?         // Vorrat in Portionen, nil = nicht gezählt
    var refill = false     // Vorrat gerade neu eingetragen
    var days: Int? { left.map { times.isEmpty ? 0 : $0 / times.count }.flatMap { times.isEmpty ? nil : $0 } }   // so viele Tage reicht er
}

@MainActor
final class SuppStore: ObservableObject {
    @Published var items: [SuppItem] = []
    @Published var notify = true
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("{l:suppList().map(function(s){return Object.assign({},s,{left:suppLeft(s)});}),n:(function(){try{return localStorage.getItem('glowrep.suppNotify')!=='off';}catch(e){return true;}})()}") as? [String: Any] else { return }
        items = (o["l"] as? [[String: Any]] ?? []).map {
            SuppItem(id: "\($0["id"] ?? "")", name: $0["n"] as? String ?? "", dose: $0["dose"] as? String ?? "", times: ($0["times"] as? [String] ?? []).filter { !$0.isEmpty }, left: ($0["left"] as? NSNumber)?.intValue)
        }
        notify = o["n"] as? Bool ?? true
        loaded = true
    }

    func save(_ engine: GlowrepEngine) {
        let arr: [[String: Any]] = items.map { x in
            var o: [String: Any] = ["id": x.id, "n": x.name.trimmingCharacters(in: .whitespaces), "dose": x.dose.trimmingCharacters(in: .whitespaces), "times": x.times.sorted()]
            if x.refill { o["refill"] = true; if let n = x.left { o["left"] = n } }
            return o
        }
        for i in items.indices { items[i].refill = false }
        guard let d = safeJSONData(arr), let j = String(data: d, encoding: .utf8) else { return }
        engine.saveProfile("S.profile.supps=suppMerge(\(j))")
    }

    func setNotify(_ on: Bool, _ engine: GlowrepEngine) {
        notify = on
        engine.saveProfile("try{localStorage.setItem('glowrep.suppNotify',\(on ? "'on'" : "'off'"));}catch(e){}")
    }

    /// Neuer Entwurf – kommt erst beim Speichern in die Liste (sonst blieb beim Wegwischen ein
    /// „Ohne Namen“-Eintrag mit 08:00-Erinnerung stehen).
    func add() -> SuppItem {
        SuppItem(id: "s" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36), name: "", dose: "", times: ["08:00"])
    }

    /// Übernimmt einen bearbeiteten oder neuen Eintrag. Ein neuer Eintrag ohne Namen wird verworfen.
    func upsert(_ updated: SuppItem) -> Bool {
        if let i = items.firstIndex(where: { $0.id == updated.id }) {
            guard items[i] != updated else { return false }
            items[i] = updated
            return true
        }
        guard !updated.name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        items.append(updated)
        return true
    }
}

struct SuppEditor: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var store = SuppStore()
    @State private var editing: SuppItem?

    private struct Slot: Identifiable { let id: String; let items: [SuppItem] }
    private var slots: [Slot] {
        let times = Set(store.items.flatMap(\.times)).sorted()
        var out: [Slot] = times.map { t in Slot(id: t, items: store.items.filter { $0.times.contains(t) }) }
        let none = store.items.filter { $0.times.isEmpty }
        if !none.isEmpty { out.append(Slot(id: "", items: none)) }
        return out
    }
    private var low: [SuppItem] { store.items.filter { ($0.days ?? 99) <= 7 } }

    static func part(_ t: String) -> String {
        guard let h = Int(t.prefix(2)) else { return "Ohne Uhrzeit" }
        return h < 11 ? "Morgens" : h < 15 ? "Mittags" : h < 18 ? "Nachmittags" : "Abends"
    }
    private var fact: String {
        let n: Int = store.items.reduce(0) { $0 + $1.times.count }
        return n == 0 ? "Noch keine Supplemente." : n == 1 ? "Eins am Tag." : "\(CountWord.of(n, start: true)) am Tag."
    }
    private var meaning: String {
        guard slots.count > 1 else { return store.items.isEmpty ? "Trag ein, was du nimmst. celado erinnert dich." : "" }
        let l: [String] = slots.filter { !$0.id.isEmpty }.map { "\(Self.part($0.id).lowercased()) \($0.items.count == 1 ? "eins" : CountWord.of($0.items.count))" }
        guard let f = l.first else { return "" }
        return f.prefix(1).uppercased() + f.dropFirst() + (l.count > 1 ? ", " + l.dropFirst().joined(separator: ", ") : "") + "."
    }

    var body: some View {
        SettingsPage {
            if store.loaded { PageSay(fact: fact, meaning: meaning) }
            ForEach(slots) { s in
                HomeSectionTitle(text: s.id.isEmpty ? "Ohne Uhrzeit" : "\(Self.part(s.id)), \(s.id)\u{00A0}Uhr").padding(.top, 8)
                RowCard(s.items) { x in
                    Button { editing = x } label: {
                        LineRow(title: x.name.isEmpty ? "Ohne Namen" : x.name, sub: x.dose, chevron: true) {
                            if let d = x.days { Text(d == 1 ? "reicht 1\u{00A0}Tag" : "reicht \(d)\u{00A0}Tage").font(.subheadline).foregroundStyle(Glow.sub).fixedSize() }
                        }
                    }
                    .buttonStyle(TilePress())
                }
            }
            ForEach(low) { x in
                let d: Int = x.days ?? 0
                NoteTile(title: d == 0 ? "\(x.name) ist leer" : "\(x.name) geht zur Neige",
                         text: d == 0 ? "Nachgekauft? Dann trag den neuen Vorrat ein." : "Noch \(d == 1 ? "ein Tag" : CountWord.of(d) + " Tage"). Nachgekauft? Dann trag den neuen Vorrat ein.")
                Button("Vorrat eintragen") { editing = x }.buttonStyle(SoftButtonStyle())
            }
            if store.loaded {
                Button("Supplement hinzufügen") { editing = store.add() }
                    .buttonStyle(store.items.isEmpty ? AnyButtonStyle(NowPrimaryStyle()) : AnyButtonStyle(SoftButtonStyle())).padding(.top, 8)
            }
            if !store.items.isEmpty {
                LineCard {
                    SwitchRow(title: "Erinnern", sub: "Zu jeder Uhrzeit, „Genommen“ tippst du direkt in der Mitteilung", symbol: "bell",
                              on: Binding(get: { store.notify }, set: { store.setNotify($0, engine) }))
                }
                .padding(.top, 6)
            }
        }
        .task { await store.load(engine) }
        .sheet(item: $editing) { s in
            SuppDetail(item: s, isNew: !store.items.contains { $0.id == s.id }) { updated in
                if store.upsert(updated) { store.save(engine) }
            } onDelete: {
                store.items.removeAll { $0.id == s.id }
                store.save(engine)
            }
            .presentationDetents([.large])
        }
    }
}

struct SuppDetail: View {
    @State var item: SuppItem
    let isNew: Bool
    let onSave: (SuppItem) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var deleted = false
    @State private var askDelete = false
    @State private var stock = ""
    private static let common: [(String, String)] = [("Morgens", "08:00"), ("Mittags", "12:30"), ("Abends", "20:00")]

    init(item: SuppItem, isNew: Bool, onSave: @escaping (SuppItem) -> Void, onDelete: @escaping () -> Void) {
        _item = State(initialValue: item)
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        _stock = State(initialValue: item.left.map(String.init) ?? "")
    }

    private var meaning: String {
        let t = item.times.sorted()
        if t.isEmpty { return "Ohne Uhrzeit erinnert dich celado nicht." }
        return t.count == 1 ? "\(SuppEditor.part(t[0])) um \(t[0])\u{00A0}Uhr." : "\(CountWord.of(t.count, start: true))mal am Tag."
    }

    var body: some View {
        NavigationStack {
            SettingsPage {
                PageSay(fact: item.name.isEmpty ? "Was nimmst du?" : item.name + ".", meaning: meaning)
                LineCard {
                    TextField("Name, z. B. Kreatin", text: $item.name).font(.body.weight(.semibold)).frame(minHeight: 60)
                    RowLine()
                    TextField("Menge, z. B. 5 g", text: $item.dose).frame(minHeight: 60)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Wann?").font(.body.weight(.semibold))
                    FlowLayout(spacing: 8) {
                        ForEach(Self.common, id: \.0) { c in
                            let on: Bool = item.times.contains { SuppEditor.part($0) == c.0 }
                            TrayPill(title: c.0, on: on) {
                                if on { item.times.removeAll { SuppEditor.part($0) == c.0 } } else { item.times = (item.times + [c.1]).sorted() }
                            }
                        }
                    }
                }
                .modifier(TileBack())
                .sensoryFeedback(.selection, trigger: item.times)
                LineCard {
                    ForEach(Array(item.times.enumerated()), id: \.offset) { i, t in
                        TimeRow(title: item.times.count == 1 ? "Uhrzeit" : "\(i + 1). Uhrzeit", symbol: "clock",
                                time: Binding(get: { CalendarSettings.date(t) }, set: { d in if item.times.indices.contains(i) { item.times[i] = CalendarSettings.hm(d) } }))
                        RowLine()
                    }
                    LineRow(title: "Vorrat", sub: supply, symbol: "shippingbox") {
                        TextField("Anzahl", text: $stock).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80, minHeight: 44).accessibilityLabel("Vorrat in Portionen")
                    }
                }
                SmallPrint("Der Vorrat zählt Portionen, eine je Uhrzeit. Hakst du etwas ab, zieht celado eine ab.")
                if !isNew {
                    Button("\(item.name.isEmpty ? "Supplement" : item.name) entfernen") { askDelete = true }
                        .buttonStyle(DangerButtonStyle()).padding(.top, 10)
                        .confirmationDialog("\(item.name.isEmpty ? "Supplement" : item.name) entfernen?", isPresented: $askDelete, titleVisibility: .visible) {
                            Button("Entfernen", role: .destructive) { deleted = true; onDelete(); dismiss() }
                            DialogCancel()
                        } message: { Text("Uhrzeiten und Vorrat gehen dabei verloren.") }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() }.fontWeight(.semibold) }   // speichert
            }
            .modifier(KeyboardDone())
        }
        // Auch beim Wegwischen speichern (vorher gingen Änderungen dann verloren)
        .onDisappear {
            guard !deleted else { return }
            let n = Int(stock.trimmingCharacters(in: .whitespaces))
            if n != item.left { item.left = n; item.refill = true }
            onSave(item)
        }
    }

    private var supply: String {
        guard let n = Int(stock), !item.times.isEmpty else { return "Dann sagt celado, wie lange er reicht" }
        let d: Int = n / item.times.count
        return d == 1 ? "Reicht einen Tag" : "Reicht \(d) Tage"
    }
}

// Kapsel auf einer weißen Karte
struct TrayPill: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(on ? .semibold : .regular)).fixedSize()
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .padding(.horizontal, 16).frame(height: 44)
                .background(on ? Glow.ink : HomeTile.tray, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TilePress())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
