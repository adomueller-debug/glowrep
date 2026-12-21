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
                        Text("Plan wird gelesen …").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if days.isEmpty {
                    sources
                } else {
                    review
                }
            }
            .navigationTitle(days.isEmpty ? "Plan importieren" : "Erkannt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(days.isEmpty ? "Schließen" : "Zurück") { if days.isEmpty { dismiss() } else { withAnimation { days = [] } } }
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
                            Text("Plan hier einfügen, z. B.\n\nTag A Oberkörper\nBankdrücken 4x8\nLatzug 3x10 …").foregroundStyle(.tertiary).padding(.horizontal, 17).padding(.top, 8).allowsHitTesting(false)
                        }
                    }
                    .navigationTitle("Text einfügen").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { showText = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Erkennen") { showText = false; Task { busy = true; await parse(pasted, from: "Text") } }
                                .fontWeight(.semibold).disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        ToolbarItem(placement: .bottomBar) {
                            Button { if let s = UIPasteboard.general.string { pasted = s } } label: { Label("Aus Zwischenablage", systemImage: "doc.on.clipboard") }
                        }
                    }
            }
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
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Deine Trainingstage werden durch die \(days.count) erkannten Tage ersetzt. Schon eingetragene Trainings bleiben erhalten.")
        }
    }

    // MARK: Quellen

    private var sources: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Hol deinen Plan aus einem Foto, einer Datei oder einer anderen App. Die App erkennt Tage und Übungen, du prüfst alles, bevor es gespeichert wird. Nichts verlässt dein iPhone.")
                    .font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
                    tile("camera.viewfinder", "Foto oder Screenshot", "z. B. vom Trainer oder aus einer App") { showPhotos = true }
                    tile("doc.text", "Datei", "PDF, Bild, Excel als CSV, Text") { showFile = true }
                    tile("square.and.arrow.down", "Aus anderer App", "CSV-Export deiner bisherigen App") { showFile = true }
                    tile("text.cursor", "Text einfügen", "aus Notizen oder Chat") { showText = true }
                }
                if failed {
                    Label("Darin habe ich keine Übungen gefunden. Am besten klappt es mit einer Liste wie „Bankdrücken 4x8“, ein Tag pro Abschnitt.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.red)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("So klappt es am besten").font(.footnote.weight(.semibold))
                    Text("• Pro Übung eine Zeile mit Sätzen und Wiederholungen, z. B. „Kniebeuge 4x6–8“.\n• Tage als Überschrift, z. B. „Tag A“, „Push“ oder „Montag“.\n• Aus einer anderen App: dort in den Einstellungen „Daten exportieren“ wählen und die CSV-Datei hier öffnen.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
            .padding(20)
        }
    }

    private func tile(_ sf: String, _ t: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: sf).symbolA11y(sf).font(.title2).foregroundStyle(Glow.ink)
                Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Text(sub).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Prüfen

    private var review: some View {
        List {
            Section {
                Text("\(days.count) \(days.count == 1 ? "Tag" : "Tage") · \(count) Übungen\(unsure > 0 ? " · \(unsure) bitte prüfen" : "")\(source.isEmpty ? "" : " · aus \(source)")")
                    .font(.subheadline.weight(.semibold))
                if unsure > 0 {
                    Text("Orange markierte Übungen antippen und die richtige wählen. Wischen entfernt eine Zeile.").font(.footnote).foregroundStyle(.secondary)
                }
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
                Button { askReplace = true } label: { Text("Als meinen Plan übernehmen").frame(maxWidth: .infinity).fontWeight(.semibold) }
                    .glowStyle(prominent: true).controlSize(.large).buttonBorderShape(.capsule)
                    .disabled(count == 0)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                Button { apply("add") } label: { Text("Zu meinem Plan hinzufügen").frame(maxWidth: .infinity) }
                    .disabled(count == 0)
                    .listRowBackground(Color.clear)
            } footer: {
                Text("Hinzufügen legt die Tage auf freie Wochentage. Nicht erkannte Zeilen werden nicht übernommen.")
            }
        }
    }

    @ViewBuilder private func itemRow(_ di: Int, _ ii: Int) -> some View {
        let it = days[di].items[ii]
        Button { picking = (di, ii) } label: {
            HStack(spacing: 10) {
                Image(systemName: it.ex == nil ? "questionmark.circle.fill" : it.unsure ? "exclamationmark.circle.fill" : "checkmark.circle.fill").symbolA11y(it.ex == nil ? "questionmark.circle.fill" : it.unsure ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(.white, it.ex == nil ? Color.gray : it.unsure ? Color.orange : Color.green)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(it.name ?? "Nicht erkannt").font(.body.weight(.semibold)).foregroundStyle(it.ex == nil ? Color.secondary : Color.primary)
                    Text(it.raw).font(.caption).foregroundStyle(.secondary).strikethrough(it.ex != nil, color: .secondary).lineLimit(1)
                }
                Spacer()
                Text("\(it.sets) × \(it.reps)").font(.footnote.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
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
        guard !t.isEmpty, let o = await engine.json("GW_IMPORT.parse(\(jsString(t)))") as? [String: Any] else { failed = true; return }
        let s = o["src"] as? String
        source = (s == "strong" || s == "hevy") ? "CSV-Export" : src
        let list = (o["days"] as? [[String: Any]] ?? []).map { d in
            ImpDay(title: d["title"] as? String ?? "", wd: (d["wd"] as? NSNumber)?.intValue ?? 1,
                   items: (d["items"] as? [[String: Any]] ?? []).map { i in
                       ImpItem(raw: i["raw"] as? String ?? "", ex: i["ex"] as? String, name: i["n"] as? String,
                               conf: (i["conf"] as? NSNumber)?.doubleValue ?? 0, sets: (i["sets"] as? NSNumber)?.intValue ?? 3,
                               reps: i["reps"] as? String ?? "8–12")
                   })
        }
        failed = list.isEmpty
        withAnimation(.snappy) { days = list }
    }

    private func apply(_ mode: String) {
        let payload: [[String: Any]] = days.map { d in
            ["title": d.title, "wd": d.wd, "items": d.items.filter { $0.ex != nil }.map { ["ex": $0.ex ?? "", "sets": $0.sets, "reps": $0.reps] }]
        }
        guard let data = safeJSONData(payload), let json = String(data: data, encoding: .utf8) else { return }
        Task {
            _ = await engine.json("GW_IMPORT.apply(\(json),\(jsString(mode)))")
            dismiss()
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
                        Text(h.g).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übung suchen")
            .navigationTitle("Übung wählen").navigationBarTitleDisplayMode(.inline)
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
