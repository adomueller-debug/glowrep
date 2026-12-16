import SwiftUI

// MARK: - Beschwerden in eigenen Worten (Jonas 2026-12-15)
// „Schulter zwickt beim Drücken“ → erkannter Bereich, Reha-Übungen dafür, schonendere Varianten für heute.
// Nur Vorschläge: Reha-Bereich und Tausch werden erst nach einem Tipp übernommen. Bei Warnzeichen
// (Unfall, Schwellung, Taubheit …) steht der Hinweis zum Abklären ganz oben. Keine Diagnose.

struct PainResult {
    struct Reha: Identifiable { let id = UUID(); let name: String; let dose: String }
    struct Area: Identifiable { let id: String; let title: String; var on: Bool; let reha: [Reha] }
    struct Load: Identifiable { let id: Int; let ex: String; let name: String; let alt: String?; let altName: String?; let slot: Bool }
    var red = false
    var note = ""
    var areas: [Area] = []
    var load: [Load] = []
}

struct PainSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @StateObject private var rec = VoiceRecorder()
    @State private var text = ""
    @State private var result: PainResult?
    @State private var busy = false
    @State private var swapped: Set<Int> = []
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let r = result { output(r) } else { input }
                }
                .padding(20)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Beschwerden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(result == nil ? "Abbrechen" : "Fertig") { rec.stop(); dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if result == nil {
                    Button(busy ? "Wird geprüft …" : "Prüfen") { rec.stop(); Task { await check() } }
                        .buttonStyle(NowPrimaryStyle())
                        .disabled(busy || current.isEmpty)
                        .padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
        }
        .onAppear { CeladoAI.warm() }
        .onDisappear { rec.stop() }
    }

    private var current: String { (rec.listening ? rec.text : text).trimmingCharacters(in: .whitespacesAndNewlines) }

    private var input: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Was tut weh?").font(.system(.title, weight: .semibold))
            Text("Beschreib es in deinen Worten, zum Beispiel „Schulter zwickt beim Drücken“ oder „unterer Rücken seit dem Kreuzheben“.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                TextField("Beschreibung", text: rec.listening ? $rec.text : $text, axis: .vertical)
                    .font(.title3)
                    .lineLimit(3...6)
                    .focused($focus)
                    .padding(14)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button {
                    if rec.listening { rec.stop(); text = rec.text } else { focus = false; Task { await rec.start(hints: []) } }
                } label: {
                    Image(systemName: rec.listening ? "stop.fill" : "mic.fill").font(.headline).frame(width: 30, height: 30)
                }
                .glowStyle(prominent: rec.listening)
                .buttonBorderShape(.circle)
                .accessibilityLabel(rec.listening ? "Aufnahme beenden" : "Sprechen")
            }
            if let p = rec.problem { Text(p).font(.footnote).foregroundStyle(.secondary) }
        }
        .onAppear { focus = true }
        .onChange(of: rec.listening) { _, on in if !on && !rec.text.isEmpty { text = rec.text } }
    }

    @ViewBuilder private func output(_ r: PainResult) -> some View {
        if r.red {
            Label {
                Text("Das klingt nach etwas, das du erst ärztlich oder physiotherapeutisch abklären lassen solltest. Bis dahin diesen Bereich nicht belasten.")
                    .font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        if r.areas.isEmpty {
            Text("Ich konnte keinen Bereich zuordnen.").font(.system(.title2, weight: .semibold))
            Text("Nenn den Körperteil, zum Beispiel Schulter, Knie oder unterer Rücken.").foregroundStyle(.secondary)
            Button("Neu beschreiben") { result = nil }.font(.headline)
        }
        ForEach(r.areas) { a in
            VStack(alignment: .leading, spacing: 10) {
                Text(a.title).font(.system(.title2, weight: .semibold))
                if !a.reha.isEmpty {
                    Text("Reha-Übungen dafür").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(a.reha) { x in
                            HStack(alignment: .firstTextBaseline) {
                                Text(x.name)
                                Spacer()
                                Text(x.dose).foregroundStyle(.secondary).font(.subheadline)
                            }
                        }
                    }
                }
                if a.on {
                    Label("Ist schon in deiner Reha", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                } else if !r.red {
                    Button("Zur Reha hinzufügen") { add(a.id) }
                        .buttonStyle(NowPrimaryStyle())
                }
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        if !r.load.isEmpty && !r.red {
            VStack(alignment: .leading, spacing: 10) {
                Text("Heute schonender").font(.system(.title3, weight: .semibold))
                Text("Diese Übungen belasten den Bereich. Eine geführte Variante ist meist angenehmer.").font(.subheadline).foregroundStyle(.secondary)
                ForEach(r.load) { l in
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.name).font(.body.weight(.semibold))
                            if let a = l.altName { Text("statt dessen \(a)").font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if swapped.contains(l.id) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3).accessibilityLabel("Getauscht")
                        } else if let alt = l.alt, l.slot {
                            Button("Tauschen") { swap(l.id, alt) }.font(.subheadline.weight(.semibold)).glowStyle(prominent: false).buttonBorderShape(.capsule)
                        }
                    }
                }
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        Text(r.note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func check() async {
        let t = current
        guard !t.isEmpty else { return }
        text = t
        busy = true
        defer { busy = false }
        let areas = await engine.json("painAreas()") as? [[String]] ?? []
        let ai = await CeladoAI.pain(t, areas: areas)
        let aiJS = ai.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        guard let o = await engine.json("painResolve(\(jsString(t)),\(aiJS))") as? [String: Any] else { return }
        var r = PainResult(red: o["red"] as? Bool ?? false, note: o["note"] as? String ?? "")
        r.areas = (o["areas"] as? [[String: Any]] ?? []).map { a in
            PainResult.Area(id: a["k"] as? String ?? "", title: a["t"] as? String ?? "", on: a["on"] as? Bool ?? false,
                            reha: (a["reha"] as? [[String: Any]] ?? []).map { PainResult.Reha(name: $0["n"] as? String ?? "", dose: $0["dose"] as? String ?? "") })
        }
        r.load = (o["load"] as? [[String: Any]] ?? []).map { l in
            PainResult.Load(id: (l["i"] as? NSNumber)?.intValue ?? 0, ex: l["ex"] as? String ?? "", name: l["n"] as? String ?? "",
                            alt: l["alt"] as? String, altName: l["altN"] as? String, slot: l["slot"] as? Bool ?? false)
        }
        withAnimation(.smooth) { result = r }
    }

    private func add(_ k: String) {
        engine.js("painAddArea(\(jsString(k)))")
        if let i = result?.areas.firstIndex(where: { $0.id == k }) { withAnimation(.smooth) { result?.areas[i].on = true } }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        engine.dataRev += 1
    }

    private func swap(_ i: Int, _ id: String) {
        engine.js("painSwap(\(i),\(jsString(id)))")
        withAnimation(.smooth) { _ = swapped.insert(i) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        engine.dataRev += 1
    }
}
