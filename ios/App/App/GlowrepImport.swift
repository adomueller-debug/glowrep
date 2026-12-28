import SwiftUI
import PhotosUI
import Vision
import PDFKit
import UniformTypeIdentifiers

// Plan importieren (Jonas 2026-12-08, Entwurf 5): Foto/Screenshot, Datei (PDF, Bild, Text, CSV), Export aus
// CSV-Export anderer Apps oder eingefügter Text. Alles bleibt auf dem iPhone: Apple-Texterkennung (Vision) liefert den Text,
// die Web-App (GW_IMPORT in index.html) erkennt Tage und Übungen und ordnet sie dem Katalog zu.
// Vor dem Speichern prüft man die Liste: Unsicheres ist orange markiert und lässt sich antippen und austauschen.

struct ImpItem: Identifiable, Hashable {
    let id = UUID()
    var raw: String
    var ex: String?
    var name: String?
    var conf: Double
    var sets: Int
    var reps: String
    var kg: Double? = nil
    var unsure: Bool { ex == nil || conf < 0.72 }
}

struct ImpDay: Identifiable, Hashable {
    let id = UUID()
    var title: String
    var wd: Int
    var items: [ImpItem]
}

private final class Once: @unchecked Sendable {
    private var done = false
    private let lock = NSLock()
    func take() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
}

enum ImportReader {
    // Texterkennung auf dem Gerät. Wörter in derselben Zeile (Tabellen, Screenshots aus Apps) werden zusammengefügt.
    static func text(from image: CGImage) async -> String {
        await withCheckedContinuation { (cont: CheckedContinuation<String, Never>) in
            // nur einmal zurückkehren, auch wenn Vision bei einem Fehler zusätzlich den Abschluss meldet
            let once = Once()
            let req = VNRecognizeTextRequest { r, _ in
                let obs = (r.results as? [VNRecognizedTextObservation]) ?? []
                let items = obs.compactMap { o -> (CGRect, String)? in
                    guard let t = o.topCandidates(1).first?.string else { return nil }
                    return (o.boundingBox, t)
                }
                // oben nach unten, gleiche Höhe = gleiche Zeile, dann links nach rechts
                let sorted = items.sorted { $0.0.midY > $1.0.midY }
                var lines: [[(CGRect, String)]] = []
                for it in sorted {
                    if let last = lines.last?.first, abs(last.0.midY - it.0.midY) < max(last.0.height, it.0.height) * 0.5 {
                        lines[lines.count - 1].append(it)
                    } else { lines.append([it]) }
                }
                let text = lines.map { $0.sorted { $0.0.minX < $1.0.minX }.map(\.1).joined(separator: " ") }.joined(separator: "\n")
                if once.take() { cont.resume(returning: text) }
            }
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.recognitionLanguages = ["de-DE", "en-US"]
            do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([req]) } catch { if once.take() { cont.resume(returning: "") } }
        }
    }

    static func text(from data: Data) async -> String {
        guard let img = UIImage(data: data)?.cgImage else { return "" }
        return await text(from: img)
    }

    static func text(fromFile url: URL) async -> String {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        if type?.conforms(to: .pdf) == true, let doc = PDFDocument(url: url) {
            let s = doc.string ?? ""
            if s.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 { return s }
            // eingescannte PDF: Seiten als Bild erkennen
            var out: [String] = []
            for i in 0..<min(doc.pageCount, 6) {
                guard let page = doc.page(at: i) else { continue }
                let img = page.thumbnail(of: CGSize(width: 1600, height: 2200), for: .mediaBox)
                if let cg = img.cgImage { out.append(await text(from: cg)) }
            }
            return out.joined(separator: "\n")
        }
        // Sehr große Dateien nicht ganz in den Speicher laden (ein Trainingsplan ist nie 25 MB groß)
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= 25_000_000 else { return "" }
        if type?.conforms(to: .image) == true, let d = try? Data(contentsOf: url) { return await text(from: d) }
        if let d = try? Data(contentsOf: url) {
            return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
        }
        return ""
    }
}

struct PlanImportSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFile = false
    @State private var showText = false
    @State private var pasted = ""
    @State private var busy = false
    @State private var days: [ImpDay] = []
    @State private var source = ""
    @State private var failed = false
    @State private var picking: (day: Int, item: Int)?
    @State private var askReplace = false

    private var count: Int { days.reduce(0) { $0 + $1.items.filter { $0.ex != nil }.count } }
    private var unsure: Int { days.reduce(0) { $0 + $1.items.filter(\.unsure).count } }

    var body: some View {
        NavigationStack {
            Group {
                if busy {
                    VStack(spacing: 14) {
                        ProgressView().controlSize(.large)
                        Text("Plan wird gelesen").foregroundStyle(Glow.sub)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if days.isEmpty {
                    sources
                } else {
                    review
                }
            }
            .background(Glow.bg.ignoresSafeArea())
            .inlineBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if days.isEmpty { dismiss() } else { withAnimation { days = [] } } } label: { Image(systemName: days.isEmpty ? "xmark" : "chevron.left") }
                        .accessibilityLabel(days.isEmpty ? "Schließen" : "Zurück")
                }
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 6, matching: .images)
        .onChange(of: photos) { _, list in
            guard !list.isEmpty else { return }
            Task {
                busy = true
                var parts: [String] = []
                for p in list { if let d = try? await p.loadTransferable(type: Data.self) { parts.append(await ImportReader.text(from: d)) } }
                photos = []
                await parse(parts.joined(separator: "\n"), from: "Foto")
            }
        }
        .fileImporter(isPresented: $showFile, allowedContentTypes: [.pdf, .image, .plainText, .commaSeparatedText, .text, .data], allowsMultipleSelection: false) { r in
            guard case .success(let urls) = r, let u = urls.first else { return }
            Task { busy = true; await parse(await ImportReader.text(fromFile: u), from: "Datei") }
        }
        .sheet(isPresented: $showText) {
            NavigationStack {
                TextEditor(text: $pasted)
                    .padding(.horizontal, 12)
                    .overlay(alignment: .topLeading) {
                        if pasted.isEmpty {
                            Text("Plan hier einfügen, z. B.\n\nTag A Oberkörper\nBankdrücken 4x8\nLatzug 3x10").foregroundStyle(.tertiary).padding(.horizontal, 17).padding(.top, 8).allowsHitTesting(false)
                        }
                    }
                    .navigationTitle("Text einfügen").inlineBar()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button { showText = false } label: { Image(systemName: "xmark") }.accessibilityLabel("Schließen") }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Erkennen") { showText = false; Task { busy = true; await parse(pasted, from: "Text") } }
                                .fontWeight(.semibold).disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        ToolbarItem(placement: .bottomBar) {
                            // Der Knopf von Apple fügt ohne Rückfrage ein und ist grau, wenn kein Text da ist
                            PasteButton(payloadType: String.self) { list in
                                let text: String = list.joined(separator: "\n")
                                Task { @MainActor in pasted = text }
                            }
                        }
                    }
            }
            .overlay(alignment: .top) { ToastView().padding(.top, 56) }
        }
        .sheet(item: Binding(get: { picking.map { PickRef(day: $0.day, item: $0.item) } }, set: { picking = $0.map { ($0.day, $0.item) } })) { ref in
            ExercisePickSheet(query: days[ref.day].items[ref.item].raw) { id, name in
                days[ref.day].items[ref.item].ex = id
                days[ref.day].items[ref.item].name = name
                days[ref.day].items[ref.item].conf = 1
            }
        }
        .confirmationDialog("Deinen bisherigen Plan ersetzen?", isPresented: $askReplace, titleVisibility: .visible) {
            Button("Plan ersetzen", role: .destructive) { apply("replace") }
            DialogCancel()
        } message: {
            Text("Deine Trainingstage werden durch die \(days.count) erkannten Tage ersetzt. Schon eingetragene Trainings bleiben erhalten.")
        }
    }

    // MARK: Quellen

    private var sources: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: "Bring deinen Plan mit.", meaning: "celado liest ihn direkt auf dem iPhone, und du prüfst alles, bevor es gespeichert wird.")
                LineCard {
                    OpenRow(title: "Foto oder Screenshot", sub: "Auch handgeschrieben", symbol: "camera") { showPhotos = true }
                    RowLine()
                    OpenRow(title: "Datei", sub: "PDF, Tabelle als CSV oder Text", symbol: "doc") { showFile = true }
                    RowLine()
                    OpenRow(title: "Aus einer anderen App", sub: "Dort die Daten als CSV exportieren", symbol: "square.and.arrow.down") { showFile = true }
                    RowLine()
                    OpenRow(title: "Text einfügen", sub: "Aus Notizen oder einer Nachricht", symbol: "text.alignleft") { showText = true }
                }
                if failed { NoteTile(title: "Keine Übungen gefunden", text: "Am besten klappt es mit einer Liste wie „Bankdrücken 4x8“ und einem Tag pro Abschnitt.") }
                NoteTile(title: "So klappt es am besten", text: "Eine Zeile je Übung mit Sätzen und Wiederholungen, zum Beispiel „Kniebeuge 4x8“. Die Tage stehen als Überschrift darüber, zum Beispiel „Push“ oder „Montag“.")
            }
            .padding(.horizontal, 16).padding(.bottom, 20)
            .readableWidth()
        }
    }

    // MARK: Prüfen

    private var review: some View {
        List {
            Section {
                PageSay(fact: count == 1 ? "Eine Übung erkannt." : "\(CountWord.of(count, start: true)) Übungen erkannt.",
                        meaning: unsure == 0 ? "Schau kurz drüber, dann kannst du sie übernehmen." : unsure == 1 ? "Eine davon bitte prüfen, tippe sie an." : "\(CountWord.of(unsure, start: true)) davon bitte prüfen, tippe sie an.")
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            ForEach(days.indices, id: \.self) { di in
                Section {
                    ForEach(days[di].items.indices, id: \.self) { ii in itemRow(di, ii) }
                        .onDelete { days[di].items.remove(atOffsets: $0) }
                } header: {
                    HStack {
                        TextField("Name", text: $days[di].title).font(.headline).textCase(nil)
                        Picker("Tag", selection: $days[di].wd) {
                            ForEach(CalendarSettings.order, id: \.self) { w in Text(CalendarSettings.days[w]).tag(w) }
                        }
                        .labelsHidden().pickerStyle(.menu).textCase(nil)
                    }
                }
            }
            Section {
                Button("Als meinen Plan übernehmen") { askReplace = true }
                    .buttonStyle(NowPrimaryStyle())
                    .disabled(count == 0).opacity(count == 0 ? 0.4 : 1)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                Button("Zu meinem Plan hinzufügen") { apply("add") }
                    .buttonStyle(PlainLinkStyle())
                    .disabled(count == 0)
                    .listRowBackground(Color.clear)
            } footer: {
                Text("Hinzufügen legt die Tage auf freie Wochentage. Nicht erkannte Zeilen werden nicht übernommen. Wischen entfernt eine Zeile.")
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 0, for: .scrollContent)
    }

    @ViewBuilder private func itemRow(_ di: Int, _ ii: Int) -> some View {
        let it = days[di].items[ii]
        Button { picking = (di, ii) } label: {
            HStack(spacing: 12) {
                if let ex = it.ex { ExercisePicture(ex: ex, size: 48) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(it.name ?? "„\(it.raw)“").font(.body.weight(.semibold)).foregroundStyle(it.ex == nil ? Glow.sub : Color.primary)
                    Text(it.ex == nil ? "Nicht erkannt" : it.unsure ? "Gelesen: „\(it.raw)“" : "\(it.sets) mal \(it.reps)" + (it.kg.map { ", \(ProfileEditor.fmt($0))\u{00A0}kg" } ?? "")).font(.footnote).foregroundStyle(Glow.sub)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if it.ex == nil || it.unsure {
                    Text(it.ex == nil ? "Wählen" : "Prüfen").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                } else {
                    PickMark(on: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Stepper("Sätze: \(it.sets)", value: $days[di].items[ii].sets, in: 1...10)
        }
    }

    // MARK: Logik

    private func parse(_ text: String, from src: String) async {
        defer { busy = false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Plan-Datei aus celado: eigener Weg (GlowrepPlanShare.swift), erst dieses Blatt schließen
        if t.hasPrefix("{"), t.contains("\"celado\"") {
            dismiss()
            try? await Task.sleep(for: .milliseconds(700))
            PlanInbox.shared.text = t
            return
        }
        guard !t.isEmpty, let o = await engine.json("GW_IMPORT.parse(\(jsString(t)))") as? [String: Any] else { failed = true; return }
        let s = o["src"] as? String
        source = (s == "strong" || s == "hevy") ? "CSV-Export" : src
        let list = (o["days"] as? [[String: Any]] ?? []).map { d in
            ImpDay(title: d["title"] as? String ?? "", wd: (d["wd"] as? NSNumber)?.intValue ?? 1,
                   items: (d["items"] as? [[String: Any]] ?? []).map { i in
                       ImpItem(raw: i["raw"] as? String ?? "", ex: i["ex"] as? String, name: i["n"] as? String,
                               conf: (i["conf"] as? NSNumber)?.doubleValue ?? 0, sets: (i["sets"] as? NSNumber)?.intValue ?? 3,
                               reps: i["reps"] as? String ?? "8–12", kg: (i["kg"] as? NSNumber)?.doubleValue)
                   })
        }
        failed = list.isEmpty
        withAnimation(GlowMotion.swap) { days = list }
    }

    private func apply(_ mode: String) {
        let payload: [[String: Any]] = days.map { d in
            let items: [[String: Any]] = d.items.filter { $0.ex != nil }.map { i in
                var o: [String: Any] = ["ex": i.ex ?? "", "sets": i.sets, "reps": i.reps]
                if let kg = i.kg { o["kg"] = kg }
                return o
            }
            return ["title": d.title, "wd": d.wd, "items": items]
        }
        guard let data = safeJSONData(payload), let json = String(data: data, encoding: .utf8) else { return }
        Task {
            _ = await engine.json("GW_IMPORT.apply(\(json),\(jsString(mode)))")
            PlanImportTrigger.shared.applied = true
            dismiss()
            engine.receive(["type": "toast", "text": mode == "replace" ? "Dein neuer Plan steht" : "Zu deinem Plan hinzugefügt"])
        }
    }
}

private struct PickRef: Identifiable { let day: Int; let item: Int; var id: String { "\(day)-\(item)" } }

// Übung aus dem Katalog wählen (Suche wie im Plan)
struct ExercisePickSheet: View {
    let query: String
    let pick: (String, String) -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var hits: [(id: String, n: String, g: String)] = []

    var body: some View {
        NavigationStack {
            List(hits, id: \.id) { h in
                Button { pick(h.id, h.n); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.n).foregroundStyle(.primary)
                        Text(h.g).font(.caption).foregroundStyle(Glow.sub)
                    }
                }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übung suchen")
            .navigationTitle("Übung wählen").inlineBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .task(id: q) { await search() }
            .onAppear { if q.isEmpty { q = query } }
        }
    }

    private func search() async {
        guard let a = await engine.json("GW_IMPORT.search(\(jsString(q)))") as? [[String: Any]] else { return }
        hits = a.map { (id: $0["id"] as? String ?? "", n: $0["n"] as? String ?? "", g: $0["g"] as? String ?? "") }
    }
}
