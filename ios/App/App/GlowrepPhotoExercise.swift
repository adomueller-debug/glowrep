import SwiftUI
import PhotosUI
import UIKit

// MARK: - Übung per Foto (Jonas 2026-12-15)
// Gerät im Studio oder Screenshot fotografieren: Das iPhone liest das Schild (Texterkennung, ImportReader) und,
// wenn Apple Intelligence da ist, beschreibt Apples Modell das Bild (CeladoAI.see, iOS 27). Die Web-App ordnet
// beides dem eigenen Katalog zu (photoMatch in index.html). Vorgeschlagen werden nur eigene Übungen, hinzugefügt
// wird erst nach Tippen. Das Foto verlässt das iPhone nicht und wird nicht gespeichert.
// Ablauf: Kamera-Knopf im Sheet „Übung hinzufügen“ → glowrepAsk {action: "photoEx"} → dieses Sheet → Übungs-ID zurück.

@MainActor
final class PhotoExerciseFlow: ObservableObject {
    static let shared = PhotoExerciseFlow()
    struct Req: Identifiable { let id = UUID(); let cats: [String]; let eq: [String] }
    @Published var req: Req?
    private var cont: CheckedContinuation<String?, Never>?

    // Wartet, bis die Person eine Übung bestätigt oder abbricht (nil)
    func start(cats: [String], eq: [String]) async -> String? {
        finish(nil)
        return await withCheckedContinuation { c in
            cont = c
            req = Req(cats: cats, eq: eq)
        }
    }

    func finish(_ id: String?) {
        cont?.resume(returning: id)
        cont = nil
        if req != nil { req = nil }
    }
}

struct PhotoHit: Identifiable, Hashable { let id: String; let n: String; let g: String }

struct PhotoExerciseSheet: View {
    let req: PhotoExerciseFlow.Req
    @EnvironmentObject var engine: GlowrepEngine
    @State private var phase = Phase.start
    @State private var image: UIImage?
    @State private var item: PhotosPickerItem?
    @State private var showCamera = false
    @State private var hits: [PhotoHit] = []
    @State private var chosen: String?
    @State private var headline = ""
    @State private var detail = ""

    enum Phase { case start, busy, result, none }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .start: start
                case .busy: busy
                case .result: result
                case .none: nothing
                }
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Übung per Foto")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { CeladoAI.warm() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { PhotoExerciseFlow.shared.finish(nil) }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in
                showCamera = false
                if let img { Task { await recognize(img) } }
            }
            .ignoresSafeArea()
        }
        .onChange(of: item) { _, it in
            guard let it else { return }
            Task {
                let data = try? await it.loadTransferable(type: Data.self)
                item = nil
                if let d = data, let img = UIImage(data: d) { await recognize(img) }
            }
        }
        // Wischt man das Sheet weg, bleibt man in „Übung hinzufügen“
        .onDisappear { PhotoExerciseFlow.shared.finish(nil) }
    }

    // MARK: Start: Foto aufnehmen oder auswählen

    private var start: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Fotografiere ein Gerät im Studio oder sein Schild. Auch ein Screenshot einer Übung geht.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    choice("camera", "Foto aufnehmen") { showCamera = true }
                }
                PhotosPicker(selection: $item, matching: .images) {
                    choiceLabel("photo.on.rectangle", "Aus Fotos wählen")
                }
                .buttonStyle(.plain)
                Label {
                    Text("Das Foto bleibt auf deinem iPhone und wird nicht gespeichert.").fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "lock").symbolA11y("lock")
                }
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.top, 4)
            }
            .padding(16)
        }
    }

    private func choice(_ sf: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { choiceLabel(sf, title) }.buttonStyle(.plain)
    }

    private func choiceLabel(_ sf: String, _ title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: sf).symbolA11y(sf).font(.title3).frame(width: 28)
            Text(title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 60)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
    }

    // MARK: Erkennen

    private var busy: some View {
        VStack(spacing: 18) {
            thumb(160)
            ProgressView().controlSize(.large)
            Text("Dein iPhone erkennt das Gerät").font(.headline).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func thumb(_ h: CGFloat) -> some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: h * 0.78, height: h)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    private func recognize(_ img: UIImage) async {
        let cg = PhotoPrep.upright(img, maxSide: 1600)
        image = img
        withAnimation { phase = .busy }
        guard let cg else { withAnimation { phase = .none }; return }
        // Schild lesen (alle iPhones) und Bild verstehen (Apple Intelligence) gleichzeitig
        let cats = req.cats, eq = req.eq
        async let ocr = ImportReader.text(from: cg)
        async let ai = CeladoAI.see(cg, cats: cats, eq: eq)
        let text = await ocr, seen = await ai
        let q: [String: Any] = [
            "name": seen?["name"] as? String ?? "",
            "sign": seen?["sign"] as? String ?? "",
            "text": String(text.prefix(400)),
            "cats": seen?["cats"] as? [String] ?? [],
            "eq": seen?["eq"] as? [String] ?? [],
        ]
        let arg = (try? JSONSerialization.data(withJSONObject: q)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let r = await engine.json("photoMatch(\(arg))") as? [String: Any]
        let list = (r?["list"] as? [[String: Any]] ?? []).map {
            PhotoHit(id: $0["id"] as? String ?? "", n: $0["n"] as? String ?? "", g: $0["g"] as? String ?? "")
        }.filter { !$0.id.isEmpty }
        hits = list
        chosen = list.first?.id
        let sure = r?["sure"] as? Bool ?? false
        let name = (seen?["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let sign = (seen?["sign"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        headline = sure ? (name.isEmpty ? "Erkannt" : "\(name) erkannt") : "Das könnte es sein"
        detail = [sign.isEmpty ? nil : "Schild „\(sign)“", (q["cats"] as? [String] ?? []).first].compactMap { $0 }.joined(separator: " · ")
        UINotificationFeedbackGenerator().notificationOccurred(list.isEmpty ? .warning : .success)
        withAnimation { phase = list.isEmpty ? .none : .result }
    }

    // MARK: Vorschläge

    private var result: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 14) {
                    thumb(96)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(headline).font(.headline).fixedSize(horizontal: false, vertical: true)
                        if !detail.isEmpty {
                            Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if !CeladoAI.available {
                            Text("Nur Schrift erkannt. Mit Apple Intelligence erkennt dein iPhone auch Geräte ohne Schild.")
                                .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
            if let best = hits.first {
                Section("Passt am besten") { row(best) }
            }
            if hits.count > 1 {
                Section("Ähnlich") { ForEach(hits.dropFirst()) { row($0) } }
            }
            Section {
                Button { withAnimation { phase = .start; hits = [] } } label: {
                    Label("Neues Foto", systemImage: "camera")
                }
                Button("Nicht dabei? Selbst suchen") { PhotoExerciseFlow.shared.finish(nil) }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let id = chosen, let h = hits.first(where: { $0.id == id }) {
                Button { PhotoExerciseFlow.shared.finish(h.id) } label: {
                    Text("\(h.n) hinzufügen")
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
        }
    }

    private func row(_ h: PhotoHit) -> some View {
        Button { chosen = h.id; UISelectionFeedbackGenerator().selectionChanged() } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.n).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                    if !h.g.isEmpty {
                        Text(h.g).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: chosen == h.id ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen == h.id ? Color.accentColor : Color.secondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(chosen == h.id ? .isSelected : [])
    }

    // MARK: Nichts gefunden

    private var nothing: some View {
        VStack(spacing: 16) {
            thumb(140)
            Text("Keine passende Übung gefunden").font(.headline).multilineTextAlignment(.center)
            Text("Versuch ein Foto, auf dem das ganze Gerät oder sein Schild zu sehen ist, oder such die Übung selbst.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button { withAnimation { phase = .start } } label: {
                Label("Neues Foto", systemImage: "camera").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            Button("Selbst suchen") { PhotoExerciseFlow.shared.finish(nil) }
                .frame(minHeight: 44)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// Foto aufrecht drehen und verkleinern: Texterkennung und Modell bekommen ein richtig ausgerichtetes Bild
enum PhotoPrep {
    static func upright(_ img: UIImage, maxSide: CGFloat) -> CGImage? {
        let s = img.size
        guard s.width > 0, s.height > 0 else { return nil }
        let k = min(1, maxSide / max(s.width, s.height))
        let size = CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}

// Systemkamera (UIImagePickerController): schlicht und vertraut
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.cameraCaptureMode = .photo
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
