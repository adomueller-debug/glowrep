import SwiftUI
import HealthKit

// MARK: - Trends: Muskel-Erholung pro Muskelgruppe
// Rechnet nichts selbst: die Web-App schätzt aus den Sätzen der letzten 14 Tage, wie belastet jeder Muskel noch ist
// (recovery() in app.js: große Muskeln ~72 h, kleine ~48 h, Hilfsmuskeln zählen halb). Hier wird daraus
// pro Gruppe eine Prozentzahl (100 % = voll erholt) mit Ampelfarbe: Orange frisch trainiert, Gelb erholt sich, Grün bereit.
// Bilder: natürliche 3D-Figur, Mann oder Frau passend zum Nutzer, je Gruppe in drei Farben (Assets.xcassets/MuscleRecovery,
// mr_<m|w>_…). Körper aus den freien CC0-Modellen von MakeHuman, gerendert mit gymbuch/muskel-erholung-v2/ in den Projektdateien.

// Welche Figur gezeigt wird: automatisch aus Apple Health (biologisches Geschlecht), sonst wie im Profil gewählt
enum MuscleFigure {
    static let key = "glowrep.muscleFigure"   // "auto", "m", "w"
    static func resolve(_ setting: String) -> String {
        if setting == "m" || setting == "w" { return setting }
        return healthFemale ? "w" : "m"
    }
    static var healthFemale: Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        return (try? store.biologicalSex().biologicalSex) == .female
    }
    private static let store = HKHealthStore()
}

struct MuscleGroupRecovery: Identifiable, Equatable {
    let id: String          // chest, delt, bi, tri, back, erector, abs, glute, quad, ham, calf
    let name: String
    let pct: Int            // 0…100, 100 = voll erholt
    let hours: Int          // Stunden bis „bereit“ (0 = schon bereit)
    let trained: Bool       // in den letzten 14 Tagen trainiert

    enum Level: String { case fresh = "o", recovering = "y", ready = "g" }
    var level: Level { pct < 50 ? .fresh : pct < 85 ? .recovering : .ready }
    var color: Color { MuscleGroupRecovery.color(level) }
    static func color(_ l: Level) -> Color { l == .fresh ? .orange : l == .recovering ? .yellow : .green }

    func icon(_ sex: String) -> String { "mr_\(sex)_\(id)_\(level.rawValue)" }
    func overlay(_ sex: String) -> String { "mr_\(sex)_body_\(id)_\(level.rawValue)" }

    var when: String {
        if level == .ready { return "bereit" }   // „länger frei“ verstand niemand (KI-Tester aylin)
        return "bereit in " + Self.duration(hours)
    }

    // dative: „in 2 Tagen“; sonst „braucht noch 2 Tage“ (KI-Tester nora/lena: „noch etwa 2 Tagen“)
    static func duration(_ h: Int, dative: Bool = true) -> String {
        if h < 24 { return "\(max(1, h)) h" }
        let half = Int((Double(h) / 12).rounded())   // in halben Tagen
        let d = half / 2
        let s = half % 2 == 1 ? (d == 0 ? "½" : "\(d)½") : "\(d)"
        return s + (half <= 2 ? " Tag" : dative ? " Tagen" : " Tage")
    }
}

@MainActor
final class MuscleRecoveryData: ObservableObject {
    @Published var groups: [MuscleGroupRecovery] = []
    @Published var loaded = false

    static let order: [(String, String, [String])] = [
        ("chest", "Brust", ["chest"]), ("delt", "Schultern", ["delt", "rdelt"]), ("tri", "Trizeps", ["tri"]),
        ("back", "Rücken", ["lat", "upback"]), ("bi", "Bizeps", ["bi"]), ("erector", "Unterer Rücken", ["erector"]),
        ("abs", "Bauch", ["abs", "oblique"]), ("quad", "Oberschenkel", ["quad", "adduct"]), ("ham", "Beinbeuger", ["ham"]),
        ("glute", "Po", ["glute"]), ("calf", "Waden", ["calf"]),
    ]

    func load(_ engine: GlowrepEngine) async {
        await TourBridge.push(engine)   // Touren und Läufe zählen mit
        let js = """
        (function(){try{var R=recovery(),o={};Object.keys(R).forEach(function(k){var r=R[k];o[k]=[r.f||0,r.hrs||0,r.last?1:0];});return JSON.stringify(o);}catch(e){return '';}})()
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: [NSNumber]] else { return }
        groups = Self.order.map { id, name, keys in
            // die am stärksten belastete Teilregion bestimmt die Gruppe
            let rows = keys.compactMap { o[$0] }
            let f = rows.map { $0.first?.doubleValue ?? 0 }.max() ?? 0
            let h = rows.map { $0.count > 1 ? $0[1].intValue : 0 }.max() ?? 0
            let t = rows.contains { $0.count > 2 && $0[2].intValue == 1 }
            let pct = max(0, min(100, Int(((1 - f) * 100).rounded())))
            return MuscleGroupRecovery(id: id, name: name, pct: pct, hours: pct >= 85 ? 0 : max(h, 1), trained: t)
        }
        loaded = true
    }

    // Wenig erholte zuerst, damit man sieht, was noch Pause braucht
    var sorted: [MuscleGroupRecovery] {
        groups.sorted { ($0.pct, $0.name) < ($1.pct, $1.name) }
    }

    var anyTrained: Bool { groups.contains { $0.trained } }

    static func list(_ n: [String]) -> String {
        n.count <= 1 ? (n.first ?? "") : n.dropLast().joined(separator: ", ") + " und " + n.last!
    }

    var readyText: String {
        let r = sorted.filter { $0.level == .ready }.map(\.name)
        if r.isEmpty { return "Gerade braucht jeder Muskel noch etwas Pause." }
        if r.count == groups.count { return "Alle Muskeln sind erholt." }
        return Self.list(r.reversed()) + "."
    }

    var waitText: String? {
        let w = sorted.filter { $0.level != .ready }
        guard !w.isEmpty else { return nil }
        let fresh = w.filter { $0.level == .fresh }
        let pool = fresh.isEmpty ? w : fresh
        let h = pool.map(\.hours).max() ?? 0
        // nur Muskeln nennen, die wirklich so lange brauchen (sonst „Bauch … noch 2 Tage“ neben „bereit in 12 h“, KI-Tester nora)
        let show = pool.filter { $0.hours >= h - 12 }.prefix(3)
        let verb = show.count == 1 ? "braucht" : "brauchen"
        return "\(Self.list(show.map(\.name))) \(verb) noch etwa \(MuscleGroupRecovery.duration(h, dative: false))."
    }

    // Welche Art Training heute am besten passt
    var tip: String? {
        guard anyTrained else { return nil }
        let cats: [(String, [String])] = [
            ("Oberkörper ziehen", ["back", "bi"]),
            ("Oberkörper drücken", ["chest", "delt", "tri"]),
            ("Beine", ["quad", "ham", "glute", "calf"]),
        ]
        let by = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.pct) })
        let scored = cats.map { c in (c.0, c.1.compactMap { by[$0] }.min() ?? 100) }
        let fit = scored.filter { $0.1 >= 85 }
        if fit.count == cats.count { return "Alles erholt: ein Ganzkörper-Training passt heute gut." }
        if let best = fit.first { return "Heute passt **\(best.0)** am besten." }
        if let near = scored.max(by: { $0.1 < $1.1 }), near.1 >= 70 { return "Am ehesten passt heute **\(near.0)**, aber mit etwas weniger Gewicht." }
        return "Heute lieber locker: Beweglichkeit, Yoga oder lockeres Cardio."
    }
}

struct MuscleRecoveryCard: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = MuscleRecoveryData()
    @Environment(\.openTrend) private var openTrend
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    private var sex: String { MuscleFigure.resolve(figure) }

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Muskel-Erholung").font(.headline)
                    Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                }
                // Legende in eigener Zeile: neben dem Titel wurde „erholt sich“ zu „erholt…“ gekürzt (KI-Tester)
                if data.anyTrained {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) {
                            legend(.fresh, "frisch trainiert")
                            legend(.recovering, "erholt sich")
                            legend(.ready, "bereit")
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            legend(.fresh, "frisch trainiert")
                            legend(.recovering, "erholt sich")
                            legend(.ready, "bereit")
                        }
                    }
                    .padding(.top, -6)
                }
                if !data.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else if !data.anyTrained {
                    HStack(spacing: 14) {
                        MuscleBodyMap(groups: [], sex: sex).frame(width: 110, height: 140)
                        Text("Nach deinem ersten Training siehst du hier, wie erholt jeder Muskel ist.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    hero
                    rings
                    if let t = data.tip {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "sparkle").symbolA11y("sparkle").foregroundStyle(.orange)
                            Text(LocalizedStringKey(t)).font(.subheadline)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
        }
        // Tipp auf die Kachel: alle Muskelgruppen im Detail (GlowrepTrendsDetail.swift)
        .contentShape(Rectangle())
        .onTapGesture { openTrend(.muscles) }
        .accessibilityAddTraits(.isButton)
        .task(id: engine.ready) { if engine.ready { await data.load(engine) } }
        .onAppear { if engine.ready { Task { await data.load(engine) } } }
        .onChange(of: engine.live == nil) { if engine.ready { Task { await data.load(engine) } } }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            MuscleBodyMap(groups: data.groups, sex: sex)
                .frame(width: 150, height: 184)
                .background(RadialGradient(colors: [Color(uiColor: .systemBackground), Color(uiColor: .tertiarySystemFill)], center: .center, startRadius: 20, endRadius: 130),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contextMenu {
                    Picker("Figur", selection: $figure) {
                        Text("Automatisch (Apple Health)").tag("auto")
                        Text("Mann").tag("m")
                        Text("Frau").tag("w")
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text("Heute bereit").font(.subheadline.weight(.bold))
                Text(data.readyText).font(.subheadline)
                if let w = data.waitText { Text(w).font(.footnote).foregroundStyle(.secondary).padding(.top, 2) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func legend(_ l: MuscleGroupRecovery.Level, _ t: String) -> some View {
        HStack(spacing: 4) {
            // Form statt nur Farbe (Farbsehschwäche, KI-Tester aylin): voll = frisch, halb = erholt sich, Haken = bereit
            Image(systemName: l == .fresh ? "circle.fill" : l == .recovering ? "circle.lefthalf.filled" : "checkmark.circle.fill").symbolA11y(l == .fresh ? "circle.fill" : l == .recovering ? "circle.lefthalf.filled" : "checkmark.circle.fill")
                .font(.system(size: 9, weight: .bold)).foregroundStyle(MuscleGroupRecovery.color(l))
                .accessibilityHidden(true)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var rings: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(data.sorted) { g in MuscleRing(group: g, sex: sex) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
        .contentMargins(.horizontal, 0, for: .scrollContent)   // nicht die Seitenränder für breite Bildschirme erben (iPhone Duo)
        .padding(.horizontal, -16)
        .scrollClipDisabled()
    }
}

struct MuscleRing: View {
    let group: MuscleGroupRecovery
    let sex: String
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color(uiColor: .tertiarySystemFill), lineWidth: 6)
                Circle().trim(from: 0, to: max(0.02, Double(group.pct) / 100))
                    .stroke(group.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(group.icon(sex)).resizable().scaledToFill()
                    .scaleEffect(1.08)
                    .frame(width: 68, height: 68)
                    .background(Color(uiColor: .systemBackground))
                    .clipShape(Circle())
            }
            .frame(width: 84, height: 84)
            .padding(.bottom, 4)
            Text("\(group.pct) %").font(.system(.headline, design: .rounded).weight(.bold)).monospacedDigit()
            Text(group.name).font(.caption.weight(.semibold)).lineLimit(1)
            Text(group.when).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: 88)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.name), \(group.pct) Prozent erholt, \(group.when)")
    }
}

// Ganzer Körper vorne und hinten: graue Figur, darüber je Gruppe nur die gefärbte Fläche (transparente Ebenen)
struct MuscleBodyMap: View {
    let groups: [MuscleGroupRecovery]
    let sex: String
    var body: some View {
        ZStack {
            Image("mr_\(sex)_body_base").resizable().scaledToFit()
            ForEach(groups.filter { $0.trained }) { g in
                Image(g.overlay(sex)).resizable().scaledToFit()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: sex)
        .padding(6)
        .accessibilityHidden(true)
    }
}
