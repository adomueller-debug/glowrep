import ImageIO
import PhotosUI
import SwiftUI

// MARK: - Fotos vergleichen (Jonas 2026-12-25, Entwurf D12)
// Die Fotos liegen nur auf dem iPhone, verschlüsselt, solange es gesperrt ist. Nichts davon geht auf den Server.

@MainActor
final class BodyPhotos: ObservableObject {
    static let shared = BodyPhotos()
    struct Shot: Identifiable, Hashable { let id: String; var day: String { String(id.prefix(10)) } }
    @Published private(set) var shots: [Shot] = []
    private let thumbs = NSCache<NSString, UIImage>()

    private static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let u = base.appendingPathComponent("BodyPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    init() { reload() }

    private func reload() {
        guard let f = Self.folder else { return }
        let names: [String] = ((try? FileManager.default.contentsOfDirectory(atPath: f.path)) ?? []).filter { $0.hasSuffix(".jpg") }
        shots = names.sorted().map { Shot(id: String($0.dropLast(4))) }
    }

    private func url(_ s: Shot) -> URL? { Self.folder?.appendingPathComponent(s.id + ".jpg") }

    func add(_ img: UIImage, day: String) -> Bool {
        guard let cg = PhotoPrep.upright(img, maxSide: 2000), let d = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85), let f = Self.folder else { return false }
        let id: String = "\(day)_\(UUID().uuidString.prefix(8))"
        do { try d.write(to: f.appendingPathComponent(id + ".jpg"), options: [.atomic, .completeFileProtection]) } catch { return false }
        reload()
        return true
    }

    func image(_ s: Shot) -> UIImage? {
        if let c = thumbs.object(forKey: s.id as NSString) { return c }
        guard let u = url(s), let i = UIImage(contentsOfFile: u.path) else { return nil }
        thumbs.setObject(i, forKey: s.id as NSString)
        return i
    }

    func delete(_ s: Shot) {
        if let u = url(s) { try? FileManager.default.removeItem(at: u) }
        thumbs.removeObject(forKey: s.id as NSString)
        reload()
    }

    // Aufnahmetag aus den Bilddaten, damit ältere Fotos am richtigen Tag stehen
    nonisolated static func day(of data: Data) -> String? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let ex = p[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let t = ex[kCGImagePropertyExifDateTimeOriginal] as? String, t.count >= 10 else { return nil }
        let d: String = t.prefix(10).replacingOccurrences(of: ":", with: "-")
        return GlowrepShared.date(d, time: "12:00") != nil && d <= GlowrepShared.day(Date()) ? d : nil
    }
}

struct BodyPhotosPage: View {
    @ObservedObject private var store = BodyPhotos.shared
    @State private var left: String?
    @State private var right: String?
    @State private var camera = false
    @State private var item: PhotosPickerItem?
    @State private var remove: BodyPhotos.Shot?
    @State private var note = ""

    private func shot(_ id: String?) -> BodyPhotos.Shot? { store.shots.first { $0.id == id } }
    private var a: BodyPhotos.Shot? { shot(left) ?? store.shots.first }
    private var b: BodyPhotos.Shot? { shot(right) ?? store.shots.last }

    private var say: (String, String) {
        guard let a, let b else { return ("Noch kein Foto.", "Mach eins von vorn, am besten morgens und immer am selben Platz.") }
        if store.shots.count == 1 { return ("Dein erstes Foto steht.", "In vier Wochen machst du das nächste, dann siehst du den Unterschied.") }
        let n: Int = abs(Calendar.current.dateComponents([.day], from: GlowrepShared.date(a.day, time: "12:00") ?? Date(), to: GlowrepShared.date(b.day, time: "12:00") ?? Date()).day ?? 0)
        if n == 0 { return ("Zwei Fotos vom selben Tag.", "Wähl unten zwei verschiedene Tage.") }
        let w: Int = n / 7
        let t: String = w < 1 ? (n == 1 ? "Ein Tag" : "\(CountWord.of(n, start: true)) Tage") : w == 1 ? "Eine Woche" : "\(CountWord.of(w, start: true)) Wochen"
        return ("\(t) liegen dazwischen.".replacingOccurrences(of: "Ein Tag liegen", with: "Ein Tag liegt").replacingOccurrences(of: "Eine Woche liegen", with: "Eine Woche liegt"), "Vergleich Schultern, Bauch und Haltung.")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                PageSay(fact: say.0, meaning: say.1)
                if let a, let b {
                    if store.shots.count == 1 { side(a, pick: $left, name: "Foto") } else {
                        HStack(alignment: .top, spacing: HomeTile.gap) {
                            side(a, pick: $left, name: "Früher")
                            side(b, pick: $right, name: "Später")
                        }
                    }
                }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("Foto aufnehmen", systemImage: "camera") }.buttonStyle(NowPrimaryStyle())
                }
                PhotosPicker(selection: $item, matching: .images) { Text("Aus Fotos wählen") }.buttonStyle(SoftButtonStyle())
                if !note.isEmpty { SmallPrint(note) }
                SmallPrint("Die Fotos bleiben auf diesem iPhone und in seiner Sicherung. celado lädt sie nirgends hoch.")
            }
            .padding(.horizontal, 16).padding(.bottom, 30)
            .readableWidth()
        }
        .background(Glow.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { img in
                camera = false
                if let img { save(img, GlowrepShared.day(Date())) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: item) { _, i in
            guard let i else { return }
            Task {
                if let d = try? await i.loadTransferable(type: Data.self), let img = UIImage(data: d) { save(img, BodyPhotos.day(of: d) ?? GlowrepShared.day(Date())) }
                else { note = "Das Foto ließ sich nicht öffnen." }
                item = nil
            }
        }
        .confirmationDialog("Foto löschen?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), titleVisibility: .visible, presenting: remove) { s in
            Button("Löschen", role: .destructive) { withAnimation(.smooth) { store.delete(s) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { s in Text("Das Foto vom \(TrendFmt.date(s.day, "d. MMMM yyyy")) wird aus celado entfernt.") }
    }

    private func save(_ img: UIImage, _ day: String) {
        let ok: Bool = store.add(img, day: day)
        note = ok ? "" : "Das Foto ließ sich nicht speichern."
        if ok { left = nil; right = nil }
    }

    // Foto, darunter der Tag zum Umschalten und Löschen
    private func side(_ s: BodyPhotos.Shot, pick: Binding<String?>, name: String) -> some View {
        VStack(spacing: 0) {
            Color.clear.aspectRatio(3 / 4, contentMode: .fit)
                .overlay { if let i = store.image(s) { Image(uiImage: i).resizable().scaledToFill() } else { HomeTile.tray } }
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius - 6, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel("Foto vom \(TrendFmt.date(s.day, "d. MMMM yyyy"))")
            Menu {
                Picker(name, selection: Binding(get: { s.id }, set: { pick.wrappedValue = $0 })) {
                    ForEach(store.shots.reversed()) { x in Text(TrendFmt.date(x.day, "d. MMMM yyyy")).tag(x.id) }
                }
                Button("Foto löschen", systemImage: "trash", role: .destructive) { remove = s }
            } label: {
                HStack(spacing: 6) {
                    Text(TrendFmt.date(s.day, "d. MMM yy")).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 10).frame(minHeight: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("\(name), \(TrendFmt.date(s.day, "d. MMMM yyyy"))")
            .accessibilityHint("Anderes Foto wählen oder löschen")
        }
        .modifier(TileBack(inset: 6))
    }
}
