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

    func start(hints: [String]) async {
        problem = nil
        let speech = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        guard speech, mic else { problem = "Erlaube Mikrofon und Spracherkennung in den Einstellungen, oder tippe den Text ein."; return }
        guard let rec = recognizer, rec.isAvailable else { problem = "Spracherkennung ist gerade nicht verfügbar. Tippe den Text ein."; return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { problem = "Das Mikrofon ist gerade belegt."; return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = Array(hints.prefix(80))
        request = req
        let input = audio.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
        audio.prepare()
        do { try audio.start() } catch { problem = "Das Mikrofon ließ sich nicht starten."; return }
        text = ""
        listening = true
        task = rec.recognitionTask(with: req) { [weak self] res, err in
            let t = res?.bestTranscription.formattedString
            let done = err != nil || (res?.isFinal ?? false)
            Task { @MainActor in
                guard let self else { return }
                if let t, !t.isEmpty { self.text = t }
                if done { self.stop() }
            }
        }
    }

    func stop() {
        guard listening else { return }
        listening = false
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

struct VoiceLogSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var rec = VoiceRecorder()
    @ObservedObject private var theme = GlowTheme.shared
    @State private var items: [VoiceItem] = []
    @State private var checked = false
    @State private var busy = false
    @State private var typing = false
    @State private var pulse = false
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                if checked { review } else { listen }
                Spacer(minLength: 16)
                footer
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Training eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { rec.stop(); dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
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

    // Zuhören: pulsierendes Mikrofon, Text wächst mit
    private var listen: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(theme.day.opacity(0.18))
                        .scaleEffect(rec.listening && pulse ? 1.25 : 1)
                    Image(systemName: rec.listening ? "waveform" : "mic.fill")
                        .font(.title2.weight(.semibold)).foregroundStyle(theme.day)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
                Text(rec.listening ? "Ich höre zu" : typing ? "Eintippen" : "Bereit")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            if typing || !rec.listening && rec.problem != nil {
                TextField("Bankdrücken 3 mal 8 mit 60 Kilo", text: $rec.text, axis: .vertical)
                    .font(.title3.weight(.semibold))
                    .focused($focus)
                    .lineLimit(2...5)
                    .onAppear { focus = true }
            } else {
                Text(rec.text.isEmpty ? "Sag zum Beispiel: Bankdrücken, 3 mal 8, mit 60 Kilo." : rec.text)
                    .font(.system(.title2, weight: .semibold))
                    .foregroundStyle(rec.text.isEmpty ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.smooth, value: rec.text)
            }
            if let p = rec.problem { Text(p).font(.footnote).foregroundStyle(.secondary) }
        }
        .onAppear {
            guard !still else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    // Prüfen: was die App verstanden hat
    private var review: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(rec.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
            if items.contains(where: { $0.ex != nil }) {
                VStack(spacing: 0) {
                    ForEach(items) { it in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(it.ex != nil ? it.name : "„\(it.said)“").font(.body.weight(.semibold))
                                Text(it.ex != nil ? it.text : "Nicht im Katalog gefunden").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                            }
                            Spacer()
                            Button { withAnimation(.smooth) { items.removeAll { $0.id == it.id } } } label: {
                                Image(systemName: "minus.circle").font(.title3).foregroundStyle(.secondary).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("\(it.name) entfernen")
                        }
                        .padding(.vertical, 6)
                        if it.id != items.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Text("Ich habe keine Übung erkannt. Sag den Namen der Übung, die Sätze und das Gewicht.")
                    .font(.body).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        if checked {
            let ok = items.filter { $0.ex != nil }
            VStack(spacing: 8) {
                if !ok.isEmpty {
                    Button(busy ? "Wird eingetragen …" : "Eintragen") { Task { await save(ok) } }
                        .buttonStyle(NowPrimaryStyle()).disabled(busy)
                }
                Button("Ändern") { checked = false; typing = true }
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
        } else {
            VStack(spacing: 8) {
                Button(busy ? "Wird erkannt …" : "Fertig") { rec.stop(); Task { await resolve() } }
                    .buttonStyle(NowPrimaryStyle())
                    .disabled(busy || rec.text.trimmingCharacters(in: .whitespaces).isEmpty)
                if !typing {
                    Button("Lieber tippen") { rec.stop(); typing = true }
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    Button("Sprechen") { typing = false; Task { await rec.start(hints: await hints()) } }
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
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
        let aiJS = ai.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        let out = await engine.json("voiceResolve(\(jsString(text)),\(aiJS))") as? [[String: Any]] ?? []
        items = out.map { o in
            VoiceItem(said: o["said"] as? String ?? "", ex: o["ex"] as? String, name: o["n"] as? String ?? "",
                      text: o["text"] as? String ?? "", raw: o)
        }
        withAnimation(.smooth) { checked = true; typing = false }
    }

    private func save(_ ok: [VoiceItem]) async {
        busy = true
        let list = ok.map { $0.raw }
        guard let d = try? JSONSerialization.data(withJSONObject: list), let js = String(data: d, encoding: .utf8) else { busy = false; return }
        let n = await engine.json("glowrepNative.voiceLog(\(js))") as? Int ?? 0
        busy = false
        UINotificationFeedbackGenerator().notificationOccurred(n > 0 ? .success : .error)
        if n > 0 { engine.dataRev += 1; dismiss() }
    }
}

// Mikrofon-Knopf neben „Satz fertig“
struct VoiceMicButton: View {
    @ObservedObject private var voice = VoiceLog.shared
    var body: some View {
        Button { voice.present(nil) } label: {
            Image(systemName: "mic.fill").font(.headline).frame(width: 30, height: 30)
        }
        .glowStyle(prominent: false, floating: true)
        .buttonBorderShape(.circle)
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
    }
}
