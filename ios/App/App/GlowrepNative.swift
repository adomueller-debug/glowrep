import Accessibility
import UIKit
import UIKit.UIGestureRecognizerSubclass
import SwiftUI
import WebKit
import Combine

// Neue iPhone-App: alles, was man sieht, zeichnet SwiftUI (Tab-Leiste, große Titel, Listen, Sheets, Glas-Buttons).
// Die Web-App läuft unsichtbar dahinter weiter: sie rechnet, speichert und synchronisiert wie bisher und
// meldet über "glowrepNative" den aktuellen Bildschirm als einfache Bausteine (nativeUIStart() in app.js).
// Tippt man nativ, löst die Web-App dieselbe Aktion aus. So bleiben Web-App und iPhone-App immer gleich.

// MARK: - Welche Ansicht?

@MainActor
enum GlowrepMode {
    // Gleicher Schlüssel wie in den iOS-Einstellungen (Settings.bundle): Einstellungen → celado
    static let key = "glowrep.nativeUI"

    // Die bisherige Ansicht ist nicht mehr wählbar (Jonas 2026-12-04): immer die neue SwiftUI-Ansicht
    static var native: Bool { true }

    static func makeRoot() -> UIViewController {
        native ? NativeRootController() : GlowrepTabBarController()
    }

    static func isCurrent(_ root: UIViewController?) -> Bool {
        native ? root is NativeRootController : root is GlowrepTabBarController
    }

    // Ansicht sofort wechseln (lädt die Web-App neu, Daten bleiben)
    static func switchTo(native: Bool) {
        UserDefaults.standard.set(native, forKey: key)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first else { return }
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
            window.rootViewController = makeRoot()
        }
    }
}

// MARK: - Ein Baustein aus der Web-App (einfaches JSON)

struct UINode {
    let raw: [String: Any]
    init(_ raw: [String: Any]) { self.raw = raw }

    var t: String { raw["t"] as? String ?? "" }
    func str(_ key: String) -> String? {
        if let s = raw[key] as? String, !s.isEmpty { return s }
        return nil
    }
    func bool(_ key: String) -> Bool { (raw[key] as? Bool) ?? false }
    func has(_ key: String) -> Bool { raw[key] != nil && !(raw[key] is NSNull) }
    func num(_ key: String) -> Double? { (raw[key] as? NSNumber)?.doubleValue }
    func node(_ key: String) -> UINode? { (raw[key] as? [String: Any]).map(UINode.init) }
    func list(_ key: String) -> [UINode] { (raw[key] as? [[String: Any]] ?? []).map(UINode.init) }
    func strings(_ key: String) -> [String] {
        if let a = raw[key] as? [Any] { return a.compactMap { $0 as? String }.filter { !$0.isEmpty } }
        if let s = str(key) { return [s] }
        return []
    }
    // Neuer Baustein mit geänderten Feldern (für die Aufbereitung in GlowrepNativeViews.swift)
    func with(_ extra: [String: Any]) -> UINode { UINode(raw.merging(extra) { _, new in new }) }
}

/// Knoten mit einer ID aus dem Inhalt (mv, act, id) statt der Position: Nach Löschen/Einfügen/Umsortieren
/// bleibt der Zustand einer Zeile (Eingabetext, Auswahl) bei ihrem Inhalt und rutscht nicht auf die Nachbarzeile.
struct KeyedNode: Identifiable {
    let id: String
    let node: UINode
}

extension Array where Element == UINode {
    func keyed() -> [KeyedNode] {
        var seen: [String: Int] = [:]
        return map { n in
            let base = n.str("mv") ?? n.str("act") ?? n.str("id")
                ?? (n.t + "|" + (n.str("title") ?? n.str("text") ?? n.str("label") ?? ""))
            let c = seen[base, default: 0]
            seen[base] = c + 1
            return KeyedNode(id: c == 0 ? base : "\(base)#\(c)", node: n)
        }
    }
}

// MARK: - Verbindung zur Web-App

@MainActor
final class GlowrepEngine: ObservableObject {
    struct Toast: Equatable { let id = UUID(); let text: String; let action: String? }
    struct Cele: Equatable { let id = UUID(); let title: String; let value: String; let text: String }

    @Published var ready = false
    // Stopp in der Mini-Leiste: die Rückfrage zeigt die Wurzel-Ansicht (aus der Tab-Leiste heraus öffnet kein Dialog; KI-Tester tim)
    @Published var askEnd: (action: String, sets: Bool)? = nil
    @Published var dataRev = 0              // Web-App meldet geänderte Daten (Sync fertig, Plan eingerichtet): Home lädt neu
    @Published var gated = false
    @Published var gate: UINode?
    @Published var app: UINode?
    @Published var sheet: UINode?
    @Published var timer: UINode?
    @Published var live: UINode?           // laufendes Training (Mini-Leiste über der Tab-Leiste)
    @Published var liveOpen = false        // Trainings-Dialog offen (GlowrepWorkout.swift, Jonas 2026-12-08)
    @Published var party = false            // Jubel nach dem Training läuft gerade, der Fächer wartet (GlowrepMoments.swift)
    @Published var tab = "today"            // Tab, den die Web-App gerade zeigt
    @Published var shown = "home"           // Tab, den man im iPhone sieht (Home gibt es nur nativ, GlowrepHome.swift)
    @Published var settingsOpen = false     // Einstellungen (Initialen-Button oben rechts)
    private let launched = Date()
    @Published var showWeb = false          // Einführung, Vollbild-3D: die Web-Ansicht zeigen
    @Published var healthAsk = false        // Frage „Mit Apple Health verbinden?“ (nativ, HealthPrompt)
    @Published var tourShort: Bool? = nil   // App-Einführung offen (nativ, GlowrepTour); true = kurze Fassung nach dem Einrichten
    @Published var quickOpen = false        // Schneller Start: Einrichtung nach dem ersten Öffnen (GlowrepQuickStart.swift)
    @Published var firstStart = false       // Frage vor dem allerersten Training: Erfahrung und Gewicht
    @Published var searching = false        // Suchfeld in einem Blatt hat den Cursor: Kopf und Filter machen Platz für Treffer
    @Published var toast: Toast?
    @Published var cele: Cele?
    @Published var images: [String: UIImage] = [:]
    @Published private(set) var dark = false            // Farben der Übungsbilder. Wer Bilder hält, lädt sie bei einer Änderung neu

    weak var bridge: GlowrepBridgeViewController?
    private var cached: [String: UINode] = [:]
    private var sheetDismissed = false

    // Welcher Tab steckt in `app`? selectTab() setzt `tab` sofort, `app` kommt erst mit der nächsten ui-Nachricht.
    // Vorher lieferte screen(for:) dazwischen den Inhalt des ALTEN Tabs: beim Wechsel Trends -> Fitness/Plan blitzte
    // kurz die Trends-Seite unter dem neuen Titel auf (Jonas 2026-12-15, Video). Jetzt bis dahin der Zwischenspeicher.
    private(set) var appTab = ""
    func screen(for tabID: String) -> UINode? { tabID == appTab ? app : cached[tabID] }

    // Nachrichten aus der Web-App
    func receive(_ body: [String: Any]) {
        guard let type = body["type"] as? String else { return }
        switch type {
        case "data":
            dataRev += 1
        case "ui":
            let n = UINode(body)
            if let t = n.str("tab") {
                // wechselt die Web-App selbst den Tab, folgt die Anzeige (außer auf Home und in den Einstellungen)
                if t != tab, ready, !settingsOpen, shown != "home" { shown = t }
                tab = t
            }
            gated = n.bool("gated")
            gate = n.node("gate")
            app = n.node("app")
            appTab = tab
            if let a = app { cached[tab] = a }
            let s = n.node("sheet")
            if s == nil { sheetDismissed = false }
            sheet = sheetDismissed ? nil : s
            timer = n.node("timer")
            live = n.node("live")
            if live == nil, liveOpen { liveOpen = false }
            showWeb = n.bool("overlay") || (s?.bool("web") ?? false)
            healthAsk = n.bool("hk")
            if !ready { ready = true }
        case "tab":
            if let t = body["tab"] as? String {
                if t != tab { tab = t }
                if !settingsOpen, Date().timeIntervalSince(launched) > 4 { shown = t }
            }
        case "overview":
            // Training gestartet oder Live-Leiste angetippt: Fitness-Tab und darüber der Trainings-Dialog
            if !settingsOpen {
                show("today")
                liveOpen = true
                // Gerade gestartet: 3, 2, 1 über allem. Die Live-Leiste schickt kein `count`
                if body["count"] as? Bool == true { _ = GlowMoment.show(CountIn()) }
            }
        case "party":
            party = GlowMoment.show(PartyPage { [weak self] in self?.party = false })
        case "img":
            if let key = body["key"] as? String, let src = body["src"] as? String, let image = Self.image(fromDataURL: src) {
                images[key] = image
            }
        case "quick":
            quickOpen = true
        case "firstStart":
            firstStart = true
        case "tour":
            tourShort = body["short"] as? Bool ?? false
        case "toast":
            say(body["text"] as? String ?? "", action: body["act"] as? String)
        case "cele":
            let c = Cele(title: body["k"] as? String ?? "", value: "\(body["v"] ?? "")", text: body["t"] as? String ?? "")
            withAnimation(GlowMotion.party) { cele = c }
            Self.announce([c.title, c.value, c.text].filter { !$0.isEmpty }.joined(separator: ". "))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UIAccessibility.isVoiceOverRunning ? 8_000_000_000 : 2_800_000_000)
                if self?.cele == c { self?.dropCele() }
            }
        case "uiError":
            print("celado native UI:", body["msg"] ?? "")
        default:
            break
        }
    }

    // Aktionen an die Web-App
    private func run(_ js: String) { bridge?.webView?.evaluateJavaScript(js, completionHandler: nil) }
    func tap(_ act: String?) {
        guard let act = act else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        run("window.glowrepNative && glowrepNative.ui && glowrepNative.ui.tap(\(jsArg(act)))")
    }
    func set(_ act: String?, _ value: Any) {
        guard let act = act else { return }
        run("window.glowrepNative && glowrepNative.ui && glowrepNative.ui.set(\(jsArg(act)), \(jsArg(value)))")
    }
    func blur(_ act: String?) {
        guard let act = act else { return }
        run("window.glowrepNative && glowrepNative.ui && glowrepNative.ui.blur(\(jsArg(act)))")
    }
    func selectTab(_ id: String) {
        if id != tab { tab = id }
        run("window.glowrepNative && glowrepNative.selectTab(\(jsArg(id)))")
    }
    // Tab im iPhone zeigen. Home ist rein nativ, die Web-App bleibt dann auf „today“ (Fitness).
    func show(_ id: String) {
        if id != shown { shown = id }
        if id != "home" { selectTab(id) }
    }
    // Einstellungen: Die Web-App wechselt unsichtbar auf „Plan“, dort liegen Kalender, Pausen-Ton, Daten.
    func openSettings() {
        settingsOpen = true
        if tab != "setup" { selectTab("setup") }
    }
    func closeSettings() {
        settingsOpen = false
        if tab == "setup", let back = app?.node("back") { tap(back.str("act")) }
        let target = shown == "home" ? "today" : shown
        if target != tab { selectTab(target) }
    }
    func js(_ code: String) { run(code) }
    // App-Einführung geschlossen: Web-App merkt sich, dass sie gesehen wurde
    func tourDone() {
        tourShort = nil
        run("window.glowrepNative&&glowrepNative.tourDone&&glowrepNative.tourDone()")
    }
    // Antwort auf die Apple-Health-Frage: tippt in der Web-App „Verbinden“ bzw. „Später“
    func healthAnswer(_ yes: Bool) {
        if !yes { UserDefaults.standard.set(true, forKey: HealthPrimer.laterKey) }   // Home fragt dann nicht gleich noch einmal
        run("(function(){var b=document.getElementById('\(yes ? "hkYes" : "hkNo")');if(b&&!b.disabled)b.click();})()")
    }
    // JavaScript in der Web-App ausführen und einen Text zurückbekommen (immer einen String liefern lassen)
    // Erst der Web-App sagen, dann melden: Fragt eine Seite danach nach Bildern, kommen sie sicher in den neuen Farben
    func setLook(dark d: Bool) async {
        _ = await json("GW.look(\(d))")
        if !Task.isCancelled, dark != d { dark = d }
    }
    func evaluate(_ code: String) async -> String? {
        guard let web = bridge?.webView else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            web.evaluateJavaScript(code) { result, _ in cont.resume(returning: result as? String) }
        }
    }
    // VoiceOver liest vor, was kurz aufblitzt. Hohe Priorität: sonst verschluckt es der Name des angetippten Knopfs.
    private static func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning, !text.isEmpty else { return }
        var say = AttributedString(text)
        say.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(say).post()
    }
    func dropToast() { withAnimation(GlowMotion.swap) { toast = nil } }
    func dropCele() { withAnimation(GlowMotion.swap) { cele = nil } }
    // Kurzer Hinweis am Rand der Seite (ToastView)
    func say(_ text: String, action: String? = nil) {
        let t = Toast(text: text, action: action)
        withAnimation(GlowMotion.card) { toast = t }
        Self.announce(action.map { "\(text). \($0) möglich" } ?? text)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UIAccessibility.isVoiceOverRunning ? 9_000_000_000 : t.action == nil ? 2_600_000_000 : 4_500_000_000)
            if self?.toast == t { self?.dropToast() }
        }
    }
    func toastAction() {
        dropToast()
        run("window.glowrepNative && glowrepNative.ui && glowrepNative.ui.toastAct()")
    }
    func reload() { bridge?.webView?.reload() }
    func refresh() { run("window.glowrepNative && glowrepNative.ui && (glowrepNative.ui.resendImages(), glowrepNative.ui.now())") }

    // Sheet: offen, solange die Web-App eines zeigt. Wischt man es weg, schließt es auch die Web-App.
    // Trainings-Dialog schließen und danach etwas in der Web-App auslösen, das ein eigenes Sheet zeigt
    // (Training abschließen, beenden): so erscheint es über dem Fitness-Tab und nicht im schon geschlossenen Dialog
    func closeLive(then js: String? = nil, tap act: String? = nil) {
        liveOpen = false
        guard js != nil || act != nil else { return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if let js { self?.run(js) }
            if let act { self?.tap(act) }
        }
    }

    var sheetShown: Binding<Bool> {
        Binding(get: { [weak self] in
            guard let self = self else { return false }
            return self.sheet != nil && !self.showWeb
        }, set: { [weak self] shown in
            guard let self = self, !shown, self.sheet != nil, !self.showWeb else { return }
            self.sheetDismissed = true
            self.sheet = nil
            self.run("window.glowrepNative && glowrepNative.ui && glowrepNative.ui.closeSheet()")
        })
    }

    static func image(fromDataURL src: String) -> UIImage? {
        guard let comma = src.firstIndex(of: ","), let data = Data(base64Encoded: String(src[src.index(after: comma)...])) else { return nil }
        return UIImage(data: data, scale: 3)
    }
}

// Wert sicher als JavaScript schreiben (Text mit Anführungszeichen usw.)
func jsArg(_ value: Any) -> String {
    guard let data = safeJSONData([value]), let s = String(data: data, encoding: .utf8) else { return "null" }
    return String(s.dropFirst().dropLast())
}

// MARK: - Bildschirm: Web-App unsichtbar dahinter, SwiftUI davor

final class NativeRootController: UIViewController {
    let engine = GlowrepEngine()
    let bridgeVC = GlowrepBridgeViewController()
    private var host: UIHostingController<NativeRootView>!
    private var watch: AnyCancellable?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Glow.uiBg

        bridgeVC.swiftUIMode = true
        bridgeVC.engine = engine
        engine.bridge = bridgeVC
        embed(bridgeVC)

        host = UIHostingController(rootView: NativeRootView(engine: engine))
        host.view.backgroundColor = Glow.uiBg
        embed(host)

        // Einführung, Apple-Health-Frage, 3D-Vollbild: dafür kurz die Web-Ansicht zeigen
        watch = engine.$showWeb.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] web in
            guard let self = self else { return }
            UIView.transition(with: self.view, duration: 0.25, options: .transitionCrossDissolve) {
                self.host.view.isHidden = web
            }
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    private func embed(_ child: UIViewController) {
        addChild(child)
        child.view.frame = view.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(child.view)
        child.didMove(toParent: self)
    }

    override var childForStatusBarStyle: UIViewController? { engine.showWeb ? bridgeVC : host }

    // Drehen: normale iPhones bleiben im Hochformat. Auf großen Displays (aufgeklapptes iPhone Duo) darf die App
    // jede Lage annehmen, damit sie nie quer gedreht oder mit Rändern erscheint. Beim Auf- und Zuklappen neu fragen.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        WideScreen.orientations(for: view.window)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

// Großes Display = kürzere Fensterseite mindestens 560 pt. Größtes normales iPhone: 440 pt,
// iPhone Duo außen ca. 466 pt, innen ca. 669 pt. Nach Fenstergröße statt Gerätetyp, wie Apple es für das Duo verlangt.
@MainActor
enum WideScreen {
    static let minSide: CGFloat = 560
    static func orientations(for window: UIWindow?) -> UIInterfaceOrientationMask {
        guard let size = window?.bounds.size, min(size.width, size.height) >= minSide else { return .portrait }
        return .allButUpsideDown
    }
}

// MARK: - 3D-Figur einer Übung (eigene kleine Web-Ansicht, nur die Figur)

@MainActor
final class GlowrepStage: NSObject, WKNavigationDelegate, WKScriptMessageHandler, ObservableObject {
    static let shared = GlowrepStage()
    let webView: WKWebView
    private(set) var current = ""
    @Published private(set) var loaded = false
    @Published var full = false        // Figur im Vollbild (eigenes Fenster statt CSS im kleinen Rahmen)
    private(set) var fullLevel = 0     // Ebene, aus der das Vollbild geöffnet wurde: nur sie zeigt es

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let ucc = WKUserContentController()
        config.userContentController = ucc
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        ucc.add(self, name: "glowrepStage")
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = self
    }

    private var started = false

    // Gleich beim App-Start laden, damit die Figur beim ersten Öffnen einer Übung sofort da ist
    func preload() { start(fragment: "stage=_") }

    private func start(fragment: String) {
        guard !started,
              let file = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "public"),
              var parts = URLComponents(url: file, resolvingAgainstBaseURL: false) else { return }
        started = true
        parts.fragment = fragment
        if let url = parts.url { webView.loadFileURL(url, allowingReadAccessTo: file.deletingLastPathComponent()) }
    }

    // Es gibt nur eine Figur (Web-Ansicht), aber mehrere Flächen, die sie zeigen wollen (Live-Training, Blatt darüber,
    // Vollbild). Die oberste Ebene bekommt sie, darin die neueste Fläche; verschwindet die, geht die Figur an die darunter
    // zurück (Jonas 2026-12-23). Ebene statt Reihenfolge: die Karte unter einem Blatt wird bei jeder neuen Übung neu gebaut.
    private struct Host { weak var view: StageContainer? }
    private var hosts: [Host] = []
    private var owner: StageContainer? {
        hosts.compactMap(\.view).reduce(nil as StageContainer?) { best, v in best.map { v.level >= $0.level ? v : $0 } ?? v }
    }

    func claim(_ host: StageContainer) {
        hosts.removeAll { $0.view == nil }
        if !hosts.contains(where: { $0.view === host }) { hosts.append(Host(view: host)) }
        if let o = owner { attach(o) }
    }

    func release(_ host: StageContainer) {
        hosts.removeAll { $0.view == nil || $0.view === host }
        if let o = owner { attach(o) }
    }

    private func attach(_ host: StageContainer) {
        host.thaw()
        if webView.superview !== host {
            // Die alte Fläche behält ein Standbild: die fertige Karte fliegt sonst mit leerer Figur weg
            (webView.superview as? StageContainer)?.freeze(webView)
            webView.removeFromSuperview()
            webView.frame = host.bounds
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(webView)
        }
        fit(host.insets)
        show(host.exercise)
    }

    // Im Vollbild reicht die Figur bis an den Rand, Knöpfe und Muskelbilder darin müssen unter Statusleiste und
    // „Schließen“ weg (Jonas 2026-12-25). Ohne Ränder: normale Fläche.
    private var insets: EdgeInsets?
    private func fit(_ new: EdgeInsets?) {
        guard new != insets else { return }
        insets = new
        if loaded { sendInsets() }
    }
    private func sendInsets() {
        var args = ""
        if let e = insets {
            let sides: [CGFloat] = [e.top, e.trailing, e.bottom, e.leading]
            args = sides.map { String(Int($0.rounded(.up))) }.joined(separator: ",")
        }
        webView.evaluateJavaScript("window.GB_STAGE_FULL && GB_STAGE_FULL(\(args))", completionHandler: nil)
    }

    private func show(_ exercise: String) {
        guard !exercise.isEmpty, exercise != current else { return }
        current = exercise
        if loaded { draw(exercise); return }
        start(fragment: "stage=" + exercise)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        if insets != nil { sendInsets() }
        if !current.isEmpty { draw(current) }
    }

    // Eigene Übungen („c_…“) kennt nur die Haupt-Webansicht: ihre Angaben mitgeben, sonst bliebe die vorige Figur stehen
    weak var engine: GlowrepEngine?
    private func draw(_ exercise: String) {
        guard exercise.hasPrefix("c_"), let engine else {
            stage(jsArg(exercise))
            return
        }
        Task { @MainActor in
            let own = await engine.evaluate("JSON.stringify((S.profile.custom||{})[\(jsArg(exercise))]||null)") ?? "null"
            guard current == exercise else { return }
            stage("\(jsArg(exercise)),\(own)")
        }
    }

    private func stage(_ args: String) {
        webView.evaluateJavaScript("window.GB_STAGE && GB_STAGE(\(args))", completionHandler: nil)
    }

    // Vollbild-Knopf in der Figur
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if (message.body as? String) == "full" { DispatchQueue.main.async {
            // Unter einem Blatt liegt noch die Figur der laufenden Übung, die öffnete ihr Vollbild mit (KI-Tester 2026-12-28)
            if !self.full { self.fullLevel = self.owner?.level ?? 0 }
            self.full.toggle()
        } }
    }
}

// Die Figur einer Übung mit Ladeanzeige; im Vollbild wandert sie in ein eigenes Fenster
struct ExerciseStage: View {
    let exercise: String
    var level = 0          // 0 = Seite oder Live-Training, 1 = Blatt darüber
    @ObservedObject private var stage = GlowrepStage.shared

    var body: some View {
        StageView(exercise: exercise, active: !stage.full, level: level)
            .overlay {
                if !stage.loaded {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Figur wird geladen …").font(.footnote).foregroundStyle(Glow.sub)
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(get: { stage.full && stage.fullLevel == level }, set: { if !$0 { stage.full = false } })) {
                GeometryReader { geo in
                    // „Schließen“ links oben wie in den Blättern: rechts stehen die Muskelbilder
                    ZStack(alignment: .topLeading) {
                        HomeTile.tray.ignoresSafeArea()
                        StageView(exercise: exercise, active: true, level: 2, insets: geo.safeAreaInsets).ignoresSafeArea()
                        Button { stage.full = false } label: {
                            Image(systemName: "xmark").symbolA11y("xmark").font(.headline).frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("Schließen")
                        .glowStyle(prominent: false, floating: true)
                        .buttonBorderShape(.circle)
                        .padding(.leading, 16).padding(.top, 8)
                    }
                }
            }
    }
}

struct StageView: UIViewRepresentable {
    let exercise: String
    var active = true
    var level = 0
    var insets: EdgeInsets? = nil   // nur im Vollbild

    func makeUIView(context: Context) -> StageContainer {
        let v = StageContainer()
        v.backgroundColor = .clear
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ container: StageContainer, context: Context) {
        container.exercise = exercise
        container.active = active
        container.level = level
        container.insets = insets
        container.sync()
    }

    static func dismantleUIView(_ container: StageContainer, coordinator: ()) {
        container.active = false
        container.sync()
    }
}

// Fläche der 3D-Figur: Solange ein Finger darauf liegt, dreht er nur die Figur.
// Dafür werden die Wisch-Gesten der umgebenden Liste/des Sheets kurz ausgeschaltet (sonst scrollt die Seite mit).
final class StageContainer: UIView, UIGestureRecognizerDelegate {
    private var paused: [UIGestureRecognizer] = []
    var exercise = "" { didSet { if exercise != oldValue { thaw() } } }
    var active = true
    var level = 0
    var insets: EdgeInsets?
    private var still: UIView?

    // Standbild der Figur, wenn sie an eine andere Fläche geht
    func freeze(_ figure: UIView) {
        thaw()
        guard window != nil, let s = figure.snapshotView(afterScreenUpdates: false) else { return }
        s.frame = bounds
        s.isUserInteractionEnabled = false
        insertSubview(s, at: 0)
        still = s
    }

    func thaw() { still?.removeFromSuperview(); still = nil }

    // Figur holen, solange die Fläche sichtbar ist, sonst abgeben
    func sync() {
        if active, window != nil { GlowrepStage.shared.claim(self) } else { GlowrepStage.shared.release(self) }
    }

    // Vollbild und Tab-Wechsel nehmen die Fläche aus dem Fenster, ohne dass SwiftUI sie danach aktualisiert
    override func didMoveToWindow() {
        super.didMoveToWindow()
        sync()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let hold = TouchHold(target: self, action: #selector(held(_:)))
        hold.delegate = self
        addGestureRecognizer(hold)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func held(_ g: UIGestureRecognizer) {
        switch g.state {
        case .began: pauseOuterPans()
        case .ended, .cancelled, .failed: resumeOuterPans()
        default: break
        }
    }

    private func pauseOuterPans() {
        resumeOuterPans()
        var v = superview
        while let view = v {
            for g in view.gestureRecognizers ?? [] where g is UIPanGestureRecognizer && g.isEnabled {
                g.isEnabled = false
                paused.append(g)
            }
            v = view.superview
        }
    }

    private func resumeOuterPans() {
        paused.forEach { $0.isEnabled = true }
        paused.removeAll()
    }

    override func removeFromSuperview() { resumeOuterPans(); super.removeFromSuperview() }
    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil { resumeOuterPans() }
        super.willMove(toWindow: newWindow)
    }

    // Die Figur (Web-Ansicht) bekommt die Berührungen weiterhin selbst
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

// Meldet sofort beim Aufsetzen des Fingers (ohne auf Bewegung zu warten) und stört andere Gesten nicht
private final class TouchHold: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible { state = .began }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .began || state == .changed { state = .changed }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if (event.allTouches ?? []).allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) { state = .ended }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
}
