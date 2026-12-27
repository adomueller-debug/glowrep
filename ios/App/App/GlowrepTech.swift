import AVFoundation
import SwiftUI
import Vision

// MARK: - Bewegungscheck mit der Kamera (Jonas 2026-12-25, Entwürfe E15 und E16)
// Apples Körpererkennung (Vision) liest aus jedem Kamerabild nur Gelenkpunkte. Es wird kein Video aufgenommen oder gespeichert.
// Gerechnet wird in GlowrepTechMath.swift. Ergebnisse bleiben auf dem iPhone (UserDefaults), sie gehören nicht auf den Server.

extension TechMove {
    var picture: String { self == .squat ? "gobletsq" : self == .hinge ? "rdl" : "ytw" }
    var how: String {
        switch self {
        case .squat: return "Stell dich von vorn zur Kamera, Füße schulterbreit. Geh dreimal langsam so tief, wie es gut geht."
        case .hinge: return "Stell dich seitlich zur Kamera. Schieb die Hüfte dreimal nach hinten und neig den Oberkörper vor, die Knie bleiben fast gestreckt."
        case .reach: return "Stell dich seitlich zur Kamera, Arme hängen. Heb beide Arme dreimal gestreckt nach vorn und so weit über den Kopf, wie es geht."
        }
    }
}

@MainActor
final class TechStore: ObservableObject {
    static let shared = TechStore()
    private static let key = "glowrep.tech"
    @Published private(set) var last: [String: TechResult] = [:]
    init() {
        if let d = UserDefaults.standard.data(forKey: Self.key), let r = try? JSONDecoder().decode([String: TechResult].self, from: d) { last = r }
    }
    func save(_ r: TechResult) {
        last[r.move.rawValue] = r
        if let d = try? JSONEncoder().encode(last) { UserDefaults.standard.set(d, forKey: Self.key) }
    }
    // Zuerst, was noch fehlt, dann das älteste Ergebnis
    var next: TechMove {
        TechMove.allCases.first { last[$0.rawValue] == nil } ?? TechMove.allCases.min { (last[$0.rawValue]?.day ?? "") < (last[$1.rawValue]?.day ?? "") } ?? .squat
    }
}

// MARK: Zeile auf der Plan-Seite

struct TechCard: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = TechStore.shared
    @State private var open = false
    private var sub: String {
        let n: Int = store.last.count
        return n == 0 ? "Drei Bewegungen, nur mit der Kamera" : "\(n) von \(TechMove.allCases.count) Bewegungen geprüft"
    }
    var body: some View {
        LineCard { OpenRow(title: "Bewegungscheck", sub: sub, symbol: "figure.cross.training") { open = true } }
            .sheet(isPresented: $open) { NavigationStack { TechPage { open = false } }.environmentObject(engine) }
    }
}

// MARK: Übersicht

struct TechPage: View {
    let close: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = TechStore.shared
    @State private var run: TechMove?
    @State private var shown: TechResult?

    var body: some View {
        SettingsPage {
            PageSay(fact: "Wie gut sitzt deine Technik?", meaning: "Drei Bewegungen, drei Minuten, nur mit der Kamera.")
            RowCard(TechMove.allCases) { m in
                let r: TechResult? = store.last[m.rawValue]
                Button { if let r { shown = r } else { run = m } } label: {
                    HStack(spacing: 12) {
                        ExercisePicture(ex: m.picture)
                        LineRow(title: m.title, sub: r.map { "Zuletzt am \(TrendFmt.date($0.day, "d. MMMM"))" } ?? "Noch nie gemacht", chevron: true) {
                            if let r { Text(r.grade.word).foregroundStyle(Glow.sub).fixedSize() }
                        }
                    }
                }
                .buttonStyle(TilePress())
                .accessibilityHint(r == nil ? "Startet die Kamera" : "Zeigt das Ergebnis")
            }
            Button { run = store.next } label: { Label("Check starten", systemImage: "camera") }.buttonStyle(NowPrimaryStyle())
            SmallPrint("Die Kamera erkennt nur deine Gelenke. Es wird kein Video gespeichert, nichts verlässt das iPhone. Mach nur mit, was nicht weh tut. Der Check ersetzt keine Untersuchung.")
        }
        .toolbar { SheetClose(action: close) }
        .navigationDestination(item: $shown) { r in
            TechResultView(result: r) { m in
                shown = nil
                Task { try? await Task.sleep(for: .milliseconds(500)); run = m }
            }
        }
        .fullScreenCover(item: $run) { m in
            TechLive(move: m) { r in
                run = nil
                guard let r else { return }
                store.save(r)
                Task { try? await Task.sleep(for: .milliseconds(450)); shown = r }
            }
        }
    }
}

extension TechResult: Hashable, Identifiable {
    var id: String { move.rawValue + day }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: Ergebnis

struct TechResultView: View {
    let result: TechResult
    let start: (TechMove) -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = TechStore.shared
    @State private var trainings: [TrainCard] = []
    @State private var planned = ""

    private var other: TechMove? { TechMove.allCases.first { store.last[$0.rawValue] == nil } }

    var body: some View {
        SettingsPage {
            PageSay(fact: result.say.0, meaning: result.say.1)
            if let q = result.pose {
                VStack(alignment: .leading, spacing: 0) {
                    TechFigure(pose: q, weak: result.weak?.id)
                        .frame(maxWidth: .infinity).frame(height: 250)
                        .background(HomeTile.tray)
                        .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.move.title).font(.headline)
                        Text(result.move == .squat ? "Du am tiefsten Punkt, von vorn" : "Du am weitesten Punkt, von der Seite").font(.subheadline).foregroundStyle(Glow.sub)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
                }
                .modifier(TileBack(inset: 6))
                .accessibilityElement(children: .combine)
            }
            RowCard(result.items) { i in
                LineRow(title: i.name, sub: i.text) { Text(i.grade.word).foregroundStyle(i.grade == .good ? Glow.sub : Color.primary).fixedSize() }
                    .accessibilityElement(children: .combine)
            }
            if let h = result.help {
                NoteTile(title: "Das hilft", text: h.text)
                if !planned.isEmpty {
                    Label(planned, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                } else if !trainings.isEmpty {
                    Menu {
                        ForEach(trainings) { t in Button(t.title) { Task { await plan(h, t) } } }
                    } label: {
                        Text("\(h.name) einplanen").font(.headline).foregroundStyle(Glow.ink).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(HomeTile.button, in: Capsule()).contentShape(Capsule())
                    }
                    .accessibilityHint("Wähle das Training")
                }
            }
            if let o = other { Button("Weiter mit \(o.title)") { start(o) }.buttonStyle(NowPrimaryStyle()) }
            Button("Noch einmal prüfen") { start(result.move) }.buttonStyle(PlainLinkStyle())
            SmallPrint("Gemessen aus drei Wiederholungen. Die Kamera sieht nur eine Seite, kleine Abweichungen sind normal.")
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: "\(result.move.title) im Bewegungscheck: \(result.say.0) \(result.say.1)") { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Ergebnis teilen")
            }
        }
        .task {
            var seen: Set<String> = []
            trainings = TrainCard.parse(await engine.json("GW_TRAIN.list()")).filter { seen.insert($0.key).inserted }
        }
    }

    private func plan(_ h: (text: String, ex: String, name: String), _ t: TrainCard) async {
        let js: String = "(function(){var k=\(jsString(t.key)),e=\(jsString(h.ex));if(((DAYS[k]||{}).items||[]).some(function(i){return i.ex===e;}))return 'da';return GW_EDIT.add(k,e)?'ok':'';})()"
        let r: String = await engine.json(js) as? String ?? ""
        withAnimation(GlowMotion.swap) {
            planned = r == "ok" ? "\(h.name) steht jetzt in \(t.title)." : r == "da" ? "\(h.name) steht schon in \(t.title)." : "Das hat gerade nicht geklappt."
        }
    }
}

// Strichfigur aus den Gelenkpunkten, der auffällige Punkt bekommt einen Ring
struct TechFigure: View {
    let pose: TechPose
    var weak: String?
    var color: Color = Glow.ink

    static let bones: [(TechJoint, TechJoint)] = [(.lSho, .rSho), (.lSho, .lHip), (.rSho, .rHip), (.lHip, .rHip), (.lHip, .lKnee), (.rHip, .rKnee), (.lKnee, .lAnk), (.rKnee, .rAnk),
                                                  (.lSho, .lElb), (.rSho, .rElb), (.lElb, .lWri), (.rElb, .rWri)]
    private var ring: [TechJoint] {
        switch weak {
        case "kneeL": return [.lKnee]
        case "kneeR": return [.rKnee]
        case "depth", "back": return [.lHip, .rHip]
        case "bend": return [.lKnee, .rKnee]
        case "elbow": return [.lElb, .rElb]
        case "arms": return [.lWri, .rWri]
        case "trunk", "lean": return [.lSho, .rSho]
        default: return []
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let v = Array(pose.p.values)
            guard let x0 = v.map(\.x).min(), let x1 = v.map(\.x).max(), let y0 = v.map(\.y).min(), let y1 = v.map(\.y).max() else { return }
            let k: Double = min(Double(size.width) * 0.7 / max(x1 - x0, 0.05), Double(size.height) * 0.72 / max(y1 - y0, 0.05))
            let mx: Double = (x0 + x1) / 2, my: Double = (y0 + y1) / 2
            func at(_ q: TechPoint) -> CGPoint { CGPoint(x: Double(size.width) / 2 + (q.x - mx) * k, y: Double(size.height) * 0.55 - (q.y - my) * k) }
            for (a, b) in Self.bones {
                guard let p = pose.p[a], let q = pose.p[b] else { continue }
                var l = Path()
                l.move(to: at(p)); l.addLine(to: at(q))
                ctx.stroke(l, with: .color(color), style: StrokeStyle(lineWidth: 9, lineCap: .round))
            }
            if let s = pose.mid(.lSho, .rSho), let h = pose.mid(.lHip, .rHip) {
                // Kopf in Verlängerung des Rumpfs
                let d: Double = max(0.01, TechMath.dist(s, h)), c = at(TechPoint(x: s.x + (s.x - h.x) / d * d * 0.42, y: s.y + (s.y - h.y) / d * d * 0.42)), r: Double = max(9, d * k * 0.17)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(color))
            }
            for j in ring {
                guard let p = pose.p[j] else { continue }
                let c = at(p)
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 17, y: c.y - 17, width: 34, height: 34)), with: .color(.primary), lineWidth: 2.5)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Kamera

// Liest Bilder auf einer eigenen Warteschlange und gibt nur Punkte weiter
final class TechCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "celado.technik")
    private let request = VNDetectHumanBodyPoseRequest()
    // Punkte, Zeit des Bildes in Sekunden, Breite zu Höhe des Bildes
    private let onPose: @Sendable (TechPose, Double, Double) -> Void
    private var skip = false
    private var turn: AVCaptureDevice.RotationCoordinator?
    private var turning: NSKeyValueObservation?

    init(onPose: @escaping @Sendable (TechPose, Double, Double) -> Void) {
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

    private func setup() -> Bool {
        if !session.inputs.isEmpty { return true }
        // Frontkamera: Man sieht sich selbst und die Anleitung
        guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: cam) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(out) else { return false }
        session.addOutput(out)
        if let c = out.connection(with: .video) {
            // Nicht spiegeln, sonst vertauscht die Erkennung links und rechts
            if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = false }
        }
        // Den Winkel nie fest vorgeben: Beim iPhone 17 sitzt der vordere Sensor anders (0 statt 90 Grad), sonst liegt der Mensch im Bild
        let r = AVCaptureDevice.RotationCoordinator(device: cam, previewLayer: nil)
        turn = r
        turning = r.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] r, _ in
            let a: CGFloat = r.videoRotationAngleForHorizonLevelCapture
            self?.queue.async {
                guard let c = self?.session.outputs.first?.connection(with: .video), c.isVideoRotationAngleSupported(a) else { return }
                c.videoRotationAngle = a
            }
        }
        return true
    }

    private static let map: [(VNHumanBodyPoseObservation.JointName, TechJoint)] = [
        (.leftShoulder, .lSho), (.rightShoulder, .rSho), (.leftElbow, .lElb), (.rightElbow, .rElb), (.leftWrist, .lWri), (.rightWrist, .rWri),
        (.leftHip, .lHip), (.rightHip, .rHip), (.leftKnee, .lKnee), (.rightKnee, .rKnee), (.leftAnkle, .lAnk), (.rightAnkle, .rAnk),
    ]

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        skip.toggle()
        guard !skip, let px = CMSampleBufferGetImageBuffer(buffer) else { return }
        let ratio: Double = Double(CVPixelBufferGetWidth(px)) / Double(max(1, CVPixelBufferGetHeight(px)))
        try? VNImageRequestHandler(cvPixelBuffer: px, orientation: .up).perform([request])
        var q = TechPose()
        // Bei mehreren Leuten im Bild zählt die größte Person
        let all: [[VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]] = (request.results ?? []).compactMap { try? $0.recognizedPoints(.all) }
        func height(_ p: [VNHumanBodyPoseObservation.JointName: VNRecognizedPoint]) -> CGFloat {
            let y: [CGFloat] = p.values.filter { $0.confidence > 0.3 }.map(\.location.y)
            return (y.max() ?? 0) - (y.min() ?? 0)
        }
        if let p = all.max(by: { height($0) < height($1) }) {
            for (n, j) in Self.map { if let v = p[n], v.confidence > 0.3 { q.p[j] = TechPoint(x: Double(v.location.x) * ratio, y: Double(v.location.y)) } }
        }
        onPose(q, CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(buffer)), ratio)
    }
}

struct TechPreview: UIViewRepresentable {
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

@MainActor
final class TechRun: ObservableObject {
    enum Phase { case ask, denied, missing, looking, moving }
    @Published var phase: Phase = .ask
    @Published var pose = TechPose()
    @Published var reps = 0
    let move: TechMove
    private var counter: TechCounter
    @Published var ratio: Double = 9.0 / 16
    @Published var hint: String?                 // was im Bild fehlt, nil: alles gut
    private var good: Double?                    // zuletzt ganz im Bild
    private var warned: Double = 0
    private var camera: TechCamera?
    private let speaker = AVSpeechSynthesizer()
    var session: AVCaptureSession? { camera?.session }
    var finished: (TechResult) -> Void = { _ in }

    init(_ m: TechMove) { move = m; counter = TechCounter(m) }

    func begin() async {
        guard camera == nil else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: break
        case .notDetermined: if !(await AVCaptureDevice.requestAccess(for: .video)) { phase = .denied; return }
        default: phase = .denied; return
        }
        let c = TechCamera { [weak self] q, t, r in Task { @MainActor in self?.take(q, t, r) } }
        guard await c.start() else { phase = .missing; return }
        camera = c
        // Das iPhone steht weit weg: Ansagen sollen auch bei Stummschaltung zu hören sein, Musik wird nur leiser
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        phase = .looking
        UIApplication.shared.isIdleTimerDisabled = true
        say(move.how)
    }

    func end() {
        guard let c = camera else { return }
        c.stop()
        camera = nil
        UIApplication.shared.isIdleTimerDisabled = false
        speaker.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func take(_ q: TechPose, _ t: Double, _ r: Double) {
        guard camera != nil, !counter.done else { return }
        pose = q
        if abs(r - ratio) > 0.01 { ratio = r }
        watch(q, t)
        // Erst die Anleitung zu Ende sprechen, dann loslegen
        if phase == .looking, speaker.isSpeaking { return }
        switch counter.add(q, at: t) {
        case .none: return
        case .ready:
            phase = .moving
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            say("Ich sehe dich. Los.")
            return
        case .rep: break
        }
        reps = counter.reps.count
        say(["Eins", "Zwei", "Drei"][min(2, reps - 1)])
        guard counter.done else { return }
        let r = TechResult(move: move, day: GlowrepShared.day(Date()), items: counter.items, pose: counter.reps.last)
        let go = finished
        Task { try? await Task.sleep(for: .milliseconds(900)); end(); go(r) }
    }

    // Fehlt länger als 1,5 Sekunden etwas im Bild, steht da, was. Gesagt wird es höchstens alle 6 Sekunden
    private func watch(_ q: TechPose, _ t: Double) {
        guard let m = move.missing(q) else {
            good = t
            if hint != nil { hint = nil }
            return
        }
        guard let g = good else { good = t; return }
        guard t - g > 1.5 else { return }
        if hint != m { hint = m }
        if !speaker.isSpeaking, t - warned > 6 { warned = t; say(m) }
    }

    private func say(_ t: String) {
        guard UserDefaults.standard.object(forKey: "glowrep.formcheck.voice") as? Bool ?? true else { return }
        speaker.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: t)
        u.voice = AVSpeechSynthesisVoice(language: "de-DE")
        speaker.speak(u)
    }
}

struct TechLive: View {
    let move: TechMove
    let done: (TechResult?) -> Void
    @StateObject private var run: TechRun

    init(move: TechMove, done: @escaping (TechResult?) -> Void) {
        self.move = move
        self.done = done
        _run = StateObject(wrappedValue: TechRun(move))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: say.0, meaning: say.1, size: 22)
                switch run.phase {
                case .looking, .moving: live
                case .denied:
                    Button("iPhone-Einstellungen öffnen") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(NowPrimaryStyle())
                    Spacer(minLength: 0)
                case .ask, .missing: Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(move.title).inlineBar()
            .toolbar { SheetClose { run.end(); done(nil) } }
        }
        .task {
            run.finished = { r in done(r) }
            await run.begin()
        }
        .onDisappear { run.end() }
    }

    private var say: (String, String) {
        switch run.phase {
        case .ask: return ("Einen Moment.", "Die Kamera startet.")
        case .denied: return ("Die Kamera ist aus.", "Erlaube sie in den iPhone-Einstellungen, dann kann celado deine Bewegung ansehen.")
        case .missing: return ("Keine Kamera gefunden.", "Der Bewegungscheck braucht die Frontkamera.")
        case .looking: return ("Stell das iPhone hochkant hin.", move.how)
        case .moving: return (run.reps == 0 ? "Los." : "\(run.reps) von \(TechCounter.goal).", move == .squat ? "Langsam und so tief, wie es gut geht." : "Langsam und so weit, wie es gut geht.")
        }
    }

    private var status: String {
        if let h = run.hint { return h }
        return run.phase == .looking ? (run.pose.p.isEmpty ? "Geh zurück, bis du von Kopf bis Fuß im Bild bist." : "Bleib kurz ruhig stehen.") : "\(run.reps) von \(TechCounter.goal)"
    }

    private var live: some View {
        GeometryReader { g in
            // Bild in seinem Seitenverhältnis einpassen, damit die Punkte genau auf dem Körper liegen
            let k = CGFloat(max(0.3, run.ratio)), h: CGFloat = min(g.size.height, g.size.width / k), w: CGFloat = h * k
            ZStack(alignment: .bottom) {
                if let s = run.session { TechPreview(session: s) }
                Canvas { ctx, size in
                    // Vorschau ist gespiegelt wie ein Spiegel, die Punkte sind es nicht
                    func at(_ p: TechPoint) -> CGPoint { CGPoint(x: size.width - p.x * size.height, y: size.height * (1 - p.y)) }
                    for (a, b) in TechFigure.bones {
                        guard let p = run.pose.p[a], let q = run.pose.p[b] else { continue }
                        var l = Path()
                        l.move(to: at(p)); l.addLine(to: at(q))
                        ctx.stroke(l, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    }
                }
                Text(status)
                    .font(run.phase == .looking || run.hint != nil ? .body.weight(.semibold) : .title.weight(.semibold)).monospacedDigit()
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                    .padding(14)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}
