import Foundation

// MARK: - Bewertungsfrage im App Store
// Fragt Apples eigenes Bewertungsfenster an, wenn die Seite nach dem Training wieder zu ist. Regeln in ReviewRule,
// die Trainingsdaten kommen aus woAsk() in index.html. Apple zeigt das Fenster höchstens dreimal im Jahr und nie in TestFlight.

enum ReviewRule {
    static let trainings = 3
    static let pause: TimeInterval = 120 * 86_400

    /// `calm`: kein Schmerz über 2 und keine geplante Übung ausgelassen
    static func may(trainings n: Int, calm: Bool, last: Date?, now: Date) -> Bool {
        guard calm, n >= trainings else { return false }
        guard let last else { return true }
        return now.timeIntervalSince(last) >= pause
    }
}

#if canImport(UIKit)
import StoreKit
import UIKit

@MainActor enum ReviewAsk {
    private static let key = "glowrep.review.last"

    static func afterSummary(_ node: UINode) {
        guard node.bool("fresh"), let n = node.num("askN") else { return }
        let calm: Bool = node.bool("askCalm")
        Task { @MainActor in
            // Erst wieder auf der Seite ankommen lassen
            try? await Task.sleep(for: .seconds(1.5))
            let last = UserDefaults.standard.object(forKey: key) as? Date
            guard ReviewRule.may(trainings: Int(n), calm: calm, last: last, now: Date()) else { return }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) else { return }
            // Nie über ein offenes Blatt oder ein Training legen
            let root: UIViewController? = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
            guard let root, root.presentedViewController == nil else { return }
            UserDefaults.standard.set(Date(), forKey: key)
            if #available(iOS 18.0, *) { AppStore.requestReview(in: scene) } else { SKStoreReviewController.requestReview(in: scene) }
        }
    }
}
#endif
