import CoreMotion
import Foundation
import WatchConnectivity

// Bewegungssensoren der Uhr während des Workouts (Phase 2):
// - liest 50 Mal pro Sekunde Beschleunigung, Drehung und Lage (CoreMotion),
// - gibt sie an die Satz-Erkennung (SetDetector.swift),
// - zeichnet sie auf Wunsch mit den Sätzen als Beschriftung auf (Trainingsdaten für Phase 3/4)
//   und schickt die Dateien nach dem Training ans iPhone (Dateien-App: celado > Bewegungsdaten).
// Läuft nur, solange das Workout läuft; dann darf die App auch bei gesenktem Arm weiterrechnen.

final class WatchMotion {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.name = "glowrep.motion"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()

    // Nur auf `queue` benutzt
    private var detector = SetDetector()
    private var clockOffset: Double?
    private var writer: FileHandle?
    private var pending = ""
    private var pendingCount = 0
    private var fileBase: String?

    /// Fertig erkannter Satz (kommt auf dem Hauptthread an)
    var onSet: ((DetectedSet) -> Void)?
    /// Bewegung beginnt / endet (für „Satz läuft…“)
    var onMoving: ((Bool) -> Void)?
    /// Wiederholungen im laufenden Satz (Phase 3), nur bei Änderung
    var onLiveReps: ((Int) -> Void)?
    /// Merkmale der ersten ~12 s eines Satzes, um die Übung schon während des Satzes zu erkennen (Phase 4)
    var onEarlyFeatures: (([Double]) -> Void)?
    private var lastLive = 0
    private var earlySent = false

    var available: Bool { manager.isDeviceMotionAvailable }

    /// xSign: +1, wenn die x-Achse zur Hand zeigt (linkes Handgelenk mit Krone rechts oder rechtes mit Krone links)
    func start(record: Bool, xSign: Double = 1) {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        queue.addOperation { [weak self] in
            guard let self = self else { return }
            self.detector.reset()
            self.detector.xSign = xSign
            self.lastLive = 0
            self.earlySent = false
            self.clockOffset = nil
            if record { self.openFiles() }
        }
        manager.deviceMotionUpdateInterval = 1.0 / SetDetector.rate
        var wasMoving = false
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self = self, let m = motion else { return }
            if self.clockOffset == nil { self.clockOffset = Date().timeIntervalSince1970 - m.timestamp }
            let s = MotionSample(t: m.timestamp + (self.clockOffset ?? 0),
                                 ax: m.userAcceleration.x, ay: m.userAcceleration.y, az: m.userAcceleration.z,
                                 rx: m.rotationRate.x, ry: m.rotationRate.y, rz: m.rotationRate.z,
                                 gx: m.gravity.x, gy: m.gravity.y, gz: m.gravity.z)
            self.write(s)
            let found = self.detector.push(s)
            let moving = self.detector.isMoving
            if moving != wasMoving {
                wasMoving = moving
                if !moving { self.lastLive = 0; self.earlySent = false }
                DispatchQueue.main.async { self.onMoving?(moving) }
            }
            let live = self.detector.liveReps
            if moving, live != self.lastLive {
                self.lastLive = live
                DispatchQueue.main.async { self.onLiveReps?(live) }
            }
            // Nach etwa 12 s Satz: Übung schon jetzt erkennen
            if moving, !self.earlySent, let st = self.detector.setStart, s.t - st >= 12 {
                self.earlySent = true
                let seg = self.detector.currentSegment
                if let f = ExerciseClassifier.features(seg[...], xSign: xSign) {
                    DispatchQueue.main.async { self.onEarlyFeatures?(f) }
                }
            }
            if let set = found { DispatchQueue.main.async { self.onSet?(set) } }
        }
    }

    /// Workout vorbei: Sensoren aus, Aufzeichnung abschließen und ans iPhone schicken
    func stop() {
        if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() }
        queue.addOperation { [weak self] in self?.closeFiles(send: true) }
    }

    /// Beschriftung: welcher Satz wann war (manuell abgehakt oder erkannt)
    func label(_ info: [String: Any]) {
        queue.addOperation { [weak self] in
            guard let self = self, let base = self.fileBase,
                  JSONSerialization.isValidJSONObject(info),
                  let data = try? JSONSerialization.data(withJSONObject: info),
                  let line = String(data: data, encoding: .utf8) else { return }
            Self.append(line + "\n", to: Self.folder.appendingPathComponent(base + ".labels.jsonl"))
        }
    }

    // MARK: Aufzeichnung (nur auf `queue`)

    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("motion", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func openFiles() {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let base = "glowrep-" + f.string(from: Date())
        let url = Self.folder.appendingPathComponent(base + ".csv")
        FileManager.default.createFile(atPath: url.path, contents: Data("t,ax,ay,az,rx,ry,rz,gx,gy,gz\n".utf8))
        writer = try? FileHandle(forWritingTo: url)
        _ = try? writer?.seekToEnd()
        fileBase = writer == nil ? nil : base
    }

    private func write(_ s: MotionSample) {
        guard writer != nil else { return }
        pending += String(format: "%.3f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f\n",
                          s.t, s.ax, s.ay, s.az, s.rx, s.ry, s.rz, s.gx, s.gy, s.gz)
        pendingCount += 1
        if pendingCount >= 100 { flush() } // alle 2 Sekunden auf die Uhr schreiben
    }

    private func flush() {
        guard let w = writer, !pending.isEmpty else { return }
        try? w.write(contentsOf: Data(pending.utf8))
        pending = ""
        pendingCount = 0
    }

    private func closeFiles(send: Bool) {
        flush()
        try? writer?.close()
        writer = nil
        guard let base = fileBase else { return }
        fileBase = nil
        if send { Self.sendAll(prefix: base) }
    }

    private static func append(_ text: String, to url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data(text.utf8))
        try? h.close()
    }

    /// Aufzeichnungen, die noch auf der Uhr liegen (Paare aus .csv und .labels.jsonl zählen einmal)
    static func waitingRecordings() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "csv" }.count
    }

    /// Alle noch nicht übertragenen Aufzeichnungen ans iPhone schicken (WatchConnectivity übernimmt
    /// das auch später, wenn das iPhone gerade nicht erreichbar ist). Nach dem Senden löscht
    /// WatchModel die Datei auf der Uhr (session(_:didFinish:error:)).
    static func sendAll(prefix: String? = nil) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let busy = Set(WCSession.default.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files where !busy.contains(url.lastPathComponent) {
            if let p = prefix, !url.lastPathComponent.hasPrefix(p) { continue }
            WCSession.default.transferFile(url, metadata: ["kind": "motion", "name": url.lastPathComponent])
        }
    }
}
