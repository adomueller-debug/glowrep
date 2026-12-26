import MapKit
import SwiftUI

// MARK: - Geräte in deinem Studio (Jonas 2026-12-25, Entwurf F11)
// Was es nicht gibt, schlägt celado weder beim Tauschen noch in neuen Plänen vor (GW_STUDIO in index.html).

struct GearRow: Identifiable, Equatable {
    let id: String, name: String, ex: String
    var on: Bool
    init(_ o: [String: Any]) {
        id = o["k"] as? String ?? ""
        name = o["name"] as? String ?? ""
        ex = o["ex"] as? String ?? ""
        on = o["on"] as? Bool ?? true
    }
}

struct StudioGearPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var eq: [GearRow] = []
    @State private var mach: [GearRow] = []
    @State private var miss: [String] = []
    @State private var loaded = false

    private var off: Int { (eq + mach).filter { !$0.on }.count }
    private var say: (String, String) {
        if !miss.isEmpty { return ("In deinem Plan \(miss.count == 1 ? "steht eine Übung" : "stehen \(CountWord.of(miss.count)) Übungen") ohne Gerät.", "Tausche sie beim nächsten Training, celado zeigt dir passende.") }
        return off == 0 ? ("Was gibt es in deinem Studio?", "Schalte aus, was fehlt. celado schlägt es dann nicht mehr vor.")
            : ("\(CountWord.of(off, start: true)) \(off == 1 ? "Gerät fehlt" : "Geräte fehlen").", "celado schlägt nur vor, was es bei dir gibt.")
    }

    var body: some View {
        SettingsPage {
            if loaded {
                PageSay(fact: say.0, meaning: say.1)
                if !miss.isEmpty { NoteTile(title: "Ohne Gerät im Plan", text: miss.joined(separator: ", ")) }
                RowCard(eq) { g in toggle(g) }
                HomeSectionTitle(text: "Maschinen").padding(.top, 8)
                RowCard(mach) { g in
                    HStack(spacing: 12) {
                        ExercisePicture(ex: g.ex)
                        toggle(g)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .task { await load() }
    }

    private func toggle(_ g: GearRow) -> some View {
        SwitchRow(title: g.name, on: Binding(get: { g.on }, set: { v in Task { await set(g, v) } }))
    }

    private func set(_ g: GearRow, _ on: Bool) async {
        _ = await engine.json("GW_STUDIO.set(\(jsString(g.id)),\(on))")
        await load()
    }

    private func load() async {
        guard let o = await engine.json("GW_STUDIO.list()") as? [String: Any] else { return }
        eq = (o["eq"] as? [[String: Any]] ?? []).map(GearRow.init)
        mach = (o["mach"] as? [[String: Any]] ?? []).map(GearRow.init)
        withAnimation(GlowMotion.swap) { miss = o["miss"] as? [String] ?? []; loaded = true }
    }
}

// Karte mit allen gemerkten Orten, nicht verschiebbar
struct PlacesMap: View {
    let studios: [SavedStudio]
    let home: CLLocationCoordinate2D?

    private var points: [CLLocationCoordinate2D] {
        studios.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } + (home.map { [$0] } ?? [])
    }

    // Alle Orte im Bild, mit Rand; ein einzelner Ort auf Straßenhöhe
    private var region: MKCoordinateRegion {
        let la: [Double] = points.map(\.latitude), lo: [Double] = points.map(\.longitude)
        let a: Double = la.min() ?? 0, b: Double = la.max() ?? 0, c: Double = lo.min() ?? 0, d: Double = lo.max() ?? 0
        let mid = CLLocationCoordinate2D(latitude: (a + b) / 2, longitude: (c + d) / 2)
        return MKCoordinateRegion(center: mid, span: MKCoordinateSpan(latitudeDelta: max(0.005, (b - a) * 1.7), longitudeDelta: max(0.005, (d - c) * 1.5)))
    }

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: []) {
            ForEach(studios) { s in
                Annotation(s.name, coordinate: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon), anchor: .center) { pin("dumbbell.fill", Glow.ink) }
                    .annotationTitles(.hidden)
            }
            if let home {
                Annotation("Zuhause", coordinate: home, anchor: .center) { pin("house.fill", Color(uiColor: .systemGray)) }
                    .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .id(points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: "|"))
        .frame(height: 170)
        .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
        .modifier(TileBack(inset: 6))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Karte mit \(studios.map(\.name).joined(separator: ", "))\(home == nil ? "" : studios.isEmpty ? "deinem Zuhause" : " und deinem Zuhause")")
    }

    private func pin(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(color == Glow.ink ? Glow.onInk : .white)
            .frame(width: 34, height: 34).background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2.5))
    }
}
