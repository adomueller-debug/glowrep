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
        case .recovery:
            let v = value ?? 0
            if v >= 67 { return [Color(red: 0.64, green: 0.88, blue: 0.35), Color(red: 0.19, green: 0.82, blue: 0.35)] }
            if v >= 34 { return [Color(red: 1.0, green: 0.84, blue: 0.04), Color(red: 1.0, green: 0.62, blue: 0.04)] }
            return [Color(red: 1.0, green: 0.62, blue: 0.04), Color(red: 1.0, green: 0.27, blue: 0.23)]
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
    @AppStorage(GlowrepUser.key) private var name = ""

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
                    rings
                    if !coach.available {
                        HomeCard { Text("Apple Health gibt es auf diesem Gerät nicht.").foregroundStyle(.secondary) }
                    } else if let t = coach.today {
                        CoachCard(t: t)
                        planned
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
                        planned
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await coach.load(force: true) }
            .navigationDestination(for: CoachKind.self) { kind in
                ScoreDetail(kind: kind).environmentObject(engine)
            }
        }
        .task { await coach.loadIfNeeded() }
        .onAppear { GlowrepUser.learn(from: greet?.str("title")) }
        .onChange(of: greet?.str("title")) { _, v in GlowrepUser.learn(from: v) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await coach.loadIfNeeded() }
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
                    VStack(spacing: 7) {
                        Ring3D(value: s?.value, colors: CoachColors.colors(kind, s?.value))
                        Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(s?.sub ?? " ").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(t == nil)
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var planned: some View {
        if let g = greet, let text = g.str("text") {
            VStack(alignment: .leading, spacing: 6) {
                HomeSectionTitle(text: "Geplant")
                HomeCard {
                    HStack(alignment: .center, spacing: 14) {
                        Image(systemName: g.str("tag") == nil ? "leaf.fill" : "dumbbell.fill")
                            .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 46, height: 46)
                            .background(g.str("tag") == nil ? Color.green : Color.blue, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            if let tag = g.str("tag") {
                                Text([tag, g.str("meta")].compactMap { $0 }.joined(separator: " · ")).font(.headline)
                            }
                            Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                        }
                        Spacer(minLength: 4)
                        if g.str("tag") != nil {
                            Button("Los") { engine.show("today") }
                                .buttonStyle(.borderedProminent)
                                .buttonBorderShape(.capsule)
                        }
                    }
                }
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

struct HomeSectionTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.top, 4)
    }
}

// Tageskarte: Empfehlung + Gründe als Chips
struct CoachCard: View {
    let t: CoachToday
    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: t.symbol).foregroundStyle(.orange)
                    Text(t.headline).font(.title3.bold())
                }
                Text(t.advice).font(.subheadline).foregroundStyle(.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                if !t.chips.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(t.chips) { c in
                            Text(c.text).font(.caption.weight(.semibold))
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .foregroundStyle(c.tone > 0 ? Color.green : c.tone < 0 ? Color.orange : Color.secondary)
                                .background((c.tone > 0 ? Color.green : c.tone < 0 ? Color.orange : Color.gray).opacity(0.14), in: Capsule())
                                .lineLimit(1)
                        }
                    }
                    .padding(.top, 2)
                }
                if let tg = t.strainTarget, let sv = t.strain.value {
                    Divider().padding(.vertical, 2)
                    StrainTargetBar(value: sv, target: tg)
                }
            }
        }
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
