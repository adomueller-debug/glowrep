import SwiftUI
import UIKit

// Laufendes Training (Jonas 2026-12-03, Vorschlag 1–6):
// Nach „Start“ zeigt der Fitness-Tab alle Übungen des Tages in drei Teilen (Aufwärmen, Training, Reha).
// Jede Übung ist eine Karte mit Bild; die aktuelle ist aufgeklappt und zeigt die Sätze direkt zum Eintragen.
// Ein Tipp aufs Bild öffnet die Übungsseite mit Animation. Rechts überall derselbe Kreis zum Abhaken.
// Daten und Speichern laufen über window.GW in der Web-App (index.html).

struct LWRow {
    let lab: String
    let done: Bool
    let warm: Bool
    let values: [String]
}

struct LWItem: Identifiable {
    let id: String
    let kind: String      // "warm" oder "ex"
    let index: Int
    let ex: String
    let name: String
    let sub: String
    let fields: [String]
    let rows: [LWRow]
    let sets: Int
    let doneSets: Int
    let done: Bool
    var group: String? = nil       // Supersatz: gleiche Kennung = im Wechsel
    var groupName: String? = nil   // „Supersatz“, „Dreisatz“, „Zirkel“
    var at: Date? = nil            // seit wann die Übung dran ist (Zeit pro Übung)
    var end: Date? = nil           // fertig um
    var sec: Double = 0            // geschätzte Dauer
    var mv: String? = nil          // „t:<Position>“: lässt sich ziehen (umsortieren, Supersatz)
    var phase = "t"                // w, t, r
    var last: String? = nil        // derselbe Satz beim letzten Mal: „8 mal 26 kg“
    var lastValues: [String] = []  // dieselben Werte je Feld
    var guess = false              // Gewicht ist geschätzt, es gibt noch keinen eigenen Wert
    var hand = false               // Kurzhantel: Gewicht je Hand
    var inc: Double? = nil         // Gewichtsschritt
    var top: Double? = nil         // schwerstes Gewicht bisher, Marke auf dem Lineal
    var bar: Double? = nil         // Gewicht der Stange bei Langhantel und SZ-Stange, für die Hantelscheiben
    var canSwap = true             // „Aufwärmsätze“ gehören zur ersten Übung und lassen sich nicht tauschen
}

struct LWBlock: Identifiable {
    let id: String        // w, t, r
    let title: String
    let items: [LWItem]
    let ended: Bool
    let from: Date?
    let to: Date?
}

// Der zuletzt abgehakte Satz
struct LWLast: Equatable {
    let index: Int
    let row: Int
    let say: String
    let rir: Int?
    let ask: Bool      // nach der Anstrengung fragen
    let up: Bool       // stärker als beim letzten Mal
}

struct LWModel {
    var last: LWLast?
    var title = ""
    var free = false
    var start: Date?
    var phase: String?
    var cur: String?
    var left = 0.0
    var total = 0.0
    var dur: [Double] = [0, 0, 0]
    var blocks: [LWBlock] = []
    var any = false
    var card = 0      // zählt bei jedem Wechsel der Übung hoch: die ältere Karte liegt beim Wegfliegen oben
    var skipped = 0   // für heute entfernte Übungen (lassen sich wiederherstellen)

    var all: [LWItem] { blocks.flatMap(\.items) }
    var current: LWItem? { all.first { $0.id == cur } }
    // Aufwärmen, das nach dem ersten Satz nicht mehr dran ist (Block beendet), steht nicht mehr unter „Als Nächstes“
    var upcoming: [LWItem] { blocks.flatMap { b in b.ended && b.id == "w" ? [] : b.items }.filter { !$0.done && $0.id != cur } }
    var finished: [LWItem] { all.filter(\.done).sorted { ($0.end ?? .distantPast) < ($1.end ?? .distantPast) } }
    var empty: Bool { all.isEmpty }
}

// Lage von „Satz fertig“ auf dem Bildschirm. Nur ein frischer Tipp zählt: Hakt die Uhr ab, blendet die Pause ruhig ein.
final class GrowSpot {
    var frame: CGRect = .zero
    var tapped: Date = .distantPast
    var fresh: CGRect? { Date().timeIntervalSince(tapped) < 1.5 && frame.width > 0 ? frame : nil }
}

@MainActor
final class LiveWorkoutData: ObservableObject {
    @Published var model: LWModel?
    @Published var thumbs: [String: UIImage] = [:]
    private var pending: Task<Void, Never>?
    private var dark = false        // Farben, in denen `thumbs` gezeichnet ist

    func schedule(_ engine: GlowrepEngine, delay: UInt64 = 150_000_000) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            await self?.load(engine)
        }
    }

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("GW.model()") as? [String: Any] else { model = nil; return }
        func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        func date(_ v: Any?) -> Date? { let n = num(v); return n > 0 ? Date(timeIntervalSince1970: n / 1000) : nil }
        var m = LWModel()
        m.title = o["title"] as? String ?? ""
        m.free = o["free"] as? Bool ?? false
        m.start = date(o["start"])
        m.phase = o["phase"] as? String
        m.cur = o["cur"] as? String
        if let old = model { m.card = old.cur == m.cur ? old.card : old.card + 1 }
        m.left = num(o["left"]); m.total = num(o["total"])
        m.dur = (o["dur"] as? [Any] ?? []).map { num($0) }
        m.any = o["any"] as? Bool ?? false
        m.skipped = Int(num(o["skipped"]))
        if let l = o["lastSet"] as? [String: Any], let say = l["say"] as? String {
            m.last = LWLast(index: Int(num(l["i"])), row: Int(num(l["j"])), say: say, rir: (l["rir"] as? NSNumber)?.intValue,
                            ask: l["ask"] as? Bool ?? false, up: l["up"] as? Bool ?? false)
        }
        m.blocks = (o["blocks"] as? [[String: Any]] ?? []).map { b in
            let g = b["g"] as? String ?? ""
            let items: [LWItem] = (b["items"] as? [[String: Any]] ?? []).map { x in
                let kind = x["kind"] as? String ?? "ex"
                let i = Int(num(x["i"]))
                let rows: [LWRow] = (x["rows"] as? [[String: Any]] ?? []).map { r in
                    LWRow(lab: r["lab"] as? String ?? "", done: r["d"] as? Bool ?? false, warm: r["w"] as? Bool ?? false,
                          values: (r["v"] as? [Any] ?? []).map { "\($0)" })
                }
                let sets = max(1, Int(num(x["sets"])))
                let doneSets = kind == "warm" ? ((x["done"] as? Bool ?? false) ? 1 : 0) : Int(num(x["done"]))
                return LWItem(id: "\(kind):\(i)", kind: kind, index: i, ex: x["ex"] as? String ?? "", name: x["name"] as? String ?? "",
                              sub: x["sub"] as? String ?? "", fields: x["fields"] as? [String] ?? [], rows: rows,
                              sets: sets, doneSets: doneSets, done: doneSets >= sets,
                              group: x["g"] as? String, groupName: x["gt"] as? String,
                              at: date(x["at"]), end: date(x["end"]), sec: num(x["sec"]),
                              mv: g == "t" ? x["mv"] as? String : nil, phase: g, last: x["last"] as? String, lastValues: x["lastV"] as? [String] ?? [],
                              guess: x["est"] as? Bool ?? false, hand: x["hand"] as? Bool ?? false, inc: (x["inc"] as? NSNumber)?.doubleValue, top: (x["top"] as? NSNumber)?.doubleValue,
                              bar: (x["bar"] as? NSNumber)?.doubleValue, canSwap: x["swap"] as? Bool ?? true)
            }
            return LWBlock(id: g, title: b["t"] as? String ?? "", items: items,
                           ended: b["ended"] as? Bool ?? false, from: date(b["a"]), to: date(b["b"]))
        }
        model = m
        await loadThumbs(engine, m)
    }

    private func loadThumbs(_ engine: GlowrepEngine, _ m: LWModel) async {
        let look: Bool = engine.dark
        let missing = Array(Set(m.blocks.flatMap { $0.items.map(\.ex) }.filter { !$0.isEmpty && (thumbs[$0] == nil || dark != look) }))
        guard !missing.isEmpty else { return }
        let list = missing.map { "\"\($0)\"" }.joined(separator: ",")
        guard let o = await engine.json("GW.thumbs([\(list)])") as? [String: Any] else { return }
        var t = thumbs
        for (k, v) in o { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { t[k] = img } }
        thumbs = t
        dark = look
    }
}

// MARK: - Trainings-Dialog (Jonas 2026-12-08)
// Nach „Training starten“ öffnet sich dieser Dialog. Hier läuft das Training: oben die Gesamtzeit, darunter die Pause
// (läuft nach Ablauf rot ins Minus), dann die Übung, die JETZT dran ist, mit eigener Zeit und den Sätzen zum Eintragen,
// danach „Als Nächstes“ (antippen = jetzt machen, halten und ziehen = umsortieren oder Supersatz) und was erledigt ist.
// Übungen, Aufwärmen und Reha lassen sich jederzeit hinzufügen, tauschen und entfernen, auch bei leerem Plan.
// Wegwischen schließt nur den Dialog, das Training läuft weiter (Live-Leiste und Karte im Fitness-Tab öffnen ihn wieder).
struct LiveWorkout: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var theme = GlowTheme.shared
    @Environment(\.glowZoom) private var zoom
    @StateObject private var data = LiveWorkoutData()
    @StateObject private var drag = ExerciseDrag()
    @State private var opened: Set<String> = []
    @State private var showDone = false
    @State private var askEnd = false
    @State private var askFinish = false          // „Training abschließen“, obwohl noch Übungen offen sind
    @State private var ticks = 0
    @State private var allSets: Set<String> = []   // aktuelle Übung: alle Sätze als Tabelle zeigen
    // Tastatur offen: „Satz fertig“ schwebte über den Feldern und zählte den getippten Wert noch nicht (KI-Tester 2026-12-23)
    @State private var keyboard = false
    @ObservedObject private var voice = VoiceLog.shared
    @State private var painOpen = false
    @State private var plates: PlateTarget?
    @State private var film: FormTarget?    // Satz filmen und prüfen
    @State private var pad: PadTarget?      // Ziffernblock für den aktuellen Satz
    @State private var restFact: Fact?     // „Gut zu wissen“ in der langen Satzpause (GlowrepFacts.swift)
    @State private var turning = false     // Finger dreht am Pausenring
    @State private var grow = GrowSpot()   // wo „Satz fertig“ steht: Von dort wächst der Pausenring
    @State private var restOver = false     // Pausenzeit abgelaufen (Uhr zählt ins Minus weiter): Figur kommt zurück
    @Environment(\.wideLayout) private var wide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let m = data.model {
                        // Satz-Faden (Jonas 2026-12-14, Entwurf „ein Ding nach dem anderen“): ein Strich pro Satz
                        SetThread(model: m).id(ScrollToNow.top)
                        nowCard(m)
                        upNext(m)
                        doneList(m)
                        // Freies Training: die nächste Übung gleich hier anhängen, nicht nur über „…“ (Jonas 2026-12-19)
                        VStack(spacing: 0) {
                            if m.free, m.current != nil { Button("Nächste Übung hinzufügen") { act("GW.addEx()") } }
                            if m.skipped > 0 {
                                Button(m.skipped == 1 ? "1 ausgelassene Übung zurückholen" : "\(m.skipped) ausgelassene Übungen zurückholen") { act("GW.unskip()") }
                            }
                            // Sichtbar statt nur im …-Menü (Jonas 2026-12-14)
                            if m.any, m.current != nil { Button("Training abschließen") { askFinish = true } }
                            if !m.any { Button("Training beenden", role: .destructive) { askEnd = true } }
                        }
                        .buttonStyle(PlainLinkStyle())
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 40)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollDisabled(drag.active)
            .scrollDismissesKeyboard(.interactively)
            .modifier(ScrollToNow(card: data.model?.card ?? 0))
            .overlay { DragGhost(drag: drag) }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(data.model?.title ?? "Training")
            .inlineBar()
            .safeAreaInset(edge: .bottom) {
                // Platz für „Fertig“ über der Tastatur, sonst liegt es auf dem Haken des Satzes (KI-Tester 2026-12-24)
                if keyboard { Color.clear.frame(height: 56).allowsHitTesting(false) }
                else if floatMain, restOver, let cur = data.model?.current { mainButton(cur).padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: 640) }
                else if let t = engine.timer { if !calm { restPanel(t) } }
                else if floatMain, let cur = data.model?.current { mainButton(cur).padding(.horizontal, 16).padding(.bottom, 8).frame(maxWidth: 640) }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
            // Training per Sprache (Mikrofon neben „Satz fertig“ oder Siri während des Trainings)
            .sheet(isPresented: Binding(get: { voice.open && engine.liveOpen }, set: { if !$0 { voice.open = false } })) {
                VoiceLogSheet().environmentObject(engine)
            }
            .sheet(isPresented: $painOpen, onDismiss: { data.schedule(engine) }) { PainSheet().environmentObject(engine) }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        if let st = data.model?.start {
                            Text(st, style: .timer).font(.headline).monospacedDigit()
                        }
                        Text(data.model?.title ?? "Training").font(.caption).foregroundStyle(Glow.sub).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
                ToolbarItem(placement: .topBarLeading) {
                    // Aufgeklappt steht der Dialog fest rechts neben Fitness: nichts zu schließen
                    if !wide {
                        Button { engine.liveOpen = false } label: { Image(systemName: "chevron.down").symbolA11y("chevron.down").fontWeight(.semibold) }
                            .accessibilityLabel("Dialog schließen, Training läuft weiter")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { act("GW.addEx()") } label: { Label("Übung hinzufügen", systemImage: "plus") }
                        Button { act("GW.addPrep('w')") } label: { Label("Aufwärmen hinzufügen", systemImage: "flame") }
                        Button { act("GW.addPrep('r')") } label: { Label("Reha hinzufügen", systemImage: "cross.case") }
                        Button { painOpen = true } label: { Label("Etwas tut weh", systemImage: "bandage") }
                        Divider()
                        // gleiche Worte wie unten: mit Sätzen „abschließen“, ohne Sätze „beenden“
                        if data.model?.any ?? false {
                            Button { if data.model?.current != nil { askFinish = true } else { engine.closeLive(then: "openFinish()") } } label: { Label("Training abschließen", systemImage: "flag.checkered") }
                        } else {
                            Button(role: .destructive) { askEnd = true } label: { Label("Training beenden", systemImage: "stop.fill") }
                        }
                    } label: {
                        Image(systemName: "ellipsis").fontWeight(.semibold).menuName("Weitere Aktionen")
                    }
                }
            }
            .confirmationDialog("Training schon abschließen?", isPresented: $askFinish, titleVisibility: .visible) {
                Button("Abschließen und speichern") { engine.closeLive(then: "openFinish()") }
                // Ohne role: .cancel, sonst zeigt iOS 26 den Knopf nicht an
                Button("Weiter trainieren") { }
            } message: {
                Text("Es sind noch Übungen oder Sätze offen. Deine erledigten Sätze werden gespeichert.")
            }
            .confirmationDialog("Training beenden?", isPresented: $askEnd, titleVisibility: .visible) {
                Button((data.model?.any ?? false) ? "Beenden und speichern" : "Training beenden", role: (data.model?.any ?? false) ? ButtonRole?.none : ButtonRole.destructive) {
                    engine.closeLive(tap: "live:end")
                }
                Button("Weiter trainieren") { }
            } message: {
                Text((data.model?.any ?? false) ? "Deine erledigten Sätze werden gespeichert." : "Du hast noch keinen Satz gemacht. Das Training wird nicht gespeichert.")
            }
        }
        // Bestwert im Training: Die Karte in der Wurzel läge hinter diesem Blatt
        .overlay { ZStack { padLayer; CeleView() } }
        .overlay(alignment: .top) { WatchDetectBanner() }
        // Hinweise (z. B. „Bitte erst die Wiederholungen eintragen“) auch im Live-Blatt zeigen: die Hauptansicht liegt dahinter (KI-Tester 2026-12-23)
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast) }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(drag.active || pad != nil || turning)
        // Übungsseite, Auswahl beim Hinzufügen/Tauschen: als Sheet über dem Dialog
        .sheet(isPresented: Binding(get: { engine.liveOpen && engine.sheetShown.wrappedValue },
                                    set: { engine.sheetShown.wrappedValue = $0 })) {
            SheetScreen().environmentObject(engine).environment(\.glowZoom, zoom)
        }
        .task(id: engine.dark) { await data.load(engine) }
        .onReceive(engine.$app) { _ in data.schedule(engine) }
        .onReceive(engine.$timer) { _ in data.schedule(engine) }
        .sensoryFeedback(.success, trigger: ticks)
        .sensoryFeedback(.selection, trigger: drag.feedbackKey)
    }

    // MARK: Pause

    // Während der Pause steht sie groß an der Stelle der Übung (Entwurf C5, Jonas 2026-12-25). Ist die Zeit um, kommt die Übung
    // zurück und nur eine schmale Leiste bleibt unten: Zeit im Minus, länger, weiter.
    private func restPanel(_ t: UINode) -> some View {
        let lay: AnyLayout = barLayout(typeSize)
        return lay {
            VStack(alignment: .leading, spacing: 0) {
                RestLeft(node: t).scaledFont(size: 24, weight: .semibold).fixedSize()
                Text("Pause vorbei").font(.footnote).foregroundStyle(Glow.sub).fixedSize()
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            RestButtons(node: t)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: HomeTile.radius)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func restView(_ t: UINode, _ m: LWModel) -> some View {
        let s = restSay(m)
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: s.0, meaning: s.1, size: saySize)
            VStack(spacing: 14) {
                RestDial(node: t, width: small ? 168 : 250, button: grow.fresh, turning: $turning,   // auf dem iPhone SE bleibt so „Nächster Satz“ sichtbar
                         set: { act("GW.restTo(\($0))") }, save: { engine.js("GW.restSave()") })
                // Sehr große Schrift hat keinen Ring, dort stellen zwei Knöpfe die Zeit
                if typeSize.isAccessibilitySize {
                    pair {
                        Button { act("GW.restBy(-15)") } label: { Text("15\u{00A0}s kürzer").modifier(SoftPill()) }
                        Button { act("GW.restBy(15)") } label: { Text("15\u{00A0}s länger").modifier(SoftPill()) }
                            .accessibilityAction(named: "Pause für diese Übung merken") { engine.js("GW.restSave()") }
                    }
                    .buttonStyle(TilePress())
                }
            }
            .modifier(TileBack())
            if let it = m.current, it.kind == "ex", let j = it.rows.firstIndex(where: { !$0.done }) {
                HomeSectionTitle(text: "Gleich")
                RowCard(data: [it], id: \.id) { it in
                    Button { openPad(it, j, 0) } label: {
                        HStack(spacing: 12) {
                            if !typeSize.isAccessibilitySize { ExerciseThumb(image: data.thumbs[it.ex]) }
                            NameValueRow(name: "\(it.name), Satz\u{00A0}\(j + 1)\u{00A0}von\u{00A0}\(it.rows.count)", sub: Self.repsText(it.rows[j], it.fields), value: Self.kgText(it, j))
                                .padding(.vertical, 13)
                            Image(systemName: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Öffnet den Ziffernblock")
                }
            }
            Button(restNext(m)) { engine.tap(t.str("skip")) }.buttonStyle(NowPrimaryStyle())
            if let l = m.last, l.ask { SetEffort(last: l) { v in act("GW.effort(\(l.index),\(l.row),\(v))") }.id("\(l.index):\(l.row)") }
            if let f = restFact, let text = f.pause { RestFact(text: text).modifier(TileBack()) }
        }
        .fixedSize(horizontal: false, vertical: true)   // sonst dehnen sich die Kacheln und unten bleibt eine leere Fläche
    }

    // Zwei Knöpfe nebeneinander, bei sehr großer Schrift untereinander statt abgeschnitten
    private var pair: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    // Der Knopf sagt, was nach der Pause kommt
    private func restNext(_ m: LWModel) -> String {
        guard let it = m.current, it.kind == "ex", let j = it.rows.firstIndex(where: { !$0.done }) else { return "Weiter" }
        return j == 0 ? "Nächste Übung" : "Nächster Satz"
    }

    private func restSay(_ m: LWModel) -> (String, String) {
        let fact: String = m.last.map { $0.up ? "Stark, \(Self.glue($0.say))." : Self.capital(Self.glue($0.say)) + " geschafft." } ?? "Kurz durchatmen."
        guard let it = m.current else { return (fact, "Atme durch.") }
        guard it.kind == "ex", let j = it.rows.firstIndex(where: { !$0.done }), j > 0 else { return (fact, "Atme durch, gleich kommt \(it.name).") }
        return (fact, j == it.rows.count - 1 ? "Atme durch, gleich kommt der letzte Satz." : "Atme durch, gleich kommt Satz\u{00A0}\(j + 1) von\u{00A0}\(it.rows.count).")
    }

    static func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    // Zahl und Einheit bleiben zusammen
    static func glue(_ s: String) -> String { s.replacingOccurrences(of: " kg", with: "\u{00A0}kg") }
    static func kgText(_ it: LWItem, _ j: Int) -> String? {
        guard let k = it.fields.firstIndex(of: "kg"), it.rows.indices.contains(j), it.rows[j].values.indices.contains(k), !it.rows[j].values[k].isEmpty else { return nil }
        return it.rows[j].values[k] + "\u{00A0}kg"
    }
    static func repsText(_ r: LWRow, _ fields: [String]) -> String {
        let parts: [String] = r.values.enumerated().compactMap { k, v in
            let f: String = fields.indices.contains(k) ? fields[k] : ""
            return f == "kg" || v.isEmpty ? nil : "\(v)\u{00A0}\(unitName(f))"
        }
        return parts.joined(separator: ", ")
    }

    // Nur in Pausen ab 60 Sekunden, je Übung höchstens einmal
    private func showFact() async {
        guard restEnd > 0 else { restFact = nil; return }
        guard (engine.timer?.num("total") ?? 0) >= 60 else { return }
        try? await Task.sleep(for: .milliseconds(500))   // erst danach weiß das Modell, welche Übung als Nächstes dran ist
        guard !Task.isCancelled, let it = data.model?.current, it.kind == "ex",
              let f = FactStore.shared.pause(it.ex, name: it.name) else { return }
        withAnimation(GlowMotion.card) { restFact = f }
    }

    private var restEnd: Double { engine.timer?.num("end") ?? 0 }
    private var calm: Bool { restEnd > 0 && (!restOver || turning) }
    // Große Schrift: „Satz fertig“ schwebt unten, sonst läge es unter dem Rand. Sonst steht es direkt unter den Werten.
    private var floatMain: Bool { typeSize >= .xxLarge }
    private var small: Bool { UIScreen.main.bounds.height < 700 }
    private var saySize: CGFloat { small ? 23 : 28 }

    private func watchRest() async {
        let left = restEnd / 1000 - Date().timeIntervalSince1970
        restOver = restEnd > 0 && left <= 0
        guard restEnd > 0 else { return }
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        if !Task.isCancelled { restOver = true }
    }

    // MARK: Ziffernblock

    private func setKey(_ m: LWModel?) -> String? {
        guard let it = m?.current, it.kind == "ex", let j = it.rows.firstIndex(where: { !$0.done }) else { return nil }
        return "\(it.id):\(j)"
    }

    private func openPad(_ it: LWItem, _ j: Int, _ k: Int) {
        let v = it.rows[j].values
        let t = PadTarget(key: "\(it.id):\(j)", index: it.index, row: j, title: "\(it.name), Satz \(j + 1) von \(it.rows.count)",
                          fields: it.fields, values: it.fields.indices.map { v.indices.contains($0) ? v[$0] : "" }, last: it.lastValues, inc: it.inc, start: k)
        withAnimation(GlowMotion.swap) { pad = t }
    }

    private func closePad(_ t: PadTarget, _ values: [Int: String], done: Bool) {
        var js = values.sorted { $0.key < $1.key }.map { "GW.val(\(t.index),\(t.row),\($0.key),\(jsString($0.value)));" }.joined()
        if done { js += "GW.tick(\(t.index),\(t.row));"; ticks += 1 }
        if !js.isEmpty { act(js) }
        withAnimation(GlowMotion.swap) { pad = nil }
    }

    private var padLayer: some View {
        let slide: AnyTransition = reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
        return ZStack {
            if let t = pad {
                SetPad(target: t, resting: engine.timer != nil) { values, done in closePad(t, values, done: done) }
                    .id(t.key)
                    .transition(slide)
            }
        }
        // Die Uhr oder die Sprache hat den Satz inzwischen abgehakt: nicht in einen fremden Satz schreiben
        .onChange(of: setKey(data.model)) { _, k in if let p = pad, p.key != k { pad = nil } }
    }

    // MARK: Jetzt

    // Die fertige Karte fliegt nach oben weg, in der Pause steht dort die Pause (Jonas 2026-12-23 und 2026-12-25).
    // ForEach statt .id: so behält die wegfliegende Karte ihren zIndex und liegt über der neuen.
    @ViewBuilder private func nowCard(_ m: LWModel) -> some View {
        ZStack(alignment: .top) {
            if calm, let t = engine.timer, !m.empty {
                restView(t, m).transition(.opacity).zIndex(1)
            } else if m.empty {
                emptyState
            } else if m.current == nil {
                allDone(m).transition(.opacity).zIndex(Double(-m.card))
            }
            ForEach((calm ? nil : m.current).map { [$0] } ?? []) { it in
                stage(it, m)
                    .background(Glow.bg)
                    .transition(.workoutCard(reduceMotion: reduceMotion, fly: leaves(it)))
                    .zIndex(Double(-m.card))
            }
        }
        .animation(GlowMotion.card, value: m.card)
        .animation(GlowMotion.swap, value: calm)
        .task(id: restEnd) { await watchRest() }
        .task(id: restEnd > 0) { await showFact() }
    }

    // Nur wenn die Übung danach wirklich vorbei ist (letzter Satz, Supersatz, Aufwärmen), fliegt die Karte weg.
    // Zwischen zwei Sätzen blendet sie ruhig um. SwiftUI nimmt den Übergang vom letzten Zeichnen, deshalb steht das vorher fest.
    private func leaves(_ it: LWItem) -> Bool {
        it.kind != "ex" || it.group != nil || it.rows.filter { !$0.done }.count <= 1
    }

    // iPhone SE und große Schrift: niedrigere Figur, sonst liegen Wiederholungen und „+“ unter dem Rand (KI-Tester 2026-12-24)
    private var stageHeight: CGFloat { small || typeSize >= .xxxLarge ? 120 : 190 }

    // Die eine Karte für alles, was gerade dran ist (Jonas 2026-12-23). Satz, Figur, dann der Arbeitsteil: bei Übungen die großen
    // Werte mit − und +, bei Aufwärmen und Reha Dosis und Restzeit. Darunter der Hauptknopf und eine Zeile für alles Weitere.
    @ViewBuilder private func stage(_ it: LWItem, _ m: LWModel) -> some View {
        let s = stageSay(it, m)
        let big: Bool = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: s.0, meaning: s.1, size: big ? 22 : saySize).dynamicTypeSize(...DynamicTypeSize.accessibility3)
            // Sehr große Schrift: erst die Werte, dann die Figur, sonst liegen die Wiederholungen unter dem Hauptknopf (KI-Tester 2026-12-28)
            if big, it.kind == "ex" { setWork(it) }
            VStack(alignment: .leading, spacing: 0) {
                ExerciseStage(exercise: it.ex)
                    .frame(maxWidth: .infinity)
                    .frame(height: it.kind == "ex" || small ? stageHeight : 236)
                    .background(HomeTile.tray)
                    .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                if it.kind != "ex" {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.headline)
                        if !it.sub.isEmpty { Text(it.sub).font(.subheadline).foregroundStyle(Glow.sub) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
                }
            }
            .modifier(TileBack(inset: 6))
            if let g = it.group, let others = Optional(m.all.filter { $0.group == g && $0.id != it.id }), !others.isEmpty {
                SmallPrint("Im Wechsel mit: \(others.map(\.name).joined(separator: ", ")). Nach jedem Satz wechselst du die Übung, das spart Zeit.")
            }
            if it.kind == "ex" { if !big { setWork(it) } } else if it.sec >= 60, let a = it.at { PrepClock(start: a, total: it.sec) }
            // Ist die Pausenzeit um, geht es ohne Umweg über „Weiter“ mit dem Satz weiter (Test neuer Nutzer 2026-12-26)
            if !floatMain, !calm { mainButton(it) }
            if it.phase == "w", m.phase == "w" {
                Button("Restliches Aufwärmen überspringen") { act("GW.endWarm()") }.buttonStyle(PlainLinkStyle())
            }
            Menu { nowMenu(it, m) } label: {
                LineRow(title: it.kind == "ex" ? "Tauschen, Sätze, Anleitung" : "Tauschen, Anleitung", symbol: "ellipsis")
                    .padding(.horizontal, 16)
                    .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                    .menuName("Mehr zu \(it.name)")
            }
            .buttonStyle(.plain)
            .modifier(PlateHost(target: $plates))
            .formCheck($film)
        }
    }

    // „Bankdrücken. Satz 2 von 3, letztes Mal 8 mal 26 kg.“
    private func stageSay(_ it: LWItem, _ m: LWModel) -> (String, String) {
        if it.kind == "ex" {
            guard let j = it.rows.firstIndex(where: { !$0.done }) else { return ("\(it.name).", "Alle Sätze sind geschafft.") }
            let set: String = it.rows.count == 1 ? "Ein Satz" : "Satz\u{00A0}\(j + 1) von\u{00A0}\(it.rows.count)"
            if it.rows[j].warm { return ("\(it.name).", "Erst ein leichter Satz zum Aufwärmen.") }
            if let l = it.last { return ("\(it.name).", "\(set), letztes Mal \(Self.glue(l)).") }
            return ("\(it.name).", "\(set), dein erstes Mal.")
        }
        let open: Int = (m.blocks.first { $0.id == it.phase }?.items ?? []).filter { !$0.done }.count
        let next: String? = m.upcoming.first { $0.phase != it.phase }?.name
        if it.phase == "w" {
            let first: Bool = (m.blocks.first { $0.id == "w" }?.items ?? []).allSatisfy { !$0.done }
            let n: String = open == 1 ? (first ? "Eine Übung" : "Noch eine Übung") : (first ? CountWord.of(open, start: true) : "Noch \(CountWord.of(open))") + " Übungen"
            return ("Erst warm werden.", next.map { "\(n), dann \($0)." } ?? "\(n).")
        }
        return ("Zum Schluss Reha.", open == 1 ? "Eine Übung noch." : "\(CountWord.of(open, start: true)) Übungen noch.")
    }

    // Gewicht des Satzes, der gerade dran ist
    private static func weight(_ it: LWItem) -> Double? {
        guard let k = it.fields.firstIndex(of: "kg"), let r = it.rows.first(where: { !$0.done }) ?? it.rows.last, r.values.indices.contains(k) else { return nil }
        return Double(r.values[k].replacingOccurrences(of: ",", with: "."))
    }

    // Wiederholungen des Satzes, der gerade dran ist
    private static func planned(_ it: LWItem) -> Int? {
        guard let k = it.fields.firstIndex(of: "reps"), let r = it.rows.first(where: { !$0.done }) ?? it.rows.last, r.values.indices.contains(k) else { return nil }
        return Int(r.values[k]).flatMap { $0 > 0 ? $0 : nil }
    }

    @ViewBuilder private func nowMenu(_ it: LWItem, _ m: LWModel) -> some View {
        Button { open(it) } label: { Label("Anleitung ansehen", systemImage: "play.circle") }
        if it.kind == "ex" {
            Button { act("GW.add(\(it.index))") } label: { Label("Satz hinzufügen", systemImage: "plus") }
            if it.rows.count > 1 { Button { act("GW.fewer(\(it.index))") } label: { Label("Einen Satz weniger", systemImage: "minus") } }
            if let b = it.bar { Button { plates = PlateTarget(kg: Self.weight(it) ?? b, bar: b) } label: { Label("Hantelscheiben ansehen", systemImage: "circle.circle") } }
            if FormTarget.can(it.ex) {
                Button { film = FormTarget(ex: it.ex, name: it.name, kg: Self.weight(it), goal: Self.planned(it)) } label: { Label("Satz filmen und prüfen", systemImage: "video") }
            }
            supersetMenu(it, m)
            Button { withAnimation(GlowMotion.swap) { if allSets.contains(it.id) { allSets.remove(it.id) } else { allSets.insert(it.id) } } } label: {
                Label(allSets.contains(it.id) ? "Nur aktuellen Satz zeigen" : "Alle Sätze bearbeiten", systemImage: "list.number")
            }
        }
        if it.canSwap { Button { swap(it) } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") } }
        Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
    }

    @ViewBuilder private func setWork(_ it: LWItem) -> some View {
        let j = it.rows.firstIndex(where: { !$0.done })
        if allSets.contains(it.id) || j == nil {
            sets(it).modifier(TileBack(inset: 14))
        } else if let j {
            let r = it.rows[j]
            // Das Lineal gehört dem waagerechten Finger, deshalb löscht Wischen den Satz nur auf den anderen Werten
            VStack(spacing: 10) {
                ForEach(Array(it.fields.enumerated()), id: \.offset) { k, f in
                    let text: String = r.values.indices.contains(k) ? r.values[k] : ""
                    if f == "kg", !typeSize.isAccessibilitySize, let inc = it.inc, let kg = Self.number(text), kg > 0 {
                        WeightRuler(kg: kg, inc: inc, last: it.lastValues.indices.contains(k) ? Self.number(it.lastValues[k]) : nil, best: it.top,
                                    unit: Self.unitName(f, it, first: j == 0), tight: small,
                                    set: { act("GW.val(\(it.index),\(j),\(k),\(jsString(String($0))))") },
                                    edit: { openPad(it, j, k) })
                            .id("\(it.id):\(j)")
                    } else {
                        StepTile(value: text, unit: Self.unitName(f, it, first: j == 0),
                                 step: { dir in act("GW.step(\(it.index),\(j),\(k),\(dir))") },
                                 edit: { openPad(it, j, k) })
                            // Nach links wischen löscht diesen Satz (Jonas 2026-12-20), wie in der Satz-Tabelle
                            .swipeReveal([
                                SwipeAction(label: "Satz löschen", symbol: "trash", tint: .red) { act("GW.del(\(it.index),\(j))") },
                            ], cornerRadius: HomeTile.radius)
                    }
                }
            }
            .background(Glow.bg)
            .accessibilityAction(named: "Satz löschen") { act("GW.del(\(it.index),\(j))") }
        }
    }

    // Hauptknopf: „Satz fertig“ bzw. „Erledigt“, daneben das Mikrofon
    @ViewBuilder private func mainButton(_ it: LWItem) -> some View {
        let j: Int? = it.kind == "ex" ? it.rows.firstIndex(where: { !$0.done }) : nil
        if it.kind != "ex" || j != nil {
            Button {
                if it.kind == "ex", let j { act("GW.tick(\(it.index),\(j))") } else { act("GW.warm(\(it.index))") }
                ticks += 1
                grow.tapped = Date()
            } label: {
                Label(it.kind == "ex" ? "Satz fertig" : "Erledigt", systemImage: "checkmark")
                    .lineLimit(1).minimumScaleFactor(0.7).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .buttonStyle(NowPrimaryStyle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { grow.frame = $0 }
            .modifier(VoiceMicBeside())
        }
    }

    private static func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }

    // „kg je Hand, geschätzt“
    static func unitName(_ f: String, _ it: LWItem, first: Bool) -> String {
        guard f == "kg" else { return unitName(f) }
        return (it.hand ? "kg je Hand" : "kg") + (it.guess && first ? ", geschätzt" : "")
    }

    static func unitName(_ f: String) -> String {
        switch f {
        case "Wdh": return "Wiederholungen"
        case "Sek": return "Sekunden"
        case "Min": return "Minuten"
        case "m": return "Meter"
        default: return f
        }
    }

    // „12 kg × 10“ aus den Werten eines Satzes
    static func setText(_ r: LWRow, _ fields: [String]) -> String {
        let parts = r.values.enumerated().map { k, v in
            let f = fields.indices.contains(k) ? fields[k] : ""
            return f == "kg" ? "\(v) kg" : f == "Wdh" ? v : "\(v) \(f)"
        }
        return parts.joined(separator: " × ")
    }

    // Leerer Plan: Training ohne Übungen gestartet
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: "Was machst du zuerst?", meaning: "Die Zeit läuft schon.", size: saySize)
            Button("Übung wählen") { act("GW.addEx()") }.buttonStyle(NowPrimaryStyle())
            prepRows
        }
    }

    private var prepRows: some View {
        RowCard(data: [("w", "Aufwärmen", "flame"), ("r", "Reha und Mobilisation", "cross.case")], id: \.0) { p in
            Button { act("GW.addPrep('\(p.0)')") } label: { LineRow(title: p.1, symbol: p.2, chevron: true) }.buttonStyle(.plain)
        }
    }

    // Alles abgehakt. Im freien Training ist die nächste Übung der Hauptknopf, im Plan „Training abschließen“ (Jonas 2026-12-19).
    @ViewBuilder private func allDone(_ m: LWModel) -> some View {
        let addFirst = m.free || !m.any
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: m.free ? "Was kommt als Nächstes?" : "Deine Übungen sind geschafft.",
                    meaning: m.free ? "Wähle eine Übung oder schließ das Training ab." : "Du kannst noch etwas dranhängen oder abschließen.", size: saySize)
            if addFirst {
                Button("Übung wählen") { act("GW.addEx()") }.buttonStyle(NowPrimaryStyle())
                if m.any { Button("Training abschließen") { engine.closeLive(then: "openFinish()") }.buttonStyle(SoftButtonStyle()) }
            } else {
                Button("Training abschließen") { engine.closeLive(then: "openFinish()") }.buttonStyle(NowPrimaryStyle())
                Button("Übung hinzufügen") { act("GW.addEx()") }.buttonStyle(SoftButtonStyle())
            }
            prepRows
        }
    }

    // MARK: Als Nächstes

    @ViewBuilder private func upNext(_ m: LWModel) -> some View {
        let list = m.upcoming
        if !list.isEmpty {
            let keys = list.compactMap(\.mv)
            let phases: [String] = ["w", "t", "r"].filter { p in list.contains { $0.phase == p } }
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                ForEach(phases, id: \.self) { ph in
                    let part: [LWItem] = list.filter { $0.phase == ph }
                    HStack(alignment: .firstTextBaseline) {
                        HomeSectionTitle(text: ph == phases.first ? "Als Nächstes" : Self.phaseName(ph))
                        Spacer()
                        Text(Self.minutes(part.reduce(0) { $0 + $1.sec })).font(.footnote).foregroundStyle(Glow.sub).padding(.trailing, 6)
                    }
                    // eine Karte je Teil, darin Zeilen; Supersätze mit kleiner Überschrift
                    let runs = Self.runs(part)
                    VStack(spacing: 0) {
                        ForEach(Array(runs.enumerated()), id: \.element.first!.id) { n, run in
                            VStack(spacing: 0) {
                                if run.count > 1 { supersetHead(run) }
                                ForEach(run) { it in nextRow(it, keys: keys) }
                            }
                            .overlay(alignment: .top) { if n > 0 { RowLine().padding(.horizontal, 16) } }
                        }
                    }
                    .background(HomeTile.card)
                    .overlay(alignment: .top) { HomeTile.rimLine }
                    .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                }
            }
        }
    }

    // benachbarte Übungen mit gleicher Supersatz-Kennung zusammenfassen
    static func runs(_ items: [LWItem]) -> [[LWItem]] {
        var out: [[LWItem]] = []
        for it in items {
            if let g = it.group, let last = out.last?.last, last.group == g, last.phase == it.phase { out[out.count - 1].append(it) } else { out.append([it]) }
        }
        return out
    }

    private func supersetHead(_ part: [LWItem]) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "link").font(.caption.weight(.semibold)).foregroundStyle(Glow.sub).accessibilityHidden(true)
            Text("\(part[0].groupName ?? "Supersatz"), im Wechsel").font(.footnote.weight(.semibold)).foregroundStyle(Glow.sub)
            Spacer()
            Button { act("GW.unlink([\(part.map { String($0.index) }.joined(separator: ","))])") } label: {
                Text("Trennen").font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink).tapTall()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    @ViewBuilder private func nextRow(_ it: LWItem, keys: [String]) -> some View {
        let expanded = opened.contains(it.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                thumb(it, side: 54)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(GlowMotion.swap) { act("GW.focus('\(it.kind)',\(it.index))") }
                } label: {
                    NameValueRow(name: it.name, sub: subLine(it), value: Self.kgText(it, it.rows.firstIndex { !$0.done } ?? 0))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Jetzt machen. Halten und auf eine andere Übung ziehen: Supersatz oder umsortieren")
                Menu {
                    Button { act("GW.focus('\(it.kind)',\(it.index))") } label: { Label("Jetzt machen", systemImage: "play.fill") }
                    if it.kind == "ex" {
                        Button { withAnimation(GlowMotion.swap) { if expanded { opened.remove(it.id) } else { opened.insert(it.id) } } } label: {
                            Label(expanded ? "Sätze ausblenden" : "Sätze vorab eintragen", systemImage: "list.number")
                        }
                    }
                    if it.kind == "ex", let m = data.model { supersetMenu(it, m) }
                    if it.canSwap { Button { swap(it) } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") } }
                    Button { open(it) } label: { Label("Anleitung ansehen", systemImage: "play.circle") }
                    Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Glow.sub)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                        .menuName("Aktionen für \(it.name)")
                }
            }
            if expanded && it.kind == "ex" { sets(it) }
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 12)
        .background(HomeTile.card)
        // Wischen: Tauschen und Entfernen, bei Aufwärmen, Training und Reha (Jonas 2026-12-08)
        .swipeReveal((it.canSwap ? [SwipeAction(label: "Tauschen", symbol: "arrow.triangle.2.circlepath", tint: Color(uiColor: .systemGray)) { swap(it) }] : [])
            + [SwipeAction(label: "Entfernen", symbol: "trash", tint: .red) { remove(it) }], cornerRadius: 0)
        .modifier(ExerciseDragRow(mv: it.mv, keys: keys, label: it.name, drag: drag, perform: dropped))
    }

    // Supersatz per Menü (Jonas 2026-12-20: Ziehen allein fand man nicht): andere offene Übung wählen, beide im Wechsel
    @ViewBuilder private func supersetMenu(_ it: LWItem, _ m: LWModel) -> some View {
        let others = m.all.filter { $0.kind == "ex" && $0.phase == "t" && !$0.done && $0.id != it.id && ($0.group == nil || $0.group != it.group) }
        if it.phase == "t", !others.isEmpty {
            Menu {
                ForEach(others) { o in
                    Button(o.name) { withAnimation(GlowMotion.swap) { act("GW.link(\(o.index),\(it.index))") } }
                }
            } label: { Label("Supersatz mit …", systemImage: "link") }
        }
    }

    private func swap(_ it: LWItem) {
        act(it.kind == "ex" ? "GW.swap(\(it.index))" : "GW.wswap(\(it.index))")
    }

    private func subLine(_ it: LWItem) -> String {
        it.kind == "ex" && it.doneSets > 0 ? "\(it.doneSets) von \(it.sets) Sätzen" : it.sub
    }

    // Ergebnis des Ziehens an die Web-Logik, immer für den Tag des laufenden Trainings
    private func dropped(_ act: String) {
        let p = act.split(separator: ":").map(String.init)
        if p.first == "ord", p.count >= 3 { self.act("GW.ord([\(p[p.count - 1])])") }
        else if p.first == "ss", p.count == 4 { self.act("GW.link(\(p[2]),\(p[3]))") }
    }

    // MARK: Hinzufügen und Erledigt

    @ViewBuilder private func doneList(_ m: LWModel) -> some View {
        let list = m.finished
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(GlowMotion.swap) { showDone.toggle() } } label: {
                    HStack {
                        Text("Erledigt").font(.title3.weight(.semibold)).foregroundStyle(.primary)
                        Text("\(list.count)").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub).monospacedDigit()
                        Spacer()
                        Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub)
                            .rotationEffect(.degrees(showDone ? 0 : -90))
                    }
                    .padding(.horizontal, 6)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showDone {
                    RowCard(list) { it in doneRow(it) }
                }
            }
        }
    }

    @ViewBuilder private func doneRow(_ it: LWItem) -> some View {
        let expanded = opened.contains(it.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Glow.ink).frame(width: 24).accessibilityHidden(true)
                Button {
                    guard it.kind == "ex" else { return }
                    withAnimation(GlowMotion.swap) { if expanded { opened.remove(it.id) } else { opened.insert(it.id) } }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.body.weight(.semibold)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                        Text(doneLine(it)).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Nur Übungen klappen auf; Aufwärmen/Reha sind für VoiceOver kein Knopf
                .accessibilityRemoveTraits(it.kind == "ex" ? [] : .isButton)
                if it.kind == "warm" {
                    Button { act("GW.warm(\(it.index))") } label: {
                        Image(systemName: "arrow.uturn.backward").symbolA11y("arrow.uturn.backward").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub).frame(width: 36, height: 36).tapArea(4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wieder öffnen")
                } else {
                    Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
            }
            if expanded && it.kind == "ex" { sets(it) }
        }
        .padding(.vertical, 12)
    }

    private func doneLine(_ it: LWItem) -> String {
        var parts: [String] = [it.kind == "ex" ? (it.sets == 1 ? "1 Satz" : "\(it.sets) Sätze") : it.sub]
        if let a = it.at, let e = it.end, e > a { parts.append(Self.clock(e.timeIntervalSince(a))) }
        return parts.joined(separator: ", ")
    }

    // MARK: Bausteine

    @ViewBuilder private func thumb(_ it: LWItem, side: CGFloat) -> some View {
        Button { open(it) } label: {
            ExerciseThumb(image: data.thumbs[it.ex], size: side)
            .zoomSource("\(it.kind)-\(it.index)", in: zoom)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(it.name) ansehen")
    }

    private func open(_ it: LWItem) {
        GlowZoom.pending = "\(it.kind)-\(it.index)"
        act("GW.open('\(it.kind)',\(it.index))")
    }

    static func phaseName(_ g: String) -> String { g == "w" ? "Aufwärmen" : g == "r" ? "Reha" : "Training" }

    static func minutes(_ sec: Double) -> String {
        let m = max(1, Int((sec / 60).rounded()))
        return m >= 60 ? "\(m / 60)\u{00A0}h \(m % 60)\u{00A0}min" : "\(m)\u{00A0}min"
    }

    // 8:12 min oder 1:02 h
    static func clock(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return s >= 3600 ? String(format: "%d:%02d h", s / 3600, (s % 3600) / 60) : String(format: "%d:%02d min", s / 60, s % 60)
    }

    // Sätze direkt in der Karte: Nummer, Werte, Haken
    @ViewBuilder private func sets(_ it: LWItem) -> some View {
        let big: Bool = typeSize.isAccessibilitySize
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Satz").fixedSize().frame(width: 38)
                ForEach(Array(it.fields.enumerated()), id: \.offset) { _, f in Text(f).frame(maxWidth: .infinity) }
                Image(systemName: "checkmark").symbolA11y("checkmark").frame(width: 40)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(Glow.sub)
            ForEach(Array(it.rows.enumerated()), id: \.offset) { j, r in
                HStack(spacing: 8) {
                    SetKindMenu(label: r.lab, first: j == 0) { k in act("GW.setKind(\(j),'\(k)',\(it.index))") } tile: {
                        SetKindTile(label: r.lab, done: r.done, side: 38)
                    }
                    ForEach(Array(r.values.enumerated()), id: \.offset) { k, v in
                        SetCell(value: v, done: r.done, name: "Satz \(j + 1), \(it.fields.indices.contains(k) ? Self.unitName(it.fields[k]) : "Wert")") { text in
                            engine.js("GW.val(\(it.index),\(j),\(k),\(jsString(text)))")
                        }
                    }
                    Button {
                        act("GW.tick(\(it.index),\(j))")
                        if !r.done { ticks += 1 }
                    } label: {
                        Image(systemName: "checkmark").symbolA11y("checkmark").font(.headline)
                            .frame(width: 40, height: 38)
                            .tapArea(3)
                            .foregroundStyle(r.done ? Glow.onInk : Glow.sub)
                            .background(r.done ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)),
                                        in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.done ? "Satz \(j + 1): Haken entfernen" : "Satz \(j + 1) abhaken")
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .swipeReveal([
                    SwipeAction(label: "Löschen", symbol: "trash", tint: .red) { act("GW.del(\(it.index),\(j))") },
                ], cornerRadius: HomeTile.small)
            }
            let row: AnyLayout = big ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            row {
                Button { act("GW.add(\(it.index))") } label: {
                    Label("Satz", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false)
                Button { open(it) } label: {
                    Label("Anleitung", systemImage: "play.circle").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false)
                Menu {
                    Button { act("GW.swap(\(it.index))") } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") }
                    Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.subheadline.weight(.semibold)).frame(width: 28, height: 18).menuName("Weitere Aktionen zu \(it.name)")
                }
                .glowStyle(prominent: false)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .padding(.top, 2)
        }
        // Eine Tabelle mit festen Spalten: noch größer passen Zahlen und Haken nicht mehr in ihre Felder
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func remove(_ it: LWItem) {
        withAnimation(GlowMotion.swap) { _ = opened.remove(it.id) }
        act("GW.rm('\(it.kind)',\(it.index))")
    }

    private func act(_ js: String) {
        // Sofort neu lesen: WebKit rechnet der Reihe nach, die Antwort enthält diese Änderung also schon.
        // Beim Abhaken vorher die Seite melden lassen, sonst käme die Pause einen Moment nach der nächsten Karte.
        let push: String = js.contains("GW.tick") || js.contains("GW.warm(") ? "try{glowrepNative.ui.now()}catch(e){}" : ""
        engine.js("(function(){try{\(js);}catch(e){}\(push)})()")
        Task { await data.load(engine) }
    }
}

// MARK: - Satz-Faden (Jonas 2026-12-14): ein Strich pro Satz, gruppiert nach Übung; erledigt gefüllt, der jetzige höher
struct SetThread: View {
    let model: LWModel

    var body: some View {
        let groups: [(done: Int, total: Int, cur: Bool)] = model.all.map { (min($0.doneSets, $0.sets), $0.sets, $0.id == model.cur) }
        let ticks = groups.reduce(0) { $0 + $1.total }
        let doneN = groups.reduce(0) { $0 + $1.done }
        VStack(spacing: 0) {
            Canvas { ctx, size in
                guard ticks > 0 else { return }
                let gaps = CGFloat(max(0, groups.count - 1))
                // Breite pro Strich so, dass alles in eine Zeile passt
                let unit = min(6, (size.width - 12) / (CGFloat(ticks) * 1.75 + gaps * 1.5))
                let w = max(2, unit), gap = unit * 0.75, ggap = unit * 1.5
                var x: CGFloat = 6
                for g in groups {
                    for k in 0..<g.total {
                        let now = g.cur && k == g.done
                        let h: CGFloat = now ? size.height : size.height * 0.62
                        let r = CGRect(x: x, y: (size.height - h) / 2, width: w, height: h)
                        let c: Color = k < g.done || now ? Glow.ink : Color.secondary.opacity(0.3)
                        ctx.fill(Path(roundedRect: r, cornerRadius: w / 2), with: .color(c))
                        x += w + gap
                    }
                    x += ggap - gap
                }
            }
            .frame(height: 22)
        }
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(doneN) von \(ticks) Schritten erledigt" + (model.left > 0 ? ", noch etwa \(LiveWorkout.minutes(model.left))" : ""))
    }
}

// Großer Wert mit − links und + rechts (Jonas 2026-12-14). Halten wiederholt; Tippen auf die Zahl öffnet den Ziffernblock.
struct StepTile: View {
    let value: String
    let unit: String
    let step: (Int) -> Void
    var hint = "Öffnet den Ziffernblock"
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            pm("minus", -1)
            Button(action: edit) {
                VStack(spacing: 0) {
                    Text(value.isEmpty ? "–" : value)
                        .scaledFont(size: 38, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(value.isEmpty ? .tertiary : .primary)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .fixedSize(horizontal: false, vertical: true)      // sonst schrumpft die Zahl bei großer Schrift unter die Einheit
                        .contentTransition(.numericText())
                        .animation(GlowMotion.press, value: value)
                    Text(unit).font(.footnote).foregroundStyle(Glow.sub).lineLimit(1).minimumScaleFactor(0.6)
                        .fixedSize(horizontal: false, vertical: true)      // schrumpft sonst, weil die Zahl die Höhe behält
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(unit), \(value.isEmpty ? "leer" : value)")
            .accessibilityHint(hint)
            pm("plus", 1)
        }
        .padding(10)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .sensoryFeedback(.selection, trigger: value)
    }

    private func pm(_ sf: String, _ dir: Int) -> some View {
        Button { step(dir) } label: {
            Image(systemName: sf).symbolA11y(sf).font(.title2.weight(.medium))
                .frame(width: 54, height: 54)
                .background(HomeTile.knob, in: Circle())
                .foregroundStyle(Glow.ink)
                .contentShape(Circle())
        }
        .buttonStyle(GlowPressStyle(scale: 0.92))
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(dir < 0 ? "Weniger \(unit)" : "Mehr \(unit)")
    }
}

// Name links, Gewicht rechts. Passt das längste Wort daneben nicht ganz hin („Schrägbankdrücken“ auf dem iPhone SE), steht das Gewicht darunter.
struct NameValueRow: View {
    let name: String
    let sub: String
    let value: String?
    @Environment(\.dynamicTypeSize) private var size

    private var word: CGFloat { Self.word(name, size) }
    // Breite des längsten Worts in dieser Schriftgröße
    static func word(_ name: String, _ size: DynamicTypeSize) -> CGFloat {
        let base: UIFont = UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
        let font: UIFont = UIFont.systemFont(ofSize: base.pointSize, weight: .semibold)
        let widths: [CGFloat] = name.split(whereSeparator: { $0 == " " || $0 == "-" }).map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
        return (widths.max() ?? 0).rounded(.up) + 2
    }

    var body: some View {
        if let value {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    texts.frame(minWidth: word, idealWidth: word, maxWidth: .infinity, alignment: .leading)
                    weight(value)
                }
                VStack(alignment: .leading, spacing: 3) { texts; weight(value) }.frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            texts.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func weight(_ v: String) -> some View { Text(v).monospacedDigit().foregroundStyle(.primary).fixedSize() }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.body.weight(.semibold)).foregroundStyle(.primary)
            Text(sub).font(.footnote).foregroundStyle(Glow.sub)
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}

// Derselbe Kreis für alles: einfache Übung = ein Tipp, Übung mit Sätzen = Ring (1 von 3 …)
struct ProgressCheck: View {
    let done: Int
    let total: Int
    let action: () -> Void

    var body: some View {
        let full = done >= total && total > 0
        Button(action: action) {
            ZStack {
                Circle().stroke(Color(uiColor: .tertiaryLabel), lineWidth: 2)
                if total > 1 && !full {
                    Circle().trim(from: 0, to: CGFloat(done) / CGFloat(max(1, total)))
                        .stroke(Glow.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if done > 0 { Text("\(done)").font(.caption2.weight(.bold)).foregroundStyle(Glow.ink).monospacedDigit() }
                }
                if full {
                    Circle().fill(Glow.ink)
                    Image(systemName: "checkmark").symbolA11y("checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Glow.onInk)
                }
            }
            .frame(width: 30, height: 30)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(full ? "Erledigt" : total > 1 ? "\(done) von \(total) Sätzen, nächsten Satz abhaken" : "Abhaken")
        .animation(GlowMotion.swap, value: done)
    }
}

// Beim Antippen eines Satzwerts alles markieren: Tippen ersetzt den Wert. Vorher wurde angehängt,
// aus 5 kg und „20“ wurden 205 kg (KI-Tester 2026-12-23).
@MainActor func selectAllOnFocus() {
    DispatchQueue.main.async {
        UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
    }
}

// Ein Wert im Satz (kg, Wdh, Sek …), direkt eintippen
struct SetCell: View {
    let value: String
    let done: Bool
    var name = "Wert"
    let onChange: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .foregroundStyle(done ? Color.primary : Glow.sub)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
            .focused($focused)
            .accessibilityLabel(name)
            .onAppear { text = value }
            .onChange(of: value) { _, v in if !focused { text = v } }
            .onChange(of: text) { _, v in if focused, v != value { onChange(v) } }
            // Nach der Eingabe die Schreibweise der App zeigen (20.5 -> 20,5, KI-Tester nora)
            .onChange(of: focused) { _, f in if !f, !value.isEmpty { text = value }; if f { selectAllOnFocus() } }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if focused {
                        Spacer()
                        Button("Fertig") { focused = false }.fontWeight(.semibold)
                    }
                }
            }
    }
}

struct PainCheck: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var value = 1

    // Wort und Folge statt Ampelfarben
    private var level: (word: String, text: String) {
        value <= 2 ? ("Weiter wie geplant", "Das ist unauffällig. Mehr Gewicht ist erlaubt.")
        : value <= 4 ? ("Gewicht halten", "Nicht steigern. Morgen früh sollte es sich wieder wie vorher anfühlen.")
        : ("Beim nächsten Mal leichter", "Nimm 20 bis 30 Prozent weniger oder eine andere Übung und sprich mit deiner Physio.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: node.str("q") ?? "Wie hat es sich angefühlt?", meaning: "Der stärkste Schmerz im Training oder direkt danach zählt.")
            VStack(alignment: .leading, spacing: 14) {
                ValueText(value: "\(value)", unit: "von 10", size: 56)
                HStack(spacing: 4) {
                    ForEach(0...10, id: \.self) { i in
                        Button { withAnimation(GlowMotion.swap) { value = i } } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(i <= value ? Glow.ink : HomeTile.track)
                                    .frame(height: 10 + CGFloat(i) * 3)
                                Text("\(i)").font(.footnote.weight(value == i ? .bold : .regular)).monospacedDigit()
                                    .foregroundStyle(value == i ? Color.primary : Glow.sub).fixedSize()
                            }
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .bottom)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                // Elf Zahlen nebeneinander: noch größer werden sie breiter als der Bildschirm und schieben die ganze Seite hinaus
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                // VoiceOver: eine Skala zum Wischen nach oben/unten statt 11 einzelner Zahlen (HIG accessibility.md)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Schmerz von 0 bis 10")
                .accessibilityValue("\(value), \(level.word)")
                .accessibilityAdjustableAction { d in
                    switch d {
                    case .increment: if value < 10 { value += 1 }
                    case .decrement: if value > 0 { value -= 1 }
                    @unknown default: break
                    }
                }
            }
            .modifier(TileBack())
            NoteTile(title: level.word, text: level.text)
            Button("Speichern und Zusammenfassung ansehen") {
                engine.js("(function(){var r=document.getElementById('painR');if(r){r.value=\(value);painUI(\(value));}var b=document.getElementById('painSave');if(b)b.click();})()")
            }
            .buttonStyle(NowPrimaryStyle())
        }
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { value = Int(node.num("v") ?? 1) }
    }
}

// MARK: - Anstrengung nach dem Training (Jonas 2026-12-09)
// Session-RPE 0–10 (Foster 2001): ein Tipp. Wird in der Einheit gespeichert (Web-App, synchronisiert) und
// korrigiert in Swift den Kraft-Ausgleich der Belastung, weil der Puls Kraftsätze schlecht misst.
struct EffortPicker: View {
    let sid: String
    let day: String
    let initial: Int?
    @EnvironmentObject var engine: GlowrepEngine
    @State private var value = 0
    // vier Worte stehen für 3, 6, 8 und 10 auf der Skala
    private static let steps: [(Int, String)] = [(3, "Leicht"), (6, "Passend"), (8, "Schwer"), (10, "Am Limit")]

    var body: some View {
        VStack(spacing: 10) {
            Text("Wie schwer war es?").font(.body.weight(.semibold)).accessibilityAddTraits(.isHeader)
            // Vier in einer Reihe, bei großer Schrift zwei und zwei, bei sehr großer untereinander
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ForEach(Self.steps, id: \.0) { choice($0) } }
                VStack(spacing: 8) {
                    HStack(spacing: 8) { ForEach(Self.steps.prefix(2), id: \.0) { choice($0) } }
                    HStack(spacing: 8) { ForEach(Self.steps.suffix(2), id: \.0) { choice($0) } }
                }
                VStack(spacing: 8) { ForEach(Self.steps, id: \.0) { choice($0) } }
            }
            Text(value == 0 ? "Damit rechnet celado deine Belastung genauer." : "Gespeichert, deine Belastung ist jetzt genauer.")
                .font(.footnote).foregroundStyle(Glow.sub).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 14)
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { if value == 0, let i = initial { value = i <= 4 ? 3 : i <= 6 ? 6 : i <= 8 ? 8 : 10 } }
    }

    private func choice(_ s: (Int, String)) -> some View {
        let on: Bool = value == s.0
        return Button { pick(s.0) } label: {
            Text(s.1).font(.subheadline.weight(on ? .semibold : .regular)).fixedSize()
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 48)
                .background(on ? Glow.ink : HomeTile.card, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(TilePress())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func pick(_ v: Int) {
        withAnimation(GlowMotion.swap) { value = v }
        engine.js("(function(){var s=S.sessions[\(jsString(sid))];if(s){s.rpe=\(v);persist('session',\(jsString(sid)));}})()")
        CoachRPE.set(day, v)
        GlowrepCoach.shared.recompute()
    }
}

// MARK: - Wischaktionen außerhalb einer List (Jonas 2026-12-08)
// Nach links wischen zeigt Knöpfe (z. B. Tauschen, Entfernen), weit wischen löst den letzten (roten) direkt aus.
// Funktioniert in ScrollView und in einer einzelnen List-Zeile; senkrechtes Scrollen bleibt frei.
struct SwipeAction {
    let label: String
    let symbol: String
    let tint: Color
    let run: () -> Void
}

struct SwipeReveal: ViewModifier {
    let actions: [SwipeAction]
    var cornerRadius: CGFloat = HomeTile.inner
    @State private var offset: CGFloat = 0
    @State private var open = false
    @State private var tracking: Bool?
    private let width: CGFloat = 76

    func body(content: Content) -> some View {
        let total = CGFloat(actions.count) * width
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                HStack(spacing: 0) {
                    ForEach(Array(actions.enumerated()), id: \.offset) { _, a in
                        Button {
                            close()
                            a.run()
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: a.symbol).symbolA11y(a.symbol).font(.body.weight(.semibold))
                                Text(a.label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.horizontal, 3)
                            }
                            .foregroundStyle(.white)
                            .frame(width: width)
                            .frame(maxHeight: .infinity)
                            .background(a.tint)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(a.label)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .opacity(offset < -4 ? 1 : 0)
            }
            .modifier(HSwipe(minDistance: 14, changed: { dx, dy in swipeChanged(dx, dy, total) },
                             ended: { dx, pred in swipeEnded(dx, pred, total) }))
            .simultaneousGesture(TapGesture().onEnded { if open { close() } })
            .accessibilityActions {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, a in
                    Button(a.label) { a.run() }
                }
            }
    }

    private func swipeChanged(_ dx: CGFloat, _ dy: CGFloat, _ total: CGFloat) {
        if tracking == nil { tracking = abs(dx) > abs(dy) * 1.2 }
        guard tracking == true else { return }
        let base: CGFloat = open ? -total : 0
        let x: CGFloat = base + dx
        offset = x < -total ? -total - GlowMotion.rubber(-total - x, limit: 90) : min(0, x)
    }

    private func swipeEnded(_ dx: CGFloat, _ predicted: CGFloat, _ total: CGFloat) {
        defer { tracking = nil }
        guard tracking == true else { return }
        let base: CGFloat = open ? -total : 0
        let end = base + predicted
        if end < -total - 120, let last = actions.last {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            close()
            last.run()
            return
        }
        let opens: Bool = end < -total / 2
        let goal: CGFloat = opens ? -total : 0
        // HSwipe schätzt 0,25 s voraus: daraus wieder das Tempo des Fingers
        withAnimation(GlowMotion.release(from: offset, to: goal, velocity: (predicted - dx) * 4)) {
            open = opens
            offset = goal
        }
    }

    private func close() {
        withAnimation(GlowMotion.swap) { open = false; offset = 0 }
    }
}

// MARK: - Gesten, die das Scrollen nicht blockieren (Jonas 2026-12-14: im Training hing das Scrollen)
// Seit iOS 18 hält eine SwiftUI-DragGesture/LongPress-Geste auf einer Zeile in einer ScrollView das Scrollen fest,
// sobald der Finger auf dieser Zeile startet (bekanntes Problem, Apple-Forum 760035). Ab iOS 18 laufen die Gesten
// deshalb als UIKit-Erkenner: der waagerechte Wisch beginnt nur bei klar waagerechter Bewegung, das Halten-und-Ziehen
// erst nach 0,45 s ohne Bewegung. Senkrecht gehört der Finger sofort der ScrollView. iOS 17 behält die alten Gesten.

/// Waagerechtes Wischen. changed(dx, dy), ended(dx, vorhergesagtes dx)
struct HSwipe: ViewModifier {
    var minDistance: CGFloat = 10
    var ratio: CGFloat = 1.2
    let changed: (CGFloat, CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.gesture(HPanRecognizer(ratio: ratio, changed: changed, ended: ended))
        } else {
            content.simultaneousGesture(
                DragGesture(minimumDistance: minDistance)
                    .onChanged { v in MainActor.assumeIsolated { changed(v.translation.width, v.translation.height) } }
                    .onEnded { v in MainActor.assumeIsolated { ended(v.translation.width, v.predictedEndTranslation.width) } }
            )
        }
    }
}

@available(iOS 18, *)
struct HPanRecognizer: UIGestureRecognizerRepresentable {
    var ratio: CGFloat
    let changed: (CGFloat, CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(ratio: ratio) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        let t = r.translation(in: r.view)
        switch r.state {
        case .began, .changed:
            changed(t.x, t.y)
        case .ended:
            let v = r.velocity(in: r.view)
            ended(t.x, t.x + v.x * 0.25)
        case .cancelled, .failed:
            ended(t.x, t.x)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let ratio: CGFloat
        init(ratio: CGFloat) { self.ratio = ratio }
        // nur bei klar waagerechter Bewegung starten, sonst scrollt die Seite
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y) * ratio
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// Halten, dann ziehen. Punkte in globalen Koordinaten; ended(true) = losgelassen, ended(false) = abgebrochen
@available(iOS 18, *)
struct HoldDragRecognizer: UIGestureRecognizerRepresentable {
    var duration: Double = 0.45
    let began: (CGPoint) -> Void
    let changed: (CGPoint) -> Void
    let ended: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = duration
        g.allowableMovement = 8
        return g
    }

    func handleUIGestureRecognizerAction(_ r: UILongPressGestureRecognizer, context: Context) {
        let p = context.converter.location(in: .global)
        switch r.state {
        case .began: began(p)
        case .changed: changed(p)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}

extension View {
    func swipeReveal(_ actions: [SwipeAction], cornerRadius: CGFloat = HomeTile.inner) -> some View {
        modifier(SwipeReveal(actions: actions, cornerRadius: cornerRadius))
    }
}

// MARK: - Satz-Art (Jonas 2026-12-08): Auswahl mit Erklärung, im Feld steht das Kürzel
struct SetKind {
    let code: String, short: String, title: String, info: String, symbol: String
    static let all: [SetKind] = [
        SetKind(code: "", short: "1, 2, 3 …", title: "Normaler Satz", info: "Zählt voll für deinen Fortschritt", symbol: "number"),
        SetKind(code: "w", short: "AW", title: "Aufwärmsatz (AW)", info: "Leichter Satz vorab, zählt nicht ins Volumen", symbol: "flame"),
        SetKind(code: "d", short: "D", title: "Drop-Satz (D)", info: "Ohne Pause mit weniger Gewicht weitermachen", symbol: "arrow.down.right"),
        SetKind(code: "f", short: "V", title: "Bis zum Versagen (V)", info: "Bis keine saubere Wiederholung mehr geht", symbol: "bolt.fill"),
    ]
    static func code(for label: String) -> String {
        switch label { case "AW": return "w"; case "D": return "d"; case "V": return "f"; default: return "" }
    }
    // Die Art sagt das Kürzel, Farbe heißt nur „erledigt“ (kein Orange, Lila, Rot)
    static func color(done: Bool) -> Color { done ? Glow.ink : Glow.sub }
}

struct SetKindTile: View {
    let label: String
    let done: Bool
    var side: CGFloat = 30
    var body: some View {
        let c = SetKind.color(done: done)
        Text(label).font(.subheadline.weight(.bold)).monospacedDigit().minimumScaleFactor(0.7)
            .frame(width: side, height: side)
            .foregroundStyle(c)
            .background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: side * 0.28, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct SetKindMenu<Tile: View>: View {
    let label: String
    var first: Bool = true      // Aufwärmsatz nur als erster Satz (Jonas 2026-12-14)
    let pick: (String) -> Void
    @ViewBuilder let tile: () -> Tile
    var body: some View {
        let cur = SetKind.code(for: label)
        Menu {
            Section("Satz-Art") {
                ForEach(SetKind.all.filter { first || $0.code != "w" || $0.code == cur }, id: \.code) { k in
                    Button { pick(k.code) } label: {
                        Label {
                            Text(k.title)
                            Text(k.info)
                        } icon: {
                            Image(systemName: k.code == cur ? "checkmark" : k.symbol).symbolA11y(k.code == cur ? "checkmark" : k.symbol)
                        }
                    }
                }
            }
        } label: {
            tile().menuName("Satz \(label), Art wählen", value: SetKind.all.first { $0.code == cur }?.title ?? "Normaler Satz")
        }
        .menuOrder(.fixed)
    }
}

// MARK: - Gerät/Variante mit Beispielbild wählen (Jonas 2026-12-08)
struct VariantPicker: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var thumbs: [String: UIImage] = [:]

    var body: some View {
        let opts = node.list("options")
        let cur = node.str("value")
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Welche Variante?", meaning: "Verlauf und Gewichte merkt sich celado für jede einzeln.")
                    TileGrid {
                        ForEach(Array(opts.enumerated()), id: \.offset) { _, o in
                            let v = o.str("v") ?? ""
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                if v != cur { engine.set(node.str("act"), v) }
                                dismiss()
                            } label: {
                                PictureTile(title: o.str("label") ?? "", selected: v == cur) {
                                    if let img = thumbs[v] { Image(uiImage: img).resizable().scaledToFill() }
                                    else { Image(systemName: "figure.strengthtraining.traditional").font(.title).foregroundStyle(.tertiary) }
                                }
                            }
                            .buttonStyle(TilePress())
                        }
                    }
                }
                .padding(16)
                Text("Der Wechsel gilt für heute. Übungen aus deinem Plan kannst du danach dauerhaft ändern.")
                    .font(.footnote).foregroundStyle(Glow.sub).padding(.horizontal, 20).padding(.bottom, 24)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(node.str("label") ?? "Variante")
            .inlineBar()
            .toolbar {
                SheetClose { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task(id: engine.dark) {
            let ids = opts.compactMap { $0.str("v") }.map { "\"\($0)\"" }.joined(separator: ",")
            guard let o = await engine.json("GW.thumbs([\(ids)])") as? [String: Any] else { return }
            var t: [String: UIImage] = [:]
            for (k, v) in o { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { t[k] = img } }
            thumbs = t
        }
    }
}

// MARK: - Infozeile der Übung (Jonas 2026-12-08): kurz „3 × 8–10 Wdh“, Rest erklärt im ⓘ
struct InfoLine: View {
    let node: UINode

    static func labels(_ n: UINode) -> [String] { n.list("items").compactMap { $0.str("label") } }

    static func short(_ n: UINode) -> String {
        let l = labels(n)
        let sets = l.first { $0.hasSuffix("Sätze") }?.replacingOccurrences(of: " Sätze", with: "")
        let reps = l.first { !$0.hasPrefix("ca.") && !$0.hasSuffix("Sätze") && !$0.hasPrefix("RIR") && !$0.hasPrefix("Pause") && $0 != "direkt weiter" }
        if let s = sets, let r = reps { return "\(s) × \(r)" }
        return reps ?? l.first ?? ""
    }

    static func kg(_ v: Double) -> String {
        let s = v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: "%g", v)
        return s.replacingOccurrences(of: ".", with: ",")
    }

    var body: some View {
        let l = Self.labels(node)
        let dur = l.first { $0.hasPrefix("ca.") }
        let rir = l.first { $0.hasPrefix("RIR ") }.map { String($0.dropFirst(4)) }
        let pause = l.first { $0.hasPrefix("Pause ") }.map { String($0.dropFirst(6)) } ?? (l.contains("direkt weiter") ? "keine, direkt weiter" : nil)
        VStack(alignment: .leading, spacing: 14) {
            if let d = dur { row("clock", "Dauer", "\(d) für alle Sätze") }
            if let r = rir {
                row("gauge.with.dots.needle.67percent", "\(r) Wiederholungen in Reserve",
                    "Hör jeden Satz so auf, dass noch \(r) saubere Wiederholungen gegangen wären. In Trainings-Apps heißt das RIR.")
            }
            if let p = pause { row("timer", "Pause \(p)", "Startet nach jedem Satz von selbst. Ändern: in den Einstellungen unter Pausen, oder in der Pause „+15 s“ lange drücken.") }
        }
        .padding(18)
        .frame(width: 300, alignment: .leading)
    }

    private func row(_ sf: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: sf).symbolA11y(sf).font(.body.weight(.semibold)).foregroundStyle(Glow.sub).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// Mikrofon rechts neben dem Hauptknopf (Training per Sprache, GlowrepVoice.swift)
struct VoiceMicBeside: ViewModifier {
    func body(content: Content) -> some View {
        HStack(spacing: 10) {
            content
            VoiceMicButton()
        }
    }
}

// MARK: - „Satz erkannt“ von der Uhr (Jonas 2026-12-19)
// Oben eingeblendet (Wurzel und Trainings-Dialog): was die Uhr erkannt hat, „Kein Satz“ / „Stimmt“
// und ein Strich, der bis zum Eintragen abläuft. Danach kurz „Satz eingetragen“ mit „Ändern“.
struct WatchDetectBanner: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var det = WatchDetect.shared
    @Namespace private var glass

    // Eingetragen: Die Karte zieht sich zu einem kleinen Glas-Tropfen zusammen (Jonas 2026-12-30)
    var body: some View {
        GlassGroup {
            if let it = det.item {
                if it.logged {
                    drop(it).glassDrop(Capsule(), id: "satz", in: glass).transition(change)
                } else {
                    card(it).glassDrop(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous), id: "satz", in: glass).transition(change)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .sensoryFeedback(.impact(weight: .medium), trigger: det.item?.ref) { _, new in new != nil }
        .sensoryFeedback(.success, trigger: det.item?.logged) { _, new in new == true }
        .accessibilityElement(children: .contain)
    }

    private var change: AnyTransition {
        GlowMotion.calm ? .opacity : AnyTransition.scale(scale: 0.8, anchor: .top).combined(with: .opacity)
    }

    private func drop(_ it: WatchDetect.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").symbolA11y("checkmark.circle.fill").font(.title3).foregroundStyle(Glow.ink)
            Text("Eingetragen").font(.subheadline.weight(.semibold))
                .accessibilityLabel("Satz eingetragen. " + Self.detail(it))
            Button {
                det.dismiss()
                if engine.live != nil { engine.liveOpen = true }
            } label: {
                Text("Ändern").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).tapArea(12)
            }
            .buttonStyle(.plain)
        }
        .fixedSize()
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 12)
    }

    private func card(_ it: WatchDetect.Item) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "applewatch.radiowaves.left.and.right").symbolA11y("applewatch.radiowaves.left.and.right")
                    .font(.title2).foregroundStyle(Glow.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Satz erkannt").font(.subheadline.weight(.semibold))
                    Text(Self.detail(it)).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { det.answer(false) } label: {
                    Text("Kein Satz").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button { det.answer(true) } label: {
                    Label("Stimmt", systemImage: "checkmark").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Glow.ink)
            }
            .controlSize(.large)
            DetectCountdown(until: it.until)
        }
        .padding(14)
    }

    static func detail(_ it: WatchDetect.Item) -> String {
        var parts = [it.name]
        if let r = it.reps, r > 0 { parts.append("\(r) Wdh") }
        if let kg = it.kg, kg > 0 {
            let s = kg == kg.rounded() ? String(Int(kg)) : String(format: "%.2f", kg)
                .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
                .replacingOccurrences(of: ".", with: ",")
            parts.append("\(s)\u{00A0}kg")
        }
        return parts.joined(separator: " · ")
    }
}

/// Ablaufender Strich + „Wird in 7 s eingetragen“ (nur dieser Teil zeichnet laufend neu)
private struct DetectCountdown: View {
    let until: Date?

    var body: some View {
        if let until {
            TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                let left = max(0, until.timeIntervalSince(ctx.date))
                VStack(alignment: .leading, spacing: 4) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.08))
                            Capsule().fill(Glow.ink).frame(width: g.size.width * min(1, left / 10))
                        }
                    }
                    .frame(height: 4)
                    Text("Wird in \(Int(left.rounded(.up))) s eingetragen")
                        .font(.caption)
                        .foregroundStyle(Glow.sub)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("Wird auf der Uhr gerade geändert")
                .font(.caption)
                .foregroundStyle(Glow.sub)
        }
    }
}
