import Foundation
import HealthKit
import Observation

// Krafttraining auf der Uhr: Live-Puls, Kalorien und Dauer.
// Solange es läuft, bleibt celado auf der Uhr vorne (auch bei gesenktem Arm),
// und am Ende landet das Workout mit Puls und Kalorien in Apple Health.
// Das iPhone legt dann kein zweites Workout an (GlowrepHealth.saveWorkout prüft das).

@MainActor
@Observable
final class WatchWorkout: NSObject {
    let store = HKHealthStore()

    /// WatchModel hört hier mit (Sensoren an/aus, Pulswarnung), statt über Combine
    @ObservationIgnored var onRunning: (@MainActor (Bool) -> Void)?
    @ObservationIgnored var onHeartRate: (@MainActor (Double) -> Void)?

    private(set) var running = false
    private(set) var paused = false
    private(set) var heartRate: Double = 0
    private(set) var averageHeartRate: Double = 0
    private(set) var energy: Double = 0 // kcal
    private(set) var startDate: Date?
    private(set) var summary: WorkoutSummary?
    private(set) var problem: String?

    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?

    struct WorkoutSummary: Equatable {
        let duration: TimeInterval
        let energy: Double
        let averageHeartRate: Double
        let sets: Int
    }

    private var shareTypes: Set<HKSampleType> {
        [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate)]
    }
    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate)]
    }

    /// Startet gerade (wartet z. B. auf die Apple-Health-Freigabe)
    private(set) var starting = false
    @ObservationIgnored private var asking = false

    /// Apple-Health-Freigabe nur abfragen, wenn sie noch fehlt. Schon beim Öffnen der App (WatchAppDelegate),
    /// damit „Training starten“ nicht still auf die Abfrage wartet.
    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable(), !asking else { return }
        asking = true
        defer { asking = false }
        if let status = try? await store.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes), status == .unnecessary { return }
        do { try await store.requestAuthorization(toShare: shareTypes, read: readTypes) } catch {
            problem = "Apple Health ist nicht freigegeben."
        }
    }

    func start(configuration: HKWorkoutConfiguration? = nil) async {
        guard !running, !starting, HKHealthStore.isHealthDataAvailable() else { return }
        starting = true
        defer { starting = false }
        problem = nil
        await requestAuthorization()
        if store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingDenied {
            problem = "Apple Health erlaubt celado keine Workouts. iPhone: Einstellungen > Apps > Health > Datenzugriff > celado."
            return
        }
        let config = configuration ?? {
            let c = HKWorkoutConfiguration()
            c.activityType = .traditionalStrengthTraining
            c.locationType = .indoor
            return c
        }()
        do {
            let s = try HKWorkoutSession(healthStore: store, configuration: config)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: config)
            s.delegate = self
            b.delegate = self
            session = s
            builder = b
            let now = Date()
            s.startActivity(with: now)
            try await b.beginCollection(at: now)
            startDate = now
            setRunning(true)
            paused = false
            summary = nil
            problem = nil
            heartRate = 0
            averageHeartRate = 0
            energy = 0
        } catch {
            problem = "Workout konnte nicht starten: \(error.localizedDescription)"
            print("celado Watch Workout:", error)
            // Halb gestartete Session sauber beenden, sonst läuft sie im Hintergrund weiter
            // und der nächste Start legt eine zweite an
            session?.end()
            builder?.discardWorkout()
            reset()
        }
    }

    /// Nach einem Absturz oder Beenden der App mitten im Training: laufende Session wieder übernehmen
    /// (WKApplicationDelegate.handleActiveWorkoutRecovery), damit Sensoren, Puls und Speichern weiterlaufen.
    func recover() async {
        guard session == nil, !starting else { return }
        let store = self.store
        let recovered: HKWorkoutSession? = await withCheckedContinuation { cont in
            store.recoverActiveWorkoutSession { s, error in
                if let error { print("celado Watch Workout wiederherstellen:", error) }
                cont.resume(returning: s)
            }
        }
        guard let s = recovered, session == nil else { return }
        let b = s.associatedWorkoutBuilder()
        b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: s.workoutConfiguration)
        s.delegate = self
        b.delegate = self
        session = s
        builder = b
        startDate = b.startDate ?? s.startDate ?? Date()
        paused = s.state == .paused
        summary = nil
        setRunning(true)
    }

    func togglePause() {
        guard let s = session else { return }
        if paused { s.resume() } else { s.pause() }
    }

    @ObservationIgnored private var finishing = false

    func finish(sets: Int = 0) async {
        guard let s = session, let b = builder else { return }
        finishing = true
        defer { finishing = false }
        let start = startDate ?? Date()
        s.end()
        do {
            try await b.endCollection(at: Date())
            try await b.addMetadata([HKMetadataKeyIndoorWorkout: true])
            _ = try await b.finishWorkout()
        } catch {
            print("celado Watch Workout beenden:", error)
        }
        summary = WorkoutSummary(duration: Date().timeIntervalSince(start), energy: energy, averageHeartRate: averageHeartRate, sets: sets)
        setRunning(false)
        paused = false
        session = nil
        builder = nil
        startDate = nil
    }

    // Verwerfen: nichts in Apple Health speichern, keine Zusammenfassung
    func discard() {
        session?.end()
        builder?.discardWorkout()
        setRunning(false)
        paused = false
        session = nil
        builder = nil
        startDate = nil
    }

    func clearSummary() { summary = nil }

    private func setRunning(_ r: Bool) {
        guard r != running else { return }
        running = r
        onRunning?(r)
    }

    fileprivate func update(_ stats: HKStatistics) {
        switch stats.quantityType {
        case HKQuantityType(.heartRate):
            let unit = HKUnit.count().unitDivided(by: .minute())
            let hr = stats.mostRecentQuantity()?.doubleValue(for: unit) ?? heartRate
            if hr != heartRate { heartRate = hr; onHeartRate?(hr) }
            averageHeartRate = stats.averageQuantity()?.doubleValue(for: unit) ?? averageHeartRate
        case HKQuantityType(.activeEnergyBurned):
            energy = stats.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? energy
        default:
            break
        }
    }

    fileprivate func stateChanged(_ state: HKWorkoutSessionState) {
        paused = state == .paused
        // Vom System beendet (z. B. anderes Workout gestartet): nicht weiter „läuft“ anzeigen
        // Das bisher Aufgezeichnete trotzdem in Apple Health sichern (vorher verworfen)
        if state == .ended, running, let b = builder, !finishing {
            reset()
            Task {
                do {
                    try await b.endCollection(at: Date())
                    _ = try await b.finishWorkout()
                } catch {
                    print("celado Watch Workout vom System beendet:", error)
                    b.discardWorkout()
                }
            }
        }
    }

    /// Workout konnte nicht laufen: Grund auf der Uhr zeigen statt still ohne Puls weiterzumachen
    fileprivate func failed(_ text: String) {
        problem = "Workout-Fehler: \(text)"
        if session?.state != .running && session?.state != .paused {
            builder?.discardWorkout()
            reset()
        }
    }

    private func reset() {
        setRunning(false)
        paused = false
        session = nil
        builder = nil
        startDate = nil
    }
}

extension WatchWorkout: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.stateChanged(toState) }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        print("celado Watch Workout Fehler:", error)
        let text = error.localizedDescription
        Task { @MainActor in self.failed(text) }
    }
}

extension WatchWorkout: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        for type in collectedTypes {
            guard let q = type as? HKQuantityType, let stats = workoutBuilder.statistics(for: q) else { continue }
            Task { @MainActor in self.update(stats) }
        }
    }
}
