import SwiftUI
import UIKit
import Charts

// Startseite „Home“: Schlaf, Erholung und Belastung als plastische Ringe, darunter die Tageskarte
// mit Empfehlung, das geplante Training, Körperwerte der Nacht und Insights. Rechnen: GlowrepCoach.swift.
// Dazu der runde Initialen-Button oben rechts, der zu den Einstellungen führt.

enum CoachKind: String, Hashable, CaseIterable {
    case sleep, recovery, strain
    var title: String { self == .sleep ? "Schlaf" : self == .recovery ? "Erholung" : "Belastung" }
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
                .fill(RadialGradient(colors: [Color(uiColor: .secondarySystemGroupedBackground), Color(uiColor: .systemGroupedBackground)],
                                     center: UnitPoint(x: 0.35, y: 0.28), startRadius: 0, endRadius: size * 0.42))
                .padding(line + 4)
                .shadow(color: .black.opacity(0.13), radius: 5, x: 0, y: 3)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value.map(String.init) ?? "–")
                    .font(.system(size: size * 0.27, weight: .bold, design: .rounded))
                    .monospacedDigit()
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
                    Image(systemName: "person.fill").font(.system(size: size * 0.42, weight: .semibold))
                } else {
                    Text(ini).font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(Color.accentColor)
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
    @AppStorage(GlowrepUser.key) private var name = ""
    @State private var scrollY: CGFloat = 0

    // 0 = großer Kopf sichtbar, 1 = Ringe sind weggescrollt, kleine Leiste oben voll da
    private var collapse: CGFloat { min(1, max(0, (scrollY - 95) / 45)) }

    private var greet: UINode? {
        NodePrune.find(engine.screen(for: "today")?.list("nodes") ?? []) { $0.t == "greet" }
    }

    private var hello: String {
        let h = Calendar.current.component(.hour, from: Date())
        let base = h < 11 ? "Guten Morgen" : h < 18 ? "Hallo" : "Guten Abend"
        let n = name.split(separator: " ").first.map(String.init) ?? ""
        return n.isEmpty ? base : "\(base), \(n)"
    }

    private var dateLine: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE, d. MMMM"
        return f.string(from: Date()).uppercased()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    // Oben die drei Ringe, darunter die Energiekurve des Tages mit dem geplanten Training darauf
                    rings
                        .scaleEffect(1 - 0.25 * min(1, max(0, scrollY / 140)), anchor: .top)
                        .opacity(1 - collapse)
                    let plan = coach.today?.energy.map { EnergyPlan.make($0, train: train, night: coach.today?.night) }
                    if let e = coach.today?.energy, let plan = plan {
                        EnergyCard(energy: e, plan: plan)
                    }
                    // Eine Karte für heute: Empfehlung aus Erholung + Energie, Gründe, Übungen, Start
                    TodayCard(t: coach.today, plan: plan, train: train, greet: greet)
                    SuppCard(supps: supps)
                    if !coach.available {
                        HomeCard { Text("Apple Health gibt es auf diesem Gerät nicht.").foregroundStyle(.secondary) }
                    } else if let t = coach.today {
                        if !t.vitals.isEmpty { VitalsGrid(vitals: t.vitals) }
                        if !t.tips.isEmpty { TipsCard(tips: t.tips) }
                        Text("Berechnet aus deinen Apple-Health-Daten, direkt auf dem iPhone. Kein medizinischer Rat.")
                            .font(.caption2).foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    } else if coach.loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 30)
                    } else {
                        HomeCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Apple Health verbinden").font(.headline)
                                Text("Glowrep braucht Schlaf, Puls und HRV aus Apple Health, am besten von der Apple Watch.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Button("Zugriff erlauben") { Task { await coach.requestAccess() } }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
                .onGeometryChange(for: CGFloat.self) { -$0.frame(in: .named("homeScroll")).minY } action: { scrollY = $0 }
            }
            .coordinateSpace(name: "homeScroll")
            .overlay(alignment: .top) {
                TopBar()
                    .opacity(collapse)
                    .offset(y: -8 * (1 - collapse))
                    .allowsHitTesting(collapse > 0.6)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await coach.load(force: true); await train.load(engine, force: true); await supps.load(engine) }
            .navigationDestination(for: CoachKind.self) { kind in
                ScoreDetail(kind: kind).environmentObject(engine)
            }
        }
        .task { await coach.loadIfNeeded() }
        .task(id: engine.ready) { if engine.ready { await train.load(engine); await supps.load(engine) } }
        .onAppear { GlowrepUser.learn(from: greet?.str("title")) }
        .onChange(of: greet?.str("title")) { _, v in GlowrepUser.learn(from: v) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await coach.loadIfNeeded(); await train.load(engine); await supps.load(engine) }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateLine)
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize(horizontal: false, vertical: true)
                Text(hello)
                    .font(.title.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            InitialsButton()
        }
        .padding(.top, 2)
        .padding(.horizontal, 4)
    }

    private var rings: some View {
        let t = coach.today
        return HStack(alignment: .top, spacing: 0) {
            ForEach(CoachKind.allCases, id: \.self) { kind in
                let s = score(t, kind)
                NavigationLink(value: kind) {
                    VStack(spacing: 5) {
                        Ring3D(value: s?.value, colors: CoachColors.colors(kind, s?.value), size: 76, line: 8)
                        Text(kind.title).font(.footnote.weight(.semibold)).foregroundStyle(.primary)
                        Text(s?.sub ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(t == nil)
            }
        }
        .padding(.vertical, 2)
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

struct HomeSectionTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.top, 4)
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
    let vitals: [CoachVital]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HomeSectionTitle(text: "Körperwerte heute Nacht")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(vitals) { v in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(v.name).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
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
                        Text(v.range).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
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
                            Image(systemName: tip.symbol)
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

// MARK: - Detailseite eines Werts

struct ScoreDetail: View {
    let kind: CoachKind
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var need: Double = 480

    var body: some View {
        let t = coach.today
        let s: CoachScore? = t.map { kind == .sleep ? $0.sleep : kind == .recovery ? $0.recovery : $0.strain }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Ring3D(value: s?.value, colors: CoachColors.colors(kind, s?.value), size: 190, line: 18, unit: kind == .strain ? "%" : "")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                if let s = s, !s.summary.isEmpty {
                    HomeCard { Text(s.summary).font(.body).fixedSize(horizontal: false, vertical: true) }
                }
                if kind == .strain, let t = t, let tg = t.strainTarget, let v = t.strain.value {
                    HomeCard { StrainTargetBar(value: v, target: tg) }
                }
                if kind == .sleep, let n = t?.night { SleepStages(night: n) }
                if let s = s, !s.factors.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: kind == .strain ? "Zeit in Pulszonen" : "So setzt sich der Wert zusammen")
                        HomeCard {
                            VStack(spacing: 0) {
                                ForEach(Array(s.factors.enumerated()), id: \.element.id) { i, f in
                                    if i > 0 { Divider().padding(.vertical, 9) }
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(f.name).font(.subheadline)
                                            Text(f.detail).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if kind != .strain {
                                            Image(systemName: f.effect > 0 ? "plus.circle.fill" : f.effect < 0 ? "minus.circle.fill" : "equal.circle.fill")
                                                .foregroundStyle(f.effect > 0 ? Color.green : f.effect < 0 ? Color.red : Color.secondary)
                                                .font(.title3)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if let s = s, s.history.count >= 2 {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Letzte 7 Tage")
                        HomeCard {
                            Chart(s.history) { h in
                                BarMark(x: .value("Tag", Self.weekday(h.day)), y: .value("Wert", h.value), width: .ratio(0.55))
                                    .foregroundStyle(CoachColors.colors(kind, h.value).last ?? .blue)
                                    .cornerRadius(6)
                            }
                            .chartYScale(domain: 0...100)
                            .chartYAxis { AxisMarks(values: [0, 50, 100]) }
                            .frame(height: 150)
                        }
                    }
                }
                if kind == .sleep {
                    VStack(alignment: .leading, spacing: 6) {
                        HomeSectionTitle(text: "Dein Schlafbedarf")
                        HomeCard {
                            Stepper(value: $need, in: 360...600, step: 15) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(CoachMath.hm(need)).font(.headline).monospacedDigit()
                                    Text("Grundbedarf pro Nacht. Nach kurzen Nächten und harten Tagen rechnet Glowrep automatisch etwas dazu.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .onChange(of: need) { _, v in coach.sleepNeed = v }
                        }
                    }
                }
                Text(Self.method(kind)).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.large)
        .onAppear { need = coach.sleepNeed }
        .toolbar(.visible, for: .navigationBar)
    }

    static func weekday(_ day: String) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00") else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EE"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    static func method(_ kind: CoachKind) -> String {
        switch kind {
        case .recovery: return "Erholung vergleicht HRV (50 %), Ruhepuls (25 %) und Schlaf (15 %) der letzten Nacht mit deinem Normalbereich der letzten 30 Tage. Erhöhte Atemfrequenz oder Hauttemperatur ziehen ab. Ein normaler Tag liegt bei etwa 60."
        case .sleep: return "Schlaf bewertet Dauer im Verhältnis zum Bedarf (45 %), Tief- und REM-Schlaf (20 %), Effizienz (15 %), Regelmäßigkeit der Schlafzeiten (15 %) und Unterbrechungen (5 %)."
        case .strain: return "Belastung zählt jede Minute mit erhöhtem Puls, gewichtet nach Höhe (Trainingslast nach Banister, mit deiner Pulsreserve). Das Ziel richtet sich nach deiner Erholung."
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

struct SettingsScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var need: Double = 480

    // Die Web-App zeigt gerade einen Abschnitt aus „Plan“ (Kalender, Pausen-Ton, Daten)?
    private var section: UINode? {
        guard engine.tab == "setup", let app = engine.app, app.node("back") != nil else { return nil }
        return app
    }

    private var webRows: [UINode] {
        guard engine.tab == "setup", engine.app?.node("back") == nil else { return [] }
        return NodePrune.collect(engine.app?.list("nodes") ?? []) { NodePrune.isSetting($0) && $0.str("title") != "Apple Health" && $0.str("title") != "App-Einführung" }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let sec = section {
                    NodeList(nodes: sec.list("nodes"), eyebrow: nil, showModeSwitch: false)
                        .navigationTitle(sec.str("title") ?? "")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { engine.tap(sec.node("back")?.str("act")) } label: {
                                    HStack(spacing: 3) { Image(systemName: "chevron.backward").fontWeight(.semibold); Text("Einstellungen") }
                                }
                            }
                        }
                } else {
                    root
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") { engine.closeSettings() }.fontWeight(.semibold)
                }
            }
        }
        // Blätter der Web-App (z. B. Backup) über den Einstellungen
        .sheet(isPresented: Binding(get: { engine.settingsOpen && engine.sheetShown.wrappedValue },
                                    set: { engine.sheetShown.wrappedValue = $0 })) {
            SheetScreen().environmentObject(engine)
        }
    }

    private var root: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Text(GlowrepUser.initials.isEmpty ? "?" : GlowrepUser.initials)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                        .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(GlowrepUser.name.isEmpty ? "Glowrep" : GlowrepUser.name).font(.title3.weight(.semibold))
                        Text("Name änderst du unter Daten & Backup").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                if webRows.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else {
                    ForEach(Array(webRows.enumerated()), id: \.offset) { _, r in
                        NodeRow(node: r, bare: false)
                    }
                }
                Button {
                    engine.closeSettings()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { engine.js("window.openTour && openTour()") }
                } label: {
                    Label("App-Einführung ansehen", systemImage: "play.circle")
                }
            } header: { Text("Allgemein") }
            Section {
                Stepper(value: $need, in: 360...600, step: 15) {
                    LabeledContent("Schlafbedarf", value: CoachMath.hm(need))
                }
                .onChange(of: need) { _, v in coach.sleepNeed = v }
                Button { HomeSupps.openManage(engine, inSettings: true) } label: {
                    Label("Supplements", systemImage: "pills.fill")
                }
                Button { Task { await coach.requestAccess() } } label: {
                    Label("Apple-Health-Zugriff prüfen", systemImage: "heart.text.square")
                }
            } header: { Text("Gesundheit") } footer: {
                Text("Freigaben änderst du in der Health-App unter Profil → Apps → Glowrep.")
            }
            Section {
                Button("Bisherige Ansicht verwenden") { engine.closeSettings(); GlowrepMode.switchTo(native: false) }
            } header: { Text("iPhone-App") } footer: {
                Text("Wechselt zur bisherigen Ansicht der App. Zurück geht es unter Einstellungen → Glowrep.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Einstellungen")
        .onAppear { need = coach.sleepNeed }
    }
}


// MARK: - Training aus der Web-App (dieselben Daten wie im Fitness-Tab)

struct HomeExercise: Identifiable {
    let id = UUID()
    let name: String
    let dose: String
}

@MainActor
final class HomeTraining: ObservableObject {
    @Published var dayKey: String?
    @Published var title: String?
    @Published var exercises: [HomeExercise] = []
    @Published var time: String?        // geplante Uhrzeit aus den Kalender-Einstellungen
    @Published var started: Date?
    @Published var finished: Date?
    private var loadedAt = Date.distantPast

    func load(_ engine: GlowrepEngine, force: Bool = false) async {
        guard force || Date().timeIntervalSince(loadedAt) > 20 else { return }
        loadedAt = Date()
        let js = """
        (function(){try{
          var k=curDayKey(),d=DAYS[k],c=calTimes(),wd=new Date(curDate()+'T12:00').getDay(),s=d?S.sessions[sidFor(curDate(),k)]:null;
          var items=d?d.items.filter(function(i){return i.type!=='cardio'&&EX[i.ex];}).map(function(i){return {n:EX[i.ex].n,d:i.sets+' × '+i.reps};}):[];
          return JSON.stringify({key:d?k:null,title:d?d.title:null,items:items,time:(wd===0||wd===6)?c.we:c.wk,
            started:s&&s.started||0,finished:s&&s.finished||0});
        }catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let data = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        dayKey = o["key"] as? String
        title = o["title"] as? String
        time = o["time"] as? String
        exercises = (o["items"] as? [[String: Any]] ?? []).map { HomeExercise(name: $0["n"] as? String ?? "", dose: $0["d"] as? String ?? "") }
        func ms(_ k: String) -> Date? { (o[k] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 / 1000) : nil } }
        started = ms("started")
        finished = ms("finished")
    }
}

// Vorschau bis zum Abend: Grundverbrauch weiter, das geplante Training kostet zusätzlich
struct EnergyPlan {
    var points: [CoachEnergyPoint] = []
    var workout: (start: Date, end: Date)?
    var cost = 0.0
    var bedtime = Date()
    var left = 0.0
    var label: String?

    @MainActor static func make(_ e: CoachEnergy, train: HomeTraining, night: CoachNight?) -> EnergyPlan {
        let cal = Calendar.current, now = Date()
        var p = EnergyPlan()
        // Schlafenszeit: wie letzte Nacht (wenn abends), sonst 23 Uhr
        var bh = 23, bm = 0
        if let n = night {
            let c = cal.dateComponents([.hour, .minute], from: n.bed)
            if let h = c.hour, h >= 20 { bh = h; bm = c.minute ?? 0 }
        }
        p.bedtime = cal.date(bySettingHour: bh, minute: bm, second: 0, of: now) ?? now
        if train.dayKey != nil && train.finished == nil {
            let count = Double(max(train.exercises.count, 4))
            p.cost = CoachMath.clamp(8 + 2.5 * count, 12, 30)
            var start: Date
            if let s = train.started { start = s } else {
                let parts = (train.time ?? "17:00").split(separator: ":").compactMap { Int($0) }
                start = cal.date(bySettingHour: parts.first ?? 17, minute: parts.count > 1 ? parts[1] : 0, second: 0, of: now) ?? now
                if start < now { start = now.addingTimeInterval(1800) }
            }
            let end = start.addingTimeInterval(3600)
            if start < p.bedtime { p.workout = (start, end); p.label = train.dayKey.map { "Tag \($0)" } }
        }
        var level = e.now, x = now
        p.points = [CoachEnergyPoint(t: now, v: level)]
        while x < p.bedtime {
            let nx = min(p.bedtime, x.addingTimeInterval(900))
            var cost = nx.timeIntervalSince(x) / 3600 * CoachEnergy.perHour
            if let w = p.workout {
                let a = max(x, w.start), b = min(nx, w.end)
                if b > a { cost += p.cost * b.timeIntervalSince(a) / 3600 }
            }
            level = max(0, level - cost)
            x = nx
            p.points.append(CoachEnergyPoint(t: x, v: level))
        }
        p.left = level
        return p
    }
}

// Dunkle Karte mit der Energiekurve über 24 Stunden
struct EnergyCard: View {
    let energy: CoachEnergy
    let plan: EnergyPlan

    private var gradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.37, green: 0.36, blue: 0.9), Color(red: 0.39, green: 0.82, blue: 1),
                                Color(red: 0.2, green: 0.78, blue: 0.35), Color(red: 1, green: 0.84, blue: 0.04), Color(red: 1, green: 0.62, blue: 0.04)],
                       startPoint: .leading, endPoint: .trailing)
    }

    private var domain: ClosedRange<Date> {
        let cal = Calendar.current
        let day = cal.startOfDay(for: Date())
        var lo = day
        if let b = energy.bed, b < day { lo = cal.date(bySettingHour: cal.component(.hour, from: b), minute: 0, second: 0, of: b) ?? b }
        return lo...day.addingTimeInterval(24 * 3600)
    }

    var body: some View {
        let charge = Int((energy.atWake - energy.start).rounded())
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("AKTUELLE ENERGIE").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(Int(energy.now.rounded()))").font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
                        Text("%").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    if energy.bed != nil { Text("+\(charge) in der Nacht") }
                    if plan.workout != nil {
                        Text("Training kostet ca. \(Int(plan.cost.rounded()))").foregroundStyle(Color.orange)
                    } else if energy.spent >= 3 {
                        Text("Aktivität bisher −\(Int(energy.spent.rounded()))").foregroundStyle(Color.orange)
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            chart.frame(height: 115)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color(red: 0.06, green: 0.07, blue: 0.08), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14, x: 0, y: 8)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private var chart: some View {
        Chart {
            if let b = energy.bed, let w = energy.wake {
                RectangleMark(xStart: .value("von", b), xEnd: .value("bis", w), yStart: .value("u", 0), yEnd: .value("o", 100))
                    .foregroundStyle(Color(red: 0.37, green: 0.36, blue: 0.9).opacity(0.14))
                    .cornerRadius(6)
                    .annotation(position: .overlay, alignment: .topLeading) {
                        Text("SCHLAF").font(.caption2.weight(.bold)).foregroundStyle(Color(red: 0.56, green: 0.55, blue: 0.94)).padding(6)
                    }
            }
            if let w = plan.workout {
                RectangleMark(xStart: .value("von", w.start), xEnd: .value("bis", w.end), yStart: .value("u", 0), yEnd: .value("o", 100))
                    .foregroundStyle(Color.orange.opacity(0.16))
                    .cornerRadius(6)
                    .annotation(position: .overlay, alignment: .top) {
                        Text(plan.label ?? "Training").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.orange)
                            .fixedSize().padding(.top, 4)
                    }
            }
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
                    .foregroundStyle(Color.gray)
            }
            if let last = energy.points.last {
                PointMark(x: .value("Zeit", last.t), y: .value("Energie", last.v))
                    .symbolSize(160)
                    .foregroundStyle(.white)
                    .annotation(position: .overlay) {
                        Circle().fill(Color.green.opacity(0.25)).frame(width: 26, height: 26)
                    }
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [25, 50, 75]) { _ in AxisGridLine().foregroundStyle(Color.white.opacity(0.12)) }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                AxisValueLabel(format: .dateTime.hour(.defaultDigits(amPM: .omitted))).foregroundStyle(Color.gray)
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
    @EnvironmentObject var engine: GlowrepEngine

    private struct Rec { var symbol: String; var headline: String; var text: String; var level: Int? }

    private var planned: Bool { train.dayKey != nil && train.finished == nil }

    private var rec: Rec {
        let tag = train.dayKey.map { "Tag \($0)" } ?? "dein Training"
        if train.finished != nil {
            let spent = Int((t?.energy?.spent ?? 0).rounded())
            return Rec(symbol: "checkmark.seal.fill", headline: "Training geschafft",
                       text: spent >= 5 ? "Das hat dich rund \(spent) % Energie gekostet. Iss genug Eiweiß und geh früh ins Bett, dann bist du morgen wieder voll da."
                                        : "Gut gemacht. Eiweiß und früh ins Bett laden dich bis morgen wieder auf.", level: nil)
        }
        guard let t = t else {
            return Rec(symbol: "dumbbell.fill", headline: train.dayKey == nil ? "Heute: Ruhetag" : "Heute steht \(tag) an",
                       text: greet?.str("text") ?? "Verbinde Apple Health, dann passt Glowrep das Training an deine Erholung an.", level: nil)
        }
        if train.dayKey == nil {
            if t.level == -1 { return Rec(symbol: t.symbol, headline: t.headline, text: t.advice, level: -1) }
            let left = plan.map { " Bis zum Abend bleiben dir rund \(Int($0.left.rounded())) % Energie." } ?? ""
            return Rec(symbol: "leaf.fill", headline: "Heute: Ruhetag",
                       text: ((t.level ?? 1) >= 1 ? "Kein Training geplant. Ein Spaziergang oder Yoga hält dich locker in Bewegung." : "Kein Training geplant, und das passt: Dein Körper braucht Ruhe. Geh heute früh ins Bett.") + left,
                       level: nil)
        }
        var r = Rec(symbol: t.symbol, headline: t.headline, text: t.advice, level: t.level)
        guard let p = plan, (t.level ?? 0) >= 0 else { return r }
        let left = Int(p.left.rounded())
        let when = train.started != nil ? "Mit dem laufenden Training" : p.workout.map { "Mit \(tag) um \(CoachMath.clock($0.start)) Uhr" } ?? "Mit dem Training"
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
        let r = rec
        HomeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: r.symbol).foregroundStyle(.orange)
                    Text(r.headline).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                }
                Text(r.text).font(.subheadline).foregroundStyle(.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                if let chips = t?.chips, !chips.isEmpty, train.finished == nil {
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
                if planned {
                    if !train.exercises.isEmpty {
                        Divider().padding(.top, 4)
                        HStack {
                            Text("TAG \(train.dayKey ?? "")" + (train.title.map { " · \($0)" } ?? ""))
                                .font(.caption.weight(.bold)).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                        }
                        VStack(spacing: 0) {
                            ForEach(Array(train.exercises.prefix(3).enumerated()), id: \.element.id) { i, ex in
                                if i > 0 { Divider() }
                                HStack { Text(ex.name).lineLimit(1); Spacer(); Text(ex.dose).fontWeight(.semibold).monospacedDigit().foregroundStyle(.secondary) }
                                    .font(.subheadline).padding(.vertical, 7)
                            }
                            if train.exercises.count > 3 {
                                Divider()
                                HStack { Text("+ \(train.exercises.count - 3) weitere").foregroundStyle(.secondary); Spacer() }.font(.subheadline).padding(.vertical, 7)
                            }
                        }
                    }
                    HStack {
                        if let l = r.level {
                            Label(l >= 2 ? "Gewicht +5 % möglich" : l == 1 ? "Gewicht wie geplant" : l == 0 ? "Gewicht −10 %" : "Heute lieber Pause", systemImage: "scalemass")
                                .font(.footnote.weight(.semibold)).foregroundStyle(l >= 1 ? Color.green : Color.orange)
                        }
                        Spacer()
                        Button(train.started != nil ? "Weiter" : "Start") { engine.show("today") }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                    }
                    .padding(.top, 2)
                }
                if let tg = t?.strainTarget, let sv = t?.strain.value {
                    Divider().padding(.vertical, 2)
                    StrainTargetBar(value: sv, target: tg)
                }
            }
        }
    }
}

// Kleine Kopfleiste: Datum links, die drei Ringe in der Mitte, Profil-Knopf rechts.
// Auf Home erscheint sie beim Scrollen, auf Fitness, Trends und Plan steht sie immer oben.
// Die Ringe öffnen die Details (navigationDestination für CoachKind muss im NavigationStack sitzen).
struct TopBar: View {
    @ObservedObject private var coach = GlowrepCoach.shared
    var body: some View {
        let t = coach.today
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d. MMM"
        return HStack(spacing: 0) {
            Text(f.string(from: Date()))
                .font(.subheadline.weight(.semibold))
                .frame(width: 70, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                ForEach(CoachKind.allCases, id: \.self) { kind in
                    let s = TopBar.score(t, kind)
                    NavigationLink(value: kind) {
                        Ring3D(value: s?.value, colors: CoachColors.colors(kind, s?.value), size: 36, line: 4.5, unit: "")
                    }
                    .buttonStyle(.plain)
                    .disabled(t == nil)
                    .accessibilityLabel(kind.title)
                }
            }
            Spacer(minLength: 0)
            HStack { Spacer(minLength: 0); InitialsButton(size: 34) }.frame(width: 70)
        }
        .padding(.horizontal, 20)
        .padding(.top, 2)
        .padding(.bottom, 8)
        .background {
            Rectangle().fill(.bar).ignoresSafeArea(edges: .top)
                .overlay(alignment: .bottom) { Divider() }
        }
        .task { await coach.loadIfNeeded() }
    }

    static func score(_ t: CoachToday?, _ k: CoachKind) -> CoachScore? {
        guard let t = t else { return nil }
        return k == .sleep ? t.sleep : k == .recovery ? t.recovery : t.strain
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

    private static func json(_ s: String) -> String? {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]), let t = String(data: d, encoding: .utf8) else { return nil }
        return String(t.dropFirst().dropLast())
    }

    // Supplements verwalten: Abschnitt aus „Plan“ in den Einstellungen (Profil) öffnen
    static func openManage(_ engine: GlowrepEngine, inSettings: Bool) {
        if !inSettings { engine.openSettings() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (inSettings ? 0 : 0.5)) {
            engine.js("S.setupSec='sSupplements';renderSetup();window.scrollTo(0,0)")
        }
    }
}

struct SuppCard: View {
    @ObservedObject var supps: HomeSupps
    @EnvironmentObject var engine: GlowrepEngine
    @State private var busy = false

    var body: some View {
        if supps.loaded {
            let done = supps.items.filter(\.taken).count
            HomeCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "pills.fill").foregroundStyle(.purple)
                        Text("Heute einnehmen").font(.headline)
                        Spacer()
                        if !supps.items.isEmpty {
                            Text("\(done)/\(supps.items.count)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(done == supps.items.count ? Color.green : Color.secondary)
                        }
                    }
                    if supps.items.isEmpty {
                        Text("Lege deine Supplements mit Uhrzeit an, dann hakst du sie hier jeden Tag ab.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(supps.items.enumerated()), id: \.element.key) { i, x in
                                if i > 0 { Divider() }
                                Button {
                                    guard !busy else { return }
                                    busy = true
                                    Task { await supps.toggle(x, engine); busy = false }
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(x.time).font(.subheadline.weight(.semibold)).monospacedDigit()
                                            .foregroundStyle(x.late ? Color.orange : Color.secondary)
                                            .frame(width: 46, alignment: .leading)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(x.name).font(.body).strikethrough(x.taken, color: .secondary)
                                                .foregroundStyle(x.taken ? Color.secondary : Color.primary)
                                            if !x.dose.isEmpty { Text(x.dose).font(.caption).foregroundStyle(.secondary) }
                                        }
                                        Spacer()
                                        Image(systemName: x.taken ? "checkmark.circle.fill" : "circle")
                                            .font(.title2)
                                            .foregroundStyle(x.taken ? Color.green : Color(uiColor: .tertiaryLabel))
                                            .contentTransition(.symbolEffect(.replace))
                                    }
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .sensoryFeedback(.success, trigger: x.taken)
                            }
                        }
                    }
                    HStack {
                        let open = supps.items.count - done
                        if open >= 2 {
                            Button("Alle \(open) abhaken") { Task { busy = true; await supps.takeAll(engine); busy = false } }
                                .font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        Button(supps.items.isEmpty ? "Einrichten" : "Verwalten") { HomeSupps.openManage(engine, inSettings: false) }
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                    .padding(.top, 2)
                }
            }
        }
    }
}

// MARK: - Trends: Verlauf von Schlaf, Erholung und Belastung (7 oder 30 Tage)

struct HealthTrends: View {
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var days = 7

    var body: some View {
        if let t = coach.today, !(t.sleep.long.isEmpty && t.recovery.long.isEmpty && t.strain.long.isEmpty) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Gesundheit").font(.title3.bold())
                    Spacer()
                    Picker("Zeitraum", selection: $days) {
                        Text("7 Tage").tag(7)
                        Text("30 Tage").tag(30)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }
                ForEach(CoachKind.allCases, id: \.self) { kind in
                    TrendTile(kind: kind, all: TopBar.score(t, kind)?.long ?? [], days: days)
                }
            }
            .padding(.bottom, 6)
            .sensoryFeedback(.selection, trigger: days)
        }
    }
}

struct TrendTile: View {
    let kind: CoachKind
    let all: [CoachPoint]
    let days: Int

    private static let today = GlowrepShared.day(Date())
    private func since(_ n: Int) -> String { CoachMath.addDays(Self.today, -(n - 1)) }
    private func avg(_ p: [CoachPoint]) -> Double? { p.isEmpty ? nil : Double(p.map(\.value).reduce(0, +)) / Double(p.count) }

    private var shown: [CoachPoint] { all.filter { $0.day >= since(days) } }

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
        NavigationLink(value: kind) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Circle().fill(colors.last ?? .gray).frame(width: 9, height: 9)
                    Text(kind.title).font(.headline)
                    Spacer()
                    if let a = avg(pts) {
                        Text("Ø \(Int(a.rounded()))").font(.title3.weight(.bold)).monospacedDigit()
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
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
                            Image(systemName: d > 0 ? "arrow.up.right" : d < 0 ? "arrow.down.right" : "arrow.right")
                            Text("\(d > 0 ? "+" : d < 0 ? "−" : "±")\(abs(d)) \(label)")
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(CoachColors.tone(abs(d) < 3 ? 0 : good))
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
