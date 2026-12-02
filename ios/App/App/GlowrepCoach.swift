import Foundation
import HealthKit
import SwiftUI

// Gesundheits-Coach für die Startseite „Home“: liest Apple-Health-Daten (vor allem von der Apple Watch)
// und berechnet daraus drei Werte von 0 bis 100: Schlaf, Erholung und Belastung.
// Alles wird auf dem iPhone gerechnet, keine Gesundheitsdaten verlassen das Gerät.
//
// Grundidee: Jeder Wert vergleicht dich mit dir selbst (deinem Normalbereich der letzten 30 Tage),
// nicht mit Durchschnittsmenschen.
//
// Erholung  = 50 % HRV im Schlaf (logarithmiert) + 25 % Ruhepuls + 15 % Schlaf-Score,
//             dazu Abzug bei erhöhter Atemfrequenz / Hauttemperatur (Infekt-Zeichen).
//             Die gewichtete Abweichung wird über die Normalverteilung auf 0–100 umgerechnet (normaler Tag ≈ 60).
// Schlaf    = 45 % Dauer im Verhältnis zum Bedarf, 20 % Schlafphasen, 15 % Effizienz,
//             15 % Regelmäßigkeit, 5 % Unterbrechungen.
// Belastung = Trainingslast des Tages aus dem Puls (TRIMP nach Banister, mit Herzfrequenz-Reserve),
//             auf 0–100 % umgerechnet: 100 · (1 − e^(−TRIMP / 120)).

// MARK: - Rohdaten einer Nacht

struct CoachNight {
    var day: String            // Tag des Aufwachens
    var asleep: Double = 0     // Minuten Schlaf
    var deep: Double = 0
    var rem: Double = 0
    var core: Double = 0
    var awake: Double = 0
    var bed: Date = .distantPast
    var wake: Date = .distantPast
    var wakeups = 0
    var hasStages: Bool { deep + rem + core > 0 }
    var span: Double { max(asleep, wake.timeIntervalSince(bed) / 60) }
    var efficiency: Double { span > 0 ? asleep / span : 0 }
}

struct CoachRaw {
    var nights: [String: CoachNight] = [:]
    var hrv: [String: Double] = [:]          // ms, Schnitt der Nacht
    var rhr: [String: Double] = [:]          // Schläge/min
    var resp: [String: Double] = [:]         // Atemzüge/min im Schlaf
    var temp: [String: Double] = [:]         // °C Handgelenk im Schlaf
    var steps: [String: Double] = [:]
    var hrMinutes: [String: [(Date, Double)]] = [:]  // Puls je Minute (letzte 31 Tage, für Belastung + Trends)
    var stepBins: [String: [(Date, Double)]] = [:]   // Schritte je 15 Minuten (letzte 31 Tage, Alltagsaktivität)
    var hrvAll: [(Date, Double)] = []                // alle HRV-Messungen, auch die von tagsüber
    var workouts: [CoachWorkout] = []                // Trainings aus Apple Health seit gestern
    var hrMax: Double = 190
    var female = false
    var loadedAt = Date()
}

// MARK: - Ergebnis für die Anzeige

struct CoachFactor: Identifiable {
    let id = UUID()
    let name: String
    let detail: String
    let effect: Int   // +1 hilft, 0 neutral, -1 drückt
}

struct CoachScore {
    var value: Int?
    var calibrating = false
    var word = ""          // gut / mittel / niedrig
    var sub = ""           // kleine Zeile unter dem Ring
    var summary = ""
    var factors: [CoachFactor] = []
    var morning: Int?                // Erholung: Wert vom Morgen, wenn der Tag ihn schon verändert hat
    var history: [CoachPoint] = []   // letzte 7 Tage (Details)
    var long: [CoachPoint] = []      // letzte 30 Tage (Trends)
}

struct CoachPoint: Identifiable {
    let day: String
    let value: Int
    var id: String { day }
}

struct CoachVital: Identifiable {
    let key: String        // hrv, rhr, hr, resp, temp, steps
    let name: String
    let value: String
    let unit: String
    let range: String
    let pos: Double?       // 0…1 auf der Skala, Normalbereich liegt bei 0.3…0.7
    let ok: Bool
    var when = ""          // „um 14:20“, „heute Nacht“ …
    var high = false       // über dem Normalbereich (sonst darunter, wenn nicht ok)
    var normal = ""        // Normalbereich als Text für die Erklärung
    var history: [CoachValuePoint] = []    // letzte 14 Tage
    var curve: [CoachEnergyPoint] = []     // Verlauf heute (Puls)
    var id: String { key }
}

struct CoachValuePoint: Identifiable {
    let day: String
    let v: Double
    var id: String { day }
}

struct CoachWorkout: Identifiable {
    let start: Date
    let end: Date
    let name: String
    let symbol: String
    var id: Date { start }
}

struct CoachTip: Identifiable {
    let id = UUID()
    let symbol: String
    let color: Color
    let title: String
    let text: String
}

struct CoachChip: Identifiable {
    let id = UUID()
    let text: String
    let tone: Int  // +1 grün, 0 grau, -1 orange
}

struct CoachEnergyPoint: Identifiable {
    let t: Date
    let v: Double
    var id: Date { t }
}

// Energie über den Tag: lädt im Schlaf auf, sinkt tagsüber (Grundverbrauch + Puls-Belastung)
struct CoachEnergy {
    var points: [CoachEnergyPoint] = []   // vom Einschlafen bis jetzt
    var bed: Date?
    var wake: Date?
    var start = 0.0       // beim Einschlafen
    var atWake = 0.0      // beim Aufwachen (= Tagesform)
    var now = 0.0
    var spent = 0.0       // durch Aktivität seit dem Aufwachen
    static let perHour = 1.5       // Grundverbrauch wach, % je Stunde (16 h wach ≈ 24 %)
    static let perTrimp = 0.2      // TRIMP 120 (hartes Training) ≈ 24 %
    // Tagesform 0…100 → Energie beim Aufwachen 40…100 (normaler Tag mit Form 60 ≈ 76 %)
    static func wakeLevel(_ form: Double) -> Double { 40 + 0.6 * form }
}

struct CoachToday {
    var sleep = CoachScore()
    var recovery = CoachScore()
    var strain = CoachScore()
    var strainTarget: ClosedRange<Int>?
    var zones: (easy: Int, mid: Int, hard: Int) = (0, 0, 0)
    var night: CoachNight?
    var sleepNeed: Double = 480
    var headline = ""
    var advice = ""
    var symbol = "sun.max.fill"
    var chips: [CoachChip] = []
    var vitals: [CoachVital] = []
    var tips: [CoachTip] = []
    var hasWatchData = false
    var energy: CoachEnergy?
    var workouts: [CoachWorkout] = []     // heute erledigte Trainings (Apple Health)
    var steps: Double?
    var updated = Date()
    var level: Int?        // Empfehlung: 2 steigern, 1 wie geplant, 0 leichter, -1 Pause
}

// MARK: - Coach

@MainActor
final class GlowrepCoach: ObservableObject {
    nonisolated static let shared = GlowrepCoach()
    nonisolated init() {}
    static let needKey = "glowrep.sleepNeed"   // Schlafbedarf in Minuten (Standard 8 h)
    static let askedKey = "glowrep.coach.asked.v1"

    @Published var today: CoachToday?
    @Published var loading = false
    @Published var available = HKHealthStore.isHealthDataAvailable()

    private let store = HKHealthStore()
    private var raw: CoachRaw?

    var sleepNeed: Double {
        get { let v = UserDefaults.standard.double(forKey: Self.needKey); return v >= 300 ? v : 480 }
        set { UserDefaults.standard.set(newValue, forKey: Self.needKey); recompute() }
    }

    private var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis),
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.heartRate),
            HKQuantityType(.respiratoryRate),
            HKQuantityType(.stepCount),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.appleSleepingWristTemperature),
            HKQuantityType(.bodyMass),
            HKQuantityType(.height),
            HKObjectType.workoutType()
        ]
        if let dob = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) { s.insert(dob) }
        if let sex = HKObjectType.characteristicType(forIdentifier: .biologicalSex) { s.insert(sex) }
        return s
    }

    // Fragt nur einmal nach (iOS zeigt nur Daten, die noch nicht beantwortet sind)
    func requestAccess() async {
        guard available else { return }
        try? await store.requestAuthorization(toShare: [], read: readTypes)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        await load(force: true)
    }

    func loadIfNeeded() async {
        if !UserDefaults.standard.bool(forKey: Self.askedKey) { await requestAccess(); return }
        startObserving()
        if let r = raw, Date().timeIntervalSince(r.loadedAt) < 60 { recompute(); return }
        await load(force: false)
    }

    private var dirty = false
    func load(force: Bool) async {
        guard available else { return }
        if loading { dirty = true; return }
        loading = true
        do {
            raw = try await fetch()
            recompute()
        } catch {
            print("Glowrep Coach:", error)
        }
        loading = false
        if dirty { dirty = false; await load(force: true) }
    }

    // MARK: Live: neue Daten in Apple Health (Watch synchronisiert Puls, Schritte, Training …) lösen eine Neuberechnung aus
    private var observers: [HKObserverQuery] = []
    private var pending: Task<Void, Never>?

    func startObserving() {
        guard available, observers.isEmpty, UserDefaults.standard.bool(forKey: Self.askedKey) else { return }
        let types: [HKSampleType] = [
            HKQuantityType(.heartRate), HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate), HKQuantityType(.respiratoryRate),
            HKCategoryType(.sleepAnalysis), HKObjectType.workoutType()
        ]
        for type in types {
            let q = Self.observer(type)
            store.execute(q)
            observers.append(q)
        }
    }

    // nonisolated: HealthKit ruft das im Hintergrund auf, der Sprung auf den Main-Thread passiert erst im Task
    nonisolated private static func observer(_ type: HKSampleType) -> HKObserverQuery {
        HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in
            done()
            Task { @MainActor in GlowrepCoach.shared.scheduleRefresh() }
        }
    }

    // Viele kleine Updates kurz hintereinander werden gesammelt: höchstens einmal pro Minute neu laden
    func scheduleRefresh() {
        guard pending == nil else { return }
        let since = raw.map { Date().timeIntervalSince($0.loadedAt) } ?? 999
        let wait = max(5, 60 - since)
        pending = Task {
            try? await Task.sleep(for: .seconds(wait))
            pending = nil
            await load(force: true)
        }
    }

    func recompute() {
        guard let raw = raw else { return }
        today = CoachMath.today(raw: raw, need: sleepNeed)
        var f = Set<String>()
        if !raw.nights.isEmpty { f.insert("sleep") }
        if !raw.hrvAll.isEmpty { f.insert("hrv") }
        if !raw.rhr.isEmpty { f.insert("rhr") }
        if !raw.hrMinutes.isEmpty { f.insert("hr") }
        if !raw.resp.isEmpty { f.insert("resp") }
        if !raw.temp.isEmpty { f.insert("temp") }
        if !raw.steps.isEmpty { f.insert("steps") }
        if !raw.workouts.isEmpty { f.insert("workouts") }
        found = f
    }

    @Published var found: Set<String> = []   // welche Datenarten Glowrep in Apple Health gefunden hat

    // Neuestes Körpergewicht und Alter aus Apple Health (für das Profil)
    func bodyMass() async -> (Date, Double)? {
        guard available else { return nil }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let s = try? await q.result(for: store).first else { return nil }
        return (s.endDate, s.quantity.doubleValue(for: .gramUnit(with: .kilo)))
    }

    func age() -> Int? {
        guard let dob = try? store.dateOfBirthComponents(), let y = dob.year else { return nil }
        let now = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        var a = (now.year ?? y) - y
        if let m = dob.month, let d = dob.day, (now.month ?? 1, now.day ?? 1) < (m, d) { a -= 1 }
        return a
    }

    // Fragt neue Datenarten an (iOS zeigt das Fenster nur, wenn noch etwas unbeantwortet ist)
    func askAgain() async {
        guard available else { return }
        try? await store.requestAuthorization(toShare: [], read: readTypes)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        startObserving()
        await load(force: true)
    }

    // MARK: Health-Abfragen

    private func fetch() async throws -> CoachRaw {
        var r = CoachRaw()
        let cal = Calendar.current, now = Date()
        let start = cal.date(byAdding: .day, value: -45, to: cal.startOfDay(for: now)) ?? now
        let bpm = HKUnit.count().unitDivided(by: .minute())

        r.nights = try await nights(from: start, to: now)

        // HRV: Messungen in der Nacht (Schlaffenster), sonst zwischen 0 und 10 Uhr
        let hrvSamples = try await samples(HKQuantityType(.heartRateVariabilitySDNN), from: start, to: now)
        r.hrvAll = hrvSamples.map { ($0.startDate, $0.quantity.doubleValue(for: .secondUnit(with: .milli))) }.filter { $0.1 > 0 }
        r.hrv = Self.nightly(r.hrvAll, nights: r.nights, log: true)

        let respSamples = try await samples(HKQuantityType(.respiratoryRate), from: start, to: now)
        r.resp = Self.nightly(respSamples.map { ($0.startDate, $0.quantity.doubleValue(for: bpm)) }, nights: r.nights, log: false)

        let tempSamples = try await samples(HKQuantityType(.appleSleepingWristTemperature), from: start, to: now)
        for s in tempSamples { r.temp[CoachMath.nightKey(s.endDate)] = s.quantity.doubleValue(for: .degreeCelsius()) }

        r.rhr = try await perDay(HKQuantityType(.restingHeartRate), .discreteAverage, bpm, from: start, to: now)
        r.steps = try await perDay(HKQuantityType(.stepCount), .cumulativeSum, .count(), from: start, to: now)

        // Puls je Minute der letzten 8 Tage (für die Belastung)
        let hrStart = cal.date(byAdding: .day, value: -30, to: cal.startOfDay(for: now)) ?? now
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: hrStart, end: now)),
            options: [.discreteAverage, .discreteMax], anchorDate: cal.startOfDay(for: now), intervalComponents: DateComponents(minute: 1))
        var minutes: [String: [(Date, Double)]] = [:]
        var seenMax = 0.0
        try await q.result(for: store).enumerateStatistics(from: hrStart, to: now) { s, _ in
            if let v = s.averageQuantity()?.doubleValue(for: bpm) {
                minutes[GlowrepShared.day(s.startDate), default: []].append((s.startDate, v))
            }
            if let m = s.maximumQuantity()?.doubleValue(for: bpm) { seenMax = max(seenMax, m) }
        }
        r.hrMinutes = minutes

        // Schritte je 15 Minuten: Alltagsaktivität (Gehen, Treppen …) zählt zur Belastung, auch ohne hohen Puls
        let sq = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: HKQuery.predicateForSamples(withStart: hrStart, end: now)),
            options: .cumulativeSum, anchorDate: cal.startOfDay(for: now), intervalComponents: DateComponents(minute: 15))
        var bins: [String: [(Date, Double)]] = [:]
        try await sq.result(for: store).enumerateStatistics(from: hrStart, to: now) { s, _ in
            if let v = s.sumQuantity()?.doubleValue(for: .count()), v > 0 {
                bins[GlowrepShared.day(s.startDate), default: []].append((s.startDate, v))
            }
        }
        r.stepBins = bins

        // Trainings seit gestern (für die Energiekurve)
        let wStart = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? now
        let wq = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: wStart, end: now))],
                                         sortDescriptors: [SortDescriptor(\.startDate)], limit: 50)
        r.workouts = try await wq.result(for: store).map {
            let n = Self.workoutName($0.workoutActivityType)
            return CoachWorkout(start: $0.startDate, end: $0.endDate, name: n.0, symbol: n.1)
        }

        // Maximalpuls: Formel nach Tanaka (208 − 0,7 × Alter) oder der höchste gemessene Wert, je nachdem was höher ist
        var age: Int?
        if let dob = try? store.dateOfBirthComponents(), let y = dob.year {
            age = cal.component(.year, from: now) - y
        }
        let formula = age.map { 208 - 0.7 * Double($0) } ?? 190
        r.hrMax = max(formula, min(seenMax, 220))
        r.female = (try? store.biologicalSex().biologicalSex) == .female
        r.loadedAt = now
        return r
    }

    nonisolated static func workoutName(_ t: HKWorkoutActivityType) -> (String, String) {
        switch t {
        case .traditionalStrengthTraining, .functionalStrengthTraining: return ("Kraft", "dumbbell.fill")
        case .running: return ("Laufen", "figure.run")
        case .walking: return ("Gehen", "figure.walk")
        case .hiking: return ("Wandern", "figure.hiking")
        case .cycling: return ("Rad", "figure.outdoor.cycle")
        case .swimming: return ("Schwimmen", "figure.pool.swim")
        case .yoga: return ("Yoga", "figure.yoga")
        case .tennis: return ("Tennis", "tennis.racket")
        case .soccer: return ("Fußball", "figure.soccer")
        case .basketball: return ("Basketball", "figure.basketball")
        case .highIntensityIntervalTraining: return ("HIIT", "figure.highintensity.intervaltraining")
        case .pickleball, .racquetball, .squash, .badminton, .paddleSports: return ("Schläger", "figure.racquetball")
        case .coreTraining: return ("Core", "figure.core.training")
        case .flexibility, .cooldown: return ("Dehnen", "figure.flexibility")
        default: return ("Training", "figure.mixed.cardio")
        }
    }

    private func samples(_ type: HKQuantityType, from: Date, to: Date) async throws -> [HKQuantitySample] {
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 20000)
        return try await q.result(for: store)
    }

    private func perDay(_ type: HKQuantityType, _ options: HKStatisticsOptions, _ unit: HKUnit, from: Date, to: Date) async throws -> [String: Double] {
        let cal = Calendar.current
        let q = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to)),
                                                      options: options, anchorDate: cal.startOfDay(for: to), intervalComponents: DateComponents(day: 1))
        var result: [String: Double] = [:]
        try await q.result(for: store).enumerateStatistics(from: from, to: to) { s, _ in
            let qty = options.contains(.cumulativeSum) ? s.sumQuantity() : s.averageQuantity()
            if let v = qty?.doubleValue(for: unit) { result[GlowrepShared.day(s.startDate)] = v }
        }
        return result
    }

    // Schlaf je Nacht mit Phasen. Pro Quelle getrennt, die Quelle mit dem meisten Schlaf zählt (meist die Apple Watch).
    private func nights(from: Date, to: Date) async throws -> [String: CoachNight] {
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                                                     predicate: HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-12 * 3600), end: to))],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 30000)
        var groups: [String: [String: [HKCategorySample]]] = [:]
        let cal = Calendar.current
        for s in try await q.result(for: store) {
            let h = cal.component(.hour, from: s.endDate)
            if h >= 14 && h < 19 { continue } // Mittagsschlaf zählt nicht zur Nacht
            groups[CoachMath.nightKey(s.endDate), default: [:]][s.sourceRevision.source.bundleIdentifier, default: []].append(s)
        }
        var out: [String: CoachNight] = [:]
        for (day, bySource) in groups {
            var best: CoachNight?
            for (_, list) in bySource {
                let n = Self.night(day: day, list)
                if n.asleep > (best?.asleep ?? 0) { best = n }
            }
            if let b = best, b.asleep >= 60 { out[day] = b }
        }
        return out
    }

    private static func night(day: String, _ list: [HKCategorySample]) -> CoachNight {
        var n = CoachNight(day: day)
        let asleepValues: Set<Int> = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let sleeps = list.filter { asleepValues.contains($0.value) }.sorted { $0.startDate < $1.startDate }
        guard let first = sleeps.first else { return n }
        n.bed = first.startDate
        var end = first.startDate
        for s in sleeps {
            let m = s.endDate.timeIntervalSince(s.startDate) / 60
            n.asleep += m
            switch HKCategoryValueSleepAnalysis(rawValue: s.value) ?? .asleepUnspecified {
            case .asleepDeep: n.deep += m
            case .asleepREM: n.rem += m
            case .asleepCore: n.core += m
            default: break
            }
            if s.startDate.timeIntervalSince(end) >= 5 * 60 { n.wakeups += 1 } // Lücke ab 5 min = aufgewacht
            end = max(end, s.endDate)
        }
        n.wake = end
        n.awake = list.filter { $0.value == HKCategoryValueSleepAnalysis.awake.rawValue && $0.startDate >= n.bed && $0.endDate <= n.wake }
            .reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
        return n
    }

    // Wert je Nacht: Messungen im Schlaffenster (±30 min), sonst 0–10 Uhr am Morgen
    private static func nightly(_ values: [(Date, Double)], nights: [String: CoachNight], log: Bool) -> [String: Double] {
        var inWindow: [String: [Double]] = [:], morning: [String: [Double]] = [:]
        let cal = Calendar.current
        for (t, v) in values where v > 0 {
            let key = CoachMath.nightKey(t)
            if let n = nights[key], t >= n.bed.addingTimeInterval(-1800), t <= n.wake.addingTimeInterval(1800) {
                inWindow[key, default: []].append(log ? Foundation.log(v) : v)
            } else if cal.component(.hour, from: t) < 10 {
                morning[GlowrepShared.day(t), default: []].append(log ? Foundation.log(v) : v)
            }
        }
        var out: [String: Double] = [:]
        for (k, list) in morning { out[k] = CoachMath.mean(list) }
        for (k, list) in inWindow { out[k] = CoachMath.mean(list) }
        if log { for (k, v) in out { out[k] = exp(v) } }
        return out
    }
}

// MARK: - Rechnen (ohne HealthKit, reine Mathematik)

enum CoachMath {
    // Nacht-Zuordnung: was bis 14 Uhr endet, gehört zum selben Tag, was am Abend endet, zum nächsten Morgen
    static func nightKey(_ end: Date) -> String { GlowrepShared.day(end.addingTimeInterval(10 * 3600)) }

    static func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
    static func sd(_ a: [Double]) -> Double {
        guard a.count > 1 else { return 0 }
        let m = mean(a)
        return sqrt(a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(a.count - 1))
    }
    static func phi(_ x: Double) -> Double { 0.5 * (1 + erf(x / 2.0.squareRoot())) }
    static func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
    // 1 innerhalb [a, b], linear auf 0 bis lo bzw. hi
    static func band(_ x: Double, lo: Double, a: Double, b: Double, hi: Double) -> Double {
        if x < a { return clamp((x - lo) / (a - lo)) }
        if x > b { return clamp((hi - x) / (hi - b)) }
        return 1
    }

    static func addDays(_ day: String, _ n: Int) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00"), let x = Calendar.current.date(byAdding: .day, value: n, to: d) else { return day }
        return GlowrepShared.day(x)
    }

    static func hm(_ min: Double) -> String {
        let m = Int(min.rounded())
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func word(_ v: Int, inverted: Bool = false) -> String {
        if inverted { return v >= 67 ? "hoch" : v >= 34 ? "mittel" : "niedrig" }
        return v >= 67 ? "gut" : v >= 34 ? "mittel" : "niedrig"
    }
    static func pct(_ x: Double) -> String { "\(x >= 0 ? "+" : "−")\(Int(abs(x * 100).rounded())) %" }
    static func thousands(_ x: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: x.rounded())) ?? "\(Int(x.rounded()))"
    }

    // Werte der 30 Tage vor `day` (ohne den Tag selbst)
    static func baseline(_ dict: [String: Double], before day: String, days: Int = 30) -> [Double] {
        let from = addDays(day, -days)
        return dict.filter { $0.key < day && $0.key >= from }.map(\.value)
    }

    // MARK: Belastung

    struct StrainResult { var trimp = 0.0; var value = 0; var easy = 0.0; var mid = 0.0; var hard = 0.0; var steps = 0.0; var stepTrimp = 0.0 }

    // Ein Stück Belastung: eine Pulsminute (zone 0–2) oder 15 Minuten Schritte ohne erhöhten Puls (zone 3)
    struct LoadBit { let t: Date; let trimp: Double; let minutes: Double; let zone: Int }
    static let trimpPerStep = 0.0015   // 1000 Schritte ≈ 1,5 TRIMP (10 000 Schritte Alltag ≈ 12 % Belastung)

    static func loadBits(raw: CoachRaw, day: String) -> [LoadBit] {
        let base = baseline(raw.rhr, before: day)
        let rest = raw.rhr[day] ?? (base.isEmpty ? 60 : mean(base))
        let reserve = max(40, raw.hrMax - rest)
        let (a, b) = raw.female ? (0.86, 1.67) : (0.64, 1.92)
        var out: [LoadBit] = []
        var covered = Set<Int>()   // 15-Minuten-Blöcke, in denen der Puls schon zählt
        let sorted = (raw.hrMinutes[day] ?? []).sorted { $0.0 < $1.0 }
        for (i, m) in sorted.enumerated() {
            let next = i + 1 < sorted.count ? sorted[i + 1].0 : m.0.addingTimeInterval(60)
            let dt = min(5, max(1, next.timeIntervalSince(m.0) / 60))
            let hrr = (m.1 - rest) / reserve
            guard hrr >= 0.2 else { continue }
            covered.insert(Int(m.0.timeIntervalSince1970 / 900))
            out.append(LoadBit(t: m.0, trimp: dt * hrr * a * exp(b * hrr), minutes: dt, zone: hrr < 0.5 ? 0 : hrr < 0.7 ? 1 : 2))
        }
        for s in raw.stepBins[day] ?? [] where !covered.contains(Int(s.0.timeIntervalSince1970 / 900)) {
            out.append(LoadBit(t: s.0, trimp: s.1 * trimpPerStep, minutes: s.1, zone: 3))
        }
        return out.sorted { $0.t < $1.t }
    }

    static func strain(raw: CoachRaw, day: String) -> StrainResult? {
        guard raw.hrMinutes[day]?.isEmpty == false || raw.stepBins[day]?.isEmpty == false else { return nil }
        var r = StrainResult()
        for bit in loadBits(raw: raw, day: day) {
            r.trimp += bit.trimp
            switch bit.zone {
            case 0: r.easy += bit.minutes
            case 1: r.mid += bit.minutes
            case 2: r.hard += bit.minutes
            default: r.stepTrimp += bit.trimp
            }
        }
        r.steps = (raw.stepBins[day] ?? []).reduce(0) { $0 + $1.1 }
        r.value = Int((100 * (1 - exp(-r.trimp / 120))).rounded())
        return r
    }

    // MARK: Energie

    static func energy(raw: CoachRaw, day: String, t: CoachToday) -> CoachEnergy? {
        let form: Double
        switch (t.recovery.morning ?? t.recovery.value, t.sleep.value) {
        case let (r?, s?): form = 0.65 * Double(r) + 0.35 * Double(s)
        case let (r?, nil): form = Double(r)
        case let (nil, s?): form = Double(s)
        default: return nil
        }
        let cal = Calendar.current, now = Date()
        var e = CoachEnergy()
        e.atWake = clamp(CoachEnergy.wakeLevel(form), 5, 100)
        var pts: [CoachEnergyPoint] = []
        let wake: Date
        if let n = t.night, n.wake > n.bed {
            // Nachtladung: 15…60 Punkte je nach Schlafwert, am Anfang (Tiefschlaf) schneller
            let charge = 15 + 45 * Double(t.sleep.value ?? 50) / 100
            e.start = max(3, e.atWake - charge)
            e.bed = n.bed; e.wake = n.wake
            let span = n.wake.timeIntervalSince(n.bed)
            var x = n.bed
            while x < n.wake {
                let f = x.timeIntervalSince(n.bed) / span
                pts.append(CoachEnergyPoint(t: x, v: e.start + (e.atWake - e.start) * (1 - pow(1 - f, 1.6))))
                x = x.addingTimeInterval(900)
            }
            wake = n.wake
        } else {
            wake = cal.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now
            e.start = e.atWake; e.wake = wake
        }
        guard now > wake else {
            pts.append(CoachEnergyPoint(t: now, v: e.atWake)); e.points = pts; e.now = e.atWake; return e
        }
        // Tagsüber: Grundverbrauch + Belastung aus Puls und Schritten (gleiche Rechnung wie der Belastungswert)
        let bits = loadBits(raw: raw, day: day).filter { $0.t >= wake }
        var level = e.atWake, x = wake, i = 0
        pts.append(CoachEnergyPoint(t: wake, v: level))
        while x < now {
            let nx = min(now, x.addingTimeInterval(600))
            var cost = nx.timeIntervalSince(x) / 3600 * CoachEnergy.perHour
            while i < bits.count && bits[i].t < nx {
                let c = bits[i].trimp * CoachEnergy.perTrimp
                cost += c; e.spent += c
                i += 1
            }
            level = max(0, level - cost)
            x = nx
            pts.append(CoachEnergyPoint(t: x, v: level))
        }
        e.points = pts
        e.now = level
        return e
    }

    // MARK: Schlaf

    struct SleepResult { var value = 0; var factors: [CoachFactor] = []; var need = 480.0; var parts: [(String, Double)] = [] }

    static func sleep(raw: CoachRaw, day: String, needBase: Double) -> SleepResult? {
        guard let n = raw.nights[day] else { return nil }
        // Bedarf: Grundbedarf + halbe Schlafschuld der letzten 3 Nächte (max. 1 h) + 15 min nach harter Belastung gestern
        var debt = 0.0
        for i in 1...3 { if let p = raw.nights[addDays(day, -i)] { debt += max(0, needBase - p.asleep) } }
        var need = needBase + min(60, debt * 0.5)
        let yStrain = strain(raw: raw, day: addDays(day, -1))?.value ?? 0
        if yStrain >= 60 { need += 15 }

        var parts: [(String, Double, Double)] = [] // Name, Gewicht, Punkte 0…1
        let dur = clamp((n.asleep / need - 0.5) / 0.5)
        parts.append(("Dauer", 45, dur))
        if n.hasStages {
            let deepShare = n.deep / n.asleep, remShare = n.rem / n.asleep
            let st = (band(deepShare, lo: 0.05, a: 0.13, b: 0.23, hi: 0.35) + band(remShare, lo: 0.08, a: 0.20, b: 0.25, hi: 0.38)) / 2
            parts.append(("Phasen", 20, st))
            parts.append(("Unterbrechungen", 5, clamp(1 - Double(max(0, n.wakeups - 1)) / 3)))
        }
        parts.append(("Effizienz", 15, clamp((n.efficiency - 0.7) / 0.2)))
        let week = (0..<7).compactMap { raw.nights[addDays(day, -$0)] }
        if week.count >= 3 {
            // Uhrzeiten als Minuten ab 18 Uhr des Vorabends (damit Mitternacht kein Sprung ist)
            func rel(_ d: Date, _ key: String) -> Double {
                guard let ref = GlowrepShared.date(addDays(key, -1), time: "18:00") else { return 0 }
                return d.timeIntervalSince(ref) / 60
            }
            let sdBed = sd(week.map { rel($0.bed, $0.day) }), sdWake = sd(week.map { rel($0.wake, $0.day) })
            parts.append(("Regelmäßigkeit", 15, clamp(1 - ((sdBed + sdWake) / 2 - 30) / 60)))
        }
        let total = parts.reduce(0) { $0 + $1.1 }
        let score = parts.reduce(0) { $0 + $1.1 * $1.2 } / total * 100

        var f: [CoachFactor] = []
        let short = need - n.asleep
        f.append(CoachFactor(name: "Dauer", detail: "\(hm(n.asleep)) von \(hm(need)) Bedarf", effect: short <= 15 ? 1 : short > 60 ? -1 : 0))
        if n.hasStages {
            let ph = parts.first(where: { $0.0 == "Phasen" })?.2 ?? 1
            f.append(CoachFactor(name: "Tiefschlaf und REM",
                                 detail: "Tief \(Int((n.deep / n.asleep * 100).rounded())) % · REM \(Int((n.rem / n.asleep * 100).rounded())) %",
                                 effect: ph >= 0.8 ? 1 : ph < 0.5 ? -1 : 0))
        }
        f.append(CoachFactor(name: "Effizienz", detail: "\(Int((n.efficiency * 100).rounded())) % der Zeit im Bett geschlafen", effect: n.efficiency >= 0.88 ? 1 : n.efficiency < 0.8 ? -1 : 0))
        if let reg = parts.first(where: { $0.0 == "Regelmäßigkeit" }) {
            f.append(CoachFactor(name: "Regelmäßigkeit", detail: reg.2 >= 0.8 ? "feste Schlafzeiten" : reg.2 < 0.4 ? "Schlafzeiten schwanken stark" : "Schlafzeiten schwanken etwas", effect: reg.2 >= 0.8 ? 1 : reg.2 < 0.4 ? -1 : 0))
        }
        if n.hasStages {
            f.append(CoachFactor(name: "Unterbrechungen", detail: n.wakeups == 1 ? "1-mal wach" : "\(n.wakeups)-mal wach", effect: n.wakeups <= 1 ? 1 : n.wakeups >= 3 ? -1 : 0))
        }
        return SleepResult(value: Int(score.rounded()), factors: f, need: need, parts: parts.map { ($0.0, $0.2) })
    }

    // MARK: Erholung

    struct RecoveryResult { var value: Int?; var calibrating = false; var factors: [CoachFactor] = []; var zHRV: Double?; var dRHR: Double?; var hrvPct: Double?; var sick = false }

    static func recovery(raw: CoachRaw, day: String, sleepScore: Int?) -> RecoveryResult {
        var r = RecoveryResult()
        let hrvBase = baseline(raw.hrv, before: day).filter { $0 > 0 }
        let rhrBase = baseline(raw.rhr, before: day).filter { $0 > 0 }
        guard let hrv = raw.hrv[day], hrvBase.count >= 7 else {
            r.calibrating = raw.hrv[day] != nil || raw.nights[day] != nil
            return r
        }
        var sum = 0.0, wsum = 0.0
        let lnBase = hrvBase.map { log($0) }
        let zH = (log(hrv) - mean(lnBase)) / max(0.08, sd(lnBase))
        sum += 0.5 * clamp(zH, -3, 3); wsum += 0.5
        r.zHRV = zH
        r.hrvPct = hrv / exp(mean(lnBase)) - 1
        r.factors.append(CoachFactor(name: "HRV (Herzratenvariabilität)", detail: "\(Int(hrv.rounded())) ms · Schnitt \(Int(exp(mean(lnBase)).rounded())) ms · 50 %", effect: zH >= 0.3 ? 1 : zH <= -0.5 ? -1 : 0))
        if let rhr = raw.rhr[day], rhrBase.count >= 7 {
            let zR = -(rhr - mean(rhrBase)) / max(1.5, sd(rhrBase))
            sum += 0.25 * clamp(zR, -3, 3); wsum += 0.25
            r.dRHR = rhr - mean(rhrBase)
            r.factors.append(CoachFactor(name: "Ruhepuls", detail: "\(Int(rhr.rounded())) · Schnitt \(Int(mean(rhrBase).rounded())) · 25 %", effect: zR >= 0.3 ? 1 : zR <= -0.5 ? -1 : 0))
        }
        if let s = sleepScore {
            let zS = (Double(s) - 70) / 15
            sum += 0.15 * clamp(zS, -3, 3); wsum += 0.15
            r.factors.append(CoachFactor(name: "Schlaf", detail: "Schlaf-Score \(s) · 15 %", effect: s >= 75 ? 1 : s < 60 ? -1 : 0))
        }
        var z = sum / wsum * 0.9
        // Infekt-Zeichen: Atemfrequenz +1/min oder Hauttemperatur +0,5 °C über dem Normalbereich
        var penalty = 0.0, notes: [String] = []
        let respBase = baseline(raw.resp, before: day)
        if let resp = raw.resp[day], respBase.count >= 7 {
            let d = resp - mean(respBase)
            if d > 1 { penalty += (d - 1) * 1.5; notes.append("Atmung +\(String(format: "%.1f", d))/min") }
        }
        let tempBase = baseline(raw.temp, before: day)
        if let t = raw.temp[day], tempBase.count >= 5 {
            let d = t - mean(tempBase)
            if d > 0.5 { penalty += (d - 0.5) * 3; notes.append("Temperatur +\(String(format: "%.1f", d)) °C") }
        }
        z -= 0.1 * min(3, penalty) * 3
        r.sick = penalty >= 0.75
        r.factors.append(CoachFactor(name: "Atmung und Temperatur", detail: notes.isEmpty ? "im Normalbereich · 10 %" : notes.joined(separator: " · "), effect: notes.isEmpty ? 0 : -1))
        r.value = Int((100 * clamp(phi(0.25 + 1.3 * z), 0.01, 0.99)).rounded())
        return r
    }

    // MARK: Alles für heute

    static func today(raw: CoachRaw, need: Double) -> CoachToday {
        let day = GlowrepShared.day(Date())
        var t = CoachToday()
        t.night = raw.nights[day]
        t.hasWatchData = !raw.hrv.isEmpty || !raw.hrMinutes.isEmpty

        // Schlaf
        let sl = sleep(raw: raw, day: day, needBase: need)
        t.sleepNeed = sl?.need ?? need
        if let sl = sl, let n = t.night {
            t.sleep.value = sl.value
            t.sleep.word = word(sl.value)
            t.sleep.sub = hm(n.asleep)
            t.sleep.factors = sl.factors
            t.sleep.summary = sl.value >= 80 ? "Erholsame Nacht. Dauer, Phasen und Rhythmus passen."
                : sl.value >= 60 ? "Ordentliche Nacht, aber nicht ganz das, was dein Körper braucht."
                : "Zu wenig oder unruhiger Schlaf. Heute Abend früher ins Bett hilft am meisten."
        } else {
            t.sleep.sub = "keine Daten"
            t.sleep.summary = "Für heute Nacht gibt es keine Schlafdaten. Trag die Apple Watch beim Schlafen und schalte in der Health-App den Schlaf-Fokus ein."
        }

        // Erholung
        let rec = recovery(raw: raw, day: day, sleepScore: sl?.value)
        t.recovery.value = rec.value
        t.recovery.calibrating = rec.calibrating
        t.recovery.factors = rec.factors
        if let v = rec.value {
            t.recovery.word = word(v)
            t.recovery.sub = word(v)
            t.recovery.summary = rec.sick ? "Atmung oder Temperatur sind erhöht. Das kann ein Infekt sein: heute lieber Pause."
                : v >= 67 ? "Gut erholt. Dein Nervensystem ist im Gleichgewicht, du kannst heute normal bis intensiv trainieren."
                : v >= 34 ? "Mittel erholt. Normal trainieren geht, steigere nur, wenn sich die ersten Sätze gut anfühlen."
                : "Wenig erholt. Dein Körper arbeitet noch an den letzten Tagen. Heute leichter trainieren oder aktiv erholen."
        } else {
            t.recovery.sub = rec.calibrating ? "kalibriert" : "keine Daten"
            t.recovery.summary = rec.calibrating ? "Glowrep lernt gerade deinen Normalbereich. Nach 7 Nächten mit Apple Watch gibt es hier einen Wert."
                : "Für die Erholung braucht Glowrep HRV-Messungen der Apple Watch aus der Nacht."
        }

        // Belastung + Ziel je nach Erholung
        if let rv = rec.value {
            t.strainTarget = rec.sick ? 0...20 : rv >= 67 ? 60...85 : rv >= 34 ? 40...65 : 15...35
        }
        if let st = strain(raw: raw, day: day) {
            t.strain.value = st.value
            t.strain.word = st.value >= 67 ? "hoch" : st.value >= 34 ? "mittel" : "locker"
            t.strain.sub = t.strainTarget.map { "Ziel \($0.lowerBound)–\($0.upperBound)" } ?? t.strain.word
            t.zones = (Int(st.easy.rounded()), Int(st.mid.rounded()), Int(st.hard.rounded()))
            t.strain.factors = [
                CoachFactor(name: "Locker (20–50 % Pulsreserve)", detail: "\(Int(st.easy.rounded())) min", effect: 0),
                CoachFactor(name: "Mittel (50–70 %)", detail: "\(Int(st.mid.rounded())) min", effect: 0),
                CoachFactor(name: "Hart (über 70 %)", detail: "\(Int(st.hard.rounded())) min", effect: 0),
                CoachFactor(name: "Alltag (Schritte)", detail: "\(thousands(st.steps)) Schritte · +\(Int((100 * (1 - exp(-st.stepTrimp / 120))).rounded())) %", effect: 0)
            ]
            if let tg = t.strainTarget {
                t.strain.summary = st.value < tg.lowerBound ? "Noch unter deinem Ziel für heute (\(tg.lowerBound)–\(tg.upperBound) %). Das Training bringt dich dahin."
                    : st.value > tg.upperBound ? "Über deinem Ziel für heute. Mehr ist heute nicht nötig, gönn dir Erholung."
                    : "Genau im Ziel für heute. Gut dosiert."
            } else {
                t.strain.summary = "Belastung aus deinem Puls über den Tag. Je länger und höher der Puls, desto mehr."
            }
        } else {
            t.strain.sub = "keine Daten"
            t.strain.summary = "Für die Belastung braucht Glowrep Puls- oder Schrittdaten aus Apple Health."
        }

        // Erholung live: der Morgenwert ist die Basis, die Belastung des Tages zehrt daran,
        // frische HRV-Messungen von tagsüber (Apple Watch misst mehrmals am Tag) korrigieren leicht
        if let v = rec.value, !rec.sick {
            var live = Double(v) - 0.2 * Double(t.strain.value ?? 0)
            let startToday = Calendar.current.startOfDay(for: Date())
            let wakeT = t.night?.wake ?? startToday.addingTimeInterval(9 * 3600)
            if let last = raw.hrvAll.last, last.0 > wakeT.addingTimeInterval(1800) {
                let from = startToday.addingTimeInterval(-30 * 86400)
                let dayBase = raw.hrvAll.filter { $0.0 >= from && $0.0 < startToday && Calendar.current.component(.hour, from: $0.0) >= 10 }.map { log($0.1) }
                if dayBase.count >= 10 {
                    let z = (log(last.1) - mean(dayBase)) / max(0.1, sd(dayBase))
                    live += clamp(z, -1.5, 1.5) * 4
                }
            }
            let lv = Int(clamp(live.rounded(), 1, 99))
            if lv != v {
                t.recovery.morning = v
                t.recovery.value = lv
                t.recovery.sub = "morgens \(v)"
                t.recovery.summary += lv < v ? " Seit dem Morgen ist der Wert durch deine Aktivität auf \(lv) gesunken." : " Frische Messungen von tagsüber heben den Wert auf \(lv)."
            }
        }

        // Verlauf der letzten 30 Tage (Trends), davon 7 Tage für die Details
        let week = addDays(day, -6)
        for i in stride(from: 29, through: 0, by: -1) {
            let d = addDays(day, -i)
            let s = sleep(raw: raw, day: d, needBase: need)
            if let v = s?.value { t.sleep.long.append(CoachPoint(day: d, value: v)) }
            if let v = recovery(raw: raw, day: d, sleepScore: s?.value).value { t.recovery.long.append(CoachPoint(day: d, value: v)) }
            if let v = strain(raw: raw, day: d)?.value { t.strain.long.append(CoachPoint(day: d, value: v)) }
        }
        t.sleep.history = t.sleep.long.filter { $0.day >= week }
        t.recovery.history = t.recovery.long.filter { $0.day >= week }
        t.strain.history = t.strain.long.filter { $0.day >= week }

        // Tageskarte
        let sv = t.sleep.value, rv = rec.value
        if rec.sick {
            t.headline = "Heute: Pause"; t.symbol = "cross.case.fill"; t.level = -1
            t.advice = "Atmung oder Hauttemperatur sind in der Nacht erhöht. Das ist oft ein früher Infekt. Lass das Training heute aus, trink viel und geh früh schlafen."
        } else if let rv = rv {
            if rv >= 67 && (sv ?? 100) >= 70 {
                t.headline = "Heute: Gas geben"; t.symbol = "flame.fill"; t.level = 2
                t.advice = "Dein Körper ist bereit. Trainiere wie geplant, bei den schweren Sätzen darfst du heute eine Stufe höher gehen."
            } else if rv >= 67 {
                t.headline = "Heute: locker steigern"; t.symbol = "sun.max.fill"; t.level = 1
                t.advice = "Gut erholt, aber der Schlaf war knapp. Trainiere normal und geh heute Abend früher ins Bett."
            } else if rv >= 34 {
                t.headline = "Heute: normal trainieren"; t.symbol = "figure.strengthtraining.traditional"; t.level = 1
                t.advice = "Ein ganz normaler Tag. Steigere nur, wenn sich die ersten Sätze gut anfühlen."
            } else {
                t.headline = "Heute: Gang runter"; t.symbol = "tortoise.fill"; t.level = 0
                t.advice = "Dein Körper ist noch nicht erholt. Nimm 10–20 % weniger Gewicht, einen Satz weniger, oder mach Yoga oder einen Spaziergang."
            }
        } else if let sv = sv {
            t.headline = sv >= 70 ? "Gut geschlafen" : "Kurze Nacht"; t.symbol = "moon.stars.fill"; t.level = 1
            t.advice = sv >= 70 ? "Gute Grundlage für heute. Für die Erholung lernt Glowrep noch deinen Normalbereich."
                : "Der Schlaf war knapp. Trainiere normal, aber steigere heute nicht."
        } else {
            t.headline = "Willkommen bei Home"; t.symbol = "applewatch"
            t.advice = "Trag die Apple Watch auch nachts. Dann zeigt Glowrep hier jeden Morgen Schlaf, Erholung und Belastung mit einer Empfehlung."
        }
        if let p = rec.hrvPct { t.chips.append(CoachChip(text: "HRV \(pct(p))", tone: p >= 0.03 ? 1 : p <= -0.1 ? -1 : 0)) }
        if let d = rec.dRHR { t.chips.append(CoachChip(text: "Ruhepuls \(d >= 0 ? "+" : "−")\(Int(abs(d).rounded()))", tone: d <= -1 ? 1 : d >= 3 ? -1 : 0)) }
        if let n = t.night {
            let diff = n.asleep - t.sleepNeed
            t.chips.append(CoachChip(text: abs(diff) < 15 ? "Schlaf \(hm(n.asleep))" : "Schlaf \(diff > 0 ? "+" : "−")\(hm(abs(diff)))", tone: diff >= -15 ? 1 : diff < -60 ? -1 : 0))
        }

        // Körperwerte: immer der neueste Wert, verglichen mit deinem Normalbereich (Schnitt ± 1 Streuung)
        let now = Date(), cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        func when(_ d: Date) -> String {
            let m = now.timeIntervalSince(d) / 60
            if m < 15 { return "gerade eben" }
            if m < 60 { return "vor \(Int(m)) min" }
            return cal.isDate(d, inSameDayAs: now) ? "heute \(clock(d))" : "gestern \(clock(d))"
        }
        func hist(_ dict: [String: Double]) -> [CoachValuePoint] {
            (0..<14).reversed().compactMap { i in let d = addDays(day, -i); return dict[d].map { CoachValuePoint(day: d, v: $0) } }
        }
        func vital(_ key: String, _ name: String, _ v: Double?, _ base: [Double], unit: String, digits: Int, minSD: Double,
                   lowerIsBetter: Bool = false, higherIsBetter: Bool = false, signed: Bool = false, when w: String, history: [CoachValuePoint] = []) {
            guard let v = v else { return }
            let fmtV = { (x: Double) -> String in
                digits == 0 ? thousands(x) : String(format: "%.\(digits)f", x).replacingOccurrences(of: ".", with: ",")
            }
            guard base.count >= 7 else {
                t.vitals.append(CoachVital(key: key, name: name, value: fmtV(v), unit: unit, range: "Normalbereich folgt", pos: nil, ok: true, when: w, history: history)); return
            }
            let m = mean(base), s = max(minSD, sd(base))
            let pos = clamp(0.5 + (v - m) / s * 0.2, 0.04, 0.96)
            let ok = abs(v - m) <= s || (lowerIsBetter && v < m) || (higherIsBetter && v > m)
            let normal = "\(fmtV(max(0, m - s)))–\(fmtV(m + s)) \(unit)"
            if signed {
                let d = v - m
                t.vitals.append(CoachVital(key: key, name: name, value: (d >= 0 ? "+" : "−") + fmtV(abs(d)), unit: unit, range: "Abweichung zum Schnitt",
                                           pos: pos, ok: d <= s, when: w, high: d > s, normal: "±\(fmtV(s)) \(unit) um deinen Schnitt", history: history))
            } else {
                t.vitals.append(CoachVital(key: key, name: name, value: fmtV(v), unit: unit, range: "Normal: \(fmtV(max(0, m - s)))–\(fmtV(m + s))",
                                           pos: pos, ok: ok, when: w, high: v > m, normal: normal, history: history))
            }
        }
        // HRV: letzte Messung (die Watch misst auch tagsüber), Normalbereich aus allen Messungen der letzten 30 Tage
        if let last = raw.hrvAll.last, now.timeIntervalSince(last.0) < 36 * 3600 {
            let from = startToday.addingTimeInterval(-30 * 86400)
            let base = raw.hrvAll.filter { $0.0 >= from && $0.0 < startToday }.map(\.1)
            vital("hrv", "HRV", last.1, base, unit: "ms", digits: 0, minSD: 3, higherIsBetter: true, when: when(last.0), history: hist(raw.hrv))
        }
        vital("rhr", "Ruhepuls", raw.rhr[day], baseline(raw.rhr, before: day), unit: "S/min", digits: 0, minSD: 1.5, lowerIsBetter: true,
              when: "heute", history: hist(raw.rhr))
        // Puls gerade: letzte Minute mit Messung, dazu der Verlauf des Tages
        if let mins = raw.hrMinutes[day], let last = mins.max(by: { $0.0 < $1.0 }), now.timeIntervalSince(last.0) < 3 * 3600 {
            let rest = raw.rhr[day] ?? mean(baseline(raw.rhr, before: day))
            let curve = mins.sorted { $0.0 < $1.0 }.enumerated().filter { $0.offset % 5 == 0 }.map { CoachEnergyPoint(t: $0.element.0, v: $0.element.1) }
            let inWorkout = raw.workouts.contains { $0.start <= last.0 && $0.end >= last.0.addingTimeInterval(-300) }
            let ok = inWorkout || rest <= 0 || last.1 < rest + 45
            t.vitals.append(CoachVital(key: "hr", name: "Puls", value: "\(Int(last.1.rounded()))", unit: "S/min",
                                       range: rest > 0 ? "Ruhepuls \(Int(rest.rounded()))" : "", pos: nil, ok: ok, when: when(last.0),
                                       high: !ok, normal: rest > 0 ? "\(Int(rest.rounded()))–\(Int((rest + 45).rounded())) S/min im Alltag" : "", curve: curve))
        }
        vital("resp", "Atemfrequenz", raw.resp[day], baseline(raw.resp, before: day), unit: "/min", digits: 1, minSD: 0.4,
              when: "heute Nacht", history: hist(raw.resp))
        vital("temp", "Hauttemperatur", raw.temp[day], baseline(raw.temp, before: day), unit: "°C", digits: 1, minSD: 0.2, signed: true,
              when: "heute Nacht", history: hist(raw.temp))
        if let st = raw.steps[day], st > 0 {
            vital("steps", "Schritte", st, baseline(raw.steps, before: day), unit: "", digits: 0, minSD: 500, higherIsBetter: true,
                  when: "heute bis jetzt", history: hist(raw.steps))
        }
        t.steps = raw.steps[day]
        t.workouts = raw.workouts.filter { $0.end > startToday }
        t.updated = raw.loadedAt

        t.tips = tips(raw: raw, day: day, t: t)
        t.energy = energy(raw: raw, day: day, t: t)
        return t
    }

    // MARK: Insights & Biohacks: nur, wenn deine Daten einen Anlass geben

    static func tips(raw: CoachRaw, day: String, t: CoachToday) -> [CoachTip] {
        var out: [CoachTip] = []
        let week = (0..<7).compactMap { raw.nights[addDays(day, -$0)] }
        func rel(_ d: Date) -> Double { // Minuten nach 18 Uhr
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            return m >= 18 * 60 ? m - 18 * 60 : m + 6 * 60
        }
        if week.count >= 4 {
            let beds = week.map { rel($0.bed) }
            if let lo = beds.min(), let hi = beds.max(), hi - lo >= 75,
               let early = week.min(by: { rel($0.bed) < rel($1.bed) }), let late = week.max(by: { rel($0.bed) < rel($1.bed) }) {
                out.append(CoachTip(symbol: "moon.fill", color: .indigo, title: "Feste Schlafenszeit",
                                    text: "Du bist diese Woche zwischen \(clock(early.bed)) und \(clock(late.bed)) eingeschlafen. Ein fester Rhythmus (±30 min) verbessert Tiefschlaf und HRV."))
            }
            // Spätes Einschlafen und Tiefschlaf im Vergleich (30 Tage)
            let month = (0..<30).compactMap { raw.nights[addDays(day, -$0)] }.filter { $0.hasStages }
            let lateN = month.filter { rel($0.bed) > 5.5 * 60 }, earlyN = month.filter { rel($0.bed) <= 5.5 * 60 }
            if lateN.count >= 3 && earlyN.count >= 3 {
                let dl = mean(lateN.map { $0.deep }), de = mean(earlyN.map { $0.deep })
                if de - dl >= 8 {
                    out.append(CoachTip(symbol: "bed.double.fill", color: .purple, title: "Früher schlafen, mehr Tiefschlaf",
                                        text: "In Nächten nach 23:30 hattest du im Schnitt \(Int((de - dl).rounded())) min weniger Tiefschlaf als in früheren Nächten."))
                }
            }
        }
        if let n = t.night, n.asleep < t.sleepNeed - 45 {
            // auf volle halbe Stunden gerundet (22:30 statt 22:29)
            let secs = (Calendar.current.date(byAdding: .minute, value: -Int(t.sleepNeed + 15), to: n.wake.addingTimeInterval(86400)) ?? n.wake).timeIntervalSince1970
            let bedtime = Date(timeIntervalSince1970: (secs / 1800).rounded() * 1800)
            out.append(CoachTip(symbol: "cup.and.saucer.fill", color: .brown, title: "Koffein bis \(clock(bedtime.addingTimeInterval(-9 * 3600)))",
                                text: "Koffein wirkt 6–9 Stunden nach. Für \(clock(bedtime)) Schlafenszeit ist das die letzte Tasse."))
        }
        if let st = raw.steps[addDays(day, -1)], st < 7000 {
            out.append(CoachTip(symbol: "figure.walk", color: .green, title: "10 Minuten gehen nach dem Essen",
                                text: "Senkt den Blutzucker-Anstieg und hilft beim Fettabbau. Gestern \(Int(st).formatted(.number.locale(Locale(identifier: "de_DE")))) Schritte, gut sind 8.000 und mehr."))
        }
        if let rv = t.recovery.value, rv < 34 {
            out.append(CoachTip(symbol: "wind", color: .teal, title: "Langsam atmen",
                                text: "5 Minuten ruhig atmen (4 s ein, 6 s aus) aktiviert den Ruhenerv und hebt die HRV kurzfristig."))
        }
        if let tg = t.strainTarget, let rv = t.recovery.value, rv >= 67 {
            out.append(CoachTip(symbol: "flame.fill", color: .orange, title: "Belastung nach Erholung",
                                text: "Gut erholt verträgst du mehr. Heute sind \(tg.lowerBound)–\(tg.upperBound) % Belastung ein gutes Ziel."))
        }
        if out.count < 2 {
            out.append(CoachTip(symbol: "sun.horizon.fill", color: .yellow, title: "Morgenlicht",
                                text: "10 Minuten Tageslicht kurz nach dem Aufstehen stellen die innere Uhr und machen abends früher müde."))
        }
        return Array(out.prefix(4))
    }
}
