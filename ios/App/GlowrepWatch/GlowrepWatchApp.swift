import HealthKit
import SwiftUI
import WatchKit

// celado auf der Apple Watch (Phase 1):
// Plan von heute vom iPhone, Satz auf der Uhr abhaken (Gewicht/Wiederholungen mit der Krone),
// Pause mit Vibration am Ende, Live-Puls und Kalorien über ein Krafttraining-Workout.

@main
struct GlowrepWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
    @State private var model = WatchModel.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(model)
                .environment(model.workout)
                .tint(.glowAccent)
        }
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        Task { @MainActor in
            WatchModel.shared.activate()
            // Nur im Simulator-Test (Startargument -celadoSelfTest)
            if WatchSelfTest.enabled { await WatchSelfTest.run() }
        }
    }

    func applicationDidBecomeActive() {
        Task { @MainActor in
            WatchModel.shared.dropOldPlan()
            WatchModel.shared.refreshValues()
            // Freigabe für Puls und Workout gleich beim Öffnen (einmalig), nicht erst bei „Training starten“
            if !WatchSelfTest.enabled, !WatchModel.shared.workout.running { await WatchModel.shared.workout.requestAuthorization() }
        }
    }

    // App mitten im Training abgestürzt oder vom System beendet: laufendes Workout übernehmen
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in await WatchModel.shared.workout.recover() }
    }

    // "Training starten" auf dem iPhone öffnet die Watch-App mit einem Krafttraining
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in await WatchModel.shared.workout.start(configuration: workoutConfiguration) }
    }
}

// Farben der celado-App (iOS-Systemfarben, dunkel). Gehen als Color.glowAccent und als .foregroundStyle(.glowAccent)
extension ShapeStyle where Self == Color {
    static var glowAccent: Color { Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255) } // #0A84FF
    static var glowGreen: Color { Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255) }   // #30D158
    static var glowHeart: Color { Color(red: 255 / 255, green: 45 / 255, blue: 85 / 255) }   // #FF2D55
    static var glowOrange: Color { Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255) } // #FF9F0A
}
