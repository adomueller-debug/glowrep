import SwiftUI
import UIKit
import Charts

// Startseite „Home“: oben die Energiekurve des Tages (hell im Light Mode, dunkel im Dark Mode), darunter
// Schlaf, Erholung und Belastung als drei Kacheln mit Balken (statt Ringen, Jonas 2026-12-09), dann die Tageskarte
// mit Empfehlung, das geplante Training, Körperwerte der Nacht und Insights. Rechnen: GlowrepCoach.swift.
// Dazu der runde Initialen-Button oben rechts, der zu den Einstellungen führt.

enum CoachKind: String, Hashable, CaseIterable {
    case sleep, recovery, strain
    var title: String { self == .sleep ? "Schlaf" : self == .recovery ? "Erholung" : "Belastung" }
    // Form statt nur Farbe, damit die drei Werte auch ohne Farbsehen unterscheidbar sind (Bedienungshilfen)
    var symbol: String { self == .sleep ? "moon.fill" : self == .recovery ? "heart.fill" : "flame.fill" }
}

// MARK: - Farben der Ringe

enum CoachColors {
    static func colors(_ kind: CoachKind, _ value: Int?) -> [Color] {
        switch kind {
        case .sleep: return [Color(red: 0.39, green: 0.82, blue: 1.0), Color(red: 0.37, green: 0.36, blue: 0.90)]
        case .strain: return [Color(red: 1.0, green: 0.84, blue: 0.04), Color(red: 1.0, green: 0.58, blue: 0.0)]
        case .recovery: return [Color(red: 0.64, green: 0.88, blue: 0.35), Color(red: 0.19, green: 0.82, blue: 0.35)]
        }
    }
    static func tone(_ t: Int) -> Color { t > 0 ? .green : t < 0 ? .orange : .secondary }
}

// MARK: - Plastischer Ring (Rille, Bogen mit Verlauf und Glanz, Endkappe mit Schatten, gewölbte Scheibe)

struct Ring3D: View {
    let value: Int?
    let colors: [Color]
    var size: CGFloat = 104
    var line: CGFloat = 11
    var unit = "%"
    var band: ClosedRange<Int>? = nil   // Zielbereich als helles Stück in der Rille (Belastung)
    @State private var p: Double = 0

    private var target: Double { Double(min(100, max(0, value ?? 0))) / 100 }
    private var end: Color { colors.last ?? .blue }

    var body: some View {
        ZStack {
            // Sockel, leicht erhaben
            Circle()
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.10), radius: 8, x: 0, y: 5)
            ZStack {
                // Rille, nach innen gewölbt
                Circle().stroke(Color(uiColor: .tertiarySystemFill), lineWidth: line)
                Circle().stroke(LinearGradient(colors: [.black.opacity(0.10), .clear, .white.opacity(0.35)],
                                               startPoint: .top, endPoint: .bottom), lineWidth: line)
                if let b = band {
                    Circle()
                        .trim(from: CGFloat(b.lowerBound) / 100, to: CGFloat(min(100, b.upperBound)) / 100)
                        .stroke(end.opacity(0.25), style: StrokeStyle(lineWidth: line, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
                if p > 0.002 {
                    Circle()
                        .trim(from: 0, to: p)
                        .stroke(AngularGradient(gradient: Gradient(colors: colors), center: .center,
                                                startAngle: .degrees(0), endAngle: .degrees(360 * p)),
                                style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: end.opacity(0.35), radius: 3, x: 0, y: 2)
                    // Glanz oben, Schatten unten: wirkt wie ein runder Schlauch
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0), .black.opacity(0.10)],
                                   startPoint: .top, endPoint: .bottom)
                        .mask(
                            Circle()
                                .trim(from: 0, to: p)
                                .stroke(style: StrokeStyle(lineWidth: line * 0.6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        )
                        .opacity(0.7)
                    // Endkappe mit eigenem Schatten (überlappt den Anfang, wie bei den Aktivitätsringen)
                    Circle()
                        .fill(end)
                        .frame(width: line, height: line)
                        .shadow(color: .black.opacity(0.28), radius: 2, x: 0, y: 1)
                        .offset(y: -(size - line) / 2)
                        .rotationEffect(.degrees(360 * p))
                }
            }
            .padding(line / 2)
            // gewölbte Scheibe in der Mitte
            Circle()
                .fill(RadialGradient(colors: [Color(uiColor: .secondarySystemGroupedBackground), Glow.bg],
                                     center: UnitPoint(x: 0.35, y: 0.28), startRadius: 0, endRadius: size * 0.42))
                .padding(line + 4)
                .shadow(color: .black.opacity(0.13), radius: 5, x: 0, y: 3)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value.map(String.init) ?? "–")
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(value ?? 0)))
                    .animation(.snappy, value: value)
                if value != nil && !unit.isEmpty {
                    Text(unit).font(.system(size: size * 0.12, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                }
            }
            .minimumScaleFactor(0.6)
        }
        .frame(width: size, height: size)
        .onAppear { withAnimation(.spring(response: 1.1, dampingFraction: 0.85)) { p = target } }
        .onChange(of: value) { _, _ in withAnimation(.spring(response: 0.8, dampingFraction: 0.85)) { p = target } }
    }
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
    @ObservedObject private var theme = GlowTheme.shared
    @State private var calendar = false
    @State private var route: HealthRoute?
    // Aufgeklappt (iPhone Duo quer): Detailseite rechts neben Home, anfangs Erholung
    @Environment(\.wideLayout) private var wide
    @State private var wideKind: CoachKind = .recovery
    @State private var wideDay: String?
    @AppStorage("glowrep.calendar.kind") private var calKind = CoachKind.recovery.rawValue
    @Namespace private var zoom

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
            WidePane { ScoreDetail(kind: wideKind, day: wideDay ?? coach.today?.carryDay) }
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
                    // darunter „Dein Tag“ und der Weg zum Ziel. Neuer Besuch = neue id, damit die Animationen wieder laufen.
                    // Hinweis nur, wenn ein Training heute oder morgen mit einem Kalendertermin kollidiert (Jonas 2026-12-16)
                    ClashBanner()
                    NowHome(train: train, supps: supps, week: week, state: now, ready: homeReady) { v in top = v }
                        .id(visit)
                    // Darunter nur, was eine Eingabe braucht. Werte, Rhythmus und Tipps gehören nach Trends.
                    // Während Home nach der Nacht ohne Uhr fragt, kommt das Befinden dort als dritte Frage
                    let asking = top.map { $0.kind == .sleepAsk } ?? (coach.today?.askNight == true)
                    if let t = coach.today, !asking { FeelCard(t: t, week: week) }
                    // Nacht fehlt noch: bleibt bis Mitternacht stehen, auch wenn Studio oder Training die Frage verdrängt
                    if coach.today?.nightMissing == true, !asking { NightMissingRow(day: HealthDay.today) }
                    // Schlaf heute von Hand geschätzt: ruhige Zeile mit „Ändern“ (Jonas 2026-12-20)
                    if coach.today?.sleep.estimated == true, coach.today?.carryDay == nil, CoachManual.get(HealthDay.today) != nil {
                        NightEstimatedRow(day: HealthDay.today)
                    }
                    if week.showCheck { SundayCheckCard(week: week) }
                    if week.showReview { WeekReviewCard(week: week) }
                    // Supplemente stehen in „Dein Tag“ und werden dort abgehakt (Jonas 2026-12-15: keine doppelte Karte)
                    if !coach.available {
                        HomeCard { Text("Apple Health gibt es auf diesem Gerät nicht.").foregroundStyle(.secondary) }
                    } else if coach.today == nil && !coach.loading {
                        HealthPrimer()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 90)   // die schwebende Tab-Leiste verdeckt sonst die letzte Karte (KI-Tester)
            }
            .readableWidth()
            // Beim Scrollen wird aus Datum und Strichen ein schmaler Kopf mit Marke, Moment und Strichen (Jonas 2026-12-15, Bild 2)
            // Statt eingeblendeter Leiste wird die Zeile mit Moment und Werten selbst zum Kopf (Jonas 2026-12-19)
            .overlay(alignment: .top) {
                if let top {
                    MorphLayer(head: MorphHead.home, mode: .approach(48), pin: 2) { p in
                        HomeHeadRow(label: top.label, color: top.night ? Color.indigo : theme.day, p: p)
                            .padding(.vertical, 8 * p)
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
            .environment(\.openCoach, wide ? { (k: CoachKind) in wideKind = k; wideDay = nil } : nil)
            .sheet(isPresented: $calendar) {
                HealthCalendar(kind: CoachKind(rawValue: calKind) ?? .recovery, selected: HealthDay.today) { k, d in
                    route = HealthRoute(kind: k, day: d)
                }
            }
        }
        .task { await coach.loadIfNeeded() }
        .task(id: engine.ready) { if engine.ready { engine.watchTour(); GlowrepStage.shared.preload(); await train.load(engine); await supps.load(engine); await week.load(engine); await now.load(engine); loadedOnce = true; await NowNotes.schedule(engine, force: true); try? await Task.sleep(for: .seconds(4)); await GlowrepHealth.shared.syncWeights(engine) } }
        .onAppear { GlowrepUser.learn(from: greet?.str("title")); NowPhrase.shared.newVisit(); visit += 1 }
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

    // Kopf: nur Datum (Kalender) und Einstellungen. Die Begrüßung steckt im Moment („Guten Morgen“, „Gute Nacht“).
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            HStack(spacing: 6) {
                DayDot(size: 7)
                // Große Schrift: lieber „14. Dez.“ ganz als „Montag, 14. D…“ abgeschnitten (KI-Tester)
                ViewThatFits(in: .horizontal) {
                    DateChevron(text: dateLine) { calendar = true }.fixedSize()
                    DateChevron(text: dateShort) { calendar = true }.fixedSize()
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            InitialsButton()
        }
        .padding(.top, 2)
        .padding(.horizontal, 4)
    }
}

struct HomeCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// Eine der drei Kacheln unter der Energiekurve: Name, Wert in Prozent (farbig), kleine Zeile, Balken.
// Belastung zeigt den Zielbereich als helles Stück im Balken. Kalibriert die Erholung noch, steht „–“.
struct ScoreTile: View {
    let kind: CoachKind
    let score: CoachScore?
    var band: ClosedRange<Int>? = nil
    var empty = ""   // Zeile, wenn es keinen Wert gibt (z. B. „Noch keine Daten“)

    static func color(_ kind: CoachKind) -> Color { CoachColors.colors(kind, nil).last ?? Glow.ink }

    var body: some View {
        let c = Self.color(kind)
        let v = score?.value
        // Ohne Wert stand nur „–“ ohne Erklärung (KI-Tester aylin, renate): leere Kachel sagt, warum
        let sub = score?.sub ?? empty
        VStack(alignment: .leading, spacing: 2) {
            Text(kind.title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(v.map(String.init) ?? "–")
                    .scaledFont(size: 24, weight: .bold, design: .rounded).monospacedDigit()
                    .contentTransition(.numericText(value: Double(v ?? 0)))
                    .animation(.snappy, value: v)
                if v != nil { Text("%").font(.footnote.weight(.bold)) }
            }
            .foregroundStyle(v == nil ? Color.secondary : c)
            .padding(.top, 2)
            Text(sub.isEmpty ? " " : sub)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                    if let b = band {
                        Capsule().fill(c.opacity(0.22))
                            .frame(width: w * CGFloat(max(0, min(100, b.upperBound) - b.lowerBound)) / 100)
                            .offset(x: w * CGFloat(b.lowerBound) / 100)
                    }
                    if let v = v {
                        Capsule().fill(c).frame(width: max(5, w * CGFloat(min(100, max(0, v))) / 100))
                    }
                }
            }
            .frame(height: 5)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 11)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct HomeSectionTitle: View {
    let text: String
    var body: some View {
        // Satzanfang groß wie in Health/Fitness (HIG-Prüfung 2026-12-14: Versalien nur noch nirgends)
        Text(text).font(.title3.weight(.semibold)).foregroundStyle(.primary).padding(.horizontal, 4).padding(.top, 6)
    }
}

// Schlafphasen der Nacht als Balken
struct SleepStages: View {
    let night: CoachNight
    var body: some View {
        let unspecified = max(0, night.asleep - night.deep - night.rem - night.core)
        let parts: [(String, Double, Color)] = [
            ("Wach", night.awake, Color.orange),
            ("REM", night.rem, Color(red: 0.39, green: 0.82, blue: 1.0)),
            ("Kern", night.core + unspecified, Color(red: 0.2, green: 0.5, blue: 1.0)),
            ("Tief", night.deep, Color(red: 0.37, green: 0.36, blue: 0.90))
        ].filter { $0.1 > 0 }
        let total = max(1, parts.reduce(0) { $0 + $1.1 })
        return HomeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(CoachMath.clock(night.bed)) – \(CoachMath.clock(night.wake))").font(.headline).monospacedDigit()
                    Spacer()
                    Text(CoachMath.hm(night.asleep) + " geschlafen").font(.subheadline).foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(parts, id: \.0) { p in
                            RoundedRectangle(cornerRadius: 4).fill(p.2).frame(width: max(3, (geo.size.width - CGFloat(parts.count - 1) * 2) * p.1 / total))
                        }
                    }
                }
                .frame(height: 12)
                HStack(spacing: 14) {
                    ForEach(parts, id: \.0) { p in
                        HStack(spacing: 4) {
                            Circle().fill(p.2).frame(width: 8, height: 8)
                            Text("\(p.0) \(CoachMath.hm(p.1))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .minimumScaleFactor(0.8)
            }
        }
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
    @Published var time: String?        // geplante Uhrzeit aus den Kalender-Einstellungen
    @Published var started: Date?
    @Published var finished: Date?
    // Training morgen (für die Abend-Karte „Bereit machen fürs Bett“)
    @Published var nextKey: String?
    @Published var nextTitle: String?
    @Published var nextTime: String?
    @Published var nextActs: [String] = []   // eigene Sportarten morgen (Yoga, Padel …)
    @Published var adj: Int?            // übernommene Tages-Anpassung (0 leichter, 2 steigern)
    @Published var tour: TourHint?      // müde Muskeln nach einer Tour: Vorschlag für heute (GlowrepTour.swift)
    @Published var phase: PhaseState?   // „Alltag anders?“: Urlaub, krank … (GlowrepPhase.swift)
    @Published var back: Int?           // erster Trainingstag danach: Tage ohne Krafttraining, dann leichter anfangen anbieten
    @Published var eased = false        // deshalb schon leichter gestellt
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
          var da=d?dayAdj(cd,k):null;
          return JSON.stringify({key:d?k:null,title:d?dayName(k,cd):null,phase:GW_PHASE.state(),back:GW_PHASE.back(),items:items,name:userName(),time:(window.calT&&calT('k:'+k))||((wd===0||wd===6)?c.we:c.wk),
            started:s&&s.started||0,finished:s&&s.finished||0,adj:da?da.lvl:null,
            next:tD?{key:tk,title:dayName(tk,td),time:(window.calT&&calT('k:'+tk))||((twd===0||twd===6)?c.we:c.wk)}:null,
            yoga:!d&&k==='Y'?{done:Object.values(S.sessions).some(function(x){return x&&x.date===cd&&x.yoga;})}:null,
            nextActs:(!tD&&tk==='Y'?['Yoga']:[]).concat(actsFor(td).map(actName)),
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
        back = ((o["back"] as? [String: Any])?["days"] as? NSNumber)?.intValue
        time = phase?.active == true ? nil : o["time"] as? String   // Programm der Ausnahme hat keine feste Uhrzeit
        exercises = (o["items"] as? [[String: Any]] ?? []).map {
            HomeExercise(name: $0["n"] as? String ?? "", dose: $0["d"] as? String ?? "", cut: ($0["a"] as? NSNumber)?.intValue == 1)
        }
        adj = (o["adj"] as? NSNumber)?.intValue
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
        nextTime = n?["time"] as? String
    }
}

// MARK: - Befinden mit einem Tipp (Jonas 2026-12-09)
// Erscheint, wenn die Werte auffällig sind (Erholung niedrig/vorläufig/kalibriert, kurze Nacht, Infekt-Zeichen),
// oder immer bzw. nie, je nach Einstellung. Die Antwort fließt in Empfehlung und Ziel (CoachMath.adjust).
struct FeelCard: View {
    let t: CoachToday
    @ObservedObject var week: HomeWeek
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(CoachFeel.askKey) private var ask = "off"
    @State private var editing = false
    @State private var sick = false      // Blatt „Alltag anders?“ mit „Krank“
    @EnvironmentObject var engine: GlowrepEngine

    private var offValues: Bool {
        (t.recovery.value ?? 100) < 34 || t.recovery.provisional || t.recovery.calibrating || (t.sleep.value ?? 100) < 60 || t.level == -1
    }
    private var show: Bool {
        guard t.pause == nil, t.carryDay == nil, ask != "never" else { return false }
        let h = Calendar.current.component(.hour, from: Date())
        guard h >= 5 && h < 21 else { return false }
        return t.feel != nil || ask == "always" || offValues
    }

    var body: some View {
        if show {
            HomeCard {
                if let f = t.feel, !editing {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "face.smiling").symbolA11y("face.smiling").foregroundStyle(.secondary)
                            Text("Befinden heute: ").foregroundColor(.secondary) + Text(f.title).fontWeight(.semibold)
                            Spacer()
                            Button("Ändern") { withAnimation(.snappy) { editing = true } }
                                .font(.subheadline).tint(.secondary)
                        }
                        if f == .sick {
                            Button("Krank eintragen") { sick = true }
                                .font(.subheadline.weight(.semibold)).glowStyle(prominent: false).buttonBorderShape(.capsule)
                        }
                    }
                    .font(.subheadline)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Wie fühlst du dich heute?").font(.headline)
                        Text(offValues ? "Deine Werte sind heute nicht eindeutig. Dein Gefühl hilft celado, den Tag richtig einzuschätzen." : "Dein Gefühl fließt in die Empfehlung für heute ein.")
                            .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            ForEach(CoachFeel.allCases) { f in
                                Button { pick(f) } label: {
                                    Text(f.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .foregroundStyle(t.feel == f ? Glow.onInk : Color.primary)
                                        .background(t.feel == f ? Glow.ink : Color(uiColor: .tertiarySystemFill), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: t.feel?.rawValue)
            .sheet(isPresented: $sick) { PhaseSheet(kind: "krank") { await week.load(engine) }.environmentObject(engine) }
        }
    }

    private func pick(_ f: CoachFeel) {
        CoachFeel.set(GlowrepShared.day(Date()), f)
        withAnimation(.snappy) { editing = false; coach.recompute() }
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

// Ein Tag der Woche als Punkt (auch auf Home in der Wochenleiste)
struct WeekDayDot: View {
    let d: WeekPlanDay
    @ObservedObject private var theme = GlowTheme.shared

    var body: some View {
        let size: CGFloat = 22
        ZStack {
            if d.pause {
                Circle().fill(Color(uiColor: .tertiarySystemFill))
                Image(systemName: "pause.fill").symbolA11y("pause.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            } else if d.train && (d.done || d.act) {
                Circle().fill(Glow.ink)
                Image(systemName: "checkmark").symbolA11y("checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Glow.onInk)
            } else if !d.train {
                // Ruhetag, Yoga oder eigene Sportart: gehört zum Plan, zählt wie erledigt
                Circle().fill(Glow.ink.opacity(d.act ? 0.3 : d.future ? 0.06 : 0.14))
                Image(systemName: d.yoga ? "figure.yoga" : d.sport.map { HomeAct(name: "", sport: $0, minutes: 0, intensity: 1, done: false).symbol } ?? "moon.fill").accessibilityHidden(true).font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            } else {
                // Geplantes Training: Ring mit Hantel, damit man es nicht für einen leeren Tag hält (Jonas 2026-12-16)
                Circle().strokeBorder(Glow.ink.opacity(d.future || d.today ? 0.45 : 0.2), style: StrokeStyle(lineWidth: 1.5, dash: d.future || d.today ? [] : [2, 3]))
                Image(systemName: "dumbbell.fill").accessibilityHidden(true).font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Glow.ink.opacity(d.future || d.today ? 0.75 : 0.35))
            }
        }
        .frame(width: size, height: size)
        .overlay { if d.today { Circle().stroke(theme.day, lineWidth: 2).padding(-3) } }
        .accessibilityLabel(d.label + (d.pause ? ", Pause" : d.train ? (d.done || d.act ? ", Training erledigt" : ", Training geplant") : d.yoga || d.sport != nil ? (d.act || d.done ? ", Sport erledigt" : ", Sport geplant") : ", Ruhetag"))
    }
}

// MARK: - Erst erklären, dann fragen (Apple Health)
// Vor dem Fenster von Apple: was celado liest, wofür, und dass alles auf dem iPhone bleibt.
struct HealthPrimer: View {
    @ObservedObject private var coach = GlowrepCoach.shared

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "heart.text.square.fill").symbolA11y("heart.text.square.fill").font(.system(size: 30)).foregroundStyle(Glow.ink)
                Text("Schlaf, Erholung und Belastung").font(.title3.bold())
                Text("Damit celado dir jeden Morgen sagt, wie viel heute drin ist, liest die App einige Werte aus Apple Health. Gleich fragt Apple, welche du freigeben willst.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    row("bed.double.fill", "Schlaf", "wie lange und wie ruhig du geschlafen hast")
                    row("waveform.path.ecg", "HRV und Ruhepuls", "wie gut dein Körper sich erholt hat")
                    row("heart.fill", "Puls, Schritte, Trainings", "wie viel du heute schon geleistet hast")
                    row("lock.fill", "Bleibt auf dem iPhone", "celado speichert nur deine Trainings und dein Gewicht in Health und schickt keine Gesundheitsdaten weg")
                }
                Button { Task { await coach.requestAccess() } } label: {
                    Text("Weiter").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .glowStyle(prominent: true).buttonBorderShape(.capsule).controlSize(.large)
                Text("Ohne Freigabe funktioniert das Trainingstagebuch trotzdem. Du kannst das später in den Einstellungen nachholen.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ sf: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: sf).symbolA11y(sf).font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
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
                        .frame(minWidth: 40)
                        .padding(.horizontal, 9).frame(height: 32)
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
            try? await Task.sleep(for: .milliseconds(450))   // nach dem Pulszeichen
            for i in 1...CoachKind.allCases.count {
                step = i
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }
}

// Zeile auf Home: Pulszeichen + Moment links, die drei Werte rechts. Platzhalter in der Seite und Kopf beim Scrollen.
// Passt es nicht in eine Zeile (lange Überschrift, große Schrift), rücken die Pillen darunter.
struct HomeHeadRow: View {
    let label: String
    let color: Color
    var p: CGFloat = 0
    @ObservedObject private var coach = GlowrepCoach.shared

    private var mark: some View {
        HStack(spacing: 10) {
            NowMark(color: color)
            Text(label).font(.subheadline.weight(.semibold))
                .foregroundStyle(p > 0.5 ? Color.primary : Color.secondary)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // rechter Rand der Pillen bündig mit dem Profil-Knopf darüber (Jonas 2026-12-19, Bild 1)
            HStack(spacing: 10) { mark; Spacer(minLength: 8); ScorePills(t: coach.today, spacing: 6).padding(.trailing, 4) }
            VStack(alignment: .leading, spacing: 10) { mark; ScorePills(t: coach.today, spacing: 6) }
        }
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
// bleibt dort stehen und wird fließend kleiner; dahinter verwischt der Inhalt unter einer Glasfläche.
// Technik: das Original in der Liste bleibt fast unsichtbar als Platzhalter (misst seine Lage), gezeichnet wird es
// in einer Ebene über der Seite. Nur diese kleine Ebene rechnet pro Bild neu, nicht die ganze Seite.
@MainActor
final class MorphHead: ObservableObject {
    @Published var frame: CGRect = .zero    // Lage des Originals (global); .zero = gerade keins da
    var rest: CGFloat?                       // Lage vor dem Scrollen (Titel ganz oben), nur Ersatz vor iOS 18
    // Wie weit die Liste gescrollt ist (0 = ganz oben). Ab iOS 18 direkt von der Liste, nicht aus der ersten Messung:
    // die konnte beim Laden der Seite an falscher Stelle liegen, dann war der Titel ganz oben schon geschrumpft und
    // zwischen Titel und Tage-Leiste stand ein grauer Streifen (Jonas 2026-12-21, Bild)
    @Published var offset: CGFloat?
    // In Ruhe zeigt die Seite das echte Original (z. B. Tage-Leiste, die man wischen kann); erst beim Scrollen übernimmt die Ebene
    @Published var restVisible = false
    static let home = MorphHead()

    private var owner: UUID?
    func update(_ f: CGRect, from id: UUID) {
        owner = id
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
    case approach(CGFloat)   // verwandelt sich auf den letzten n pt, bevor es oben ankommt (Home)
    case fromRest(CGFloat)   // steht schon oben: verwandelt sich auf den ersten n pt Scrollweg (Titel)
}

extension View {
    // Scrollweg der Liste an die Köpfe melden (ab iOS 18); in 0,5-pt-Schritten, damit nicht jedes Bild neu rechnet
    @ViewBuilder func morphScroll(_ heads: [MorphHead]) -> some View {
        if #available(iOS 18, *) {
            self.onScrollGeometryChange(for: CGFloat.self) { g in
                ((g.contentOffset.y + g.contentInsets.top) * 2).rounded() / 2
            } action: { _, y in
                let v = max(0, y)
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
    var divider = true
    var extendTop: CGFloat = 400   // Glasfläche reicht so weit nach oben (unter einem anderen Kopf: 0)
    var liveAtRest = false         // in Ruhe das Original zeigen, die Ebene erst beim Scrollen
    var onBottom: (CGFloat) -> Void = { _ in }
    @ViewBuilder let content: (CGFloat) -> Content
    @State private var origin: CGPoint = .zero
    @State private var height: CGFloat = 0

    private static func ease(_ x: CGFloat) -> CGFloat { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }

    var body: some View {
        let f = head.frame
        let y = f.minY - origin.y
        let p: CGFloat = {
            switch mode {
            case .approach(let d): return Self.ease((pin + d - y) / d)
            case .fromRest(let d): return Self.ease((head.offset ?? ((head.rest ?? f.minY) - f.minY)) / d)
            }
        }()
        let top = max(pin, y)
        // Glasfläche: bei Home erst kurz vor dem Ankommen, beim Titel sofort, sobald Inhalt darunter rutscht
        let glass: CGFloat = { if case .approach = mode { return Self.ease((p - 0.35) / 0.65) }; return Self.ease(p * 4) }()
        ZStack(alignment: .topLeading) {
            if f != .zero && !(liveAtRest && p <= 0.001) {
                content(p)
                    .frame(width: f.width, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .background(alignment: .bottom) {
                        Rectangle().fill(.bar)
                            .overlay(alignment: .bottom) { Divider().opacity(divider && p > 0.97 ? 1 : 0) }
                            .padding(.horizontal, -400).padding(.top, -extendTop).padding(.bottom, -8)
                            .opacity(glass)
                            .allowsHitTesting(false)
                    }
                    .offset(x: f.minX - origin.x, y: top)
                    // vor dem Ankommen gehen Berührungen durch (Scrollen, Antippen im Original), danach bedient man den Kopf
                    .allowsHitTesting(p > 0.9)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
        .onChange(of: (top + height + 8).rounded()) { _, v in onBottom(v) }
        .onChange(of: liveAtRest && p <= 0.001, initial: true) { _, v in if head.restVisible != v { head.restVisible = v } }
    }
}

// Titel von Fitness, Trends, Plan: groß wie TabTitle, wird beim Scrollen zu einer schmalen Zeile (Name + Lage)
struct MorphTitle: View {
    let title: String
    let sub: String?
    let toolbar: [UINode]
    let p: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 34
    @ScaledMetric(relativeTo: .headline) private var small: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var subBig: CGFloat = 17
    @ScaledMetric(relativeTo: .footnote) private var subSmall: CGFloat = 13

    private func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }

    var body: some View {
        VStack(alignment: .leading, spacing: mix(2, 0)) {
            HStack(alignment: .center) {
                Text(title)
                    .font(p == 0 ? .largeTitle.bold() : .system(size: mix(big, small), weight: .bold))
                    .lineLimit(1).fixedSize()
                Spacer()
                ForEach(Array(toolbar.enumerated()), id: \.offset) { _, b in
                    ToolbarButton(node: b).font(p > 0.5 ? .body : .title3)
                }
                InitialsButton(size: mix(36, 30))
            }
            if let sub = sub, !sub.isEmpty {
                Text(sub).font(p == 0 ? .body : .system(size: mix(subBig, subSmall)))
                    .foregroundStyle(.secondary)
                    .lineLimit(p > 0.5 ? 1 : 2).minimumScaleFactor(0.8)
                    .padding(.leading, 1)
            }
        }
        .padding(.top, mix(6, 2))
        .padding(.bottom, mix(2, 4))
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

struct TrendGain: Identifiable {
    let id: String
    let name: String
    let delta: Double
    let unit: String
    let pct: Double
}

@MainActor
final class TrendsData: ObservableObject {
    @Published var total: [String: Double] = [:]
    @Published var series: [String: [Double]] = [:]
    @Published var labels: [String] = []
    @Published var avg: [String: Double] = [:]
    @Published var muscles: [(String, Double)] = []
    @Published var goalPct: Double?
    @Published var goalCount = 0
    @Published var goalDone = 0
    @Published var weights: [(Date, Double)] = []
    @Published var bwGoal: Double?
    @Published var gains: [TrendGain] = []
    @Published var loaded = false

    func load(_ engine: GlowrepEngine, days: Int) async {
        let js = """
        (function(p){try{var R=trRange(p),tot={n:0,min:0,kcal:0,vol:0,sets:0};trSessions(R.from,R.to).forEach(function(x){var r=trSess(x[1]);tot.n++;tot.min+=r.min;tot.kcal+=r.kcal;tot.vol+=r.vol;tot.sets+=r.sets;});
          var td={},lab=[];['min','vol','sets','kcal'].forEach(function(m){var t=trendData(p,m);td[m]={v:t.vals,a:t.avg};lab=t.labels;});
          var rd=radarData(p,'s').map(function(a){return [a.label,a.v];}),ov=overall();
          var bw=(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}).map(function(x){return [x.d,+x.kg];});
          var g=[];Object.keys(TRACK).forEach(function(ex){var t=TRACK[ex].type;if(t==='cardio'||!EX[ex])return;var h=exHistory(ex),inR=h.filter(function(x){return x.date>=R.from&&x.date<=R.to;});if(!inR.length)return;
            var bef=h.filter(function(x){return x.date<R.from;}),b0=bef.length?bef[bef.length-1].best:(baselineOf(ex)||inR[0].best),v0=metricOf(b0,t),v1=Math.max.apply(null,inR.map(function(x){return metricOf(x.best,t)||0;}));
            if(v0==null||!(v1>v0))return;g.push({ex:ex,n:EX[ex].n,d:v1-v0,u:t==='iso'?'s':t==='bw'?'Wdh.':'kg',p:v0>0?(v1-v0)/v0:0});});
          g.sort(function(a,b){return b.p-a.p;});
          return JSON.stringify({tot:tot,td:td,lab:lab,rd:rd,ov:ov.pct,ovn:ov.n,ovd:ov.done,bw:bw,goal:bwGoalVal(),g:g.slice(0,3)});
        }catch(e){return '';}})(\(jsString(String(days))))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        total = (o["tot"] as? [String: Any] ?? [:]).compactMapValues { n($0) }
        var se: [String: [Double]] = [:], av: [String: Double] = [:]
        for (k, v) in o["td"] as? [String: Any] ?? [:] {
            let x = v as? [String: Any] ?? [:]
            se[k] = (x["v"] as? [Any] ?? []).map { n($0) ?? 0 }
            av[k] = n(x["a"]) ?? 0
        }
        series = se; avg = av
        labels = (o["lab"] as? [Any] ?? []).map { $0 as? String ?? "" }
        muscles = (o["rd"] as? [[Any]] ?? []).map { ($0.first as? String ?? "", n($0.count > 1 ? $0[1] : nil) ?? 0) }
        goalPct = n(o["ov"])
        goalCount = Int(n(o["ovn"]) ?? 0)
        goalDone = Int(n(o["ovd"]) ?? 0)
        weights = (o["bw"] as? [[Any]] ?? []).compactMap { a in
            guard let day = a.first as? String, let date = GlowrepShared.date(day, time: "12:00"), let kg = n(a.count > 1 ? a[1] : nil) else { return nil }
            return (date, kg)
        }
        bwGoal = n(o["goal"])
        gains = (o["g"] as? [[String: Any]] ?? []).map {
            TrendGain(id: $0["ex"] as? String ?? "", name: $0["n"] as? String ?? "", delta: n($0["d"]) ?? 0, unit: $0["u"] as? String ?? "", pct: n($0["p"]) ?? 0)
        }
        loaded = true
    }
}

struct TrendsBoard: View {
    let recovery: UINode?          // nicht mehr genutzt: Muskel-Erholung ist jetzt MuscleRecoveryCard (GlowrepMuscleRecovery.swift)
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(TrendsPeriod.key) private var days = 7
    @AppStorage("glowrep.trends.metric") private var metric = "min"
    @StateObject private var data = TrendsData()
    @Environment(\.openTrend) private var openTrend

    private static let metrics: [(String, String)] = [("min", "Zeit"), ("vol", "Volumen"), ("sets", "Sätze"), ("kcal", "Kalorien")]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Training").font(.title3.bold()).padding(.top, 4)
            // Jede Kachel öffnet ihre eigene Detailseite (GlowrepTrendsDetail.swift)
            trainingTile
                .contentShape(Rectangle())
                .onTapGesture { openTrend(.training) }
                .accessibilityAddTraits(.isButton)
            MuscleRecoveryCard()
            if data.muscles.contains(where: { $0.1 > 0 }) {
                Button { openTrend(.balance) } label: { muscleTile }.buttonStyle(TilePress())
            }
            Button { openTrend(.goal) } label: { goalTile }.buttonStyle(TilePress())
            gainsTile
        }
        .task(id: "\(days)-\(engine.ready)-\(engine.dataRev)") { if engine.ready { await data.load(engine, days: days) } }   // dataRev: z. B. Gewicht im Profil geändert (KI-Tester nora)
        .onAppear { if engine.ready { Task { await data.load(engine, days: days) } } }
    }

    // Diagramm + 4 Zahlen
    private var trainingTile: some View {
        let vals = data.series[metric] ?? []
        let a = data.avg[metric] ?? 0
        return HomeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(Self.metrics.first { $0.0 == metric }?.1 ?? "").font(.headline)
                    Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    Spacer()
                    Menu {
                        Picker("Wert", selection: $metric) {
                            ForEach(Self.metrics, id: \.0) { m in Text(m.1).tag(m.0) }
                        }
                    } label: {
                        HStack(spacing: 3) { Text("Wert"); Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true) }.font(.subheadline)
                    }
                    // VoiceOver las „Wert, auf- und abwärtszeigende Chevrons“ (KI-Tester aylin)
                    .accessibilityLabel("Wert wählen")
                    .accessibilityValue(Self.metrics.first { $0.0 == metric }?.1 ?? "")
                }
                Text(Self.fmt(metric, data.total[metric] ?? 0)).scaledFont(size: 30, weight: .bold, design: .rounded).monospacedDigit()
                if vals.contains(where: { $0 > 0 }) {
                    TrainingBars(vals: vals, labels: data.labels, avg: a)
                } else {
                    Text("In diesem Zeitraum noch kein Training.").font(.footnote).foregroundStyle(.secondary)
                }
                Divider()
                HStack(spacing: 0) {
                    stat("\(Int(data.total["n"] ?? 0))", Int(data.total["n"] ?? 0) == 1 ? "Training" : "Trainings")
                    stat(Self.fmt("min", data.total["min"] ?? 0), "Zeit")
                    stat(Self.fmt("vol", data.total["vol"] ?? 0), "Volumen")
                    stat(Self.fmt("kcal", data.total["kcal"] ?? 0), "kcal")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: metric)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.subheadline.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    static func fmt(_ m: String, _ v: Double) -> String {
        switch m {
        case "min":
            let x = Int(v.rounded())
            return x >= 60 ? "\(x / 60) h \(x % 60) m" : "\(x) min"
        case "vol": return v >= 1000 ? String(format: "%.1f t", v / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(v.rounded())) kg"
        case "kcal": return CoachMath.thousands(v)
        default: return "\(Int(v.rounded()))"
        }
    }

    // Sätze je Muskelgruppe als Balken; was deutlich weniger bekommt, wird markiert
    private var muscleTile: some View {
        let mx = max(1, data.muscles.map(\.1).max() ?? 1)
        let low = data.muscles.filter { $0.1 < mx * 0.45 }.map(\.0)
        return HomeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Muskelbalance").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                ForEach(data.muscles, id: \.0) { m in
                    HStack(spacing: 10) {
                        Text(m.0).font(.subheadline).frame(width: 78, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color(uiColor: .tertiarySystemFill))
                                Capsule().fill(low.contains(m.0) ? Color.orange : Glow.ink)
                                    .frame(width: max(6, g.size.width * m.1 / mx))
                            }
                        }
                        .frame(height: 10)
                        Text("\(Int(m.1))").font(.footnote.weight(.semibold)).monospacedDigit().frame(width: 30, alignment: .trailing)
                    }
                }
                Text(low.isEmpty ? "Sätze je Muskelgruppe. Alles ziemlich ausgeglichen." : "Sätze je Muskelgruppe. Etwas zu kurz kommen: \(low.joined(separator: ", ")).")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // Zielring + Gewicht mit Kurve
    private var goalTile: some View {
        let since = Calendar.current.date(byAdding: .day, value: -max(days, 30), to: Date()) ?? Date()
        let pts = data.weights.filter { $0.0 >= since }
        let shown = pts.count >= 2 ? pts : Array(data.weights.suffix(8))
        return HomeCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Ziel & Gewicht").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Color(uiColor: .tertiarySystemFill), lineWidth: 9)
                        Circle().trim(from: 0, to: data.goalPct ?? 0)
                            .stroke(Glow.ink, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text(data.goalPct.map { "\(Int(($0 * 100).rounded()))" } ?? "–").font(.title2.bold()).monospacedDigit()
                            Text("%").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 4) {
                        if let w = data.weights.last {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(ProfileEditor.fmt(w.1)).font(.title2.bold()).monospacedDigit()
                                Text("kg").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        if let g = data.bwGoal { Text("Ziel \(ProfileEditor.fmt(g)) kg").font(.subheadline).foregroundStyle(.secondary) }
                        Text(data.goalCount > 0 ? "\(data.goalDone) von \(data.goalCount) Zielen erreicht" : "Noch keine Ziele").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                if shown.count >= 2 {
                    Chart {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, p in
                            LineMark(x: .value("Tag", p.0), y: .value("kg", p.1)).interpolationMethod(.catmullRom).foregroundStyle(Glow.ink)
                            PointMark(x: .value("Tag", p.0), y: .value("kg", p.1)).symbolSize(18).foregroundStyle(Glow.ink)
                        }
                        if let g = data.bwGoal {
                            RuleMark(y: .value("Ziel", g)).foregroundStyle(Color.green.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 90)
                }
            }
        }
    }

    // Top 3 Steigerungen im Zeitraum. Ein Tipp öffnet „Fortschritt“: alle Übungen mit Verlauf (Jonas 2026-12-08)
    private var gainsTile: some View {
        Button { openTrend(.progress) } label: {
            HomeCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Stärkste Steigerungen").font(.headline)
                        Spacer()
                        Text("Alle").font(.subheadline).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    if data.gains.isEmpty {
                        Text("In diesem Zeitraum noch keine Steigerung. Tippe hier, um alle Übungen mit ihrem Verlauf zu sehen.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(Array(data.gains.enumerated()), id: \.element.id) { i, g in
                        HStack(spacing: 12) {
                            Text("\(i + 1)").font(.subheadline.weight(.bold)).foregroundStyle(Glow.onInk)
                                .frame(width: 26, height: 26).background(Glow.ink, in: Circle())
                            Text(g.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            Text("+\(ProfileEditor.fmt(g.delta)) \(g.unit)").font(.subheadline.weight(.bold)).foregroundStyle(.green).monospacedDigit()
                        }
                    }
                }
            }
        }
        .buttonStyle(TilePress())
    }
}

// Kachel als Knopf: leicht kleiner beim Drücken, sonst unverändert
struct TilePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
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
    @Published var reviewHidden = true
    @Published var label = ""
    @Published var cur: (t: Int, s: Int, v: Double) = (0, 0, 0)
    @Published var prev: (t: Int, s: Int, v: Double) = (0, 0, 0)
    @Published var perWeek = 1
    @Published var streak = 0
    @Published var top: (String, Double, String)?
    @Published var avg4: (t: Double, s: Double, v: Double)?   // Schnitt der 4 Wochen vor der Rückblick-Woche
    @Published var days: [WeekPlanDay] = []                    // diese Woche (Mo–So) für „Dein Rhythmus“
    @Published var need = 1                                    // Trainings, die diese Woche zählen (ohne Pausentage)
    @Published var paused = false

    func load(_ engine: GlowrepEngine) async {
        let expr = """
        (function(){var td=today(),wd=parseISO(td).getDay(),wk=monday(td),c=checkFor(wk),rw=wd===0?wk:addDays(wk,-7),hid=false;
          try{hid=localStorage.getItem('glowrep.rev')===rw;}catch(e){hid=S.revHidden===rw;}
          var cur=rangeStats(rw,addDays(rw,7)),prev=rangeStats(addDays(rw,-7),rw),top=cur.rec.slice().sort(function(a,b){return b.d-a.d;})[0];
          var a4=rangeStats(addDays(rw,-28),rw),n4=sessionsSorted().some(function(x){return x[1].date<addDays(rw,-21);});
          return {wd:wd,wk:wk,c:c||null,reha:rehaOn(),groin:hasGroin(),bw:bwNow(),rw:rw,hid:hid,label:weekLabel(rw),
            cur:[cur.trainings,cur.sets,cur.vol],prev:[prev.trainings,prev.sets,prev.vol],pw:perWeek(),st:streak(),
            a4:n4?[a4.trainings/4,a4.sets/4,a4.vol/4]:null,days:weekPlanDays(),need:weekNeed(wk),pause:(function(){var p=GW_PHASE.state();return p&&p.rest?{from:p.from,why:p.kind}:null;})(),
            top:top?[EX[top.ex].n,top.d,top.t==='iso'?'s':top.t==='bw'?'Wdh.':'kg']:null};})()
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
        reviewHidden = o["hid"] as? Bool ?? true
        label = o["label"] as? String ?? ""
        cur = triple(o["cur"]); prev = triple(o["prev"])
        perWeek = Int(n(o["pw"]) ?? 1)
        streak = Int(n(o["st"]) ?? 0)
        if let t = o["top"] as? [Any], t.count >= 3 { top = (t[0] as? String ?? "", n(t[1]) ?? 0, t[2] as? String ?? "") } else { top = nil }
        if let a = o["a4"] as? [Any], a.count >= 3 { avg4 = (n(a[0]) ?? 0, n(a[1]) ?? 0, n(a[2]) ?? 0) } else { avg4 = nil }
        days = (o["days"] as? [[String: Any]] ?? []).map {
            WeekPlanDay(label: $0["d"] as? String ?? "", date: $0["dt"] as? String ?? "", train: $0["train"] as? Bool ?? false,
                        yoga: $0["yoga"] as? Bool ?? false, done: $0["done"] as? Bool ?? false, act: $0["act"] as? Bool ?? false, sport: $0["sp"] as? String,
                        pause: $0["pause"] as? Bool ?? false, today: $0["today"] as? Bool ?? false, future: $0["future"] as? Bool ?? false)
        }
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
    var showReview: Bool { (weekday == 0 || weekday == 1) && !reviewHidden && (cur.t > 0 || prev.t > 0) }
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
                    Image(systemName: "checklist").symbolA11y("checklist").font(.headline).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Color.teal, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Sonntags-Check").font(.headline)
                        Text(week.checkDone && !editing ? "Erledigt für diese Woche" : "Einmal pro Woche, morgens nüchtern").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if week.checkDone && !editing {
                        Button("Ändern") { kg = week.checkKg.map(ProfileEditor.fmt) ?? ""; pain = week.checkPain; editing = true }
                            .font(.subheadline.weight(.semibold))
                            .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.small)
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
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text("kg").foregroundStyle(.secondary)
                    }
                    if let h = health, kg.isEmpty {
                        Button { kg = ProfileEditor.fmt(h) } label: {
                            Label("Aus Apple Health: \(ProfileEditor.fmt(h)) kg", systemImage: "heart.fill").font(.footnote.weight(.semibold))
                        }
                        .tint(.pink).glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.small)
                    }
                    if week.reha {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(week.groin ? "Squeeze-Test: Schmerz 0–10" : "Beschwerden diese Woche: 0–10").font(.subheadline)
                            HStack(spacing: 4) {
                                ForEach(0...10, id: \.self) { i in
                                    let c: Color = i <= 2 ? .green : i <= 4 ? .orange : .red
                                    Button { pain = i } label: {
                                        Text("\(i)").font(.caption.weight(.bold)).monospacedDigit()
                                            .frame(maxWidth: .infinity, minHeight: 30)
                                            .foregroundStyle(pain == i ? .white : c)
                                            .background(pain == i ? c : c.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    Button { save() } label: { Text("Check speichern").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity) }
                        .glowStyle(prominent: true)
                        .buttonBorderShape(.capsule)
                        .disabled(ProfileEditor.num(kg) == nil && pain == nil)
                }
            }
        }
        .task { health = await coach.bodyMass()?.1 }
        .sensoryFeedback(.selection, trigger: pain)
    }

    private func value(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.caption).foregroundStyle(.secondary)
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

struct WeekReviewCard: View {
    @ObservedObject var week: HomeWeek
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared

    // Schnitt von Schlaf und Erholung in der Rückblick-Woche und der Woche davor
    private func avg(_ pts: [CoachPoint], from: String, days: Int) -> Int? {
        let to = CoachMath.addDays(from, days)
        let v = pts.filter { $0.day >= from && $0.day < to }.map(\.value)
        return v.isEmpty ? nil : Int((Double(v.reduce(0, +)) / Double(v.count)).rounded())
    }

    var body: some View {
        let t = coach.today
        let prevWeek = CoachMath.addDays(week.reviewWeek, -7)
        HomeCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("WOCHENRÜCKBLICK").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        Text(week.label).font(.headline)
                    }
                    Spacer()
                    Button {
                        engine.js("(function(){try{localStorage.setItem('glowrep.rev',\(jsString(week.reviewWeek)));}catch(e){S.revHidden=\(jsString(week.reviewWeek));}renderToday();})()")
                        withAnimation { week.reviewHidden = true }
                    } label: {
                        Image(systemName: "xmark").symbolA11y("xmark").font(.caption.weight(.bold)).frame(width: 14, height: 14)
                    }
                    .tint(.secondary)
                    .glowStyle(prominent: false).buttonBorderShape(.circle).controlSize(.small)
                    .accessibilityLabel("Ausblenden")
                }
                // Vergleich nur mit dir selbst: Schnitt deiner letzten 4 Wochen (sonst die Vorwoche)
                let base: (t: Double, s: Double, v: Double) = week.avg4 ?? (t: Double(week.prev.t), s: Double(week.prev.s), v: week.prev.v)
                HStack(spacing: 10) {
                    tile("\(week.cur.t)/\(week.perWeek)", "Trainings", delta(Double(week.cur.t), base.t), Glow.ink)
                    tile("\(week.cur.s)", "Sätze", delta(Double(week.cur.s), base.s), Glow.ink)
                    tile(String(format: "%.1f t", week.cur.v / 1000).replacingOccurrences(of: ".", with: ","), "Volumen", delta(week.cur.v, base.v), Glow.ink)
                }
                Text(week.avg4 != nil ? "Verglichen mit deinem Schnitt der letzten 4 Wochen" : "Verglichen mit der Vorwoche")
                    .font(.caption).foregroundStyle(.secondary)
                if let t = t {
                    let s1 = avg(t.sleep.long, from: week.reviewWeek, days: 7), s0 = avg(t.sleep.long, from: prevWeek, days: 7)
                    let r1 = avg(t.recovery.long, from: week.reviewWeek, days: 7), r0 = avg(t.recovery.long, from: prevWeek, days: 7)
                    if s1 != nil || r1 != nil {
                        HStack(spacing: 10) {
                            if let s = s1 { tile("Ø \(s)", "Schlaf", s0.map { Double(s - $0) }, CoachColors.colors(.sleep, s).last ?? .indigo) }
                            if let r = r1 { tile("Ø \(r)", "Erholung", r0.map { Double(r - $0) }, CoachColors.colors(.recovery, r).last ?? .green) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    // Ruhetage und Pausen zählen mit: die Serie misst, ob du im Plan bleibst, nicht wie oft du dich quälst
                    line(week.streak > 0 ? "flame.fill" : "leaf", week.streak > 0 ? Glow.ink : .secondary,
                         week.streak > 0 ? "Serie: \(week.streak) \(week.streak == 1 ? "Woche" : "Wochen") im Plan. Ruhetage und Pausen zählen mit."
                         : week.cur.t >= week.perWeek ? "Alle Trainings geschafft, deine Serie startet." : "\(week.cur.t) von \(week.perWeek) Trainings. Jede Woche ist ein neuer Anfang.")
                    if let top = week.top {
                        line("arrow.up.right.circle.fill", .green, "Größter Sprung: \(top.0) +\(ProfileEditor.fmt(top.1)) \(top.2).")
                    }
                }
            }
        }
    }

    private func delta(_ a: Double, _ b: Double) -> Double? { b > 0 ? (a / b - 1) * 100 : nil }

    private func tile(_ v: String, _ l: String, _ d: Double?, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(v).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(.caption).foregroundStyle(.secondary)
            if let d = d, abs(d) >= 1 {
                // weniger ist kein Fehler: grau statt Warnfarbe
                Text(l == "Schlaf" || l == "Erholung" ? "\(d > 0 ? "+" : "−")\(Int(abs(d).rounded()))" : "\(d > 0 ? "+" : "−")\(Int(abs(d).rounded())) %")
                    .font(.caption2.weight(.bold)).foregroundStyle(d > 0 ? Color.green : Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(c.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func line(_ sym: String, _ c: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: sym).symbolA11y(sym).foregroundStyle(c)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }
}
