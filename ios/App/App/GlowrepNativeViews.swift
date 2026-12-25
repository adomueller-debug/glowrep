import SwiftUI
import UIKit
import Charts
import UniformTypeIdentifiers

// SwiftUI-Ansichten der neuen iPhone-App. Jeder Baustein aus der Web-App (UINode) wird hier
// zu einem echten iOS-Element: Listen im Stil der Einstellungen-App, große Titel, Sheets,
// Schalter, Auswahlmenüs und ab iOS 26 Buttons aus Liquid Glass.

// MARK: - Wurzel

struct NativeRootView: View {
    @ObservedObject var engine: GlowrepEngine
    @ObservedObject private var voice = VoiceLog.shared

    var body: some View {
        ZStack {
            if !engine.ready {
                LoadingScreen()
            } else if engine.gated {
                LoginScreen()
            } else {
                MainTabs()
            }
        }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, engine.gated ? 24 : 96) }
        .overlay { CeleView() }
        // „Satz erkannt“ von der Uhr (im Trainings-Dialog zeigt LiveWorkout dieselbe Meldung)
        .overlay(alignment: .top) { if !engine.liveOpen { WatchDetectBanner() } }
        // Sehr große Schrift (Bedienungshilfen) auf AX3 begrenzen: darüber brachen Titel, Kacheln und Knöpfe
        // in Silben oder „…“ (KI-Tester renate, XXXL, 13.12.2026). Seit der HIG-Prüfung (14.12.2026) rücken Kacheln
        // bei großer Schrift untereinander (Glow.columns, Home-Kacheln), daher eine Stufe mehr als vorher (AX2).
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .fullScreenCover(isPresented: Binding(get: { engine.tourShort != nil && !engine.gated },
                                              set: { if !$0 && engine.tourShort != nil { engine.tourDone() } })) {
            GlowrepTour(short: engine.tourShort ?? false) { engine.tourDone() }
        }
        .fullScreenCover(isPresented: Binding(get: { engine.healthAsk && !engine.gated },
                                              set: { if !$0 && engine.healthAsk { engine.healthAnswer(false) } })) {
            HealthPrompt().environmentObject(engine)
        }
        // Siri „Trag in celado ein“ außerhalb des Trainings (im Training zeigt LiveWorkout das Blatt)
        .sheet(isPresented: Binding(get: { voice.open && !engine.liveOpen && engine.ready && !engine.gated },
                                    set: { if !$0 { voice.open = false } })) {
            VoiceLogSheet().environmentObject(engine)
        }
        .environmentObject(engine)
        .tint(Glow.ink)   // Graphit für alles Bedienbare, Farbe nur als Tagesform (GlowrepTheme.swift)
    }
}

// Einmalige Frage nach Apple Health (nach dem Einrichten bzw. beim ersten Start), jetzt nativ statt Web-Ansicht
struct HealthPrompt: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var busy = false

    private struct Point: Identifiable {
        let id = UUID(); let symbol: String; let color: Color; let title: String; let text: String
    }
    private let points: [Point] = [
        Point(symbol: "figure.strengthtraining.traditional", color: .orange, title: "Workouts",
              text: "Deine Trainings landen in Health und zählen für deine Aktivitätsringe."),
        Point(symbol: "heart.text.square.fill", color: .pink, title: "Schlaf, Erholung und Belastung",
              text: "Aus Schlaf, Puls und HRV berechnet celado deine Tageswerte, direkt auf dem iPhone."),
        Point(symbol: "scalemass.fill", color: .teal, title: "Gewicht",
              text: "Wird abgeglichen, auch von deiner Waage oder anderen Apps."),
        Point(symbol: "lock.fill", color: .gray, title: "Du entscheidest",
              text: "Freigaben änderst du jederzeit in der Health-App."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    Image(systemName: "heart.fill").symbolA11y("heart.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(Color(red: 1, green: 0.18, blue: 0.33))
                        .frame(width: 92, height: 92)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.10), radius: 12, y: 6)
                        .padding(.top, 48)
                    Text("Mit Apple Health verbinden")
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(points) { p in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: p.symbol).symbolA11y(p.symbol)
                                    .font(.title2)
                                    .foregroundStyle(p.color)
                                    .frame(width: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title).font(.headline)
                                    Text(p.text).font(.subheadline).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: 12) {
                Button {
                    busy = true
                    engine.healthAnswer(true)
                } label: {
                    Group {
                        if busy { ProgressView() } else { Text("Verbinden").fontWeight(.semibold) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30)
                }
                .glowStyle(prominent: true)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(busy)
                Button("Später") { engine.healthAnswer(false) }
                    .font(.body.weight(.medium))
                    .disabled(busy)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 12)
            .frame(maxWidth: 480)
        }
        .background(Glow.bg.ignoresSafeArea())
        .interactiveDismissDisabled()
    }
}

// Start: kurz ein Ladekreis. Meldet sich die Web-App nach 12 s nicht (Fehler beim Laden),
// gibt es eine Erklärung und "Neu laden" statt eines endlosen Kreisels.
struct LoadingScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var slow = false
    var body: some View {
        ZStack {
            Glow.bg.ignoresSafeArea()
            if slow {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark").symbolA11y("wifi.exclamationmark").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text("celado lädt nicht").font(.title3.weight(.semibold))
                    Text("Prüf deine Internetverbindung und versuch es noch einmal.")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Neu laden") { slow = false; engine.reload() }
                        .glowStyle(prominent: true).buttonBorderShape(.capsule).padding(.top, 4)
                }
                .padding(32)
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

struct RouteExercise: Identifiable { let id: String; let name: String }

struct MainTabs: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared
    @Namespace private var zoom

    @State private var askOpen = false
    @State private var askPreset: String?          // Frage von Siri („Frag celado“)
    @State private var painOpen = false            // Siri „Etwas tut weh“
    @State private var exOpen: RouteExercise?      // Siri/Spotlight: Verlauf einer Übung
    @State private var wide = false                // aufgeklapptes iPhone Duo quer: Liste links, Detail rechts
    @ObservedObject private var route = CeladoRoute.shared

    // Frag celado (Jonas 2026-12-15): ab iOS 26 ein eigener runder Knopf rechts neben der Tab-Leiste
    // (Tab mit Rolle .search, das System setzt ihn gleichwertig daneben). Er wird nie ausgewählt, sondern öffnet das Blatt.
    private static let askSlot = "ask"
    @available(iOS 18, *)
    private static var askRole: TabRole {
        #if compiler(>=6.4)  // .prominent gibt es erst im iOS-27-SDK (Xcode 27)
        if #available(iOS 27, *) { return .prominent }
        #endif
        return .search
    }
    private var selection: Binding<String> {
        Binding(get: { engine.shown }, set: { id in if id == Self.askSlot { askOpen = true } else { engine.show(id) } })
    }

    // Der gewählte Tab leuchtet in der Tagesfarbe, der Inhalt bleibt Graphit.
    // Ab iOS 26 wieder die Tab-Leiste des Systems (Liquid Glass, Linse wächst beim Halten und Ziehen; Jonas 2026-12-20:
    // die eigene Glas-Leiste vom 16.12. wirkte statisch). Frag celado ist der Such-Tab rechts daneben.
    @ViewBuilder private var tabView: some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            TabView(selection: selection) {
                ForEach(GlowrepTabBarController.nativeTabs, id: \.id) { tab in
                    SwiftUI.Tab(tab.title, systemImage: tab.symbol, value: tab.id) {
                        TabScreen(tabID: tab.id).tint(Glow.ink)
                            .safeAreaInset(edge: .bottom, spacing: 0) { floatingBar(tab.id) }
                    }
                }
                // Frag celado als eigener schwebender Glas-Kreis rechts neben der Leiste (Jonas 2026-12-20).
                // Ab iOS 27 landet der Such-Tab in der Leiste, nur die Rolle .prominent setzt ihn daneben.
                // Er wird nie ausgewählt: die Auswahl (selection) öffnet stattdessen das Blatt.
                if CeladoAI.available {
                    SwiftUI.Tab("Frag celado", systemImage: "sparkle", value: Self.askSlot, role: Self.askRole) {
                        Color.clear
                    }
                }
            }
            .tint(theme.day)
            .animation(.smooth(duration: 0.6), value: theme.tone)
        } else {
            legacyTabView
        }
        #else
        legacyTabView
        #endif
    }

    private var legacyTabView: some View {
        TabView(selection: selection) {
            ForEach(GlowrepTabBarController.nativeTabs, id: \.id) { tab in
                TabScreen(tabID: tab.id)
                    .tint(Glow.ink)
                    .safeAreaInset(edge: .bottom, spacing: 0) { floatingBar(tab.id) }
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab.id)
            }
        }
        .tint(theme.day)
        .animation(.smooth(duration: 0.6), value: theme.tone)
    }

    // Laufendes Training: die Live-Leiste schwebt über der Tab-Leiste (LiveBar), auf allen iOS-Versionen
    private var tabs: some View { tabView }

    private var usesAccessory: Bool { false }

    private var customBar: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26, *) { return true }
        #endif
        return false
    }

    // Schwebende Pausen-/Live-Leiste: Platz am Ende jeder Seite, damit sie nichts verdeckt (Frontend-Prüfung)
    private var barShown: Bool {
        engine.sheet == nil && ((engine.live == nil && engine.timer != nil) || (!usesAccessory && engine.live != nil))
    }

    // Pausen-/Live-Leiste als Einschub unten im Tab-Inhalt (statt Overlay mit festen 92 pt über der Tab-Leiste):
    // so steht sie immer direkt über der Tab-Leiste, und auf dem aufgeklappten iPhone Duo, wo die Tab-Leiste
    // senkrecht am Rand steht, unten im Inhalt. Listen bekommen den Platz automatisch, nichts wird verdeckt.
    // Läuft ein Training, steckt die Satzpause in der Live-Leiste (kein extra schwebender Bereich).
    // Aufgeklappt steht das laufende Training rechts neben Fitness: dort braucht es keine Live-Leiste.
    @ViewBuilder private func floatingBar(_ tabID: String) -> some View {
        if wide, tabID == "today", engine.live != nil {
            EmptyView()
        } else if engine.sheet == nil, engine.live == nil, let timer = engine.timer {
            TimerBar(node: timer).frame(maxWidth: 560).padding(.horizontal, 16).padding(.bottom, 8)
        } else if engine.sheet == nil, !usesAccessory, let live = engine.live {
            LiveBar(node: live, timer: engine.timer).frame(maxWidth: 560).padding(.horizontal, 16).padding(.bottom, 8)
        }
    }

    // Vor iOS 26 (ohne Such-Tab): kleiner Kreis rechts über der Tab-Leiste, nur wenn nichts anderes unten schwebt
    private var askShown: Bool { !customBar && CeladoAI.available && engine.sheet == nil && engine.live == nil && !barShown && !engine.settingsOpen }

    private func follow(_ t: CeladoRoute.Target?) {
        guard let t else { return }
        route.pending = nil
        switch t {
        case .train:
            engine.show("today")
            engine.js("(function(){try{S.selDate=today();liveStart();}catch(e){}})()")
        case .ask(let q):
            askPreset = q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : q
            askOpen = true
        case .pain:
            painOpen = true
        case .exercise(let id, let name):
            exOpen = RouteExercise(id: id, name: name)
        }
    }

    // Aufgeklappt: Trainings-Dialog als rechte Spalte im Fitness-Tab statt als Blatt. Offen genau dann,
    // wenn Fitness gezeigt wird und ein Training läuft (liveOpen steuert auch die Blätter im Dialog).
    private func syncWideLive() {
        guard wide else { return }
        let want = engine.shown == "today" && engine.live != nil
        if engine.liveOpen != want { engine.liveOpen = want }
    }

    var body: some View {
        tabs
        .environment(\.wideLayout, wide)
        .onGeometryChange(for: Bool.self) { $0.size.width >= WideLayout.minWidth } action: { wide = $0 }
        .onChange(of: wide) { _, _ in syncWideLive() }
        .onChange(of: engine.shown) { _, _ in syncWideLive() }
        .onChange(of: engine.live != nil) { _, _ in syncWideLive() }
        .onChange(of: engine.liveOpen) { _, open in
            // Live-Leiste in einem anderen Tab angetippt: aufgeklappt zu Fitness wechseln, dort steht das Training rechts
            if wide, open, engine.live != nil, engine.shown != "today" { engine.show("today") }
            else { syncWideLive() }
        }
        .overlay(alignment: .bottomTrailing) {
            if askShown {
                AskFab { askOpen = true }
                    .padding(.trailing, 16).padding(.bottom, 64)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .ignoresSafeArea(.keyboard)
        .animation(.smooth, value: askShown)
        .background {
            // eigenes Blatt (mehrere .sheet an einer Ansicht stören sich): erst halbhoch, hochziehbar
            Color.clear.sheet(isPresented: $askOpen, onDismiss: { askPreset = nil }) {
                AskSheet(tab: engine.shown, preset: askPreset)
                    .environmentObject(engine)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .background {
            Color.clear.sheet(isPresented: $painOpen) { PainSheet().environmentObject(engine) }
        }
        .background {
            Color.clear.sheet(item: $exOpen) { x in
                NavigationStack {
                    ExerciseProgressDetail(ex: x.id, name: x.name, thumb: nil)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { exOpen = nil } } }
                }
                .environmentObject(engine)
            }
        }
        // Siri, Kurzbefehle, Spotlight (GlowrepIntents.swift): Ziel ausführen, sobald die App bereit ist
        .onAppear { follow(route.pending) }
        .onChange(of: route.pending) { _, t in follow(t) }
        // Katalog für Siri und die iPhone-Suche aktuell halten
        .task { await CeladoCatalog.refresh(engine) }
        .sheet(isPresented: Binding(get: { !engine.settingsOpen && !engine.liveOpen && engine.sheetShown.wrappedValue },
                                    set: { engine.sheetShown.wrappedValue = $0 })) {
            SheetScreen().environmentObject(engine).environment(\.glowZoom, zoom)
        }
        .background {
            // Trainings-Dialog (Jonas 2026-12-08): öffnet beim Start und über die Live-Leiste, lässt sich wegwischen
            Color.clear.sheet(isPresented: Binding(get: { engine.liveOpen && engine.live != nil && !engine.settingsOpen && !wide },
                                                   set: { if !$0 { engine.liveOpen = false } })) {
                LiveWorkout().environmentObject(engine).environment(\.glowZoom, zoom)
            }
        }
        .background {
            // Einstellungen (Initialen-Button), eigenes Sheet: GlowrepHome.swift
            Color.clear.sheet(isPresented: Binding(get: { engine.settingsOpen }, set: { if !$0 { engine.closeSettings() } })) {
                SettingsScreen().environmentObject(engine)
            }
        }
        .modifier(EndWorkoutDialog(engine: engine))
        .environment(\.glowZoom, zoom)
    }
}

// MARK: - Ein Tab: NavigationStack mit großem Titel

struct TabScreen: View {
    let tabID: String
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var planFocus = PlanFocus.shared
    @ObservedObject private var sport = SportStore.shared   // „Gemacht“ auf Fitness
    // Fitness: ist die Wochenleiste nach oben aus dem Bild gescrollt, bleibt sie fest unter der Kopfleiste stehen
    @State private var pinWeek = false
    // Titel, der beim Scrollen fließend zum schmalen Kopf wird (Jonas 2026-12-19), und Unterkante dieses Kopfs
    @StateObject private var morph = MorphHead()
    @State private var barBottom: CGFloat = 56
    // Fitness: die Tage-Leiste wandert beim Scrollen unter den Titel und verwandelt sich dort fließend in die schmale Leiste
    @StateObject private var weekMorph = MorphHead()
    @State private var trendRoute: TrendRoute?      // Trends: Detailseite der getippten Kachel
    @AppStorage(TrendsPeriod.key) private var trendDays = 30
    @State private var planHead: (String, String?)?  // Plan: „Noch 11 Wochen“ / „bis 70,5 kg“
    @Environment(\.wideLayout) private var wide
    @State private var coachDetail: CoachKind?       // Trends aufgeklappt: Gesundheitswert rechts

    var body: some View {
        if tabID == "home" {
            HomeScreen()
        } else if tabID == "progress" {
            // Aufgeklappt (Entwurf A, Jonas 2026-12-20): Kacheln links, die getippte Detailseite rechts
            WideSplit(wide: wide) { webTab } right: {
                WidePane {
                    if let k = coachDetail {
                        ScoreDetail(kind: k, day: GlowrepCoach.shared.today?.carryDay).environmentObject(engine)
                    } else {
                        TrendRouteView(route: trendRoute ?? .training)
                    }
                }
                .id(coachDetail.map { "c-\($0.rawValue)" } ?? trendRoute?.id ?? "start")
            }
        } else if tabID == "today" {
            // Aufgeklappt mit laufendem Training: Fitness links, Trainings-Dialog rechts
            WideSplit(wide: wide && engine.live != nil) { webTab } right: { LiveWorkout() }
        } else {
            webTab
        }
    }

    private var wideTrends: Bool { wide && tabID == "progress" }

    // Inhalt aus der Web-App. Was jetzt woanders wohnt, fällt hier weg:
    // Erholungs-Karte (jetzt auf Home) und allgemeine Einstellungen (jetzt hinter dem Initialen-Button).
    private func nodes(_ screen: UINode?, back: UINode?) -> [UINode] {
        let all = screen?.list("nodes") ?? []
        switch tabID {
        case "today":
            // Begrüßung („Hallo Ado“) entfällt, der Trainingstag wird eine Zeile mit Bild wie der Yoga-Tag
            // Supplements wohnen jetzt auf Home („Heute einnehmen“)
            // „Sportart eintragen“ und „Training entfernen“ werden zwei kleine Glas-Buttons nebeneinander ganz unten
            // „Training verschieben“ (auf einen anderen Tag, Jonas 2026-12-08) kommt als dritter Glas-Button dazu
            var addAct: String?, delAct: String?, moveAct: String?, delLabel = "Training entfernen"
            // Ruhetag, verschobenes oder entferntes Training, Yoga: gleicher ruhiger Tageskopf wie am Trainingstag
            // statt alter Karte mit Symbol und großen Knöpfen (Jonas 2026-12-15, Bild 7). Die Knöpfe wandern als Textzeilen in den Kopf.
            let restDay = NodePrune.find(all) { Self.restCard($0) != nil } != nil
            var heroActs: [[String: Any]] = []
            // Heute spontan anderes Training (Jonas 2026-12-21): leise Zeilen im Tageskopf statt Knöpfen
            var altActs: [[String: Any]] = []
            // Was oben unter „Gemacht“ steht, steht unten nicht noch einmal (Jonas 2026-12-24)
            let planned: [UINode] = NodePrune.collect(all) { $0.t == "row" && $0.has("sp") }
            let day: String? = NodePrune.find(all) { $0.t == "week" }?.list("days").first { $0.bool("sel") }?.str("date")
            let recorded: Set<String> = sport.recorded(planned, day: day)
            let allRecorded: Bool = !planned.isEmpty && recorded.count == planned.count
            let pruned = NodePrune.prune(all) { n in
                if n.has("sp"), let a = n.str("act"), recorded.contains(a) { return true }
                if allRecorded, n.t == "header", n.str("text") == "Weitere Sportarten" { return true }
                if n.t == "button", let l = n.str("label"), l == "Heute was anderes trainieren" {
                    altActs.append(["label": l, "act": n.str("act") ?? "", "sheet": "todayAlt", "sf": "shuffle"]); return true
                }
                if n.t == "button", let l = n.str("label"), l == "Doch das geplante Training machen" {
                    altActs.append(["label": l, "act": n.str("act") ?? "", "sf": "arrow.uturn.backward"]); return true
                }
                if restDay, n.t == "button", let l = n.str("label"), Self.heroButtons.contains(l) {
                    heroActs.append(["label": l, "act": n.str("act") ?? ""]); return true
                }
                if n.t == "ring" || n.t == "recovery" || (n.t == "header" && n.str("text") == "Erholung heute") { return true }
                // Die Wochenleiste steht jetzt ganz oben direkt unter dem Titel (webTab)
                if n.t == "week" { return true }
                // Sonntags-Check und Wochenrückblick stehen jetzt als Karten auf Home
                if n.t == "card" && NodePrune.mentions(n, ["Sonntags-Check", "Wochenrückblick"]) { return true }
                if n.t == "section" && n.list("items").contains(where: { $0.t == "row" && $0.str("title") == "Supplements" }) { return true }
                if n.t == "row", n.str("title") == "Sportart eintragen" { addAct = n.str("act"); return true }
                // Entwurf Fitness (Jonas 2026-12-14): „Training läuft“ steht im Tageskopf, „Training starten“ schwebt unten
                if n.t == "liveCard" { return true }
                if n.t == "button", n.str("label") == "Training starten" { return true }
                if n.t == "button", n.str("label") == "Training verschieben" { moveAct = n.str("act"); return true }
                if n.t == "button", let l = n.str("label"), l.hasSuffix("von diesem Tag entfernen") {
                    delAct = n.str("act"); delLabel = l.hasPrefix("Yoga") ? "Yoga entfernen" : "Training entfernen"; return true
                }
                return n.t == "header" && n.str("text") == "Andere Sportart"
            }
            var pills: [[String: Any]] = []
            // drei Buttons in einer Reihe: kurze Beschriftung, damit nichts abgeschnitten wird
            let three = addAct != nil && delAct != nil && moveAct != nil
            // „Sportart“ nur, wenn heute kein Training (mehr) ansteht (Jonas 2026-12-09); sonst nur Verschieben + Entfernen
            if let a = addAct, delAct == nil { pills.append(["label": three ? "Sportart" : "Sportart eintragen", "sf": "plus", "act": a]) }
            if let m = moveAct { pills.append(["label": three ? "Verschieben" : "Training verschieben", "sf": "calendar", "act": m]) }
            if let d = delAct { pills.append(["label": three ? "Entfernen" : delLabel, "sf": "trash", "act": d, "bad": true]) }
            let tail: [UINode] = pills.isEmpty ? [] : [UINode(["t": "pills", "items": pills])]
            return pruned.compactMap { n -> UINode? in
                // Bedienhinweis zum Ziehen nicht dauerhaft auf der Seite (steht in der Bedienungshilfe der Zeilen)
                if n.t == "text", let t = n.str("text"), let r = t.range(of: "Halte eine Übung") {
                    let rest = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                    return rest.isEmpty ? nil : n.with(["text": rest])
                }
                if let r = Self.restCard(n) {
                    let own: [[String: Any]] = r.section.list("items").filter { $0.t == "button" }.map { b -> [String: Any] in
                        ["label": b.str("label") ?? "", "act": b.str("act") ?? ""]
                    }
                    let free: [[String: Any]] = heroActs.filter { ($0["label"] as? String) == "Freies Training starten" }
                    let other: [[String: Any]] = heroActs.filter { ($0["label"] as? String) != "Freies Training starten" }
                    let acts: [[String: Any]] = free + own + other
                    return UINode(["t": "dayhero", "title": r.title, "meta": r.meta, "acts": acts])
                }
                guard n.t == "greet" else { return n }
                // Ersatz-Training nur für heute: Tageskopf wie am Trainingstag, darunter „Nur heute, statt …“
                if let tag = n.str("tag"), let pre = ["Nur heute: ", "Programm: "].first(where: { tag.hasPrefix($0) }) {
                    let text: String = n.str("text") ?? ""
                    // „Urlaub bis Sonntag, 3. Januar.“ nicht am Punkt im Datum trennen
                    let first: String = pre == "Programm: " ? (text.hasSuffix(".") ? String(text.dropLast()) : text) : (text.components(separatedBy: ". ").first ?? "")
                    var h = Self.dayHero(title: String(tag.dropFirst(pre.count)), meta: n.str("meta"), all: all, acts: altActs)
                    if h.raw["sub"] == nil, !first.isEmpty, pre == "Programm: " || first.hasPrefix("Nur heute") { h = h.with(["sub": first]) }
                    return h
                }
                if n.str("tag") == "Freies Training" {
                    let sub = [n.str("text"), n.str("meta")].compactMap { $0 }.filter { !$0.isEmpty }
                    return UINode(["t": "row", "title": "Freies Training", "sub": sub, "ic": "figure.mixed.cardio", "icTint": "green", "info": true])
                }
                // Trainingstag: großer Tageskopf mit Satz-Faden statt Zeile mit Symbol und Erklärtext
                if let tag = n.str("tag"), tag.hasPrefix("Tag ") {
                    return Self.dayHero(title: planFocus.title(String(tag.dropFirst(4))), meta: n.str("meta"), all: all, acts: altActs)
                }
                guard let tag = n.str("tag"), tag.hasPrefix("Tag ") else { return nil }
                let key = String(tag.dropFirst(4))
                let f = planFocus.look(key)
                let sub = [n.str("text"), n.str("meta")].compactMap { $0 }.filter { !$0.isEmpty }
                return UINode(["t": "row", "title": planFocus.title(key), "sub": sub, "ic": f.symbol, "icTint": f.tintName, "info": true])
            } + tail
        case "progress" where back == nil:
            // alles Wichtige steht jetzt in den nativen Kacheln oben
            return []
        case "setup" where back == nil:
            // Supplements verwaltest du jetzt im Profil
            // Kacheln werden native, direkt änderbare Karten; Aufwärmen öffnet eine Auswahl mit Bildern
            // Ziel-Assistent und Ziel-Kachel waren doppelt: jetzt EINE Ziel-Kachel oben im PlanBoard (GlowrepSettings.swift)
            let assistant = NodePrune.find(all) { $0.t == "card" && GoalCard.matches($0) }
            let info = assistant.map(GoalCard.parse)
            func swap(_ n: UINode) -> UINode {
                if n.t == "tiles" {
                    var o: [String: Any] = ["t": "planBoard", "items": n.list("items").map(\.raw)]
                    if let g = info {
                        o["goalAct"] = g.act ?? ""; o["goalActive"] = g.active
                        o["goalSpan"] = g.span ?? ""; o["goalLabel"] = g.label ?? ""
                    }
                    return UINode(o)
                }
                if n.t == "row", n.str("title") == "Aufwärmen" { return n.with(["t": "warmRow"]) }
                // Abwechslung: Schalter direkt in der Zeile statt eigener Seite (Jonas 2026-12-04)
                if n.t == "row", n.str("title") == "Abwechslung" { return n.with(["t": "rotateRow"]) }
                let items = n.list("items")
                return items.isEmpty ? n : n.with(["items": items.map { swap($0).raw }])
            }
            return NodePrune.prune(all) { NodePrune.isSetting($0) || ($0.t == "card" && GoalCard.matches($0)) }.map(swap)
        case "setup" where screen?.str("title") == "Startwerte & Ziele":
            // Jeder Trainingstag lässt sich ein- und ausklappen (Jonas 2026-12-03)
            func fold(_ n: UINode) -> UINode {
                if n.t == "header", (n.str("text") ?? "").hasPrefix("Tag ") { return n.with(["fold": true]) }
                let items = n.list("items")
                return items.isEmpty ? n : n.with(["items": items.map { fold($0).raw }])
            }
            return all.map(fold)
        case "setup" where NodePrune.find(all, { $0.t == "peDay" }) != nil:
            // Trainingsplan-Seite: oben die Woche auf einen Blick, unten Vorlage + Import als Kacheln (Jonas 2026-12-09)
            func acts(_ n: UINode) -> UINode {
                if n.t == "button", n.str("label") == "Vorlage ändern" { return UINode(["t": "planActs", "act": n.str("act") ?? ""]) }
                let items = n.list("items")
                return items.isEmpty ? n : n.with(["items": items.map { acts($0).raw }])
            }
            return [UINode(["t": "planWeek"])] + all.map(acts)
        default: return all
        }
    }

    static let heroButtons: Set<String> = ["Verschiebung rückgängig", "Training wiederherstellen", "Freies Training starten"]

    // Alte Ruhetag-Karten aus der Web-Engine (index.html renderToday, „card rest“) als Tageskopf: Titel + ein Satz
    static func restCard(_ n: UINode) -> (section: UINode, title: String, meta: String)? {
        guard n.t == "section", let row = n.list("items").first, row.t == "row", let t = row.str("title") else { return nil }
        let subs = (row.raw["sub"] as? [String]) ?? [(row.raw["sub"] as? String) ?? ""]
        let text = subs.joined(separator: " ")
        func strip(_ s: String) -> String {
            s.replacingOccurrences(of: " Der Tag ist frei.", with: "").replacingOccurrences(of: "Der Tag ist frei.", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        switch t {
        case "Training verschoben": return (n, "Ruhetag", strip(text))
        case "Frei": return (n, "Ruhetag", "Der Tag wurde getauscht.")
        case "Heute frei": return (n, "Ruhetag", strip(text))   // freier Tag aus „Alltag anders?“: „Urlaub bis Sonntag.“
        case "Training entfernt": return (n, "Ruhetag", "Das Training ist für diesen Tag entfernt.")
        case "Frei oder locker aktiv": return (n, "Ruhetag", text.isEmpty ? "Spaziergang, Rad oder Schwimmen, ganz nach Lust." : text)
        case "Rad oder Crosstrainer locker": return (n, t, text)
        case "Yogakurs, 60 min": return (n, "Yoga", "Kurs, 60 min. " + text)
        default: return nil
        }
    }

    // Tageskopf im Fitness-Tab: Trainingsart groß, darunter Übungen + Dauer (oder „Läuft seit …“) und der Satz-Faden
    static func dayHero(title: String, meta: String?, all: [UINode], acts: [[String: Any]] = []) -> UINode {
        let rings = NodePrune.collect(all) { $0.node("ring") != nil }.compactMap { $0.node("ring") }
        let thread: [[String: Any]] = rings.map { ["d": Int($0.num("d") ?? 0), "n": max(1, Int($0.num("n") ?? 1))] }
        var o: [String: Any] = ["t": "dayhero", "title": title, "thread": thread]
        if !acts.isEmpty { o["acts"] = acts }
        let dur = (meta ?? "").components(separatedBy: " · ").first?.replacingOccurrences(of: "ca. ", with: "etwa ") ?? ""
        let count = rings.count == 1 ? "1 Übung" : "\(rings.count) Übungen"
        if let live = NodePrune.find(all, { $0.t == "liveCard" }) {
            let start = Date(timeIntervalSince1970: (live.num("start") ?? 0) / 1000)
            o["meta"] = "Läuft seit \(start.formatted(date: .omitted, time: .shortened)) Uhr"
            if let sub = live.str("sub") { o["sub"] = sub.replacingOccurrences(of: " · noch ca. ", with: ", noch etwa ") }
            if let a = live.str("open") { o["act"] = a }
        } else {
            o["meta"] = [rings.isEmpty ? nil : count, dur.isEmpty ? nil : dur].compactMap { $0 }.joined(separator: ", ")
        }
        return UINode(o)
    }

    private var tabTitle: String { GlowrepTabBarController.tabs.first { $0.id == tabID }?.title ?? "" }

    // Kleine Zeile über dem Tageskopf (Jonas 2026-12-16): „Heutiges Training“ bzw. Tag und Datum
    static func heroEyebrow(week: UINode?, training: Bool) -> String {
        let days = week?.list("days") ?? []
        guard let sel = days.first(where: { $0.bool("sel") }), let iso = sel.str("date") else { return training ? "Heutiges Training" : "Heute" }
        if sel.bool("today") { return training ? "Heutiges Training" : "Heute" }
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return training ? "Training" : "" }
        let o = DateFormatter(); o.locale = Locale(identifier: "de_DE"); o.dateFormat = "EEEE, d. MMMM"
        let when = Calendar.current.isDateInTomorrow(d) ? "morgen" : Calendar.current.isDateInYesterday(d) ? "gestern" : "am " + o.string(from: d)
        if training { return "Training " + when }
        return when.hasPrefix("am ") ? o.string(from: d) : when.prefix(1).uppercased() + when.dropFirst()
    }

    // Seitenkopf je Tab: Fitness = Woche im Plan, Trends = gewählter Zeitraum, Plan = Weg bis zum Ziel
    private func pageHead(week: UINode?) -> (String, String?) {
        switch tabID {
        case "today":
            guard let w = week, let sub = w.str("sub"), !sub.isEmpty else { return (week?.str("title") ?? tabTitle, nil) }
            // „Woche 3 von 13“ groß, „Diese Woche“ klein darunter; vor dem Planstart bleibt „Diese Woche“ groß
            if sub.hasPrefix("Woche") { return (sub, w.str("title")) }
            return (w.str("title") ?? tabTitle, sub)
        case "progress":
            switch TrendsSpan.valid(trendDays) {
            case 7: return ("Deine Woche", nil)
            case 90: return ("Deine 3 Monate", nil)
            case 365: return ("Dein Jahr", nil)
            default: return ("Dein Monat", nil)
            }
        case "setup":
            return planHead ?? ("Dein Plan", nil)
        default:
            return (tabTitle, nil)
        }
    }

    // Eine Zeile unter dem Seitennamen: „Woche 3 von 13“, „Dein Monat“, „Noch 11 Wochen bis 70,5 kg“
    private func lage(week: UINode?) -> String? {
        let h = pageHead(week: week)
        switch tabID {
        case "today": return h.0
        case "setup":
            let parts = [h.0 == "Dein Plan" ? nil : h.0, h.1].compactMap { $0 }.filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        default: return h.0
        }
    }

    private func loadPlanHead() async {
        let o = await engine.json("(function(){var P=S.profile.plan||{},g=goalWeek(today()),sp=+P.span||0,kg=bwGoalVal();return {left:g.pre||!sp?null:sp-g.w+1,kg:kg==null?null:+kg};})()") as? [String: Any]
        let left = (o?["left"] as? NSNumber)?.intValue
        let kg = (o?["kg"] as? NSNumber)?.doubleValue
        let kgText = kg.map { "bis " + ($0.truncatingRemainder(dividingBy: 1) == 0 ? String(Int($0)) : String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",")) + "\u{00A0}kg" }
        if let l = left {
            planHead = (l <= 0 ? "Plan geschafft" : l == 1 ? "Noch 1 Woche" : "Noch \(l) Wochen", kgText)
        } else {
            planHead = ("Dein Plan", kgText)
        }
    }

    @ViewBuilder private var webTab: some View {
        let screen = engine.screen(for: tabID)
        let back = screen?.node("back")
        NavigationStack {
            if back == nil {
                // Hauptseite eines Tabs: oben immer die kleine Kopfleiste (Datum, Ringe, Profil), darunter der Tab-Titel groß
                // Beschreibung direkt unter dem Titel statt als eigener Abschnitt (weniger Luft oben)
                // Kopfleiste fest ÜBER der Liste statt als Safe-Area-Einschub: sonst springt die Liste nach dem
                // Herunterziehen um die Höhe der Leiste zurück (Jonas 2026-12-03, Video)
                // Fitness: die Wochenleiste steht direkt unter dem Titel, über der Tages-Kachel (Jonas 2026-12-04).
                // Wechselt man den Tag, ändert sich nur, was darunter steht, die Leiste springt nicht mehr.
                let week: UINode? = tabID == "today" ? NodePrune.find(screen?.list("nodes") ?? [], { $0.t == "week" }) : nil
                VStack(spacing: 0) {
                // Fitness: Tageskopf direkt unter der Wochenleiste im Seitenkopf (engere Abstände als eine Listen-Sektion)
                let listNodes = nodes(screen, back: back)
                let hero: UINode? = tabID == "today" ? listNodes.first(where: { $0.t == "dayhero" }) : nil
                NodeList(nodes: hero == nil ? listNodes : listNodes.filter { $0.t != "dayhero" }, eyebrow: nil, showModeSwitch: false,
                         head: AnyView(VStack(alignment: .leading, spacing: 8) {
                             // Titel-Entwurf A (Jonas 2026-12-19): Seitenname groß, darunter grau, wo du stehst, rechts das Profil.
                             // Kein Home-Inhalt (Datum, Gruß, Werte). Gezeichnet wird der Titel in der Ebene über der Liste
                             // (MorphTitle): beim Scrollen schrumpft er fließend zum schmalen Kopf. Hier misst nur der Platzhalter.
                             MorphTitle(title: tabTitle, sub: lage(week: week), toolbar: screen?.list("toolbar") ?? [], p: 0)
                                 .morphSource(morph, inList: true)
                                 .padding(.top, 8)
                             if let w = week {
                                 WeekView(node: w, showHeader: false) { y in
                                     // fest, sobald die Leiste die Unterkante des geschrumpften Titels erreicht
                                     let p = y < barBottom
                                     if p != pinWeek { pinWeek = p }
                                 }
                                 // gezeichnet in der Ebene über der Liste (WeekMorph), hier misst nur der Platzhalter
                                 .morphSource(weekMorph, inList: true)
                             }
                             if let h = hero {
                                 DayHero(node: h.with(["eyebrow": Self.heroEyebrow(week: week, training: h.raw["thread"] != nil)]))
                             }
                             if tabID == "today", let d = week?.list("days").first(where: { $0.bool("sel") })?.str("date") {
                                 SportDayList(day: d)
                             }
                             // Trends: oben der Verlauf von Schlaf, Erholung und Belastung aus Apple Health
                             // Trends: ein Zeitraum für alles, dann Gesundheit, Training, Muskeln, Ziel und Steigerungen als Kacheln
                             if tabID == "progress" {
                                 // Neue Trends-Seite: Antwort als Satz + Kraft/Rhythmus/Vergleich + ruhige Liste (GlowrepTrendsPage.swift)
                                 TrendsPage()
                             }
                         }))
                // gleicher Hintergrund wie Home, ohne Absatz zwischen Liste und Rand
                .scrollContentBackground(.hidden)
                .morphScroll([morph, weekMorph])
                .coordinateSpace(.named("fitList"))
                // Whoop-artig (Jonas 2026-12-20, Aufnahme 2), eigener Stil: die Tage-Leiste selbst rückt nach oben, rastet
                // unter dem Titel ein und geht beim Weiterscrollen fließend in die schmale Leiste über. Keine zweite Leiste, die aufpoppt.
                .overlay(alignment: .top) {
                    if let w = week {
                        MorphLayer(head: weekMorph, mode: .fromRest(90), pin: barBottom, extendTop: 0, liveAtRest: true) { p in
                            WeekMorph(node: w, p: p)
                        }
                    }
                }
                .overlay(alignment: .top) {
                    // Mit eingerasteter Tage-Leiste kein Strich zwischen Titel und Woche: beides ist ein Kopf (Jonas 2026-12-20)
                    MorphLayer(head: morph, mode: .fromRest(64), pin: 2, divider: !pinWeek, onBottom: { barBottom = $0 }) { p in
                        MorphTitle(title: tabTitle, sub: lage(week: week), toolbar: screen?.list("toolbar") ?? [], p: p)
                    }
                }
                }
                // Hintergrund bis unter Statusleiste und Tab-Leiste wie auf Home: vorher schnitt .clipped() die Liste
                // am sicheren Bereich ab, oben und unten blieben weiße Balken stehen (Jonas 2026-12-19, Bild 2)
                .background(Glow.bg.ignoresSafeArea())
                    .safeAreaInset(edge: .bottom) {
                        // Ein einziger schwebender Knopf (Entwurf Fitness, Jonas 2026-12-14)
                        if tabID == "today", let a = NodePrune.find(screen?.list("nodes") ?? [], { $0.t == "button" && $0.str("label") == "Training starten" })?.str("act") {
                            Button { engine.tap(a) } label: {
                                Label("Training starten", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                            }
                            .glowStyle(prominent: true, floating: true)
                            .buttonBorderShape(.capsule)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 8)
                            .frame(maxWidth: 560)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar)
                    .task(id: engine.ready) { if engine.ready && tabID == "today" { await planFocus.load(engine) } }
                    .task(id: "\(engine.ready)|\(engine.dataRev)|\(engine.app?.str("title") ?? "")") { if engine.ready && tabID == "setup" { await loadPlanHead() } }
                    .navigationDestination(for: CoachKind.self) { kind in
                        ScoreDetail(kind: kind, day: GlowrepCoach.shared.today?.carryDay).environmentObject(engine)
                    }
                    // Trends-Kacheln: Knöpfe statt NavigationLinks (alle Kacheln stehen in einer Listenzeile)
                    .modifier(SportPages())
                    .environment(\.openTrend) { r in coachDetail = nil; trendRoute = r }
                    .environment(\.openCoach, wideTrends ? { (k: CoachKind) in trendRoute = nil; coachDetail = k } : nil)
                    .navigationDestination(item: wideTrends ? Binding<TrendRoute?>.constant(nil) : $trendRoute) { r in
                        TrendRouteView(route: r).environmentObject(engine)
                    }
            } else {
                NodeList(nodes: nodes(screen, back: back), eyebrow: screen?.str("eyebrow"), showModeSwitch: false)
                    .navigationTitle(screen?.str("title") ?? "")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarBackButtonHidden(true)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { engine.tap(back?.str("act")) } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "chevron.backward").symbolA11y("chevron.backward").fontWeight(.semibold)
                                    Text(tabTitle)
                                }
                            }
                        }
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            ForEach(Array((screen?.list("toolbar") ?? []).enumerated()), id: \.offset) { _, b in
                                ToolbarButton(node: b)
                            }
                        }
                    }
            }
        }
    }
}

// Kopf der Fitness-Seite: Datum klein darüber, „Heute“ groß, rechts der Initialen-Button
struct TodayHeader: View {
    let eyebrow: String
    let title: String
    let ring: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        // Ziel-Ring entfällt (Ziele gibt es unter Plan), rechts der Initialen-Button zu den Einstellungen.
        // Feste Höhe je Zeile, damit die Liste die Texte nicht zusammendrückt (sonst wird „Heute“ abgeschnitten).
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                // Umbrechen statt mit „…“ abschneiden (schmale iPhones, große Schrift)
                Text(title)
                    .font(.largeTitle.bold())
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            InitialsButton()
        }
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ToolbarButton: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Button { engine.tap(node.str("act")) } label: {
            if node.bool("icon") { Image(systemName: node.str("sf") ?? "circle").symbolA11y(node.str("sf") ?? "circle") } else { Text(node.str("label") ?? "") }
        }
        .disabled(node.bool("disabled"))
        .accessibilityLabel(node.str("label") ?? "")
    }
}

// MARK: - Sheet (Übung, Aufwärmen, Hinzufügen, Assistent …)

struct SheetScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.glowZoom) private var zoomNS
    // Karte, aus der das Sheet herauswächst (einmal beim Öffnen gemerkt, damit die Ansicht stabil bleibt)
    @State private var zoomID = GlowZoom.pending
    // Übung per Foto (Kamera-Knopf in „Übung hinzufügen“)
    @ObservedObject private var photo = PhotoExerciseFlow.shared

    // Hinweise (z. B. „Bitte dein Gewicht in kg eintragen“) lagen hinter dem Blatt und waren unsichtbar (KI-Tester 2026-12-23)
    var body: some View {
        sheetContent.overlay(alignment: .top) { ToastView().padding(.top, 56).animation(.snappy, value: engine.toast) }
    }

    @ViewBuilder private var sheetContent: some View {
        let sheet = engine.sheet
        let nat = (sheet?.list("nodes") ?? []).first { $0.t == "nat" }
        let allBottom = nat?.str("kind") == "pain" ? [] : (sheet?.list("bottom") ?? [])
        // Nur ein Haupt-Button (z. B. „Eintragen“): wie bei Apple oben rechts, verdeckt dann nichts
        // Anleitung aus dem Trainings-Dialog: nur ansehen. Keine eigenen Knöpfe zum Abhaken/Weiterblättern, keine zweite
        // Pause-Anzeige: das Training läuft nur im Dialog darunter (Jonas 2026-12-20)
        let guide = sheet?.bool("guide") == true
        let confirm = !guide && allBottom.count == 1 && !allBottom[0].bool("icon") ? allBottom.first : nil
        let bottom = guide || confirm != nil ? [] : allBottom
        // Plan-Assistent: „Neue Vorlage“ / „Willkommen“ stand lose über der Frage; jetzt klein im Kopf neben „Schritt x von 6“
        let raw = sheet?.list("nodes") ?? []
        let step = sheet?.str("sub")?.hasPrefix("Schritt") == true
        let ebIdx = step ? raw.prefix(3).firstIndex(where: { $0.t == "text" && ["Neue Vorlage", "Willkommen"].contains($0.str("text") ?? "") }) : nil
        let eyebrow = ebIdx.map { raw[$0].str("text") ?? "" }
        let bodyNodes = ebIdx.map { i in raw.enumerated().filter { $0.offset != i }.map(\.element) } ?? raw
        let subtitle = [eyebrow, sheet?.str("sub")].compactMap { $0 }.joined(separator: " · ")
        NavigationStack {
            sheetBody(guide ? bodyNodes.filter { !($0.t == "button" || $0.t == "buttons") } : bodyNodes, guide: guide, now: guide && sheet?.bool("now") == true)
                .navigationTitle(nat == nil ? (sheet?.str("title") ?? "") : "")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if let close = sheet?.node("close") {
                            Button { engine.tap(close.str("act")) } label: {
                                Image(systemName: close.str("sf") ?? "xmark").symbolA11y(close.str("sf") ?? "xmark")
                            }
                            .accessibilityLabel(close.str("label") ?? "Schließen")
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        // Lange Fragen des Plan-Assistenten wurden mit „…“ gekürzt („Wie viel Erfahrung hast du mit Gewic…“,
                        // KI-Tester 2026-12-23): im Assistenten zwei Zeilen, etwas kleiner, „Schritt x von 8“ nur bei kurzen Fragen.
                        let title = sheet?.str("title") ?? ""
                        let longQ = step && title.count > 26
                        VStack(spacing: 1) {
                            if nat == nil {
                                Text(title).font(longQ ? .subheadline.weight(.semibold) : .headline)
                                    .lineLimit(longQ ? 2 : 1).multilineTextAlignment(.center).minimumScaleFactor(0.85)
                            }
                            if !subtitle.isEmpty && !longQ {
                                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        ForEach(Array((sheet?.list("toolbar") ?? []).enumerated()), id: \.offset) { _, b in
                            ToolbarButton(node: b)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if let c = confirm {
                            Button(c.str("label") ?? "Fertig") { engine.tap(c.str("act")) }
                                .fontWeight(.semibold)
                                .disabled(c.bool("disabled"))
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // Pause läuft unten direkt über den Buttons (Jonas 2026-12-03)
                    VStack(spacing: 8) {
                        if !guide, let timer = engine.timer {
                            TimerBar(node: timer)
                        }
                        if !bottom.isEmpty {
                            HStack(spacing: 10) {
                                ForEach(Array(bottom.enumerated()), id: \.offset) { _, b in
                                    GlowButton(node: b, full: !b.bool("icon"), floating: true)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, (!guide && engine.timer != nil) || !bottom.isEmpty ? 8 : 0)
                    .padding(.bottom, 4)
                }
        }
        .presentationDragIndicator(.visible)
        .zoomTarget(zoomID, in: zoomNS)
        .sheet(item: $photo.req) { r in PhotoExerciseSheet(req: r).environmentObject(engine) }
        .onDisappear { GlowZoom.pending = nil }
    }

    // Übung im Training: eigene, schnelle Logging-Ansicht; alles andere wie gehabt.
    // `now`: Anleitung der Übung, die gerade dran ist. Ihre Figur läuft schon im Dialog darunter, hier keine zweite (Jonas 2026-12-23)
    @ViewBuilder private func sheetBody(_ nodes: [UINode], guide: Bool = false, now: Bool = false) -> some View {
        if let n = nodes.first(where: { $0.t == "nat" && $0.str("kind") == "pain" }) {
            ScrollView { PainCheck(node: n).padding(16) }
                .background(Glow.bg.ignoresSafeArea())
        } else if let n = nodes.first(where: { $0.t == "nat" && $0.str("kind") == "summary" }) {
            NodeList(nodes: nodes.filter { $0.t != "nat" }, eyebrow: nil, showModeSwitch: false, head: AnyView(SummaryHead(node: n)))
        } else if ExerciseLog.isExercise(nodes) {
            ExerciseLog(nodes: nodes, guide: guide, now: now)
        } else if let run = nodes.first(where: { $0.t == "pgRun" }) {
            PlanGenRun(node: run)
        } else if let run = nodes.first(where: { $0.t == "bkRun" }) {
            PlanBuildRun(node: run)
        } else {
            NodeList(nodes: now ? nodes.filter { $0.t != "stage" } : nodes, eyebrow: nil, showModeSwitch: false)
        }
    }
}

// MARK: - Login

struct LoginScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    // App-Logo aus der Web-App (public/icon-192.png)
    private static let logo: UIImage? = Bundle.main.url(forResource: "icon-192", withExtension: "png", subdirectory: "public")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { UIImage(data: $0) }

    var body: some View {
        let gate = engine.gate
        // iPhone SE: Kopf klein halten, sonst liegt das Passwortfeld unter der Tastatur (KI-Tester 2026-12-24)
        let small = UIScreen.main.bounds.height < 700
        ScrollView {
            VStack(spacing: 0) {
                Group {
                    if let logo = Self.logo {
                        Image(uiImage: logo).resizable().scaledToFit().accessibilityLabel("Celado")
                    } else {
                        Image(systemName: "bolt.heart.fill").resizable().symbolA11y("bolt.heart.fill").scaledToFit().padding(18).foregroundStyle(.orange)
                    }
                }
                .frame(width: small ? 56 : 96, height: small ? 56 : 96)
                .clipShape(RoundedRectangle(cornerRadius: small ? 13 : 22, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                .padding(.top, small ? 12 : 56)

                Text(gate?.str("title") ?? "celado")
                    .font(small ? .title.bold() : .largeTitle.bold())
                    .padding(.top, small ? 10 : 20)
                if let t = gate?.str("text") {
                    Text(t).font(.body).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 6)
                        .padding(.horizontal, 24)
                }

                VStack(spacing: 0) {
                    ForEach(Array((gate?.list("fields") ?? []).enumerated()), id: \.offset) { i, f in
                        if i > 0 { Divider().padding(.leading, 16) }
                        FieldView(node: f.with(["label": ""]))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 50)
                    }
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(.top, small ? 16 : 28)

                if let msg = gate?.str("msg") {
                    Text(msg).font(.footnote).foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                }

                if let submit = gate?.node("submit") {
                    GlowButton(node: submit.with(["style": "pri"]))
                        .padding(.top, 20)
                }

                VStack(spacing: 0) {
                    ForEach(Array((gate?.list("links") ?? []).enumerated()), id: \.offset) { _, l in
                        // Mindestens 44 pt hoch (HIG accessibility.md › Controls), vorher nur die Schrifthöhe (~18 pt)
                        Button { engine.tap(l.str("act")) } label: {
                            Text(l.str("label") ?? "").frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .font(.subheadline.weight(.medium))
                    }
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Glow.bg.ignoresSafeArea())
    }
}

// MARK: - Liste aus Bausteinen (wie die Einstellungen-App)

struct Block: Identifiable {
    let id: Int
    var header: UINode?
    var nodes: [UINode]
    var bare: Bool   // ohne Kartenhintergrund (Begrüßung, Buttons, Hinweise …)
    var footer: String? = nil
}

enum Blocks {
    // ohne Kartenhintergrund
    static let bareTypes: Set<String> = ["hrEx", "dayhero", "week", "pills", "planBoard", "planWeek", "planActs", "greet", "title", "chips", "tiles", "stats", "button", "buttons", "text", "muscles", "grid", "pager", "seg", "stage"]
    // Einstellungs-Zeilen: hintereinander in EINE Karte
    static let controlTypes: Set<String> = ["menu", "stepper", "select", "toggle", "field", "fieldsRow", "times"]
    static let fieldTypes: Set<String> = ["seg", "field", "select", "sets", "chips", "toggle", "stepper", "menu", "times"]

    // Bausteine in Abschnitte (Sections) aufteilen
    static func pillable(_ n: UINode) -> Bool {
        n.t == "button" && !n.bool("icon") && !n.bool("disabled") && (n.str("label") ?? "").count <= 24 && !(n.str("label") ?? "").isEmpty
    }

    static func make(_ nodes: [UINode], eyebrow: String?) -> [Block] {
        var out: [Block] = []
        var header: UINode?
        var i = 0
        func add(_ items: [UINode], bare: Bool) {
            guard !items.isEmpty else { return }
            out.append(Block(id: out.count, header: header, nodes: items, bare: bare))
            header = nil
        }
        if let eyebrow = eyebrow { add([UINode(["t": "text", "text": eyebrow, "style": "cap"])], bare: true) }
        while i < nodes.count {
            let n = nodes[i]
            let next = i + 1 < nodes.count ? nodes[i + 1] : nil
            // Mehrere kurze Buttons hintereinander: klein und nebeneinander statt untereinander (Glas-Pillen)
            if pillable(n), let nx = next, pillable(nx) {
                var run = [n]
                var j = i + 1
                while j < nodes.count, run.count < 3, pillable(nodes[j]) { run.append(nodes[j]); j += 1 }
                add([UINode(["t": "pills", "items": run.map { b in
                    ["label": b.str("label") ?? "", "sf": b.str("sf") ?? "", "act": b.str("act") ?? "",
                     "bad": b.str("style") == "danger", "pri": b.str("style") == "pri"] as [String: Any] }])], bare: true)
                i = j; continue
            }
            // [−] Wert [+]  ->  ein Stepper
            if n.t == "button", n.bool("icon"), n.str("sf") == "minus", let mid = next, mid.t == "text",
               i + 2 < nodes.count, nodes[i + 2].t == "button", nodes[i + 2].str("sf") == "plus" {
                add([UINode(["t": "stepper", "value": mid.str("text") ?? "", "dec": n.str("act") ?? "", "inc": nodes[i + 2].str("act") ?? "",
                             "label": header?.str("text") ?? ""])], bare: false)
                i += 3; continue
            }
            // Reha „Wann spürst du es?“: Auswahl + Erklärung in einer Karte, Hinweis zur Beratung als Fußzeile
            if n.t == "text", n.str("style") == "head", let seg = next, seg.t == "seg", seg.list("items").count == 3,
               i + 2 < nodes.count, nodes[i + 2].t == "text", nodes[i + 2].str("style") == "cap",
               (n.str("text") ?? "").hasPrefix("Wann spürst") {
                var b = Block(id: out.count, header: UINode(["t": "header", "text": n.str("text") ?? ""]),
                              nodes: [seg.with(["t": "painLevel", "hint": nodes[i + 2].str("text") ?? ""])], bare: false)
                var used = 3
                if i + 3 < nodes.count, nodes[i + 3].t == "text", nodes[i + 3].str("style") == "note" {
                    b.footer = nodes[i + 3].str("text"); used = 4
                }
                header = nil
                out.append(b)
                i += used; continue
            }
            // Überschrift, kurzer Hinweis, Liste (Fitness: „Training“ / „Neue Übungen: …“): der Hinweis wird Fußzeile
            // UNTER der Liste wie in Apples Einstellungen. Vorher stand er lose zwischen Überschrift und Liste,
            // mit anderem Einzug und großen Abständen (Jonas 2026-12-15, Screenshot 3).
            if n.t == "text", n.str("style") == "cap", header != nil, let hint = n.str("text"), !hint.isEmpty, hint.count <= 220,
               let nx = next, nx.t == "card" || nx.t == "section" {
                let before = out.count
                if nx.t == "card" { addCard(nx.list("items"), into: &out, header: &header) }
                else {
                    var part: [UINode] = []
                    for item in flatten(nx.list("items")) {
                        if item.t == "header" { add(part, bare: false); part = []; header = item } else { part.append(item) }
                    }
                    add(part, bare: false)
                }
                if out.count > before { out[out.count - 1].footer = hint }
                i += 2; continue
            }
            switch n.t {
            case "header":
                header = n
            case "text" where n.str("style") == "cap" && (n.str("text") ?? "").count < 44 && next.map({ fieldTypes.contains($0.t) || ($0.t == "button" && $0.bool("icon")) }) == true:
                header = UINode(["t": "header", "text": n.str("text") ?? ""])
            case "section":
                // Zwischenüberschriften (z. B. „Brust“, „Gleiche Bewegung“) werden eigene Abschnitte
                var part: [UINode] = []
                for item in flatten(n.list("items")) {
                    if item.t == "header" { add(part, bare: false); part = []; header = item } else { part.append(item) }
                }
                add(part, bare: false)
            case "card" where GoalCard.matches(n):
                // Ziel-Assistent oben im Plan: eine eigene, aufgeräumte Kachel
                add([n.with(["t": "goalCard"])], bare: true)
            case "card":
                addCard(n.list("items"), into: &out, header: &header)
            case "fold", "group", "sets":
                add(flatten([n]), bare: false)
            case "woEx":
                var items: [UINode] = [n.with(["t": "woHead"])]
                if n.bool("open") {
                    items.append(UINode(["t": "woTH", "head": n.raw["head"] ?? [Any]()]))
                    items.append(contentsOf: n.list("rows").map { $0.with(["t": "woTR"]) })
                    if let tip = n.str("tip"), !tip.isEmpty { items.append(UINode(["t": "text", "text": tip, "style": "cap"])) }
                }
                add(items, bare: false)
            case "list" where n.bool("ordered"):
                add(n.strings("items").enumerated().map { UINode(["t": "step", "n": $0.offset + 1, "text": $0.element]) }, bare: false)
            case "peDay":
                // Jeder Trainingstag lässt sich auf- und zuklappen (Jonas 2026-12-04)
                header = UINode(["t": "peHeader", "key": n.str("key") ?? "", "day": n.raw["day"] ?? NSNull(), "del": n.str("del") ?? "",
                                 "fold": true, "text": "Tag " + (n.str("key") ?? ""),
                                 "n": n.list("rows").filter { $0.t == "peRow" }.count])
                var items: [UINode] = []
                if let name = n.node("name") { items.append(name.with(["label": "Name"])) }
                items.append(contentsOf: n.list("rows"))
                items.append(contentsOf: n.list("extra").map { $0.with(["style": "ghost"]) })
                add(items, bare: false)
            default:
                if controlTypes.contains(n.t), header == nil, let last = out.last, !last.bare,
                   last.nodes.allSatisfy({ controlTypes.contains($0.t) }) {
                    out[out.count - 1].nodes.append(n)
                } else {
                    add([n], bare: bareTypes.contains(n.t))
                }
            }
            i += 1
        }
        if let h = header { out.append(Block(id: out.count, header: h, nodes: [], bare: true)) }
        return polish(out)
    }

    // Feinschliff wie in Apples Apps
    static func polish(_ input: [Block]) -> [Block] {
        var out = input
        // Schalter: kurzer Titel in der Zeile, die lange Erklärung klein darunter (Abschnitts-Fußzeile)
        for k in out.indices where !out[k].bare && out[k].nodes.allSatisfy({ $0.t == "toggle" }) {
            let long = out[k].nodes.compactMap { $0.str("sub") }.filter { $0.count > 50 }
            if !long.isEmpty {
                out[k].footer = long.joined(separator: "\n\n")
                out[k].nodes = out[k].nodes.map { ($0.str("sub")?.count ?? 0) > 50 ? $0.with(["sub": NSNull()]) : $0 }
            }
        }
        // Übung: „So geht’s“ direkt unter die Muskeln, damit man es sofort sieht
        if let how = out.firstIndex(where: { ($0.header?.str("text") ?? "").hasPrefix("So geht") }),
           let anchor = out.firstIndex(where: { $0.nodes.contains(where: { $0.t == "muscles" }) }), anchor + 1 < how {
            let block = out.remove(at: how)
            out.insert(block, at: anchor + 1)
        }
        return out.enumerated().map { i, b in Block(id: i, header: b.header, nodes: b.nodes, bare: b.bare, footer: b.footer) }
    }

    // Karte aus der Web-App: Überschriften in der Karte werden zu Abschnitten wie in der Einstellungen-App
    static func addCard(_ items: [UINode], into out: inout [Block], header: inout UINode?) {
        var current: [UINode] = []
        func flush() {
            if !current.isEmpty { out.append(Block(id: out.count, header: header, nodes: current, bare: false)); header = nil }
            current = []
        }
        let flat = flatten(items)
        let isHead: (UINode) -> Bool = { $0.t == "text" && $0.str("style") == "head" && ($0.str("text") ?? "").count < 50 }
        let split = flat.filter(isHead).count >= 2 || (flat.first.map { !isHead($0) } ?? false) && flat.contains(where: isHead) && flat.contains(where: { $0.t == "toggle" })
        for (k, n) in flat.enumerated() {
            if split, isHead(n), k > 0, !current.isEmpty {
                flush()
                header = UINode(["t": "header", "text": n.str("text") ?? ""])
                continue
            }
            if n.t == "list", n.bool("ordered") {
                current.append(contentsOf: n.strings("items").enumerated().map { UINode(["t": "step", "n": $0.offset + 1, "text": $0.element]) })
                continue
            }
            current.append(k == 0 && n.t == "text" && n.str("style") == "head" ? n.with(["t": "cardTitle"]) : n)
        }
        flush()
    }

    // Aufklappbare Teile, Supersatz-Gruppen und Satz-Tabellen werden zu einzelnen Listenzeilen
    static func flatten(_ nodes: [UINode]) -> [UINode] {
        var out: [UINode] = []
        for n in nodes {
            switch n.t {
            case "fold":
                out.append(n.with(["t": "foldHead"]))
                if n.bool("open") {
                    var inner = flatten(n.list("items").flatMap { $0.t == "card" ? $0.list("items") : [$0] })
                    if let first = inner.first, first.t == "text", first.str("text") == n.str("title") { inner.removeFirst() }
                    out.append(contentsOf: inner)
                }
            case "group":
                out.append(UINode(["t": "groupHead", "text": n.str("label") ?? "", "sub": n.str("sub") ?? "", "split": n.str("split") ?? ""]))
                out.append(contentsOf: flatten(n.list("items")).map { $0.with(["grouped": true]) })
            case "sets":
                out.append(UINode(["t": "setsHead", "head": n.strings("head")]))
                out.append(contentsOf: n.list("rows").map { $0.with(["t": "setRow"]) })
            case "section":
                out.append(contentsOf: flatten(n.list("items")))
            case "card":
                out.append(contentsOf: flatten(n.list("items")))
            default:
                out.append(n)
            }
        }
        return out
    }
}

struct NodeList: View {
    let nodes: [UINode]
    let eyebrow: String?
    let showModeSwitch: Bool
    var head: AnyView? = nil
    @EnvironmentObject var engine: GlowrepEngine
    // Einklappbare Abschnitte (z. B. Startwerte je Trainingstag): der erste ist offen, die anderen zu
    @State private var toggled: Set<String> = []
    // Übungen ziehen: auf eine andere legen = Supersatz, dazwischen = umsortieren
    @StateObject private var drag = ExerciseDrag()

    var body: some View {
        let blocks = Blocks.make(nodes, eyebrow: eyebrow)
        let firstFold = blocks.first { $0.header?.bool("fold") == true }?.id
        List {
            if let head = head {
                Section {
                    head
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }
            }
            ForEach(blocks) { block in
                let key = block.header?.str("text") ?? ""
                let folds = block.header?.bool("fold") == true
                let open = !folds || ((block.id == firstFold) != toggled.contains(key))
                Section {
                    if open {
                        let custom = Reorder.usesSupersetDrag(block.nodes)
                        let keys = block.nodes.compactMap { $0.str("mv") }
                        ForEach(block.nodes.keyed()) { item in
                            let n = item.node
                            NodeRow(node: n, bare: block.bare)
                                .modifier(BareRow(bare: block.bare))
                                .modifier(ExerciseDragRow(mv: custom ? n.str("mv") : nil, keys: keys, label: n.str("title") ?? "Übung", drag: drag))
                                .moveDisabled(custom || n.str("mv") == nil)
                        }
                        // Übungen gedrückt halten und ziehen. Heutiges Training und Plan: eigenes Ziehen mit Supersatz
                        // (ExerciseDragRow), alle anderen Listen: normales Umsortieren der Liste
                        .onMove(perform: custom ? nil : Reorder.handler(block.nodes, engine: engine))
                    }
                } header: {
                    if let h = block.header {
                        if folds {
                            let flip = {
                                withAnimation(.snappy) { if toggled.contains(key) { toggled.remove(key) } else { toggled.insert(key) } }
                            }
                            if h.t == "peHeader" {
                                PlanDayHeader(node: h, open: open, toggle: flip)
                            } else {
                                FoldHeader(text: key, open: open, toggle: flip)
                            }
                        } else {
                            SectionHeader(node: h)
                        }
                    }
                } footer: {
                    if let f = block.footer { Text(f) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .readableWidth()
        .contentMargins(.top, head == nil ? nil : 0, for: .scrollContent)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .animation(.default, value: nodes.count)
        .scrollDisabled(drag.active)
        .overlay { DragGhost(drag: drag) }
        .sensoryFeedback(.selection, trigger: drag.feedbackKey)
    }
}

// Abschnittskopf zum Ein- und Ausklappen (ganze Zeile tippbar, Pfeil dreht sich)
struct FoldHeader: View {
    let text: String
    let open: Bool
    let toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            HStack {
                Text(text).font(.title3.weight(.bold)).foregroundStyle(.primary).textCase(nil)
                    .multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.down").symbolA11y("chevron.down")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 0 : -90))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(open ? "Einklappen" : "Ausklappen")
    }
}

// Ziehen zum Sortieren. Jede verschiebbare Zeile trägt „mv“: „t:<Position>“ (heutiges Training) oder „p:<Tag>:<Position>“ (Plan).
// Nach dem Ziehen schickt die App die neue Reihenfolge aller verschiebbaren Zeilen des Abschnitts an die Web-Logik,
// z. B. „ord:t:3,0,1,2“ oder „ord:p:A:1,0,2“. Zeilen ohne „mv“ (Überschriften, „Übung hinzufügen“) bleiben, wo sie sind.
enum Reorder {
    // „t:3“ -> („t“, „3“), „p:A:2“ -> („p:A“, „2“)
    static func parts(_ mv: String) -> (prefix: String, index: String) {
        let p = mv.split(separator: ":").map(String.init)
        return (p.dropLast().joined(separator: ":"), p.last ?? "")
    }

    // Heutiges Training („t:…“) und Plan („p:…“) können Supersätze bilden und nutzen das eigene Ziehen
    static func usesSupersetDrag(_ nodes: [UINode]) -> Bool {
        let keys = nodes.compactMap { $0.str("mv") }
        return keys.count > 1 && keys.allSatisfy { $0.hasPrefix("t:") || $0.hasPrefix("p:") }
    }

    // Übung src auf Übung dst gelegt: „ss:t:4:2“ bzw. „ss:p:A:4:2“
    static func linkAction(_ src: String, onto dst: String) -> String? {
        let a = parts(src), b = parts(dst)
        guard a.prefix == b.prefix, a.index != b.index, !a.index.isEmpty, !b.index.isEmpty else { return nil }
        return "ss:\(a.prefix):\(a.index):\(b.index)"
    }

    // Übung src vor oder hinter dst abgelegt: neue Reihenfolge wie bei onMove („ord:t:3,0,1,2“)
    static func moveAction(keys all: [String], _ src: String, to dst: String, after: Bool) -> String? {
        let prefix = parts(src).prefix
        let keys = all.filter { parts($0).prefix == prefix }
        var list = keys.filter { $0 != src }
        guard keys.contains(src), let k = list.firstIndex(of: dst) else { return nil }
        list.insert(src, at: after ? k + 1 : k)
        guard list != keys else { return nil }
        return "ord:\(prefix):\(list.map { parts($0).index }.joined(separator: ","))"
    }

    // nächste verschiebbare Übung im selben Abschnitt (für VoiceOver „Supersatz mit nächster Übung“)
    static func next(after mv: String, keys all: [String]) -> String? {
        let prefix = parts(mv).prefix
        let keys = all.filter { parts($0).prefix == prefix }
        guard let k = keys.firstIndex(of: mv), k + 1 < keys.count else { return nil }
        return keys[k + 1]
    }

    // nil, wenn der Abschnitt weniger als zwei verschiebbare Zeilen hat: dann bietet die Liste kein Ziehen an
    static func handler(_ nodes: [UINode], engine: GlowrepEngine) -> ((IndexSet, Int) -> Void)? {
        guard nodes.filter({ $0.str("mv") != nil }).count > 1 else { return nil }
        return { from, to in apply(nodes, from: from, to: to, engine: engine) }
    }

    static func apply(_ nodes: [UINode], from: IndexSet, to: Int, engine: GlowrepEngine) {
        var list = nodes
        list.move(fromOffsets: from, toOffset: to)
        let keys = list.compactMap { $0.str("mv") }
        guard let first = keys.first else { return }
        let parts = first.split(separator: ":").map(String.init)
        guard parts.count >= 2 else { return }
        let prefix = parts.dropLast().joined(separator: ":")          // „t“ oder „p:A“
        let order = keys.compactMap { k -> String? in
            let p = k.split(separator: ":").map(String.init)
            return p.dropLast().joined(separator: ":") == prefix ? p.last : nil
        }
        let old = nodes.compactMap { $0.str("mv") }.compactMap { $0.split(separator: ":").last.map(String.init) }
        guard order.count == keys.count, order != old else { return }
        // onMove ruft auf dem Main Thread auf, ist im SDK aber nicht als Main Actor markiert
        let act = "ord:\(prefix):\(order.joined(separator: ","))"
        MainActor.assumeIsolated { engine.tap(act) }
    }
}

// MARK: - Supersatz per Ziehen (Jonas 2026-12-04, neu 2026-12-08)
// Übung gedrückt halten und ziehen. Mitte einer anderen Übung = Supersatz (Zeile hebt sich ab, „Supersatz“-Marke),
// oberes oder unteres Drittel = davor bzw. dahinter einsortieren (Linie). Die Web-Logik bekommt „ss:…“ oder „ord:…“.
// Eigene Geste (lange drücken, dann ziehen) statt Drag & Drop des Systems: In iPhone-Listen kommt das Ablegen
// auf einer Zeile (onDrop) nicht an, darum ließ sich auf dem Gerät weder sortieren noch ein Supersatz bilden.
enum DropZone: Equatable { case before, onto, after }

// Fingerposition getrennt, damit beim Ziehen nur die schwebende Vorschau neu zeichnet, nicht die ganze Liste
final class DragPointer: ObservableObject {
    @Published var point: CGPoint = .zero
}

@MainActor
final class ExerciseDrag: ObservableObject {
    @Published var source: String?     // „mv“ der gezogenen Übung
    @Published var target: String?     // Zeile unter dem Finger
    @Published var zone: DropZone = .onto
    @Published var label = ""          // Name der gezogenen Übung (schwebende Vorschau)
    let pointer = DragPointer()
    var frames: [String: CGRect] = [:] // Zeilen in globalen Koordinaten
    var feedbackKey: String { "\(target ?? "")|\(zone)" }
    var active: Bool { source != nil }

    func reset() { source = nil; target = nil; zone = .onto; label = "" }

    func begin(_ mv: String, label: String) {
        source = mv; target = nil; zone = .onto; self.label = label
        if let f = frames[mv] { pointer.point = CGPoint(x: f.midX, y: f.midY) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func move(to p: CGPoint, keys: [String]) {
        pointer.point = p
        guard let src = source else { return }
        let prefix = Reorder.parts(src).prefix
        let rows = keys.filter { Reorder.parts($0).prefix == prefix }.compactMap { k -> (String, CGRect)? in
            guard let f = frames[k], f.height > 0 else { return nil }
            return (k, f)
        }
        var hit: String? = nil
        var z: DropZone = .onto
        if let row = rows.first(where: { p.y >= $0.1.minY && p.y <= $0.1.maxY }) {
            if row.0 != src {
                let r = (p.y - row.1.minY) / row.1.height
                hit = row.0
                z = r < 0.3 ? .before : r > 0.7 ? .after : .onto
            }
        } else if let first = rows.min(by: { $0.1.minY < $1.1.minY }), p.y < first.1.minY, first.0 != src {
            hit = first.0; z = .before      // über der ersten Übung: ganz nach oben
        } else if let last = rows.max(by: { $0.1.maxY < $1.1.maxY }), p.y > last.1.maxY, last.0 != src {
            hit = last.0; z = .after        // unter der letzten Übung: ganz nach unten
        }
        if target != hit || zone != z { target = hit; zone = z }
    }

    // Ergebnis beim Loslassen: „ss:…“ (Supersatz) oder „ord:…“ (neue Reihenfolge), nil = nichts ändern
    func finish(keys: [String]) -> String? {
        defer { reset() }
        guard let src = source, let dst = target, src != dst else { return nil }
        return zone == .onto ? Reorder.linkAction(src, onto: dst) : Reorder.moveAction(keys: keys, src, to: dst, after: zone == .after)
    }
}

struct ExerciseDragRow: ViewModifier {
    let mv: String?
    let keys: [String]                 // alle verschiebbaren Übungen der Liste in Anzeige-Reihenfolge
    var label: String = ""
    @ObservedObject var drag: ExerciseDrag
    var perform: ((String) -> Void)? = nil   // Standard: an die Web-Logik (engine.tap)
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared

    func body(content: Content) -> some View {
        if let mv {
            let hovering = drag.target == mv && drag.source != nil && drag.source != mv
            let lifted = drag.source == mv
            content
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drag.frames[mv] = $0 }
                .opacity(lifted ? 0.35 : 1)
                .background {
                    if hovering && drag.zone == .onto {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(theme.day.opacity(0.14))
                            .padding(-5)
                    }
                }
                .overlay(alignment: .trailing) {
                    if hovering && drag.zone == .onto {
                        Label("Supersatz", systemImage: "link")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.regularMaterial, in: Capsule())
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: drag.zone == .before ? .top : .bottom) {
                    if hovering && drag.zone != .onto {
                        Capsule().fill(theme.day)
                            .frame(height: 3)
                            .offset(y: drag.zone == .before ? -7 : 7)
                            .allowsHitTesting(false)
                    }
                }
                .animation(.snappy(duration: 0.18), value: hovering ? drag.zone : nil)
                .animation(.snappy(duration: 0.18), value: lifted)
                .modifier(HoldDrag(began: { _ in pickUp(mv) }, changed: { p in moveTo(mv, p) }, ended: { ok in drop(mv, ok) }))
                .accessibilityAction(named: "Supersatz mit nächster Übung") {
                    if let nx = Reorder.next(after: mv, keys: keys), let act = Reorder.linkAction(nx, onto: mv) {
                        if let perform { perform(act) } else { engine.tap(act) }
                    }
                }
        } else {
            content
        }
    }

    private func pickUp(_ mv: String) {
        if drag.source == nil { drag.begin(mv, label: label) }
    }

    private func moveTo(_ mv: String, _ p: CGPoint) {
        if drag.source == nil { drag.begin(mv, label: label) }
        guard drag.source == mv else { return }
        drag.move(to: p, keys: keys)
    }

    // ok = losgelassen (ablegen), sonst abgebrochen (z. B. Anruf): Ziehen ohne Änderung beenden
    private func drop(_ mv: String, _ ok: Bool) {
        guard drag.source == mv else { return }
        if ok, let act = drag.finish(keys: keys) {
            if let perform { perform(act) } else { engine.tap(act) }
        } else if !ok {
            drag.reset()
        }
    }
}

/// Halten (0,6 s) und dann ziehen. Ab iOS 18 als UIKit-Erkenner, damit Scrollen auf der Zeile frei bleibt (siehe HSwipe).
struct HoldDrag: ViewModifier {
    let began: (CGPoint) -> Void
    let changed: (CGPoint) -> Void
    let ended: (Bool) -> Void
    @GestureState private var pressing = false
    @State private var active = false

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.gesture(HoldDragRecognizer(began: began, changed: changed, ended: ended))
        } else {
            content
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.6, maximumDistance: 6)
                        .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
                        .updating($pressing) { value, state, _ in
                            if case .second(true, _) = value { state = true }
                        }
                        .onChanged { value in
                            MainActor.assumeIsolated {
                                guard case .second(true, let d) = value else { return }
                                if !active { active = true; began(d?.location ?? .zero) }
                                if let d { changed(d.location) }
                            }
                        }
                        .onEnded { _ in MainActor.assumeIsolated { if active { active = false; ended(true) } } }
                )
                .onChange(of: pressing) { _, now in
                    guard !now else { return }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        if active { active = false; ended(false) }
                    }
                }
        }
    }
}

// Schwebende Vorschau der gezogenen Übung unter dem Finger (liegt über der Liste)
struct DragGhost: View {
    @ObservedObject var drag: ExerciseDrag
    var body: some View {
        GeometryReader { g in
            if drag.source != nil {
                DragGhostLabel(pointer: drag.pointer, label: drag.label, origin: g.frame(in: .global).origin, onto: drag.target != nil && drag.zone == .onto)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct DragGhostLabel: View {
    @ObservedObject var pointer: DragPointer
    let label: String
    let origin: CGPoint
    let onto: Bool
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: onto ? "link" : "line.3.horizontal").symbolA11y(onto ? "link" : "line.3.horizontal").font(.caption.weight(.bold))
            Text(label).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .frame(maxWidth: 280)
        .position(x: pointer.point.x - origin.x, y: pointer.point.y - origin.y - 36)
    }
}

// MARK: - Aufgeklappt (iPhone Duo quer): Liste links, Detail rechts (Entwurf A, Jonas 2026-12-20)

enum WideLayout {
    // Fensterbreite ab der zwei Spalten stehen: Duo innen quer ca. 951 pt, hochkant ca. 669 pt, größtes iPhone 440 pt
    static let minWidth: CGFloat = 800
}

private struct WideLayoutKey: EnvironmentKey { static let defaultValue = false }
private struct OpenCoachKey: EnvironmentKey { static let defaultValue: ((CoachKind) -> Void)? = nil }

extension EnvironmentValues {
    var wideLayout: Bool {
        get { self[WideLayoutKey.self] }
        set { self[WideLayoutKey.self] = newValue }
    }
    // Gesetzt nur aufgeklappt: Schlaf/Erholung/Belastung öffnen sich dann rechts statt als neue Seite
    var openCoach: ((CoachKind) -> Void)? {
        get { self[OpenCoachKey.self] }
        set { self[OpenCoachKey.self] = newValue }
    }
}

// Verweis auf eine Gesundheits-Detailseite: normal ein NavigationLink, aufgeklappt ein Knopf für die rechte Spalte
struct CoachLink<L: View>: View {
    let kind: CoachKind
    @ViewBuilder let label: () -> L
    @Environment(\.openCoach) private var openCoach

    init(kind: CoachKind, @ViewBuilder label: @escaping () -> L) {
        self.kind = kind
        self.label = label
    }

    var body: some View {
        if let open = openCoach {
            Button { open(kind) } label: { label() }
        } else {
            NavigationLink(value: kind) { label() }
        }
    }
}

// Zwei Spalten: links ca. 46 % (die gewohnte Seite), rechts das Detail. Schmal bleibt nur die linke Seite, unverändert.
struct WideSplit<Left: View, Right: View>: View {
    let wide: Bool
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right
    @State private var width: CGFloat = 0

    init(wide: Bool, @ViewBuilder left: @escaping () -> Left, @ViewBuilder right: @escaping () -> Right) {
        self.wide = wide
        self.left = left
        self.right = right
    }

    var body: some View {
        HStack(spacing: 0) {
            left()
                .frame(width: wide && width > 0 ? (width * 0.46).rounded() : nil)
            if wide {
                Divider().ignoresSafeArea()
                right()
                    .frame(maxWidth: .infinity)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .animation(.smooth(duration: 0.3), value: wide)
    }
}

// Rechte Spalte: eigener Navigationsstapel, damit Detailseiten darin weiter verlinken können
struct WidePane<C: View>: View {
    @EnvironmentObject private var engine: GlowrepEngine
    @ViewBuilder let content: () -> C

    init(@ViewBuilder content: @escaping () -> C) { self.content = content }

    var body: some View {
        NavigationStack {
            content()
                .navigationDestination(for: CoachKind.self) { k in
                    ScoreDetail(kind: k, day: GlowrepCoach.shared.today?.carryDay).environmentObject(engine)
                }
        }
        .background(Glow.bg.ignoresSafeArea())
    }
}

// Breite Bildschirme (aufgeklapptes iPhone Duo, iPad-ähnliche Breiten): Inhalt höchstens ~720 pt breit und mittig,
// damit Karten und Textzeilen nicht über die ganze Breite gezogen werden. Auf normalen iPhones ändert sich nichts.
struct ReadableWidth: ViewModifier {
    var limit: CGFloat = 720
    @State private var width: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, width > limit + 60 ? (width - limit) / 2 : nil, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    func readableWidth(_ limit: CGFloat = 720) -> some View { modifier(ReadableWidth(limit: limit)) }
}

// Zeilen ohne Kartenhintergrund (Begrüßung, große Buttons, Hinweise)
struct BareRow: ViewModifier {
    let bare: Bool
    func body(content: Content) -> some View {
        if bare {
            content
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
        } else {
            content
        }
    }
}

struct SectionHeader: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        if node.t == "peHeader" { PlanDayHeader(node: node) } else { plain }
    }
    private var plain: some View {
        HStack {
            Text(node.str("text") ?? "")
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .textCase(nil)
            Spacer()
            if let act = node.str("act") {
                Button(node.str("value") ?? "Ändern") { engine.tap(act) }
                    .font(.subheadline)
                    .textCase(nil)
            }
        }
    }
}

// MARK: - Ein Baustein

struct NodeRow: View {
    let node: UINode
    let bare: Bool
    @EnvironmentObject var engine: GlowrepEngine

    var body: some View {
        switch node.t {
        case "pills": PillButtons(items: node.list("items"))
        case "planBoard": PlanBoard(tiles: node.list("items"), assistant: node)
        case "planWeek": PlanWeekBoard()
        case "planActs": PlanActions(act: node.str("act"))
        case "warmRow": WarmRow(node: node)
        case "rotateRow": RotateRow(node: node)
        case "row" where node.has("phase"): PhaseHead(node: node)
        case "row": RowView(node: node)
        case "button":
            if bare || node.str("style") == "pri" { GlowButton(node: node, full: !node.bool("icon")) } else { ButtonRow(node: node) }
        case "buttons":
            HStack {
                VStack(alignment: .leading) {
                    Text(node.str("title") ?? "").font(.headline)
                    if let s = node.str("sub") { Text(s).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, b in GlowButton(node: b, full: false) }
            }
        case "text": TextNode(node: node)
        case "title": Text(node.str("text") ?? "").font(.title.bold())
        case "header": Text(node.str("text") ?? "").font(.headline)
        case "greet": GreetView(node: node)
        case "recovery": RecoveryView(node: node)
        case "week": WeekView(node: node)
        case "goalCard": GoalCard(node: node)
        case "ring":
            HStack(spacing: 16) {
                RingView(node: node, size: node.bool("big") ? 84 : 56, line: node.bool("big") ? 10 : 7)
                Text(node.str("label") ?? "").font(.headline)
            }
            .padding(.vertical, 6)
        case "dur": DurView(node: node)
        case "liveCard": LiveCard(node: node)
        case "dayhero": DayHero(node: node)
        case "stats": StatsView(node: node)
        case "trend": TrendCard(node: node)
        case "woHead": WoHead(node: node)
        case "woTH": WoTableHead(node: node)
        case "woTR": WoTableRow(node: node)
        case "radar": RadarView(node: node)
        case "bars": BarsView(node: node)
        case "tiles": TilesView(node: node)
        case "seg": SegView(node: node)
        case "painLevel": PainLevelCard(node: node)
        case "chips": ChipsView(node: node)
        case "toggle":
            Toggle(isOn: Binding(get: { node.bool("on") }, set: { engine.set(node.str("act"), $0) })) {
                HStack(spacing: 12) {
                    if let img = node.node("img") {
                        ImageNode(node: img, maxSide: 44)
                            .frame(width: 44, height: 44)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(node.str("label") ?? "")
                        if let s = node.str("sub") { Text(s).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
            }
            .tint(Glow.toggle)
        case "select": SelectView(node: node)
        case "field": FieldView(node: node)
        case "stepper": StepperRow(node: node)
        case "setsHead": SetsHead(node: node)
        case "setRow": SetRow(node: node)
        case "list": ListNode(node: node)
        case "pgGraph": PlanGraph(node: node)
        case "stage":
            ExerciseStage(exercise: node.str("ex") ?? "", level: 1)
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        case "img": ImageNode(node: node)
        case "foldHead": FoldHead(node: node)
        case "cardTitle": Text(node.str("text") ?? "").font(.headline)
        case "step": StepRow(node: node)
        case "muscles": MusclesView(node: node)
        case "hrEx": HrExerciseCard(node: node)
        case "grid": SportGrid(node: node)
        case "pager": PagerView(node: node)
        case "menu": MenuRow(node: node)
        case "fieldsRow": FieldsRow(items: node.list("items"))
        case "setupRow": SetupRow(node: node)
        case "times": TimesRow(node: node)
        case "peRow": PlanRow(node: node)
        case "groupHead": SupersetHead(node: node)
        default:
            if let t = node.str("text") ?? node.str("label") ?? node.str("title") { Text(t) }
        }
    }
}

// Kopf einer Supersatz-Gruppe im Fitness-Tab: „Supersatz · im Wechsel“ und rechts „Trennen“
struct SupersetHead: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "link").symbolA11y("link").font(.caption.weight(.bold)).foregroundStyle(GlowTheme.shared.day)
            Text(node.str("text") ?? "Supersatz").font(.subheadline.weight(.semibold))
            if let s = node.str("sub") { Text("· \(s)").font(.subheadline).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            if let split = node.str("split") {
                Button { engine.tap(split) } label: {
                    Text("Trennen").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(Color.secondary)
                .accessibilityLabel("Supersatz trennen")
            }
        }
    }
}

// MARK: - Zeilen

struct RowView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine

    static func tint(_ name: String?) -> Color {
        switch name {
        case "purple": return .purple
        case "gray": return .gray
        case "blue": return .blue
        case "orange": return .orange
        case "teal": return .teal
        case "red": return .red
        case "pink": return .pink
        case "mint": return .mint
        default: return .green
        }
    }

    // Bekannte Einstellungs-Zeilen bekommen ein passendes SF-Symbol
    static func settingSymbol(_ title: String?) -> String? {
        switch title ?? "" {
        case "Aufwärmen": return "flame.fill"
        case "Kalender": return "calendar"
        case "Pausen-Ton": return "bell.fill"
        case "Abwechslung": return "shuffle"
        case "Daten & Backup": return "externaldrive.fill"
        case "App-Einführung": return "questionmark.circle.fill"
        case "Apple Health": return "heart.fill"
        case "Reha", "Reha-Übungen": return "cross.case.fill"
        case "Copenhagen": return "figure.cooldown"
        case "Supplements": return "pills.fill"
        case "Profil": return "person.fill"
        default: return nil
        }
    }

    var body: some View {
        let subs = node.strings("sub")
        let swipe = node.list("swipe")
        HStack(spacing: 12) {
            if node.bool("grouped") {
                Capsule().fill(GlowTheme.shared.day.opacity(0.85)).frame(width: 3, height: 34)
            }
            if let ring = node.node("ring") {
                // Übung mit Sätzen: derselbe Kreis wie beim Abhaken, füllt sich pro Satz
                ProgressCheck(done: Int(ring.num("d") ?? 0), total: Int(ring.num("n") ?? 1)) {
                    // läuft das Training, öffnet der Kreis den Trainings-Dialog (nur eine Trainingssicht, Jonas 2026-12-19)
                    let i = Int(ring.num("i") ?? 0)
                    engine.js("(function(){try{if(!GW.toLive('ex',\(i)))GW.quick(\(i));}catch(e){}})()")
                }
                .padding(.horizontal, -7)
            } else if node.has("check") {
                Button { engine.tap(node.str("checkAct") ?? node.str("act")) } label: {
                    Image(systemName: node.bool("check") ? "checkmark.circle.fill" : "circle").symbolA11y(node.bool("check") ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(node.bool("check") ? Color.green : Color(uiColor: .tertiaryLabel))
                        .tapArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(node.bool("check") ? "Erledigt: \(node.str("title") ?? "")" : "Abhaken: \(node.str("title") ?? "")")
            }
            Button { engine.tap(node.str("act")) } label: {
                HStack(spacing: 12) {
                if node.str("sf") == "plus.circle.fill" {
                    // „Übung hinzufügen“: schlichtes Plus wie in Apple-Apps statt großer Grafik
                    Image(systemName: "plus.circle.fill").symbolA11y("plus.circle.fill")
                        .font(.system(size: 22))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                        .frame(width: 30)
                } else if let bg = Color(css: node.str("icBg")), let sym = Self.settingSymbol(node.str("title")) {
                    // Einstellungs-Zeile: kleine Kachel mit SF-Symbol wie in der Einstellungen-App; auf der Plan-Seite Graphit (icInk, Jonas 2026-12-09)
                    let ink = node.bool("icInk")
                    Image(systemName: sym).symbolA11y(sym)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ink ? Glow.onInk : .white)
                        .frame(width: 29, height: 29)
                        .background(ink ? Glow.ink : bg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else if let img = node.node("img"), node.has("icBg") {
                    ImageNode(node: img, maxSide: 19)
                        .frame(width: 19, height: 19)
                        .frame(width: 29, height: 29)
                        .background(Color(css: node.str("icBg")) ?? Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else if let img = node.node("img") {
                    ImageNode(node: img, maxSide: 44)
                        .frame(width: 44, height: 44)
                        .background(Color(css: node.str("icBg")) ?? Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if let ic = node.str("ic") {
                    // Info-Zeile wie in Einstellungen: farbige Kachel mit weißem Symbol
                    Image(systemName: ic).symbolA11y(ic)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Self.tint(node.str("icTint")), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else if let em = node.str("emoji") {
                    // Eigene Sportart: Bild wie in der Auswahl (Padel- und Tennisschläger gezeichnet)
                    SportIcon(name: node.str("title") ?? "", emoji: em, size: 22)
                        .frame(width: 40, height: 40)
                        .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                } else if let sf = node.str("sf") {
                    Image(systemName: sf).symbolA11y(sf).font(.title2).foregroundStyle(.tint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.str("title") ?? "")
                        .font(node.bool("info") ? .headline : .body)
                        .foregroundStyle(node.str("sf") != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    ForEach(Array(subs.enumerated()), id: \.offset) { i, s in
                        Text(s).font(i == 0 ? .subheadline : .footnote)
                            .foregroundStyle(node.str("tint") == "warn" && i == 0 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    }
                }
                Spacer(minLength: 6)
                if let dots = node.node("dots") { DotsView(total: Int(dots.num("n") ?? 0), done: Int(dots.num("on") ?? 0)) }
                if let p = node.num("prog") {
                    ZStack {
                        Circle().stroke(Color(uiColor: .tertiarySystemFill), lineWidth: 3)
                        Circle().trim(from: 0, to: max(0.001, min(1, p)))
                            .stroke(p >= 1 ? Color.green : Color.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 20, height: 20)
                }
                if let v = node.str("value") {
                    if v.hasPrefix("✓") {
                        // Übung fertig: grüner Satzzähler
                        Text(v).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(Color.green.opacity(0.15), in: Capsule())
                            .foregroundStyle(.green)
                    } else {
                        Text(v).foregroundStyle(.secondary)
                    }
                }
                if let b = node.str("badge") {
                    Text(b).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .foregroundStyle(Glow.ink)
                }
                if node.bool("sel") {
                    Image(systemName: "checkmark").symbolA11y("checkmark").font(.body.weight(.semibold)).foregroundStyle(.tint)
                }
                if node.bool("chev") {
                    Image(systemName: node.has("expanded") ? (node.bool("expanded") ? "chevron.up" : "chevron.down") : "chevron.right").symbolA11y(node.has("expanded") ? (node.bool("expanded") ? "chevron.up" : "chevron.down") : "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
            }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Ohne Aktion nur nicht antippbar, aber nicht ausgegraut (z. B. Tageskachel „Tag D · Oberkörper“)
            .allowsHitTesting(node.str("act") != nil)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            ForEach(Array(swipe.filter { $0.str("edge") != "lead" }.enumerated()), id: \.offset) { _, s in
                Button(role: s.str("role") == "destructive" ? .destructive : nil) { engine.tap(s.str("act")) } label: {
                    Label(s.str("label") ?? "", systemImage: s.str("sf") ?? "circle")
                }
            }
        }
        .swipeActions(edge: .leading) {
            ForEach(Array(swipe.filter { $0.str("edge") == "lead" }.enumerated()), id: \.offset) { _, s in
                Button { engine.tap(s.str("act")) } label: {
                    Label(s.str("label") ?? "", systemImage: s.str("sf") ?? "circle")
                }
                .tint(Color(uiColor: .systemGray))
            }
        }
    }
}

struct ButtonRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Button { engine.tap(node.str("act")) } label: {
            HStack {
                if node.bool("icon") { Image(systemName: node.str("sf") ?? "circle").symbolA11y(node.str("sf") ?? "circle") }
                Text(node.str("label") ?? "")
                    .foregroundStyle(node.str("style") == "danger" ? AnyShapeStyle(.red) : node.has("on") ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                Spacer()
                if node.bool("on") { Image(systemName: "checkmark").symbolA11y("checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(node.bool("disabled"))
    }
}

// Kopf von Aufwärmen und Reha im Fitness-Tab: farbige Kachel, Bereiche als kleine Chips,
// Fortschritt als Balken, Zähler und Pfeil. Tippen klappt die Übungen auf und zu.
struct PhaseHead: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine

    private var reha: Bool { (node.str("title") ?? "").hasPrefix("Reha") }
    // Graphit statt Orange/Rot (Orange nur Belastung/Energie/Muskeln, Jonas 2026-12-14)
    private var color: Color { Glow.ink }
    // Schalter „Aufwärmen“ vor dem Start (nil = kein Schalter)
    private var sw: Bool? { node.raw["sw"] as? Bool }

    // „Leiste und Adduktoren, Sprunggelenk · ca. 14 min“ → Bereiche + Dauer
    private var parts: (areas: [String], time: String?) {
        let s = node.strings("sub").first ?? ""
        let bits = s.components(separatedBy: " · ")
        let time = bits.count > 1 ? bits.last : nil
        let areas = (bits.first ?? "").components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (areas, time)
    }

    var body: some View {
        let p = parts
        let done = node.num("prog") ?? 0
        if let on = sw {
            // Aufwärmen als Schalter (Entwurf Fitness): an = Liste aufklappbar, aus = „Heute ohne Aufwärmen“
            HStack(spacing: 12) {
                Button { if on { withAnimation(.snappy) { engine.tap(node.str("act")) } } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "flame").symbolA11y("flame")
                            .font(.system(size: 18, weight: .semibold)).foregroundStyle(.secondary)
                            .frame(width: 40, height: 40)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(node.str("title") ?? "").font(.headline).foregroundStyle(.primary)
                            Text(on ? [p.time, node.str("badge").map { "\($0) erledigt" } ?? node.str("value")].compactMap { $0 }.joined(separator: ", ") : (node.strings("sub").first ?? "Heute ohne Aufwärmen"))
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if on {
                            Image(systemName: "chevron.down").symbolA11y("chevron.down")
                                .font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(node.bool("open") ? 180 : 0))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(on ? (node.bool("open") ? "Übungen ausblenden" : "Übungen zeigen") : "")
                Toggle("Aufwärmen", isOn: Binding(get: { on }, set: { v in withAnimation(.snappy) { engine.js("GW.warmOn(\(v))") } }))
                    .labelsHidden()
                    .accessibilityLabel("Aufwärmen heute")
            }
            .padding(.vertical, 4)
            .sensoryFeedback(.selection, trigger: on)
        } else {
        Button { withAnimation(.snappy) { engine.tap(node.str("act")) } } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: reha ? "cross.case.fill" : "flame.fill").symbolA11y(reha ? "cross.case.fill" : "flame.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(node.str("title") ?? "").font(.headline)
                        Text([p.time, node.str("badge").map { "\($0) erledigt" } ?? node.str("value")].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: 6)
                    if done >= 1 {
                        Image(systemName: "checkmark.circle.fill").symbolA11y("checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                    }
                    Image(systemName: "chevron.down").symbolA11y("chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                        .rotationEffect(.degrees(node.bool("open") ? 180 : 0))
                }
                if !p.areas.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(p.areas, id: \.self) { a in
                                Text(a).font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .foregroundStyle(.secondary)
                                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                            }
                        }
                    }
                }
                if done > 0 && done < 1 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(uiColor: .tertiarySystemFill))
                            Capsule().fill(color).frame(width: g.size.width * done)
                        }
                    }
                    .frame(height: 5)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: node.bool("open"))
        }
    }
}

// Kleine Glas-Buttons nebeneinander (Liquid Glass ab iOS 26, sonst bordered)
struct PillButtons: View {
    let items: [UINode]
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                Button { engine.tap(it.str("act")) } label: {
                    Group {
                        if let sf = it.str("sf"), !sf.isEmpty { Label(it.str("label") ?? "", systemImage: sf) } else { Text(it.str("label") ?? "") }
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 2)
                    // Löschen: Symbol UND Schrift rot (Glas-Knöpfe färben sonst nur den Text)
                    .modifier(RedIf(on: it.bool("bad") && !it.bool("pri")))
                }
                .tint(it.bool("bad") ? Color.red : Glow.ink)
                .glowStyle(prominent: it.bool("pri"))
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// Rot nur für Löschen-Knöpfe ohne Füllung; andere Knöpfe behalten ihre Farben
struct RedIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.foregroundStyle(Color.red) } else { content }
    }
}

struct FoldHead: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Button { engine.tap(node.str("act")) } label: {
            HStack {
                Text(node.str("title") ?? "").font(.headline)
                Spacer()
                if let v = node.str("value") { Text(v).foregroundStyle(.secondary) }
                Image(systemName: "chevron.right").symbolA11y("chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .rotationEffect(.degrees(node.bool("open") ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Glas-Buttons

struct GlowButton: View {
    let node: UINode
    var full = true
    var floating = false
    @EnvironmentObject var engine: GlowrepEngine

    var body: some View {
        let style = node.str("style") ?? "sec"
        Button { engine.tap(node.str("act")) } label: {
            Group {
                if node.bool("icon") {
                    Image(systemName: node.str("sf") ?? "circle").symbolA11y(node.str("sf") ?? "circle").font(.body.weight(.semibold))
                        .frame(width: 24, height: 24)
                        .modifier(RedIf(on: style == "danger" && !node.bool("on")))
                } else {
                    Text(node.str("label") ?? "").font(.body.weight(.semibold))
                        .frame(maxWidth: full ? .infinity : nil)
                }
            }
            .padding(.vertical, 4)
        }
        .glowStyle(prominent: style == "pri" || node.bool("on"), ink: style != "danger", floating: floating)
        .controlSize(.large)
        .tint(style == "danger" ? .red : Glow.ink)
        .disabled(node.bool("disabled"))
        .accessibilityLabel(node.str("label") ?? "")
    }
}

extension View {
    // Knopf-Stil von celado (Apple-HIG-Prüfung 2026-12-14, Jonas: „Ja, beides bauen“):
    // Liquid Glass nur für schwebende Teile (Pausen-Leiste, Knopfleiste unten im Sheet, Schließen über der 3D-Figur),
    // HIG liquid-glass.md › „Don't use Liquid Glass in the content layer.“ Im Inhalt (Karten, Listen) schlichte
    // System-Knöpfe: grau gefüllt (.bordered) bzw. Graphit gefüllt (.borderedProminent).
    // ink: der Knopf hat die Graphit-Farbe der App, die Schrift darauf ist die Gegenfarbe (hell: weiß, dunkel: fast schwarz).
    // Knöpfe mit eigener Farbe (Rot zum Löschen) übergeben ink: false und behalten weiße Schrift.
    @ViewBuilder func glowStyle(prominent: Bool, ink: Bool = true, floating: Bool = false) -> some View {
        #if compiler(>=6.2)
        if floating, #available(iOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent).foregroundStyle(ink ? Glow.onInk : .white) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent).foregroundStyle(ink ? Glow.onInk : .white) } else { self.buttonStyle(.bordered) }
        }
        #else
        if prominent { self.buttonStyle(.borderedProminent).foregroundStyle(ink ? Glow.onInk : .white) } else { self.buttonStyle(.bordered) }
        #endif
    }
}

// MARK: - Texte

struct TextNode: View {
    let node: UINode
    var body: some View {
        let text = node.str("text") ?? ""
        switch node.str("style") ?? "body" {
        case "cap": Text(text).font(.footnote).foregroundStyle(.secondary)
        case "head": Text(text).font(.headline)
        case "good": Label(text, systemImage: "checkmark.seal.fill").foregroundStyle(.green).font(.subheadline)
        case "bad": Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).font(.subheadline)
        case "warn": Label(text, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red).font(.subheadline)
        case "info", "note":
            Label { Text(text).foregroundStyle(.secondary) } icon: { Image(systemName: "info.circle.fill").symbolA11y("info.circle.fill").foregroundStyle(.secondary) }
                .font(.subheadline)
        default: Text(text)
        }
    }
}

struct GreetView: View {
    let node: UINode
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(node.str("title") ?? "").font(.title2.bold())
            if let t = node.str("text") { Text(t).foregroundStyle(.secondary) }
            if let tag = node.str("tag") {
                HStack(spacing: 8) {
                    Text(tag).font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .foregroundStyle(Glow.ink)
                    if let m = node.str("meta") { Text(m).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// Erholung heute: Stufe (Gut / Mittel / Niedrig) mit 3 Balken, die drei Werte aus Apple Health und ein Tipp
struct RecoveryView: View {
    let node: UINode
    static func color(_ lvl: String?) -> Color { lvl == "good" ? .green : lvl == "low" ? .red : .orange }
    static func tone(_ t: String?) -> AnyShapeStyle {
        switch t {
        case "good": return AnyShapeStyle(Color.green)
        case "warn": return AnyShapeStyle(Color.orange)
        case "bad": return AnyShapeStyle(Color.red)
        default: return AnyShapeStyle(.secondary)
        }
    }
    var body: some View {
        let c = Self.color(node.str("lvl"))
        let bars = Int(node.num("bars") ?? 0)
        let m = node.list("m")
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "heart.fill").symbolA11y("heart.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(c, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.str("level") ?? "").font(.title2.bold()).foregroundStyle(c)
                    Text(node.str("src") ?? "").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                HStack(spacing: 4) {
                    ForEach(1...3, id: \.self) { i in
                        Capsule().fill(i <= bars ? c : Color(uiColor: .tertiarySystemFill)).frame(width: 20, height: 7)
                    }
                }
                .accessibilityHidden(true)
            }
            if !m.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(m.enumerated()), id: \.offset) { _, x in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.str("label") ?? "").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Text(x.str("value") ?? "").font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            Text(x.str("note") ?? "").font(.caption2).foregroundStyle(Self.tone(x.str("tone"))).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let tip = node.str("tip") {
                Label { Text(tip).font(.subheadline) } icon: { Image(systemName: "lightbulb.fill").symbolA11y("lightbulb.fill").foregroundStyle(.yellow) }
            }
        }
        .padding(.vertical, 6)
    }
}

struct ListNode: View {
    let node: UINode
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(node.strings("items").enumerated()), id: \.offset) { i, s in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(node.bool("ordered") ? "\(i + 1)" : "•")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.tint)
                        .frame(width: 18, alignment: .leading)
                    Text(s)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Woche, Ring, Dauer, Statistiken

// Schwerpunkt eines Trainingstags aus dem Plan (welche Muskelgruppen die Übungen hauptsächlich treffen)
enum DayFocus: String {
    case full, upper, lower, back, chest, shoulders, arms, legs, yoga, activity, rest

    var title: String {
        switch self {
        case .full: return "Ganzkörper"
        case .upper: return "Oberkörper"
        case .lower: return "Unterkörper"
        case .back: return "Rücken"
        case .chest: return "Brust"
        case .shoulders: return "Schultern"
        case .arms: return "Arme"
        case .legs: return "Beine"
        case .yoga: return "Yoga"
        case .activity: return "Aktivität"
        case .rest: return "Ruhetag"
        }
    }
    var symbol: String {
        switch self {
        case .full: return "figure.strengthtraining.traditional"
        case .upper, .shoulders: return "figure.arms.open"
        case .lower, .legs: return "figure.step.training"
        case .back: return "figure.rower"
        case .chest: return "figure.strengthtraining.functional"
        case .arms: return "dumbbell.fill"
        case .yoga: return "figure.yoga"
        case .activity: return "figure.run"
        case .rest: return "zzz"
        }
    }
    var tintName: String {
        switch self {
        case .full: return "orange"
        case .upper, .shoulders: return "blue"
        case .lower, .legs: return "green"
        case .back: return "teal"
        case .chest: return "red"
        case .arms, .yoga: return "purple"
        case .activity: return "pink"
        case .rest: return "gray"
        }
    }
    var color: Color {
        switch self {
        case .full: return .orange
        case .upper, .shoulders: return .blue
        case .lower, .legs: return .green
        case .back: return .teal
        case .chest: return .red
        case .arms: return .purple
        case .yoga: return .mint
        case .activity: return .pink
        case .rest: return .gray
        }
    }

    static let groups: [(String, DayFocus)] = [("Rücken", .back), ("Brust", .chest), ("Schultern", .shoulders), ("Arme", .arms), ("Beine", .legs)]

    // Gewichte je Muskelgruppe → Schwerpunkt. Der Plan ist meist Ganzkörper mit Schwerpunkt:
    // Ober-/Unterkörper nur, wenn fast alles (≥ 90 %) dort liegt, eine Gruppe allein ab 65 %.
    static func from(_ m: [String: Double]) -> DayFocus {
        let total = m.values.reduce(0, +)
        guard total > 0 else { return .full }
        if let top = m.max(by: { $0.value < $1.value }), top.value / total >= 0.65,
           let f = groups.first(where: { $0.0 == top.key })?.1 { return f }
        let upper = ["Rücken", "Brust", "Schultern", "Arme"].reduce(0) { $0 + (m[$1] ?? 0) }
        let lower = m["Beine"] ?? 0
        if upper / total >= 0.9 { return .upper }
        if lower / total >= 0.9 { return .lower }
        return .full
    }

    // Die 1–2 stärksten Muskelgruppen eines Ganzkörpertags (je mindestens 22 % der Arbeit)
    static func emphasis(_ m: [String: Double]) -> [DayFocus] {
        let total = m.values.reduce(0, +)
        guard total > 0 else { return [] }
        let ranked = groups.compactMap { g in m[g.0].map { (g.1, $0 / total) } }.sorted { $0.1 > $1.1 }
        let strong = ranked.filter { $0.1 >= 0.22 }.prefix(2).map(\.0)
        return strong.isEmpty ? ranked.prefix(1).map(\.0) : Array(strong)
    }
}

// Lädt einmal je Planänderung die Schwerpunkte aller Trainingstage (A, B, …) aus der Web-App
@MainActor
final class PlanFocus: ObservableObject {
    nonisolated static let shared = PlanFocus()
    @Published var byKey: [String: DayFocus] = [:]
    @Published var emph: [String: [DayFocus]] = [:]
    @Published var names: [String: String] = [:]   // dayName(k) aus der Web-App: Art des Trainings, ohne A/B/C (Jonas 2026-12-14)
    private var loadedAt = Date.distantPast
    nonisolated init() {}

    /// force: nach einer Planänderung sofort neu laden (sonst bis zu 15 s alte Titel)
    func load(_ engine: GlowrepEngine, force: Bool = false) async {
        guard force || Date().timeIntervalSince(loadedAt) > 15 else { return }
        // Erst nach Erfolg merken, sonst blockiert ein Fehlversuch (Web-App noch nicht bereit) 15 s lang
        let before = loadedAt
        loadedAt = Date()
        let js = """
        (function(){try{var o={};Object.keys(DAYS).forEach(function(k){var m={};
          DAYS[k].items.filter(function(it){return it.type!=='cardio'&&it.ex!=='copen';}).forEach(function(it){
            var E=MUS[it.ex]||{};Object.keys(E).forEach(function(g){var r=FOCUS_N[g]||g;m[r]=(m[r]||0)+E[g];});});
          o[k]=m;});return JSON.stringify(o);}catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let data = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: Double]] else { loadedAt = before; return }
        byKey = o.mapValues { DayFocus.from($0) }
        emph = o.mapValues { DayFocus.emphasis($0) }
        if let t = await engine.evaluate("(function(){try{var o={};Object.keys(DAYS).forEach(function(k){o[k]=dayName(k);});return JSON.stringify(o);}catch(e){return '';}})()"),
           let d = t.data(using: .utf8), let n = (try? JSONSerialization.jsonObject(with: d)) as? [String: String] {
            names = n.filter { !$0.value.isEmpty }
        }
    }

    // „Ganzkörper · Rücken & Beine“ bzw. „Beine“
    func title(_ key: String) -> String {
        if let n = names[key] { return n }
        let f = byKey[key] ?? .full
        guard f == .full, let e = emph[key], !e.isEmpty else { return f.title }
        return "Ganzkörper · " + e.map(\.title).joined(separator: " & ")
    }

    // Bild und Farbe: bei Ganzkörper die stärkste Gruppe, damit sich die Tage unterscheiden
    func look(_ key: String) -> DayFocus {
        let f = byKey[key] ?? .full
        return f == .full ? (emph[key]?.first ?? .full) : f
    }

    // Tag aus der Wochenleiste: „A“, „A 🏃“, „Yoga“, „frei“, „aktiv“, „🏃“
    func focus(tag: String?, rest: Bool) -> (DayFocus, String?) {
        let t = (tag ?? "").trimmingCharacters(in: .whitespaces)
        let key = t.split(separator: " ").first.map(String.init) ?? ""
        if byKey[key] != nil { return (look(key), key) }
        if key == "Yoga" || key.hasPrefix("🧘") { return (.yoga, nil) }
        if !rest && !t.isEmpty && t != "frei" { return (.activity, nil) }
        return (.rest, nil)
    }
}

// Wochenleiste im Fitness-Tab als durchgehendes Tage-Band (Jonas 2026-12-08, Vorbild-Video Bevel, eigener Stil):
// frei mit Schwung wischen, losgelassen rastet das Band so ein, dass genau ein Tag unter der Markierung in der
// Mitte steht. Dieser Tag ist dann gewählt. Zu den Rändern blenden die Tage aus. Ist heute nicht in der Mitte,
// zeigt ein Pfeil an der Seite Richtung heute; antippen gleitet zurück. Tippen auf einen Tag gleitet dorthin.
// Die Tage kommen aus der Web-App (GW_DAYS): festes Band heute ± 180 Tage, die Reihenfolge ändert sich nie.
// compact: nur das Band, für die fixierte Leiste oben beim Scrollen (Jonas 2026-12-04).
// Schwung bleibt erhalten, nur das Ziel wird auf den nächsten ganzen Tag gerundet
private struct DaySnap: ScrollTargetBehavior {
    let step: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let x = (target.rect.origin.x / step).rounded() * step
        target.rect.origin.x = min(max(0, x), max(0, context.contentSize.width - context.containerSize.width))
    }
}

private struct BandDay: Identifiable, Equatable {
    let id: String
    let node: UINode
    static func == (a: BandDay, b: BandDay) -> Bool {
        a.id == b.id && a.node.str("tag") == b.node.str("tag") && a.node.bool("logged") == b.node.bool("logged")
    }
}

// Merkt, ob der Nutzer selbst wischt (iOS 18+: Scroll-Phase, iOS 17: Wisch-Geste)
struct ScrollTouch: ViewModifier {
    let on: () -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollPhaseChange { _, p in if p == .interacting { on() } }
        } else {
            content.simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in on() })
        }
    }
}

// Tage-Leiste im Fitness-Kopf: p = 0 groß wie in der Seite, p = 1 schmal. Dazwischen blendet die große Leiste aus
// (etwas kleiner, leicht verwischt) und die schmale ein, die Höhe geht stufenlos mit, damit nichts springt.
struct WeekMorph: View {
    let node: UINode
    let p: CGFloat
    @State private var fullH: CGFloat = 0
    @State private var smallH: CGFloat = 0

    var body: some View {
        let h: CGFloat? = fullH > 0 && smallH > 0 ? fullH + (smallH - fullH) * p : nil
        ZStack(alignment: .top) {
            WeekView(node: node, showHeader: false)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullH = $0 }
                .scaleEffect(1 - 0.1 * p, anchor: .top)
                .blur(radius: 3 * p)
                .opacity(1 - p)
                .allowsHitTesting(p < 0.5)
            // nur so hoch wie die Leiste: das waagrechte ScrollView nahm sonst die ganze Höhe (KI-Tester „Fitness verschwommen“)
            WeekView(node: node, compact: true)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { smallH = $0 }
                .opacity(p)
                .allowsHitTesting(p >= 0.5)
        }
        .frame(height: h, alignment: .top)
        .clipped()
    }
}

struct WeekView: View {
    let node: UINode
    var compact = false
    var showHeader = true
    var onPillsY: ((CGFloat) -> Void)? = nil
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var planFocus = PlanFocus.shared
    @ObservedObject private var sport = SportStore.shared
    @State private var band: [BandDay] = []
    @State private var center: String?
    @State private var width: CGFloat = 360
    @State private var settle: Task<Void, Never>?
    // Nur wenn DU wischst oder tippst, wählt das Band einen Tag. Sonst (Band lädt neu, zweite fixierte Leiste
    // erscheint, Breite ändert sich) rastete es teils auf einen Nachbartag und wählte ihn: die beiden Leisten
    // wählten sich dann gegenseitig um, Fitness wurde leer/verschwommen und hing (KI-Tester 2026-12-14)
    @State private var touched = false

    private let pillW: CGFloat = 46
    private let gap: CGFloat = 6
    // Festes Band: immer dieselben Tage (heute ± span), egal welcher Tag gewählt ist. Früher wurde das Band bei jeder
    // Auswahl um den neuen Tag neu aufgebaut: die Tage rutschten unter der stehenden Scroll-Position weg, das Band sprang
    // 1–2 Tage weiter und „Zu heute“ landete woanders (Jonas 2026-12-15, Video). Jetzt ändern sich nur Zeichen, nie die Reihenfolge.
    private static let span = 180

    init(node: UINode, compact: Bool = false, showHeader: Bool = true, onPillsY: ((CGFloat) -> Void)? = nil) {
        self.node = node
        self.compact = compact
        self.showHeader = showHeader
        self.onPillsY = onPillsY
    }

    private var days: [UINode] { node.list("days") }
    private var selDay: String? { days.first(where: { $0.bool("sel") })?.str("date") }
    private var todayDay: String { Self.iso(Date()) }
    // Ändert sich etwas an den Tagen (Training eingetragen, verschoben), lädt das Band neu
    // ohne den gewählten Tag: Auswählen allein lädt nichts neu
    private var signature: String { days.map { ($0.str("date") ?? "") + ($0.str("tag") ?? "") + ($0.bool("logged") ? "+" : "") }.joined(separator: ",") }

    // Ein Formatter für alle Tage (vorher pro Tag-Pille und Bild ein neuer)
    private static let isoF: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func iso(_ d: Date) -> String {
        isoF.string(from: d)
    }
    private static func shift(_ s: String, _ n: Int) -> String {
        let f = isoF
        guard let d = f.date(from: s), let x = Calendar(identifier: .gregorian).date(byAdding: .day, value: n, to: d) else { return s }
        return f.string(from: x)
    }

    var body: some View {
        VStack(spacing: compact ? 0 : 6) {
            if !compact && showHeader { header }
            strip
        }
        .padding(.vertical, compact ? 0 : 4)
        .task { await planFocus.load(engine) }
        .task(id: signature) { await load() }
        .onChange(of: selDay) { _, s in
            // anderer Tag von außen gewählt (Tippen, Heute, Training verschoben): dorthin gleiten
            guard let s, s != center else { return }
            if band.contains(where: { $0.id == s }) { withAnimation(.snappy(duration: 0.35)) { center = s } }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(node.str("title") ?? "").font(.headline)
                    .contentTransition(.numericText())
                if let s = node.str("sub") { Text(s).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
        }
        .padding(.horizontal, 6)
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: gap) {
                ForEach(band) { b in
                    pill(b)
                        .frame(width: pillW)
                        // Tage am Rand werden kleiner und blasser, die Mitte bleibt ruhig
                        .scrollTransition(.interactive, axis: .horizontal) { v, phase in
                            v.scaleEffect(1 - abs(phase.value) * 0.08).opacity(1 - abs(phase.value) * 0.35)
                        }
                }
            }
            .scrollTargetLayout()
            // Rand links und rechts je eine halbe Breite: so kann jeder Tag genau in die Mitte rücken
            .padding(.horizontal, max(0, (width - pillW) / 2))
            .padding(.top, compact ? 4 : 6)
            .padding(.bottom, compact ? 6 : 8)
        }
        // frei mit Schwung, am Ende rastet genau ein Tag in der Mitte ein
        .scrollTargetBehavior(DaySnap(step: pillW + gap))
        .scrollPosition(id: $center, anchor: .center)
        .modifier(ScrollTouch { touched = true })
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: arrowLeft ? 0.11 : 0), .init(color: .black, location: arrowLeft ? 0.2 : 0.12),
                                   .init(color: .black, location: arrowRight ? 0.8 : 0.88), .init(color: .clear, location: arrowRight ? 0.89 : 1), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        // Kein Pfeil und kein Punkt über den Tagen mehr (Jonas 2026-12-15, Bild 7: orangener Pfeil schnitt den Rahmen).
        // Gewählter Tag = Rahmen, heute = Zahl in Graphit/Nebelblau.
        .overlay(alignment: todayIsLeft ? .leading : .trailing) { todayArrow }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in
            let changed = abs(w - width) > 0.5
            width = w
            if changed { recenter() }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("fitList")).minY } action: { y in onPillsY?(y) }
        .sensoryFeedback(.selection, trigger: center) { old, new in old != nil && new != nil }
        .onChange(of: center) { _, c in
            guard let c else { return }
            // erst wenn das Band ruht, wird der Tag gewählt
            settle?.cancel()
            settle = Task {
                try? await Task.sleep(nanoseconds: 260_000_000)
                guard !Task.isCancelled, center == c else { return }
                if c != selDay && touched { engine.js("window.GW_SELECT&&GW_SELECT(\(jsString(c)))") }
                touched = false
            }
        }
    }

    // Unter dem Pfeil „Zu heute“ steht kein Tag: er lag sonst über der Zahl (KI-Tester 2026-12-24)
    private var arrowLeft: Bool { (center ?? todayDay) != todayDay && todayIsLeft }
    private var arrowRight: Bool { (center ?? todayDay) != todayDay && !todayIsLeft }
    private var todayIsLeft: Bool { (center ?? todayDay) > todayDay }

    @ViewBuilder private var todayArrow: some View {
        if let c = center, c != todayDay {
            Button { goToday() } label: {
                Image(systemName: todayIsLeft ? "arrow.left" : "arrow.right").symbolA11y(todayIsLeft ? "arrow.left" : "arrow.right").font(.footnote.weight(.bold)).frame(width: 18, height: 18)
            }
            .glowStyle(prominent: false).buttonBorderShape(.circle).controlSize(.small)
            .padding(.top, compact ? 4 : 8)
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
            .accessibilityLabel("Zu heute")
        }
    }

    private func goToday() {
        touched = true
        let t = todayDay
        if band.contains(where: { $0.id == t }) { withAnimation(.snappy(duration: 0.45)) { center = t } }
        else { Task { await load(); withAnimation(.snappy(duration: 0.45)) { center = t } } }
    }

    private func load() async {
        // kein Sperren mehr: Tage und Reihenfolge sind immer gleich, die neueste Antwort gewinnt
        let from = Self.shift(todayDay, -Self.span)
        guard let a = await engine.json("window.GW_DAYS?GW_DAYS(\(jsString(from)),\(Self.span * 2 + 1)):null") as? [[String: Any]] else { return }
        let list = a.compactMap { o -> BandDay? in
            guard let d = o["date"] as? String else { return nil }
            return BandDay(id: d, node: UINode(o))
        }
        guard !list.isEmpty else { return }
        let keep = center
        band = list
        if let k = keep, list.contains(where: { $0.id == k }) { center = k }
        else { center = selDay ?? todayDay }
        recenter()
    }

    // Beim ersten Öffnen stand das Band am Ende des Plans statt bei heute: die Position wurde gesetzt,
    // bevor die Breite gemessen und der Rand berechnet war (KI-Tester 2026-12-23). Nach dem Layout neu setzen.
    private func recenter() {
        guard let c = center else { return }
        DispatchQueue.main.async {
            center = nil
            DispatchQueue.main.async { if center == nil { center = c } }
        }
    }

    private func select(_ id: String) {
        touched = true
        withAnimation(.snappy(duration: 0.35)) { center = id }
    }

    private func pill(_ b: BandDay) -> some View {
        let d = b.node
        let f = planFocus.focus(tag: d.str("tag"), rest: d.bool("rest")).0
        let sel = b.id == center, today = b.id == todayDay
        // Ruhetag mit aufgezeichnetem Sport zählt als erledigt, ein Spaziergang nicht
        let sported = sport.recent.contains { $0.day == b.id && $0.sport != "spazieren" && $0.minutes >= 10 }
        return Button { select(b.id) } label: {
            VStack(spacing: 5) {
                // feste Pillenbreite: bei größter Schrift brach „26“ in „2“ und „6“ um (KI-Tester 2026-12-23)
                Text(String((d.str("wd") ?? "").prefix(2)))
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(d.str("d") ?? "")
                    .font(.headline.monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .fontWeight(today ? .heavy : nil)
                    .foregroundStyle(today ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(.primary))
                // Ohne Farben (Jonas 2026-12-14, Entwurf Fitness): Punkt = Training, Ring = andere Sportart,
                // Haken = erledigt, Ruhetag ohne Zeichen. Die Bedeutung steht zusätzlich in der Bedienungshilfe.
                ZStack {
                    if (d.bool("logged") && f != .rest) || (f == .rest && sported) {
                        Circle().fill(Glow.ink).frame(width: 15, height: 15)
                        Image(systemName: "checkmark").symbolA11y("checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Glow.onInk)
                    } else if f == .yoga || f == .activity {
                        Circle().strokeBorder(Glow.ink, lineWidth: 1.5).frame(width: 8, height: 8)
                    } else if f != .rest {
                        Circle().fill(Glow.ink).frame(width: 7, height: 7)
                    }
                }
                .frame(width: 16, height: 16)
            }
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background {
                // Die Auswahl gleitet von Tag zu Tag
                if !sel {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground).opacity(0.55))
                } else {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                        .shadow(color: .black.opacity(0.10), radius: 6, x: 0, y: 3)
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Glow.ink, lineWidth: 1.5))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(today ? "Heute, " : "")\(d.str("wd") ?? "") \(d.str("d") ?? ""), \(f == .rest && sported ? "Sport" : f.title)\(d.bool("logged") || (f == .rest && sported) ? ", erledigt" : "")")
    }
}

// Tageskopf Fitness (Jonas 2026-12-14): Trainingsart groß, eine Zeile darunter, Satz-Faden (ein Strich pro Satz)
struct DayHero: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var showAlt = false
    var body: some View {
        Group {
            if let a = node.str("act") {
                Button { engine.tap(a) } label: { content }
                    .buttonStyle(.plain)
                    .accessibilityHint("Training öffnen")
            } else {
                content
            }
        }
        .sheet(isPresented: $showAlt) { TodayAltSheet().presentationDetents([.large]) }
    }

    private var content: some View {
        let groups = node.list("thread").map { (Int($0.num("d") ?? 0), Int($0.num("n") ?? 1)) }
        let total = groups.reduce(0) { $0 + max(1, $1.1) }
        let w: CGFloat = total > 30 ? 3 : total > 20 ? 4 : 5   // viele Sätze: schmalere Striche, alles bleibt in einer Zeile
        return VStack(alignment: .leading, spacing: 6) {
            if let e = node.str("eyebrow"), !e.isEmpty {
                Text(e).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, -4)
            }
            Text(node.str("title") ?? "")
                .scaledFont(size: 38, weight: .bold)
                .foregroundStyle(.primary)
                .lineLimit(2).minimumScaleFactor(0.7)
            if let m = node.str("meta"), !m.isEmpty { Text(m).font(.body).foregroundStyle(.secondary) }
            if let s = node.str("sub"), !s.isEmpty { Text(s).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
            // Ruhetag: Aktionen als ruhige Textzeilen statt großer Knöpfe
            let acts = node.list("acts").filter { !($0.str("act") ?? "").isEmpty }
            if !acts.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(acts.enumerated()), id: \.offset) { _, a in
                        Button {
                            if a.str("sheet") == "todayAlt" { showAlt = true } else { engine.tap(a.str("act")) }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if let sf = a.str("sf") { Image(systemName: sf).font(.subheadline.weight(.semibold)).accessibilityHidden(true) }
                                Text(a.str("label") ?? "").font(.body.weight(.semibold))
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(Glow.ink)
                            .tapArea()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 10)
            }
            if !groups.isEmpty {
                HStack(spacing: w * 1.8) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                        HStack(spacing: w * 0.8) {
                            ForEach(0..<max(1, g.1), id: \.self) { k in
                                Capsule().fill(k < g.0 ? Glow.ink : Color.secondary.opacity(0.3)).frame(width: w, height: 20)
                            }
                        }
                    }
                }
                .padding(.top, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(groups.reduce(0) { $0 + min($1.0, $1.1) }) von \(groups.reduce(0) { $0 + $1.1 }) Sätzen erledigt")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct RingView: View {
    let node: UINode
    var size: CGFloat = 56
    var line: CGFloat = 7
    var body: some View {
        let pct = node.num("pct") ?? 0
        ZStack {
            Circle().stroke(Color.orange.opacity(0.2), lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, pct))
                .stroke(Color.orange, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if size > 40 { Text("\(Int((pct * 100).rounded())) %").font(.caption.weight(.bold)) }
        }
        .frame(width: size, height: size)
        .padding(line / 2)
    }
}

// Fitness-Tab während des Trainings: eine Karte statt Dauer-Kachel + Übersicht (Jonas 2026-12-08).
// Laufende Zeit, was jetzt dran ist, Restzeit. Antippen öffnet den Trainings-Dialog.
struct LiveCard: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared
    @State private var ask = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let start = Date(timeIntervalSince1970: (node.num("start") ?? 0) / 1000)
        VStack(alignment: .leading, spacing: 12) {
            Button { engine.tap(node.str("open")) } label: {
                HStack(alignment: .center, spacing: 12) {
                    Circle().fill(Color.green).frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.green.opacity(0.35), lineWidth: pulse ? 7 : 0))
                        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true } } }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Training läuft").font(.headline)
                        Text(node.str("sub") ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Text(start, style: .timer).font(.title2.weight(.bold)).monospacedDigit().foregroundStyle(theme.day)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 10) {
                Button { engine.tap(node.str("open")) } label: {
                    Label("Training öffnen", systemImage: "rectangle.portrait.and.arrow.forward").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: true)
                Button { ask = true } label: {
                    Image(systemName: "stop.fill").symbolA11y("stop.fill").font(.subheadline.weight(.bold)).foregroundStyle(.red).frame(width: 30)
                }
                .glowStyle(prominent: false)
                .accessibilityLabel("Training beenden")
            }
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
        }
        .padding(.vertical, 4)
        .confirmationDialog("Training beenden?", isPresented: $ask, titleVisibility: .visible) {
            Button("Training beenden", role: .destructive) { engine.tap(node.str("end")) }
            Button("Weiter trainieren", role: .cancel) { }
        } message: {
            Text("Hast du schon Sätze gemacht, werden sie gespeichert.")
        }
    }
}

struct DurView: View {
    let node: UINode
    var body: some View {
        let parts = node.list("parts")
        let total = max(1, parts.reduce(0) { $0 + ($1.num("frac") ?? 0) })
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(node.str("label") ?? "").foregroundStyle(.secondary)
                Text(node.str("big") ?? "").font(.title3.bold())
                Spacer()
                if let of = node.str("of") { Text(of).font(.footnote).foregroundStyle(.secondary) }
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                        Capsule().fill(Color(css: p.str("color")) ?? .gray)
                            .frame(width: max(2, (geo.size.width - CGFloat(parts.count) * 2) * CGFloat((p.num("frac") ?? 0) / total)))
                    }
                }
            }
            .frame(height: 8)
            HStack(spacing: 12) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    HStack(spacing: 4) {
                        Circle().fill(Color(css: p.str("color")) ?? .gray).frame(width: 7, height: 7)
                        Text(p.str("label") ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct StatsView: View {
    let node: UINode
    static let tints: [Color] = [.orange, .blue, .green, .purple, .pink]
    var body: some View {
        let all = Array(node.list("items").enumerated())
        VStack(spacing: 12) {
            LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
                ForEach(all.filter { !$0.element.bool("wide") }, id: \.offset) { e in
                    StatTile(item: e.element, tint: Self.tints[e.offset % Self.tints.count])
                }
            }
            ForEach(all.filter { $0.element.bool("wide") }, id: \.offset) { e in
                StatTile(item: e.element, tint: Self.tints[e.offset % Self.tints.count])
            }
        }
    }
}

struct StatTile: View {
    let item: UINode
    let tint: Color
    var body: some View {
        let parts = (item.str("big") ?? "").split(separator: "/", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        VStack(alignment: .leading, spacing: 4) {
            Text(item.str("label") ?? "")
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(parts.first ?? "").font(.title.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                if parts.count > 1 { Text("/ " + parts[1]).font(.headline).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// Trends: Balkendiagramm mit Durchschnittslinie und Umschalter (Zeit, Volumen, Sätze, Kalorien)
struct TrendCard: View {
    let node: UINode
    var body: some View {
        let vals = ((node.raw["vals"] as? [Any]) ?? []).map { ($0 as? NSNumber)?.doubleValue ?? 0 }
        let labels = ((node.raw["labels"] as? [Any]) ?? []).map { ($0 as? String) ?? "" }
        let axis = ((node.raw["axis"] as? [Any]) ?? []).map { ($0 as? String) ?? "" }
        let avg = node.num("avg") ?? 0
        let top = max(node.num("max") ?? 0, vals.max() ?? 0, 1)
        let ticks = (0...4).map { top * Double($0) / 4 }
        let shown: [String] = labels.indices.filter { !labels[$0].isEmpty }.map { String($0) }
        VStack(alignment: .leading, spacing: 4) {
            Text(node.str("label") ?? "").font(.subheadline).foregroundStyle(.secondary)
            Text(node.str("big") ?? "").font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
            Text(node.str("range") ?? "").font(.subheadline).foregroundStyle(.secondary)
            Chart {
                // Kategorie-Achse: mit Zahlen auf x wird .ratio 0 px breit, das Diagramm blieb leer
                ForEach(Array(vals.enumerated()), id: \.offset) { e in
                    BarMark(x: .value("Zeitraum", String(e.offset)), y: .value("Wert", e.element), width: .ratio(0.62))
                        .foregroundStyle(Glow.ink.gradient)
                        .cornerRadius(4)
                }
                if avg > 0 {
                    RuleMark(y: .value("Durchschnitt", avg))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(Color.secondary)
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Ø").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                }
            }
            .chartYScale(domain: 0...top)
            .chartXScale(domain: (0..<max(vals.count, 1)).map { String($0) })
            // Leerer Zeitraum: Hinweis statt eines leeren Diagramms
            .opacity(vals.contains { $0 > 0 } ? 1 : 0.25)
            .overlay {
                if !vals.contains(where: { $0 > 0 }) {
                    Text("Noch keine Werte in diesem Zeitraum").font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }
            .chartXAxis {
                AxisMarks(values: shown) { v in
                    AxisValueLabel {
                        if let s = v.as(String.self), let i = Int(s), labels.indices.contains(i) { Text(labels[i]) }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: ticks) { v in
                    AxisGridLine()
                    AxisValueLabel {
                        if let d = v.as(Double.self), let k = ticks.firstIndex(where: { abs($0 - d) < 0.0001 }), axis.indices.contains(k) { Text(axis[k]) }
                    }
                }
            }
            .frame(height: 180)
            .padding(.top, 8)
            if let note = node.str("note"), !note.isEmpty {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if !node.list("metrics").isEmpty {
                SegView(node: UINode(["t": "seg", "items": node.raw["metrics"] ?? [Any]()]))
                    .padding(.top, 8)
            }
        }
        .padding(.vertical, 6)
    }
}

// Trends: Netzdiagramm der Muskelgruppen
struct RadarView: View {
    let node: UINode
    static func point(_ i: Int, _ n: Int, _ f: Double, _ c: CGPoint, _ r: Double) -> CGPoint {
        let a = -Double.pi / 2 + (Double(i) + 0.5) * 2 * Double.pi / Double(max(n, 1))
        return CGPoint(x: c.x + cos(a) * r * f, y: c.y + sin(a) * r * f)
    }
    static func spokes(_ n: Int, _ c: CGPoint, _ r: Double) -> Path {
        var p = Path()
        for i in 0..<n { p.move(to: c); p.addLine(to: point(i, n, 1, c, r)) }
        return p
    }
    static func shape(_ fr: [Double], _ c: CGPoint, _ r: Double) -> Path {
        var p = Path()
        for (i, f) in fr.enumerated() {
            let q = point(i, fr.count, max(0.03, f), c, r)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }
    var body: some View {
        let axes = node.list("axes")
        let fr = axes.map { $0.num("frac") ?? 0 }
        VStack(spacing: 10) {
            SegView(node: UINode(["t": "seg", "items": node.raw["metrics"] ?? [Any]()]))
            GeometryReader { geo in
                let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let r = Double(min(geo.size.width, geo.size.height)) * 0.30
                ZStack {
                    ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { f in
                        Circle().stroke(Color(uiColor: .separator), lineWidth: 0.8)
                            .frame(width: r * 2 * f, height: r * 2 * f)
                            .position(c)
                    }
                    Self.spokes(axes.count, c, r).stroke(Color(uiColor: .separator), lineWidth: 0.8)
                    Self.shape(fr, c, r).fill(Glow.ink.opacity(0.18))
                    Self.shape(fr, c, r).stroke(Glow.ink, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                    ForEach(Array(axes.enumerated()), id: \.offset) { e in
                        VStack(spacing: 1) {
                            Text(e.element.str("label") ?? "").font(.footnote.weight(.semibold))
                            Text(e.element.str("value") ?? "").font(.footnote.weight(.bold)).monospacedDigit()
                                .foregroundStyle(Glow.ink)
                        }
                        .fixedSize()
                        .position(Self.point(e.offset, axes.count, 1.42, c, r))
                    }
                }
            }
            .frame(height: 290)
        }
        .padding(.vertical, 6)
    }
}

struct BarsView: View {
    let node: UINode
    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, b in
                VStack(spacing: 4) {
                    HStack {
                        Text(b.str("label") ?? "").font(.subheadline)
                        if let s = b.str("sub") { Text(s).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text(b.str("value") ?? "").font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(uiColor: .tertiarySystemFill))
                            if let band = b.raw["band"] as? [NSNumber], band.count == 2 {
                                Rectangle().fill(Color.gray.opacity(0.3))
                                    .frame(width: w * CGFloat(band[1].doubleValue))
                                    .offset(x: w * CGFloat(band[0].doubleValue))
                            }
                            Capsule().fill(Color(css: b.str("color")) ?? .orange)
                                .frame(width: max(4, w * CGFloat(min(1, b.num("frac") ?? 0))))
                        }
                    }
                    .frame(height: 8)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct TilesView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
            ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, t in
                Button { engine.tap(t.str("act")) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(css: t.str("color")) ?? .blue)
                            if let img = t.node("img") { ImageNode(node: img, maxSide: 20) }
                        }
                        .frame(width: 30, height: 30)
                        Text(t.str("title") ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(t.str("big") ?? "").font(.title.bold()).foregroundStyle(.primary)
                            if let u = t.str("unit") { Text(u).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                        }
                        if let s = t.str("sub") { Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(t.str("act") == nil)
            }
        }
    }
}

// MARK: - Auswahl, Felder

struct SegView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var picked: Int? = nil   // sofort zeigen, was getippt wurde, bis die Web-App bestätigt

    var body: some View {
        let items = node.list("items")
        let simple = items.count <= 5 && items.allSatisfy { $0.str("sub") == nil && ($0.str("label") ?? "").count <= 14 }
        let current = items.firstIndex(where: { $0.bool("on") }) ?? -1
        if simple {
            Picker("", selection: Binding(get: { picked ?? current },
                                          set: { i in
                                              guard items.indices.contains(i), i != current else { return }
                                              picked = i
                                              engine.tap(items[i].str("act"))
                                          })) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, s in Text(s.str("label") ?? "").tag(i) }
            }
            .pickerStyle(.segmented)
            .onChange(of: current) { _, _ in picked = nil }
            .task(id: picked) {
                // falls die Web-App nicht umschaltet: nach kurzer Zeit wieder den echten Stand zeigen
                guard picked != nil else { return }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                picked = nil
            }
        } else {
            ChipsView(node: node)
        }
    }
}

// Reha-Stufe („Im Alltag“, „Beim Sport“, „Vorbeugen“) als drei Kacheln mit Symbol, darunter die Erklärung zur Auswahl
struct PainLevelCard: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var picked: Int? = nil

    private static func symbol(_ label: String) -> String {
        switch label {
        case let l where l.contains("Alltag"): return "figure.walk"
        case let l where l.contains("Sport"): return "figure.strengthtraining.traditional"
        default: return "checkmark.shield.fill"
        }
    }

    var body: some View {
        let items = node.list("items")
        let current = items.firstIndex(where: { $0.bool("on") }) ?? -1
        let sel = picked ?? current
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                    let on = i == sel
                    Button {
                        guard i != current else { return }
                        withAnimation(.snappy) { picked = i }
                        engine.tap(it.str("act"))
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: Self.symbol(it.str("label") ?? "")).symbolA11y(Self.symbol(it.str("label") ?? ""))
                                .font(.system(size: 20, weight: .semibold))
                                .frame(height: 24)
                            Text(it.str("label") ?? "")
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundStyle(on ? Glow.onInk : Color.primary)
                        .background(on ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if let hint = node.str("hint"), !hint.isEmpty, picked == nil {
                Text(hint)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .onChange(of: current) { _, _ in picked = nil }
        .task(id: picked) {
            guard picked != nil else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            picked = nil
        }
    }
}

struct ChipsView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, c in
                if node.bool("info") || c.str("act") == nil {
                    Text(c.str("label") ?? "")
                        .font(.subheadline.weight(c.bool("on") ? .semibold : .regular))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                } else {
                    Button { engine.tap(c.str("act")) } label: {
                        Text([c.str("label"), c.str("sub")].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline.weight(.medium))
                    }
                    .glowStyle(prominent: c.bool("on"))
                    .controlSize(.regular)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct SelectView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        let options = node.list("options")
        Picker(node.str("label") ?? "Auswahl", selection: Binding(get: { node.str("value") ?? "" }, set: { engine.set(node.str("act"), $0) })) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, o in Text(o.str("label") ?? "").tag(o.str("v") ?? "") }
        }
        .pickerStyle(.menu)
    }
}

struct FieldView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let kb = node.str("kb") ?? "text"
        let ph = node.str("ph") ?? node.str("label") ?? ""
        VStack(alignment: .leading, spacing: 4) {
            if let label = node.str("label"), node.str("ph") != nil { Text(label).font(.footnote).foregroundStyle(.secondary) }
            if kb == "time" || kb == "date" {
                DatePicker(node.str("label") ?? "", selection: Binding(get: { Self.date(text, kb) }, set: { d in
                    text = Self.string(d, kb); engine.set(node.str("act"), text)
                }), displayedComponents: kb == "time" ? .hourAndMinute : .date)
            } else if kb == "password" {
                SecureField(ph, text: $text).textContentType(.password).focused($focused)
            } else if node.bool("multi") {
                TextField(ph, text: $text, axis: .vertical).lineLimit(1...6).focused($focused)
            } else {
                HStack(spacing: 6) {
                    TextField(ph, text: $text)
                        .keyboardType(kb == "email" ? .emailAddress : kb == "decimal" ? .decimalPad : kb == "number" ? .numberPad : .default)
                        .textContentType(kb == "email" ? .emailAddress : nil)
                        .textInputAutocapitalization(kb == "text" ? .sentences : .never)
                        .autocorrectionDisabled(kb != "text")
                        .focused($focused)
                    // Einheit hinter dem Feld (z. B. „kg“ beim Gewicht)
                    if let u = node.str("unit"), !u.isEmpty { Text(u).foregroundStyle(.secondary).accessibilityHidden(true) }
                }
            }
        }
        .onAppear { text = node.str("value") ?? "" }
        // Neues Eingabefeld an derselben Stelle (z. B. Einführung: Gewicht -> Name): Text übernehmen,
        // sonst stand das Gewicht „68“ im Namensfeld (KI-Tester lena, 13.12.2026)
        .onChange(of: node.str("act") ?? "") { _, _ in text = node.str("value") ?? "" }
        .onChange(of: node.str("value") ?? "") { _, v in if !focused && v != text { text = v } }
        .onChange(of: text) { _, v in if v != (node.str("value") ?? "") { engine.set(node.str("act"), v) } }
        .onChange(of: focused) { _, f in if !f { engine.blur(node.str("act")) } }
        .onSubmit { engine.blur(node.str("act")) }
    }

    // Fester Kalender und POSIX-Locale: sonst entstehen bei japanischem/buddhistischem Kalender oder
    // 12-Stunden-Anzeige falsche Werte (z. B. Jahr 2569)
    private static func posix(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }
    private static let timeF = posix("HH:mm")
    private static let dayF = posix("yyyy-MM-dd")

    static func date(_ s: String, _ kind: String) -> Date {
        (kind == "time" ? timeF : dayF).date(from: s) ?? Date()
    }
    static func string(_ d: Date, _ kind: String) -> String {
        (kind == "time" ? timeF : dayF).string(from: d)
    }
}

struct StepperRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        HStack {
            Text(node.str("value") ?? "").font(.title3.weight(.semibold)).monospacedDigit()
            Spacer()
            HStack(spacing: 8) {
                Button { engine.tap(node.str("dec")) } label: { Image(systemName: "minus").symbolA11y("minus").font(.subheadline.weight(.bold)).frame(width: 28, height: 28) }
                    .glowStyle(prominent: false).buttonBorderShape(.circle)
                    .accessibilityLabel("Weniger")
                Button { engine.tap(node.str("inc")) } label: { Image(systemName: "plus").symbolA11y("plus").font(.subheadline.weight(.bold)).frame(width: 28, height: 28) }
                    .glowStyle(prominent: false).buttonBorderShape(.circle)
                    .accessibilityLabel("Mehr")
            }
        }
    }
}

// MARK: - Sätze (Gewicht × Wiederholungen)

struct SetsHead: View {
    let node: UINode
    var body: some View {
        HStack(spacing: 10) {
            Text("Satz").frame(width: 36, alignment: .leading)
            ForEach(Array(node.strings("head").enumerated()), id: \.offset) { _, h in
                Text(h).frame(maxWidth: .infinity)
            }
            Color.clear.frame(width: 34)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
    }
}

struct SetRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        let done = node.bool("done")
        HStack(spacing: 10) {
            Button { engine.tap(node.str("wact")) } label: {
                Text(node.str("i") ?? "").font(.headline).monospacedDigit().frame(width: 36, height: 36, alignment: .leading)
                    .foregroundStyle(node.bool("warm") ? AnyShapeStyle(.orange) : done ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(node.str("wact") == nil)
            .accessibilityHint("Tippen, um den Satz als Aufwärmsatz zu markieren")
            ForEach(Array(node.list("fields").enumerated()), id: \.offset) { _, f in
                SetField(node: f)
            }
            Button { engine.tap(node.str("ok")) } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "checkmark.circle").symbolA11y(done ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.title2)
                    .foregroundStyle(done ? Color.green : Color(uiColor: .tertiaryLabel))
                    .tapArea()
            }
            .buttonStyle(.plain)
            .frame(width: 34)
            .accessibilityLabel(done ? "Satz erledigt" : "Satz abhaken")
            .accessibilityAddTraits(done ? .isSelected : [])
        }
        .swipeActions(edge: .trailing) {
            if let del = node.str("del") {
                Button(role: .destructive) { engine.tap(del) } label: { Label("Satz löschen", systemImage: "trash") }
            }
        }
    }
}

struct SetField: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        TextField(node.str("ph") ?? "", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .padding(.vertical, 8)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .focused($focused)
            .frame(maxWidth: .infinity)
            .onAppear { text = node.str("v") ?? "" }
            .onChange(of: node.str("v") ?? "") { _, v in if !focused && v != text { text = v } }
            .onChange(of: text) { _, v in if v != (node.str("v") ?? "") { engine.set(node.str("act"), v) } }
            .onChange(of: focused) { _, f in if !f { engine.blur(node.str("act")) } }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if focused {
                        Spacer()
                        Button("Fertig") { focused = false }.fontWeight(.semibold)
                    }
                }
            }
    }
}

// MARK: - Bilder (Vorschauen, Diagramme, Muskelkarten aus der Web-App)

struct ImageNode: View {
    let node: UINode
    var maxSide: CGFloat? = nil
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        let w = CGFloat(node.num("w") ?? 40), h = CGFloat(node.num("h") ?? 40)
        if let key = node.str("key"), let image = engine.images[key] {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fit).accessibilityHidden(true)
                .frame(maxWidth: maxSide ?? w, maxHeight: maxSide ?? h)
                .frame(maxWidth: maxSide == nil ? .infinity : nil)
        } else {
            Color.clear.frame(width: min(maxSide ?? w, w), height: min(maxSide ?? h, h))
        }
    }
}

struct DotsView: View {
    let total: Int
    let done: Int
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(0, min(total, 10)), id: \.self) { i in
                Circle().fill(i < done ? Color.green : Color(uiColor: .tertiarySystemFill)).frame(width: 7, height: 7)
            }
        }
    }
}

// MARK: - Pause-Timer, Meldungen, Erfolge

struct TimerBar: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var held = false
    @ObservedObject private var theme = GlowTheme.shared
    var body: some View {
        // Die Web-App schickt nur Start, +15 s und Ende (timer.end in ms); runtergezählt wird hier.
        // Ohne "end" (ältere Web-App) bleibt es bei time/pct aus dem letzten Bildschirm.
        let end = (node.num("end") ?? 0) > 0 ? Date(timeIntervalSince1970: node.num("end")! / 1000) : nil
        let total = max(1, node.num("total") ?? 1)
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left = end.map { Int(ceil($0.timeIntervalSince(ctx.date))) }
            let pct = left.map { 1 - Double(max(0, $0)) / total } ?? (node.num("pct") ?? 0)
            let c: Color = (left ?? 1) < 0 ? .red : theme.day
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(c.opacity(0.2), lineWidth: 4)
                    Circle().trim(from: 0, to: max(0.001, min(1, pct)))
                        .stroke(c, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.25), value: pct)
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(left.map(restText) ?? (node.str("time") ?? ""))
                        .font(.title3.weight(.bold)).monospacedDigit().foregroundStyle((left ?? 1) < 0 ? Color.red : Color.primary)
                        .contentTransition(.numericText(countsDown: true))
                    if let l = node.str("label") { Text(l).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Button("+15 s") {
                    if held { held = false; return }
                    engine.tap(node.str("plus"))
                }
                .glowStyle(prominent: false, floating: true).controlSize(.small)
                // lange drücken: diese Pausenlänge für die Übung merken (Jonas 2026-12-08)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                    held = true
                    Task { @MainActor in try? await Task.sleep(nanoseconds: 900_000_000); held = false }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    engine.js("GW.restSave()")
                })
                .accessibilityAction(named: "Pause für diese Übung merken") { engine.js("GW.restSave()") }
                Button("Weiter") { engine.tap(node.str("skip")) }.glowStyle(prominent: true, floating: true).controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassCard(cornerRadius: 22)
            // Pause vorbei: kräftiger Tipp am Handgelenk bzw. in der Hand
            .sensoryFeedback(trigger: (left ?? 1) <= 0) { _, over in over ? .impact(weight: .heavy, intensity: 1) : nil }
        }
    }
}

struct ToastView: View {
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        if let t = engine.toast {
            HStack(spacing: 12) {
                Text(t.text).font(.subheadline.weight(.medium)).lineLimit(2)
                if let a = t.action {
                    Button(a) { engine.toastAction() }.font(.subheadline.weight(.semibold))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassCard(cornerRadius: 24)
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(t.id)
        }
    }
}

struct CeleView: View {
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        if let c = engine.cele {
            VStack(spacing: 6) {
                Image(systemName: "trophy.fill").symbolA11y("trophy.fill").font(.system(size: 40)).foregroundStyle(Glow.ink)
                Text(c.title).font(.headline)
                Text(c.value).font(.largeTitle.bold())
                if !c.text.isEmpty { Text(c.text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }
            .padding(28)
            .glassCard(cornerRadius: 30)
            .padding(40)
            .transition(.scale.combined(with: .opacity))
            .onTapGesture { engine.cele = nil }
            .accessibilityAddTraits(.isButton)
        }
    }
}

extension View {
    // Schwebende Karte: ab iOS 26 Liquid Glass, davor Material
    @ViewBuilder func glassCard(cornerRadius: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
        #else
        self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        #endif
    }
}

// MARK: - Farben aus CSS ("rgb(255, 149, 0)")

extension Color {
    init?(css: String?) {
        guard let css = css, let open = css.firstIndex(of: "("), let close = css.lastIndex(of: ")") else { return nil }
        let parts = css[css.index(after: open)..<close].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count >= 3 else { return nil }
        self = Color(.sRGB, red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, opacity: parts.count > 3 ? parts[3] : 1)
    }
}

// MARK: - Neue Bausteine (Überarbeitung nach Apples Fitness-, Health- und Einstellungen-App)

// Zeilenumbruch für Marken und Chips (statt abgeschnitten)
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += lineH + spacing; lineH = 0 }
            x += s.width + spacing
            lineH = max(lineH, s.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += lineH + spacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineH = max(lineH, s.height)
        }
    }
}

// Nummerierter Schritt („So geht’s“)
struct StepRow: View {
    let node: UINode
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(Int(node.num("n") ?? 1))")
                .font(.subheadline.weight(.bold))
                .frame(width: 26, height: 26)
                .foregroundStyle(Glow.onInk)
                .background(Circle().fill(Glow.ink))
            Text(node.str("text") ?? "").padding(.top, 3)
        }
        .padding(.vertical, 2)
    }
}

// Haupt- und Hilfsmuskeln als farbige Marken
struct MusclesView: View {
    let node: UINode
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, group in
                let primary: Bool = group.str("kind") == "p"
                let label: String = group.str("label") ?? ""
                let names: [String] = group.strings("names")
                ForEach(Array(names.enumerated()), id: \.offset) { _, name in
                    MuscleChip(name: name, label: label, primary: primary)
                }
            }
        }
    }
}

// Eine Muskel-Marke (eigene View, damit der Compiler den Ausdruck schnell prüft)
struct MuscleChip: View {
    let name: String
    let label: String
    let primary: Bool
    var body: some View {
        let fg: Color = primary ? Color(red: 0.9, green: 0.35, blue: 0.05) : Color.orange
        let bg: Color = Color.orange.opacity(primary ? 0.18 : 0.09)
        let weight: Font.Weight = primary ? .semibold : .regular
        HStack(spacing: 5) {
            if primary { Circle().fill(Color.orange).frame(width: 7, height: 7) }
            Text(name)
        }
        .font(.subheadline.weight(weight))
        .foregroundStyle(fg)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(bg, in: Capsule())
        .accessibilityLabel(label + ": " + name)
    }
}

// Sportarten als Kacheln
struct SportGrid: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        LazyVGrid(columns: Glow.columns(4, spacing: 10), spacing: 12) {
            ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, it in
                let on = it.bool("on")
                Button { engine.tap(it.str("act")) } label: {
                    VStack(spacing: 5) {
                        SportIcon(name: it.str("label") ?? "", emoji: it.str("icon") ?? "•", size: 28)
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Glow.ink, lineWidth: on ? 2.5 : 0))
                        Text(it.str("label") ?? "").font(.caption.weight(on ? .semibold : .regular))
                            .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// Bild einer Sportart: meist das Emoji, Tennis und Padel bekommen eigene Schläger
// (beide hatten vorher denselben Tennisball 🎾)
struct SportIcon: View {
    let name: String
    let emoji: String
    var size: CGFloat = 28

    var body: some View {
        switch name.lowercased() {
        case "tennis":
            Image(systemName: "tennis.racket").symbolA11y("tennis.racket")
                .font(.system(size: size * 0.9, weight: .semibold))
                .foregroundStyle(Color(red: 0.55, green: 0.75, blue: 0.1))
                .frame(width: size * 1.1, height: size * 1.1)
        case "padel":
            PadelRacket()
                .frame(width: size * 0.72, height: size * 1.1)
                .rotationEffect(.degrees(-35))
                .frame(width: size * 1.1, height: size * 1.1)
        default:
            Text(emoji).font(.system(size: size))
        }
    }
}

// Padelschläger: kompakter, voller Kopf mit Löchern und kurzem Griff
struct PadelRacket: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let head = CGRect(x: 0, y: 0, width: w, height: h * 0.68)
            ZStack(alignment: .top) {
                // Griff
                RoundedRectangle(cornerRadius: w * 0.08)
                    .fill(Color(red: 0.2, green: 0.2, blue: 0.22))
                    .frame(width: w * 0.2, height: h * 0.4)
                    .offset(y: h * 0.6)
                // Herz zwischen Kopf und Griff
                Path { p in
                    p.move(to: CGPoint(x: w * 0.28, y: h * 0.6))
                    p.addLine(to: CGPoint(x: w * 0.72, y: h * 0.6))
                    p.addLine(to: CGPoint(x: w * 0.58, y: h * 0.74))
                    p.addLine(to: CGPoint(x: w * 0.42, y: h * 0.74))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.95, green: 0.42, blue: 0.1))
                // Kopf mit Rand und Löchern
                Ellipse()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.55, blue: 0.15), Color(red: 0.92, green: 0.3, blue: 0.08)], startPoint: .top, endPoint: .bottom))
                    .overlay(Ellipse().strokeBorder(Color(red: 0.2, green: 0.2, blue: 0.22), lineWidth: max(1.5, w * 0.08)))
                    .overlay {
                        let r = max(1, w * 0.05)
                        ForEach(0..<9, id: \.self) { i in
                            Circle().fill(Color.black.opacity(0.35))
                                .frame(width: r * 2, height: r * 2)
                                .offset(x: CGFloat(i % 3 - 1) * w * 0.2, y: CGFloat(i / 3 - 1) * head.height * 0.2)
                        }
                    }
                    .frame(width: head.width, height: head.height)
            }
        }
    }
}

// ‹ Zeitraum ›
struct PagerView: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        HStack {
            Button { engine.tap(node.str("prev")) } label: { Image(systemName: "chevron.left").symbolA11y("chevron.left").frame(width: 28, height: 28) }
                .glowStyle(prominent: false).buttonBorderShape(.circle).disabled(node.str("prev") == nil)
                .accessibilityLabel("Zurück")
            Spacer()
            VStack(spacing: 1) {
                Text(node.str("title") ?? "").font(.headline)
                if let s = node.str("sub") { Text(s).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button { engine.tap(node.str("next")) } label: { Image(systemName: "chevron.right").symbolA11y("chevron.right").frame(width: 28, height: 28) }
                .glowStyle(prominent: false).buttonBorderShape(.circle).disabled(node.str("next") == nil)
                .accessibilityLabel("Weiter")
        }
    }
}

// Auswahl als Menü-Zeile („Gewichtsschritt   2,5 kg ⌃⌄“)
struct MenuRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        let items = node.list("items")
        let unit = node.str("unit") ?? ""
        let current = items.first(where: { $0.bool("on") })
        HStack {
            Text(node.str("label") ?? "")
            Spacer()
            Menu {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    Button { engine.tap(it.str("act")) } label: {
                        if it.bool("on") { Label((it.str("label") ?? "") + unit, systemImage: "checkmark") } else { Text((it.str("label") ?? "") + unit) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(current.map { ($0.str("label") ?? "") + unit } ?? "Wählen")
                    Image(systemName: "chevron.up.chevron.down").symbolA11y("chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
            }
        }
    }
}

// Mehrere kleine Felder nebeneinander (Start kg · Start Wdh · Ziel kg)
struct FieldsRow: View {
    let items: [UINode]
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, f in CompactField(node: f) }
        }
        .padding(.vertical, 2)
    }
}

struct CompactField: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        let kb = node.str("kb") ?? "text"
        VStack(alignment: .leading, spacing: 4) {
            if let l = node.str("label") { Text(l).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            TextField(node.str("ph") ?? "", text: $text)
                .keyboardType(kb == "decimal" ? .decimalPad : kb == "number" ? .numberPad : .default)
                .font(.body.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .focused($focused)
        }
        .frame(maxWidth: .infinity)
        .onAppear { text = node.str("value") ?? "" }
        // Neues Eingabefeld an derselben Stelle (z. B. Einführung: Gewicht -> Name): Text übernehmen,
        // sonst stand das Gewicht „68“ im Namensfeld (KI-Tester lena, 13.12.2026)
        .onChange(of: node.str("act") ?? "") { _, _ in text = node.str("value") ?? "" }
        .onChange(of: node.str("value") ?? "") { _, v in if !focused && v != text { text = v } }
        .onChange(of: text) { _, v in if v != (node.str("value") ?? "") { engine.set(node.str("act"), v) } }
        .onChange(of: focused) { _, f in if !f { engine.blur(node.str("act")) } }
    }
}

// Startwerte: Übung mit Bild und drei Feldern darunter
struct SetupRow: View {
    let node: UINode
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let img = node.node("img") {
                    ImageNode(node: img, maxSide: 40).frame(width: 40, height: 40)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.str("title") ?? "").font(.body.weight(.semibold))
                    if let s = node.str("sub") { Text(s).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            FieldsRow(items: node.list("fields"))
        }
        .padding(.vertical, 4)
    }
}

// Uhrzeiten (Supplements)
struct TimesRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let l = node.str("label") { Text(l).font(.caption).foregroundStyle(.secondary) }
            FlowLayout(spacing: 8) {
                ForEach(Array(node.list("items").enumerated()), id: \.offset) { _, t in
                    HStack(spacing: 2) {
                        DatePicker("", selection: Binding(get: { FieldView.date(t.str("v") ?? "", "time") },
                                                          set: { engine.set(t.str("act"), FieldView.string($0, "time")) }),
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        if let del = t.str("del") {
                            Button { engine.tap(del) } label: { Image(systemName: "xmark.circle.fill").symbolA11y("xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Uhrzeit entfernen")
                        }
                    }
                }
                if let add = node.str("add") {
                    Button { engine.tap(add) } label: { Label("Uhrzeit", systemImage: "plus") }
                        .glowStyle(prominent: false).controlSize(.small)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// Trainingsplan: Kopf eines Tages mit Wochentag-Menü
struct PlanDayHeader: View {
    let node: UINode
    var open = true
    var toggle: (() -> Void)? = nil
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var planFocus = PlanFocus.shared
    var body: some View {
        let day = node.node("day")
        let key = node.str("key") ?? ""
        let f = planFocus.look(key)
        let n = Int(node.num("n") ?? 0)
        HStack(spacing: 10) {
            // Symbol und Name klappen den Tag auf und zu; der Wochentag rechts bleibt ein eigenes Menü
            Button { toggle?() } label: {
                HStack(spacing: 10) {
                    Image(systemName: f.symbol).symbolA11y(f.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(f.color)
                        .frame(width: 34, height: 34).background(f.color.opacity(0.16), in: Circle())
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(planFocus.title(key)).font(.title3.weight(.bold)).foregroundStyle(.primary)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            if toggle != nil {
                                Image(systemName: "chevron.down").symbolA11y("chevron.down")
                                    .font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(open ? 0 : -90))
                            }
                        }
                        Text(n == 0 ? "Noch keine Übungen" : "\(n) \(n == 1 ? "Übung" : "Übungen")")
                            .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(toggle != nil)
            .accessibilityHint(toggle == nil ? "" : open ? "Einklappen" : "Ausklappen")
            Menu {
                if let day = day {
                    ForEach(Array(day.list("options").enumerated()), id: \.offset) { _, o in
                        Button {
                            engine.set(day.str("act"), o.str("v") ?? "")
                        } label: {
                            if o.str("v") == day.str("value") { Label(o.str("label") ?? "", systemImage: "checkmark") } else { Text(o.str("label") ?? "") }
                        }
                    }
                }
                if let del = node.str("del") {
                    Divider()
                    Button(role: .destructive) { engine.tap(del) } label: { Label("Tag entfernen", systemImage: "trash") }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(day.flatMap { d in d.list("options").first(where: { $0.str("v") == d.str("value") })?.str("label") } ?? "Wochentag")
                    Image(systemName: "chevron.up.chevron.down").symbolA11y("chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
                .font(.body)
            }
        }
        .textCase(nil)
        .task { await planFocus.load(engine) }
    }
}

// Trainingsplan: eine Übung als Zeile, Tipp öffnet die Bearbeitung
struct PlanRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var editing = false
    var body: some View {
        let sets = node.node("sets")?.str("v") ?? "–"
        let reps = node.node("reps")?.str("v") ?? "–"
        let variant = node.node("variant")
        let variantName = variant.flatMap { v in v.list("options").first(where: { $0.str("v") == v.str("value") })?.str("label") }
        let sub = [node.str("group"), variantName].compactMap { $0 }.joined(separator: " · ")
        // Zeile tippen = bearbeiten; die Start/Ziel-Kapseln sind ein eigener Knopf (öffnet Start und Ziel)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if let g = node.str("group") {
                    Capsule().fill(GlowTheme.shared.day.opacity(0.85)).frame(width: 3, height: 36).accessibilityLabel(g)
                }
                if let img = node.node("img") {
                    ImageNode(node: img, maxSide: 40).frame(width: 40, height: 40)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.str("title") ?? "").foregroundStyle(.primary)
                    if !sub.isEmpty {
                        Text(sub).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                Text("\(sets) × \(reps)").foregroundStyle(.secondary).monospacedDigit()
                Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            if let sg = node.node("sg") { StartGoalCaps(sg: sg).padding(.leading, node.node("img") == nil ? 0 : 52) }
        }
        .contentShape(Rectangle())
        .onTapGesture { editing = true }
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(.isButton)
        .swipeActions(edge: .trailing) {
            if let del = node.str("del") {
                Button(role: .destructive) { engine.tap(del) } label: { Label("Entfernen", systemImage: "trash") }
            }
        }
        .sheet(isPresented: $editing) {
            PlanEditSheet(node: node, done: { editing = false })
                .environmentObject(engine)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

// „Start 80 kg × 8 → Ziel 85 kg“ unter jeder Übung im Trainingsplan (Jonas 2026-12-09)
struct StartGoalCaps: View {
    let sg: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Button { engine.tap(sg.str("act")) } label: {
            HStack(spacing: 6) {
                Text(sg.str("start") ?? "")
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                if let g = sg.str("goal") {
                    Image(systemName: "arrow.right").symbolA11y("arrow.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                    Text(g)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .foregroundStyle(Glow.onInk)
                        .background(Glow.ink, in: Capsule())
                }
            }
            .font(.footnote.weight(.semibold)).monospacedDigit().lineLimit(1)
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .accessibilityLabel([sg.str("start"), sg.str("goal")].compactMap { $0 }.joined(separator: ", "))
    }
}

struct PlanEditSheet: View {
    let node: UINode
    let done: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let s = node.node("sets") {
                        CompactLine(label: "Sätze", act: s.str("act"), value: s.str("v") ?? "", number: true)
                    }
                    if let r = node.node("reps") {
                        CompactLine(label: node.str("unit") == "Wdh" || node.str("unit") == nil ? "Wiederholungen" : (node.str("unit") ?? ""), act: r.str("act"), value: r.str("v") ?? "", number: false)
                    }
                    if let v = node.node("variant") { SelectView(node: v.with(["label": v.str("label") ?? "Gerät"])) }
                    if let link = node.node("link") {
                        Toggle("Supersatz mit nächster Übung", isOn: Binding(get: { link.bool("on") }, set: { _ in engine.tap(link.str("act")) })).tint(Glow.toggle)
                    }
                }
                if let sg = node.node("sg") {
                    Section("Start und Ziel") {
                        Button {
                            done()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.tap(sg.str("act")) }
                        } label: {
                            LabeledContent(sg.str("start") ?? "Start", value: sg.str("goal") ?? "")
                        }
                        .tint(.primary)
                    }
                }
                Section {
                    Button { engine.tap(node.str("up")); done() } label: { Label("Nach oben", systemImage: "arrow.up") }
                        .disabled(node.str("up") == nil)
                    Button { engine.tap(node.str("down")); done() } label: { Label("Nach unten", systemImage: "arrow.down") }
                        .disabled(node.str("down") == nil)
                    Button(role: .destructive) { engine.tap(node.str("del")); done() } label: { Label("Aus dem Plan entfernen", systemImage: "trash") }
                }
            }
            .listStyle(.insetGrouped)
            .readableWidth()
            .navigationTitle(node.str("title") ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig", action: done).fontWeight(.semibold) }
            }
        }
    }
}

// Zahl direkt in der Zeile eintippen („Sätze   [ 4 ]“)
struct CompactLine: View {
    let label: String
    let act: String?
    let value: String
    let number: Bool
    @EnvironmentObject var engine: GlowrepEngine
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(number ? .numberPad : .numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .font(.body.weight(.semibold).monospacedDigit())
                .frame(width: 90)
                .focused($focused)
        }
        .onAppear { text = value }
        .onChange(of: text) { _, v in if v != value { engine.set(act, v) } }
        .onChange(of: focused) { _, f in if !f { engine.blur(act) } }
    }
}


// MARK: - Trainingsdetails: aufklappbare Übung mit Satztabelle

struct WoHead: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Button { withAnimation(.snappy) { engine.tap(node.str("act")) } } label: {
            HStack(spacing: 12) {
                if let img = node.node("img") {
                    ImageNode(node: img, maxSide: 52)
                        .frame(width: 52, height: 52)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.str("title") ?? "").font(.headline).foregroundStyle(.primary)
                    Text(node.str("sub") ?? "").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                if node.bool("pr") { Image(systemName: "trophy.fill").symbolA11y("trophy.fill").foregroundStyle(Glow.ink) }
                Image(systemName: "chevron.right").symbolA11y("chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
                    .rotationEffect(.degrees(node.bool("open") ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct WoTableHead: View {
    let node: UINode
    var body: some View {
        let head = ((node.raw["head"] as? [Any]) ?? []).map { ($0 as? String) ?? "" }
        HStack(spacing: 0) {
            ForEach(Array(head.enumerated()), id: \.offset) { e in
                Text(e.element).frame(maxWidth: .infinity)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

struct WoTableRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        let cells = ((node.raw["cells"] as? [Any]) ?? []).map { ($0 as? String) ?? "" }
        let warm = node.bool("warm")
        HStack(spacing: 0) {
            Button { engine.tap(node.str("act")) } label: {
                Text(node.str("label") ?? "")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(warm ? Color.orange : Color.primary)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(warm ? "Tippen für Arbeitssatz" : "Tippen für Aufwärmsatz")
            ForEach(Array(cells.enumerated()), id: \.offset) { e in
                let isPR = node.bool("pr") && e.offset == cells.count - 1
                HStack(spacing: 4) {
                    if isPR { Image(systemName: "trophy.fill").symbolA11y("trophy.fill").font(.caption) }
                    Text(e.element).monospacedDigit()
                }
                .padding(.horizontal, isPR ? 8 : 0)
                .padding(.vertical, isPR ? 4 : 0)
                .background(isPR ? Color(uiColor: .tertiarySystemFill) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .foregroundStyle(isPR ? Glow.ink : Color.primary)
                .fontWeight(isPR ? .semibold : nil)
                .frame(maxWidth: .infinity)
            }
        }
    }
}


// MARK: - Laufendes Training

struct LiveElapsed: View {
    let node: UINode
    var body: some View {
        let start = Date(timeIntervalSince1970: (node.num("start") ?? 0) / 1000)
        Text(start, style: .timer)
            .monospacedDigit()
            .foregroundStyle(GlowTheme.shared.day)
    }
}

struct LiveThumb: View {
    let node: UINode
    let side: CGFloat
    var body: some View {
        Group {
            if let img = node.node("img") {
                ImageNode(node: img, maxSide: side)
            } else {
                Image(systemName: "figure.strengthtraining.traditional").symbolA11y("figure.strengthtraining.traditional").foregroundStyle(.green)
            }
        }
        .frame(width: side, height: side)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: side / 4, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: side / 4, style: .continuous))
    }
}

// Stopp-Knopf für das laufende Training, mit Rückfrage
struct LiveStopButton: View {
    let node: UINode
    var side: CGFloat = 30
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Button { engine.askEnd = (node.str("end") ?? "live:end", node.bool("sets")) } label: {
            Image(systemName: "stop.fill").symbolA11y("stop.fill")
                .font(.system(size: side * 0.4, weight: .bold))
                .foregroundStyle(.red)
                .frame(width: side, height: side)
                .background(Color.red.opacity(0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Training beenden")
    }
}

// Restzeit als Text. Nach Ablauf zählt sie ins Minus weiter („−0:12“, rot), bis der nächste Satz startet.
func restText(_ secs: Int) -> String {
    let a = abs(secs)
    return (secs < 0 ? "−" : "") + String(format: "%d:%02d", a / 60, a % 60)
}

// Satzpause in der Live-Leiste: Ring, Restzeit, +15 s und Weiter
private func restEnd(_ node: UINode) -> Date? {
    (node.num("end") ?? 0) > 0 ? Date(timeIntervalSince1970: node.num("end")! / 1000) : nil
}

struct RestRing: View {
    let node: UINode
    let side: CGFloat
    var plain = false   // ohne Symbol in der Mitte (großer Pausenring im Training, Zeit steht darüber)
    @ObservedObject private var theme = GlowTheme.shared
    var body: some View {
        let end = restEnd(node)
        let total = max(1, node.num("total") ?? 1)
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left = end.map { $0.timeIntervalSince(ctx.date) }
            let over = (left ?? 1) <= 0
            let pct = left.map { 1 - max(0, $0) / total } ?? (node.num("pct") ?? 0)
            let c: Color = over ? Glow.ink : theme.day
            ZStack {
                Circle().stroke(c.opacity(0.18), lineWidth: side * (plain ? 0.055 : 0.11))
                Circle().trim(from: 0, to: max(0.001, min(1, pct)))
                    .stroke(c, style: StrokeStyle(lineWidth: side * (plain ? 0.055 : 0.11), lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: pct)
                if !plain {
                    Image(systemName: over ? "exclamationmark" : "timer").symbolA11y(over ? "exclamationmark" : "timer").font(.system(size: side * 0.36, weight: .semibold)).foregroundStyle(c)
                }
            }
            .padding(side * 0.06)
            .frame(width: side, height: side)
            .sensoryFeedback(trigger: over) { _, o in o ? .impact(weight: .heavy, intensity: 1) : nil }
        }
    }
}

struct RestLeft: View {
    let node: UINode
    var body: some View {
        let end = restEnd(node)
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let left = end.map { Int(ceil($0.timeIntervalSince(ctx.date))) }
            Text(left.map(restText) ?? (node.str("time") ?? ""))
                .monospacedDigit()
                // Pause vorbei: Graphit statt Rot (einzige Farbe der App ist die Tagesform)
                .foregroundStyle(Color.primary)
                .contentTransition(.numericText(countsDown: true))
        }
    }
}

struct RestButtons: View {
    let node: UINode
    var compact = false
    @EnvironmentObject var engine: GlowrepEngine
    @State private var held = false
    var body: some View {
        HStack(spacing: 6) {
            if !compact {
                Button { engine.js("GW.restMinus()") } label: {
                    Text("−15").font(Font.subheadline.weight(.semibold)).monospacedDigit()
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .foregroundStyle(.primary)
                        .tapTall()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("15 Sekunden weniger Pause")
            }
            Button {
                if held { held = false; return }
                engine.tap(node.str("plus"))
            } label: {
                Text("+15").font((compact ? Font.caption : Font.subheadline).weight(.semibold)).monospacedDigit()
                    .lineLimit(1).fixedSize()   // iPhone SE: stand sonst senkrecht gestapelt
                    .padding(.horizontal, compact ? 8 : 10).padding(.vertical, compact ? 4 : 6)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    .foregroundStyle(.primary)
                    .tapTall()
            }
            .buttonStyle(.plain)
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                held = true
                Task { @MainActor in try? await Task.sleep(nanoseconds: 900_000_000); held = false }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                engine.js("GW.restSave()")
            })
            .accessibilityLabel("15 Sekunden mehr Pause")
            .accessibilityAction(named: "Pause für diese Übung merken") { engine.js("GW.restSave()") }
            Button { engine.tap(node.str("skip")) } label: {
                Text("Weiter").font((compact ? Font.caption : Font.subheadline).weight(.semibold))
                    .lineLimit(1).fixedSize()   // nie „Wei-ter“ (KI-Tester, iPhone SE)
                    .padding(.horizontal, compact ? 9 : 12).padding(.vertical, compact ? 4 : 6)
                    .background(Glow.ink, in: Capsule())
                    .foregroundStyle(Glow.onInk)
                    .tapTall()
            }
            .buttonStyle(.plain)
        }
    }
}

// Zeile unter der Pausenzeit: nach Ablauf steht dort „Pause vorbei“, das Minus allein war unklar (KI-Tester 2026-12-24)
struct RestNote: View {
    let node: UINode
    let text: String        // während der Pause
    let over: String        // nach Ablauf
    var body: some View {
        let end = restEnd(node)
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            Text((end.map { $0.timeIntervalSince(ctx.date) } ?? 1) <= 0 ? over : text)
        }
    }
}

// Bis iOS 18: schwebende Leiste über der Tab-Leiste
struct LiveBar: View {
    let node: UINode
    var timer: UINode? = nil
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        HStack(spacing: 10) {
            Button { engine.tap(node.str("act")) } label: {
                HStack(spacing: 12) {
                    if let t = timer { RestRing(node: t, side: 44) } else { LiveThumb(node: node, side: 44) }
                    VStack(alignment: .leading, spacing: 1) {
                        if let t = timer {
                            RestLeft(node: t).font(.title3.weight(.bold))
                            RestNote(node: t, text: t.str("label") ?? "Pause", over: "Pause vorbei").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text(node.str("title") ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(node.str("sub") ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                    if timer == nil { LiveElapsed(node: node).font(.title3.weight(.bold)) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let t = timer {
                RestButtons(node: t)
            } else {
                LiveStopButton(node: node, side: 34)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }
}

// Ziel-Assistent im Plan: Ziel groß, Zeitraum als Chip, kleiner Knopf „Fragen neu beantworten“
struct GoalCard: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine

    static let labels = ["Fragen neu beantworten", "Ziele vorschlagen lassen"]
    static func matches(_ n: UINode) -> Bool {
        all(n.list("items")).contains { $0.t == "button" && labels.contains($0.str("label") ?? "") }
    }
    static func all(_ items: [UINode]) -> [UINode] {
        items.flatMap { [$0] + all($0.list("items")) }
    }

    struct Info { let act: String?; let label: String?; let active: Bool; let span: String? }
    static func parse(_ node: UINode) -> Info {
        let items = all(node.list("items"))
        let button = items.first { $0.t == "button" && labels.contains($0.str("label") ?? "") }
        let texts = items.compactMap { $0.t == "button" ? nil : ($0.str("text") ?? $0.str("title")) }
            .flatMap { $0.components(separatedBy: "\n") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let active = button?.str("label") == "Fragen neu beantworten"
        let span = active ? texts.first { $0.contains("·") }?.components(separatedBy: " · ").first : nil
        return Info(act: button?.str("act"), label: button?.str("label"), active: active, span: span)
    }

    var body: some View {
        let items = GoalCard.all(node.list("items"))
        let button = items.first { $0.t == "button" && GoalCard.labels.contains($0.str("label") ?? "") }
        let texts = items.compactMap { $0.t == "button" ? nil : ($0.str("text") ?? $0.str("title")) }
            .flatMap { $0.components(separatedBy: "\n") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "Ziel-Assistent" && $0 != "Aktiv" }
        let active = button?.str("label") == "Fragen neu beantworten"
        let detail = texts.first { $0.contains("·") } ?? (active ? nil : texts.first)
        let goal = active ? texts.first { $0 != detail } : nil
        let parts = (detail ?? "").components(separatedBy: " · ")
        let span = active ? parts.first : nil
        let note = active ? parts.dropFirst().joined(separator: " · ") : detail

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "target").symbolA11y("target")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Glow.onInk)
                    .frame(width: 44, height: 44)
                    .background(Glow.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(active ? "DEIN ZIEL" : "ZIEL-ASSISTENT").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        if active {
                            Text("Aktiv").font(.caption2.weight(.bold))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Color.green.opacity(0.16), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    Text(goal ?? (active ? "Ziel gesetzt" : "Ziele vorschlagen lassen"))
                        .font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let span = span, !span.isEmpty {
                HStack(spacing: 8) {
                    Label(span, systemImage: "calendar").font(.footnote.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
            }
            if let note = note, !note.isEmpty {
                Text(note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let b = button {
                HStack {
                    Spacer()
                    if active {
                        Button { engine.tap(b.str("act")) } label: {
                            Label("Fragen neu beantworten", systemImage: "arrow.counterclockwise").font(.subheadline.weight(.semibold))
                        }
                        .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.small)
                    } else {
                        Button(b.str("label") ?? "Los") { engine.tap(b.str("act")) }
                            .glowStyle(prominent: true).buttonBorderShape(.capsule).controlSize(.small)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}


// MARK: - Übung loggen (Jonas 2026-12-02: so wenige Tipps wie möglich)
// Oben die Figur, darunter alle Übungen des Tages zum Springen, dann EIN großer Satz zum Abhaken.
// Werte vom letzten Mal sind vorausgefüllt: meistens reicht ein Tipp pro Satz.

struct ExerciseLog: View {
    let nodes: [UINode]
    var guide = false          // aus dem Trainings-Dialog: Figur, Ziel, Anleitung, Verlauf — ohne Satz-Eingabe
    var now = false            // Anleitung der laufenden Übung: ohne Figur, die läuft schon im Dialog
    @EnvironmentObject var engine: GlowrepEngine
    @State private var picked: Int?
    @State private var checked = 0
    @State private var showVariants = false
    @State private var showInfo = false
    @State private var kindAsk: Int?
    @AppStorage("glowrep.hint.swipe") private var hintSeen = 0   // Hinweis „Wischen …“ nur bei den ersten Sätzen
    @State private var extra: ExtraKind?
    enum ExtraKind: String, Identifiable { case guide, muscles, note; var id: String { rawValue } }

    static func isExercise(_ nodes: [UINode]) -> Bool {
        nodes.contains { $0.t == "stage" } && NodePrune.find(nodes) { $0.t == "sets" } != nil
    }

    private var sets: UINode? { NodePrune.find(nodes) { $0.t == "sets" } }
    private var rows: [UINode] { sets?.list("rows") ?? [] }
    private var head: [String] { sets?.strings("head") ?? [] }
    private var stage: UINode? { nodes.first { $0.t == "stage" } }
    private var target: UINode? { nodes.first { $0.t == "chips" } }
    private var variant: UINode? {
        // Auswahl vor den Sätzen (Gerät/Variante)
        guard let i = nodes.firstIndex(where: { $0.t == "sets" }) else { return nil }
        return nodes[..<i].first { $0.t == "select" }
    }
    private var addSet: UINode? { nodes.first { $0.t == "button" && ($0.str("label") ?? "").contains("Satz hinzufügen") } }
    // Rest (Reserve-Frage, Hinweis, Notiz, Muskeln, Anleitung, Optionen) bleibt unter dem Logger
    private var rest: [UINode] {
        let ti = nodes.firstIndex { $0.t == "chips" }
        let vi = variant.flatMap { v in nodes.firstIndex { $0.t == "select" && $0.str("act") == v.str("act") } }
        return nodes.enumerated().filter { k, n in
            if n.t == "stage" || n.t == "sets" || n.t == "title" || k == ti || k == vi { return false }
            if n.t == "button", (n.str("label") ?? "").contains("Satz hinzufügen") { return false }
            return true
        }.map { $0.element }
    }
    // Training noch nicht begonnen: nur ansehen (Ziel-Sätze), keine große „Satz fertig“-Karte (Jonas 2026-12-20)
    private var pre: Bool { sets?.bool("pre") == true }
    private var focus: Int? {
        if pre && picked == nil { return nil }
        if let p = picked, p < rows.count { return p }
        return rows.firstIndex { !$0.bool("done") }
    }

    // Unterer Bereich aufgeräumt (Jonas 2026-12-16, Bild 5): Anleitung (So geht's, Warum im Plan, Hinweise),
    // Muskeln und Notiz liegen hinter drei Knöpfen unter den Sätzen. Sichtbar bleibt nur, was jetzt zählt.
    private func kind(_ n: UINode, _ k: Int, _ list: [UINode]) -> ExtraKind? {
        switch n.t {
        case "muscles": return .muscles
        case "field" where n.bool("multi"): return .note
        case "header" where (n.str("text") ?? "").hasPrefix("So geht"): return .guide
        case "list" where k > 0 && list[k - 1].t == "header" && (list[k - 1].str("text") ?? "").hasPrefix("So geht"): return .guide
        case "text":
            let t = n.str("text") ?? ""
            if n.str("style") == "note" || t.hasPrefix("Warum im Plan") || t.hasPrefix("Erstes Mal") { return .guide }
            return nil
        default: return nil
        }
    }
    private var sorted: (main: [UINode], extras: [ExtraKind: [UINode]]) {
        let all = rest
        var main: [UINode] = [], ex: [ExtraKind: [UINode]] = [:]
        for (k, n) in all.enumerated() {
            // Überschrift „Puls bei dieser Übung“ steckt jetzt in der Karte selbst
            if n.t == "header", (n.str("text") ?? "").hasPrefix("Puls bei"), k + 1 < all.count, all[k + 1].t == "hrEx" { continue }
            // Anleitung aus dem Live-Training: die Schritte direkt zeigen, nicht hinter einem zweiten Knopf (KI-Tester 2026-12-24)
            let guideMode = engine.sheet?.bool("guide") == true
            if let c = kind(n, k, all), !(guideMode && c == .guide) { ex[c, default: []].append(n) } else { main.append(n) }
        }
        return (main, ex)
    }

    private func extrasBar(_ ex: [ExtraKind: [UINode]]) -> some View {
        let noteFilled = !((ex[.note]?.first?.str("value") ?? "").isEmpty)
        let items: [(ExtraKind, String, String)] = [(.guide, "Anleitung", "list.number"), (.muscles, "Muskeln", "figure.strengthtraining.traditional"),
                                                    (.note, noteFilled ? "Notiz ✓" : "Notiz", "square.and.pencil")].filter { ex[$0.0] != nil }
        return HStack(spacing: 8) {
            // Symbol über dem Wort: passt auch auf schmalen iPhones ohne „…“
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                Button { extra = it.0 } label: {
                    VStack(spacing: 3) {
                        Image(systemName: it.2).symbolA11y(it.2).font(.body)
                        Text(it.1).font(.caption.weight(.semibold)).fixedSize()
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .glowStyle(prominent: false)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .controlSize(.regular)
            }
        }
    }

    var body: some View {
        let parts = sorted
        NodeList(nodes: parts.main, eyebrow: nil, showModeSwitch: false, head: AnyView(VStack(alignment: .leading, spacing: 14) {
            logger
            if !parts.extras.isEmpty { extrasBar(parts.extras) }
        }))
            .sheet(item: $extra) { k in
                NavigationStack {
                    NodeList(nodes: sorted.extras[k] ?? [], eyebrow: nil, showModeSwitch: false)
                        .navigationTitle(k == .guide ? "Anleitung" : k == .muscles ? "Muskeln" : "Notiz")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { extra = nil } } }
                }
                .environmentObject(engine)
                .presentationDetents([.medium, .large])
            }
            .task(id: engine.sheet?.str("sub")) { picked = nil }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // „…“ (Jonas 2026-12-08): ohne „Satz hinzufügen“ (steht bei den Sätzen), dafür Verlauf und Entfernen
                    Menu {
                        Button { engine.js("SH.pick=true;SH.pickQ='';SH.pickCat='sim';renderSheet();") } label: {
                            Label("Übung tauschen", systemImage: "arrow.left.arrow.right")
                        }
                        if let v = variant, v.list("options").count > 1 {
                            Button { showVariants = true } label: { Label("Gerät oder Variante wählen", systemImage: "square.grid.2x2") }
                        }
                        Button { engine.js("GW.hist()") } label: { Label("Verlauf und Bestwerte", systemImage: "chart.line.uptrend.xyaxis") }
                        Divider()
                        Button(role: .destructive) { engine.js("(function(){var i=SH.idx;hideSheet();GW.rm('ex',i);})()") } label: {
                            Label("Für heute entfernen", systemImage: "trash")
                        }
                    } label: { Image(systemName: "ellipsis").symbolA11y("ellipsis") }
                    .accessibilityLabel("Mehr")
                }
            }
            .sensoryFeedback(.success, trigger: checked)
            .sheet(isPresented: $showVariants) {
                if let v = variant { VariantPicker(node: v).environmentObject(engine) }
            }
            .confirmationDialog("Satz-Art", isPresented: Binding(get: { kindAsk != nil }, set: { if !$0 { kindAsk = nil } }), titleVisibility: .visible) {
                ForEach(SetKind.all, id: \.code) { k in
                    Button(k.title) { if let j = kindAsk { engine.js("GW.setKind(\(j),'\(k.code)')") } }
                }
                Button("Abbrechen", role: .cancel) { }
            } message: {
                Text(SetKind.all.dropFirst().map { "\($0.short): \($0.info)" }.joined(separator: "\n"))
            }
    }

    private var logger: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let st = stage, !now {
                ExerciseStage(exercise: st.str("ex") ?? "", level: 1)
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 6) {
                // Kurz: „3 × 8–10 Wdh“; Dauer, Reserve (RIR) und Pause hinter ⓘ (Jonas 2026-12-08)
                HStack(spacing: 8) {
                    if let t = target {
                        Text(InfoLine.short(t)).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                        Button { showInfo = true } label: { Image(systemName: "info.circle").symbolA11y("info.circle").font(.subheadline) }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Mehr zur Übung: Dauer, Reserve, Pause")
                            .popover(isPresented: $showInfo) {
                                InfoLine(node: t).presentationCompactAdaptation(.popover)
                            }
                    }
                    Spacer(minLength: 0)
                    if let v = variant { variantMenu(v) }
                }
            }
            .padding(.horizontal, 4)
            if !guide {
                focusCard
                setList
            }
        }
        .padding(.top, 4)
    }

    // Gerät/Variante: Knopf öffnet eine Auswahl mit Bildern (Jonas 2026-12-08). Vorher ein Menü in der Listenzeile,
    // das nach dem Wechsel manchmal verschwand.
    private func variantMenu(_ v: UINode) -> some View {
        let opts = v.list("options")
        let cur = opts.first { $0.str("v") == v.str("value") }?.str("label") ?? "Variante"
        return Button { showVariants = true } label: {
            HStack(spacing: 6) {
                Text(v.str("label") ?? "Variante").foregroundStyle(.secondary)
                Text(cur).lineLimit(1)
                Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
        }
        .glowStyle(prominent: false)
        .controlSize(.small)
        .id(v.str("value") ?? "")
        .accessibilityLabel("\(v.str("label") ?? "Variante"): \(cur). Ändern")
    }

    // Ein-Tap-Satz: der aktuelle Satz groß, Werte sind schon vorausgefüllt (letztes Mal + Steigerung).
    // Wischen über eine Zahl ändert sie, Antippen öffnet die Tastatur. „Satz fertig“ speichert und startet die Pause.
    @ViewBuilder private var focusCard: some View {
        if let i = focus {
            let r = rows[i]
            let done = r.bool("done")
            let fields = r.list("fields")
            VStack(spacing: 10) {
                HStack {
                    Text(Int(r.str("i") ?? "") != nil ? "\(setTitle(r, i)) von \(rows.count)" : setTitle(r, i)).font(.caption.weight(.bold)).foregroundStyle(.secondary).textCase(.uppercase)
                    // nach „Weiter“ in der Pause läuft die Zeit für diesen Satz
                    if !done, engine.timer == nil, let go = sets?.num("go"), go > 0 {
                        HStack(spacing: 3) {
                            Circle().fill(Color.green).frame(width: 6, height: 6)
                            Text(Date(timeIntervalSince1970: go / 1000), style: .timer).monospacedDigit()
                        }
                        .font(.caption.weight(.bold)).foregroundStyle(.green)
                        .accessibilityLabel("Satz läuft")
                    }
                    Spacer()
                    SetDots(rows: rows, focus: i)
                }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(fields.enumerated()), id: \.offset) { k, f in
                        let u = k < head.count ? head[k] : ""
                        // Gewichtsschritt sitzt zwischen − und + beim Gewicht: symmetrisch zur Einheit bei Wdh (Jonas 2026-12-09)
                        if k == 0, !done, u.lowercased() == "kg", let inc = sets?.num("inc"), inc > 0 {
                            BigValue(node: f, unit: u, unitMenu: AnyView(incMenu(inc)))
                        } else {
                            BigValue(node: f, unit: u)
                        }
                    }
                }
                VStack(spacing: 6) {
                    Button {
                        engine.tap(r.str("ok"))
                        if !done { checked += 1; hintSeen += 1 }
                        picked = nil
                    } label: {
                        InkButtonLabel(title: done ? "Haken entfernen" : "Satz fertig", symbol: done ? "arrow.uturn.backward" : nil)
                            .padding(.vertical, 4)
                    }
                    .glowStyle(prominent: !done)
                    .buttonBorderShape(.capsule)
                    .controlSize(.regular)
                }
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .animation(.snappy, value: i)
        } else if !rows.isEmpty && !pre {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").symbolA11y("checkmark.seal.fill").font(.title2).foregroundStyle(.green)
                    .symbolEffect(.bounce, value: rows.count)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Alle Sätze geschafft").font(.headline)
                    Text("Weiter mit der nächsten Übung, oder einen Satz antippen, um ihn zu ändern.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func incMenu(_ inc: Double) -> some View {
        Menu {
            Section("Schritt für − und +") {
                ForEach([1, 1.25, 2, 2.5, 5], id: \.self) { v in
                    Button { engine.js("GW.inc(\(v))") } label: {
                        if abs(v - inc) < 0.001 { Label("\(InfoLine.kg(v)) kg", systemImage: "checkmark") } else { Text("\(InfoLine.kg(v)) kg") }
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text("kg").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("± \(InfoLine.kg(inc))").font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.tertiary)
            }
            .fixedSize()
            .frame(minHeight: 22)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Gewichtsschritt \(InfoLine.kg(inc)) Kilo pro Tipp, ändern")
    }

    // Pausenlänge aus der Zielzeile („… · Pause 2:00“)
    private var restHint: String? {
        guard let items = target?.list("items") else { return nil }
        for it in items {
            guard let l = it.str("label"), let r = l.range(of: "Pause ") else { continue }
            let v = l[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if !v.isEmpty { return v }
        }
        return nil
    }

    private func setTitle(_ r: UINode, _ i: Int) -> String {
        let l = r.str("i") ?? "\(i + 1)"
        switch l {
        case "AW": return "Aufwärmsatz"
        case "D": return "Drop-Satz"
        case "V": return "Satz bis zum Versagen"
        default: return "Satz \(l)"
        }
    }

    // Alle Sätze kompakt: antippen wählt aus, Haken direkt abhaken, gedrückt halten für mehr
    private var setList: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider().padding(.leading, 52) }
                let done = r.bool("done")
                let sel = i == focus
                HStack(spacing: 12) {
                    // Satz-Art als Auswahl mit Erklärung, im Feld steht das Kürzel (AW, D, V)
                    if r.str("wact") != nil {
                        SetKindMenu(label: r.str("i") ?? "", first: i == 0) { k in engine.js("GW.setKind(\(i),'\(k)')") } tile: {
                            SetKindTile(label: r.str("i") ?? "", done: done, side: 30)
                        }
                    } else {
                        SetKindTile(label: r.str("i") ?? "", done: done, side: 30)
                    }
                    Text(summary(r)).font(.body.weight(sel ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(done ? Color.primary : Color.secondary)
                    Spacer()
                    Button {
                        engine.tap(r.str("ok"))
                        if !done { checked += 1 }
                        picked = nil
                    } label: {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle").symbolA11y(done ? "checkmark.circle.fill" : "circle").font(.title2)
                            .foregroundStyle(done ? Color.green : Color(uiColor: .tertiaryLabel))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(done ? "Haken entfernen" : "Abhaken")
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(sel ? Color.primary.opacity(0.05) : Color.clear)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.snappy) { picked = i } }
                .accessibilityAddTraits(.isButton)
                // Statt des großen Menüs beim Gedrückthalten: nach links wischen (Jonas 2026-12-08)
                .swipeReveal(setSwipes(r, i), cornerRadius: 0)
            }
            if let a = addSet {
                Divider().padding(.leading, 52)
                Button { engine.tap(a.str("act")) } label: {
                    Label("Satz hinzufügen", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func setSwipes(_ r: UINode, _ i: Int) -> [SwipeAction] {
        var a: [SwipeAction] = []
        if r.str("wact") != nil {
            a.append(SwipeAction(label: "Satz-Art", symbol: "slider.horizontal.3", tint: Color(uiColor: .systemGray)) { kindAsk = i })
        }
        if let d = r.str("del") {
            a.append(SwipeAction(label: "Löschen", symbol: "trash", tint: .red) { engine.tap(d); picked = nil })
        }
        return a
    }

    private func summary(_ r: UINode) -> String {
        let f = r.list("fields")
        let parts = f.enumerated().map { k, x -> String in
            let v = x.str("v") ?? ""
            let u = k < head.count ? head[k] : ""
            return v.isEmpty ? "– \(u)" : "\(v) \(u)"
        }
        return parts.joined(separator: " × ")
    }

}

// Großer Wert des aktuellen Satzes: nach rechts wischen = mehr, nach links = weniger
// (ein Schritt alle 24 pt, mit Haptik). Antippen öffnet die Tastatur, − und + bleiben als kleine Knöpfe.
struct BigValue: View {
    let node: UINode
    let unit: String
    var unitMenu: AnyView? = nil   // statt der Einheit zwischen − und + (z. B. Gewichtsschritt „± 2,5 kg“)
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared
    @State private var text = ""
    @State private var steps = 0
    @State private var dragging = false
    @FocusState private var focused: Bool

    private var shown: String { text.isEmpty ? (node.str("ph") ?? "–") : text }

    var body: some View {
        // Kompakt (Jonas 2026-12-16, Bild 4): − links, + rechts neben der Zahl, Einheit klein darunter.
        // Vorher Zahl und darunter eine eigene Zeile − Einheit +: die Satzliste rutschte aus dem Bild.
        HStack(spacing: 4) {
            step("minus", node.str("dec"))
            VStack(spacing: 0) {
            ZStack {
                // Unsichtbares Eingabefeld: übernimmt die Tastatur, die große Zahl liegt darüber
                TextField("", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .opacity(focused ? 1 : 0)
                    .multilineTextAlignment(.center)
                    .scaledFont(size: 40, weight: .heavy, design: .rounded).monospacedDigit()
                    .minimumScaleFactor(0.5)
                if !focused {
                    Text(shown)
                        .scaledFont(size: 40, weight: .heavy, design: .rounded).monospacedDigit()
                        .foregroundStyle(text.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(dragging ? theme.day : .primary))
                        .minimumScaleFactor(0.5).lineLimit(1)
                        .contentTransition(.numericText())
                        .scaleEffect(dragging ? 1.06 : 1)
                        .animation(.snappy(duration: 0.18), value: text)
                        .animation(.snappy, value: dragging)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                        .onTapGesture { focused = true }
                        .accessibilityAddTraits(.isButton)
                        .modifier(HSwipe(minDistance: 8, ratio: 1.5,
                                         changed: { dx, dy in valueDrag(dx, dy) },
                                         ended: { _, _ in dragging = false; steps = 0 }))
                        .accessibilityLabel("\(shown) \(unit)")
                        .accessibilityAdjustableAction { dir in
                            MainActor.assumeIsolated {
                                switch dir {
                                case .increment: engine.tap(node.str("inc"))
                                case .decrement: engine.tap(node.str("dec"))
                                @unknown default: break
                                }
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            if let m = unitMenu {
                m
            } else {
                Text(unit).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .fixedSize()
            }
            }
            .frame(maxWidth: .infinity)
            step("plus", node.str("inc"))
        }
        .frame(maxWidth: .infinity)
        .onAppear { text = node.str("v") ?? "" }
        .onChange(of: node.str("v") ?? "") { _, v in if !focused && v != text { text = v } }
        .onChange(of: text) { _, v in if focused, v != (node.str("v") ?? "") { engine.set(node.str("act"), v) } }
        .onChange(of: focused) { _, f in if !f { engine.blur(node.str("act")) } }
        .sensoryFeedback(.selection, trigger: node.str("v"))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                if focused {
                    Spacer()
                    Button("Fertig") { focused = false }.fontWeight(.semibold)
                }
            }
        }
    }

    // Waagerecht über die große Zahl wischen = in Schritten ändern; senkrecht bleibt Scrollen der Seite
    private func valueDrag(_ dx: CGFloat, _ dy: CGFloat) {
        guard dragging || abs(dx) > abs(dy) * 1.5 else { return }
        dragging = true
        let n = Int((dx / 24).rounded(.towardZero))
        while steps < n { steps += 1; engine.tap(node.str("inc")) }
        while steps > n { steps -= 1; engine.tap(node.str("dec")) }
    }

    private func step(_ sf: String, _ act: String?) -> some View {
        Button { engine.tap(act) } label: {
            Image(systemName: sf).symbolA11y(sf).font(.system(size: 12, weight: .bold)).frame(width: 26, height: 26)
        }
        .glowStyle(prominent: false)
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .disabled(act == nil)
        .accessibilityLabel(sf == "plus" ? "Mehr \(unit)" : "Weniger \(unit)")
    }
}

// Fortschritt der Sätze als Punkte: erledigt grün, aktueller Satz als Ring in der Tagesfarbe
struct SetDots: View {
    let rows: [UINode]
    let focus: Int
    @ObservedObject private var theme = GlowTheme.shared
    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { k, r in
                ZStack {
                    if r.bool("done") {
                        Circle().fill(Color.green)
                        Image(systemName: "checkmark").symbolA11y("checkmark").font(.system(size: 7, weight: .heavy)).foregroundStyle(.white)
                    } else {
                        Circle().strokeBorder(k == focus ? theme.day : Color(uiColor: .tertiaryLabel), lineWidth: k == focus ? 2 : 1.5)
                    }
                }
                .frame(width: 14, height: 14)
                .animation(.snappy, value: r.bool("done"))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rows.filter { $0.bool("done") }.count) von \(rows.count) Sätzen erledigt")
    }
}

// MARK: - Einführung nativ: „Dein Plan wird erstellt“ und Ergebnis-Grafik
// Die Web-App liefert die Daten (plangen.js: data-pg), iOS zeichnet und animiert selbst.
// Am Ende der Animation ruft iOS window.pgFinish() auf, dann zeigt die Web-App die Ergebnis-Seite.

struct PlanGenRun: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var start = Date()
    @State private var stage = -1
    @State private var finished = false
    @ObservedObject private var theme = GlowTheme.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Fact: Identifiable { let id: Int; let stage: Int; let text: String }

    private var facts: [Fact] {
        let raw = node.raw["facts"] as? [[Any]] ?? []
        return raw.enumerated().compactMap { i, f in
            guard f.count >= 2, let t = f[1] as? String, !t.isEmpty else { return nil }
            return Fact(id: i, stage: (f[0] as? NSNumber)?.intValue ?? 0, text: t)
        }
    }
    private var stages: [(Double, String)] {
        (node.raw["stages"] as? [[Any]] ?? []).compactMap { s in
            guard s.count >= 2, let l = s[1] as? String else { return nil }
            return ((s[0] as? NSNumber)?.doubleValue ?? 0, l)
        }
    }
    private var subs: [String] { node.strings("subs") }
    private var duration: Double { (node.num("dur") ?? 6200) / 1000 }

    // ungleichmäßiges Tempo wie bei einer echten Berechnung (gleiche Kurve wie im Web)
    private static let keys: [(Double, Double)] = [(0, 0), (0.12, 0.05), (0.3, 0.26), (0.38, 0.29), (0.55, 0.5), (0.63, 0.52), (0.8, 0.74), (0.88, 0.9), (0.95, 0.94), (1, 1)]
    private static func ease(_ t: Double) -> Double {
        for i in 1..<keys.count where t <= keys[i].0 {
            let (x0, y0) = keys[i - 1], (x1, y1) = keys[i]
            let u = (t - x0) / (x1 - x0)
            return y0 + (y1 - y0) * (u * u * (3 - 2 * u))
        }
        return 1
    }

    // Plätze um die Kugel (Prozent der Fläche): lange Texte oben/unten, mittlere in den Ecken, kurze an den Seiten
    private static let spots: [String: [CGPoint]] = [
        "l": [CGPoint(x: 50, y: 3), CGPoint(x: 50, y: 97)],
        "m": [CGPoint(x: 27, y: 12.5), CGPoint(x: 73, y: 12.5), CGPoint(x: 27, y: 87.5), CGPoint(x: 73, y: 87.5),
              CGPoint(x: 19, y: 23), CGPoint(x: 81, y: 23), CGPoint(x: 19, y: 77), CGPoint(x: 81, y: 77)],
        "s": [CGPoint(x: 13, y: 38), CGPoint(x: 87, y: 38), CGPoint(x: 13, y: 62), CGPoint(x: 87, y: 62), CGPoint(x: 13, y: 50), CGPoint(x: 87, y: 50)],
    ]
    private func placed() -> [(Fact, CGPoint)] {
        var used = Set<String>(), out: [(Fact, CGPoint)] = []
        for f in facts {
            let k = f.text.count > 20 ? "l" : f.text.count > 8 ? "m" : "s"
            let order = k == "l" ? ["l"] : k == "m" ? ["m", "l"] : ["s", "m", "l"]
            search: for g in order {
                for (i, p) in (Self.spots[g] ?? []).enumerated() where !used.contains("\(g)\(i)") {
                    used.insert("\(g)\(i)"); out.append((f, p)); break search
                }
            }
        }
        return out
    }

    var body: some View {
        // Nach dem Ende anhalten: sonst rechnet die Ansicht weiter jedes Bild neu
        TimelineView(.animation(paused: finished)) { tl in
            let t = min(1, tl.date.timeIntervalSince(start) / duration)
            let p = Self.ease(t)
            let s = stages.lastIndex { p >= $0.0 } ?? 0
            VStack(spacing: 26) {
                GeometryReader { geo in
                    let w = geo.size.width, h = geo.size.height
                    ZStack {
                        ForEach(placed(), id: \.0.id) { f, pt in
                            let on = f.stage <= s + 1, hot = f.stage == s && t < 1, done = f.stage < s || t >= 1
                            Text(f.text)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .foregroundStyle(hot ? Glow.onInk : Color.primary)
                                .background(hot ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)), in: Capsule())
                                .overlay(Capsule().strokeBorder(hot ? Color.clear : Color.primary.opacity(0.08)))
                                .opacity(!on ? 0.0 : done ? 0.42 : hot ? 1 : 0.9)
                                .blur(radius: on || reduceMotion ? 0 : 6)
                                .scaleEffect(hot && !reduceMotion ? 1.06 : 1)
                                .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.5), value: s)
                                .position(x: w * pt.x / 100, y: h * pt.y / 100)
                        }
                        orb(progress: p, label: s < stages.count ? stages[s].1 : "", date: tl.date)
                            .frame(width: w * 0.52, height: w * 0.52)
                    }
                }
                .aspectRatio(0.92, contentMode: .fit)
                .frame(maxWidth: 380)
                Text(s < subs.count ? subs[s] : "")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 40, alignment: .top)
                    .animation(.easeInOut(duration: 0.25), value: s)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 20)
            .onChange(of: s) { _, v in
                if v != stage { stage = v; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            }
            .onChange(of: t >= 1) { _, end in
                guard end, !finished else { return }
                finished = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { engine.js("window.pgFinish&&pgFinish()") }
            }
        }
        .background(Glow.bg.ignoresSafeArea())
        .onAppear { start = Date() }
    }

    // „Plan wird erstellt“: ruhiger Graphit-Ring, der sich in der Tagesfarbe füllt (HIG-Prüfung 2026-12-14,
    // vorher ein glühender oranger Ball mit Unschärfe, der nicht zur Graphit-Welt passte)
    private func orb(progress p: Double, label: String, date: Date) -> some View {
        ZStack {
            Circle().fill(Color(uiColor: .secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
            Circle().stroke(Glow.ink.opacity(0.12), lineWidth: 10).padding(9)
            Circle().trim(from: 0, to: max(0.001, p))
                .stroke(theme.day, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(9)
            VStack(spacing: 2) {
                Text(label)
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
                (Text("\(Int((p * 100).rounded()))").font(.system(size: 40, weight: .bold, design: .rounded))
                 + Text("%").font(.system(size: 20, weight: .bold, design: .rounded)))
                    .foregroundStyle(Glow.ink).monospacedDigit()
            }
            .padding(.horizontal, 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((p * 100).rounded())) Prozent")
    }
}

// Erwarteter Verlauf auf der Ergebnis-Seite: Kraft steigt bzw. Körpergewicht sinkt, gestrichelt „Ohne Plan“
struct PlanGraph: View {
    let node: UINode
    @State private var reveal: CGFloat = 0
    @ObservedObject private var theme = GlowTheme.shared

    private var down: Bool { node.bool("down") }
    private var weeks: Int { Int(node.num("weeks") ?? 7) }
    private var points: [(Double, Double)] {
        let k = node.num("curve") ?? 1.7
        return (0...24).map { i in
            let t = Double(i) / 24, v = 1 - pow(1 - t, k)
            return (t * Double(weeks), down ? 1 - v : v)
        }
    }
    private var noPlan: [(Double, Double)] {
        let n = node.num("no") ?? 0.1
        return [(0, down ? 1 : 0), (Double(weeks), down ? 1 - n : n)]
    }
    private var a11ySummary: String {
        var parts: [String] = []
        if let st = node.str("start") { parts.append("Start " + st) }
        parts.append("Ziel " + (node.str("end") ?? "") + " nach \(weeks) Wochen")
        let ms: [String] = milestones.map { $0.1 }
        if !ms.isEmpty { parts.append(ms.joined(separator: ", ")) }
        return parts.joined(separator: ". ")
    }
    private var milestones: [(Double, String)] {
        (node.raw["ms"] as? [[Any]] ?? []).compactMap { m in
            guard m.count >= 2, let l = m[1] as? String else { return nil }
            return ((m[0] as? NSNumber)?.doubleValue ?? 0, l)
        }
    }
    private func y(at t: Double) -> Double {
        let k = node.num("curve") ?? 1.7, v = 1 - pow(1 - t, k)
        return down ? 1 - v : v
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(node.str("title") ?? "").font(.headline)
                Spacer()
                Text(node.str("span") ?? "").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                Label { Text("Mit deinem Plan") } icon: { Capsule().fill(theme.day).frame(width: 14, height: 4) }
                Label { Text("Ohne Plan") } icon: { Capsule().stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 14, height: 4) }
            }
            .font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    AreaMark(x: .value("Woche", p.0), yStart: .value("Basis", down ? -0.08 : -0.08), yEnd: .value("Wert", p.1))
                        .foregroundStyle(LinearGradient(colors: [theme.day.opacity(0.28), theme.day.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                }
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Woche", p.0), y: .value("Wert", p.1), series: .value("Linie", "Plan"))
                        .foregroundStyle(theme.day)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
                ForEach(Array(noPlan.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Woche", p.0), y: .value("Wert", p.1), series: .value("Linie", "Ohne"))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
                ForEach(Array(milestones.enumerated()), id: \.offset) { _, m in
                    PointMark(x: .value("Woche", m.0 * Double(weeks)), y: .value("Wert", y(at: m.0)))
                        .symbolSize(60)
                        .foregroundStyle(theme.day)
                        // links vom Punkt, weg von der Kurve: lag sonst auf der Linie bzw. unter „+23 % Kraft“ (KI-Tester 2026-12-23)
                        .annotation(position: down ? .bottomLeading : .topLeading, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            Text(m.1).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                }
                PointMark(x: .value("Woche", Double(weeks)), y: .value("Wert", down ? 0.0 : 1.0))
                    .symbolSize(110)
                    .foregroundStyle(theme.day)
                    .annotation(position: down ? .top : .bottom, alignment: .trailing, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        // Hintergrundfarbe statt Weiß: im Dunkelmodus ist die Tagesfarbe hell (weiß auf weiß, KI-Tester 2026-12-23)
                        Text(node.str("end") ?? "")
                            .font(.caption.weight(.bold)).foregroundStyle(Color(uiColor: .systemBackground))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(theme.day, in: Capsule())
                    }
                if down, let s = node.str("start") {
                    PointMark(x: .value("Woche", 0.0), y: .value("Wert", 1.0))
                        .symbolSize(50).foregroundStyle(theme.day)
                        .annotation(position: .bottom, alignment: .leading, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            Text(s).font(.caption.weight(.semibold))
                        }
                }
            }
            .chartYScale(domain: -0.08...1.15)
            .chartYAxis(.hidden)
            .chartXScale(domain: 0...Double(weeks), range: .plotDimension(startPadding: 6, endPadding: 10))   // Endpunkt nicht am Rand abschneiden
            // VoiceOver las die Achsen-Namen („3 Basis to Werte“, KI-Tester). Stattdessen ein Satz zum Verlauf.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(node.str("title") ?? "Erwarteter Verlauf")
            .accessibilityValue(a11ySummary)
            .chartXAxis {
                AxisMarks(values: [0.0, Double(weeks) / 2, Double(weeks)]) { v in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 4]))
                    AxisValueLabel {
                        let w = v.as(Double.self) ?? 0
                        Text(w == 0 ? "Heute" : "Woche \(Int(w.rounded()))")
                    }
                }
            }
            .frame(height: 180)
            .mask(alignment: .leading) {
                GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) }
            }
            .onAppear { withAnimation(.easeOut(duration: 1.6).delay(0.2)) { reveal = 1 } }
            Text("Schätzung aus deinen Angaben. Die App passt deine Ziele nach jedem Training an.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}

// Zahl, die während der Animation als EIN Text mitzählt (keine Überblendung von zwei Texten)
struct CountText: View, Animatable {
    var value: Double
    let format: (Double) -> String
    init(value: Double, format: @escaping (Double) -> String) { self.value = value; self.format = format }
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(format(value))
            .monospacedDigit()
            .contentTransition(.identity)
            .lineLimit(1)
            .fixedSize()
    }
}

// Mini-Vorschau je Tab für Folie 1 (Home, Fitness, Trends, Plan)
struct TourTabPreview: View {
    let index: Int
    @State private var shown = false

    var body: some View {
        Group {
            switch index {
            case 0: home
            case 1: fitness
            case 2: trends
            default: plan
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.12)) { shown = true } }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 10) {
            TourPills()
            TourDay(done: shown)
        }
        .frame(maxWidth: 240)
    }

    private var fitness: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "dumbbell.fill").symbolA11y("dumbbell.fill").font(.subheadline.weight(.bold)).foregroundStyle(Glow.onInk)
                    .frame(width: 34, height: 34).background(Glow.ink, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Goblet Squat").font(.subheadline.weight(.semibold))
                    Text("3 × 10 · 40 kg").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                ForEach(0..<3) { i in
                    Image(systemName: shown && i < 2 ? "checkmark.circle.fill" : "circle").symbolA11y(shown && i < 2 ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(shown && i < 2 ? Color.green : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
        }
        .frame(maxWidth: 220, alignment: .leading)
    }

    private var trends: some View {
        TourTrend(on: shown).frame(maxWidth: 240)
    }

    private var plan: some View {
        TourPlan(on: shown, compact: true).frame(maxWidth: 250)
    }
}

// Bausteine der Einführung: sehen aus wie die echten Seiten, nur vereinfacht (Beispielwerte)
struct TourPills: View {
    var body: some View {
        HStack(spacing: 6) {
            pill("moon.fill", .indigo, "47")
            pill("heart.fill", .green, "64")
            pill("flame.fill", .orange, "2")
        }
    }
    private func pill(_ sym: String, _ c: Color, _ v: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: sym).symbolA11y(sym).font(.caption.weight(.bold)).foregroundStyle(c)
            Text(v).font(.subheadline.weight(.bold)).monospacedDigit()
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
    }
}

struct TourDay: View {
    let done: Bool
    var body: some View {
        let rows: [(String, String, String)] = [("8:00", "Supplements", "Kreatin, Omega 3"), ("17:30", "Ganzkörper", "6 Übungen"), ("23:00", "Ins Bett", "8 h bis 7:00")]
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                HStack(alignment: .top, spacing: 10) {
                    Text(r.0).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    Image(systemName: done && i == 0 ? "checkmark.circle.fill" : "circle").symbolA11y(done && i == 0 ? "checkmark.circle.fill" : "circle")
                        .font(.caption).foregroundStyle(done && i == 0 ? Glow.ink : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(r.1).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(r.2).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

struct TourTrend: View {
    let on: Bool
    var body: some View {
        let vals: [Double] = [0.18, 0.26, 0.24, 0.38, 0.46, 0.58, 0.78]
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                CountText(value: on ? 6 : 0) { "\(Int($0.rounded())) %" }.font(.system(.title, design: .rounded).weight(.bold))
                Text("stärker als vor 4 Wochen").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            GeometryReader { g in
                let pts = vals.enumerated().map { i, v in
                    CGPoint(x: g.size.width * CGFloat(i) / CGFloat(vals.count - 1), y: g.size.height * (1 - (on ? v : v * 0.3)))
                }
                ZStack(alignment: .topLeading) {
                    Path { p in p.addLines(pts) }
                        .stroke(Glow.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    if let l = pts.last {
                        Circle().fill(Glow.bg).overlay(Circle().stroke(Glow.ink, lineWidth: 3)).frame(width: 12, height: 12).position(l)
                    }
                }
            }
            .frame(height: 90)
        }
    }
}

struct TourPlan: View {
    let on: Bool
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Fett verlieren, Muskeln aufbauen").font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                GeometryReader { g in
                    Capsule().fill(Glow.ink.opacity(0.15)).overlay(alignment: .leading) {
                        Capsule().fill(Glow.ink).frame(width: g.size.width * (on ? 0.23 : 0.05))
                    }
                }
                .frame(height: 5)
                Text("Woche 3 von 13").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array([("Mo", "Ganzkörper", "17:30"), ("Mi", "Oberkörper", "17:30"), ("Fr", "Unterkörper", "18:00")].enumerated()), id: \.offset) { i, r in
                if !compact || i < 2 {
                    HStack(spacing: 10) {
                        Text(r.0).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 24)
                        Text(r.1).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 6)
                        if i == 0 && on {
                            Image(systemName: "checkmark.circle.fill").symbolA11y("checkmark.circle.fill").foregroundStyle(.white, .green)
                        } else {
                            Text(r.2).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Glow.ink)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Glow.ink.opacity(0.12), in: Capsule())
                        }
                    }
                }
            }
        }
    }
}

// MARK: - App-Einführung nativ (statt der Web-Folien in tour.js)

struct GlowrepTour: View {
    let short: Bool
    let done: () -> Void
    @State private var page = 0

    private struct Slide { let title: String; let text: String; let art: Int }
    private let all: [Slide] = [
        Slide(title: "Willkommen bei celado", text: "Vier Bereiche: Home für deinen Tag, Fitness für dein Training, Trends für deine Entwicklung und Plan für Ziele und Trainingsplan.", art: 0),
        // Texte und Bilder passen zur App seit Dezember 2026 (Jonas 2026-12-15): Home „Dein Tag“, Training mit „Satz fertig“,
        // Trends als Satz, Plan mit Ziel-Zeile und Woche
        Slide(title: "Dein Tag auf einen Blick", text: "Oben sagt dir ein Satz, was heute dran ist. Darunter Training, Tagesform, Schlaf, Erholung und Belastung, dazu Supplements und wann du ins Bett solltest.", art: 1),
        Slide(title: "Sätze in Sekunden", text: "Gewicht mit − und + anpassen, „Satz fertig“ tippen, die Pause läuft als Ring von selbst.", art: 2),
        Slide(title: "Fortschritt sehen", text: "Trends sagt dir in einem Satz, ob du stärker wirst. Rhythmus und Vergleich wischst du daneben an.", art: 3),
        Slide(title: "Dein Plan, deine Ziele", text: "Unter Plan steht oben dein Ziel, darunter deine Woche. Tippe ein Training an, um es zu verschieben.", art: 4),
    ]
    private var slides: [Slide] { short ? Array(all.prefix(3)) : all }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Überspringen") { done() }
                    .font(.subheadline.weight(.semibold))
                    .glowStyle(prominent: false)
                    .buttonBorderShape(.capsule)
                    .opacity(page == slides.count - 1 ? 0 : 1)
            }
            .padding(.horizontal, 16).padding(.top, 8)
            TabView(selection: $page) {
                ForEach(Array(slides.enumerated()), id: \.offset) { i, s in
                    VStack(spacing: 26) {
                        TourArt(kind: s.art, active: page == i)
                            .frame(maxWidth: 330)
                            .frame(height: 280)
                        VStack(spacing: 10) {
                            Text(s.title).font(.title.bold()).multilineTextAlignment(.center)
                            Text(s.text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: 400)
                    }
                    .padding(.horizontal, 24)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 7) {
                ForEach(slides.indices, id: \.self) { i in
                    Capsule().fill(i == page ? Glow.ink : Color.secondary.opacity(0.3))
                        .frame(width: i == page ? 20 : 7, height: 7)
                }
            }
            .animation(.spring(duration: 0.3), value: page)
            .padding(.bottom, 18)
            Button {
                if page < slides.count - 1 { withAnimation { page += 1 } } else { done() }
            } label: {
                Text(page == slides.count - 1 ? "Los geht’s" : "Weiter").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 30)
            }
            .glowStyle(prominent: true)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .frame(maxWidth: 400)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .background(Glow.bg.ignoresSafeArea())
        .onChange(of: page) { _, _ in UISelectionFeedbackGenerator().selectionChanged() }
    }
}

// Kleine bewegte Bilder für die Folien.
// Kein repeatForever mehr: ein Task schaltet die Zustände einzeln um, und Zahlen zählen
// als EIN Text hoch (CountText), damit nie alte und neue Ziffern übereinander stehen.
struct TourArt: View {
    let kind: Int
    let active: Bool
    @State private var on = false
    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tabNS

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
            content.padding(20)
        }
        .task(id: active) { await run() }
    }

    private func run() async {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { on = false; step = 0 }
        guard active else { return }
        // Bewegung reduzieren: Endzustand ruhig zeigen, keine Endlosschleife (HIG accessibility.md › Cognitive)
        if reduceMotion { withTransaction(t) { on = true }; return }
        if kind == 0 {
            // Home -> Fitness -> Trends -> Plan, dann wieder von vorn
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.4))
                if Task.isCancelled { break }
                withAnimation(.smooth(duration: 0.45)) { step = (step + 1) % 4 }
            }
        } else {
            try? await Task.sleep(for: .seconds(0.25))
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 1.4)) { on.toggle() }
                try? await Task.sleep(for: .seconds(on ? 2.4 : 1.8))
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case 0: tabs
        case 1:
            VStack(alignment: .leading, spacing: 14) {
                TourPills()
                TourDay(done: on)
            }
        case 2: sets
        case 3: TourTrend(on: on)
        default: TourPlan(on: on)
        }
    }

    // Folie 1: oben die Grafik des Bereichs, unten die Leiste, nur der aktive Tab hervorgehoben
    private var tabs: some View {
        let t = GlowrepTabBarController.nativeTabs
        let cur = min(step, t.count - 1)
        return VStack(spacing: 16) {
            ZStack {
                TourTabPreview(index: cur)
                    .id(cur)
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 150)
            .clipped()
            HStack(spacing: 0) {
                ForEach(Array(t.enumerated()), id: \.offset) { i, tab in
                    let sel = i == cur
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol).symbolA11y(tab.symbol).font(.system(size: 18))
                            .symbolEffect(.bounce, value: sel)
                        Text(tab.title).font(.system(size: 10, weight: sel ? .semibold : .medium))
                    }
                    .foregroundStyle(sel ? Glow.ink : Color.secondary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background {
                        if sel {
                            Capsule().fill(Glow.ink.opacity(0.1))
                                .matchedGeometryEffect(id: "tabSel", in: tabNS)
                        }
                    }
                }
            }
            .padding(4)
            .background(.regularMaterial, in: Capsule())
        }
    }

    private var sets: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "minus").symbolA11y("minus").font(.title3.weight(.bold)).frame(width: 44, height: 44)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                Spacer()
                VStack(spacing: 2) {
                    Text("Gewicht · Schritt 2,5").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    CountText(value: on ? 42.5 : 40) { v in
                        let r = (v * 2).rounded() / 2
                        return r == r.rounded(.down) ? "\(Int(r)) kg" : "\(Int(r)),5 kg"
                    }
                    .font(.system(.title, design: .rounded).weight(.bold))
                }
                Spacer()
                Image(systemName: "plus").symbolA11y("plus").font(.title3.weight(.bold)).foregroundStyle(Glow.onInk).frame(width: 44, height: 44)
                    .background(Glow.ink, in: Circle())
                    .scaleEffect(on ? 1 : 0.92)
            }
            HStack(spacing: 14) {
                ZStack {
                    // Pause als Ring in Graphit/Nebelblau (Orange heißt in celado nur Belastung)
                    Circle().stroke(Glow.ink.opacity(0.15), lineWidth: 7)
                    Circle().trim(from: 0, to: on ? 0.95 : 0.1).stroke(Glow.ink, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                    CountText(value: on ? 90 : 5) { "\(Int($0.rounded()))" }.font(.caption.weight(.bold)).monospacedDigit()
                }
                .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Satz 3 von 3").font(.subheadline.weight(.semibold))   // zwei Sätze sind im Bild schon abgehakt (KI-Tester)
                    HStack(spacing: 8) {
                        ForEach(0..<3) { i in
                            Image(systemName: (i == 0 || (on && i == 1)) ? "checkmark.circle.fill" : "circle").symbolA11y((i == 0 || (on && i == 1)) ? "checkmark.circle.fill" : "circle")
                                .font(.title2).foregroundStyle((i == 0 || (on && i == 1)) ? Color.green : Color.secondary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                }
                Spacer()
            }
        }
    }
}


// Puls bei dieser Übung (Jonas 2026-12-16, Bild 2: „veraltet“): heute ein Balken pro Satz, die wachsen beim Öffnen,
// darunter die letzten Male als ruhige Linie und ein Satz dazu. Herz schlägt leise, Farben ruhig (nur das Herz rot).
struct HrExerciseCard: View {
    let node: UINode
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var today: [Int] { (node.raw["today"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue } }
    private var rec: [Int?] { (node.raw["rec"] as? [Any] ?? []).map { ($0 as? NSNumber)?.intValue } }
    private var hist: [UINode] { node.list("hist") }

    var body: some View {
        let all = today + hist.compactMap { $0.num("hr").map(Int.init) }
        let lo = Double((all.min() ?? 100) - 12), hi = Double((all.max() ?? 160) + 6)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text("Puls").font(.headline)
                } icon: {
                    Image(systemName: "heart.fill").symbolA11y("heart.fill").foregroundStyle(.red)
                        .symbolEffect(.pulse, options: .repeating, isActive: !reduce)
                }
                Spacer()
                if !today.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(today.reduce(0, +) / today.count)").scaledFont(size: 28, weight: .bold, design: .rounded).monospacedDigit()
                        Text("Ø heute").font(.footnote).foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            if !today.isEmpty {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(Array(today.enumerated()), id: \.offset) { i, hr in
                        VStack(spacing: 6) {
                            Text("\(hr)").font(.footnote.weight(.semibold)).monospacedDigit()
                            Capsule()
                                .fill(Glow.ink.gradient)
                                .frame(width: 26, height: shown ? max(14, 84 * (Double(hr) - lo) / max(1, hi - lo)) : 6)
                                .animation(reduce ? nil : .spring(duration: 0.7, bounce: 0.25).delay(Double(i) * 0.08), value: shown)
                            Text("Satz \(i + 1)").font(.caption2).foregroundStyle(.secondary).fixedSize()
                            if i < rec.count, let r = rec[i] {
                                Text("−\(r)").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Satz \(i + 1): Puls \(hr)" + (i < rec.count && rec[i] != nil ? ", Erholung minus \(rec[i]!) in einer Minute" : ""))
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 140, alignment: .bottom)
            }
            if hist.count >= 2 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Letzte Male").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    HrLine(values: hist.compactMap { $0.num("hr") }, lo: lo, hi: hi, shown: shown)
                        .frame(height: 54)
                    HStack {
                        Text(hist.first?.str("d") ?? "").fixedSize()
                        Spacer()
                        Text(hist.last?.str("d") ?? "").fixedSize()
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Puls der letzten Male: " + hist.compactMap { n in n.num("hr").map { "\(n.str("d") ?? "") \(Int($0))" } }.joined(separator: ", "))
            } else if let h = hist.first, let hr = h.num("hr") {
                HStack {
                    Text(h.str("d") ?? "").font(.subheadline.weight(.semibold))
                    if let l = h.str("load"), !l.isEmpty { Text(l).font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    Text("\(Int(hr))").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            if let ins = node.str("ins"), !ins.isEmpty {
                Text(ins).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onAppear { shown = true }
    }
}

private struct HrLine: View {
    let values: [Double]
    let lo: Double, hi: Double
    let shown: Bool
    var body: some View {
        GeometryReader { g in
            let pts: [CGPoint] = values.enumerated().map { i, v in
                CGPoint(x: values.count > 1 ? 5 + (g.size.width - 10) * CGFloat(i) / CGFloat(values.count - 1) : g.size.width / 2,
                        y: 5 + (g.size.height - 10) * (1 - CGFloat((v - lo) / max(1, hi - lo))))
            }
            ZStack {
                Path { p in
                    guard let f = pts.first else { return }
                    p.move(to: f); pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .trim(from: 0, to: shown ? 1 : 0)
                .stroke(Glow.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .animation(.easeOut(duration: 0.9), value: shown)
                ForEach(Array(pts.enumerated()), id: \.offset) { i, pt in
                    Circle().fill(i == pts.count - 1 ? Glow.ink : Color(uiColor: .secondarySystemGroupedBackground))
                        .overlay(Circle().strokeBorder(Glow.ink, lineWidth: 2))
                        .frame(width: 9, height: 9).position(pt)
                        .opacity(shown ? 1 : 0)
                        .animation(.easeOut.delay(0.9 * Double(i) / Double(max(1, pts.count - 1))), value: shown)
                }
            }
        }
    }
}

// „Training beenden?“ aus der Mini-Leiste. Eigener Modifier, damit der Body oben für Xcode 26 (KI-Tester-Build) prüfbar bleibt.
private struct EndWorkoutDialog: ViewModifier {
    @ObservedObject var engine: GlowrepEngine
    func body(content: Content) -> some View {
            content.confirmationDialog("Training beenden?", isPresented: Binding(get: { engine.askEnd != nil }, set: { if !$0 { engine.askEnd = nil } }), titleVisibility: .visible) {
                let sets = engine.askEnd?.sets ?? false
                Button(sets ? "Beenden und speichern" : "Training beenden", role: sets ? ButtonRole?.none : ButtonRole.destructive) {
                    let a = engine.askEnd?.action ?? "live:end"; engine.askEnd = nil; engine.tap(a)
                }
                Button("Weiter trainieren", role: .cancel) { engine.askEnd = nil }
            } message: {
                Text((engine.askEnd?.sets ?? false) ? "Deine erledigten Sätze werden gespeichert." : "Du hast noch keinen Satz gemacht. Das Training wird nicht gespeichert.")
            }
    }
}
