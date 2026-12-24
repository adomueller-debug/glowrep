import Foundation
import HealthKit

// MARK: - Sporteinheiten aus Apple Health (Uhr, Bänder und andere Apps)
// Einzige Quelle für Touren, Läufe, Skitage usw.: gelesen, von Doppelten bereinigt, ohne celados eigene Trainings.
// Fehlende Werte bleiben nil und werden nie geschätzt. Nichts davon verlässt das iPhone.

struct SportSession: Identifiable, Hashable {
    let id: UUID
    let start: Date
    let end: Date
    let sport: String          // Schlüssel aus SPORTS in index.html, sonst "andere"
    let name: String
    let symbol: String
    var minutes: Double        // ohne Pausen
    var meters: Double?
    var kcal: Double?
    var avgHR: Double?
    var maxHR: Double?
    var up: Double?
    var down: Double?
    var day: String            // Starttag
}

@MainActor
final class SportStore: ObservableObject {
    static let shared = SportStore()
    @Published private(set) var recent: [SportSession] = []   // 30 Tage, neueste zuerst
    @Published private var older: [String: [SportSession]] = [:]   // ältere Tage, die man auf Fitness ansieht
    let store = HKHealthStore()
    private var own: [DateInterval] = []

    // Zusätzliche Leserechte (Strecke und Route), siehe GlowrepCoach.readTypes
    nonisolated static var readTypes: Set<HKObjectType> {
        [HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling), HKQuantityType(.distanceSwimming),
         HKQuantityType(.distanceDownhillSnowSports), HKSeriesType.workoutRoute()]
    }

    func load() async {
        let now = Date()
        let from = Calendar.current.date(byAdding: .day, value: -30, to: Calendar.current.startOfDay(for: now)) ?? now
        let list = await sessions(from: from, to: now)
        if list != recent { recent = list }
    }

    func sessions(from: Date, to: Date) async -> [SportSession] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let q = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1000)
        guard let found = try? await q.result(for: store) else { return [] }
        let saved = found.filter(Self.isOwn).map { DateInterval(start: $0.startDate, end: $0.endDate) }
        return Self.dedupe(Self.withoutOwn(found.filter { !Self.isOwn($0) }.map(Self.session), own + saved))
    }

    // Einheiten eines Tages, auch vor den geladenen 30 Tagen (nach loadDay)
    func day(_ d: String) -> [SportSession] {
        let list = recent.filter { $0.day == d }
        return (list + (older[d] ?? []).filter { o in !list.contains { $0.id == o.id } }).sorted { $0.start < $1.start }
    }

    func loadDay(_ d: String) async {
        guard d < CoachMath.addDays(GlowrepShared.day(Date()), -29), let from = GlowrepShared.date(d, time: "00:00") else { return }
        let l = await sessions(from: from, to: from.addingTimeInterval(86400)).filter { $0.day == d }
        if l != older[d] ?? [] { older[d] = l }
    }

    // Abgehakte geplante Sportarten (Zeilen mit „sp“), die an diesem Tag aufgezeichnet sind: ihre act-Kennungen.
    // Eine Einheit deckt höchstens einen Eintrag, ab 10 Minuten wie beim Abhaken (TourBridge.check).
    func recorded(_ planned: [UINode], day d: String?) -> Set<String> {
        guard let d, !planned.isEmpty else { return [] }
        var left: [String] = day(d).filter { $0.minutes >= 10 && $0.sport != "andere" }.map(\.sport)
        var out: Set<String> = []
        for n in planned where n.bool("check") {
            guard let a = n.str("act"), let i = left.firstIndex(of: n.str("sp") ?? "") else { continue }
            left.remove(at: i)
            out.insert(a)
        }
        return out
    }

    // Zeiten der Trainings in celado. Nötig neben Apple Health: läuft eine andere App mit, speichert celado dort kein eigenes.
    func setOwn(_ list: [DateInterval]) {
        guard list != own else { return }
        own = list
        let l = Self.withoutOwn(recent, list)
        if l != recent { recent = l }
    }

    // Krafttraining, das eine andere App parallel zu celado aufgezeichnet hat, steht schon als Training da
    nonisolated static func withoutOwn(_ s: [SportSession], _ own: [DateInterval]) -> [SportSession] {
        s.filter { x in
            guard ["Kraft", "Core", "Training", "HIIT"].contains(x.name) else { return true }
            let half = x.end.timeIntervalSince(x.start) / 2
            return !own.contains { min($0.end, x.end).timeIntervalSince(max($0.start, x.start)) >= max(1, half) }
        }
    }

    nonisolated private static func isOwn(_ w: HKWorkout) -> Bool {
        w.sourceRevision.source.bundleIdentifier.hasPrefix("com.adomueller.glowrep")
    }

    // Einheiten der letzten `days` Tage, heute eingeschlossen
    func period(_ days: Int) async -> [SportSession] {
        let now = Date(), cal = Calendar.current
        return await sessions(from: cal.date(byAdding: .day, value: -(days - 1), to: cal.startOfDay(for: now)) ?? now, to: now)
    }

    func workout(_ id: UUID) async -> HKWorkout? {
        let q = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [SortDescriptor(\.startDate)], limit: 1)
        return try? await q.result(for: store).first
    }

    // Uhr und Sport-App zeichnen dieselbe Einheit auf: sie zählt nur einmal. „andere“ passt zu jeder Sportart,
    // weil manche Bänder die Sportart nicht erkennen. Behalten: erkannte Sportart, dann mit Strecke, dann die längere.
    nonisolated static func dedupe(_ s: [SportSession]) -> [SportSession] {
        func better(_ a: SportSession, _ b: SportSession) -> Bool {
            if (a.sport == "andere") != (b.sport == "andere") { return b.sport == "andere" }
            if (a.meters != nil) != (b.meters != nil) { return a.meters != nil }
            return a.minutes > b.minutes
        }
        var kept: [SportSession] = []
        for x in s.sorted(by: better) {
            let twin = kept.contains { k in
                guard k.sport == x.sport || x.sport == "andere" else { return false }
                let overlap = min(k.end, x.end).timeIntervalSince(max(k.start, x.start))
                let shorter = min(k.end.timeIntervalSince(k.start), x.end.timeIntervalSince(x.start))
                return shorter > 0 && overlap / shorter >= 0.5
            }
            if !twin { kept.append(x) }
        }
        return kept.sorted { $0.start > $1.start }
    }

    nonisolated private static func session(_ w: HKWorkout) -> SportSession {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let n = GlowrepCoach.workoutName(w.workoutActivityType)
        let hr = w.statistics(for: HKQuantityType(.heartRate))
        var meters: Double?
        for id in [HKQuantityTypeIdentifier.distanceCycling, .distanceWalkingRunning, .distanceSwimming, .distanceDownhillSnowSports] where meters == nil {
            if let v = w.statistics(for: HKQuantityType(id))?.sumQuantity()?.doubleValue(for: .meter()), v > 0 { meters = v }
        }
        func climb(_ key: String) -> Double? {
            if let q = w.metadata?[key] as? HKQuantity { return q.doubleValue(for: .meter()) }
            let parts = (w.workoutEvents ?? []).filter { $0.type == .segment }.compactMap { ($0.metadata?[key] as? HKQuantity)?.doubleValue(for: .meter()) }
            return parts.isEmpty ? nil : parts.reduce(0, +)
        }
        return SportSession(id: w.uuid, start: w.startDate, end: w.endDate, sport: key(w.workoutActivityType), name: n.0, symbol: n.1,
                            minutes: w.duration / 60, meters: meters,
                            kcal: w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()),
                            avgHR: hr?.averageQuantity()?.doubleValue(for: bpm), maxHR: hr?.maximumQuantity()?.doubleValue(for: bpm),
                            up: climb(HKMetadataKeyElevationAscended), down: climb(HKMetadataKeyElevationDescended),
                            day: GlowrepShared.day(w.startDate))
    }

    nonisolated private static func key(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .running: return "joggen"
        case .cycling: return "rad"
        case .walking: return "spazieren"
        case .hiking: return "wandern"
        case .swimming: return "schwimmen"
        case .rowing: return "rudern"
        case .downhillSkiing, .snowboarding, .crossCountrySkiing: return "ski"
        case .soccer: return "fussball"
        case .paddleSports: return "andere"
        case .tennis: return "tennis"
        case .basketball: return "basketball"
        case .volleyball: return "volleyball"
        case .handball: return "handball"
        case .hockey: return "hockey"
        case .badminton: return "badminton"
        case .tableTennis: return "tischtennis"
        case .climbing: return "klettern"
        case .yoga: return "yoga"
        case .martialArts, .kickboxing, .boxing: return "kampfsport"
        case .socialDance, .cardioDance: return "tanzen"
        case .highIntensityIntervalTraining: return "hiit"
        default: return "andere"
        }
    }
}
