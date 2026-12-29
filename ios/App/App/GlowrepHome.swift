import SwiftUI
import UIKit
import Charts

// Startseite „Home“: Datum, Coach-Satz (GlowrepNow.swift) und Kacheln (GlowrepHomeTiles.swift). Rechnen: GlowrepCoach.swift.
// Dazu der runde Initialen-Button oben rechts, der zu den Einstellungen führt.

enum CoachKind: String, Hashable, CaseIterable {
    case sleep, recovery, strain
    var title: String { self == .sleep ? "Schlaf" : self == .recovery ? "Erholung" : "Belastung" }
    // Form statt nur Farbe, damit die drei Werte auch ohne Farbsehen unterscheidbar sind (Bedienungshilfen)
    var symbol: String { self == .sleep ? "moon.fill" : self == .recovery ? "heart.fill" : "flame.fill" }
}

// MARK: - Farben der Ringe

enum CoachColors {
    // Erste Farbe heller (Verläufe), letzte = Farbe des Werts
    static func colors(_ kind: CoachKind, _ value: Int?) -> [Color] {
        switch kind {
        case .sleep: return [both(0x9A93F0, 0xB4AFFF), both(0x6A62DC, 0x8F88FF)]
        case .strain: return [both(0xF0B066, 0xFFC26E), both(0xE08A2A, 0xFF9F2E)]
        case .recovery: return [both(0x7CC79A, 0x7FD3A2), both(0x35A060, 0x3DAE6E)]
        }
    }
    private static func both(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { t in
            let v: UInt32 = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
    static func tone(_ t: Int) -> Color { t > 0 ? GlowTone.good.textColor : t < 0 ? GlowTone.mid.textColor : Glow.sub }
}


// MARK: - Initialen-Button (oben rechts, schwebend wie Glas)

enum GlowrepUser {
    static let key = "glowrep.userName"
    static var name: String { UserDefaults.standard.string(forKey: key) ?? "" }
    static var initials: String { initials(of: name) }
    static func initials(of name: String) -> String {
        let parts = name.split(whereSeparator: { $0 == " " || $0 == "-" }).prefix(2)
        let s = parts.compactMap { $0.first.map { String($0).uppercased() } }.joined()
        return s.isEmpty ? "" : s
    }
    // Name aus der Begrüßung der Web-App („Hallo, Ado“) merken
    static func learn(from greet: String?) {
        guard let g = greet, let comma = g.firstIndex(of: ",") else { return }
        let n = g[g.index(after: comma)...].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "!.?"))
        if !n.isEmpty, n.count < 40, n != name { UserDefaults.standard.set(n, forKey: key) }
    }
}

struct InitialsButton: View {
    var size: CGFloat = 40
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(GlowrepUser.key) var name = ""
    var body: some View {
        let ini = GlowrepUser.initials(of: name)
        Button { engine.openSettings() } label: {
            ZStack {
                if ini.isEmpty {
                    Image(systemName: "person.fill").symbolA11y("person.fill").font(.system(size: size * 0.42, weight: .semibold))
                } else {
                    Text(ini).font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(Glow.ink)
            .frame(width: size, height: size)
            .modifier(GlassCircle())
            .tapArea(max(0, (44 - size) / 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Einstellungen")
    }
}

struct GlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }
    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 6, x: 0, y: 3)
    }
}

// MARK: - Home

struct HomeScreen: View {
    @AppStorage(HealthPrimer.laterKey) private var primerLater = false
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @StateObject private var train = HomeTraining()
    @StateObject private var supps = HomeSupps()
    @StateObject private var week = HomeWeek()
    @AppStorage(GlowrepUser.key) private var name = ""
    @StateObject private var now = NowState()
    @State private var top: NowTop?
    @State private var scrolled: CGFloat = 0      // wie weit Home nach oben geschoben ist (für den Kopf)
    @State private var visit = 0                  // jeder Besuch spielt die Animationen neu ab
    @State private var loadedOnce = false         // Plan, Supplemente, Woche einmal geladen
    @State private var waited = false             // Höchstwartezeit vorbei
    // Satz erst zeigen, wenn die Daten da sind (Jonas 2026-12-20: der Satz wechselte kurz nach dem Öffnen)
    private var homeReady: Bool { waited || (loadedOnce && (coach.today != nil || !coach.loading || !coach.available)) }
    @State private var calendar = false
    @State private var route: HealthRoute?
    // Aufgeklappt (iPhone Duo quer): Detailseite rechts neben Home, anfangs Erholung
    @Environment(\.wideLayout) private var wide
    @Environment(\.barRoom) private var barRoom
    @State private var wideKind: CoachKind = .recovery
    @State private var wideDay: String?
    @AppStorage("glowrep.calendar.kind") private var calKind = CoachKind.recovery.rawValue
    @Environment(\.glowZoom) private var zoom    // dieselbe Quelle wie die Kacheln (MainTabs), sonst fände der Zoom sie nicht

    private var greet: UINode? {
        NodePrune.find(engine.screen(for: "today")?.list("nodes") ?? []) { $0.t == "greet" }
    }

    private var hello: String {
        let h = Calendar.current.component(.hour, from: Date())
        // nachts (22–4 Uhr) „Gute Nacht“ statt „Guten Morgen“ um 2:51 (Jonas 2026-12-09)
        let base = h < 4 || h >= 22 ? "Gute Nacht" : h < 11 ? "Guten Morgen" : h < 18 ? "Hallo" : "Guten Abend"
        let n = name.split(separator: " ").first.map(String.init) ?? ""
        return n.isEmpty ? base : "\(base), \(n)"
    }

    private static let longDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE, d. MMMM"
        return f
    }()
    private static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d. MMM"
        return f
    }()

    private var dateLine: String { Self.longDate.string(from: Date()) }

    private var dateShort: String { Self.shortDate.string(from: Date()) }

    var body: some View {
        WideSplit(wide: wide) { homeStack } right: {
            WidePane { ScoreDetail(kind: wideKind, day: wideDay ?? coach.today?.carryDay).environmentObject(engine) }
                .id("\(wideKind.rawValue)-\(wideDay ?? "")")
        }
        .onChange(of: route) { _, r in
            // Kalender: aufgeklappt rechts zeigen statt als neue Seite
            if wide, let r { wideKind = r.kind; wideDay = r.day; route = nil }
        }
    }

    private var homeStack: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Datum und Profil verwischen beim Scrollen, während die Zeile darunter zum Kopf wird
                    header
                        .opacity(1 - collapse)
                        .blur(radius: 6 * collapse)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .scrollView).minY } action: { y in
                            // Nur 0…60 pt zählen (darüber ist der Kopf ganz verwischt), auf halbe Punkte gerundet:
                            // sonst rechnet ganz Home bei jedem Scroll-Bild neu
                            let v = min(60, max(0, (-y * 2).rounded() / 2))
                            if v != scrolled { scrolled = v }
                        }
                    // „Jetzt dran“ (Jonas 2026-12-15): oben die eine Sache, die jetzt dran ist, als Satz mit Knopf,
                    // darunter die Kacheln (GlowrepHomeTiles.swift). Neuer Besuch = neue id, damit die Animationen wieder laufen.
                    // Hinweis nur, wenn ein Training heute oder morgen mit einem Kalendertermin kollidiert (Jonas 2026-12-16)
                    ClashBanner()
                    NowHome(train: train, supps: supps, week: week, state: now, ready: homeReady) { v in top = v }
                        .id(visit)
                    // Darunter nur, was eine Eingabe braucht. Werte, Rhythmus und Tipps gehören nach Trends.
                    // Während Home nach der Nacht ohne Uhr fragt, kommt das Befinden dort als dritte Frage
                    let asking = top.map { $0.kind == .sleepAsk } ?? (coach.today?.askNight == true)
                    if let t = coach.today, !asking { FeelRow(t: t, week: week) }
                    // Nacht fehlt noch: bleibt bis Mitternacht stehen, auch wenn Studio oder Training die Frage verdrängt
                    if coach.today?.nightMissing == true, !asking { NightMissingRow(day: HealthDay.today) }
                    // Schlaf heute von Hand geschätzt: ruhige Zeile mit „Ändern“ (Jonas 2026-12-20)
                    if coach.today?.sleep.estimated == true, coach.today?.carryDay == nil, CoachManual.get(HealthDay.today) != nil {
                        NightEstimatedRow(day: HealthDay.today)
                    }
                    if week.showCheck { SundayCheckCard(week: week) }
                    if week.showReview { WeekReviewRow(week: week) }
                    // Supplemente stehen als Zeile unter den Kacheln und werden dort abgehakt (Jonas 2026-12-15: keine doppelte Karte)
                    if !coach.available {
                        HomeCard { Text("Apple Health gibt es auf diesem Gerät nicht.").foregroundStyle(Glow.sub) }
                    } else if coach.today == nil && !coach.loading && !primerLater && (train.trained || !train.loaded) {
                        HealthPrimer()
                    }
                }
                .padding(.horizontal, 16)
                // die schwebende Tab-Leiste verdeckt sonst die letzte Karte (KI-Tester), im Training auch die Live-Leiste darüber
                .padding(.bottom, max(90, barRoom + 24))
            }
            .morphScroll([MorphHead.home])
            .readableWidth()
            // Beim Scrollen wird aus Datum und Strichen ein schmaler Kopf mit Marke, Moment und Strichen (Jonas 2026-12-15, Bild 2)
            // Statt eingeblendeter Leiste wird die Zeile mit Moment und Werten selbst zum Kopf (Jonas 2026-12-19)
            .overlay(alignment: .top) {
                if let top {
                    MorphLayer(head: MorphHead.home, mode: .fromRest(48), pin: 2) { p in
                        // Oben stehen Datum und Woche; erst beim Scrollen werden daraus Moment und Werte
                        HomeHeadRow(label: top.label)
                            .padding(.vertical, 6 * p)
                            .opacity(min(1, p * 2))
                            .accessibilityHidden(p < 0.5)
                    }
                }
            }
            .background(Glow.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await coach.load(force: true); await train.load(engine, force: true); await supps.load(engine); await now.load(engine) }
            .navigationDestination(for: CoachKind.self) { kind in
                ScoreDetail(kind: kind, day: coach.today?.carryDay).environmentObject(engine)
                    .zoomTarget("ring-\(kind)", in: zoom)
            }
            .navigationDestination(item: wide ? Binding<HealthRoute?>.constant(nil) : $route) { r in
                ScoreDetail(kind: r.kind, day: r.day).environmentObject(engine)
            }
            .modifier(SportPages())
            .modifier(HomeTrendPages())
            .modifier(StudioHere())
            .environment(\.openCoach, wide ? { (k: CoachKind) in wideKind = k; wideDay = nil } : nil)
            .sheet(isPresented: $calendar) {
                HealthCalendar(kind: CoachKind(rawValue: calKind) ?? .recovery, selected: HealthDay.today) { k, d in
                    route = HealthRoute(kind: k, day: d)
                }
            }
        }
        .task { await coach.loadIfNeeded() }
        .task(id: engine.ready) { if engine.ready { engine.watchTour(); GlowrepStage.shared.engine = engine; GlowrepStage.shared.preload(); await train.load(engine); await supps.load(engine); await week.load(engine); await now.load(engine); loadedOnce = true; await NowNotes.schedule(engine, force: true); try? await Task.sleep(for: .seconds(4)); await GlowrepHealth.shared.syncWeights(engine) } }
        .onAppear { GlowrepUser.learn(from: greet?.str("title")); NowPhrase.shared.newVisit(); visit += 1
            // Zurück auf Home (z. B. nach dem Training in Fitness): Stand frisch holen. Was sich änderte, während Home nicht zu sehen
            // war, und danach wieder gleich ist (Blatt auf und zu), meldet onChange nicht.
            if loadedOnce { Task { await train.load(engine, force: true); await week.load(engine); await now.load(engine) } }
        }
        // Spätestens nach 2,5 s zeigen, auch wenn Health noch lädt
        .task { try? await Task.sleep(for: .seconds(2.5)); waited = true }
        .onChange(of: coach.today?.updated) { _, _ in
            SleepPlan.refresh()
            if engine.ready { Task { await train.load(engine, force: true) } }   // neue Tour aus Health: Vorschlag sofort neu
        }
        .onChange(of: greet?.str("title")) { _, v in GlowrepUser.learn(from: v) }
        // Blatt zu (Einrichtung, Ziel-Assistent, Plan bearbeitet): Plan und Rhythmus sofort neu laden.
        // Sonst zeigte Home nach dem Einrichten bis zum Neustart den alten Plan (KI-Tester 2026-12-13).
        .onChange(of: engine.sheet == nil) { _, closed in
            if closed { Task { await train.load(engine, force: true); await week.load(engine); await now.load(engine) } }
        }
        .onChange(of: engine.dataRev) { _, _ in
            Task { await train.load(engine, force: true); await supps.load(engine); await week.load(engine); await now.load(engine); await NowNotes.schedule(engine, force: true) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            // Neuer Besuch: Satz neu einblenden statt sichtbar umzuschreiben
            NowPhrase.shared.newVisit(); visit += 1
            Task { await coach.loadIfNeeded(); await train.load(engine); await supps.load(engine); await week.load(engine); await now.load(engine); await NowNotes.schedule(engine) }
            // Neue Messung der Waage aus Apple Health übernehmen (aktuelles Gewicht für Plan und Trends)
            Task { try? await Task.sleep(for: .seconds(2)); await GlowrepHealth.shared.syncWeights(engine) }
        }
        // Läuft die App, rechnet Home alle 5 Minuten neu (Energie sinkt mit der Zeit), neue Health-Daten kommen sofort
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                await coach.loadIfNeeded()
                await train.load(engine)
            }
        }
        // Fürs Studio im Hintergrund merken, was heute ansteht
        .onChange(of: "\(train.dayKey ?? "")|\(train.started != nil)|\(train.finished != nil)") { _, _ in NowState.mirror(train) }
    }

    // 0 oben, 1 sobald Datum und Striche unter dem Rand verschwunden sind
    private var collapse: CGFloat { min(1, max(0, (scrolled - 4) / 48)) }

    // Kopf: Datum (Kalender), darunter die Woche im Plan oder die laufende Ausnahme, rechts die Einstellungen
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                // Große Schrift: lieber „14. Dez.“ ganz als „Montag, 14. D…“ abgeschnitten (KI-Tester)
                ViewThatFits(in: .horizontal) {
                    DateChevron(text: dateLine, font: .headline, tint: .primary) { calendar = true }.fixedSize()
                    DateChevron(text: dateShort, font: .headline, tint: .primary) { calendar = true }.fixedSize()
                }
                if let sub = train.phase?.active == true ? train.phase?.badge : train.dayOne ? "Dein erster Tag" : now.weekLine {
                    Text(sub).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            InitialsButton()
        }
        .padding(.top, 2)
        .padding(.horizontal, 4)
        .background(alignment: .top) { Color.clear.frame(height: 32).morphSource(MorphHead.home) }
    }
}

struct HomeCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
    }
}

struct HomeSectionTitle: View {
    let text: String
    var body: some View {
        // Satzanfang groß wie in Health/Fitness (HIG-Prüfung 2026-12-14: Versalien nur noch nirgends)
        Text(text).font(.title3.weight(.semibold)).foregroundStyle(.primary).padding(.horizontal, 6).padding(.top, 14)
    }
}

// MARK: - Einstellungen (hinter dem Initialen-Button)

// Bausteine der Web-App durchsuchen und ausdünnen (Karten und Abschnitte haben ihre Kinder unter "items")
enum NodePrune {
    // Allgemeine Einstellungen, die von „Plan“ in die Einstellungen umziehen
    static let settingTitles: Set<String> = ["Kalender", "Pausen-Ton", "Daten & Backup", "App-Einführung", "Apple Health"]
    static func isSetting(_ n: UINode) -> Bool { n.t == "row" && settingTitles.contains(n.str("title") ?? "") }

    static func prune(_ nodes: [UINode], drop: (UINode) -> Bool) -> [UINode] {
        nodes.compactMap { n in
            if drop(n) { return nil }
            guard let items = n.raw["items"] as? [[String: Any]], !items.isEmpty else { return n }
            let kept = prune(items.map(UINode.init), drop: drop)
            if kept.isEmpty { return nil }
            return n.with(["items": kept.map(\.raw)])
        }
    }

    // Kommt einer der Texte irgendwo in diesem Baustein vor?
    static func mentions(_ n: UINode, _ texts: [String]) -> Bool {
        guard let d = safeJSONData(n.raw), let s = String(data: d, encoding: .utf8) else { return false }
        return texts.contains { s.contains($0) }
    }

    static func find(_ nodes: [UINode], _ match: (UINode) -> Bool) -> UINode? {
        for n in nodes {
            if match(n) { return n }
            if let hit = find(n.list("items"), match) { return hit }
        }
        return nil
    }

    static func collect(_ nodes: [UINode], _ match: (UINode) -> Bool) -> [UINode] {
        var out: [UINode] = []
        for n in nodes {
            if match(n) { out.append(n) } else { out.append(contentsOf: collect(n.list("items"), match)) }
        }
        return out
    }
}

// MARK: - Training aus der Web-App (dieselben Daten wie im Fitness-Tab)

struct HomeExercise: Identifiable {
    let id = UUID()
    let name: String
    let dose: String
    var cut = false   // Tages-Anpassung: ein Satz weniger
}

// Eigene Sportart des Tages (Padel, Fußball …) aus dem Plan
struct HomeAct: Identifiable {
    let id = UUID()
    let name: String
    let sport: String
    let minutes: Int
    let intensity: Int   // 1 locker, 2 intensiv, 3 High Intensity
    let done: Bool
    var time: String? = nil   // eigene Uhrzeit (Kalender cal.t['a:<id>']), sonst „–“ auf Home
    var symbol: String { Self.icon(sport) }
    static func icon(_ sport: String) -> String {
        switch sport {
        case "padel", "tennis": return "tennis.racket"
        case "fussball": return "figure.soccer"
        case "joggen": return "figure.run"
        case "rad": return "figure.outdoor.cycle"
        case "schwimmen": return "figure.pool.swim"
        case "basketball": return "figure.basketball"
        case "yoga": return "figure.yoga"
        case "spazieren": return "figure.walk"
        case "wandern": return "figure.hiking"
        case "klettern": return "figure.climbing"
        case "tanzen": return "figure.dance"
        case "rudern": return "figure.rower"
        case "kampfsport": return "figure.kickboxing"
        case "ski": return "figure.skiing.downhill"
        case "hiit": return "figure.highintensity.intervaltraining"
        default: return "figure.mixed.cardio"
        }
    }
}

@MainActor
final class HomeTraining: ObservableObject {
    @Published var acts: [HomeAct] = []
    @Published var dayKey: String?
    @Published var title: String?
    @Published var exercises: [HomeExercise] = []
    @Published var muscles: [String: Double] = [:]   // Muskelgruppen des Trainings heute (Sätze, Hilfsmuskeln halb)
    @Published var gear = false         // mindestens die halbe Einheit mit Gewicht oder Gerät
    @Published var minutes: Int?        // geschätzte Dauer, wie in Fitness
    @Published var time: String?        // geplante Uhrzeit aus den Kalender-Einstellungen
    @Published var timeSet = false      // Uhrzeit selbst gewählt. Sonst ist es der Standardwert und wird nicht angezeigt
    @Published var atHome = false       // Plan für zuhause oder draußen: keine Frage nach dem Studio
    var shownTime: String? { timeSet ? time : nil }
    @Published var started: Date?
    @Published var finished: Date?
    // Training morgen (für die Abend-Karte „Bereit machen fürs Bett“)
    @Published var nextKey: String?
    @Published var nextTitle: String?
    @Published var nextActs: [String] = []   // eigene Sportarten morgen (Yoga, Padel …)
    @Published var adj: Int?            // übernommene Tages-Anpassung (0 leichter, 2 steigern)
    @Published var tour: TourHint?      // müde Muskeln nach einer Tour: Vorschlag für heute (GlowrepTour.swift)
    @Published var phase: PhaseState?   // „Alltag anders?“: Urlaub, krank … (GlowrepPhase.swift)
    @Published var back: Int?           // erster Trainingstag danach: Tage ohne Krafttraining, dann leichter anfangen anbieten
    @Published var eased = false        // deshalb schon leichter gestellt
    @Published var flow: DayFlow?       // Reihenfolge des Tages: erst Ski, dann Training (GlowrepFlow.swift)
    @Published var closed: DayFlow?     // alles Geplante von heute ist geschafft: die abgehakten Punkte
    @Published var tomorrow: NextDay?   // Ausblick auf morgen
    @Published var tomorrowPicture: HomeTodayInfo.Picture = .sculpture(.ganz)
    @Published var day: DayFlow?        // alles von heute für die Achse „Dein Tag“
    @Published var left = false         // heute wurde etwas weggelassen: Weg zum Zurückholen zeigen
    // „Ganzkörper“ statt „Ganzkörper ohne Geräte“ (Jonas 2026-12-25)
    var name: String? { title.map { $0.replacingOccurrences(of: " ohne Geräte", with: "") + (adj == 4 ? ", kurz" : "") } }
    @Published var mini = false         // „Nur 10 Minuten“ geht heute (GlowrepMini.swift)
    @Published var dayOne = false       // heute beginnt der Plan, noch kein Training gemacht
    @Published var sportLine = ""       // „Fußball am Mittwoch und Sonntag“ für den ersten Tag
    @Published var loaded = false
    @Published var trained = false      // schon einmal trainiert: erst danach fragt Home nach dem Studio
    var part: HomeTodayInfo.Picture { HomeSculpture.pick(muscles).training(gear: gear) }
    @Published var atGym = false        // „Fitnessstudio“ gewählt: nur noch fragen, ob celado es sich merken soll
    private var loadedAt = Date.distantPast

    func load(_ engine: GlowrepEngine, force: Bool = false) async {
        guard force || Date().timeIntervalSince(loadedAt) > 20 else { return }
        loadedAt = Date()
        await SportPrefs.shared.load(engine)
        await TourBridge.push(engine)
        let hint = TourHint(await engine.json("GW_ENDUR.today()") as? [String: Any])
        if hint != tour { tour = hint }
        eased = await engine.json("GW_ENDUR.eased()") as? Bool ?? false
        let js = """
        (function(){try{
          var cd=today(),k=dayKeyFor(cd),d=DAYS[k],c=calTimes(),wd=new Date(cd+'T12:00').getDay(),s=d?S.sessions[sidFor(cd,k)]:null;
          var tm=parseISO(cd);tm.setDate(tm.getDate()+1);var td=iso(tm),tk=dayKeyFor(td),tD=DAYS[tk],twd=tm.getDay();
          var items=d?dayOrder(k,cd,s).filter(function(x){return !isSkipped(s,x);}).map(function(x){return itemFor(k,x,cd);}).filter(function(i){return i&&i.type!=='cardio'&&EX[i.ex];}).map(function(i){return {n:EX[i.ex].n,d:i.sets+' × '+i.reps,a:i.adj?1:0};}):[];
          var da=d?dayAdj(cd,k):null,mus={},gn=0,gw=0;
          if(d)dayOrder(k,cd,s).filter(function(x){return !isSkipped(s,x);}).map(function(x){return itemFor(k,x,cd);}).forEach(function(i){
            var pm=i&&i.type!=='cardio'&&EX[i.ex]&&musOf(i.ex);if(!pm)return;gn++;if((i.type||VT[i.ex]||'w')==='w')gw++;
            [[pm[0],1],[pm[1],.5]].forEach(function(q){(q[0]||[]).forEach(function(g){mus[g]=(mus[g]||0)+q[1]*(+i.sets||1);});});});
          return JSON.stringify({key:d?k:null,title:d?dayName(k,cd):null,phase:GW_PHASE.state(),flow:GW_FLOW.today(),closed:GW_FLOW.closed(),day:GW_FLOW.day(),tom:GW_FLOW.next(),left:GW_FLOW.edit().off.length>0,back:GW_PHASE.back(),mini:GW_MINI.can(),items:items,mus:mus,gear:gn>0&&gw*2>=gn,min:d?min5(mins(dayDur(k,cd).total)):null,name:userName(),time:(window.calT&&calT('k:'+k))||((wd===0||wd===6)?c.we:c.wk),timeSet:!!((S.profile.ovt||{})[cd]||(window.calT&&calT('k:'+k))||(S.profile.cal||{})[(wd===0||wd===6)?'we':'wk']),home:!!(S.profile.bk&&S.profile.bk.place&&S.profile.bk.place!=='gym'),gym:!!(S.profile.bk&&S.profile.bk.place==='gym'),
            started:s&&s.started||0,finished:s&&s.finished||0,adj:da?da.lvl:null,
            next:tD?{key:tk,title:dayName(tk,td),time:(window.calT&&calT('k:'+tk))||((twd===0||twd===6)?c.we:c.wk)}:null,
            yoga:!d&&k==='Y'?{done:Object.values(S.sessions).some(function(x){return x&&x.date===cd&&x.yoga;})}:null,
            trained:trSessions('2000-01-01',cd).length>0,dayOne:planFrom()===cd,sportLine:GW_SPORTS.line(),nextActs:(!tD&&tk==='Y'?['Yoga']:[]).concat(actsFor(td).map(actName)),
            acts:actsFor(cd).map(function(a){return {n:actName(a),sp:a.sp,min:+a.min||60,int:+a.int||1,done:actDone(cd,a.id),t:calT('a:'+a.id)};})});
        }catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let data = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        dayKey = o["key"] as? String
        title = o["title"] as? String
        // Name aus dem Profil direkt übernehmen (Einstellungen zeigten nach der Einführung „?“, KI-Tester renate)
        if let n = (o["name"] as? String)?.trimmingCharacters(in: .whitespaces), !n.isEmpty, n != GlowrepUser.name {
            UserDefaults.standard.set(n, forKey: GlowrepUser.key)
        }
        phase = PhaseState(o["phase"])
        let order = DayFlow(o["flow"])
        if order != flow { flow = order }
        let ready = DayFlow(day: o["closed"])
        if ready != closed { closed = ready }
        let whole = DayFlow(day: o["day"])
        if whole != day { day = whole }
        let tom = o["tom"] as? [String: Any] ?? [:]
        let ahead = NextDay(tom)
        if ahead != tomorrow { tomorrow = ahead }
        tomorrowPicture = FitHead.picture(UINode(tom))
        left = o["left"] as? Bool ?? false
        back = ((o["back"] as? [String: Any])?["days"] as? NSNumber)?.intValue
        time = phase?.active == true ? nil : o["time"] as? String   // Programm der Ausnahme hat keine feste Uhrzeit
        timeSet = (o["timeSet"] as? Bool) ?? false
        atHome = (o["home"] as? Bool) ?? false
        atGym = (o["gym"] as? Bool) ?? false
        exercises = (o["items"] as? [[String: Any]] ?? []).map {
            HomeExercise(name: $0["n"] as? String ?? "", dose: $0["d"] as? String ?? "", cut: ($0["a"] as? NSNumber)?.intValue == 1)
        }
        adj = (o["adj"] as? NSNumber)?.intValue
        mini = o["mini"] as? Bool ?? false
        trained = o["trained"] as? Bool ?? false
        dayOne = !trained && (o["dayOne"] as? Bool ?? false)
        sportLine = o["sportLine"] as? String ?? ""
        loaded = true
        minutes = (o["min"] as? NSNumber)?.intValue
        let raw = (o["mus"] as? [String: NSNumber] ?? [:]).mapValues(\.doubleValue)
        var groups: [String: Double] = [:]
        for (id, _, keys) in MuscleRecoveryData.order {
            let v = keys.compactMap { raw[$0] }.max() ?? 0
            if v > 0 { groups[id] = v }
        }
        muscles = groups
        gear = o["gear"] as? Bool ?? false
        var list = (o["acts"] as? [[String: Any]] ?? []).map {
            HomeAct(name: $0["n"] as? String ?? "Sport", sport: $0["sp"] as? String ?? "", minutes: ($0["min"] as? NSNumber)?.intValue ?? 60,
                    intensity: ($0["int"] as? NSNumber)?.intValue ?? 1, done: ($0["done"] as? Bool) ?? false, time: $0["t"] as? String)
        }
        // Yoga-Tag aus dem Plan (ohne eigene Übungen) zählt wie eine eingetragene Sportart: 1 h locker
        if let y = o["yoga"] as? [String: Any], !list.contains(where: { $0.sport == "yoga" }) {
            list.insert(HomeAct(name: "Yoga", sport: "yoga", minutes: 60, intensity: 1, done: y["done"] as? Bool ?? false), at: 0)
        }
        acts = list
        nextActs = o["nextActs"] as? [String] ?? []
        func ms(_ k: String) -> Date? { (o[k] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil } }
        started = ms("started")
        finished = ms("finished")
        let n = o["next"] as? [String: Any]
        nextKey = n?["key"] as? String
        nextTitle = n?["title"] as? String
    }
}

// MARK: - Dein Rhythmus (Jonas 2026-12-09)
// Oben: gleitende 7-Tage-Belastung im Korridor deiner 4-Wochen-Belastung (0,8–1,3 ×). Kein Tagesziel, das man
// verfehlt, sondern ein Bereich, der mit dir mitwandert. Unten: die Woche als Punkte. Ruhetage, Yoga und
// Pausen zählen als „im Plan“, die Serie reißt nicht, weil man sich erholt.
struct WeekPlanDay: Identifiable {
    let label: String
    let date: String
    let train: Bool
    let yoga: Bool
    let done: Bool
    let act: Bool
    var sport: String? = nil   // eingetragene Sportart an dem Tag (Yoga, Padel …)
    let pause: Bool
    let today: Bool
    let future: Bool
    var id: String { date }
    // im Plan: Training gemacht, geplanter Ruhe-/Yogatag, Pause oder eigene Sportart statt Training
    var inPlan: Bool { !train || done || pause || act }
}

extension WeekPlanDay {
    // Ein Tag aus weekPlanDays() in index.html
    init(_ n: UINode) {
        self.init(label: n.str("d") ?? "", date: n.str("dt") ?? "", train: n.bool("train"), yoga: n.bool("yoga"), done: n.bool("done"), act: n.bool("act"),
                  sport: n.str("sp"), pause: n.bool("pause"), today: n.bool("today"), future: n.bool("future"))
    }
}

// MARK: - Erst erklären, dann fragen (Apple Health)
// Vor dem Fenster von Apple: was celado liest, wofür, und dass alles auf dem iPhone bleibt.
struct HealthPrimer: View {
    static let laterKey = "glowrep.health.primerLater"   // „Später“ gilt: dann nur noch über Einstellungen, Apple Health
    @AppStorage(HealthPrimer.laterKey) private var later = false
    @ObservedObject private var coach = GlowrepCoach.shared

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: "Wie viel ist heute drin?", meaning: "Das sagt dir celado jeden Morgen aus deinen Werten in Apple Health.", size: 24)
            LineCard {
                row("moon", "Schlaf", "Wie lange und wie ruhig")
                RowLine()
                row("waveform.path.ecg", "HRV und Ruhepuls", "Wie gut du erholt bist")
                RowLine()
                row("heart", "Puls, Schritte, Trainings", "Was du heute schon geleistet hast")
                RowLine()
                row("lock", "Bleibt auf dem iPhone", "celado speichert in Health nur Trainings und Gewicht und schickt keine Gesundheitsdaten weg")
            }
            Button("Weiter") { Task { await coach.requestAccess() } }.buttonStyle(NowPrimaryStyle()).padding(.top, 6)
            Button("Später") { withAnimation(GlowMotion.swap) { later = true } }.buttonStyle(PlainLinkStyle())
            SmallPrint("Als Nächstes fragt Apple, welche Werte du freigibst. Ohne Freigabe funktioniert dein Training trotzdem, nachholen kannst du das in den Einstellungen.")
        }
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        LineRow(title: title, sub: text, symbol: symbol) { EmptyView() }.accessibilityElement(children: .combine)
    }
}

// Die drei Werte Schlaf, Erholung, Belastung als Pillen (Kopfzeile Fitness/Trends/Plan und Home neben dem Moment)
// Beim Erscheinen hüpfen Mond, Herz und Flamme nacheinander, wie das Pulszeichen sich zeichnet (Jonas 2026-12-16)
struct ScorePills: View {
    let t: CoachToday?
    var spacing: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = 0
    var body: some View {
        HStack(spacing: spacing) {
                ForEach(CoachKind.allCases, id: \.self) { kind in
                    let s = CompactHead.score(t, kind)
                    CoachLink(kind: kind) {
                        // Symbol + Zahl, alle drei Pillen gleich breit
                        HStack(spacing: 5) {
                            Image(systemName: kind.symbol).font(.caption2.weight(.bold))
                                .foregroundStyle(ScoreTile.color(kind))
                                .symbolEffect(.bounce.up, options: .nonRepeating, value: step > (CoachKind.allCases.firstIndex(of: kind) ?? 0))
                            // „34“ stand als „3“ über „4“ (Jonas 2026-12-15): Zahl nie umbrechen
                            // Geschätzt (Uhr nachts nicht getragen): „≈70“ mit gestricheltem Rand
                            Text(s?.value.map { (s?.estimated == true ? "≈" : "") + String($0) } ?? "–").font(.subheadline.weight(.bold)).monospacedDigit()
                                .lineLimit(1).fixedSize()
                        }
                        .fixedSize()
                        .frame(minWidth: 38)
                        .padding(.horizontal, 8).frame(height: 32)
                        // Füllstand (Jonas 2026-12-19): die Pille ist von unten so weit gefüllt, wie der Wert hoch ist (0–100)
                        .background {
                            let v = CGFloat(min(100, max(0, s?.value ?? 0))) / 100
                            let shown = still || step > (CoachKind.allCases.firstIndex(of: kind) ?? 0)
                            ZStack(alignment: .bottom) {
                                Color(uiColor: .secondarySystemGroupedBackground)
                                Rectangle().fill(ScoreTile.color(kind).opacity(0.26))
                                    .frame(height: 32 * (shown ? v : 0))
                                    .animation(.smooth(duration: 0.7), value: shown)
                                    .animation(.smooth(duration: 0.7), value: v)
                            }
                            .clipShape(Capsule())
                        }
                        .overlay {
                            if s?.estimated == true {
                                Capsule().strokeBorder(Color.secondary.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                            }
                        }
                        .tapTall(6)
                    }
                    .buttonStyle(.plain)
                    // ohne Werte trotzdem antippbar: die Detailseite erklärt, was fehlt
                    .accessibilityLabel(kind.title)
                    .accessibilityValue(s?.value.map { (s?.estimated == true ? "etwa " : "") + "\($0) Prozent" + (s?.estimated == true ? ", geschätzt" : "") } ?? "keine Daten")
                }
            }
        .fixedSize()
        .task {
            guard !still else { return }
            step = 0
            try? await Task.sleep(for: .milliseconds(450))
            for i in 1...CoachKind.allCases.count {
                step = i
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }
}

// Kopf von Home beim Scrollen (Entwurf A „Ein Kopf“, Jonas 2026-12-25): links der Moment, dann die drei Werte und das Profil,
// immer in einer Zeile. Wird es eng, wird der Text kürzer, Werte und Profil bleiben ganz:
// „Urlaub, noch 6 Tage“, „Urlaub, 6 Tage“, etwas kleinere Schrift, „Urlaub“, zuletzt nur Werte und Profil.
struct HomeHeadRow: View {
    let label: String
    @ObservedObject private var coach = GlowrepCoach.shared

    private var short: String { label.replacingOccurrences(of: ", noch ", with: ", ") }
    private var first: String { label.components(separatedBy: ", ").first ?? label }

    private func row(_ text: String, font: Font = .subheadline) -> some View {
        HStack(spacing: 0) {
            Text(text).font(font.weight(.semibold)).foregroundStyle(.primary).fixedSize()
                .accessibilityLabel(label)
            Spacer(minLength: 8)
            ScorePills(t: coach.today, spacing: 5)
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                row(label)
                row(short)
                row(short, font: .footnote)
                row(first)
                // sehr große Schrift: die Werte wachsen nur so weit, dass das Profil daneben Platz hat
                ScorePills(t: coach.today, spacing: 5)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            InitialsButton(size: 32)
        }
        .padding(.horizontal, 4)   // gleiche Kanten wie Datum und Profil ganz oben
    }
}

// Werte eines Tages je Art (früher am schmalen Kopf; der Kopf entsteht jetzt beim Scrollen aus dem Inhalt, MorphLayer)
enum CompactHead {
    static func score(_ t: CoachToday?, _ k: CoachKind) -> CoachScore? {
        guard let t = t else { return nil }
        return k == .sleep ? t.sleep : k == .recovery ? t.recovery : t.strain
    }
}

// MARK: - Kopf, der beim Scrollen aus dem Inhalt selbst entsteht
// Jonas 2026-12-19 (Aufnahme einer anderen App als Vorbild, eigener Stil): keine zweite Kopfleiste, die eingeblendet wird.
// Das Element auf der Seite (Home: Moment + Werte, Fitness/Trends/Plan: Titel) wandert beim Scrollen nach oben,
// bleibt dort stehen und wird fließend kleiner. Darunter läuft der Inhalt weich in die Seitenfarbe aus.
// Ein Kopf = eine Fläche (Jonas 2026-12-25): Titel und Tage-Leiste hatten je eine eigene Glasfläche, an der Naht
// schien der Inhalt durch. Liegen zwei Ebenen übereinander, zeichnet nur die untere die Fläche (`surface`).
// Technik: das Original in der Liste bleibt fast unsichtbar als Platzhalter (misst seine Lage), gezeichnet wird es
// in einer Ebene über der Seite. Nur diese kleine Ebene rechnet pro Bild neu, nicht die ganze Seite.
@MainActor
// In der Seite immer mit @State halten, nie mit @StateObject: sonst rechnet die ganze Seite samt Liste bei jedem Bild neu
// und das Scrollen ruckelt (Fitness, Jonas 2026-12-25, Video). Nur MorphSource und MorphLayer dürfen zuhören.
final class MorphHead: ObservableObject {
    @Published var frame: CGRect = .zero    // Lage des Originals (global); .zero = gerade keins da
    var rest: CGFloat?                       // Lage vor dem Scrollen (Titel ganz oben), nur Ersatz vor iOS 18
    // Wie weit die Liste gescrollt ist (0 = ganz oben). Ab iOS 18 direkt von der Liste, nicht aus der ersten Messung:
    // die konnte beim Laden der Seite an falscher Stelle liegen, dann war der Titel ganz oben schon geschrumpft und
    // zwischen Titel und Tage-Leiste stand ein grauer Streifen (Jonas 2026-12-21, Bild)
    @Published var offset: CGFloat?
    // In Ruhe zeigt die Seite das echte Original (z. B. Tage-Leiste, die man wischen kann); erst beim Scrollen übernimmt die Ebene
    @Published var restVisible = false
    // Unterkante des Kopfs darüber, wenn dieser hier darunter einrastet (Tage-Leiste unter dem Titel)
    @Published var pin: CGFloat?
    // Ab hier steht jeder Kopf fertig oben. Weiter melden würde ihn nur bei jedem Bild umsonst neu zeichnen
    static let farOffset: CGFloat = 200
    static let farY: CGFloat = -40
    static let home = MorphHead()

    private var owner: UUID?
    func update(_ g: CGRect, from id: UUID) {
        owner = id
        var f = g
        f.origin.y = max(Self.farY, g.minY)
        // Ruhelage nur aus einer ruhenden Seite nehmen (nicht mitten im Seitenwechsel von der Seite her)
        if rest == nil, f.minY > 0, f.minX >= 0, f.minX < 80 { rest = f.minY }
        if abs(f.minY - frame.minY) > 0.2 || abs(f.width - frame.width) > 0.5 || abs(f.minX - frame.minX) > 0.5 { frame = f }
    }
    // nur wer zuletzt gemessen hat, darf abmelden (neuer Home-Besuch: neue Zeile erscheint vor dem Verschwinden der alten)
    func clear(from id: UUID) { if owner == id, frame != .zero { frame = .zero } }
    // Liste gibt die Zeile weit oben aus der Hand: Kopf bleibt geschrumpft oben stehen
    func gone(from id: UUID) { if owner == id, frame != .zero { frame.origin.y = -10_000 } }
}

enum MorphMode {
    case fromRest(CGFloat)   // steht schon oben: verwandelt sich auf den ersten n pt Scrollweg (Titel)
}

extension View {
    // Scrollweg der Liste an die Köpfe melden (ab iOS 18); in 0,5-pt-Schritten, damit nicht jedes Bild neu rechnet
    @ViewBuilder func morphScroll(_ heads: [MorphHead]) -> some View {
        if #available(iOS 18, *) {
            self.onScrollGeometryChange(for: CGFloat.self) { g in
                ((g.contentOffset.y + g.contentInsets.top) * 2).rounded() / 2
            } action: { _, y in
                let v = min(MorphHead.farOffset, max(0, y))
                for h in heads where h.offset != v { h.offset = v }
            }
        } else {
            self
        }
    }
}

// Unsichtbar, aber antippbar: so bleiben Knöpfe im Original bedienbar, solange die Ebene darüber Berührungen durchlässt
extension View {
    // inList: in einer List verschwindet die Zeile beim Wegscrollen, der Kopf soll dann oben bleiben
    func morphSource(_ head: MorphHead, inList: Bool = false) -> some View {
        modifier(MorphSource(head: head, inList: inList))
    }
}

struct MorphSource: ViewModifier {
    @ObservedObject var head: MorphHead
    let inList: Bool
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content.opacity(head.restVisible ? 1 : 0.011)
            .accessibilityHidden(!head.restVisible)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { head.update($0, from: id) }
            .onDisappear { if inList { head.gone(from: id) } else { head.clear(from: id) } }
    }
}

struct MorphLayer<Content: View>: View {
    @ObservedObject var head: MorphHead
    let mode: MorphMode
    var pin: CGFloat = 4
    var surface = true             // Fläche hinter dem Kopf, bis über die Statusleiste
    var liveAtRest = false         // in Ruhe das Original zeigen, die Ebene erst beim Scrollen
    var onBottom: (CGFloat) -> Void = { _ in }
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var origin: CGPoint = .zero
    @State private var height: CGFloat = 0

    private static func ease(_ x: CGFloat) -> CGFloat { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    var body: some View {
        let f = head.frame
        let y = f.minY - origin.y
        let pin: CGFloat = head.pin ?? self.pin
        let p: CGFloat = {
            switch mode {
            case .fromRest(let d): return Self.ease((head.offset ?? ((head.rest ?? f.minY) - f.minY)) / d)
            }
        }()
        let top = max(pin, y)
        // Fläche in der Farbe der Seite: am Anfang unsichtbar, der weiche Rand kommt erst, wenn der Kopf oben steht
        let cover: CGFloat = Self.ease(p * 4)
        let edge: CGFloat = Self.ease((pin + 2 - y) / 14)
        let hidden = liveAtRest && p <= 0.001
        ZStack(alignment: .topLeading) {
            if f != .zero {
                content(p)
                    .frame(width: f.width, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .background(alignment: .bottom) {
                        if surface {
                            Glow.bg
                                .padding(.horizontal, -400).padding(.top, -400)
                                .overlay(alignment: .bottom) {
                                    LinearGradient(colors: [Glow.bg, Glow.bg.opacity(0)], startPoint: .top, endPoint: .bottom)
                                        .frame(height: 20)
                                        .padding(.horizontal, -400)
                                        .offset(y: 19.5)   // halber Punkt Überlappung, damit keine Naht bleibt
                                        .opacity(edge)
                                }
                                .opacity(cover)
                                .allowsHitTesting(false)
                        }
                    }
                    // In Ruhe unsichtbar statt entfernt: die Tage-Leiste lädt ihre Tage sonst beim ersten Scrollen neu
                    .opacity(hidden ? 0 : 1)
                    .accessibilityHidden(hidden)
                    .offset(x: f.minX - origin.x, y: top)
                    // vor dem Ankommen gehen Berührungen durch (Scrollen, Antippen im Original), danach bedient man den Kopf
                    .allowsHitTesting(p > 0.9)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        .onChange(of: (top + height + 4).rounded()) { _, v in onBottom(v) }
        .onChange(of: hidden, initial: true) { _, v in if head.restVisible != v { head.restVisible = v } }
    }
}

// Titel von Fitness, Trends, Plan: groß mit der Lage darunter. Beim Scrollen wird daraus eine Zeile: Name, daneben die Lage
// (Entwurf A „Ein Kopf“, Jonas 2026-12-25). Die Lage wandert nicht, sie blendet unten aus und daneben ein.
struct MorphTitle: View {
    let title: String
    let sub: String?
    let toolbar: [UINode]
    let p: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 34
    @ScaledMetric(relativeTo: .headline) private var small: CGFloat = 17
    @State private var subH: CGFloat = 0

    private func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
    private var lage: String? { (sub ?? "").isEmpty ? nil : sub }

    private var name: some View {
        Text(title)
            .font(p == 0 ? .largeTitle.bold() : .system(size: mix(big, small), weight: .bold))
            .lineLimit(1).fixedSize()
    }

    var body: some View {
        let below: CGFloat = max(0, 1 - p * 2.6)
        let beside: CGFloat = max(0, p * 2.6 - 1.6)
        VStack(alignment: .leading, spacing: mix(2, 0)) {
            HStack(alignment: .center, spacing: 8) {
                if let lage, beside > 0 {
                    // passt die Lage nicht daneben (sehr große Schrift), steht oben nur der Name, nie „Woche 4 v…“
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            name
                            Text(lage).font(.subheadline).foregroundStyle(Glow.sub).lineLimit(1).fixedSize().opacity(beside)
                        }
                        name
                    }
                    .layoutPriority(1)   // sonst bekommt der Titel nur die halbe Breite und die Lage fiele weg
                } else {
                    name
                }
                Spacer(minLength: 0)
                ForEach(Array(toolbar.enumerated()), id: \.offset) { _, b in
                    ToolbarButton(node: b).font(p > 0.5 ? .body : .title3)
                }
                InitialsButton(size: mix(36, 30))
            }
            if let lage {
                Text(lage).font(.body)
                    .foregroundStyle(Glow.sub)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { subH = $0 }
                    .padding(.leading, 1)
                    .opacity(below)
                    .frame(height: p == 0 || subH == 0 ? nil : subH * (1 - p), alignment: .top)
                    .accessibilityHidden(below == 0)
            }
        }
        .padding(.top, mix(6, 2))
        .padding(.bottom, mix(2, 0))
    }
}

// MARK: - Supplements „Heute einnehmen“ (Daten und Abhaken wie bisher in der Web-App)

struct HomeSupp: Identifiable {
    let id: String
    let time: String
    let name: String
    let dose: String
    let taken: Bool
    let late: Bool
    var key: String { id + "|" + time }
}

@MainActor
final class HomeSupps: ObservableObject {
    @Published var items: [HomeSupp] = []
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        let js = """
        (function(){try{return JSON.stringify(suppDue(today()).map(function(x){return {id:String(x.s.id),t:x.t,n:x.s.n||'Supplement',dose:x.s.dose||'',taken:!!x.taken,late:!!x.late};}));}catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let data = s.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return }
        items = arr.map { HomeSupp(id: $0["id"] as? String ?? "", time: $0["t"] as? String ?? "", name: $0["n"] as? String ?? "",
                                   dose: $0["dose"] as? String ?? "", taken: $0["taken"] as? Bool ?? false, late: $0["late"] as? Bool ?? false) }
        loaded = true
    }

    func toggle(_ x: HomeSupp, _ engine: GlowrepEngine) async {
        guard let a = Self.json(x.id), let b = Self.json(x.time) else { return }
        _ = await engine.evaluate("(function(){try{toggleSupp(today(),\(a),\(b));if(S.tab==='today')renderToday();return 'ok';}catch(e){return '';}})()")
        await load(engine)
    }

    func takeAll(_ engine: GlowrepEngine) async {
        for x in items where !x.taken { await toggle(x, engine) }
    }

    private static func json(_ s: String) -> String? { jsString(s) }
}

// MARK: - Trends: Verlauf von Schlaf, Erholung und Belastung (7 oder 30 Tage)

// Ein Zeitraum für die ganze Trends-Seite
enum TrendsPeriod { static let key = "glowrep.trends.days" }

// Kachel als Knopf: leicht kleiner beim Drücken, sonst unverändert
struct TilePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(GlowPress(on: configuration.isPressed))
    }
}

@MainActor
final class HomeWeek: ObservableObject {
    @Published var weekday = 1
    @Published var week = ""              // Montag dieser Woche
    @Published var checkKg: Double?
    @Published var checkPain: Int?
    @Published var checkDone = false
    @Published var reha = false
    @Published var groin = false
    @Published var bw: Double?
    @Published var reviewWeek = ""
    @Published var label = ""
    @Published var cur: (t: Int, s: Int, v: Double) = (0, 0, 0)
    @Published var prev: (t: Int, s: Int, v: Double) = (0, 0, 0)
    @Published var perWeek = 1
    @Published var streak = 0
    @Published var top: (String, Double, String)?
    @Published var topEx = ""                                  // Übung des größten Sprungs, für ihr Bild
    @Published var vols: [Double] = []                         // bewegtes Gewicht: drei Wochen davor und die Rückblick-Woche
    @Published var dots: [Bool] = []                           // Rückblick-Woche: an welchen Tagen trainiert wurde
    @Published var goal = 1                                    // Soll der Rückblick-Woche (Startwoche, Pausen), gleiche Regel wie „Diese Woche“ auf Home
    @Published var acts: [Bool] = []                           // Rückblick-Woche: Tage mit abgehaktem Sport
    @Published var kgs: [Double] = []                          // Körpergewicht der letzten vier Wochen
    @Published var kgDelta: Double?                            // letzte Messung der Woche gegen die letzte davor
    @Published var avg4: (t: Double, s: Double, v: Double)?   // Schnitt der 4 Wochen vor der Rückblick-Woche
    @Published var days: [WeekPlanDay] = []                    // diese Woche (Mo–So) für „Dein Rhythmus“
    @Published var need = 1                                    // Trainings, die diese Woche zählen (ohne Pausentage)
    @Published var paused = false

    func load(_ engine: GlowrepEngine) async {
        let expr = """
        (function(){var td=today(),wd=parseISO(td).getDay(),wk=monday(td),c=checkFor(wk),dp=weekPlanDays().filter(function(x){return (x.train||x.yoga||x.act)&&!x.pause;}),rw=wd===0||(dp.length&&dp.every(function(x){return x.done;}))?wk:addDays(wk,-7);
          var cur=rangeStats(rw,addDays(rw,7)),prev=rangeStats(addDays(rw,-7),rw),top=cur.rec.slice().sort(function(a,b){return b.d-a.d;})[0];
          var a4=rangeStats(addDays(rw,-28),rw),n4=sessionsSorted().some(function(x){return x[1].date<addDays(rw,-21);});
          return {wd:wd,wk:wk,c:c||null,reha:rehaOn(),groin:hasGroin(),bw:bwNow(),rw:rw,label:weekLabel(rw),
            cur:[cur.trainings,cur.sets,cur.vol],prev:[prev.trainings,prev.sets,prev.vol],pw:perWeek(),st:streak(),
            vols:[-21,-14,-7,0].map(function(x){return rangeStats(addDays(rw,x),addDays(rw,x+7)).vol;}),dots:[0,1,2,3,4,5,6].map(function(x){return rangeStats(addDays(rw,x),addDays(rw,x+1)).trainings>0;}),acts:[0,1,2,3,4,5,6].map(function(x){return actAny(addDays(rw,x));}),
            bws:(S.profile.bw||[]).filter(function(b){return b.d<addDays(rw,7)&&b.d>=addDays(rw,-28);}).sort(function(a,b){return a.d<b.d?-1:1;}).map(function(b){return [b.d>=rw?1:0,b.kg];}),
            a4:n4?[a4.trainings/4,a4.sets/4,a4.vol/4]:null,days:weekPlanDays(),need:weekNeed(wk),goal:weekNeed(rw),pause:(function(){var p=GW_PHASE.state();return p&&p.rest?{from:p.from,why:p.kind}:null;})(),
            top:top?[EX[top.ex].n,top.d,top.t==='iso'?'s':top.t==='bw'?'Wdh.':'kg',top.ex]:null};})()
        """
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        func triple(_ v: Any?) -> (Int, Int, Double) {
            let a = v as? [Any] ?? []
            return (Int(n(a.first) ?? 0), Int(n(a.count > 1 ? a[1] : nil) ?? 0), n(a.count > 2 ? a[2] : nil) ?? 0)
        }
        weekday = Int(n(o["wd"]) ?? 1)
        week = o["wk"] as? String ?? ""
        let c = o["c"] as? [String: Any]
        checkDone = c != nil
        checkKg = n(c?["kg"])
        checkPain = n(c?["pain"]).map { Int($0) }
        reha = o["reha"] as? Bool ?? false
        groin = o["groin"] as? Bool ?? false
        bw = n(o["bw"])
        reviewWeek = o["rw"] as? String ?? ""
        label = o["label"] as? String ?? ""
        cur = triple(o["cur"]); prev = triple(o["prev"])
        perWeek = Int(n(o["pw"]) ?? 1)
        streak = Int(n(o["st"]) ?? 0)
        goal = Int(n(o["goal"]) ?? Double(perWeek))
        if let t = o["top"] as? [Any], t.count >= 3 { top = (t[0] as? String ?? "", n(t[1]) ?? 0, t[2] as? String ?? "") } else { top = nil }
        topEx = ((o["top"] as? [Any])?.last as? String) ?? ""
        vols = (o["vols"] as? [Any] ?? []).compactMap { n($0) }
        dots = o["dots"] as? [Bool] ?? []
        acts = o["acts"] as? [Bool] ?? []
        let marks: [(Bool, Double)] = (o["bws"] as? [[Any]] ?? []).compactMap { a in a.count == 2 ? n(a[1]).map { ((n(a[0]) ?? 0) == 1, $0) } : nil }
        kgs = marks.map { $0.1 }
        if let b = marks.last(where: { $0.0 }), let a = marks.last(where: { !$0.0 }) { kgDelta = b.1 - a.1 } else { kgDelta = nil }
        if let a = o["a4"] as? [Any], a.count >= 3 { avg4 = (n(a[0]) ?? 0, n(a[1]) ?? 0, n(a[2]) ?? 0) } else { avg4 = nil }
        days = (o["days"] as? [[String: Any]] ?? []).map { WeekPlanDay(UINode($0)) }
        need = Int(n(o["need"]) ?? Double(perWeek))
        // Pause auch für die Berechnung in Swift (Ziel, Tageskarte); kommt sie von einem anderen Gerät, neu rechnen
        let p = o["pause"] as? [String: Any]
        let was = CoachPause.current
        CoachPause.mirror(p)
        paused = p != nil
        if was?.from != (p?["from"] as? String) || was?.why != (p?["why"] as? String) { GlowrepCoach.shared.recompute() }
    }

    // „Alltag anders?“ beenden, der Plan läuft weiter
    func endPhase(_ engine: GlowrepEngine) async {
        _ = await engine.json("GW_PHASE.end()")
        await load(engine)
    }

    var showCheck: Bool { weekday == 0 }
    // Der Rückblick lässt sich beliebig oft öffnen: Ansehen blendet ihn nie aus (Jonas 2026-12-27)
    var hasReview: Bool { cur.t > 0 || prev.t > 0 }
    // Home: sonntags, montags und sobald die Woche geschafft ist. Trends zeigt ihn immer
    var showReview: Bool { hasReview && (weekday == 0 || weekday == 1 || reviewWeek == week) }
}

struct SundayCheckCard: View {
    @ObservedObject var week: HomeWeek
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var kg = ""
    @State private var pain: Int?
    @State private var editing = false
    @State private var health: Double?

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Sonntags-Check").font(.headline)
                        Text(week.checkDone && !editing ? "Erledigt für diese Woche" : "Einmal pro Woche, morgens nüchtern").font(.subheadline).foregroundStyle(Glow.sub)
                    }
                    Spacer()
                    if week.checkDone && !editing {
                        Button("Ändern") { kg = week.checkKg.map(ProfileEditor.fmt) ?? ""; pain = week.checkPain; editing = true }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).buttonStyle(.plain)
                            .fixedSize().frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
                if week.checkDone && !editing {
                    HStack(spacing: 24) {
                        value("Gewicht", week.checkKg.map { "\(ProfileEditor.fmt($0)) kg" } ?? "–")
                        if week.reha { value(week.groin ? "Squeeze-Test" : "Schmerz", week.checkPain.map { "\($0)/10" } ?? "–") }
                    }
                } else {
                    HStack {
                        Text("Körpergewicht").font(.subheadline)
                        Spacer()
                        TextField(week.bw.map(ProfileEditor.fmt) ?? "kg", text: $kg)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
                            .padding(.vertical, 6).padding(.horizontal, 10)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: HomeTile.nest(16), style: .continuous))
                        Text("kg").foregroundStyle(Glow.sub)
                    }
                    if let h = health, kg.isEmpty {
                        Button { kg = ProfileEditor.fmt(h) } label: {
                            Text("\(ProfileEditor.fmt(h))\u{00A0}kg aus Apple Health übernehmen")
                        }
                        .buttonStyle(PlainLinkStyle())
                    }
                    if week.reha {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(week.groin ? "Squeeze-Test: Schmerz 0–10" : "Beschwerden diese Woche: 0–10").font(.subheadline)
                            HStack(spacing: 4) {
                                ForEach(0...10, id: \.self) { i in
                                    Button { pain = i } label: {
                                        Text("\(i)").font(.caption.weight(.bold)).monospacedDigit()
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .foregroundStyle(pain == i ? Glow.onInk : Color.primary)
                                            .background(pain == i ? Glow.ink : HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.nest(16), style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Button { save() } label: { Text("Check speichern") }
                        .buttonStyle(NowPrimaryStyle())
                        .opacity(ProfileEditor.num(kg) == nil && pain == nil ? 0.4 : 1)
                        .disabled(ProfileEditor.num(kg) == nil && pain == nil)
                }
            }
        }
        .task { health = await coach.bodyMass()?.1 }
        .sensoryFeedback(.selection, trigger: pain)
    }

    private func value(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.caption).foregroundStyle(Glow.sub)
            Text(v).font(.title3.bold()).monospacedDigit()
        }
    }

    private func save() {
        let k = ProfileEditor.num(kg).map { "\($0)" } ?? "null"
        let p = pain.map { "\($0)" } ?? "null"
        engine.js("""
        (function(wk,kg,pain){try{if(kg!=null&&(kg<30||kg>250))kg=null;
          S.profile.checks=(S.profile.checks||[]).filter(function(c){return c.w!==wk;}).concat([{w:wk,d:today(),kg:kg,pain:pain}]);
          if(kg!=null){var d=addDays(wk,6)<=today()?addDays(wk,6):today();S.profile.bw=(S.profile.bw||[]).filter(function(x){return x.d!==d;}).concat([{d:d,kg:kg}]);if(S.profile.bwStart==null)S.profile.bwStart=kg;}
          persist('profile');rerender();}catch(e){}})(\(jsString(week.week)),\(k),\(p))
        """)
        editing = false
        Task { try? await Task.sleep(nanoseconds: 300_000_000); await week.load(engine) }
    }
}
