import SwiftUI

// MARK: - Körperwerte (Jonas 2026-12-25, Entwürfe D12 und D13)
// Gewicht liegt wie bisher im Profil und in Apple Health. Körperfett, Muskeln und Umfänge trägt man selbst ein:
// Sie bleiben auf dem iPhone (UserDefaults), weil Körperdaten nicht auf den Server gehören.

enum BodyMeasure: String, CaseIterable, Identifiable {
    case fat, muscle, waist, arm
    var id: String { rawValue }
    var title: String { ["Körperfett", "Muskeln", "Bauch", "Oberarm"][Self.allCases.firstIndex(of: self) ?? 0] }
    var unit: String { self == .fat ? "%" : self == .muscle ? "kg" : "cm" }
    var hint: String { self == .fat || self == .muscle ? "Wenn deine Waage es misst" : self == .waist ? "Auf Höhe des Bauchnabels" : "An der dicksten Stelle, angespannt" }
    var range: ClosedRange<Double> {
        switch self {
        case .fat: return 3...70
        case .muscle: return 10...120
        case .waist: return 40...200
        case .arm: return 15...70
        }
    }
}

@MainActor
final class BodyStore: ObservableObject {
    static let shared = BodyStore()
    private static let key = "glowrep.body"
    @Published private(set) var all: [String: [String: Double]] = UserDefaults.standard.dictionary(forKey: BodyStore.key) as? [String: [String: Double]] ?? [:]

    func points(_ m: BodyMeasure) -> [(day: String, v: Double)] {
        (all[m.rawValue] ?? [:]).map { (day: $0.key, v: $0.value) }.sorted { $0.day < $1.day }
    }

    func set(_ m: BodyMeasure, _ day: String, _ v: Double) {
        guard m.range.contains(v) else { return }
        var one: [String: Double] = all[m.rawValue] ?? [:]
        one[day] = v
        all[m.rawValue] = one
        UserDefaults.standard.set(all, forKey: Self.key)
    }
}

// MARK: - Seite

struct VitalsTrendPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = BodyStore.shared
    @StateObject private var goal = GoalData()
    @Environment(\.openTrend) private var openTrend
    @State private var open: HealthMetric?
    @State private var add = false
    @AppStorage(BodyFacts.heightKey) private var height: Double = 0
    @ObservedObject private var photos = BodyPhotos.shared
    @State private var askHeight = false
    @State private var heightText = ""
    private var today: String { GlowrepShared.day(Date()) }

    var body: some View {
        let rows = VitalsSummary.metrics.map { ($0, CoachHistory.shared.series($0)) }.filter { !$0.1.isEmpty }
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: say(rows.isEmpty).0, meaning: say(rows.isEmpty).1)
                TileGrid {
                    if let w = goal.weights.last?.1 {
                        Button { openTrend(.goal) } label: {
                            ValueTile(value: ProfileEditor.fmt(w), unit: "kg", label: "Gewicht") { curve(goal.weights.suffix(12).map(\.1)) }
                        }
                        .buttonStyle(TilePress())
                    }
                    ForEach(BodyMeasure.allCases) { m in
                        let p = store.points(m)
                        if let last = p.last {
                            ValueTile(value: ProfileEditor.fmt(last.v), unit: m.unit, label: m.title) { curve(p.suffix(12).map(\.v)) }
                        }
                    }
                    if height > 0, let w = goal.weights.last?.1, let b = BodyFacts.bmi(w) {
                        Button { askHeight = true } label: {
                            ValueTile(value: ProfileEditor.fmt(b), label: "BMI") { curve(goal.weights.suffix(12).compactMap { BodyFacts.bmi($0.1) }) }
                        }
                        .buttonStyle(TilePress())
                        .accessibilityHint("Größe ändern")
                    }
                }
                LineCard {
                    OpenRow(title: "Messung eintragen", sub: "Gewicht, Körperfett und Umfänge", symbol: "plus") { add = true }
                    if height == 0 {
                        RowLine()
                        OpenRow(title: "Größe eintragen", sub: "Für den BMI", symbol: "ruler") { askHeight = true }
                    }
                    RowLine()
                    PageRow(title: "Fotos vergleichen", sub: photos.shots.isEmpty ? "Bleiben nur auf deinem iPhone" : photos.shots.count == 1 ? "Ein Foto, nur auf deinem iPhone" : "\(photos.shots.count) Fotos, nur auf deinem iPhone", symbol: "camera") { BodyPhotosPage() }
                }
                if !rows.isEmpty {
                    HomeSectionTitle(text: "Aus der Nacht")
                    TileGrid {
                        ForEach(rows, id: \.0) { item in
                            Button { open = item.0 } label: { MetricTile(metric: item.0, points: item.1, day: MetricTile.lastDay(item.1, today)) }
                                .buttonStyle(TilePress())
                        }
                    }
                    SmallPrint("Jeweils die letzte Messung, verglichen mit deinen 30 Tagen davor.")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .readableWidth()
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await goal.load(engine) } }
        .sheet(item: $open) { m in MetricDetail(metric: m, day: today) }
        .sheet(isPresented: $add) {
            WeightEntrySheet(start: goal.weights.last?.1 ?? goal.bwStart, weights: goal.weights) { day, kg in
                Task {
                    await GlowrepHealth.shared.addManualWeight(engine, day: day, kilograms: kg)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await goal.load(engine)
                }
            }
        }
        .alert("Wie groß bist du in cm?", isPresented: $askHeight) {
            TextField("175", text: $heightText).keyboardType(.decimalPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { if let v = ProfileEditor.num(heightText), v >= 100, v <= 230 { BodyFacts.setHeight(v) } }
        } message: { Text("Deine Größe bleibt auf diesem iPhone.") }
        .trendPage("Körperwerte")
    }

    @ViewBuilder private func curve(_ v: [Double]) -> some View {
        if v.count >= 2 { MiniLine(values: v).frame(height: 40) } else {
            Text("Kurve ab der zweiten Messung").font(.footnote).foregroundStyle(Glow.sub)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    // Veränderung seit der ersten Messung der letzten 90 Tage
    private func change(_ m: BodyMeasure) -> Double? {
        let p = store.points(m).filter { $0.day >= CoachMath.addDays(today, -90) }
        guard p.count >= 2, let a = p.first, let b = p.last else { return nil }
        return b.v - a.v
    }

    private func say(_ noVitals: Bool) -> (String, String) {
        if let f = change(.fat), f <= -0.5 {
            if let m = change(.muscle) {
                if m >= 0.5 { return ("Weniger Fett, mehr Muskeln.", "Besser geht es nicht.") }
                if m > -0.5 { return ("Weniger Fett, gleiche Muskeln.", "Genau so soll Abnehmen aussehen.") }
            }
            return ("Dein Körperfett sinkt.", "\(TrendFmt.num(-f)) Punkte weniger in drei Monaten.")
        }
        if let w = change(.waist), w <= -1 { return ("Dein Bauch wird schmaler.", "\(TrendFmt.num(-w))\u{00A0}cm weniger in drei Monaten.") }
        let off = VitalsSummary.count().off
        if let o = off.first { return ("\(o) weicht ab.", off.count > 1 ? "Dazu \(off.count == 2 ? "ein weiterer Wert" : "weitere Werte")." : "Alles andere ist wie gewohnt.") }
        if noVitals { return ("Dein Körper in Zahlen.", "Trag ein, was du misst. Mit der Uhr kommen Ruhepuls und mehr dazu.") }
        return ("Alles im normalen Bereich.", "Verglichen mit deinen letzten 30 Tagen.")
    }
}

// MARK: - Messung eintragen (Trends, Plan und Körperwerte)

struct WeightEntrySheet: View {
    var start: Double?
    var weights: [(Date, Double)] = []
    var edit: (Date, Double)? = nil          // vorhandene Messung ändern
    var onDelete: (() -> Void)? = nil
    var onSave: (String, Double) -> Void
    @State private var askDelete = false
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var text = ""
    @State private var initial = ""
    @State private var more: [BodyMeasure: String] = [:]
    @FocusState private var focused: Bool

    static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private var value: Double? {
        guard let n = ProfileEditor.num(text), n >= 30, n <= 250 else { return nil }
        return n
    }
    private var badMeasure: BodyMeasure? {
        BodyMeasure.allCases.first { m in
            let t: String = (more[m] ?? "").trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return false }
            return ProfileEditor.num(t).map { !m.range.contains($0) } ?? true
        }
    }
    // Messungen bis zum gewählten Tag: ein nachgetragener Wert verglich sich sonst mit heute (KI-Tester 2026-12-28)
    private var before: [(Date, Double)] { weights.filter { GlowrepShared.day($0.0) <= Self.day(date) } }
    private var hasMore: Bool { more.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    private var ready: Bool { value != nil && badMeasure == nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if let e = edit { PageSay(fact: "Messung ändern.", meaning: "Bisher \(ProfileEditor.fmt(e.1))\u{00A0}kg am \(TrendFmt.date(GlowrepShared.day(e.0), "d. MMMM")).") }
                    else { PageSay(fact: "Was zeigt die Waage?", meaning: lastText) }
                    scale
                    // Grauer Knopf nie ohne Grund (KI-Tester 2026-12-24)
                    if value == nil, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                        SmallPrint("Bitte ein Gewicht zwischen 30 und 250 kg eingeben, zum Beispiel 72,5.")
                    }
                    if edit == nil, let last = before.last, let v = value, before.count >= 2 {
                        ValueTile(value: TrendFmt.signed(v - last.1, TrendFmt.num(abs(v - last.1))), unit: "kg", label: "seit \(GlowrepShared.day(last.0) == HealthDay.today ? "heute früh" : TrendFmt.date(GlowrepShared.day(last.0), "EEEE, d. MMMM"))") {
                            MiniLine(values: before.suffix(10).map(\.1) + [v]).frame(height: 56)
                        }
                    }
                    if edit == nil { RowCard(BodyMeasure.allCases) { m in field(m) } }
                    if let b = badMeasure { SmallPrint("\(b.title): bitte einen Wert zwischen \(Int(b.range.lowerBound)) und \(Int(b.range.upperBound)) eingeben.") }
                    HStack(spacing: 13) {
                        Image(systemName: "calendar").font(.system(size: 18, weight: .semibold)).foregroundStyle(Glow.sub).frame(width: 24).accessibilityHidden(true)
                        DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date).font(.body.weight(.semibold))
                    }
                    .modifier(TileBack())
                    if edit != nil {
                        Button("Messung löschen", role: .destructive) { askDelete = true }.buttonStyle(PlainLinkStyle())
                            .frame(maxWidth: .infinity)
                            .confirmationDialog("Diese Messung löschen?", isPresented: $askDelete, titleVisibility: .visible) {
                                Button("Löschen", role: .destructive) { onDelete?(); dismiss() }
                                DialogCancel()
                            } message: { Text("Kam sie von einer Waage, bleibt sie in Apple Health stehen, celado zeigt sie aber nicht mehr.") }
                    }
                    SmallPrint(edit != nil ? "Gibt es für den Tag schon einen Wert, wird er ersetzt." : "Mit deiner Freigabe steht das Gewicht auch in Apple Health. Gibt es für den Tag schon einen Wert, wird er ersetzt. Körperfett, Muskeln und Umfänge bleiben auf diesem iPhone.")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar {
                SheetClose { dismiss() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", action: save).fontWeight(.semibold).disabled(!ready)
                }
            }
            .onAppear {
                guard text.isEmpty else { return }
                if let e = edit { date = e.0; text = ProfileEditor.fmt(e.1); return }
                initial = (weights.last?.1 ?? start).map(ProfileEditor.fmt) ?? ""
                text = initial
            }
        }
        .presentationDetents([.large])
    }

    private var lastText: String {
        if let l = weights.last { return "Zuletzt waren es \(ProfileEditor.fmt(l.1))\u{00A0}kg." }
        return start.map { "Zuletzt waren es \(ProfileEditor.fmt($0))\u{00A0}kg." } ?? "Mit der ersten Messung beginnt deine Kurve."
    }

    private var scale: some View {
        HStack(spacing: 8) {
            StepButton(symbol: "minus", label: "Weniger") { step(-0.1) }
            VStack(spacing: 0) {
                TextField("–", text: $text)
                    .scaledFont(size: 40, weight: .semibold).monospacedDigit()
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad).focused($focused).selectsAllOnFocus()
                    .accessibilityLabel("Gewicht in Kilogramm")
                Text("kg").font(.footnote).foregroundStyle(Glow.sub)
            }
            .frame(maxWidth: .infinity)
            StepButton(symbol: "plus", label: "Mehr") { step(0.1) }
        }
        .modifier(TileBack(inset: 12))
    }

    private func step(_ d: Double) {
        let v: Double = value ?? weights.last?.1 ?? start ?? 75
        text = ProfileEditor.fmt(((min(250, max(30, v + d))) * 10).rounded() / 10)
    }

    private func field(_ m: BodyMeasure) -> some View {
        let last = BodyStore.shared.points(m).last
        return LineRow(title: m.title, sub: last.map { "Zuletzt \(ProfileEditor.fmt($0.v))\u{00A0}\(m.unit)" } ?? m.hint) {
            HStack(spacing: 4) {
                TextField("Eintragen", text: Binding(get: { more[m] ?? "" }, set: { more[m] = $0 }))
                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).monospacedDigit()
                    .frame(width: 104, height: 44)
                    .accessibilityLabel("\(m.title) eintragen")
                if !(more[m] ?? "").isEmpty { Text(m.unit).foregroundStyle(Glow.sub) }
            }
        }
    }

    private func save() {
        guard let v = value, ready else { return }
        let d: String = Self.day(date)
        for m in BodyMeasure.allCases { if let x = ProfileEditor.num(more[m] ?? "") { BodyStore.shared.set(m, d, x) } }
        // Nur Umfänge eingetragen und das Gewicht nicht angefasst: keine neue Gewichtsmessung
        if edit != nil || text != initial || !hasMore { onSave(d, v) }
        dismiss()
    }
}
