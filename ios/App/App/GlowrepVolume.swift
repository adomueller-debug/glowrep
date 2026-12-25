import SwiftUI

// Trends: bewegtes Gewicht, also Gewicht mal Wiederholungen

struct VolumeWeek: Identifiable, Equatable {
    let id: String      // Montag der Woche, „2026-12-21“
    let kg: Double
}

enum VolumeText {
    /// „8,5 Tonnen“, „1 Tonne“, „850 kg“
    static func amount(_ kg: Double) -> String {
        if kg.rounded() < 1000 { return "\(Int(kg.rounded())) kg" }
        let t = tons(kg)
        return t == "1" ? "1 Tonne" : "\(t) Tonnen"
    }
    static func short(_ kg: Double) -> String {
        kg.rounded() < 1000 ? "\(Int(kg.rounded())) kg" : "\(tons(kg)) t"
    }
    private static func tons(_ kg: Double) -> String {
        let s = String(format: "%.1f", kg / 1000)
        return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s).replacingOccurrences(of: ".", with: ",")
    }
    /// Zahl und Einheit getrennt: („8,5“, „t“)
    static func parts(_ kg: Double) -> (String, String) {
        kg.rounded() < 1000 ? ("\(Int(kg.rounded()))", "kg") : (tons(kg), "t")
    }
    /// Etwas zum Vorstellen, erst ab einer Tonne
    static func picture(_ kg: Double) -> String? {
        let things: [(Double, String, String)] = [(150_000, "ein Blauwal", "Blauwale"), (40_000, "ein voll beladener Lastzug", "Lastzüge"), (18_000, "ein Linienbus", "Linienbusse"),
                                                  (6_000, "ein Elefant", "Elefanten"), (1_200, "ein Kleinwagen", "Kleinwagen")]
        guard let t = things.first(where: { kg >= $0.0 * 0.9 }) else { return nil }
        let n = Int((kg / t.0).rounded())
        return n <= 1 ? "Etwa so viel wie \(t.1)." : "Etwa so viel wie \(CountWord.of(n)) \(t.2)."
    }
}

// Seite „Bewegtes Gewicht“ (Jonas 2026-12-25, Entwurf D6): vier gleich lange Abschnitte, der laufende zuletzt
struct VolumePage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(TrendsPeriod.key) private var storedDays = 30
    @State private var parts: [VolumeWeek] = []
    @State private var groups: [(String, Double)] = []
    @State private var loaded = false

    private var days: Int { TrendsSpan.valid(storedDays) }
    private var now: Double { parts.last?.kg ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                if loaded { PageSay(fact: say.0, meaning: say.1) }
                SpanPicker(days: Binding(get: { days }, set: { storedDays = $0 }))
                if loaded {
                    chart
                    let list = groups.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
                    if !list.isEmpty {
                        HomeSectionTitle(text: "Wohin das Gewicht ging")
                        RowCard(data: list, id: \.0) { g in
                            HStack(spacing: 12) {
                                Text(g.0).font(.body.weight(.semibold)).fixedSize().frame(minWidth: 92, alignment: .leading)
                                if Glow.largeText { Spacer(minLength: 4) } else { MeterBar(share: g.1 / max(1, list[0].1)) }
                                Text(VolumeText.short(g.1)).font(.body).monospacedDigit().fixedSize().frame(minWidth: 62, alignment: .trailing)
                            }
                            .frame(minHeight: 52)
                            .accessibilityElement(children: .combine)
                        }
                        SmallPrint("Gewicht mal Wiederholungen. Übungen mit mehreren Muskeln zählen bei jedem anteilig, die Summe kann deshalb höher sein.")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(days)|\(engine.ready)|\(engine.dataRev)") { if engine.ready { await load() } }
        .trendPage("Bewegtes Gewicht")
    }

    private var say: (String, String) {
        if now <= 0 { return ("Noch kein Gewicht bewegt.", "Hier zählt jede Wiederholung mit Gewicht.") }
        let a: String = VolumeText.amount(now)
        return (a + " bewegt.", VolumeText.picture(now) ?? "Jede Wiederholung zählt mit.")
    }

    private var chart: some View {
        let v: (String, String) = VolumeText.parts(now)
        let before: Double = parts.count >= 2 ? parts[parts.count - 2].kg : 0
        let d: Double = now - before
        let label: String = before <= 0 ? "in diesem Zeitraum" : abs(d) < max(50, before * 0.02) ? "so viel wie im Zeitraum davor" : "\(VolumeText.short(abs(d))) \(d > 0 ? "mehr" : "weniger") als im Zeitraum davor"
        let bars: [DayBars.Bar] = parts.map { w in
            let until: String = CoachMath.addDays(w.id, days - 1)
            return DayBars.Bar(id: w.id, label: w.id == parts.last?.id ? "Bis heute" : "bis " + TrendFmt.date(until, "d.M."), value: w.kg)
        }
        return VStack(alignment: .leading, spacing: 1) {
            ValueText(value: v.0, unit: v.1, size: 40)
            Text(label).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            DayBars(bars: bars, on: parts.last?.id, height: 120).padding(.top, 18)
        }
        .modifier(TileBack())
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        let js = """
        (function(n){try{var td=today(),o=[];for(var i=3;i>=0;i--){var to=addDays(td,-n*i),from=addDays(to,-(n-1));
          o.push([from,trSessions(from,to).reduce(function(a,x){return a+trSess(x[1]).vol;},0)]);}
          return JSON.stringify({p:o,g:radarData(String(n),'v').map(function(a){return [a.label,a.v];})});}catch(e){return '';}})(\(days))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func pairs(_ v: Any?) -> [(String, Double)] {
            (v as? [[Any]] ?? []).map { ($0.first as? String ?? "", ($0.count > 1 ? $0[1] as? NSNumber : nil)?.doubleValue ?? 0) }
        }
        parts = pairs(o["p"]).map { VolumeWeek(id: $0.0, kg: $0.1) }
        groups = pairs(o["g"])
        loaded = true
    }
}
