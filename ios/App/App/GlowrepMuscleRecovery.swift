import SwiftUI

// MARK: - Trends: Muskel-Erholung pro Muskelgruppe
// Rechnet nichts selbst: die Web-App schätzt aus den Sätzen der letzten 14 Tage, wie belastet jeder Muskel noch ist
// (recovery() in app.js: große Muskeln ~72 h, kleine ~48 h, Hilfsmuskeln zählen halb). Hier wird daraus
// pro Gruppe eine Prozentzahl (100 % = voll erholt) mit Ampelfarbe: Orange frisch trainiert, Gelb erholt sich, Grün bereit.
// Bilder: 3D-Figur aus den Übungs-Animationen, je Gruppe in drei Farben (Assets.xcassets/MuscleRecovery).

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

    var icon: String { "mr_\(id)_\(level.rawValue)" }
    var overlay: String { "mr_body_\(id)_\(level.rawValue)" }

    var when: String {
        if level == .ready { return trained ? "bereit" : "länger frei" }
        return "bereit in " + Self.duration(hours)
    }

    static func duration(_ h: Int) -> String {
        if h < 24 { return "\(max(1, h)) h" }
        let half = Int((Double(h) / 12).rounded())   // in halben Tagen
        let d = half / 2
        let s = half % 2 == 1 ? (d == 0 ? "½" : "\(d)½") : "\(d)"
        return s + (half <= 2 ? " Tag" : " Tagen")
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
        let show = (fresh.isEmpty ? w : fresh).prefix(3)
        let h = show.map(\.hours).max() ?? 0
        let verb = show.count == 1 ? "braucht" : "brauchen"
        return "\(Self.list(show.map(\.name))) \(verb) noch etwa \(MuscleGroupRecovery.duration(h))."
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
        return "Heute lieber locker: Mobility, Yoga oder lockeres Cardio."
    }
}

struct MuscleRecoveryCard: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var data = MuscleRecoveryData()
    @Environment(\.openTrend) private var openTrend

    var body: some View {
        HomeCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Muskel-Erholung").font(.headline)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    Spacer(minLength: 4)
                    if data.anyTrained {
                        HStack(spacing: 8) {
                            legend(.fresh, "frisch")
                            legend(.recovering, "erholt sich")
                            legend(.ready, "bereit")
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                }
                if !data.loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else if !data.anyTrained {
                    HStack(spacing: 14) {
                        MuscleBodyMap(groups: []).frame(width: 120, height: 124)
                        Text("Nach deinem ersten Training siehst du hier, wie erholt jeder Muskel ist.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    hero
                    rings
                    if let t = data.tip {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "sparkle").foregroundStyle(.orange)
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
        .task(id: engine.ready) { if engine.ready { await data.load(engine) } }
        .onAppear { if engine.ready { Task { await data.load(engine) } } }
        .onChange(of: engine.live == nil) { if engine.ready { Task { await data.load(engine) } } }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            MuscleBodyMap(groups: data.groups)
                .frame(width: 150, height: 156)
                .background(RadialGradient(colors: [Color(uiColor: .systemBackground), Color(uiColor: .tertiarySystemFill)], center: .center, startRadius: 20, endRadius: 120),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
            Circle().fill(MuscleGroupRecovery.color(l)).frame(width: 7, height: 7)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var rings: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                ForEach(data.sorted) { g in MuscleRing(group: g) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
        .padding(.horizontal, -16)
        .scrollClipDisabled()
    }
}

struct MuscleRing: View {
    let group: MuscleGroupRecovery
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Color(uiColor: .tertiarySystemFill), lineWidth: 6)
                Circle().trim(from: 0, to: max(0.02, Double(group.pct) / 100))
                    .stroke(group.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(group.icon).resizable().scaledToFill()
                    .scaleEffect(1.12)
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

// Ganzer Körper vorne und hinten: graue Figur, darüber je Gruppe die Farbe ihres Zustands
struct MuscleBodyMap: View {
    let groups: [MuscleGroupRecovery]
    var body: some View {
        ZStack {
            Image("mr_body_base").resizable().scaledToFit()
            ForEach(groups.filter { $0.trained }) { g in
                Image(g.overlay).resizable().scaledToFit()
            }
        }
        .padding(6)
        .accessibilityHidden(true)
    }
}
