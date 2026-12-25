import UIKit
import Capacitor

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        // Neue Ansicht ganz in SwiftUI (GlowrepNative.swift) oder die bisherige (GlowrepTabs.swift).
        // Umschalten: in der App unter Plan, oder Einstellungen → celado.
        window?.rootViewController = GlowrepMode.makeRoot()
        window?.overrideUserInterfaceStyle = GlowLook.style   // Einstellungen: hell, dunkel oder wie das iPhone
        window?.makeKeyAndVisible()

        PlanInbox.shared.take(connectionOptions.urlContexts)
        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    // Zurück aus den iOS-Einstellungen: gewählte Ansicht übernehmen
    func sceneWillEnterForeground(_ scene: UIScene) {
        if let window = window, !GlowrepMode.isCurrent(window.rootViewController) {
            window.rootViewController = GlowrepMode.makeRoot()
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        PlanInbox.shared.take(URLContexts)
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}
