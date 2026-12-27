import AVFoundation
import SwiftUI
import Vision

// MARK: - Form-Check: Kamera, Stimme und Ablauf (Jonas 2026-12-27)
// Apples Körpererkennung (Vision) liest aus jedem Bild Gelenkpunkte. Beim Prüfen eines Satzes entsteht dazu ein Video ohne Ton in einem
// Zwischenordner auf dem iPhone. Es wird gelöscht, wenn man es nicht behält (FormStore in GlowrepForm.swift). Gerechnet wird in GlowrepFormMath.swift.

enum FormVision {
    private static let map: [(VNHumanBodyPoseObservation.JointName, FormJoint)] = [
        (.leftShoulder, .lSho), (.rightShoulder, .rSho), (.leftElbow, .lElb), (.rightElbow, .rElb), (.leftWrist, .lWri), (.rightWrist, .rWri),
        (.leftHip, .lHip), (.rightHip, .rHip), (.leftKnee, .lKnee), (.rightKnee, .rKnee), (.leftAnkle, .lAnk), (.rightAnkle, .rAnk),
    ]
    static func ratio(_ px: CVPixelBuffer) -> Double { Double(CVPixelBufferGetWidth(px)) / Double(max(1, CVPixelBufferGetHeight(px))) }

    // Alle Menschen im Bild. turn dreht das Bild vor der Erkennung, die Punkte gelten immer für das ungedrehte
    static func read(_ px: CVPixelBuffer, _ request: VNDetectHumanBodyPoseRequest, turn: CGImagePropertyOrientation = .up) -> [FormPose] {
        let k: Double = ratio(px)
        try? VNImageRequestHandler(cvPixelBuffer: px, orientation: turn).perform([request])
        return (request.results ?? []).compactMap { o in
            guard let p = try? o.recognizedPoints(.all) else { return nil }
            var q = FormPose()
            for (n, j) in map {
                guard let v = p[n], v.confidence > 0.25 else { continue }
                let u = Double(v.location.x), w = Double(v.location.y)
                let x: Double = turn == .right ? 1 - w : turn == .left ? w : u
                let y: Double = turn == .right ? u : turn == .left ? 1 - u : w
                q.p[j] = FormPoint(x: x * k, y: y, c: Double(v.confidence))
            }
            return q.p.count >= 3 ? q : nil
        }
    }
}

// Apples Erkennung kennt vor allem stehende Menschen. Liegende findet sie fast nur, wenn das Bild gedreht ist, sodass der Kopf oben ist
struct FormEye {
    let lying: Bool
    init(lying: Bool = false) { self.lying = lying }
    private var turn: CGImagePropertyOrientation?
    private var lost = 0
    private var votes: [UInt32: Double] = [:]
    private var tried = 0

    mutating func read(_ px: CVPixelBuffer, _ request: VNDetectHumanBodyPoseRequest) -> [FormPose] {
        guard lying else { return FormVision.read(px, request) }
        if let t = turn {
            let l: [FormPose] = FormVision.read(px, request, turn: t)
            lost = l.isEmpty ? lost + 1 : 0
            if lost > 12 { turn = nil; votes = [:]; tried = 0; lost = 0 }
            return l
        }
        var best: [FormPose] = [], top: Double = 0
        for t in [CGImagePropertyOrientation.up, .left, .right] {
            let l: [FormPose] = FormVision.read(px, request, turn: t)
            let v: Double = l.map { $0.p.values.reduce(0) { $0 + $1.c } }.max() ?? 0
            votes[t.rawValue, default: 0] += v
            if v > top { top = v; best = l }
        }
        tried += 1
        // Erst festlegen, wenn wirklich jemand liegt, sonst bleibt es beim Stehenden „oben“
        if tried >= 12, let q = best.first, let s = q.sho, let h = q.hip, FormMath.tilt(h, s) > 50, let w = votes.max(by: { $0.value < $1.value }) {
            turn = CGImagePropertyOrientation(rawValue: w.key)
        }
        if tried >= 12 { votes = [:]; tried = 0 }
        return best
    }
}

struct FormClip: Equatable {
    let url: URL
    var track: FormTrack
}

final class FormCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "celado.form.bild")
    private let finder = DispatchQueue(label: "celado.form.gelenke", qos: .userInitiated)
    private let request = VNDetectHumanBodyPoseRequest()
    // Punkte, Zeit des Bildes in Sekunden, Breite zu Höhe des Bildes
    private let onPose: @Sendable (FormPose, Double, Double) -> Void
    private var turn: AVCaptureDevice.RotationCoordinator?
    private var turning: NSKeyValueObservation?

    // Nur auf `queue`
    private var busy = false
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var target: URL?
    private var began: CMTime?
    // Nur auf `finder`
    private var near: FormPose?
    private var nearAt: Double = 0
    private var locked = false
    private var eye = FormEye()

    init(onPose: @escaping @Sendable (FormPose, Double, Double) -> Void) {
        self.onPose = onPose
        super.init()
    }

    // false: keine Kamera da
    func start() async -> Bool {
        await withCheckedContinuation { c in
            queue.async {
                let ok: Bool = self.setup()
                if ok { self.session.startRunning() }
                c.resume(returning: ok)
            }
        }
    }
    func stop() { queue.async { if self.session.isRunning { self.session.stopRunning() } } }

    // Ab jetzt bleibt es dieselbe Person
    func lock(_ on: Bool) { finder.async { self.locked = on } }

    func look(lying: Bool) { finder.async { self.eye = FormEye(lying: lying) } }

    func record(to url: URL) { queue.async { self.target = url } }

    // Beginn des Videos in der Zeit der Kamera, nil: es gibt kein Video
    func finish() async -> Double? {
        await withCheckedContinuation { c in
            queue.async {
                let w = self.writer, b = self.began
                self.target = nil; self.writer = nil; self.began = nil
                self.input?.markAsFinished()
                self.input = nil
                guard let w, let b, w.status == .writing else { c.resume(returning: nil); return }
                w.finishWriting { c.resume(returning: w.status == .completed ? CMTimeGetSeconds(b) : nil) }
            }
        }
    }

    private func setup() -> Bool {
        if !session.inputs.isEmpty { return true }
        // Frontkamera: Man sieht sich selbst und die Anleitung
        guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let source = try? AVCaptureDeviceInput(device: cam) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(source) else { return false }
        session.addInput(source)
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(out) else { return false }
        session.addOutput(out)
        if let c = out.connection(with: .video), c.isVideoMirroringSupported {
            // Nicht spiegeln, sonst vertauscht die Erkennung links und rechts
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = false
        }
        // Den Winkel nie fest vorgeben: Beim iPhone 17 sitzt der vordere Sensor anders (0 statt 90 Grad), sonst liegt der Mensch im Bild
        let r = AVCaptureDevice.RotationCoordinator(device: cam, previewLayer: nil)
        turn = r
        turning = r.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] r, _ in
            let a: CGFloat = r.videoRotationAngleForHorizonLevelCapture
            self?.queue.async {
                // Während der Aufnahme bleibt der Winkel, sonst ändert sich mitten im Video die Bildgröße
                guard let self, self.writer == nil, let c = self.session.outputs.first?.connection(with: .video), c.isVideoRotationAngleSupported(a) else { return }
                c.videoRotationAngle = a
            }
        }
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        write(buffer)
        guard !busy, let px = CMSampleBufferGetImageBuffer(buffer) else { return }
        busy = true
        let t: Double = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(buffer))
        finder.async {
            let all: [FormPose] = self.eye.read(px, self.request)
            if t - self.nearAt > 2 { self.near = nil }
            let q: FormPose? = FormPick.choose(all, near: self.locked ? self.near : nil)
            if let q { self.near = q; self.nearAt = t }
            self.onPose(q ?? FormPose(), t, FormVision.ratio(px))
            self.queue.async { self.busy = false }
        }
    }

    private func write(_ b: CMSampleBuffer) {
        if writer == nil, let u = target, let px = CMSampleBufferGetImageBuffer(b) {
            target = nil
            try? FileManager.default.removeItem(at: u)
            guard let w = try? AVAssetWriter(outputURL: u, fileType: .mp4) else { return }
            let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: CVPixelBufferGetWidth(px), AVVideoHeightKey: CVPixelBufferGetHeight(px),
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 5_000_000, AVVideoMaxKeyFrameIntervalKey: 15],
            ])
            i.expectsMediaDataInRealTime = true
            guard w.canAdd(i) else { return }
            w.add(i)
            guard w.startWriting() else { return }
            let t: CMTime = CMSampleBufferGetPresentationTimeStamp(b)
            w.startSession(atSourceTime: t)
            writer = w; input = i; began = t
        }
        if let i = input, i.isReadyForMoreMediaData { i.append(b) }
    }

    // Zweiter Durchgang nach dem Satz: Bilder, für die live keine Zeit war, werden nachgeholt
    static func fill(_ url: URL, _ live: [FormSample], ratio: Double, lying: Bool, progress: @escaping @Sendable (Double) -> Void) async -> [FormSample] {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first, let len = try? await asset.load(.duration),
              let reader = try? AVAssetReader(asset: asset) else { return live }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { return live }
        reader.add(out)
        guard reader.startReading() else { return live }
        let request = VNDetectHumanBodyPoseRequest()
        let all: Double = max(0.1, CMTimeGetSeconds(len))
        let before = FormTrack(l: live, ratio: ratio)
        let known: Set<Int> = Set(live.filter { $0.q.p.count >= 6 }.map { Int(($0.t * 100).rounded()) })
        var extra: [FormSample] = []
        var step = 0, eye = FormEye(lying: lying)
        while let b = out.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); return live }
            let t: Double = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(b)), k: Int = Int((t * 100).rounded())
            step += 1
            if step % 15 == 0 { progress(min(1, t / all)) }
            guard !known.contains(k), !known.contains(k - 1), !known.contains(k + 1), let px = CMSampleBufferGetImageBuffer(b) else { continue }
            autoreleasepool {
                if let q = FormPick.choose(eye.read(px, request), near: before.at(t)) { extra.append(FormSample(t: t, q: q)) }
            }
        }
        progress(1)
        return (live.filter { $0.q.p.count >= 6 } + extra).sorted { $0.t < $1.t }
    }
}

struct FormPreview: UIViewRepresentable {
    let session: AVCaptureSession
    final class Box: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var video: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }
        private var turn: AVCaptureDevice.RotationCoordinator?
        private var turning: NSKeyValueObservation?
        func follow(_ s: AVCaptureSession) {
            guard turn == nil, let l = video, let d = (s.inputs.first as? AVCaptureDeviceInput)?.device else { return }
            let r = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: l)
            turn = r
            turning = r.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] r, _ in
                let a: CGFloat = r.videoRotationAngleForHorizonLevelPreview
                DispatchQueue.main.async {
                    guard let c = self?.video?.connection, c.isVideoRotationAngleSupported(a) else { return }
                    c.videoRotationAngle = a
                }
            }
        }
    }
    func makeUIView(context: Context) -> Box {
        let v = Box()
        v.video?.session = session
        v.video?.videoGravity = .resizeAspectFill
        v.follow(session)
        return v
    }
    func updateUIView(_ v: Box, context: Context) { v.follow(session) }
}

// MARK: - Stimme

// Die beste deutsche Stimme, die auf dem iPhone geladen ist. Zahlen kommen sofort, Hinweise reden nie dazwischen
@MainActor
final class FormVoice {
    static let key = "glowrep.formcheck.voice"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    static func best() -> AVSpeechSynthesisVoice? {
        let l: [AVSpeechSynthesisVoice] = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("de") && !$0.voiceTraits.contains(.isNoveltyVoice) }
        func rank(_ v: AVSpeechSynthesisVoice) -> Int { v.quality.rawValue * 10 + (v.language == "de-DE" ? 1 : 0) }
        guard let b = l.max(by: { rank($0) < rank($1) }), b.quality != .default else { return AVSpeechSynthesisVoice(language: "de-DE") }
        return b
    }
    static var natural: Bool { (best()?.quality ?? .default) != .default }

    private let speaker = AVSpeechSynthesizer()
    private let voice = FormVoice.best()
    private var tone: AVAudioPlayer?
    var speaking: Bool { speaker.isSpeaking }

    func open() {
        // Das iPhone steht weit weg: auch bei Stummschaltung zu hören, Musik wird nur leiser
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    func close() {
        speaker.stopSpeaking(at: .immediate)
        tone?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // now: Zahl oder Start, unterbricht. Sonst nur, wenn gerade nichts gesagt wird
    @discardableResult func say(_ t: String, now: Bool = false) -> Bool {
        guard Self.on, now || !speaker.isSpeaking else { return false }
        if speaker.isSpeaking { speaker.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: t)
        u.voice = voice
        u.rate = now ? 0.52 : 0.49
        u.preUtteranceDelay = 0
        speaker.speak(u)
        return true
    }

    // Kurzer, weicher Zweiklang. Aufwärts: los, abwärts: fertig
    func chime(up: Bool) {
        guard Self.on else { return }
        tone = try? AVAudioPlayer(data: Self.wave(up ? [587, 880] : [880, 587]))
        tone?.volume = 0.5
        tone?.play()
    }
    private static func wave(_ notes: [Double]) -> Data {
        let rate = 22050, each = 3300
        var pcm: [Int16] = []
        for f in notes {
            for i in 0..<each {
                let t: Double = Double(i) / Double(rate), fade: Double = min(1, Double(i) / 220) * exp(-t * 14)
                pcm.append(Int16(sin(2 * .pi * f * t) * fade * 16000))
            }
        }
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let size = UInt32(pcm.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); put(36 + size); d.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(size)
        pcm.forEach { put($0) }
        return d
    }
}

// MARK: - Ablauf vor der Kamera

// Was gerade geprüft wird: ein Satz mit Video oder einer der vier Tests ohne Video
struct FormJob: Equatable {
    var title: String
    var view: FormView
    var kind: FormKind?
    var hold: FormHold.Kind?
    var goal: Int?                    // geplante Wiederholungen
    var ends = false                  // bei `goal` von selbst aufhören
    var quiet: Double = 12            // so lange keine Wiederholung: fertig
    var video = false
    var strict = false                // Test: halbe Wiederholungen zählen nicht

    var why: String {
        if view == .slant { return "So verdeckt dich die Hantelscheibe nicht." }
        if hold == .balance { return "So sehe ich beide Füße." }
        if hold == .plank { return "So sehe ich, ob dein Körper gerade bleibt." }
        return kind?.why ?? ""
    }
    var placeName: String { view == .side ? "Von der Seite" : view == .slant ? "Schräg von vorn" : view == .front ? "Von vorn" : "Am Boden, von der Seite" }
}

struct FormOutcome {
    var reps: [FormRep] = []
    var left = true
    var seconds: [Double] = []        // Halten: eine Zeit, Einbeinstand: zwei
    var leftUp: [Bool] = []
    var clip: FormClip?
}

@MainActor
final class FormRun: ObservableObject {
    enum Phase: Equatable { case ask, denied, missing, setup, running, work }
    @Published private(set) var phase: Phase = .ask
    @Published private(set) var pose = FormPose()
    @Published private(set) var ratio: Double = 9.0 / 16
    @Published private(set) var step: FormSetup = .person
    @Published private(set) var count = 0
    @Published private(set) var clean = 0
    @Published private(set) var fault: FormFault?          // aus der letzten Wiederholung
    @Published private(set) var seconds = 0
    @Published private(set) var hint: String?
    @Published private(set) var wait: Int?                 // Countdown bei „Gleich starten“
    @Published private(set) var progress: Double = 0
    @Published private(set) var left = true
    private(set) var job: FormJob
    var done: (FormOutcome) -> Void = { _ in }

    private var camera: FormCamera?
    let voice = FormVoice()
    private var gate: FormGate
    private var smooth = FormSmooth()
    private var recent: [FormPose] = []
    private var counter: FormCounter?
    private var hold: FormHold?
    private var out = FormOutcome()
    private var live: [FormSample] = []
    private var video: URL?
    private var now: Double = 0
    private var began: Double = 0
    private var lastRep: Double = 0
    private var seen: Double = 0
    private var told: (what: FormSetup, at: Double)?
    private var stepAt: Double = 0
    private var warned: Double = 0
    private var cued = -9
    private var spokenTen = 0
    private var countdown: Task<Void, Never>?
    var session: AVCaptureSession? { camera?.session }

    init(_ j: FormJob) { job = j; gate = FormGate(j.view) }

    func begin() async {
        guard camera == nil else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: if !(await AVCaptureDevice.requestAccess(for: .video)) { phase = .denied; return }
        default: phase = .denied; return
        }
        let c = FormCamera { [weak self] q, t, r in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.take(q, t, r) } }
        }
        guard await c.start() else { phase = .missing; return }
        guard !Task.isCancelled else { c.stop(); return }
        camera = c
        c.look(lying: job.view == .lying)
        voice.open()
        UIApplication.shared.isIdleTimerDisabled = true
        phase = .setup
    }

    func load(_ j: FormJob) {
        countdown?.cancel()
        job = j
        gate = FormGate(j.view); smooth = FormSmooth(); recent = []
        counter = nil; hold = nil; out = FormOutcome(); live = []; video = nil
        count = 0; clean = 0; fault = nil; seconds = 0; hint = nil; wait = nil; step = .person; progress = 0
        told = nil; cued = -9; spokenTen = 0
        camera?.lock(false)
        camera?.look(lying: j.view == .lying)
        phase = camera != nil ? .setup : .ask
    }

    func end() {
        countdown?.cancel()
        guard let c = camera else { return }
        camera = nil
        let u = phase == .running ? video : nil
        Task {
            _ = await c.finish()
            c.stop()
            if let u { try? FileManager.default.removeItem(at: u) }
        }
        UIApplication.shared.isIdleTimerDisabled = false
        voice.close()
    }

    // Wenn das Aufstellen nicht klappt, z. B. weil ein Gestell die Füße verdeckt
    func startSoon() {
        guard phase == .setup, wait == nil else { return }
        wait = 8
        voice.say("In acht Sekunden geht es los.", now: true)
        countdown = Task {
            while let w = wait, w > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                wait = w - 1
            }
            wait = nil
            if phase == .setup { go() }
        }
    }

    private func take(_ q: FormPose, _ t: Double, _ r: Double) {
        guard camera != nil else { return }
        now = t
        pose = q
        if abs(r - ratio) > 0.01 { ratio = r }
        switch phase {
        case .setup: place(q, t)
        case .running: work(q, t)
        default: return
        }
    }

    // MARK: Aufstellen

    private func place(_ q: FormPose, _ t: Double) {
        recent.append(q)
        if recent.count > 45 { recent.removeFirst() }
        guard wait == nil else { return }
        let s: FormSetup = gate.add(q, at: t)
        if s != step { step = s; stepAt = t }
        if s == .ready {
            if !voice.speaking { go() }
            return
        }
        // Erst sagen, wenn der Zustand kurz steht, und denselben Satz frühestens nach 7 Sekunden wieder
        guard t - stepAt > (s == .hold ? 0.25 : 0.9) else { return }
        if let l = told, l.what == s, t - l.at < 7 { return }
        if s == .hold, told?.what == .hold { return }
        if voice.say(Self.words(s, job)) { told = (s, t) }
    }

    static func words(_ s: FormSetup, _ j: FormJob) -> String {
        switch s {
        case .person: return "Stell dich ins Bild."
        case .closer: return "Komm etwas näher."
        case .back: return j.view == .lying ? "Geh etwas weiter weg." : "Geh einen Schritt zurück."
        case .turn: return j.view == .slant ? "Dreh dich schräg zur Seite." : "Dreh dich zur Seite."
        case .front: return j.view == .slant ? "Dreh dich etwas zu mir." : "Dreh dich zu mir."
        case .pose: return j.view != .lying ? "Stell dich aufrecht hin." : j.hold == .plank ? "Geh in den Unterarmstütz." : "Geh in den Liegestütz."
        case .hold, .ready: return j.view == .lying ? "Gut so." : "Gut so, bleib kurz stehen."
        }
    }

    private func go() {
        guard let c = camera else { return }
        c.lock(true)
        left = FormSide.left(recent)
        began = now; lastRep = now; seen = now
        if let k = job.kind { counter = FormCounter(k, left: left) }
        if let h = job.hold { hold = FormHold(h, cap: h == .balance ? 60 : 300) }
        if job.video {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(FormStore.temp + UUID().uuidString + ".mp4")
            video = u
            c.record(to: u)
        }
        phase = .running
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        voice.chime(up: true)
        let first: String? = job.hold == .balance ? "Heb ein Bein." : job.hold == .plank ? nil : "Los geht's."
        if let first { Task { try? await Task.sleep(for: .milliseconds(330)); if phase == .running, count == 0 { voice.say(first, now: true) } } }
    }

    // MARK: Während der Übung

    private func work(_ raw: FormPose, _ t: Double) {
        live.append(FormSample(t: t, q: raw))
        let q: FormPose = smooth.add(raw)
        if q.p.count >= 5 { seen = t; if hint != nil { hint = nil } }
        else if t - seen > 2 {
            if hint == nil { hint = "Geh wieder ganz ins Bild." }
            if t - warned > 7, let h = hint, voice.say(h) { warned = t }
        }
        if hold != nil { holdWork(q, t); return }
        if let r = counter?.add(q, at: t) { counted(r, t) }
        if count > 0, t - lastRep > job.quiet { finish() }
        if t - began > 240 { finish() }
    }

    private func counted(_ r: FormRep, _ t: Double) {
        lastRep = t
        fault = r.main
        if job.strict, r.faults.contains(.depth) {
            // Halbe zählen nicht mit
            if count - cued >= 1 { cued = count; voice.say("Tiefer, die zählt nicht.", now: true) }
            return
        }
        count += 1
        if r.clean { clean += 1 }
        var text: String = Self.number(count)
        if let f = r.main, !job.strict, count - cued >= 3 {
            cued = count
            text += ". " + FormWord.cue(f, job.kind ?? .squat)
        } else if let g = job.goal, g - count == 2, g >= 5 { text += ". Noch zwei." }
        voice.say(text, now: true)
        if job.ends, let g = job.goal, count >= g { finish() }
    }

    private static func number(_ n: Int) -> String { n == 1 ? "Eins" : FormWord.n(n, start: true) }

    private func holdWork(_ q: FormPose, _ t: Double) {
        guard var h = hold else { return }
        let e: FormHoldEvent = h.add(q, at: t)
        // Einbeinstand: beim zweiten Mal muss das andere Bein hoch
        if e == .start, let first = out.leftUp.first, h.leftUp == first {
            h.reset()
            hold = h
            if t - warned > 4, voice.say("Heb das andere Bein.") { warned = t }
            return
        }
        hold = h
        seconds = Int(h.seconds(at: t))
        switch e {
        case .start:
            spokenTen = 0
            voice.say("Die Zeit läuft.", now: true)
        case .warn: voice.say("Hüfte gerade halten.", now: true)
        case .stop:
            let s: Double = h.seconds(at: t)
            // Kurz gewackelt, bevor es losging: noch ein Versuch
            if s < 2 { hold?.reset(); seconds = 0; voice.say("Noch einmal."); return }
            out.seconds.append(s)
            out.leftUp.append(h.leftUp)
            voice.chime(up: false)
            if h.kind == .balance, out.seconds.count == 1 {
                hold = FormHold(.balance, cap: 60)
                seconds = 0
                Task { try? await Task.sleep(for: .milliseconds(400)); voice.say("\(Int(s)) Sekunden. Jetzt das andere Bein.", now: true) }
            } else { finish() }
        case .none:
            if seconds >= spokenTen + 10 { spokenTen = seconds / 10 * 10; voice.say("\(spokenTen)") }
            if h.began == nil, t - began > 40, out.seconds.isEmpty || t - began > 120 { finish() }
        }
    }

    // MARK: Fertig

    func finish() {
        guard phase == .running, let c = camera else { return }
        phase = .work
        if let h = hold, h.began != nil, h.ended == nil { out.seconds.append(h.seconds(at: now)); out.leftUp.append(h.leftUp) }
        voice.chime(up: false)
        out.left = left
        if !job.video {
            out.reps = counter?.reps ?? []
            let o = out
            Task { try? await Task.sleep(for: .milliseconds(600)); done(o) }
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            voice.say("Fertig. Ich sehe mir den Satz noch einmal an.", now: true)
            let start: Double? = await c.finish()
            c.stop()
            let shift: Double = start ?? began
            var l: [FormSample] = live.map { FormSample(t: $0.t - shift, q: $0.q) }.filter { $0.t >= 0 }
            if start != nil, let u = video {
                l = await FormCamera.fill(u, l, ratio: ratio, lying: job.view == .lying) { [weak self] p in Task { @MainActor in self?.progress = p } }
            }
            guard let k = job.kind else { return }
            let track = l
            let side: Bool = FormSide.left(track.map(\.q))
            let r: (reps: [FormRep], smooth: [FormSample]) = await Task.detached(priority: .userInitiated) {
                (FormCounter.all(track, k, left: side), FormMath.polish(track))
            }.value
            out.reps = r.reps
            out.left = side
            if start != nil, let u = video { out.clip = FormClip(url: u, track: FormTrack(l: r.smooth, ratio: ratio)) }
            if camera != nil { done(out) } else if let u = video { try? FileManager.default.removeItem(at: u) }
        }
    }
}
