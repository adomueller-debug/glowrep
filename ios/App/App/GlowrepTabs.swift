import UIKit
import WebKit
import Capacitor

// Native Tab-Leiste für die iPhone-App.
// Ab iOS 26 zeichnet iOS sie automatisch im Liquid-Glass-Stil (schwebend, Glas-Effekt).
// Die Web-App bleibt EINE WebView: beim Tab-Wechsel zieht sie in den gewählten Tab um,
// und die Web-App schaltet ihre eigene Leiste aus (siehe nativeTabs() in app.js).

final class GlowrepTabBarController: UITabBarController, UITabBarControllerDelegate {
    struct Tab { let id: String; let title: String; let symbol: String }

    // Reihenfolge und Namen wie in der Web-App. Symbole: SF Symbols (App "SF Symbols" von Apple).
    static let tabs = [
        Tab(id: "today", title: "Training", symbol: "dumbbell.fill"),
        Tab(id: "progress", title: "Fortschritt", symbol: "chart.line.uptrend.xyaxis"),
        Tab(id: "setup", title: "Ziele", symbol: "target")
    ]

    let bridgeVC = GlowrepBridgeViewController()
    private var containers: [TabContainer] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        view.backgroundColor = .glowrepBackground
        tabBar.tintColor = .systemBlue // Akzentfarbe der Web-App (#007AFF / dunkel #0A84FF)

        containers = Self.tabs.enumerated().map { index, tab in
            let container = TabContainer()
            container.tabBarItem = UITabBarItem(title: tab.title, image: UIImage(systemName: tab.symbol), tag: index)
            return container
        }
        viewControllers = containers
        bridgeVC.tabsController = self
        containers[0].embed(bridgeVC)
        setBarVisible(false, animated: false) // erst zeigen, wenn die Web-App bereit ist (nicht auf dem Login)
    }

    // Tipp auf einen Tab in der nativen Leiste
    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        guard let container = viewController as? TabContainer,
              let index = containers.firstIndex(of: container) else { return true }
        container.embed(bridgeVC)
        bridgeVC.selectTabInWeb(Self.tabs[index].id)
        return true
    }

    // Die Web-App hat selbst den Tab gewechselt (z. B. über einen Button)
    func webDidSelectTab(_ id: String) {
        guard let index = Self.tabs.firstIndex(where: { $0.id == id }), index != selectedIndex else { return }
        containers[index].embed(bridgeVC)
        selectedIndex = index
    }

    // Leiste ausblenden, solange Login, Übungs-Ansicht oder Einführung offen sind
    func setBarVisible(_ visible: Bool, animated: Bool = true) {
        if #available(iOS 18.0, *) {
            setTabBarHidden(!visible, animated: animated)
        } else {
            tabBar.isHidden = !visible
        }
    }

    override var childForStatusBarStyle: UIViewController? { bridgeVC }
    override var childForStatusBarHidden: UIViewController? { bridgeVC }
}

// Leerer Platzhalter je Tab, in den die WebView beim Wechsel umzieht.
final class TabContainer: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .glowrepBackground
    }

    func embed(_ child: UIViewController) {
        if child.parent === self { return }
        if child.parent != nil {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        addChild(child)
        child.view.frame = view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(child.view)
        child.didMove(toParent: self)
        updateChildInsets()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateChildInsets()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateChildInsets()
    }

    // Die Web-App soll nur den echten Bildschirmrand kennen, nicht die Höhe der Tab-Leiste.
    // So läuft der Inhalt hinter dem Glas weiter, wie bei Apples eigenen Apps.
    private func updateChildInsets() {
        guard let child = children.first, let window = view.window else { return }
        let extra = max(0, view.safeAreaInsets.bottom - window.safeAreaInsets.bottom)
        let insets = UIEdgeInsets(top: 0, left: 0, bottom: -extra, right: 0)
        if child.additionalSafeAreaInsets != insets { child.additionalSafeAreaInsets = insets }
    }

    override var childForStatusBarStyle: UIViewController? { children.first }
    override var childForStatusBarHidden: UIViewController? { children.first }
}

// Capacitor-WebView mit einem kleinen Nachrichtenkanal zur Web-App ("glowrepNative").
final class GlowrepBridgeViewController: CAPBridgeViewController, WKScriptMessageHandler {
    weak var tabsController: GlowrepTabBarController?
    private let haptics = UIImpactFeedbackGenerator(style: .light)

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        webView?.isOpaque = false
        webView?.backgroundColor = .glowrepBackground
        webView?.scrollView.backgroundColor = .glowrepBackground
        webView?.configuration.userContentController.add(WeakMessageHandler(self), name: "glowrepNative")
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "tab":
            if let tab = body["tab"] as? String { tabsController?.webDidSelectTab(tab) }
        case "bar":
            tabsController?.setBarVisible((body["visible"] as? Bool) ?? true)
        case "haptic":
            haptics.impactOccurred()
        default:
            break
        }
    }

    func selectTabInWeb(_ id: String) {
        webView?.evaluateJavaScript("window.glowrepNative && glowrepNative.selectTab('\(id)')")
    }
}

// Verhindert, dass WebView und Controller sich gegenseitig festhalten.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

extension UIColor {
    // Hintergrund der Web-App (hell #F2F2F7), im Dunkelmodus Systemschwarz
    static let glowrepBackground = UIColor { $0.userInterfaceStyle == .dark
        ? .black
        : UIColor(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF7 / 255, alpha: 1) }
}
