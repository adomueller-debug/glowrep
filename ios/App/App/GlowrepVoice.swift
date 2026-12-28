import AVFoundation
import AppIntents
import Speech
import SwiftUI

// MARK: - Training per Sprache und Siri (Jonas 2026-12-15)
// Mikrofon im laufenden Training oder „Hey Siri, trag in celado ein“. Die Spracherkennung läuft auf dem iPhone
// (wenn möglich ohne Server), Apples Modell oder die Wort-Erkennung macht daraus Sätze, die App zeigt vor dem
// Speichern, was sie verstanden hat. Eingetragen wird wie ein Satz von der Uhr (glowrepNative.voiceLog).

@MainActor
final class VoiceLog: ObservableObject {
    static let shared = VoiceLog()
    @Published var open = false
    var preset: String?

    // Von Siri: Text schon da, App zeigt gleich die Prüfung
    func present(_ text: String?) {
        preset = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        open = true
    }
}

struct VoiceItem: Identifiable, Equatable {
    let id = UUID()
    var said: String
    var ex: String?
    var name: String
    var text: String
    var raw: [String: Any]
    static func == (a: VoiceItem, b: VoiceItem) -> Bool { a.id == b.id }
}

@MainActor
final class VoiceRecorder: ObservableObject {
    @Published var text = ""
    @Published var listening = false
    @Published var problem: String?
    private let audio = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))

    private var modern: AnyObject?   // ModernSpeech (iOS 26), sonst alte Erkennung

    func start(hints: [String]) async {
        problem = nil
        let mic = await AVAudioApplication.requestRecordPermission()
        guard mic else { problem = "Erlaube das Mikrofon in den Einstellungen, oder tippe den Text ein."; return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { problem = "Das Mikrofon ist gerade belegt."; return }
        // iOS 26: Apples neue Spracherkennung (SpeechAnalyzer), ganz auf dem iPhone, schneller und genauer.
        // Ist das deutsche Modell noch nicht geladen, lädt es im Hintergrund und diesmal hört die alte Erkennung zu.
        if #available(iOS 26.0, *) {
            if await ModernSpeech.ready() {
                let m = ModernSpeech()
                text = ""
                listening = true
                if await m.start(onText: { [weak self] t in if !t.isEmpty { self?.text = t } },
                                 onEnd: { [weak self] in self?.stop() }) {
                    modern = m
                    return
                }
                listening = false
            }
        }
        let speech = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard speech else { problem = "Erlaube Mikrofon und Spracherkennung in den Einstellungen, oder tippe den Text ein."; return }
        guard let rec = recognizer, rec.isAvailable else { problem = "Spracherkennung ist gerade nicht verfügbar. Tippe den Text ein."; return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = Array(hints.prefix(80))
        request = req
        let input = audio.inputNode
        input.removeTap(onBus: 0)
        Self.installTap(input, req)
        audio.prepare()
        do { try audio.start() } catch { problem = "Das Mikrofon ließ sich nicht starten."; return }
        text = ""
        listening = true
        task = Self.recognize(rec, req) { [weak self] t, done in
            guard let self else { return }
            if let t, !t.isEmpty { self.text = t }
            if done { self.stop() }
        }
    }

    // Audio- und Erkennungs-Callbacks laufen auf fremden Threads. Als nonisolated static gebaut, damit sie
    // nicht den Main Actor erben (im Swift-6-Modus würde das zur Laufzeit abstürzen), wie bei ModernSpeech.
    nonisolated private static func installTap(_ input: AVAudioInputNode, _ req: SFSpeechAudioBufferRecognitionRequest) {
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
    }

    nonisolated private static func recognize(_ rec: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest,
                                              _ update: @escaping @MainActor (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        rec.recognitionTask(with: req) { res, err in
            let t = res?.bestTranscription.formattedString
            let done = err != nil || (res?.isFinal ?? false)
            Task { @MainActor in update(t, done) }
        }
    }

    func stop() {
        guard listening else { return }
        listening = false
        if #available(iOS 26.0, *), let m = modern as? ModernSpeech {
            modern = nil
            m.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - Neue Spracherkennung (iOS 26, SpeechAnalyzer + SpeechTranscriber)
// Mikrofon → Format des Modells umwandeln → Analyzer. Ergebnisse kommen vorläufig (wachsen mit) und endgültig.
@available(iOS 26.0, *)
@MainActor
final class ModernSpeech {
    nonisolated static let locale = Locale(identifier: "de-DE")
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var cont: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?

    // Deutsch vorhanden und Modell geladen? Sonst Download anstoßen und false (dann alte Erkennung)
    static func ready() async -> Bool {
        let want = locale.identifier(.bcp47)
        guard await SpeechTranscriber.supportedLocales.contains(where: { $0.identifier(.bcp47) == want }) else { return false }
        if await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == want }) { return true }
        Task.detached {
            let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
            if let req = try? await AssetInventory.assetInstallationRequest(supporting: [t]) { try? await req.downloadAndInstall() }
        }
        return false
    }

    func start(onText: @escaping (String) -> Void, onEnd: @escaping () -> Void) async -> Bool {
        let transcriber = SpeechTranscriber(locale: Self.locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return false }
        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        do { try await analyzer.start(inputSequence: stream) } catch { return false }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: input.outputFormat(forBus: 0), block: Self.tap(to: format, cont: cont))
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            cont.finish()
            await analyzer.cancelAndFinishNow()
            return false
        }
        self.analyzer = analyzer
        self.cont = cont
        results = Task { @MainActor in
            var done = ""
            do {
                for try await r in transcriber.results {
                    let t = String(r.text.characters)
                    if r.isFinal { done += t; onText(done) } else { onText(done + t) }
                }
            } catch {
                print("celado Sprache:", error)
            }
            onEnd()
        }
        return true
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        cont?.finish()
        cont = nil
        if let a = analyzer {
            analyzer = nil
            Task { try? await a.finalizeAndFinishThroughEndOfInput() }
        }
    }

    // Läuft im Audio-Thread: Puffer ins Format des Modells bringen und weiterreichen
    private final class Box: @unchecked Sendable { var conv: AVAudioConverter? }
    nonisolated private static func tap(to format: AVAudioFormat, cont: AsyncStream<AnalyzerInput>.Continuation) -> AVAudioNodeTapBlock {
        let box = Box()
        return { buf, _ in
            guard let out = convert(buf, to: format, box: box) else { return }
            cont.yield(AnalyzerInput(buffer: out))
        }
    }

    nonisolated private static func convert(_ buf: AVAudioPCMBuffer, to fmt: AVAudioFormat, box: Box) -> AVAudioPCMBuffer? {
        if buf.format == fmt { return buf }
        if box.conv == nil { box.conv = AVAudioConverter(from: buf.format, to: fmt) }
        guard let conv = box.conv else { return nil }
        let cap = AVAudioFrameCount((Double(buf.frameLength) * fmt.sampleRate / buf.format.sampleRate).rounded(.up)) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: cap) else { return nil }
        var fed = false
        var err: NSError?
        let st = conv.convert(to: out, error: &err) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return buf
        }
        return st == .error || out.frameLength == 0 ? nil : out
    }
}

struct VoiceLogSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @StateObject private var rec = VoiceRecorder()
    @State private var items: [VoiceItem] = []
    @State private var checked = false
    @State private var busy = false
    @State private var typing = false
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if checked { review } else { listen }
                }
                .padding(.horizontal, 16).padding(.bottom, 12)
                .readableWidth()
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Glow.bg.ignoresSafeArea())
            .inlineBar()
            .toolbar { SheetClose { rec.stop(); dismiss() } }
            .safeAreaInset(edge: .bottom) { footer.padding(.horizontal, 16).padding(.bottom, 8).background(Glow.bg) }
        }
        .presentationDetents([.medium, .large])
        .task {
            CeladoAI.warm()
            if let p = VoiceLog.shared.preset, !p.isEmpty {
                VoiceLog.shared.preset = nil
                rec.text = p
                await resolve()
            } else {
                await rec.start(hints: await hints())
            }
        }
        .onDisappear { rec.stop() }
    }

    // Zuhören: der Text wächst als Satz mit, darunter die Stimme als Striche
    @ViewBuilder private var listen: some View {
        let tippen: Bool = typing || !rec.listening && rec.problem != nil
        PageSay(fact: tippen ? "Was hast du gemacht?" : rec.text.isEmpty ? (rec.listening ? "Ich höre zu." : "Bereit.") : rec.text,
                meaning: tippen || rec.text.isEmpty ? "Zum Beispiel: Bankdrücken 3 mal 8 mit 60 Kilo." : "")
            .animation(GlowMotion.swap, value: rec.text)
        if tippen {
            TextField("Übung, Sätze, Gewicht", text: $rec.text, axis: .vertical)
                .font(.title3)
                .focused($focus)
                .lineLimit(2...5)
                .modifier(TileBack())
                .onAppear { focus = true }
        } else {
            VoiceWave(on: rec.listening).modifier(TileBack())
        }
        if let p = rec.problem { SmallPrint(p) }
    }

    // Prüfen: was die App verstanden hat
    @ViewBuilder private var review: some View {
        let ok = items.filter { $0.ex != nil }
        if ok.isEmpty {
            PageSay(fact: "Das habe ich nicht verstanden.", meaning: "Sag den Namen der Übung, die Sätze und das Gewicht.")
        } else {
            PageSay(fact: ok.count == 1 ? "\(ok[0].name)." : "\(CountWord.of(ok.count, start: true)) Übungen verstanden.", meaning: "Soll ich das eintragen?")
        }
        if !items.isEmpty {
            RowCard(items) { it in
                HStack(spacing: 12) {
                    ExercisePicture(ex: it.ex ?? "")
                    LineRow(title: it.ex != nil ? it.name : "„\(it.said)“", sub: it.ex != nil ? it.text : "Nicht im Katalog gefunden") {
                        Button { withAnimation(GlowMotion.swap) { items.removeAll { $0.id == it.id } } } label: {
                            Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Glow.sub).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(it.name) entfernen")
                    }
                }
            }
        }
        SmallPrint("Verstanden: „\(rec.text)“")
    }

    @ViewBuilder private var footer: some View {
        if checked {
            let ok = items.filter { $0.ex != nil }
            VStack(spacing: 2) {
                if !ok.isEmpty {
                    Button(busy ? "Einen Moment" : "Eintragen") { Task { await save(ok) } }
                        .buttonStyle(NowPrimaryStyle()).disabled(busy)
                }
                Button("Noch einmal sagen") { checked = false; typing = false; Task { await rec.start(hints: await hints()) } }.buttonStyle(PlainLinkStyle())
                Button("Text ändern") { checked = false; typing = true }
                    .buttonStyle(PlainLinkStyle())
            }
        } else {
            VStack(spacing: 2) {
                Button(busy ? "Einen Moment" : "Fertig") { rec.stop(); Task { await resolve() } }
                    .buttonStyle(NowPrimaryStyle())
                    .disabled(busy || rec.text.trimmingCharacters(in: .whitespaces).isEmpty)
                if !typing {
                    Button("Lieber tippen") { rec.stop(); typing = true }
                        .buttonStyle(PlainLinkStyle())
                } else {
                    Button("Sprechen") { typing = false; Task { await rec.start(hints: await hints()) } }
                        .buttonStyle(PlainLinkStyle())
                }
            }
        }
    }

    // Übungsnamen von heute helfen der Spracherkennung (Fachwörter wie „Rumänisches Kreuzheben“)
    private func hints() async -> [String] {
        await engine.json("(function(){var td=today(),k=dayKeyFor(td);return k in DAYS?dayItems(k,td).map(function(_,i){var it=itemFor(k,i,td);return it&&EX[it.ex]?EX[it.ex].n:null;}).filter(Boolean):[];})()") as? [String] ?? []
    }

    private func resolve() async {
        let text = rec.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        busy = true
        defer { busy = false }
        let ai = await CeladoAI.voice(text)
        let aiJS = ai.flatMap { safeJSONData($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        let out = await engine.json("voiceResolve(\(jsString(text)),\(aiJS))") as? [[String: Any]] ?? []
        items = out.map { o in
            VoiceItem(said: o["said"] as? String ?? "", ex: o["ex"] as? String, name: o["n"] as? String ?? "",
                      text: o["text"] as? String ?? "", raw: o)
        }
        withAnimation(GlowMotion.swap) { checked = true; typing = false }
    }

    private func save(_ ok: [VoiceItem]) async {
        busy = true
        let list = ok.map { $0.raw }
        guard let d = safeJSONData(list), let js = String(data: d, encoding: .utf8) else { busy = false; return }
        let n = await engine.json("glowrepNative.voiceLog(\(js))") as? Int ?? 0
        busy = false
        UINotificationFeedbackGenerator().notificationOccurred(n > 0 ? .success : .error)
        if n > 0 { engine.dataRev += 1; dismiss() }
    }
}

// Stimme als Striche: ruhig, solange niemand zuhört. „Bewegung reduzieren“: stehendes Bild.
struct VoiceWave: View {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !on || still)) { ctx in
            let t: Double = ctx.date.timeIntervalSinceReferenceDate
            Canvas { c, size in
                let step: CGFloat = 7
                let n = Int(size.width / step)
                for i in 0..<n {
                    let x: CGFloat = (CGFloat(i) + 0.5) * step
                    let a: Double = sin(Double(i) * 0.55 + t * 5), b: Double = sin(Double(i) * 0.21 - t * 2.3)
                    let h: CGFloat = on ? 8 + CGFloat(abs(a * b)) * (size.height - 8) : 8
                    let r = CGRect(x: x - 1.5, y: (size.height - h) / 2, width: 3, height: h)
                    c.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(on ? Glow.ink : HomeTile.track))
                }
            }
        }
        .frame(height: 88)
        .accessibilityHidden(true)
    }
}

// Mikrofon-Knopf neben „Satz fertig“
struct VoiceMicButton: View {
    @ObservedObject private var voice = VoiceLog.shared
    var body: some View {
        Button { voice.present(nil) } label: {
            Image(systemName: "mic").font(.system(size: 20, weight: .semibold)).foregroundStyle(Glow.ink).frame(width: 54, height: 54)
                .background(HomeTile.button, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(TilePress())
        .accessibilityLabel("Training per Sprache eintragen")
    }
}

// MARK: - Siri und Kurzbefehle: „Trag in celado ein“

struct LogTrainingIntent: AppIntent {
    static let title: LocalizedStringResource = "Training eintragen"
    static let openAppWhenRun = true

    @Parameter(title: "Was hast du gemacht?", requestValueDialog: "Was hast du gemacht?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceLog.shared.present(text)
        return .result()
    }
}

struct CeladoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogTrainingIntent(),
                    phrases: ["Trag in \(.applicationName) ein", "Training in \(.applicationName) eintragen", "\(.applicationName) Satz eintragen"],
                    shortTitle: "Training eintragen",
                    systemImageName: "mic.fill")
        AppShortcut(intent: StartTrainingIntent(),
                    phrases: ["Starte mein Training in \(.applicationName)", "\(.applicationName) Training starten", "Training mit \(.applicationName) starten"],
                    shortTitle: "Training starten",
                    systemImageName: "figure.strengthtraining.traditional")
        AppShortcut(intent: TodayIntent(),
                    phrases: ["Was steht heute in \(.applicationName) an", "\(.applicationName) heute", "Welches Training habe ich heute in \(.applicationName)"],
                    shortTitle: "Heute",
                    systemImageName: "calendar")
        AppShortcut(intent: AskCeladoIntent(),
                    phrases: ["Frag \(.applicationName)", "Frage an \(.applicationName)"],
                    shortTitle: "Frag celado",
                    systemImageName: "sparkles")
        AppShortcut(intent: ReportPainIntent(),
                    phrases: ["Etwas tut weh in \(.applicationName)", "Beschwerden in \(.applicationName) eintragen"],
                    shortTitle: "Etwas tut weh",
                    systemImageName: "bandage")
        AppShortcut(intent: OpenExerciseIntent(),
                    phrases: ["Zeig \(\.$target) in \(.applicationName)", "\(.applicationName) Verlauf \(\.$target)"],
                    shortTitle: "Übung öffnen",
                    systemImageName: "chart.line.uptrend.xyaxis")
    }
}
