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
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { CeladoAI.warm() }
            .toolbar {
                SheetClose { PhotoExerciseFlow.shared.finish(nil) }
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
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: "Welches Gerät ist frei?", meaning: "Fotografiere es oder sein Schild, celado zeigt passende Übungen.")
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Foto aufnehmen", systemImage: "camera") }.buttonStyle(NowPrimaryStyle())
                }
                PhotosPicker(selection: $item, matching: .images) { Text("Aus Fotos wählen") }.buttonStyle(SoftButtonStyle())
                SmallPrint("Dein Foto bleibt auf dem iPhone und wird nicht gespeichert. Auch ein Screenshot einer Übung geht.")
            }
            .padding(16)
            .readableWidth()
        }
    }

    // MARK: Erkennen

    private var busy: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: "Einen Moment.", meaning: "Dein iPhone erkennt das Gerät.")
                photo.overlay { ProgressView().controlSize(.large).tint(.white) }
            }
            .padding(16)
            .readableWidth()
        }
    }

    private var photo: some View {
        Color.clear.frame(height: 210)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius - 6, style: .continuous))
            .modifier(TileBack(inset: 6))
            .accessibilityHidden(true)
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
        let arg = (safeJSONData(q)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let r = await engine.json("photoMatch(\(arg))") as? [String: Any]
        let list = (r?["list"] as? [[String: Any]] ?? []).map {
            PhotoHit(id: $0["id"] as? String ?? "", n: $0["n"] as? String ?? "", g: $0["g"] as? String ?? "")
        }.filter { !$0.id.isEmpty }
        hits = list
        chosen = list.first?.id
        let sure = r?["sure"] as? Bool ?? false
        let name = (seen?["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let sign = (seen?["sign"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        headline = sure && !name.isEmpty ? "Erkannt: \(name)." : sure ? "Erkannt." : "Das könnte es sein."
        detail = sign.isEmpty ? "" : "Auf dem Schild steht „\(sign)“."
        UINotificationFeedbackGenerator().notificationOccurred(list.isEmpty ? .warning : .success)
        withAnimation { phase = list.isEmpty ? .none : .result }
    }

    // MARK: Vorschläge

    private var result: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: headline, meaning: hits.count == 1 ? "Diese Übung geht damit." : "Diese Übungen gehen damit.")
                photo
                if !detail.isEmpty { SmallPrint(detail) }
                RowCard(hits) { row($0) }
                Button("Neues Foto") { withAnimation { phase = .start; hits = [] } }.buttonStyle(PlainLinkStyle())
                Button("Selbst suchen") { PhotoExerciseFlow.shared.finish(nil) }.buttonStyle(PlainLinkStyle())
                if !CeladoAI.on(.photo) {
                    SmallPrint("Nur Schrift erkannt. Mit Apple Intelligence erkennt dein iPhone auch Geräte ohne Schild.")
                }
            }
            .padding(16)
            .readableWidth()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Zum Training hinzufügen") { if let id = chosen { PhotoExerciseFlow.shared.finish(id) } }
                .buttonStyle(NowPrimaryStyle())
                .disabled(chosen == nil)
                .padding(.horizontal, 16).padding(.vertical, 8)
        }
    }

    private func row(_ h: PhotoHit) -> some View {
        Button { chosen = h.id; UISelectionFeedbackGenerator().selectionChanged() } label: {
            HStack(spacing: 12) {
                ExercisePicture(ex: h.id)
                LineRow(title: h.n, sub: h.g) { PickMark(on: chosen == h.id) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen == h.id ? .isSelected : [])
    }

    // MARK: Nichts gefunden

    private var nothing: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: "Das habe ich nicht erkannt.", meaning: "Am besten ist das ganze Gerät oder sein Schild zu sehen.")
                photo
                Button("Neues Foto") { withAnimation { phase = .start } }.buttonStyle(NowPrimaryStyle())
                Button("Selbst suchen") { PhotoExerciseFlow.shared.finish(nil) }.buttonStyle(PlainLinkStyle())
            }
            .padding(16)
            .readableWidth()
        }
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
