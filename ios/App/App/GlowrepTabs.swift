import UIKit
import WebKit
import UserNotifications
import WidgetKit
import Capacitor

// Native Tab-Leiste für die iPhone-App.
// Ab iOS 26 zeichnet iOS sie automatisch im Liquid-Glass-Stil (schwebend, Glas-Effekt).
// Die Web-App bleibt EINE WebView: beim Tab-Wechsel zieht sie in den gewählten Tab um,
// und die Web-App schaltet ihre eigene Leiste aus (siehe nativeTabs() in app.js).

final class GlowrepTabBarController: UITabBarController, UITabBarControllerDelegate {
    struct Tab { let id: String; let title: String; let symbol: String }

    // Reihenfolge und Namen wie in der Web-App. Symbole: SF Symbols (App "SF Symbols" von Apple).
    static let tabs = [
        Tab(id: "today", title: "Fitness", symbol: "dumbbell.fill"),
        Tab(id: "progress", title: "Trends", symbol: "chart.bar.fill"),
        Tab(id: "setup", title: "Plan", symbol: "list.bullet.clipboard")
    ]
    // Neue SwiftUI-App: vorne „Home“ mit Schlaf, Erholung und Belastung (nur nativ, GlowrepHome.swift)
    static let nativeTabs = [Tab(id: "home", title: "Home", symbol: "house.fill")] + tabs

    let bridgeVC = GlowrepBridgeViewController()
    let buttonBar = GlassButtonBar() // native Buttons unten in der Übungs-Ansicht (GlowrepButtons.swift)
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

        view.addSubview(buttonBar)
        buttonBar.onTap = { [weak self] index in self?.bridgeVC.tapWebButton(index) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Gleiche Stelle wie die Buttons der Web-App: 10 pt über dem unteren Bildschirmrand, max. 560 pt breit
        let bottomInset = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
        let side = max(16, view.window?.safeAreaInsets.left ?? 0)
        let width = min(view.bounds.width - 2 * side, 560)
        buttonBar.frame = CGRect(x: (view.bounds.width - width) / 2, y: view.bounds.height - bottomInset - 10 - 52,
                                 width: width, height: 52)
        view.bringSubviewToFront(buttonBar)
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
final class GlowrepBridgeViewController: CAPBridgeViewController, WKScriptMessageHandler, WKScriptMessageHandlerWithReply {
    weak var tabsController: GlowrepTabBarController?
    weak var engine: GlowrepEngine?   // neue SwiftUI-Ansicht (GlowrepNative.swift)
    var swiftUIMode = false
    private let haptics = UIImpactFeedbackGenerator(style: .light)

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        // "Satz erledigt" im Sperrbildschirm (TickSetIntent in GlowrepRestAttributes.swift)
        GlowrepLockTick.handler = { [weak self] in
            guard let self else { return }
            self.lockTicks.append(UUID().uuidString)
            self.flushLockTicks()
        }
        GlowrepLockTick.nextHandler = { [weak self] in
            GlowrepRest.shared.nextSet()
            self?.webView?.evaluateJavaScript("window.glowrepNextSet && glowrepNextSet()")
        }
        // "+15 s" im Sperrbildschirm: derselbe Knopf wie in der App, die Web-App meldet die neue Endzeit zurück
        GlowrepLockTick.plusHandler = { [weak self] in
            self?.webView?.evaluateJavaScript("(function(){var b=document.getElementById('tPlus');if(b){b.click();return true}return false})()")
        }
        NotificationCenter.default.addObserver(self, selector: #selector(flushLockTicksOnReturn), name: UIApplication.willEnterForegroundNotification, object: nil)
        // Probleme mit der Live Activity als Hinweis in der App zeigen
        GlowrepRest.shared.report = { [weak self] text in
            guard let data = safeJSONData([text]),
                  let arr = String(data: data, encoding: .utf8) else { return }
            self?.webView?.evaluateJavaScript("window.toast && toast(\(arr)[0])")
        }
        webView?.isOpaque = false
        webView?.backgroundColor = .glowrepBackground
        webView?.scrollView.backgroundColor = .glowrepBackground
        webView?.configuration.userContentController.add(WeakMessageHandler(self), name: "glowrepNative")
        // Anfragen mit Antwort (Menüs, Apple Health): in JS ein Promise
        webView?.configuration.userContentController.addScriptMessageHandler(WeakReplyHandler(self), contentWorld: .page, name: "glowrepAsk")
        if swiftUIMode { // sagt der Web-App, dass SwiftUI zeichnet
            webView?.configuration.userContentController.addUserScript(
                WKUserScript(source: "window.GLOWREP_SWIFTUI = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        // Apple Watch: neue Sätze von der Uhr gleich an die Web-App geben (watch-link.js holt sie ab)
        GlowrepWatchLink.shared.onMessage = { [weak self] in
            self?.webView?.evaluateJavaScript("window.glowrepNative && glowrepNative.watchPoll && glowrepNative.watchPoll()")
        }
    }

    // Jede Anfrage aus dem Sperrbildschirm hat eine ID, damit kein Satz doppelt zählt.
    // Schläft die Web-App gerade (App im Hintergrund), holt die App das beim Zurückkehren nach.
    private var lockTicks: [String] = []

    private func flushLockTicks() {
        for id in lockTicks {
            webView?.evaluateJavaScript("window.glowrepLockTick ? glowrepLockTick('\(id)') : false") { [weak self] result, _ in
                guard (result as? Bool) == true else { return }
                self?.lockTicks.removeAll { $0 == id }
            }
        }
    }

    @objc private func flushLockTicksOnReturn() {
        flushLockTicks()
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
        case "rest": // Pausen-Timer -> Live Activity (GlowrepRest.swift)
            GlowrepRest.shared.handle(body)
        case "live": // laufendes Training -> Live Activity (GlowrepRest.swift)
            GlowrepRest.shared.handleLive(body)
        case "wipe": // Konto gelöscht oder abgemeldet: Gerätedaten von celado entfernen
            GlowrepRest.shared.stop()
            GlowrepRest.shared.handleLive(["start": 0])
            GlowrepShared.wipeLocal()
            GlowrepCalendarCheck.shared.on = false
            CalendarWriter.shared.turnOff()
            GlowrepStore.wipeAccounts()
            try? FileManager.default.removeItem(at: GlowrepWatchLink.motionFolder)
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            WidgetCenter.shared.reloadAllTimelines()
        case "buttons":
            let items = (body["items"] as? [Any] ?? []).compactMap(WebButton.init)
            tabsController?.buttonBar.update(items)
        default:
            engine?.receive(body) // ui, img, toast, cele (neue SwiftUI-Ansicht)
        }
    }

    func tapWebButton(_ index: Int) {
        webView?.evaluateJavaScript("window.glowrepNative && glowrepNative.tapButton(\(index))")
    }

    // MARK: Anfragen mit Antwort

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else {
            replyHandler(nil, "ungültig"); return
        }
        Task { @MainActor in
            do {
                switch type {
                case "menu": replyHandler(await self.showMenu(body), nil)
                case "health": replyHandler(try await self.health(body), nil)
                case "extra": replyHandler(try await GlowrepExtras.handle(body), nil) // GlowrepExtras.swift
                default: replyHandler(nil, "unbekannt")
                }
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        }
    }

    // Natives iOS-Menü (Aktionsblatt, ab iOS 26 im Liquid-Glass-Stil). Antwort: Index der Wahl, -1 = Abbrechen
    @MainActor private func showMenu(_ body: [String: Any]) async -> Int {
        let items = body["items"] as? [[String: Any]] ?? []
        let sheet = UIAlertController(title: body["title"] as? String, message: body["message"] as? String, preferredStyle: .actionSheet)
        return await withCheckedContinuation { cont in
            var done = false
            let finish = { (i: Int) in if !done { done = true; cont.resume(returning: i) } }
            for (index, item) in items.enumerated() {
                let style: UIAlertAction.Style = (item["role"] as? String) == "destructive" ? .destructive : .default
                sheet.addAction(UIAlertAction(title: item["label"] as? String ?? "", style: style) { _ in finish(index) })
            }
            sheet.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in finish(-1) })
            if let pop = sheet.popoverPresentationController { // iPad
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
            }
            haptics.impactOccurred()
            var presenter: UIViewController = tabsController ?? view.window?.rootViewController ?? self
            while let top = presenter.presentedViewController, !top.isBeingDismissed { presenter = top }
            presenter.present(sheet, animated: true)
        }
    }

    private func health(_ body: [String: Any]) async throws -> Any {
        let hk = GlowrepHealth.shared
        switch body["action"] as? String ?? "" {
        case "status": return hk.status()
        case "request":
            let r = try await hk.requestAccess()
            Task { @MainActor in await GlowrepCoach.shared.loadIfNeeded() }   // Schlaf und Puls sind jetzt mit beantwortet
            return r
        case "saveWorkout":
            guard let id = body["id"] as? String, let s = body["start"] as? Double, let e = body["end"] as? Double else { return false }
            return try await hk.saveWorkout(id: id, start: Date(timeIntervalSince1970: s / 1000), end: Date(timeIntervalSince1970: e / 1000))
        case "saveWeight":
            guard let d = body["date"] as? String, let kg = body["kg"] as? Double else { return false }
            return try await hk.saveWeight(day: d, kilograms: kg)
        case "readWeights":
            return try await hk.readWeights(days: body["days"] as? Int ?? 60)
        default: return false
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

private final class WeakReplyHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var target: WKScriptMessageHandlerWithReply?
    init(_ target: WKScriptMessageHandlerWithReply) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let target = target else { replyHandler(nil, "weg"); return }
        target.userContentController(userContentController, didReceive: message, replyHandler: replyHandler)
    }
}

extension UIColor {
    // Hintergrund der Web-App (hell #F2F2F7), im Dunkelmodus Systemschwarz
    static let glowrepBackground = UIColor { $0.userInterfaceStyle == .dark
        ? .black
        : UIColor(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF7 / 255, alpha: 1) }
}
