import SwiftUI
import HealthKit

// MARK: - Trends: Muskel-Erholung pro Muskelgruppe
// Rechnet nichts selbst: die Web-App schätzt aus den Sätzen der letzten 14 Tage, wie belastet jeder Muskel noch ist
// (recovery() in app.js: große Muskeln ~72 h, kleine ~48 h, Hilfsmuskeln zählen halb). Hier wird daraus
// pro Gruppe eine Prozentzahl (100 % = voll erholt). Farben (Jonas 2026-12-25): müde schieferblau, erholt sich hellblau, bereit hell.
// Bilder: Skulpturen je Bereich (HomeBody) und die 3D-Figur, Mann oder Frau passend zum Nutzer. Ihre gefärbten Ebenen
// (Assets.xcassets/MuscleRecovery, mr_<m|w>_…) tönt MuscleTint um. Körper aus den freien CC0-Modellen von MakeHuman, gerendert mit gymbuch/muskel-erholung-v2/ in den Projektdateien.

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
    // Fürs Rechnen zählt Apple Health, die gewählte Figur nur, wenn dort nichts steht
    static var female: Bool {
        if HKHealthStore.isHealthDataAvailable(), let s = try? store.biologicalSex().biologicalSex {
            if s == .female { return true }
            if s == .male { return false }
        }
        return UserDefaults.standard.string(forKey: key) == "w"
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

// MARK: - Farben: müde schieferblau, erholt sich hellblau, bereit hell

enum MuscleTint {
    // Ebene der Figur (vorher entfärbt und aufgehellt)
    static func body(_ l: MuscleGroupRecovery.Level, dark: Bool) -> Color {
        switch l {
        case .fresh: return dark ? rgb(84, 118, 160) : rgb(74, 106, 143)
        case .recovering: return rgb(140, 168, 202)
        case .ready: return dark ? rgb(205, 214, 228) : rgb(225, 231, 240)
        }
    }
    // Skulptur aus hellem Gips
    static func sculpture(_ l: MuscleGroupRecovery.Level, dark: Bool) -> Color {
        switch l {
        case .fresh: return rgb(110, 140, 175)
        case .recovering: return rgb(150, 175, 205)
        case .ready: return dark ? .white : rgb(235, 239, 246)
        }
    }
    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
}

// MARK: - Bereiche: mehrere Muskeln, eine Skulptur

struct MuscleArea: Identifiable, Equatable {
    let id: String
    let name: String
    let many: Bool                       // „Schultern sind“, „Brust ist“
    let part: HomeSculpture
    let groups: [MuscleGroupRecovery]

    // Der müdeste Muskel bestimmt den Bereich
    private var last: MuscleGroupRecovery? { groups.min { $0.pct < $1.pct } }
    var level: MuscleGroupRecovery.Level { last?.level ?? .ready }
    var hours: Int { groups.map(\.hours).max() ?? 0 }
    var state: String {
        level == .ready ? "bereit" : "noch " + MuscleGroupRecovery.duration(hours, dative: false).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    static let plan: [(String, String, Bool, HomeSculpture, [String])] = [
        ("brust", "Brust", false, .brust, ["chest"]),
        ("ruecken", "Rücken", false, .ruecken, ["back", "erector"]),
        ("schulter", "Schultern", true, .schulter, ["delt"]),
        ("arm", "Arme", true, .arm, ["bi", "tri"]),
        ("bauch", "Bauch", false, .bauch, ["abs"]),
        ("bein", "Beine", true, .bein, ["quad", "ham", "glute", "calf"]),
    ]

    static func all(_ g: [MuscleGroupRecovery]) -> [MuscleArea] {
        plan.map { p in MuscleArea(id: p.0, name: p.1, many: p.2, part: p.3, groups: g.filter { p.4.contains($0.id) }) }
    }
}

extension MuscleRecoveryData {
    var areas: [MuscleArea] { MuscleArea.all(groups) }
    var readyCount: Int { areas.filter { $0.level == .ready }.count }   // dieselben Bereiche wie im Satz (say)

    // Was bereit ist, dann was noch wie lange braucht
    var say: (fact: String, meaning: String) {
        guard anyTrained else { return ("Alle Muskeln sind bereit.", "Nach deinem ersten Training siehst du hier, was sich noch erholt.") }
        let ok = areas.filter { $0.level == .ready }, wait = areas.filter { $0.level != .ready }
        if wait.isEmpty { return ("Alle Muskeln sind bereit.", "Heute passt jedes Training.") }
        let h: Int = wait.map(\.hours).max() ?? 0
        // nur nennen, was wirklich so lange braucht
        let slow = wait.filter { $0.hours >= h - 12 }
        let verb: String = slow.count == 1 && !slow[0].many ? "braucht" : "brauchen"
        let time: String = MuscleGroupRecovery.duration(h, dative: false).replacingOccurrences(of: " ", with: "\u{00A0}")
        let rest = "\(Self.list(slow.map(\.name))) \(verb) noch etwa \(time)."
        if ok.isEmpty { return ("Heute erholt sich alles.", rest) }
        if ok.count > 3 {
            let w: String = Self.list(wait.map(\.name))
            let v: String = wait.count == 1 && !wait[0].many ? "erholt" : "erholen"
            return ("\(w) \(v) sich noch.", "Der Rest ist bereit.")
        }
        return ("\(Self.list(ok.map(\.name))) \(ok.count == 1 && !ok[0].many ? "ist" : "sind") bereit.", rest)
    }
}

// Skulptur eines Bereichs, getönt nach Zustand. Müde Muskeln im hellen Modus: das schieferblaue Original von Home.
struct MuscleSculpture: View {
    let area: MuscleArea
    let sex: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark: Bool = scheme == .dark
        let plain: Bool = area.level == .fresh && !dark
        Image(area.part.image(sex)).resizable().scaledToFit()
            .environment(\.colorScheme, plain ? .light : .dark)
            .colorMultiply(plain ? .white : MuscleTint.sculpture(area.level, dark: dark))
            .shadow(color: .black.opacity(area.level == .ready && !dark ? 0.14 : 0), radius: 6, y: 3)   // heller Gips braucht eine Kante
            .padding(.vertical, 10)
            .accessibilityHidden(true)
    }
}

struct MuscleAreaTile: View {
    let area: MuscleArea
    let sex: String
    var body: some View {
        PictureTile(title: area.name, sub: area.state, height: 128) { MuscleSculpture(area: area, sex: sex) }
    }
}

// Kachel auf Trends und Erholung: Figur mit müden Muskeln, darunter wie viele bereit sind
struct MuscleTile: View {
    @ObservedObject var data: MuscleRecoveryData
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    var body: some View {
        PictureTile(title: "Muskeln", sub: "\(data.readyCount) von \(data.areas.count) bereit", height: 172) {
            MuscleBodyMap(groups: data.groups, sex: MuscleFigure.resolve(figure))
        }
        .accessibilityHint("Zeigt jeden Muskel")
    }
}

// Ganzer Körper vorne und hinten: ruhige Figur, darüber je trainierter Gruppe die getönte Fläche
struct MuscleBodyMap: View {
    let groups: [MuscleGroupRecovery]
    let sex: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark: Bool = scheme == .dark
        ZStack {
            Image("mr_\(sex)_body_base").resizable().scaledToFit()
                .saturation(0)
                .colorMultiply(dark ? MuscleTint.rgb(200, 208, 220) : .white)
            ForEach(groups.filter { $0.trained }) { g in
                Image(g.overlay(sex)).resizable().scaledToFit()
                    .saturation(0).brightness(0.25)
                    .colorMultiply(MuscleTint.body(g.level, dark: dark))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: sex)
        .padding(6)
        .accessibilityHidden(true)
    }
}

// MARK: - Seite Muskel-Erholung (Jonas 2026-12-25: Übersicht wie beim spontanen Training, heller, müde Muskeln schieferblau)

struct MuscleRecoveryDetail: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = MuscleRecoveryData()
    @AppStorage(MuscleFigure.key) private var figure = "auto"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if data.loaded {
                    PageSay(fact: data.say.fact, meaning: data.say.meaning)
                    TileGrid {
                        ForEach(data.areas) { MuscleAreaTile(area: $0, sex: MuscleFigure.resolve(figure)) }
                    }
                    HomeSectionTitle(text: "Jeder Muskel")
                    RowCard(data.sorted) { row($0) }
                    if let t = data.tip { NoteTile(title: "Heute passt", text: t) }
                    NoteTile(title: "So rechnet celado", text: "Jeder Satz belastet die beteiligten Muskeln, Hilfsmuskeln zählen halb. Große Muskeln brauchen etwa 72 Stunden, kleine etwa 48 Stunden, bis sie wieder voll bereit sind.")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: engine.ready) { if engine.ready { await data.load(engine) } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Figur", selection: $figure) {
                        Text("Automatisch (Apple Health)").tag("auto")
                        Text("Mann").tag("m")
                        Text("Frau").tag("w")
                    }
                } label: { Image(systemName: "figure.stand") }
                .accessibilityLabel("Figur wählen")
            }
        }
        .trendPage("Muskel-Erholung")
    }

    private func row(_ g: MuscleGroupRecovery) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(g.name).font(.body.weight(.semibold))
                Text(g.when).font(.footnote).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            TickBar(share: Double(g.pct) / 100, count: 16, height: 16).frame(width: 96)
            Text("\(g.pct)\u{00A0}%").font(.body).monospacedDigit().fixedSize().frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(g.name), \(g.pct) Prozent erholt, \(g.when)")
    }
}
