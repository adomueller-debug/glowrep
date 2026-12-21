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
                    if let t = coach.today, !t.askNight { FeelCard(t: t, week: week) }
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
        .onChange(of: coach.today?.updated) { _, _ in SleepPlan.refresh() }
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

    private var tiles: some View {
        let t = coach.today
        // Große Schrift: die drei Kacheln untereinander statt abgeschnitten nebeneinander
        let layout = Glow.largeText ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            ForEach(CoachKind.allCases, id: \.self) { kind in
                CoachLink(kind: kind) {
                    ScoreTile(kind: kind, score: score(t, kind), band: kind == .strain ? t?.strainTarget : nil,
                              empty: coach.loading ? "" : "Noch keine Daten")
                        .zoomSource("ring-\(kind)", in: zoom)
                }
                .buttonStyle(TilePress())
                .disabled(t == nil)
            }
        }
    }

    private func score(_ t: CoachToday?, _ k: CoachKind) -> CoachScore? {
        guard let t = t else { return nil }
        return k == .sleep ? t.sleep : k == .recovery ? t.recovery : t.strain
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

// Belastung heute im Verhältnis zum Ziel
struct StrainTargetBar: View {
    let value: Int
    let target: ClosedRange<Int>
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Belastung heute").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(value) % · Ziel \(target.lowerBound)–\(target.upperBound) %").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(uiColor: .tertiarySystemFill))
                    Capsule().fill(Color.orange.opacity(0.22))
                        .frame(width: w * CGFloat(target.upperBound - target.lowerBound) / 100)
                        .offset(x: w * CGFloat(target.lowerBound) / 100)
                    Capsule().fill(LinearGradient(colors: CoachColors.colors(.strain, value), startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, w * CGFloat(min(100, value)) / 100))
                }
            }
            .frame(height: 8)
        }
    }
}

struct VitalsGrid: View {
    static func meaning(_ v: CoachVital) -> String {
        switch v.key {
        case "hrv": return "Niedriger als sonst: Körper unter Stress"
        case "rhr": return v.high ? "Höher als sonst: Stress, Alkohol oder Infekt" : "Niedriger als sonst"
        case "hr": return "Höher als im Alltag üblich"
        case "resp": return v.high ? "Erhöht: kann ein Infekt sein" : "Niedriger als sonst"
        case "temp": return v.high ? "Erhöht: Infekt oder Zyklus" : "Niedriger als sonst"
        case "steps": return "Weniger als sonst"
        default: return v.range
        }
    }
    let vitals: [CoachVital]
    var updated: Date?
    @State private var open: CoachVital?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                HomeSectionTitle(text: "Körperwerte")
                Spacer()
                if let u = updated {
                    Text("aktualisiert \(CoachMath.clock(u))").font(.caption).foregroundStyle(.secondary).padding(.trailing, 6)
                }
            }
            LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
                ForEach(vitals) { v in
                    Button { open = v } label: { tile(v) }
                        .buttonStyle(.plain)
                }
            }
        }
        .sheet(item: $open) { v in VitalDetail(vital: v) }
    }

    private func tile(_ v: CoachVital) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(v.name).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(v.when).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(v.value).font(.title2.bold()).monospacedDigit()
                Text(v.unit).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if let pos = v.pos {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(uiColor: .tertiarySystemFill))
                        Capsule().fill(Color.green.opacity(0.2)).frame(width: geo.size.width * 0.4).offset(x: geo.size.width * 0.3)
                        Circle().fill(v.ok ? Color.green : Color.orange)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2))
                            .offset(x: geo.size.width * pos - 5.5)
                    }
                }
                .frame(height: 6)
                .padding(.vertical, 3)
            }
            // Außerhalb des Normalbereichs: ein kurzer Satz, was das heißen kann, statt nur Zahlen
            Text(v.ok ? v.range : Self.meaning(v)).font(.caption).foregroundStyle(.secondary).lineLimit(2).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// Kleine Erklärseite zu einem Körperwert: was er bedeutet, ob deiner ok ist, was es heißt, wenn nicht
struct VitalDetail: View {
    let vital: CoachVital
    @Environment(\.dismiss) private var dismiss

    private struct Info { let what: String; let high: String; let low: String; let help: String }

    private var info: Info {
        switch vital.key {
        case "hrv": return Info(
            what: "Die Herzratenvariabilität (HRV) misst, wie unterschiedlich die Abstände zwischen deinen Herzschlägen sind. Eine höhere HRV heißt: Dein Nervensystem ist entspannt und erholt. Sie schwankt stark von Mensch zu Mensch, darum zählt nur der Vergleich mit dir selbst.",
            high: "Eine HRV über deinem Schnitt ist ein gutes Zeichen: Du bist erholt und belastbar.",
            low: "Eine niedrige HRV zeigt Stress für den Körper: hartes Training, wenig Schlaf, Alkohol, spätes Essen oder ein beginnender Infekt. Ein einzelner tiefer Wert ist normal, mehrere Tage hintereinander sind ein Zeichen, einen Gang runterzuschalten.",
            help: "Regelmäßig und genug schlafen, abends wenig Alkohol, ruhig atmen (z. B. 5 Minuten langsam ein und aus), lockere Bewegung an Ruhetagen.")
        case "rhr": return Info(
            what: "Der Ruhepuls ist dein Puls in völliger Ruhe, meist im Schlaf oder in ruhigen Momenten gemessen. Je fitter du bist, desto niedriger ist er oft.",
            high: "Ein Ruhepuls über deinem Normalbereich heißt meist: Der Körper ist noch mit Erholung beschäftigt. Typische Gründe sind hartes Training, wenig Schlaf, Alkohol, Hitze, Stress oder ein Infekt.",
            low: "Ein Ruhepuls unter deinem Schnitt ist in der Regel gut: Du bist erholt, und mit der Zeit zeigt das auch bessere Ausdauer.",
            help: "Genug trinken, früh schlafen, Alkohol meiden und nach harten Tagen eine lockere Einheit einplanen.")
        case "hr": return Info(
            what: "Dein Puls gerade, von der Apple Watch gemessen. Er steigt bei Bewegung, Stress, Kaffee oder Hitze und sinkt in Ruhe wieder ab.",
            high: "Ist der Puls in Ruhe lange deutlich über deinem Ruhepuls, kann das an Stress, Koffein, Hitze, zu wenig Trinken oder einem Infekt liegen. Während und kurz nach dem Training ist ein hoher Puls normal.",
            low: "Ein niedriger Puls in Ruhe ist normal und meist ein gutes Zeichen.",
            help: "Kurz hinsetzen, ruhig atmen und etwas trinken. Wenn der Puls ohne Grund dauerhaft sehr hoch ist oder du dich unwohl fühlst, lass es ärztlich abklären.")
        case "resp": return Info(
            what: "Die Atemfrequenz zählt deine Atemzüge pro Minute im Schlaf. Sie ist bei jedem Menschen sehr stabil, darum fallen kleine Änderungen auf.",
            high: "Eine Atemfrequenz deutlich über deinem Normalbereich ist oft eines der ersten Zeichen für einen Infekt, kann aber auch von Alkohol, Hitze oder einer harten Trainingseinheit kommen.",
            low: "Eine etwas niedrigere Atemfrequenz ist unbedenklich und zeigt meist ruhigen Schlaf.",
            help: "Ist der Wert erhöht und du fühlst dich schlapp: heute locker machen, viel trinken, früh schlafen.")
        case "temp": return Info(
            what: "Die Hauttemperatur am Handgelenk im Schlaf, als Abweichung von deinem Schnitt. Absolute Werte sind nicht wichtig, nur die Veränderung.",
            high: "Mehr als etwa +0,5 °C über deinem Schnitt kann auf einen Infekt, Alkohol, ein warmes Schlafzimmer oder (bei Frauen) den Zyklus hinweisen.",
            low: "Eine etwas niedrigere Temperatur ist unbedenklich, oft war nur das Zimmer kühler.",
            help: "Schlafzimmer kühl halten (etwa 18 °C). Wenn der Wert erhöht ist und du dich krank fühlst, Training aussetzen.")
        default: return Info(
            what: "Deine Schritte heute, gezählt von iPhone und Apple Watch. Auch Alltagsbewegung zählt zur Belastung und kostet etwas Energie, hilft aber beim Fettabbau und bei der Erholung.",
            high: "Mehr Schritte als sonst: super für Fettabbau und Herz. An harten Trainingstagen ruhig etwas mehr essen und trinken.",
            low: "Weniger Schritte als sonst. Ein kurzer Spaziergang von 10 bis 20 Minuten bringt schnell 1.500 bis 2.500 Schritte.",
            help: "Ziel für Fettabbau: etwa 8.000 bis 10.000 Schritte am Tag. Telefonieren im Gehen, Treppe statt Aufzug, nach dem Essen 10 Minuten spazieren.")
        }
    }

    private var verdict: String {
        if vital.normal.isEmpty { return "celado lernt noch deinen Normalbereich. Nach etwa einer Woche mit Apple Watch kannst du hier sehen, ob der Wert passt." }
        if vital.ok { return vital.key == "hr" ? "Ja, der Wert passt. Im Alltag liegt dein Puls meist bei \(vital.normal)." : "Ja, dein Wert liegt in deinem Normalbereich (\(vital.normal)) oder auf der guten Seite davon." }
        return "Dein Wert liegt \(vital.high ? "über" : "unter") deinem Normalbereich (\(vital.normal))."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(vital.value).scaledFont(size: 48, weight: .bold, design: .rounded).monospacedDigit()
                            Text(vital.unit).font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Label(vital.ok ? "passt" : "auffällig", systemImage: vital.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(vital.ok ? Color.green : Color.orange)
                        }
                        Text(String(vital.when.prefix(1).uppercased()) + String(vital.when.dropFirst())).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !vital.history.isEmpty || !vital.curve.isEmpty {
                        HomeCard { chart.frame(height: 140) }
                    }
                    section("Ist dein Wert ok?", verdict, symbol: vital.ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill", color: vital.ok ? .green : .orange)
                    section("Was ist das?", info.what, symbol: "info.circle.fill", color: .blue)
                    section(vital.ok ? "Wenn er abweicht" : "Was das bedeuten kann", vital.ok ? (vital.key == "steps" || vital.key == "hrv" ? info.low : info.high) : (vital.high ? info.high : info.low),
                            symbol: "questionmark.circle.fill", color: .purple)
                    section("Was hilft", info.help, symbol: "leaf.fill", color: .mint)
                    Text("Kein medizinischer Rat. Bei Beschwerden oder dauerhaft auffälligen Werten frag eine Ärztin oder einen Arzt.")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                }
                .padding(16)
            }
            .readableWidth()
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(vital.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    @ViewBuilder private var chart: some View {
        if !vital.curve.isEmpty {
            Chart(vital.curve) { p in
                LineMark(x: .value("Zeit", p.t), y: .value("Puls", p.v))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.red)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 3)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted))) } }
        } else {
            Chart(vital.history) { p in
                let d = GlowrepShared.date(p.day, time: "12:00") ?? Date()
                LineMark(x: .value("Tag", d), y: .value("Wert", p.v))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Glow.ink.opacity(0.5))
                PointMark(x: .value("Tag", d), y: .value("Wert", p.v))
                    .foregroundStyle(p.day == vital.history.last?.day ? Glow.ink : Color.secondary)
                    .symbolSize(p.day == vital.history.last?.day ? 70 : 28)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
        }
    }

    private func section(_ title: String, _ text: String, symbol: String, color: Color) -> some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: symbol).font(.headline).foregroundStyle(color)
                Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct TipsCard: View {
    let tips: [CoachTip]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionTitle(text: "Insights & Biohacks")
            HomeCard {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(tips.enumerated()), id: \.element.id) { i, tip in
                        if i > 0 { Divider().padding(.vertical, 10) }
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: tip.symbol).symbolA11y(tip.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(tip.color)
                                .frame(width: 36, height: 36)
                                .background(tip.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tip.title).font(.subheadline.weight(.semibold))
                                Text(tip.text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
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
    var symbol: String {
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
    private var loadedAt = Date.distantPast

    func load(_ engine: GlowrepEngine, force: Bool = false) async {
        guard force || Date().timeIntervalSince(loadedAt) > 20 else { return }
        loadedAt = Date()
        let js = """
        (function(){try{
          var cd=today(),k=dayKeyFor(cd),d=DAYS[k],c=calTimes(),wd=new Date(cd+'T12:00').getDay(),s=d?S.sessions[sidFor(cd,k)]:null;
          var tm=parseISO(cd);tm.setDate(tm.getDate()+1);var td=iso(tm),tk=dayKeyFor(td),tD=DAYS[tk],twd=tm.getDay();
          var items=d?dayOrder(k,cd,s).filter(function(x){return !isSkipped(s,x);}).map(function(x){return itemFor(k,x,cd);}).filter(function(i){return i&&i.type!=='cardio'&&EX[i.ex];}).map(function(i){return {n:EX[i.ex].n,d:i.sets+' × '+i.reps,a:i.adj?1:0};}):[];
          var da=d?dayAdj(cd,k):null;
          return JSON.stringify({key:d?k:null,title:d?dayName(k):null,items:items,name:userName(),time:(window.calT&&calT('k:'+k))||((wd===0||wd===6)?c.we:c.wk),
            started:s&&s.started||0,finished:s&&s.finished||0,adj:da?da.lvl:null,
            next:tD?{key:tk,title:dayName(tk),time:(window.calT&&calT('k:'+tk))||((twd===0||twd===6)?c.we:c.wk)}:null,
            yoga:!d&&k==='Y'?{done:Object.values(S.sessions).some(function(x){return x&&x.date===cd&&x.yoga;})}:null,
            nextActs:(!tD&&tk==='Y'?['Yoga']:[]).concat(actsFor(td).map(actName)),
            acts:actsFor(cd).map(function(a){return {n:actName(a),sp:a.sp,min:+a.min||60,int:+a.int||1,done:actDone(cd,a.id)};})});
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
        time = o["time"] as? String
        exercises = (o["items"] as? [[String: Any]] ?? []).map {
            HomeExercise(name: $0["n"] as? String ?? "", dose: $0["d"] as? String ?? "", cut: ($0["a"] as? NSNumber)?.intValue == 1)
        }
        adj = (o["adj"] as? NSNumber)?.intValue
        var list = (o["acts"] as? [[String: Any]] ?? []).map {
            HomeAct(name: $0["n"] as? String ?? "Sport", sport: $0["sp"] as? String ?? "", minutes: ($0["min"] as? NSNumber)?.intValue ?? 60,
                    intensity: ($0["int"] as? NSNumber)?.intValue ?? 1, done: ($0["done"] as? Bool) ?? false)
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

// Ein Eintrag auf der Energiekurve: erledigtes Training (aus Apple Health) oder geplantes (Plan, eigene Sportarten)
struct EnergyItem: Identifiable {
    let id = UUID()
    let start: Date
    let end: Date
    let label: String
    let symbol: String
    var cost = 0.0      // nur geplante: wie viel Energie es voraussichtlich kostet
    var done = false
}

struct EnergyPlan {
    var points: [CoachEnergyPoint] = []
    var items: [EnergyItem] = []
    var bedtime = Date()
    var left = 0.0
    var cost: Double { items.filter { !$0.done }.reduce(0) { $0 + $1.cost } }
    var planned: [EnergyItem] { items.filter { !$0.done } }

    @MainActor static func make(_ e: CoachEnergy, train: HomeTraining, night: CoachNight?, workouts: [CoachWorkout]) -> EnergyPlan {
        let cal = Calendar.current, now = Date()
        var p = EnergyPlan()
        // Schlafenszeit: wie letzte Nacht (wenn abends), sonst 23 Uhr
        var bh = 23, bm = 0
        if let n = night {
            let c = cal.dateComponents([.hour, .minute], from: n.bed)
            if let h = c.hour, h >= 20 { bh = h; bm = c.minute ?? 0 }
        }
        p.bedtime = cal.date(bySettingHour: bh, minute: bm, second: 0, of: now) ?? now
        let dayStart = cal.startOfDay(for: now)

        // Erledigt: Trainings aus Apple Health (Watch) von heute
        for w in workouts where w.end > dayStart {
            p.items.append(EnergyItem(start: w.start, end: w.end, label: w.name, symbol: w.symbol, done: true))
        }
        func recorded(_ a: Date, _ b: Date) -> Bool { p.items.contains { $0.done && $0.start < b && $0.end > a } }

        let parts = (train.time ?? "17:00").split(separator: ":").compactMap { Int($0) }
        let planned = cal.date(bySettingHour: parts.first ?? 17, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: now) ?? now
        var next = planned   // eigene Sportarten kommen nach dem Krafttraining

        // Krafttraining aus dem Plan
        if let key = train.dayKey {
            let label = PlanFocus.shared.title(key)
            if let s = train.started, let f = train.finished {
                if !recorded(s, f) { p.items.append(EnergyItem(start: s, end: f, label: label, symbol: "dumbbell.fill", done: true)) }
            } else {
                let count = Double(max(train.exercises.count, 4))
                var start = train.started ?? planned
                if train.started == nil && start < now { start = now.addingTimeInterval(1800) }
                let end = max(start.addingTimeInterval(3600), now.addingTimeInterval(900))
                if start < p.bedtime {
                    p.items.append(EnergyItem(start: start, end: end, label: label, symbol: "dumbbell.fill", cost: CoachMath.clamp(8 + 2.5 * count, 12, 30)))
                    next = end
                }
            }
        }
        // Eigene Sportarten (Padel, Fußball …) mit Dauer und Intensität
        for a in train.acts where !a.done {
            let start = max(next, planned)
            let end = start.addingTimeInterval(Double(a.minutes) * 60)
            next = end
            guard end > now, start < p.bedtime, !recorded(start, end) else { continue }
            let perHour = [8.0, 15, 22][min(2, max(0, a.intensity - 1))]
            p.items.append(EnergyItem(start: start, end: end, label: a.name, symbol: a.symbol, cost: perHour * Double(a.minutes) / 60))
        }
        p.items.sort { $0.start < $1.start }
        p.forecast(from: e.now)
        return p
    }

    // Vorschau bis zum Schlafen: Grundverbrauch weiter, geplante Einheiten kosten zusätzlich
    mutating func forecast(from start: Double) {
        let now = Date()
        var level = start, x = now
        points = [CoachEnergyPoint(t: now, v: level)]
        while x < bedtime {
            let nx = min(bedtime, x.addingTimeInterval(900))
            var cost = nx.timeIntervalSince(x) / 3600 * CoachEnergy.perHour
            for w in planned {
                let a = max(x, w.start), b = min(nx, w.end)
                let len = w.end.timeIntervalSince(w.start)
                if b > a && len > 0 { cost += w.cost * b.timeIntervalSince(a) / len }
            }
            level = max(0, level - cost)
            x = nx
            points.append(CoachEnergyPoint(t: x, v: level))
        }
        left = level
    }

    // „Training simulieren“: dieselbe Vorschau mit einer zusätzlichen Einheit nach dem schon Geplanten
    // (frühestens in 30 Minuten). nil, wenn sie vor dem Schlafengehen nicht mehr passt.
    func simulated(_ sim: EnergySim, energy: CoachEnergy) -> (plan: EnergyPlan, item: EnergyItem)? {
        let now = Date()
        let after = planned.map(\.end).max() ?? now
        let start = max(now.addingTimeInterval(1800), after)
        let end = start.addingTimeInterval(Double(sim.minutes) * 60)
        guard start < bedtime.addingTimeInterval(-1800) else { return nil }
        let item = EnergyItem(start: start, end: end, label: sim.title, symbol: sim.symbol, cost: sim.cost)
        var p = self
        p.items.append(item)
        p.items.sort { $0.start < $1.start }
        p.forecast(from: energy.now)
        return (p, item)
    }
}

// Was sich mit „Training simulieren“ durchspielen lässt (Kosten wie im Energie-Modell:
// Krafttraining 8 + 2,5 je Übung, eigene Sportarten 8 / 15 / 22 % je Stunde nach Intensität)
enum EnergySim: String, CaseIterable, Identifiable {
    case strength, run, bike, yoga
    var id: String { rawValue }
    var title: String { ["Krafttraining", "Laufen", "Radfahren", "Yoga"][index] }
    var short: String { ["Kraft", "Laufen", "Rad", "Yoga"][index] }
    var minutes: Int { [60, 30, 45, 30][index] }
    var symbol: String { ["dumbbell.fill", "figure.run", "figure.outdoor.cycle", "figure.yoga"][index] }
    var cost: Double { [23, 11, 11, 4][index] }
    private var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

// Karte mit der Energiekurve über den ganzen Tag (0–24 Uhr), ganz oben auf Home:
// Schlaf (lila), erledigtes Training (orange), Geplantes (orange gestrichelt) und die Vorschau bis zum Schlafen.
// Im Light Mode hell (Minze), im Dark Mode dunkel (Jonas 2026-12-09). „Training simulieren“ zeigt gestrichelt,
// wie eine zusätzliche Einheit die Energie bis zum Schlafengehen verändert.
struct EnergyCard: View {
    let energy: CoachEnergy
    let plan: EnergyPlan
    @State private var info = false
    @State private var sim: EnergySim?
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }
    private static let violet = Color(red: 0.37, green: 0.36, blue: 0.9)
    private var violetText: Color { dark ? Color(red: 0.62, green: 0.6, blue: 0.98) : Color(red: 0.33, green: 0.31, blue: 0.82) }
    private var simColor: Color { dark ? Color(red: 1, green: 0.42, blue: 0.27) : Color(red: 0.91, green: 0.3, blue: 0.15) }

    // Verlauf wie bisher; im Light Mode etwas kräftiger, damit Gelb auf dem hellen Grund lesbar bleibt
    private var gradient: LinearGradient {
        let c: [Color] = dark
            ? [Self.violet, Color(red: 0.39, green: 0.82, blue: 1), Color(red: 0.2, green: 0.78, blue: 0.35), Color(red: 1, green: 0.84, blue: 0.04), Color(red: 1, green: 0.62, blue: 0.04)]
            : [Color(red: 0.35, green: 0.34, blue: 0.84), Color(red: 0.18, green: 0.66, blue: 0.88), Color(red: 0.13, green: 0.63, blue: 0.31), Color(red: 0.85, green: 0.64, blue: 0), Color(red: 0.91, green: 0.53, blue: 0.04)]
        return LinearGradient(colors: c, startPoint: .leading, endPoint: .trailing)
    }

    private var background: AnyShapeStyle {
        dark ? AnyShapeStyle(Color(red: 0.06, green: 0.07, blue: 0.08))
             : AnyShapeStyle(LinearGradient(colors: [Color(red: 0.875, green: 0.945, blue: 0.918), Color(red: 0.953, green: 0.969, blue: 0.957)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var simulated: (plan: EnergyPlan, item: EnergyItem)? { sim.flatMap { plan.simulated($0, energy: energy) } }

    // Immer der ganze Tag von 0 bis 24 Uhr; hat der Schlaf vor Mitternacht begonnen, startet die Achse dort
    private var domain: ClosedRange<Date> {
        let cal = Calendar.current
        let day = cal.startOfDay(for: Date())
        var lo = day
        if let b = energy.bed, b < day { lo = cal.date(bySettingHour: cal.component(.hour, from: b), minute: 0, second: 0, of: b) ?? b }
        return lo...day.addingTimeInterval(24 * 3600)
    }

    private var ticks: [Date] {
        let day = Calendar.current.startOfDay(for: Date())
        return stride(from: 0, through: 24, by: 3).map { day.addingTimeInterval(Double($0) * 3600) }
    }

    var body: some View {
        let charge = Int((energy.atWake - energy.start).rounded())
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("AKTUELLE ENERGIE").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(Int(energy.now.rounded()))").scaledFont(size: 34, weight: .heavy, design: .rounded).monospacedDigit()
                        Text("%").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    if energy.bed != nil { Text("+\(charge) im Schlaf").foregroundStyle(violetText) }
                    if energy.spent >= 1 { Text("−\(Int(energy.spent.rounded())) durch Aktivität").foregroundStyle(Color.orange) }
                    if let s = simulated {
                        (Text("Beim Schlafengehen ca. ") + Text("\(Int(s.plan.left.rounded())) %").bold().foregroundColor(simColor))
                    } else {
                        Text("Beim Schlafengehen ca. \(Int(plan.left.rounded())) %")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            chart.frame(height: 130)
            legend
            simRow
            if info {
                Text("Die Energie lädt sich im Schlaf auf (je besser der Schlaf, desto mehr) und sinkt tagsüber: ein bisschen pro Stunde, mehr bei Training, Sport und vielen Schritten. Die gestrichelte Linie zeigt, wie es bis zum Schlafengehen weitergeht, wenn du dein geplantes Training machst.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(background, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(dark ? 0.18 : 0), radius: 14, x: 0, y: 8)
        .foregroundStyle(.primary)
        .animation(.smooth(duration: 0.35), value: sim)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { info.toggle() } }
        .accessibilityAddTraits(.isButton)
    }

    // „Training simulieren“: Menü mit Sportarten; aktiv zeigt es die Einheit als Chip und den Unterschied
    @ViewBuilder private var simRow: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(EnergySim.allCases) { s in
                    Button { sim = s } label: { Label("\(s.title) · \(s.minutes) min", systemImage: s.symbol) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: sim?.symbol ?? "dumbbell.fill").symbolA11y(sim?.symbol ?? "dumbbell.fill")
                    if let s = sim, let it = simulated?.item {
                        Text("\(s.short) · \(s.minutes) min · \(it.start.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text(sim == nil ? "Training simulieren" : "Passt heute nicht mehr")
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(sim == nil ? Color.primary : Color.white)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(sim == nil ? AnyShapeStyle(Color.primary.opacity(0.08)) : AnyShapeStyle(simColor), in: Capsule())
            }
            if sim != nil {
                Button { sim = nil } label: {
                    Image(systemName: "xmark").symbolA11y("xmark").font(.caption.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Simulation zurücksetzen")
            }
            Spacer(minLength: 0)
        }
        if let s = simulated {
            let diff = Int((plan.left - s.plan.left).rounded())
            Text("Mit \(s.item.label) gehst du mit etwa \(Int(s.plan.left.rounded())) % statt \(Int(plan.left.rounded())) % ins Bett (−\(diff)). Für morgen zählt vor allem, wie gut du danach schläfst.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .transition(.opacity)
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            key(Self.violet.opacity(0.6), "Schlaf")
            if plan.items.contains(where: \.done) { key(Color.orange.opacity(0.7), "Training") }
            if !plan.planned.isEmpty { key(Color.orange.opacity(0.25), "Geplant", dashed: true) }
            HStack(spacing: 4) {
                Capsule().fill(Color.gray).frame(width: 4, height: 3)
                Capsule().fill(Color.gray).frame(width: 4, height: 3)
                Text("Vorschau")
            }
            Spacer(minLength: 0)
            Image(systemName: info ? "chevron.up" : "info.circle").symbolA11y(info ? "chevron.up" : "info.circle").foregroundStyle(.secondary)
        }
        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private func key(_ c: Color, _ text: String, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 12, height: 9)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.orange, style: StrokeStyle(lineWidth: 1, dash: [2, 2])).opacity(dashed ? 1 : 0))
            Text(text)
        }
    }

    private var chart: some View {
        Chart {
            if let b = energy.bed, let w = energy.wake {
                RectangleMark(xStart: .value("von", b), xEnd: .value("bis", w), yStart: .value("u", 0), yEnd: .value("o", 100))
                    .foregroundStyle(Self.violet.opacity(0.16))
                    .cornerRadius(6)
                    .annotation(position: .overlay, alignment: .topLeading) {
                        Image(systemName: "moon.zzz.fill").symbolA11y("moon.zzz.fill").font(.caption2).foregroundStyle(violetText).padding(5)
                    }
            }
            ForEach(plan.items) { w in
                RectangleMark(xStart: .value("von", w.start), xEnd: .value("bis", max(w.end, w.start.addingTimeInterval(1200))), yStart: .value("u", 0), yEnd: .value("o", 100))
                    .foregroundStyle(Color.orange.opacity(w.done ? 0.3 : 0.13))
                    .cornerRadius(6)
                    .annotation(position: .overlay, alignment: .top) {
                        Image(systemName: w.symbol).symbolA11y(w.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(Color.orange).padding(.top, 5)
                    }
            }
            if let it = simulated?.item {
                RectangleMark(xStart: .value("von", it.start), xEnd: .value("bis", it.end), yStart: .value("u", 0), yEnd: .value("o", 100))
                    .foregroundStyle(simColor.opacity(0.16))
                    .cornerRadius(6)
                    .annotation(position: .overlay, alignment: .top) {
                        Image(systemName: it.symbol).symbolA11y(it.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(simColor).padding(.top, 5)
                    }
            }
            RuleMark(x: .value("jetzt", Date()))
                .foregroundStyle(Color.primary.opacity(0.25))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ForEach(energy.points) { pt in
                LineMark(x: .value("Zeit", pt.t), y: .value("Energie", pt.v), series: .value("Teil", "bisher"))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round))
                    .foregroundStyle(gradient)
            }
            ForEach(plan.points) { pt in
                LineMark(x: .value("Zeit", pt.t), y: .value("Energie", pt.v), series: .value("Teil", "Vorschau"))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                    .foregroundStyle(Color.gray.opacity(sim == nil ? 1 : 0.5))
            }
            if let s = simulated {
                ForEach(s.plan.points) { pt in
                    LineMark(x: .value("Zeit", pt.t), y: .value("Energie", pt.v), series: .value("Teil", "Simulation"))
                        .interpolationMethod(.catmullRom)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 4]))
                        .foregroundStyle(simColor)
                }
            }
            if let last = energy.points.last {
                PointMark(x: .value("Zeit", last.t), y: .value("Energie", last.v))
                    .symbolSize(160)
                    .foregroundStyle(dark ? Color.white : Color(red: 0.91, green: 0.53, blue: 0.04))
                    .annotation(position: .overlay) {
                        Circle().fill(Color.green.opacity(0.25)).frame(width: 26, height: 26)
                    }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 50, 100]) { v in
                AxisGridLine().foregroundStyle(Color.primary.opacity(0.1))
                AxisValueLabel { if let n = v.as(Int.self) { Text("\(n)").font(.caption2).foregroundStyle(.secondary) } }
            }
        }
        .chartXAxis {
            AxisMarks(values: ticks) { v in
                AxisTick(length: 3).foregroundStyle(Color.primary.opacity(0.2))
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        let h = Calendar.current.component(.hour, from: d)
                        Text(h == 0 && d > Date() ? "24" : "\(h)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// Die eine Tageskarte: Empfehlung aus Erholung (Uhrdaten) und Energie bis zum Abend,
// darunter die Gründe als Chips, das geplante Training mit Start und die Belastung heute.
struct TodayCard: View {
    let t: CoachToday?
    let plan: EnergyPlan?
    @ObservedObject var train: HomeTraining
    let greet: UINode?
    @ObservedObject var week: HomeWeek
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared

    private struct Rec { var symbol: String; var headline: String; var text: String; var level: Int?; var night = false; var note: String? = nil }

    private var planned: Bool { train.dayKey != nil && train.finished == nil }

    // „Yoga“, „Yoga und Padel“
    private static func and(_ n: [String]) -> String { n.count > 1 ? n.dropLast().joined(separator: ", ") + " und " + n.last! : n.first ?? "" }

    // Tag ohne Krafttraining, aber mit eigener Sportart (Yoga, Padel …): kein Ruhetag, sondern diese Einheit,
    // dosiert nach Erholung. Lockeres zählt als aktive Erholung und passt auch, wenn die Erholung niedrig ist.
    private func actRec(_ t: CoachToday?, _ left: String) -> Rec? {
        let all = train.acts
        guard !all.isEmpty else { return nil }
        let open = all.filter { !$0.done }
        if open.isEmpty {
            return Rec(symbol: "checkmark.seal.fill", headline: "\(Self.and(all.map(\.name))) geschafft",
                       text: "Gut gemacht. Für den Rest des Tages reicht lockere Bewegung, iss genug und geh rechtzeitig ins Bett." + left, level: nil)
        }
        let name = Self.and(open.map(\.name)), mx = open.map(\.intensity).max() ?? 1
        let mins = open.reduce(0) { $0 + $1.minutes }
        let dur = mins % 60 == 0 ? "\(mins / 60) h" : mins > 60 ? "\(mins / 60) h \(mins % 60) min" : "\(mins) min"
        let head = "Heute: \(name)"
        guard let l = t?.level else {
            return Rec(symbol: open[0].symbol, headline: head, text: "\(dur) \(mx == 1 ? "locker" : "Sport") geplant. Verbinde Apple Health, dann passt celado die Empfehlung an deine Erholung an.", level: nil)
        }
        let text: String
        if mx == 1 {
            text = l >= 1 ? "\(dur) locker geplant. Das zählt als aktive Erholung und passt gut zu deinen Werten."
                          : "\(dur) locker geplant, und das passt gerade gut: Lockere Bewegung fördert die Erholung. Bleib bei ruhigen Varianten und lass anstrengende Teile weg."
        } else if l >= 2 {
            text = "\(dur) geplant. Du bist gut erholt, gib ruhig Gas. Vorher gut essen und genug trinken."
        } else if l == 1 {
            text = "\(dur) geplant. Deine Erholung passt, geh es wie gewohnt an."
        } else {
            text = "\(dur) geplant, aber dein Körper ist noch nicht ganz erholt. Mach es heute lockerer oder kürzer, ohne Sprints und Vollgas."
        }
        return Rec(symbol: open[0].symbol, headline: head, text: text + left, level: nil)
    }

    // MARK: Abend und Nacht: Schlafenszeit aus dem Schlafplan (Aufwachzeit + Bedarf heute Nacht + Abschalten)
    private struct Bed { var wind: Date; var bed: Date; var wake: Date; var need: Double }

    private func bedtime(_ now: Date) -> Bed {
        let d = UserDefaults.standard, cal = Calendar.current
        let wake = d.object(forKey: SleepPlan.wakeKey) as? Int ?? 420, wind = d.object(forKey: SleepPlan.windKey) as? Int ?? 30
        let need = SleepPlan.tonight().total
        // nächstes Aufwachen: heute früh, wenn es noch davor ist, sonst morgen
        var w = cal.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: now) ?? now
        if w <= now { w = cal.date(byAdding: .day, value: 1, to: w) ?? w }
        let bed = w.addingTimeInterval(-need * 60)
        return Bed(wind: bed.addingTimeInterval(-Double(wind) * 60), bed: bed, wake: w, need: need)
    }

    // Nacht-Modus: ab 15 min vor dem Abschalten bis zum Aufwachen (solange die Nacht noch nicht in Health steht)
    private func nightRec(_ now: Date) -> Rec? {
        let h = Calendar.current.component(.hour, from: now)
        // vormittags nur, solange Home noch den Stand von gestern zeigt (also noch nicht aufgewacht/synchronisiert)
        guard h >= 12 || t?.carryDay != nil || (t?.night == nil && h < 5) else { return nil }
        if train.started != nil && train.finished == nil { return nil }   // laufendes Training geht vor
        let b = bedtime(now)
        guard now >= b.wind.addingTimeInterval(-900) else { return nil }
        let clock = CoachMath.clock
        // abends das Training von morgen, nach Mitternacht das von heute (der Kalendertag hat schon gewechselt)
        let early = h < 12
        var tomorrow = ""
        if let k = early ? train.dayKey : train.nextKey {
            let title = early ? train.title : train.nextTitle, time = early ? train.time : train.nextTime
            tomorrow = (early ? " Heute" : " Morgen") + " steht " + (title ?? PlanFocus.shared.title(k)) + (time.map { " um \($0) Uhr" } ?? "") + " an."
        } else {
            let a = early ? train.acts.map(\.name) : train.nextActs
            if !a.isEmpty { tomorrow = (early ? " Heute" : " Morgen") + " steht \(Self.and(a)) an." }
        }
        let hard = (t?.strain.value ?? 0) >= 60 ? " Nach der hohen Belastung \(early ? "gestern" : "heute") braucht dein Körper den Schlaf besonders." : ""
        if now < b.bed {
            let mins = Int(b.bed.timeIntervalSince(now) / 60)
            return Rec(symbol: "moon.stars.fill", headline: "Bereit machen fürs Bett",
                       text: "Für \(CoachMath.hm(b.need)) Schlaf bis \(clock(b.wake)) solltest du um \(clock(b.bed)) im Bett liegen, also in \(mins) min. Handy außer Reichweite laden, Licht dimmen, Zimmer kühl." + hard + tomorrow,
                       level: nil, night: true)
        }
        let left = b.wake.timeIntervalSince(now) / 60
        let short = b.need - left
        var text = "Es ist \(clock(now)). Wenn du jetzt einschläfst, bleiben bis \(clock(b.wake)) noch \(CoachMath.hm(left))"
        text += short >= 15 ? ", \(CoachMath.hm(short)) weniger als du heute Nacht brauchst." : ". Das reicht für heute Nacht."
        text += hard
        return Rec(symbol: "bed.double.fill", headline: h >= 22 || h < 5 ? "Gute Nacht" : "Zeit zu schlafen", text: text + tomorrow, level: nil, night: true,
                   note: t?.carryDay != nil ? "Die Ringe zeigen noch den Stand von gestern. Nach dem Aufwachen rechnet celado Schlaf und Erholung neu." : nil)
    }

    private func rec(_ now: Date) -> Rec {
        if let n = nightRec(now) { return n }
        // Pause (krank, verletzt, Auszeit): ruhige Karte statt Training, kein Ziel, die Serie bleibt
        if let p = t?.pause {
            let days = (Calendar.current.dateComponents([.day], from: GlowrepShared.date(p.from, time: "12:00") ?? now, to: now).day ?? 0) + 1
            return Rec(symbol: p.symbol, headline: t?.headline ?? "Pause", text: (t?.advice ?? "") + (days > 1 ? " Tag \(days) der Pause." : ""), level: nil)
        }
        let tag = train.dayKey.map { PlanFocus.shared.title($0) } ?? "dein Training"
        if train.started != nil && train.finished == nil {
            let m = Int(now.timeIntervalSince(train.started ?? now) / 60)
            return Rec(symbol: "figure.strengthtraining.traditional", headline: "Training läuft",
                       text: "\(tag) läuft seit \(m) min. Tippe auf Weiter, um zur aktuellen Übung zu springen.", level: t?.level)
        }
        if train.finished != nil {
            let spent = Int((t?.energy?.spent ?? 0).rounded())
            return Rec(symbol: "checkmark.seal.fill", headline: "Training geschafft",
                       text: spent >= 5 ? "Das hat dich rund \(spent) % Energie gekostet. Iss genug Eiweiß und geh früh ins Bett, dann bist du morgen wieder voll da."
                                        : "Gut gemacht. Eiweiß und früh ins Bett laden dich bis morgen wieder auf.", level: nil)
        }
        guard let t = t else {
            if train.dayKey == nil, let a = actRec(nil, "") { return a }
            // Den Satz aus der Fitness-Seite nur nehmen, wenn er zum heutigen Tag passt: er kann noch vom Stand vor dem
            // Einrichten sein („Heute steht Tag A an“ + „Ruhetag …“, KI-Tester aylin 14.12.2026)
            let g = greet?.str("text")
            let fits = g.map { $0.contains("Ruhetag") == (train.dayKey == nil) } ?? false
            return Rec(symbol: "dumbbell.fill", headline: train.dayKey == nil ? "Heute: Ruhetag" : "Heute steht \(tag) an",
                       text: fits ? (g ?? "") : "Verbinde Apple Health, dann passt celado das Training an deine Erholung an.", level: nil)
        }
        if train.dayKey == nil {
            if t.level == -1 { return Rec(symbol: t.symbol, headline: t.headline, text: t.advice, level: -1) }
            let left = plan.map { " Bis zum Abend bleiben dir rund \(Int($0.left.rounded())) % Energie." } ?? ""
            if let a = actRec(t, left) { return a }
            return Rec(symbol: "leaf.fill", headline: "Heute: Ruhetag",
                       text: ((t.level ?? 1) >= 1 ? "Kein Training geplant. Ein Spaziergang oder Yoga hält dich locker in Bewegung." : "Kein Training geplant, und das passt: Dein Körper braucht Ruhe. Geh heute früh ins Bett.") + left,
                       level: nil)
        }
        var r = Rec(symbol: t.symbol, headline: t.headline, text: t.advice, level: t.level)
        let extra = train.acts.filter { !$0.done }.map(\.name)
        if !extra.isEmpty { r.text += " Danach steht noch \(Self.and(extra)) an." }
        // Geplante Uhrzeit ist schon 90 min vorbei und noch nicht gestartet: Training noch offen
        if train.started == nil, let time = train.time, let at = GlowrepShared.date(GlowrepShared.day(now), time: time),
           now > at.addingTimeInterval(5400), (t.level ?? 0) >= 0 {
            let b = bedtime(now)
            let mins = b.wind.timeIntervalSince(now) / 60
            r.symbol = "clock.badge.exclamationmark"
            r.headline = "Training noch offen"
            r.text = "\(tag) stand für \(time) Uhr an." + (mins >= 75
                ? " Bis zum Abschalten um \(CoachMath.clock(b.wind)) bleiben noch \(CoachMath.hm(mins)). Eine kompakte Einheit passt noch rein."
                : " Bis zum Abschalten ist es knapp. Verschieb es lieber auf morgen, Schlaf bringt dir heute mehr.")
            return r
        }
        guard let p = plan, (t.level ?? 0) >= 0 else { return r }
        let left = Int(p.left.rounded())
        let when = train.started != nil ? "Mit dem laufenden Training" : p.planned.first.map { "Mit \(tag) um \(CoachMath.clock($0.start)) Uhr" } ?? "Mit dem Training"
        if left < 10, let l = t.level, l >= 1 {
            // Erholt, aber die Energie reicht nicht bis zum Abend: eine Stufe runter
            r.level = l - 1
            r.symbol = "battery.25percent"
            if l == 2 {
                r.headline = "Heute: wie geplant, nicht steigern"
                r.text = "Erholt bist du, aber deine Energie ist heute schon weit runter. \(when) wärst du abends fast leer (\(left) %). Trainiere wie geplant, ohne mehr Gewicht."
            } else {
                r.headline = "Heute: kompakt trainieren"
                r.text = "Erholt bist du, aber deine Energie ist heute schon weit runter. \(when) wärst du abends fast leer (\(left) %). Nimm 10 % weniger Gewicht oder lass den letzten Satz weg."
            }
        } else {
            r.text += left >= 25 ? " \(when) bist du abends noch bei rund \(left) %."
                    : " \(when) bist du abends bei rund \(left) %, also heute früh schlafen."
        }
        return r
    }

    var body: some View {
        // jede Minute neu: die Karte wechselt mit der Tageszeit (Training, Abend, Nacht)
        TimelineView(.everyMinute) { ctx in card(rec(ctx.date)) }
    }

    @ViewBuilder private func card(_ r: Rec) -> some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: r.symbol).symbolA11y(r.symbol).foregroundStyle(r.night ? Color.indigo : theme.day)
                        .contentTransition(.symbolEffect(.replace))
                    Text(r.headline).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                }
                Text(r.text).font(.subheadline).foregroundStyle(.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                if let note = r.note {
                    Label(note, systemImage: "clock.arrow.circlepath")
                        .font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                if let chips = t?.chips, !chips.isEmpty, train.finished == nil, !r.night {
                    HStack(spacing: 6) {
                        ForEach(chips) { c in
                            Text(c.text).font(.caption.weight(.semibold))
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .foregroundStyle(c.tone > 0 ? Color.green : c.tone < 0 ? Color.orange : Color.secondary)
                                .background((c.tone > 0 ? Color.green : c.tone < 0 ? Color.orange : Color.gray).opacity(0.14), in: Capsule())
                                .lineLimit(1)
                        }
                    }
                    .padding(.top, 2)
                }
                if planned && !r.night && t?.pause == nil {
                    if !train.exercises.isEmpty {
                        Divider().padding(.top, 4)
                        HStack {
                            Text(train.title ?? train.dayKey.map { PlanFocus.shared.title($0) } ?? "Training")
                                .font(.caption.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                        }
                        VStack(spacing: 0) {
                            ForEach(Array(train.exercises.prefix(3).enumerated()), id: \.element.id) { i, ex in
                                if i > 0 { Divider() }
                                HStack {
                                    Text(ex.name).lineLimit(1); Spacer()
                                    if ex.cut { Text("−1").font(.caption.weight(.bold)).foregroundStyle(theme.day) }
                                    Text(ex.dose).fontWeight(.semibold).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .font(.subheadline).padding(.vertical, 7)
                            }
                            if train.exercises.count > 3 {
                                Divider()
                                HStack { Text("+ \(train.exercises.count - 3) weitere").foregroundStyle(.secondary); Spacer() }.font(.subheadline).padding(.vertical, 7)
                            }
                        }
                    }
                    // Empfehlung mit einem Tipp fürs Training übernehmen: Startgewichte und Sätze passen sich an
                    if let l = r.level, l == 0 || l == 2, train.started == nil {
                        AdjustRow(level: l, active: train.adj) { v in
                            engine.js("setDayAdj(\(v.map(String.init) ?? "null"))")
                            Task { try? await Task.sleep(for: .milliseconds(250)); await train.load(engine, force: true) }
                        }
                    }
                    HStack {
                        if let l = r.level {
                            Label(l >= 2 ? "Gewicht +5 % möglich" : l == 1 ? "Gewicht wie geplant" : l == 0 ? "Gewicht −10 %" : "Heute lieber Pause", systemImage: "scalemass")
                                .font(.footnote.weight(.semibold)).foregroundStyle(l >= 1 ? Color.green : Color.orange)
                        }
                        Spacer()
                        Button(train.started != nil ? "Weiter" : "Start") { engine.show("today") }
                            .fontWeight(.semibold)
                            .glowStyle(prominent: true)
                            .buttonBorderShape(.capsule)
                    }
                    .padding(.top, 2)
                }
                if let tg = t?.strainTarget, let sv = t?.strain.value, !r.night {
                    Divider().padding(.vertical, 2)
                    StrainTargetBar(value: sv, target: tg)
                }
                // Pause beenden, oder bei Infekt-Zeichen / „krank“ eine Pause anbieten
                if !r.night {
                    if t?.pause != nil {
                        Button("Pause beenden") { Task { await week.setPause(nil, engine) } }
                            .fontWeight(.semibold).glowStyle(prominent: false).buttonBorderShape(.capsule)
                            .padding(.top, 2)
                    } else if t?.level == -1 {
                        PauseMenu(week: week, label: "Pause starten")
                            .padding(.top, 2)
                    }
                }
            }
        }
    }
}

// „Übernehmen“: Empfehlung des Tages ins Training holen (Web-App setDayAdj), „Zurück“ nimmt sie wieder raus
struct AdjustRow: View {
    let level: Int
    let active: Int?
    let set: (Int?) -> Void
    @ObservedObject private var theme = GlowTheme.shared

    var body: some View {
        let on = active == level
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: on ? "checkmark.circle.fill" : level == 0 ? "arrow.down.circle" : "arrow.up.circle").symbolA11y(on ? "checkmark.circle.fill" : level == 0 ? "arrow.down.circle" : "arrow.up.circle")
                .font(.title3).foregroundStyle(theme.day)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 1) {
                Text(on ? "Angepasst für heute" : level == 0 ? "Leichter trainieren?" : "Heute steigern?")
                    .font(.subheadline.weight(.semibold))
                Text(level == 0 ? "Ein Satz weniger pro Übung, Startgewicht −10 %" : "Startgewicht +5 % bei allen Gewichtsübungen")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Button(on ? "Zurück" : "Übernehmen") { set(on ? nil : level) }
                .font(.subheadline.weight(.semibold))
                .glowStyle(prominent: !on).buttonBorderShape(.capsule).controlSize(.small)
        }
        .padding(10)
        .background(Color(uiColor: .tertiarySystemFill).opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .sensoryFeedback(.success, trigger: on)
        .animation(.snappy, value: on)
    }
}

// Pause mit Grund starten (zählt für die Serie, das Ziel ruht)
struct PauseMenu: View {
    @ObservedObject var week: HomeWeek
    var label = "Pause"
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Menu {
            Button { Task { await week.setPause("krank", engine) } } label: { Label("Krank", systemImage: "cross.case") }
            Button { Task { await week.setPause("verletzt", engine) } } label: { Label("Verletzt", systemImage: "bandage") }
            Button { Task { await week.setPause("pause", engine) } } label: { Label("Auszeit", systemImage: "leaf") }
        } label: {
            Label(label, systemImage: "pause.circle").font(.subheadline.weight(.semibold))
        }
        .glowStyle(prominent: false).buttonBorderShape(.capsule)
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
                    HStack(spacing: 8) {
                        Image(systemName: "face.smiling").symbolA11y("face.smiling").foregroundStyle(.secondary)
                        Text("Befinden heute: ").foregroundColor(.secondary) + Text(f.title).fontWeight(.semibold)
                        Spacer()
                        if f == .sick { PauseMenu(week: week, label: "Pause").controlSize(.small) }
                        Button("Ändern") { withAnimation(.snappy) { editing = true } }
                            .font(.subheadline).tint(.secondary)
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

struct RhythmCard: View {
    let t: CoachToday?
    @ObservedObject var week: HomeWeek
    @ObservedObject private var theme = GlowTheme.shared

    private func date(_ d: String) -> Date { GlowrepShared.date(d, time: "12:00") ?? Date() }

    private var status: (title: String, text: String)? {
        if t?.pause != nil { return ("Pause", "Dein Rhythmus ruht, bis es dir besser geht. Danach wächst der Bereich langsam mit dir wieder an.") }
        guard let last = t?.path.last else { return nil }
        switch last.state {
        case 1: return ("Mehr als gewohnt", "Die letzten Tage waren mehr, als dein Körper gewohnt ist. Ein ruhiger Tag hält dich im Rhythmus.")
        case -1: return ("Weniger als gewohnt", "Du hast Luft nach oben. Ein Training oder eine längere Runde bringt dich zurück in deinen Bereich.")
        default: return ("Im Rhythmus", "Deine Belastung passt zu dem, was dein Körper gewohnt ist. So wirst du stetig stärker.")
        }
    }

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("DEIN RHYTHMUS").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Spacer()
                    if let s = status { Text(s.title).font(.subheadline.weight(.semibold)).foregroundStyle(theme.day) }
                }
                if let pts = t?.path, pts.count >= 2 {
                    Chart {
                        ForEach(pts) { p in
                            AreaMark(x: .value("Tag", date(p.day), unit: .day), yStart: .value("unten", p.lo), yEnd: .value("oben", p.hi))
                                .foregroundStyle(Glow.ink.opacity(0.09))
                                .interpolationMethod(.monotone)
                        }
                        ForEach(pts) { p in
                            LineMark(x: .value("Tag", date(p.day), unit: .day), y: .value("Belastung", p.v))
                                .foregroundStyle(Glow.ink)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                .interpolationMethod(.monotone)
                        }
                        if let l = pts.last {
                            PointMark(x: .value("Tag", date(l.day), unit: .day), y: .value("Belastung", l.v))
                                .foregroundStyle(theme.day).symbolSize(70)
                        }
                    }
                    .chartYAxis(.hidden)
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                            AxisValueLabel(format: .dateTime.day().month(.defaultDigits))
                        }
                    }
                    .chartYScale(domain: 0...max(30, (pts.map(\.hi).max() ?? 30) * 1.15))
                    .frame(height: 92)
                    .accessibilityLabel("Belastung der letzten 14 Tage im Vergleich zu deinem gewohnten Bereich")
                    if let s = status {
                        Text(s.text).font(.subheadline).foregroundStyle(.primary.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    }
                } else if let t = t {
                    let left = max(1, 14 - t.pathDays)
                    Text(t.pathDays == 0 ? "Sobald die Apple Watch Puls oder Schritte liefert, lernt celado deinen gewohnten Bereich."
                         : "celado lernt deinen gewohnten Bereich: noch \(left) \(left == 1 ? "Tag" : "Tage"), dann siehst du hier, ob du im Rhythmus bist.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !week.days.isEmpty {
                    Divider()
                    weekRow
                }
            }
        }
    }

    private var weekRow: some View {
        let past = week.days.filter { !$0.future }
        let ok = past.filter(\.inPlan).count
        let trainDone = week.days.filter { $0.train && ($0.done || $0.act) }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                ForEach(week.days) { d in
                    VStack(spacing: 5) {
                        dot(d)
                        Text(d.label).font(.caption2.weight(d.today ? .bold : .regular)).foregroundStyle(d.today ? Color.primary : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text(line(ok: ok, of: past.count, trainDone: trainDone))
                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            // Krank, verletzt oder Urlaub: Pause einlegen, die Serie bleibt
            if t?.pause == nil && !week.paused {
                PauseMenu(week: week, label: "Pause einlegen")
            }
        }
    }

    private func line(ok: Int, of n: Int, trainDone: Int) -> String {
        var s = "Trainings: \(trainDone) von \(week.need)"
        if n > 0 { s += ok == n ? " · Alle Tage bisher im Plan, Ruhetage zählen mit." : " · \(n - ok == 1 ? "Ein Tag" : "\(n - ok) Tage") anders als geplant, das ist kein Problem." }   // zwei Zahlenpaare verstand niemand (KI-Tester aylin)
        if week.streak > 0 { s += " Serie: \(week.streak) \(week.streak == 1 ? "Woche" : "Wochen")." }
        return s
    }

    private func dot(_ d: WeekPlanDay) -> some View { WeekDayDot(d: d) }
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
                    row("lock.fill", "Bleibt auf dem iPhone", "celado liest nur, schreibt nichts und schickt keine Gesundheitsdaten weg")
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

struct HealthTrends: View {
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(TrendsPeriod.key) private var days = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Zeitraum", selection: $days) {
                Text("7 Tage").tag(7)
                Text("30 Tage").tag(30)
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: days)
            if let t = coach.today, !(t.sleep.long.isEmpty && t.recovery.long.isEmpty && t.strain.long.isEmpty) {
                Text("Gesundheit").font(.title3.bold()).padding(.top, 4)
                ForEach(CoachKind.allCases, id: \.self) { kind in
                    TrendTile(kind: kind, all: CompactHead.score(t, kind)?.long ?? [], days: days)
                }
            }
        }
        .padding(.bottom, 6)
    }
}

// MARK: - Trends: Training, Muskel-Erholung, Muskelbalance, Ziel & Gewicht, Steigerungen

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

struct TrendTile: View {
    let kind: CoachKind
    let all: [CoachPoint]
    let days: Int
    @Environment(\.openTrend) private var openTrend

    private static let today = GlowrepShared.day(Date())
    private func since(_ n: Int) -> String { CoachMath.addDays(Self.today, -(n - 1)) }
    private func avg(_ p: [CoachPoint]) -> Double? { p.isEmpty ? nil : Double(p.map(\.value).reduce(0, +)) / Double(p.count) }

    private var shown: [CoachPoint] { all.filter { $0.day >= since(days) } }

    static func meaning(_ kind: CoachKind, _ a: Double) -> String {
        switch kind {
        case .sleep: return a >= 80 ? "Du schläfst stabil gut." : a >= 60 ? "Solide, mit Luft nach oben. Feste Schlafzeiten helfen am meisten." : "Zu wenig oder unruhiger Schlaf. Das bremst Erholung und Fortschritt."
        case .recovery: return a >= 67 ? "Dein Körper steckt das Training gut weg." : a >= 34 ? "Ausgeglichen: Training und Erholung halten sich die Waage." : "Dein Körper hängt hinterher. Mehr Schlaf oder leichtere Tage helfen."
        case .strain: return a >= 50 ? "Viel Belastung. Plane genug Ruhetage ein." : a >= 25 ? "Ein gesundes Maß an Bewegung." : "Eher ruhig. Etwas mehr Bewegung im Alltag tut gut."
        }
    }

    // Vergleich: 7 Tage mit der Woche davor, 30 Tage letzte 15 mit den ersten 15
    private var delta: (Int, String)? {
        let cur: [CoachPoint], prev: [CoachPoint], label: String
        if days == 7 {
            cur = shown
            prev = all.filter { $0.day >= since(14) && $0.day < since(7) }
            label = "ggü. Vorwoche"
        } else {
            cur = shown.filter { $0.day >= since(15) }
            prev = shown.filter { $0.day < since(15) }
            label = "ggü. den 2 Wochen davor"
        }
        guard cur.count >= 2, prev.count >= 2, let a = avg(cur), let b = avg(prev) else { return nil }
        return (Int((a - b).rounded()), label)
    }

    private func date(_ d: String) -> Date { GlowrepShared.date(d, time: "12:00") ?? Date() }

    var body: some View {
        let pts = shown
        let colors = CoachColors.colors(kind, nil)
        // Button statt NavigationLink: mehrere NavigationLinks in einer Listenzeile gingen alle zugleich auf
        Button { openTrend(.health(kind)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Circle().fill(colors.last ?? .gray).frame(width: 9, height: 9)
                    Text(kind.title).font(.headline)
                    Spacer()
                    if let a = avg(pts) {
                        Text("Ø \(Int(a.rounded()))").font(.title3.weight(.bold)).monospacedDigit()
                    }
                    Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                if pts.isEmpty {
                    Text(kind == .strain ? "Noch keine Pulsdaten der Apple Watch." : "Noch keine Daten in diesem Zeitraum.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Chart {
                        ForEach(pts) { p in
                            BarMark(x: .value("Tag", date(p.day), unit: .day), y: .value(kind.title, p.value))
                                .foregroundStyle(LinearGradient(colors: colors, startPoint: .bottom, endPoint: .top))
                                .cornerRadius(days == 7 ? 5 : 2)
                        }
                        if let a = avg(pts) {
                            RuleMark(y: .value("Schnitt", a))
                                .foregroundStyle(Color.secondary.opacity(0.6))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        }
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxis {
                        AxisMarks(values: [0, 50, 100]) { _ in AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15)) }
                    }
                    .chartXAxis {
                        if days == 7 {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                            }
                        } else {
                            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                                AxisValueLabel(format: .dateTime.day().month(.defaultDigits))
                            }
                        }
                    }
                    .chartXScale(domain: date(since(days)).addingTimeInterval(-12 * 3600)...date(Self.today).addingTimeInterval(12 * 3600))
                    .frame(height: 96)
                    if let dl = delta {
                        let d = dl.0, label = dl.1
                        let good = kind == .strain ? 0 : (d > 0 ? 1 : d < 0 ? -1 : 0)
                        HStack(spacing: 4) {
                            Image(systemName: d > 0 ? "arrow.up.right" : d < 0 ? "arrow.down.right" : "arrow.right").symbolA11y(d > 0 ? "arrow.up.right" : d < 0 ? "arrow.down.right" : "arrow.right")
                            Text("\(d > 0 ? "+" : d < 0 ? "−" : "±")\(abs(d)) \(label)")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(CoachColors.tone(abs(d) < 3 ? 0 : good))
                    }
                    // Zahlen mit Deutung: ein Satz, was der Schnitt für dich heißt
                    if let a = avg(pts) {
                        Text(Self.meaning(kind, a)).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Woche auf Home: Sonntags-Check (sonntags) und Wochenrückblick (Sonntag und Montag)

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
            a4:n4?[a4.trainings/4,a4.sets/4,a4.vol/4]:null,days:weekPlanDays(),need:weekNeed(wk),pause:S.profile.pause||null,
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
        let was = CoachPause.current?.from
        CoachPause.mirror(p)
        paused = p != nil
        if was != (p?["from"] as? String) { GlowrepCoach.shared.recompute() }
    }

    // Pause starten oder beenden (zählt in der Web-App für die Serie, in Swift für Ziel und Tageskarte)
    func setPause(_ why: String?, _ engine: GlowrepEngine) async {
        if let w = why { engine.js("pauseStart(\(jsString(w)))") } else { engine.js("pauseEnd()") }
        CoachPause.mirror(why.map { ["from": CoachPause.current?.from ?? GlowrepShared.day(Date()), "why": $0] })
        paused = why != nil
        GlowrepCoach.shared.recompute()
        try? await Task.sleep(for: .milliseconds(300))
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

// MARK: - Puls-Faden (Home oben, Jonas 2026-12-14)
// Eine einzige senkrechte Linie trägt den Tag: Schlaf der Nacht (Nachtviolett), erledigte Trainings (Glut),
// jetzt (Herzschlag in der Tagesfarbe, schlägt leise), Geplantes (Glut) und Schlafenszeit (offener Kreis).
// Ersetzt Energie-Karte und die drei Kacheln. Jede Zeile öffnet die passende Detailseite,
// den Energieverlauf mit „Training simulieren“ gibt es über den Knopf darunter.
struct PulseThread: View {
    let t: CoachToday
    let energy: CoachEnergy
    let plan: EnergyPlan
    var train: HomeTraining
    @State private var curve = false
    @ObservedObject private var theme = GlowTheme.shared
    @Environment(\.colorScheme) private var scheme

    static let night = Color(red: 0.36, green: 0.37, blue: 0.80)          // #5B5FC7
    static let nightDark = Color(red: 0.55, green: 0.55, blue: 1.0)
    static let glut = Color(red: 0.886, green: 0.345, blue: 0.180)        // #E2582E
    static let glutDark = Color(red: 1.0, green: 0.45, blue: 0.30)
    private var night: Color { scheme == .dark ? Self.nightDark : Self.night }
    private var glut: Color { scheme == .dark ? Self.glutDark : Self.glut }

    private static let hm: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "H:mm"; return f
    }()
    private func clock(_ d: Date) -> String { Self.hm.string(from: d) }

    private func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    private func until(_ d: Date) -> String {
        let m = Int(d.timeIntervalSinceNow / 60)
        if m <= 5 { return "jetzt" }
        if m < 60 { return "in \(m) Minuten" }
        let h = Int((Double(m) / 60).rounded())
        return h == 1 ? "in 1 Stunde" : "in \(h) Stunden"
    }

    // Energie laut Vorschau zu einem Zeitpunkt (für „Energie danach“)
    private func level(at d: Date) -> Int? {
        guard let p = plan.points.min(by: { abs($0.t.timeIntervalSince(d)) < abs($1.t.timeIntervalSince(d)) }) else { return nil }
        return Int(p.v.rounded())
    }

    private var done: [EnergyItem] { plan.items.filter(\.done) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let n = t.night, n.asleep > 0 {
                CoachLink(kind: CoachKind.sleep) {
                    row(rail: .bar(night, 8), caption: "\(clock(n.bed)) bis \(clock(n.wake))", tint: night,
                        title: "\(duration(n.asleep)) geschlafen",
                        sub: t.sleep.value.map { "Schlaf \($0) %" + (t.sleep.word.isEmpty ? "" : ", \(t.sleep.word)") })
                }
                .buttonStyle(.plain)
                gap
            }
            ForEach(done) { w in
                CoachLink(kind: CoachKind.strain) {
                    row(rail: .bar(glut, 5), caption: "\(clock(w.start)) bis \(clock(w.end))", tint: glut,
                        title: w.label, sub: "Erledigt")
                }
                .buttonStyle(.plain)
                gap
            }
            CoachLink(kind: CoachKind.recovery) { now }
                .buttonStyle(.plain)
            ForEach(plan.planned) { w in
                gap
                CoachLink(kind: CoachKind.strain) {
                    row(rail: .bar(glut.opacity(0.9), 5), caption: "\(clock(w.start)), \(until(w.start))", tint: glut,
                        title: w.symbol == "dumbbell.fill" ? (train.title ?? w.label) : w.label,
                        sub: level(at: w.end).map { "Energie danach etwa \($0) %" })
                }
                .buttonStyle(.plain)
            }
            if plan.bedtime > Date() {
                gap
                row(rail: .end, caption: nil, tint: .secondary,
                    title: "\(clock(plan.bedtime)) ins Bett", sub: "Energie dann etwa \(Int(plan.left.rounded())) %", small: true)
            }
            Button { curve = true } label: {
                Label("Energieverlauf und simulieren", systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(.primary)
            .padding(.leading, 40)
            .padding(.top, 14)
        }
        .padding(.horizontal, 4)
        .sheet(isPresented: $curve) {
            NavigationStack {
                ScrollView { EnergyCard(energy: energy, plan: plan).padding(16) }
                    .background(Glow.bg)
                    .navigationTitle("Energie heute")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { curve = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }

    // „Jetzt“: großer Energiewert, darunter Erholung und Belastung in einem Satz
    private var now: some View {
        HStack(alignment: .top, spacing: 14) {
            PulseBeat(color: theme.day)
                .frame(width: 26, height: 92)
            VStack(alignment: .leading, spacing: 2) {
                Text("Jetzt").font(.footnote.weight(.semibold)).foregroundStyle(theme.day)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int(energy.now.rounded()))")
                        .scaledFont(size: 64, weight: .bold, design: .default).monospacedDigit()
                        .tracking(-2)
                        .contentTransition(.numericText(value: energy.now))
                    Text("% Energie").font(.headline)
                }
                .foregroundStyle(.primary)
                Text(nowLine)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet die Erholung")
    }

    private var nowLine: String {
        var parts: [String] = []
        if let r = t.recovery.value { parts.append("Erholung \(r) %" + (t.recovery.provisional ? " (vorläufig)" : "")) }
        if let s = t.strain.value { parts.append("Belastung \(s) %") }
        var line = parts.joined(separator: ", ")
        if !line.isEmpty { line += "." }
        if !t.headline.isEmpty { line += (line.isEmpty ? "" : " ") + t.headline }
        return line
    }

    private enum Rail { case bar(Color, CGFloat), end }

    // Gepunktete Strecke zwischen zwei Ereignissen
    private var gap: some View {
        HStack(spacing: 0) {
            Line().stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 7]))
                .frame(width: 2, height: 22)
                .frame(width: 26)
            Spacer()
        }
        .accessibilityHidden(true)
    }

    private func row(rail: Rail, caption: String?, tint: Color, title: String, sub: String?, small: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                switch rail {
                case .bar(let c, let w):
                    Capsule().fill(c).frame(width: w).frame(maxHeight: .infinity)
                case .end:
                    Circle().strokeBorder(Color.secondary.opacity(0.7), lineWidth: 2).frame(width: 11, height: 11).padding(.top, 4)
                }
            }
            .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                if let c = caption { Text(c).font(.footnote.weight(.semibold)).foregroundStyle(tint) }
                Text(title).font(small ? .subheadline.weight(.semibold) : .headline).foregroundStyle(.primary)
                if let s = sub { Text(s).font(.subheadline).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct Line: Shape {
    func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.midX, y: r.minY)); $0.addLine(to: CGPoint(x: r.midX, y: r.maxY)) } }
}

// Der Herzschlag aus dem Logo als Zeichen für „jetzt“: Linie mit Ausschlag, darunter ein Punkt, der leise pulsiert
struct PulseBeat: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var beat = false

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, x = w / 2
            let dotY = h * 0.62
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: dotY - 34))
                    p.addLine(to: CGPoint(x: x - 7, y: dotY - 27))
                    p.addLine(to: CGPoint(x: x + 9, y: dotY - 50))
                    p.addLine(to: CGPoint(x: x, y: dotY - 10))
                    p.addLine(to: CGPoint(x: x, y: dotY))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                Circle().fill(color.opacity(0.18))
                    .frame(width: 26, height: 26)
                    .scaleEffect(beat ? 1.25 : 0.85)
                    .opacity(beat ? 0.3 : 1)
                    .position(x: x, y: dotY)
                Circle().fill(color).frame(width: 11, height: 11).position(x: x, y: dotY)
                Path { p in p.move(to: CGPoint(x: x, y: dotY + 6)); p.addLine(to: CGPoint(x: x, y: h)) }
                    .stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.5, 7]))
            }
        }
        .onAppear {
            guard !reduce else { return }
            withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { beat = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Körper-Bühne (Home unter dem Puls-Faden, Jonas 2026-12-14)
// Matte 3D-Figur (Licht-Variante), Mann oder Frau wie in den Einstellungen. Muskeln leuchten weich in ihrer Erholung:
// Grün bereit, Gelb erholt sich, Glut frisch trainiert. Bilder: Grundkörper je Ansicht und Hell/Dunkel (hb_<m|w>_<f|b>_<l|d>)
// plus eine weiche Graustufen-Maske je Muskelgruppe (hm_<m|w>_<f|b>_<gruppe>), eingefärbt erst hier.
// Gerendert aus den CC0-Modellen von MakeHuman, Quelle in den Projektdateien celado/home-neu/quelle/.
// Wischen oder Tippen dreht die Figur (vorne/hinten).
struct BodyStage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = MuscleRecoveryData()
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var back = false
    @State private var turn: Double = 0

    private var sex: String { MuscleFigure.resolve(figure) }
    private var dark: Bool { scheme == .dark }
    static let front = ["chest", "delt", "bi", "abs", "quad", "back"]
    static let rear = ["back", "delt", "tri", "erector", "glute", "ham", "calf"]

    static func tint(_ l: MuscleGroupRecovery.Level, dark: Bool) -> Color {
        switch l {
        case .ready: return dark ? Color(red: 0.42, green: 0.90, blue: 0.62) : Color(red: 0.60, green: 0.86, blue: 0.71)
        case .recovering: return dark ? Color(red: 1.0, green: 0.82, blue: 0.40) : Color(red: 0.99, green: 0.85, blue: 0.55)
        case .fresh: return dark ? Color(red: 1.0, green: 0.52, blue: 0.36) : Color(red: 1.0, green: 0.66, blue: 0.55)
        }
    }
    // Zahlen daneben kräftiger, damit sie lesbar bleiben
    static func ink(_ l: MuscleGroupRecovery.Level) -> Color {
        switch l {
        case .ready: return GlowTone.good.color
        case .recovering: return GlowTone.mid.color
        case .fresh: return PulseThread.glut
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionTitle(text: "Dein Körper heute")
            Text(data.anyTrained ? (data.tip.map { String($0.replacingOccurrences(of: "**", with: "")) } ?? data.readyText)
                                 : "Nach deinem ersten Training siehst du hier, welche Muskeln bereit sind.")
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
            figureView
                .frame(maxWidth: .infinity)
                .frame(height: Glow.largeText ? 360 : 440)
                .padding(.top, 4)
            if data.anyTrained { legend }
        }
        .task(id: engine.dataRev) { if engine.ready { await data.load(engine) } }
        .task(id: engine.ready) { if engine.ready { await data.load(engine) } }
    }

    private var figureView: some View {
        let v = back ? "b" : "f"
        let groups = data.anyTrained ? data.groups.filter { (back ? Self.rear : Self.front).contains($0.id) } : []
        return ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [Color.black.opacity(dark ? 0.5 : 0.14), .clear], center: .center, startRadius: 0, endRadius: 110))
                .frame(width: 220, height: 22)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 6)
            ZStack {
                Image("hb_\(sex)_\(v)_\(dark ? "d" : "l")").resizable().scaledToFit()
                ForEach(groups) { g in
                    let mask = Image("hm_\(sex)_\(v)_\(g.id)").resizable().scaledToFit().luminanceToAlpha()
                    Self.tint(g.level, dark: dark).opacity(0.8).mask(mask)
                    Image("hb_\(sex)_\(v)_\(dark ? "d" : "l")").resizable().scaledToFit()
                        .blendMode(.multiply).opacity(dark ? 0.3 : 0.6).mask(mask)
                }
            }
            .compositingGroup()
            .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        }
        .contentShape(Rectangle())
        .onTapGesture { flip() }
        .gesture(DragGesture(minimumDistance: 24).onEnded { v in if abs(v.translation.width) > 40 { flip() } })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(back ? "Körper von hinten" : "Körper von vorne")
        .accessibilityValue(data.anyTrained ? data.readyText : "Noch keine Trainingsdaten")
        .accessibilityHint("Doppeltippen dreht die Figur")
        .accessibilityAddTraits(.isButton)
    }

    private func flip() {
        if reduce { back.toggle(); return }
        withAnimation(.easeIn(duration: 0.18)) { turn = 90 } completion: {
            back.toggle(); turn = -90
            withAnimation(.easeOut(duration: 0.24)) { turn = 0 }
        }
    }

    // Bis zu vier Muskeln mit Zahl: was frisch ist zuerst, dann was bereit ist
    private var legend: some View {
        let s = data.sorted.filter(\.trained)
        let pick = Array((s.prefix(2) + s.suffix(2)).reduce(into: [MuscleGroupRecovery]()) { if !$0.contains($1) { $0.append($1) } }.prefix(4))
        return LazyVGrid(columns: Glow.columns(4, spacing: 8), alignment: .leading, spacing: 10) {
            ForEach(pick) { g in
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(g.pct) %").scaledFont(size: 20, weight: .bold).monospacedDigit().foregroundStyle(Self.ink(g.level))
                    Text(g.name).font(.caption).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                    Text(g.when).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 4)
    }
}
