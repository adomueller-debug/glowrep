import Foundation
import HealthKit
import WatchConnectivity

// Verbindung zur celado-Watch-App.
// iPhone -> Uhr: der Plan von heute als JSON ("ctx", kommt aus watch-link.js in der Web-App).
// Uhr -> iPhone: abgehakte Sätze und "Training gestartet". Die Nachrichten werden hier gesammelt
// (auch wenn die App im Hintergrund ist) und von der Web-App abgeholt (watchTake / watchDone),
// sobald sie läuft. So geht kein Satz verloren, auch wenn das iPhone in der Tasche liegt.
final class GlowrepWatchLink: NSObject, WCSessionDelegate {
    static let shared = GlowrepWatchLink()

    private let defaults = UserDefaults.standard
    private static let pendingKey = "glowrep.watch.pending"
    private static let ctxKey = "glowrep.watch.ctx"
    private let healthStore = HKHealthStore()

    /// Wird aufgerufen, wenn neue Nachrichten von der Uhr da sind (GlowrepTabs ruft dann die Web-App)
    var onMessage: (() -> Void)?

    // Früh beim App-Start (AppDelegate), damit Nachrichten auch ankommen, wenn iOS die App im Hintergrund weckt
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private var session: WCSession? {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return nil }
        return WCSession.default
    }

    var status: [String: Any] {
        guard let s = session else { return ["supported": WCSession.isSupported(), "paired": false, "installed": false] }
        return ["supported": true, "paired": s.isPaired, "installed": s.isWatchAppInstalled, "reachable": s.isReachable]
    }

    // MARK: iPhone -> Uhr

    /// Von GlowrepCoach geschrieben: Pulsgrenze „sehr hoch“ (hrHi) und Empfehlung von heute (lvl) für die Uhr
    static let coachKey = "glowrep.watch.coach"

    /// Hängt hrHi und lvl an den Plan an (die Uhr warnt damit bei lange sehr hohem Puls)
    private func withCoach(_ json: String) -> String {
        guard let extra = defaults.dictionary(forKey: Self.coachKey), let data = json.data(using: .utf8),
              var o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return json }
        for (k, v) in extra { o[k] = v }
        guard let out = try? JSONSerialization.data(withJSONObject: o), let str = String(data: out, encoding: .utf8) else { return json }
        return str
    }

    @discardableResult
    func sendContext(_ raw: String) -> Bool {
        guard !raw.isEmpty else { return false }
        let json = withCoach(raw)
        defaults.set(json, forKey: Self.ctxKey)
        guard let s = session, s.isPaired, s.isWatchAppInstalled else { return false }
        do { try s.updateApplicationContext(["ctx": json]) } catch { print("celado Watch:", error) }
        if s.isReachable { s.sendMessage(["ctx": json], replyHandler: nil, errorHandler: nil) }
        return true
    }

    /// Öffnet die Watch-App und startet dort ein Krafttraining (wenn "Training starten" auf dem iPhone gedrückt wurde)
    func launchWatchWorkout() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable(), let s = session, s.isPaired, s.isWatchAppInstalled else { return false }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let store = healthStore
        return await withCheckedContinuation { cont in
            store.startWatchApp(with: config) { ok, error in
                if let error = error { print("celado Watch starten:", error) }
                cont.resume(returning: ok)
            }
        }
    }

    // MARK: Uhr -> iPhone (gesammelt, bis die Web-App sie abholt)

    func pending() -> [[String: Any]] {
        let list = defaults.array(forKey: Self.pendingKey) as? [[String: Any]] ?? []
        // Älter als 2 Tage: verwerfen
        let cutoff = Date().addingTimeInterval(-2 * 86400).timeIntervalSince1970 * 1000
        return list.filter { (($0["ts"] as? NSNumber)?.doubleValue ?? 0) > cutoff }
    }

    func remove(ids: [String]) -> Bool {
        let drop = Set(ids)
        let rest = pending().filter { !drop.contains($0["id"] as? String ?? "") }
        defaults.set(rest, forKey: Self.pendingKey)
        return true
    }

    private func store(_ message: [String: Any]) {
        guard let id = message["id"] as? String, !id.isEmpty else { return }
        DispatchQueue.main.async {
            var list = self.pending()
            if !list.contains(where: { ($0["id"] as? String) == id }) {
                list.append(message)
                self.defaults.set(list, forKey: Self.pendingKey)
            }
            self.onMessage?()
        }
    }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if activationState == .activated, let ctx = defaults.string(forKey: Self.ctxKey),
           session.isPaired, session.isWatchAppInstalled {
            try? session.updateApplicationContext(["ctx": ctx])
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() } // Uhr gewechselt

    func sessionWatchStateDidChange(_ session: WCSession) {
        if session.isPaired, session.isWatchAppInstalled, let ctx = defaults.string(forKey: Self.ctxKey) {
            try? session.updateApplicationContext(["ctx": ctx])
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        store(message)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        if message["action"] as? String == "hello" {
            // Uhr fragt nach dem aktuellen Plan
            replyHandler(["ctx": defaults.string(forKey: Self.ctxKey) ?? ""])
            return
        }
        store(message)
        replyHandler(["ok": true])
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        store(userInfo)
    }

    // Phase 2: Bewegungsdaten-Aufzeichnungen von der Uhr (CSV + Beschriftungen).
    // Liegen in der Dateien-App unter „Auf meinem iPhone > celado > Bewegungsdaten“.
    static var motionFolder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bewegungsdaten", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // Muss hier sofort verschoben werden, danach löscht iOS die Datei
        let name = (file.metadata?["name"] as? String) ?? file.fileURL.lastPathComponent
        let dest = Self.motionFolder.appendingPathComponent((name as NSString).lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do { try FileManager.default.moveItem(at: file.fileURL, to: dest) } catch { print("celado Bewegungsdaten:", error) }
    }
}
