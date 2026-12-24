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

struct LWModel {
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

@MainActor
final class LiveWorkoutData: ObservableObject {
    @Published var model: LWModel?
    @Published var thumbs: [String: UIImage] = [:]
    private var pending: Task<Void, Never>?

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
                              mv: g == "t" ? x["mv"] as? String : nil, phase: g, canSwap: x["swap"] as? Bool ?? true)
            }
            return LWBlock(id: g, title: b["t"] as? String ?? "", items: items,
                           ended: b["ended"] as? Bool ?? false, from: date(b["a"]), to: date(b["b"]))
        }
        model = m
        await loadThumbs(engine, m)
    }

    private func loadThumbs(_ engine: GlowrepEngine, _ m: LWModel) async {
        let missing = Array(Set(m.blocks.flatMap { $0.items.map(\.ex) }.filter { !$0.isEmpty && thumbs[$0] == nil }))
        guard !missing.isEmpty else { return }
        let list = missing.map { "\"\($0)\"" }.joined(separator: ",")
        guard let o = await engine.json("GW.thumbs([\(list)])") as? [String: Any] else { return }
        var t = thumbs
        for (k, v) in o { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { t[k] = img } }
        thumbs = t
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
    @State private var pad: PadTarget?      // Ziffernblock für den aktuellen Satz
    @State private var restFact: Fact?     // „Gut zu wissen“ in der langen Satzpause (GlowrepFacts.swift)
    @State private var restOver = false     // Pausenzeit abgelaufen (Uhr zählt ins Minus weiter): Figur kommt zurück
    @Environment(\.wideLayout) private var wide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let m = data.model {
                        // Satz-Faden (Jonas 2026-12-14, Entwurf „ein Ding nach dem anderen“): ein Strich pro Satz
                        SetThread(model: m).id(ScrollToNow.top)
                        // Pause steht NICHT mehr hier im Fluss: sie schob die Sätze nach unten, man tippte daneben
                        // (KI-Tester Nachttest 2026-12-15). Sie schwebt jetzt unten an der Stelle von „Satz fertig“.
                        nowCard(m)
                        upNext(m)
                        // Freies Training: die nächste Übung gleich hier anhängen, nicht nur über „…“ (Jonas 2026-12-19)
                        if m.free, m.current != nil {
                            Button { act("GW.addEx()") } label: {
                                Label("Nächste Übung hinzufügen", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 2)
                            }
                            .glowStyle(prominent: false)
                            .buttonBorderShape(.capsule)
                        }
                        doneList(m)
                        if m.skipped > 0 {
                            Button { act("GW.unskip()") } label: {
                                Text(m.skipped == 1 ? "1 entfernte Übung wiederherstellen" : "\(m.skipped) entfernte Übungen wiederherstellen")
                                    .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                        if m.any, m.current != nil {
                            Button { askFinish = true } label: {
                                Label("Training abschließen", systemImage: "flag.checkered").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                            }
                            .glowStyle(prominent: false)
                            .buttonBorderShape(.capsule)
                        }
                        // Sichtbar statt nur im …-Menü (Jonas 2026-12-14)
                        if !m.any {
                            Button(role: .destructive) { askEnd = true } label: {
                                Label("Training beenden", systemImage: "stop.fill").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).tapArea(6)
                            }
                            .buttonStyle(.borderless)
                        }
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
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                // Platz für „Fertig“ über der Tastatur, sonst liegt es auf dem Haken des Satzes (KI-Tester 2026-12-24)
                if keyboard { Color.clear.frame(height: 56).allowsHitTesting(false) }
                else if let t = engine.timer { restPanel(t) }
                else if let m = data.model, let cur = m.current { mainButton(cur) }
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
                        Text(data.model?.title ?? "Training").font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                        Image(systemName: "ellipsis").symbolA11y("ellipsis").fontWeight(.semibold)
                    }
                    .accessibilityLabel("Weitere Aktionen")
                }
            }
            .confirmationDialog("Training schon abschließen?", isPresented: $askFinish, titleVisibility: .visible) {
                Button("Abschließen und speichern") { engine.closeLive(then: "openFinish()") }
                Button("Weiter trainieren", role: .cancel) { }
            } message: {
                Text("Es sind noch Übungen oder Sätze offen. Deine erledigten Sätze werden gespeichert.")
            }
            .confirmationDialog("Training beenden?", isPresented: $askEnd, titleVisibility: .visible) {
                Button((data.model?.any ?? false) ? "Beenden und speichern" : "Training beenden", role: (data.model?.any ?? false) ? ButtonRole?.none : ButtonRole.destructive) {
                    engine.closeLive(tap: "live:end")
                }
                Button("Weiter trainieren", role: .cancel) { }
            } message: {
                Text((data.model?.any ?? false) ? "Deine erledigten Sätze werden gespeichert." : "Du hast noch keinen Satz gemacht. Das Training wird nicht gespeichert.")
            }
        }
        .overlay { padLayer }
        .overlay(alignment: .top) { WatchDetectBanner() }
        // Hinweise (z. B. „Bitte erst die Wiederholungen eintragen“) auch im Live-Blatt zeigen: die Hauptansicht liegt dahinter (KI-Tester 2026-12-23)
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(.snappy, value: engine.toast) }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(drag.active || pad != nil)
        // Übungsseite, Auswahl beim Hinzufügen/Tauschen: als Sheet über dem Dialog
        .sheet(isPresented: Binding(get: { engine.liveOpen && engine.sheetShown.wrappedValue },
                                    set: { engine.sheetShown.wrappedValue = $0 })) {
            SheetScreen().environmentObject(engine).environment(\.glowZoom, zoom)
        }
        .task { await data.load(engine) }
        .onReceive(engine.$app) { _ in data.schedule(engine) }
        .onReceive(engine.$timer) { _ in data.schedule(engine) }
        .sensoryFeedback(.success, trigger: ticks)
        .sensoryFeedback(.selection, trigger: drag.feedbackKey)
    }

    // MARK: Pause

    // Pause: schwebende Leiste unten (Ring, Restzeit, +15/Überspringen). Liegt über dem Inhalt,
    // damit sich beim Start der Pause nichts verschiebt.
    // Große Schrift: Knöpfe unter die Zeit, sonst wurde die Restzeit abgeschnitten (KI-Tester 2026-12-24)
    @ViewBuilder private func restPanel(_ t: UINode) -> some View {
        // auch auf schmalen iPhones (SE, 16e): dort brach die Zeit um und der Name wurde zu „Da-nac…“ (KI-Tester 2026-12-24)
        let big = typeSize >= .xxxLarge || UIScreen.main.bounds.width < 380
            || (data.model?.current?.name.count ?? 0) > 16   // lange Namen: Knöpfe darunter statt „Schräg-/bank-Br…“
        VStack(alignment: .leading, spacing: 8) {
            if let f = restFact, !restOver, let text = f.pause {
                RestFact(text: text)
                Divider()
            }
            restLine(t, big: big)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 28)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: 640)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func restLine(_ t: UINode, big: Bool) -> some View {
        let lay: AnyLayout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        lay {
            HStack(spacing: 14) {
                RestRing(node: t, side: 44, plain: true)
                VStack(alignment: .leading, spacing: 0) {
                    RestLeft(node: t).scaledFont(size: 28, weight: .semibold, design: .rounded).fixedSize()
                    // Was nach der Pause kommt: so merkt man den Wechsel zur nächsten Übung (Jonas 2026-12-20)
                    RestNote(node: t, text: data.model?.current.map { "Danach: \($0.name)" } ?? (t.str("label") ?? "Pause"),
                             over: data.model?.current.map { "Pause vorbei. Jetzt: \($0.name)" } ?? "Pause vorbei")
                        .font(.footnote).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(1)
            }
            if !big { Spacer(minLength: 8) }
            RestButtons(node: t)
        }
    }

    // Nur in Pausen ab 60 Sekunden, je Übung höchstens einmal und nur, wo genug Platz ist: Die Leiste wird höher
    // und darf Gewicht und Wiederholungen nicht verdecken (iPhone SE und mini, große Schrift: kein Fakt)
    private func showFact() async {
        guard restEnd > 0 else { restFact = nil; return }
        guard (engine.timer?.num("total") ?? 0) >= 60, typeSize < .xxLarge, UIScreen.main.bounds.height >= 840 else { return }
        try? await Task.sleep(for: .milliseconds(500))   // erst danach weiß das Modell, welche Übung als Nächstes dran ist
        guard !Task.isCancelled, let it = data.model?.current, it.kind == "ex",
              let f = FactStore.shared.pause(it.ex, name: it.name) else { return }
        withAnimation(.smooth(duration: 0.35)) { restFact = f }
    }

    private var restEnd: Double { engine.timer?.num("end") ?? 0 }
    private var calm: Bool { restEnd > 0 && !restOver }

    private func watchRest() async {
        restOver = false
        guard restEnd > 0 else { return }
        let left = restEnd / 1000 - Date().timeIntervalSince1970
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
                          fields: it.fields, values: it.fields.indices.map { v.indices.contains($0) ? v[$0] : "" }, start: k)
        withAnimation(.snappy(duration: 0.25)) { pad = t }
    }

    private func closePad(_ t: PadTarget, _ values: [Int: String], done: Bool) {
        var js = values.sorted { $0.key < $1.key }.map { "GW.val(\(t.index),\(t.row),\($0.key),\(jsString($0.value)));" }.joined()
        if done { js += "GW.tick(\(t.index),\(t.row));"; ticks += 1 }
        if !js.isEmpty { act(js) }
        withAnimation(.snappy(duration: 0.25)) { pad = nil }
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

    // Übungen als Stapel (Jonas 2026-12-23): die nächste schaut dahinter hervor, die fertige fliegt nach oben weg.
    // ForEach statt .id: so behält die wegfliegende Karte ihren zIndex und liegt über der neuen.
    @ViewBuilder private func nowCard(_ m: LWModel) -> some View {
        let more = !m.upcoming.isEmpty && m.current != nil
        ZStack(alignment: .top) {
            if more {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(red: 0.24, green: 0.28, blue: 0.37))
                    .frame(height: 120)
                    .padding(.horizontal, 14)
                    .opacity(calm ? 0 : 1)
                    .zIndex(-10_000)
                    .accessibilityHidden(true)
            }
            if m.empty {
                emptyState
            } else if m.current == nil {
                allDone(m).transition(.opacity).zIndex(Double(-m.card))
            }
            ForEach(m.current.map { [$0] } ?? []) { it in
                stage(it, m)
                    .background(Glow.bg, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .padding(.top, more ? 10 : 0)
                    .transition(.workoutCard(reduceMotion: reduceMotion))
                    .zIndex(Double(-m.card))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.55), value: m.card)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.28), value: calm)
        .task(id: restEnd) { await watchRest() }
        .task(id: restEnd > 0) { await showFact() }
    }

    // iPhone SE und große Schrift: niedrigere Figur, sonst liegen Wiederholungen und „+“ unter „Satz fertig“ (KI-Tester 2026-12-24)
    private var stageHeight: CGFloat {
        UIScreen.main.bounds.height < 700 || typeSize >= .xxxLarge ? 120 : 190
    }

    // Die eine Karte für alles, was gerade dran ist (Jonas 2026-12-23: Aufwärmen und Reha hatten eine zweite Ansicht mit
    // stehendem Bild). Oben immer Figur, Name und Menü, darunter der Arbeitsteil: bei Übungen „Satz 2 von 3“ und die großen
    // Werte mit − und + (Jonas 2026-12-14, Variante B), bei Aufwärmen und Reha die Dosis. Abhaken über den Knopf unten.
    @ViewBuilder private func stage(_ it: LWItem, _ m: LWModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Die Figur bewegt sich direkt hier (Jonas 2026-12-20: vorher ein stehendes Bild mit Play-Knopf, das in eine
            // zweite Übungsseite mit eigener Satz-Eingabe führte). „Anleitung“ zeigt nur Erklärung und Muskeln.
            ZStack(alignment: .bottomTrailing) {
                ExerciseStage(exercise: it.ex)
                    .frame(maxWidth: .infinity)
                    .frame(height: stageHeight)
                Button { open(it) } label: {
                    Label("Anleitung", systemImage: "list.bullet.rectangle").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.black.opacity(0.4), in: Capsule())
                        .fixedSize()
                }
                .buttonStyle(.plain)
                .padding(10)
                .accessibilityLabel("Anleitung für \(it.name)")
            }
            .background(Color(red: 0.11, green: 0.13, blue: 0.19))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            // In der Pause tritt die Figur zurück; ist die Zeit um, federt sie wieder vor
            .scaleEffect(calm && !reduceMotion ? 0.8 : 1)
            .opacity(calm ? 0.6 : 1)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(it.name).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Menu { nowMenu(it, m) } label: {
                        Image(systemName: "ellipsis").symbolA11y("ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(width: 36, height: 36).background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    }
                    .accessibilityLabel("Aktionen für \(it.name)")
                }
                if it.kind == "ex" { setCount(it) } else { prepHead(it) }
                if let g = it.group, let others = Optional(m.all.filter { $0.group == g && $0.id != it.id }), !others.isEmpty {
                    Label("\(it.groupName ?? "Supersatz") mit \(others.map(\.name).joined(separator: ", "))", systemImage: "link")
                        .font(.caption.weight(.semibold)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            if it.kind == "ex" { setWork(it) } else { prepWork(it, m) }
        }
    }

    @ViewBuilder private func nowMenu(_ it: LWItem, _ m: LWModel) -> some View {
        Button { open(it) } label: { Label("Anleitung ansehen", systemImage: "play.circle") }
        if it.kind == "ex" {
            Button { act("GW.add(\(it.index))") } label: { Label("Satz hinzufügen", systemImage: "plus") }
            if it.rows.count > 1 { Button { act("GW.fewer(\(it.index))") } label: { Label("Einen Satz weniger", systemImage: "minus") } }
            supersetMenu(it, m)
            Button { withAnimation(.snappy) { if allSets.contains(it.id) { allSets.remove(it.id) } else { allSets.insert(it.id) } } } label: {
                Label(allSets.contains(it.id) ? "Nur aktuellen Satz zeigen" : "Alle Sätze bearbeiten", systemImage: "list.number")
            }
        }
        if it.canSwap { Button { swap(it) } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") } }
        Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
    }

    // Aufwärmen und Reha: Teil des Trainings und die Zeit bei dieser Übung, dort wo sonst „Satz 2 von 3“ steht
    private func prepHead(_ it: LWItem) -> some View {
        HStack(spacing: 10) {
            Text(Self.phaseName(it.phase)).font(.headline).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 8)
            if let a = it.at {
                HStack(spacing: 4) {
                    Image(systemName: "stopwatch").symbolA11y("stopwatch")
                    Text(a, style: .timer).monospacedDigit().accessibilityLabel("Zeit bei dieser Übung")
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 34)
    }

    // Dosis groß auf derselben Fläche wie die Werte einer Übung
    @ViewBuilder private func prepWork(_ it: LWItem, _ m: LWModel) -> some View {
        if !it.sub.isEmpty {
            Text(it.sub).font(.title2.weight(.semibold)).fontDesign(.rounded).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 56)
                .padding(10)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        if it.phase == "w", m.phase == "w" {
            // als echter Knopf erkennbar (KI-Tester: wirkte wie eine Textzeile)
            Button { act("GW.endWarm()") } label: {
                Label("Restliches Aufwärmen überspringen", systemImage: "forward.end").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
            }
            .glowStyle(prominent: false)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
        }
    }

    @ViewBuilder private func setCount(_ it: LWItem) -> some View {
        let j = it.rows.firstIndex(where: { !$0.done })
        // Satzzahl direkt hier ändern: − streicht den letzten offenen Satz, + hängt einen an (Jonas 2026-12-20)
        HStack(spacing: 10) {
            Text(j.map { "Satz \($0 + 1) von \(it.rows.count)" } ?? "Alle Sätze erledigt")
                .font(.headline).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 8)
            Button { act("GW.fewer(\(it.index))") } label: {
                Image(systemName: "minus").symbolA11y("minus").font(.subheadline.weight(.bold)).frame(width: 34, height: 34)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    .tapArea(5)
            }
            .buttonStyle(.plain)
            .disabled(it.rows.count <= 1 || j == nil)
            .opacity(it.rows.count <= 1 || j == nil ? 0.35 : 1)
            .accessibilityLabel("Einen Satz weniger")
            Button { act("GW.add(\(it.index))") } label: {
                Image(systemName: "plus").symbolA11y("plus").font(.subheadline.weight(.bold)).frame(width: 34, height: 34)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    .tapArea(5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Einen Satz mehr")
        }
    }

    @ViewBuilder private func setWork(_ it: LWItem) -> some View {
        let j = it.rows.firstIndex(where: { !$0.done })
        if allSets.contains(it.id) || j == nil {
            sets(it)
        } else if let j {
            let r = it.rows[j]
            VStack(spacing: 10) {
                ForEach(Array(it.fields.enumerated()), id: \.offset) { k, f in
                    StepTile(value: r.values.indices.contains(k) ? r.values[k] : "", unit: Self.unitName(f),
                             step: { dir in act("GW.step(\(it.index),\(j),\(k),\(dir))") },
                             edit: { openPad(it, j, k) })
                }
            }
            .background(Glow.bg)
            // Nach links wischen löscht diesen Satz (Jonas 2026-12-20), wie in der Satz-Tabelle
            .swipeReveal([
                SwipeAction(label: "Satz löschen", symbol: "trash", tint: .red) { act("GW.del(\(it.index),\(j))") },
            ], cornerRadius: 20)
            .accessibilityAction(named: "Satz löschen") { act("GW.del(\(it.index),\(j))") }
            HStack(spacing: 14) {
                let prev = it.rows.prefix(j).filter(\.done)
                if let last = prev.last {
                    // Antippen öffnet alle Sätze zum Ändern, vorher tat die Zeile nichts (KI-Tester 2026-12-24)
                    Button { withAnimation(.snappy) { _ = allSets.insert(it.id) } } label: {
                        HStack(spacing: 5) {
                            Text("Satz \(j) ").foregroundStyle(.secondary) + Text(Self.setText(last, it.fields)).fontWeight(.semibold)
                            Image(systemName: "pencil").symbolA11y("pencil").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .tapTall(12)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Öffnet alle Sätze zum Ändern")
                }
                Text(it.sub).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
        }
    }

    // Schwebender Hauptknopf unten: „Satz fertig“ bzw. „Erledigt“ (Glas nur schwebend)
    @ViewBuilder private func mainButton(_ it: LWItem) -> some View {
        let j: Int? = it.kind == "ex" ? it.rows.firstIndex(where: { !$0.done }) : nil
        if it.kind != "ex" || j != nil {
            Button {
                if it.kind == "ex", let j { act("GW.tick(\(it.index),\(j))") } else { act("GW.warm(\(it.index))") }
                ticks += 1
            } label: {
                Label(it.kind == "ex" ? "Satz fertig" : "Erledigt", systemImage: "checkmark")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .glowStyle(prominent: true, floating: true)
            .buttonBorderShape(.capsule)
            .modifier(VoiceMicBeside())
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .frame(maxWidth: 640)
        }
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
        VStack(spacing: 14) {
            Image(systemName: "figure.strengthtraining.traditional").symbolA11y("figure.strengthtraining.traditional")
                .font(.system(size: 34, weight: .semibold)).foregroundStyle(theme.day)
                .frame(width: 68, height: 68)
                .background(theme.day.opacity(0.12), in: Circle())
            Text("Was machst du zuerst?").font(.title3.weight(.bold))
            Text("Füge hinzu, was du gerade machst. Die Zeit läuft schon.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(spacing: 10) {
                Button { act("GW.addPrep('w')") } label: { Label("Aufwärmen", systemImage: "flame").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glowStyle(prominent: true)
                Button { act("GW.addEx()") } label: { Label("Übung", systemImage: "dumbbell").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glowStyle(prominent: false)
                Button { act("GW.addPrep('r')") } label: { Label("Reha und Mobilisation", systemImage: "cross.case").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4) }
                    .glowStyle(prominent: false)
            }
            .buttonBorderShape(.capsule)
            .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // Alles abgehakt
    @ViewBuilder private func allDone(_ m: LWModel) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark").symbolA11y("checkmark").font(.system(size: 28, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 64, height: 64).background(Color.green, in: Circle())
            Text(m.free ? "Was machst du als Nächstes?" : "Alles erledigt").font(.title3.weight(.bold))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text(m.free ? "Wähle die nächste Übung oder schließ das Training ab." : "Noch etwas dranhängen oder das Training abschließen.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            // Direkt hier weitermachen statt über „…“ oben (Jonas 2026-12-19): im freien Training ist „Nächste Übung“
            // der Hauptknopf, im Plan-Training „Training abschließen“.
            let addFirst = m.free || !m.any
            VStack(spacing: 10) {
                Button { act("GW.addEx()") } label: {
                    Label(m.free ? "Nächste Übung wählen" : "Übung hinzufügen", systemImage: "plus").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .glowStyle(prominent: addFirst)
                if m.any {
                    Button { engine.closeLive(then: "openFinish()") } label: {
                        Label("Training abschließen", systemImage: "flag.checkered").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .glowStyle(prominent: !addFirst)
                }
                Menu {
                    Button { act("GW.addPrep('w')") } label: { Label("Aufwärmen", systemImage: "flame") }
                    Button { act("GW.addPrep('r')") } label: { Label("Reha und Mobilisation", systemImage: "cross.case") }
                } label: {
                    Text("Aufwärmen oder Reha hinzufügen").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).tapArea(6)
                }
                .foregroundStyle(.secondary)
            }
            .buttonBorderShape(.capsule)
            .padding(.top, 4)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // MARK: Als Nächstes

    @ViewBuilder private func upNext(_ m: LWModel) -> some View {
        let list = m.upcoming
        if !list.isEmpty {
            let keys = list.compactMap(\.mv)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Als Nächstes").font(.title3.weight(.bold))
                    Spacer()
                    Text("ca. \(Self.minutes(list.reduce(0) { $0 + $1.sec }))").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
                // einmal rechnen statt in jeder Zeile neu
                let parts = Self.runs(list)
                ForEach(Array(parts.enumerated()), id: \.element.first!.id) { n, part in
                    let prev = n > 0 ? parts[n - 1].first?.phase : m.current?.phase
                    if part[0].phase != prev {
                        Text(Self.phaseName(part[0].phase)).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 4).padding(.top, 6)
                    }
                    if part.count > 1 {
                        supersetBox(part, keys: keys)
                    } else {
                        nextRow(part[0], keys: keys)
                    }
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

    @ViewBuilder private func supersetBox(_ part: [LWItem], keys: [String]) -> some View {
        let color = theme.day
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "link").symbolA11y("link").font(.caption.weight(.bold)).foregroundStyle(color)
                Text(part[0].groupName ?? "Supersatz").font(.subheadline.weight(.semibold))
                Text("· im Wechsel").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Button("Trennen") { act("GW.unlink([\(part.map { String($0.index) }.joined(separator: ","))])") }
                    .font(.footnote.weight(.semibold)).buttonStyle(.borderless)
            }
            .padding(.horizontal, 8).padding(.top, 4)
            ForEach(part) { it in nextRow(it, keys: keys) }
        }
        .padding(6)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder private func nextRow(_ it: LWItem, keys: [String]) -> some View {
        let expanded = opened.contains(it.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                thumb(it, side: 46)
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.snappy) { act("GW.focus('\(it.kind)',\(it.index))") }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.body.weight(.semibold)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                        Text(subLine(it)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if it.kind == "ex" { SetDashes(done: it.doneSets, total: it.sets).padding(.top, 3) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Jetzt machen. Halten und auf eine andere Übung ziehen: Supersatz oder umsortieren")
                Menu {
                    Button { act("GW.focus('\(it.kind)',\(it.index))") } label: { Label("Jetzt machen", systemImage: "play.fill") }
                    if it.kind == "ex" {
                        Button { withAnimation(.snappy) { if expanded { opened.remove(it.id) } else { opened.insert(it.id) } } } label: {
                            Label(expanded ? "Sätze ausblenden" : "Sätze vorab eintragen", systemImage: "list.number")
                        }
                    }
                    if it.kind == "ex", let m = data.model { supersetMenu(it, m) }
                    if it.canSwap { Button { swap(it) } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") } }
                    Button { open(it) } label: { Label("Anleitung ansehen", systemImage: "play.circle") }
                    Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").symbolA11y("ellipsis").font(.body.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 36, height: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("Aktionen für \(it.name)")
            }
            if expanded && it.kind == "ex" { sets(it) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // Wischen: Tauschen und Entfernen, bei Aufwärmen, Training und Reha (Jonas 2026-12-08)
        .swipeReveal((it.canSwap ? [SwipeAction(label: "Tauschen", symbol: "arrow.triangle.2.circlepath", tint: Color(uiColor: .systemGray)) { swap(it) }] : [])
            + [SwipeAction(label: "Entfernen", symbol: "trash", tint: .red) { remove(it) }])
        .modifier(ExerciseDragRow(mv: it.mv, keys: keys, label: it.name, drag: drag, perform: dropped))
    }

    // Supersatz per Menü (Jonas 2026-12-20: Ziehen allein fand man nicht): andere offene Übung wählen, beide im Wechsel
    @ViewBuilder private func supersetMenu(_ it: LWItem, _ m: LWModel) -> some View {
        let others = m.all.filter { $0.kind == "ex" && $0.phase == "t" && !$0.done && $0.id != it.id && ($0.group == nil || $0.group != it.group) }
        if it.phase == "t", !others.isEmpty {
            Menu {
                ForEach(others) { o in
                    Button(o.name) { withAnimation(.snappy) { act("GW.link(\(o.index),\(it.index))") } }
                }
            } label: { Label("Supersatz mit …", systemImage: "link") }
        }
    }

    private func swap(_ it: LWItem) {
        act(it.kind == "ex" ? "GW.swap(\(it.index))" : "GW.wswap(\(it.index))")
    }

    private func subLine(_ it: LWItem) -> String {
        guard it.kind == "ex" else { return it.sub }
        let est = it.sec > 0 ? " · ca. \(Self.minutes(it.sec))" : ""
        return it.doneSets > 0 ? "\(it.doneSets) von \(it.sets) Sätzen\(est)" : "\(it.sub)\(est)"
    }

    // Ergebnis des Ziehens an die Web-Logik, immer für den Tag des laufenden Trainings
    private func dropped(_ act: String) {
        let p = act.split(separator: ":").map(String.init)
        if p.first == "ord", p.count >= 3 { self.act("GW.ord([\(p[p.count - 1])])") }
        else if p.first == "ss", p.count == 4 { self.act("GW.link(\(p[2]),\(p[3]))") }
    }

    // MARK: Hinzufügen und Erledigt

    private var addButtons: some View {
        HStack(spacing: 8) {
            Button { act("GW.addEx()") } label: { Label("Übung", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity) }
            Button { act("GW.addPrep('w')") } label: { Label("Aufwärmen", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity) }
            Button { act("GW.addPrep('r')") } label: { Label("Reha", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity) }
        }
        .glowStyle(prominent: false)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
    }

    @ViewBuilder private func doneList(_ m: LWModel) -> some View {
        let list = m.finished
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.snappy) { showDone.toggle() } } label: {
                    HStack {
                        Text("Erledigt").font(.title3.weight(.bold)).foregroundStyle(.primary)
                        Text("\(list.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                        Spacer()
                        Image(systemName: "chevron.down").symbolA11y("chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showDone ? 0 : -90))
                    }
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showDone {
                    ForEach(list) { it in doneRow(it) }
                }
            }
        }
    }

    @ViewBuilder private func doneRow(_ it: LWItem) -> some View {
        let expanded = opened.contains(it.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").symbolA11y("checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                Button {
                    guard it.kind == "ex" else { return }
                    withAnimation(.snappy) { if expanded { opened.remove(it.id) } else { opened.insert(it.id) } }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.body.weight(.semibold)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                        Text(doneLine(it)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // Nur Übungen klappen auf; Aufwärmen/Reha sind für VoiceOver kein Knopf
                .accessibilityRemoveTraits(it.kind == "ex" ? [] : .isButton)
                if it.kind == "warm" {
                    Button { act("GW.warm(\(it.index))") } label: {
                        Image(systemName: "arrow.uturn.backward").symbolA11y("arrow.uturn.backward").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).frame(width: 36, height: 36)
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
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func doneLine(_ it: LWItem) -> String {
        var parts: [String] = [it.kind == "ex" ? (it.sets == 1 ? "1 Satz" : "\(it.sets) Sätze") : it.sub]
        if let a = it.at, let e = it.end, e > a { parts.append(Self.clock(e.timeIntervalSince(a))) }
        return parts.joined(separator: " · ")
    }

    // MARK: Bausteine

    @ViewBuilder private func thumb(_ it: LWItem, side: CGFloat) -> some View {
        Button { open(it) } label: {
            ZStack {
                if let img = data.thumbs[it.ex] {
                    Image(uiImage: img).resizable().scaledToFill().accessibilityHidden(true)
                } else {
                    Image(systemName: it.kind == "warm" ? "flame" : "figure.strengthtraining.traditional").symbolA11y(it.kind == "warm" ? "flame" : "figure.strengthtraining.traditional").foregroundStyle(.secondary)
                }
            }
            .frame(width: side, height: side)
            .background(Color(uiColor: .tertiarySystemFill))
            .clipShape(RoundedRectangle(cornerRadius: side / 4, style: .continuous))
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
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    // 8:12 min oder 1:02 h
    static func clock(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return s >= 3600 ? String(format: "%d:%02d h", s / 3600, (s % 3600) / 60) : String(format: "%d:%02d min", s / 60, s % 60)
    }

    // Sätze direkt in der Karte: Nummer, Werte, Haken
    @ViewBuilder private func sets(_ it: LWItem) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Satz").frame(width: 38)
                ForEach(Array(it.fields.enumerated()), id: \.offset) { _, f in Text(f).frame(maxWidth: .infinity) }
                Image(systemName: "checkmark").symbolA11y("checkmark").frame(width: 40)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(it.rows.enumerated()), id: \.offset) { j, r in
                HStack(spacing: 8) {
                    SetKindMenu(label: r.lab, first: j == 0) { k in act("GW.setKind(\(j),'\(k)',\(it.index))") } tile: {
                        SetKindTile(label: r.lab, done: r.done, side: 38)
                    }
                    ForEach(Array(r.values.enumerated()), id: \.offset) { k, v in
                        SetCell(value: v, done: r.done) { text in
                            engine.js("GW.val(\(it.index),\(j),\(k),\(jsString(text)))")
                        }
                    }
                    Button {
                        act("GW.tick(\(it.index),\(j))")
                        if !r.done { ticks += 1 }
                    } label: {
                        Image(systemName: "checkmark").symbolA11y("checkmark").font(.headline)
                            .frame(width: 40, height: 38)
                            .foregroundStyle(r.done ? Color.white : Color.secondary)
                            .background(r.done ? AnyShapeStyle(Color.green) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.done ? "Haken entfernen" : "Satz abhaken")
                }
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .swipeReveal([
                    SwipeAction(label: "Löschen", symbol: "trash", tint: .red) { act("GW.del(\(it.index),\(j))") },
                ], cornerRadius: 10)
            }
            HStack(spacing: 10) {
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
                    Image(systemName: "ellipsis").symbolA11y("ellipsis").font(.subheadline.weight(.semibold)).frame(width: 28)
                }
                .glowStyle(prominent: false)
                .accessibilityLabel("Weitere Aktionen")
            }
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .padding(.top, 2)
        }
    }

    private func remove(_ it: LWItem) {
        withAnimation(.snappy) { _ = opened.remove(it.id) }
        act("GW.rm('\(it.kind)',\(it.index))")
    }

    private func act(_ js: String) {
        engine.js("(function(){try{\(js);}catch(e){}})()")
        data.schedule(engine, delay: 60_000_000)
    }
}

// MARK: - Satz-Faden (Jonas 2026-12-14): ein Strich pro Satz, gruppiert nach Übung; erledigt gefüllt, der jetzige höher
struct SetThread: View {
    let model: LWModel

    var body: some View {
        let groups: [(done: Int, total: Int, cur: Bool)] = model.all.map { (min($0.doneSets, $0.sets), $0.sets, $0.id == model.cur) }
        let ticks = groups.reduce(0) { $0 + $1.total }
        let doneN = groups.reduce(0) { $0 + $1.done }
        VStack(spacing: 6) {
            Canvas { ctx, size in
                guard ticks > 0 else { return }
                let gaps = CGFloat(max(0, groups.count - 1))
                // Breite pro Strich so, dass alles in eine Zeile passt
                let unit = min(10, size.width / (CGFloat(ticks) * 1.75 + gaps * 1.5))
                let w = max(2, unit), gap = unit * 0.75, ggap = unit * 1.5
                var x = (size.width - (CGFloat(ticks) * w + CGFloat(ticks - groups.count) * gap + gaps * ggap)) / 2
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
            if model.left > 0 {
                Text("Noch etwa \(LiveWorkout.minutes(model.left))").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(doneN) von \(ticks) Sätzen erledigt")
    }
}

// Kleine Striche unter einer Übung: einer pro Satz
struct SetDashes: View {
    let done: Int
    let total: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<max(0, total), id: \.self) { k in
                Capsule().fill(k < done ? Glow.ink : Color.secondary.opacity(0.3)).frame(width: 14, height: 3)
            }
        }
        .accessibilityHidden(true)
    }
}

// Großer Wert mit − links und + rechts (Jonas 2026-12-14). Halten wiederholt; Tippen auf die Zahl öffnet den Ziffernblock.
struct StepTile: View {
    let value: String
    let unit: String
    let step: (Int) -> Void
    let edit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            pm("minus", -1)
            Button(action: edit) {
                VStack(spacing: 0) {
                    Text(value.isEmpty ? "–" : value)
                        .scaledFont(size: 44, weight: .semibold, design: .rounded)
                        .monospacedDigit()
                        .foregroundStyle(value.isEmpty ? .tertiary : .primary)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.18), value: value)
                    Text(unit).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(unit), \(value.isEmpty ? "leer" : value)")
            .accessibilityHint("Öffnet den Ziffernblock")
            pm("plus", 1)
        }
        .padding(10)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sensoryFeedback(.selection, trigger: value)
    }

    private func pm(_ sf: String, _ dir: Int) -> some View {
        Button { step(dir) } label: {
            Image(systemName: sf).symbolA11y(sf).font(.title2.weight(.medium))
                .frame(width: 56, height: 56)
                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                .foregroundStyle(.primary)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(dir < 0 ? "Weniger \(unit)" : "Mehr \(unit)")
    }
}

// Derselbe Kreis für alles: einfache Übung = ein Tipp, Übung mit Sätzen = Ring (1 von 3 …)
struct ProgressCheck: View {
    let done: Int
    let total: Int
    var color: Color = .green
    let action: () -> Void

    var body: some View {
        let full = done >= total && total > 0
        Button(action: action) {
            ZStack {
                Circle().stroke(Color(uiColor: .tertiaryLabel), lineWidth: 2)
                if total > 1 && !full {
                    Circle().trim(from: 0, to: CGFloat(done) / CGFloat(max(1, total)))
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if done > 0 { Text("\(done)").font(.caption2.weight(.bold)).foregroundStyle(.green).monospacedDigit() }
                }
                if full {
                    Circle().fill(Color.green)
                    Image(systemName: "checkmark").symbolA11y("checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                }
            }
            .frame(width: 30, height: 30)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(full ? "Erledigt" : total > 1 ? "\(done) von \(total) Sätzen, nächsten Satz abhaken" : "Abhaken")
        .animation(.snappy, value: done)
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
    let onChange: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .foregroundStyle(done ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .focused($focused)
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

// Zeit-Karte: laufende Zeit groß, darunter Restzeit und der Balken je Teil (füllt sich mit)
struct LiveClockCard: View {
    let model: LWModel
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                    if let s = model.start {
                        Text(s, style: .timer)
                            .scaledFont(size: 44, weight: .bold, design: .rounded).monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
                Spacer()
            }
            GeometryReader { g in
                let shown = model.blocks.filter { !$0.items.isEmpty }
                let sum = max(1, shown.reduce(0.0) { $0 + weight($1) })
                let avail = max(0, g.size.width - CGFloat(max(0, shown.count - 1)) * 3)
                HStack(spacing: 3) {
                    ForEach(model.blocks.filter { !$0.items.isEmpty }) { b in
                        let c: Color = theme.day
                        let w = avail * CGFloat(weight(b) / sum)
                        ZStack(alignment: .leading) {
                            Capsule().fill(c.opacity(0.22))
                            Capsule().fill(c).frame(width: max(0, w * CGFloat(progress(b))))
                        }
                        .frame(width: w)
                    }
                }
            }
            .frame(height: 8)
            HStack {
                Text(model.left > 0 ? "Noch ca. \(LiveWorkout.minutes(model.left))" : "Gesamtzeit").font(.subheadline.weight(.semibold))
                Spacer()
                Text(model.blocks.filter { !$0.items.isEmpty }.map { "\($0.title) \($0.items.filter(\.done).count)/\($0.items.count)" }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func weight(_ b: LWBlock) -> Double {
        let i = b.id == "w" ? 0 : b.id == "t" ? 1 : 2
        return max(60, model.dur.indices.contains(i) ? model.dur[i] : 60)
    }

    private func progress(_ b: LWBlock) -> Double {
        let total = b.items.reduce(0) { $0 + $1.sets }
        guard total > 0 else { return 0 }
        return min(1, Double(b.items.reduce(0) { $0 + min($1.doneSets, $1.sets) }) / Double(total))
    }
}

// MARK: - Schmerz-Abfrage am Ende (statt Schieberegler, der in der App fehlte)

struct PainCheck: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var value = 1

    private var light: (String, Color, String) {
        value <= 2 ? ("Grün", .green, "Normal weitertrainieren. Gewicht steigern ist erlaubt.")
        : value <= 4 ? ("Gelb", .orange, "Gewicht halten, nicht steigern. Morgen früh muss es wieder wie vorher sein, sonst gilt Rot.")
        : ("Rot", .red, "Nächstes Mal 20–30 % leichter oder eine Variante wählen und die Physios informieren.")
    }

    var body: some View {
        let l = light
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Image(systemName: "cross.case.fill").symbolA11y("cross.case.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 56, height: 56).background(Color.red.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(node.str("q") ?? "Wie hat es sich angefühlt?").font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Text("Höchster Schmerz während oder direkt nach dem Training").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.top, 8)
            VStack(spacing: 4) {
                Text("\(value)").scaledFont(size: 76, weight: .heavy, design: .rounded).monospacedDigit()
                    .foregroundStyle(l.1).contentTransition(.numericText(value: Double(value)))
                Text("Ampel \(l.0)").font(.headline).foregroundStyle(l.1)
            }
            HStack(spacing: 4) {
                ForEach(0...10, id: \.self) { i in
                    let c: Color = i <= 2 ? .green : i <= 4 ? .orange : .red
                    Button { withAnimation(.snappy) { value = i } } label: {
                        Text("\(i)").font(.subheadline.weight(.bold)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(value == i ? Color.white : c)
                            .background(value == i ? c : c.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            // VoiceOver: eine Skala zum Wischen nach oben/unten statt 11 einzelner Zahlen (HIG accessibility.md)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schmerz von 0 bis 10")
            .accessibilityValue("\(value), Ampel \(l.0)")
            .accessibilityAdjustableAction { d in
                switch d {
                case .increment: if value < 10 { value += 1 }
                case .decrement: if value > 0 { value -= 1 }
                @unknown default: break
                }
            }
            Text(l.2).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(l.1.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Button {
                engine.js("(function(){var r=document.getElementById('painR');if(r){r.value=\(value);painUI(\(value));}var b=document.getElementById('painSave');if(b)b.click();})()")
            } label: {
                Text("Speichern und Zusammenfassung ansehen").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .glowStyle(prominent: true)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .padding(.horizontal, 4)
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { value = Int(node.num("v") ?? 1) }
    }
}

// MARK: - Zusammenfassung nach dem Training: Kopf, Kennzahlen, Rekorde

struct SummaryHead: View {
    let node: UINode

    var body: some View {
        let fresh = node.bool("fresh")
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: fresh ? "checkmark" : "figure.strengthtraining.traditional").symbolA11y(fresh ? "checkmark" : "figure.strengthtraining.traditional")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(fresh ? Color.white : Glow.onInk)
                    .frame(width: 56, height: 56)
                    .background(fresh ? Color.green : Glow.ink, in: Circle())
                    .symbolEffect(.bounce, value: fresh)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fresh ? "\(node.str("day") ?? "Training") geschafft" : (node.str("day") ?? "Training"))
                        .font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    Text([node.str("focus"), node.str("when")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            // Bestwerte zuerst: das ist die Belohnung
            let recs = node.list("recs")
            if !recs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label(recs.count == 1 ? "Neuer Rekord" : "\(recs.count) neue Rekorde", systemImage: "trophy.fill")
                        .font(.headline).foregroundStyle(.green)
                    ForEach(Array(recs.enumerated()), id: \.offset) { _, r in
                        HStack {
                            Text(r.str("n") ?? "").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(r.str("v") ?? "").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.green)
                        }
                    }
                }
                .padding(14)
                .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            // Trainingsnotiz + Deine Woche (Jonas 2026-12-19, Idee aus Apples neuer Health-App, eigener Stil)
            if node.has("note") { TrainingNote(node: node) }
            // Ruhige Kennzahlen: alle in Graphit, Kalorien nur, wenn der Wert aussagekräftig ist
            let kcal = Int(node.num("kcal") ?? 0)
            HStack(spacing: 8) {
                stat("clock", Self.hm(node.num("min") ?? 0), "Dauer")
                stat("square.stack.3d.up", "\(Int(node.num("sets") ?? 0))", "Sätze")
                stat("scalemass", Self.kg(node.num("vol") ?? 0), "Volumen")
                if kcal >= 20 { stat("flame", "\(kcal)", node.bool("est") ? "kcal (ca.)" : "kcal") }
            }
            if !node.has("cmp"), let line = compare {
                Label(line.text, systemImage: line.up ? "arrow.up.right" : "arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(line.up ? Color.green : Color.secondary)
            }
            if let p = node.num("pain") {
                let c: Color = p <= 2 ? .green : p <= 4 ? .orange : .red
                Label("Schmerz \(Int(p))/10", systemImage: "cross.case.fill").font(.subheadline.weight(.semibold)).foregroundStyle(c)
            }
            if let sid = node.str("sid"), let day = node.str("date") {
                EffortPicker(sid: sid, day: day, initial: node.num("rpe").map { Int($0) })
            }
            SummaryMuscles(node: node)
            SummaryCompare(node: node)
        }
        .padding(.top, 6)
    }

    // Volumen im Vergleich zum letzten gleichen Trainingstag (pvol aus der Web-App)
    private var compare: (text: String, up: Bool)? {
        guard let p = node.num("pvol"), p > 0, let v = node.num("vol"), v > 0 else { return nil }
        let d = Int(((v - p) / p * 100).rounded())
        guard abs(d) >= 1 else { return ("Volumen wie beim letzten \(node.str("day") ?? "Mal")", true) }
        return ("\(d > 0 ? "+" : "−")\(abs(d)) % Volumen zum letzten \(node.str("day") ?? "Mal")", d > 0)
    }

    private func stat(_ sf: String, _ v: String, _ l: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: sf).symbolA11y(sf).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
            Text(v).scaledFont(size: 18, weight: .bold, design: .rounded).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(l).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    static func hm(_ m: Double) -> String {
        let n = Int(m.rounded())
        return n >= 60 ? "\(n / 60):\(String(format: "%02d", n % 60)) h" : "\(n) min"
    }

    static func kg(_ v: Double) -> String {
        v >= 1000 ? String(format: "%.1f t", v / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(v)) kg"
    }
}

// MARK: - Trainingsnotiz nach dem Training (Jonas 2026-12-19)
// Drei Sätze, die nur zu dieser Einheit passen: ein Meilenstein, der Vergleich zum letzten Mal, ein Tipp fürs nächste Mal.
// Feste Regeln liefern die Fakten, die Apple-KI darf sie höchstens umformulieren (gleiche Zahlen, sonst fester Text).
// Darunter „Deine Woche“ in drei Zahlen.
struct TrainingNote: View {
    let node: UINode
    @State private var text: String?
    @State private var byAI = false
    @MainActor private static var cache: [String: String] = [:]

    private var note: UINode? { node.node("note") }

    private var facts: String {
        var out: [String] = []
        let recs = node.list("recs")
        if let r = recs.first, let n = r.str("n"), let v = r.str("v") {
            out.append("\(n) zum ersten Mal mit \(v).")
            if recs.count > 1 { out.append(recs.count == 2 ? "Dazu ein weiterer Bestwert." : "Dazu \(recs.count - 1) weitere Bestwerte.") }
        } else if let u = node.node("cmp")?.list("ups").first, let n = u.str("n"), let v = u.str("v") {
            out.append("\(n): \(v) gegenüber dem letzten Mal.")
        }
        let ups = node.node("cmp")?.list("ups").count ?? 0
        if ups >= 2 { out.append("Bei \(ups) Übungen warst du stärker als beim letzten Mal.") }
        if let t = note?.node("tip"), let n = t.str("n"), let kg = t.num("kg") {
            let w = t.str("wd").map { "am \($0)" } ?? "nächstes Mal"
            out.append("\(n): \(w) \(ProfileEditor.fmt(kg)) kg versuchen, du hast alle Sätze geschafft.")
        }
        if out.isEmpty { out.append("Geschafft. Jede Einheit bringt dich deinem Ziel näher.") }
        return out.joined(separator: " ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Trainingsnotiz").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Text(text ?? facts).font(.body).fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                if byAI {
                    Label("Von deinem iPhone formuliert", systemImage: "sparkle").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let n = note {
                let wd = Int(n.num("wd") ?? 0), wn = Int(n.num("wn") ?? 0), wr = Int(n.num("wr") ?? 0), st = Int(n.num("st") ?? 0)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Deine Woche").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        tile(wn > 0 ? "\(wd)/\(wn)" : "\(wd)", wd == 1 && wn <= 1 ? "Training" : "Trainings")
                        tile("\(wr)", wr == 1 ? "Bestwert" : "Bestwerte")
                        if st > 0 { tile("\(st)", st == 1 ? "Woche im Plan" : "Wochen am Stück") }
                    }
                }
            }
        }
        .task(id: node.str("sid") ?? "") {
            let key = (node.str("sid") ?? "") + "|" + facts
            if let c = Self.cache[key] { text = c; byAI = true; return }
            if let r = await CeladoAI.rephrase(facts) {
                Self.cache[key] = r
                withAnimation(.smooth) { text = r; byAI = true }
            }
        }
    }

    private func tile(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.title3.weight(.bold)).monospacedDigit().lineLimit(1).fixedSize()
            Text(l).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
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
    @State private var value: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Wie anstrengend war es?").font(.subheadline.weight(.semibold))
                Spacer()
                if let v = value { Text(CoachRPE.word(v)).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
            HStack(spacing: 4) {
                ForEach(1...10, id: \.self) { i in
                    Button { pick(i) } label: {
                        Text("\(i)").font(.subheadline.weight(.bold)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(value == i ? Glow.onInk : Color.primary)
                            .background(value == i ? Glow.ink : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(i) von 10, \(CoachRPE.word(i))")
                }
            }
            Text(value == nil ? "1 sehr leicht · 5 mittel · 10 maximal. celado rechnet damit deine Belastung genauer."
                              : "Gespeichert. Deine Belastung für diesen Tag ist damit genauer.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { if value == nil { value = initial } }
    }

    private func pick(_ v: Int) {
        withAnimation(.snappy) { value = v }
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
    var cornerRadius: CGFloat = 18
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
                                Text(a.label).font(.caption2.weight(.semibold)).lineLimit(1)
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
        offset = min(0, max(-total - 60, base + dx))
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
        withAnimation(.snappy) {
            open = end < -total / 2
            offset = open ? -total : 0
        }
    }

    private func close() {
        withAnimation(.snappy) { open = false; offset = 0 }
    }
}

// MARK: - Gesten, die das Scrollen nicht blockieren (Jonas 2026-12-14: im Training hing das Scrollen)
// Seit iOS 18 hält eine SwiftUI-DragGesture/LongPress-Geste auf einer Zeile in einer ScrollView das Scrollen fest,
// sobald der Finger auf dieser Zeile startet (bekanntes Problem, Apple-Forum 760035). Ab iOS 18 laufen die Gesten
// deshalb als UIKit-Erkenner: der waagerechte Wisch beginnt nur bei klar waagerechter Bewegung, das Halten-und-Ziehen
// erst nach 0,6 s ohne Bewegung. Senkrecht gehört der Finger sofort der ScrollView. iOS 17 behält die alten Gesten.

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
    var duration: Double = 0.6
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
    func swipeReveal(_ actions: [SwipeAction], cornerRadius: CGFloat = 18) -> some View {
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
    static func color(_ label: String, done: Bool) -> Color {
        switch label {
        case "AW": return .orange
        case "D": return .purple
        case "V": return .red
        default: return done ? .green : .secondary
        }
    }
}

struct SetKindTile: View {
    let label: String
    let done: Bool
    var side: CGFloat = 30
    var body: some View {
        let c = SetKind.color(label, done: done)
        Text(label).font(.subheadline.weight(.bold)).monospacedDigit().minimumScaleFactor(0.7)
            .frame(width: side, height: side)
            .foregroundStyle(c)
            .background((c == .secondary ? Color.gray : c).opacity(0.14), in: RoundedRectangle(cornerRadius: side * 0.28, style: .continuous))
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
        } label: { tile() }
        .menuOrder(.fixed)
        .accessibilityLabel("Satz-Art wählen, jetzt \(SetKind.all.first { $0.code == cur }?.title ?? "Normaler Satz")")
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
                LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
                    ForEach(Array(opts.enumerated()), id: \.offset) { _, o in
                        let v = o.str("v") ?? ""
                        let on = v == cur
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            if !on { engine.set(node.str("act"), v) }
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                ZStack {
                                    Color(uiColor: .tertiarySystemFill)
                                    if let img = thumbs[v] {
                                        Image(uiImage: img).resizable().scaledToFill().accessibilityHidden(true)
                                    } else {
                                        Image(systemName: "figure.strengthtraining.traditional").symbolA11y("figure.strengthtraining.traditional").font(.title).foregroundStyle(.tertiary)
                                    }
                                }
                                .frame(height: 112)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                HStack(alignment: .top, spacing: 6) {
                                    Text(o.str("label") ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading).lineLimit(2)
                                    Spacer(minLength: 0)
                                    if on { Image(systemName: "checkmark.circle.fill").symbolA11y("checkmark.circle.fill").foregroundStyle(.green) }
                                }
                            }
                            .padding(8)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(on ? Color.green.opacity(0.7) : Color.clear, lineWidth: 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(16)
                Text("Der Wechsel gilt für heute. Danach kannst du ihn für den Plan übernehmen.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 24)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(node.str("label") ?? "Variante")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            let ids = opts.compactMap { $0.str("v") }.map { "\"\($0)\"" }.joined(separator: ",")
            guard let o = await engine.json("GW.thumbs([\(ids)])") as? [String: Any] else { return }
            var t: [String: UIImage] = [:]
            for (k, v) in o { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { t[k] = img } }
            thumbs = t
        }
    }
}

// MARK: - Zusammenfassung: trainierte Muskeln auf der Figur aus der Muskel-Erholung (Mann/Frau)
// Hauptmuskeln kräftig orange, mitarbeitende Muskeln hell orange, der Rest grau (Jonas 2026-12-08)

struct SummaryMuscles: View {
    let node: UINode
    @AppStorage(MuscleFigure.key) private var figure = "auto"

    static let map: [String: String] = [
        "chest": "chest", "delt": "delt", "rdelt": "delt", "bi": "bi", "tri": "tri", "abs": "abs", "oblique": "abs",
        "lat": "back", "upback": "back", "ltrap": "back", "erector": "erector", "glute": "glute",
        "quad": "quad", "adduct": "quad", "ham": "ham", "calf": "calf",
    ]
    static let names: [String: String] = [
        "chest": "Brust", "delt": "Schultern", "bi": "Bizeps", "tri": "Trizeps", "back": "Rücken", "erector": "Unterer Rücken",
        "abs": "Bauch", "glute": "Po", "quad": "Oberschenkel", "ham": "Beinbeuger", "calf": "Waden",
    ]
    static let order = ["chest", "delt", "back", "bi", "tri", "abs", "erector", "glute", "quad", "ham", "calf"]
    static let light = Color(red: 1, green: 0.72, blue: 0.52)

    var body: some View {
        let main = Set(node.strings("main").compactMap { Self.map[$0] })
        let help = Set(node.strings("help").compactMap { Self.map[$0] }).subtracting(main)
        let sex = MuscleFigure.resolve(figure)
        if !main.isEmpty || !help.isEmpty {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    Image("mr_\(sex)_body_base").resizable().scaledToFit()
                    ForEach(Self.order.filter { help.contains($0) }, id: \.self) { g in
                        Image("mr_\(sex)_body_\(g)_l").resizable().scaledToFit()
                    }
                    ForEach(Self.order.filter { main.contains($0) }, id: \.self) { g in
                        Image("mr_\(sex)_body_\(g)_o").resizable().scaledToFit()
                    }
                }
                .padding(6)
                .frame(width: 150, height: 196)
                .background(RadialGradient(colors: [Color(uiColor: .systemBackground), Color(uiColor: .tertiarySystemFill)], center: .center, startRadius: 20, endRadius: 140),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Trainierte Muskeln").font(.headline)
                    group("Hauptarbeit", .orange, main)
                    group("Haben mitgeholfen", Self.light, help)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    @ViewBuilder private func group(_ title: String, _ color: Color, _ ids: Set<String>) -> some View {
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    // Form statt nur Farbton: voll = Hauptarbeit, Ring = mitgeholfen (KI-Tester: zwei Gelbtöne kaum zu unterscheiden)
                    if title == "Hauptarbeit" { Circle().fill(color).frame(width: 9, height: 9) }
                    else { Circle().strokeBorder(Color.orange, lineWidth: 2).background(Circle().fill(color.opacity(0.5))).frame(width: 9, height: 9) }
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                // Ein Muskel je Zeile: in einer Zeile trennte iOS „Ober-schenkel“ (KI-Tester 2026-12-24)
                ForEach(Self.order.filter { ids.contains($0) }.compactMap { Self.names[$0] }, id: \.self) { n in
                    Text(n).font(.subheadline).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
    }
}

// MARK: - Zusammenfassung: Vergleich zum letzten gleichen Trainingstag als Balken (heute gegen damals)

struct SummaryCompare: View {
    let node: UINode

    var body: some View {
        if let c = node.node("cmp") {
            let vol = node.num("vol") ?? 0, sets = node.num("sets") ?? 0, min = node.num("min") ?? 0
            let pVol = c.num("vol") ?? 0, pSets = c.num("sets") ?? 0, pMin = c.num("min") ?? 0
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Im Vergleich").font(.headline)
                    Spacer()
                    Text("zum \(c.str("date") ?? "letzten Mal")").font(.subheadline).foregroundStyle(.secondary)
                }
                row("Volumen", now: vol, then: pVol, text: SummaryHead.kg(vol), thenText: SummaryHead.kg(pVol),
                    delta: vol == pVol ? "gleich" : "\(vol > pVol ? "+" : "−")\(SummaryHead.kg(abs(vol - pVol)))", good: vol >= pVol)
                row("Sätze", now: sets, then: pSets, text: "\(Int(sets))", thenText: "\(Int(pSets))",
                    delta: sets == pSets ? "gleich" : "\(sets > pSets ? "+" : "−")\(Int(abs(sets - pSets)))", good: sets >= pSets)
                if abs(min - pMin) >= 2 {
                    // kürzer ist weder gut noch schlecht: neutral
                    row("Dauer", now: min, then: pMin, text: SummaryHead.hm(min), thenText: SummaryHead.hm(pMin),
                        delta: "\(Int(abs(min - pMin).rounded())) min \(min < pMin ? "kürzer" : "länger")", good: nil)
                }
                let ups = c.list("ups")
                if !ups.isEmpty {
                    Divider()
                    Label("Gesteigert", systemImage: "arrow.up.right").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    ForEach(Array(ups.prefix(4).enumerated()), id: \.offset) { _, u in
                        HStack {
                            Text(u.str("n") ?? "").font(.subheadline)
                            Spacer()
                            Text(u.str("v") ?? "").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.green)
                        }
                    }
                    if ups.count > 4 { Text("und \(ups.count - 4) weitere").font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func row(_ title: String, now: Double, then: Double, text: String, thenText: String, delta: String, good: Bool?) -> some View {
        let top = max(now, then, 0.0001)
        let tint: Color = good == nil ? .secondary : (good! ? .green : .orange)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(delta).font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(tint)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(tint.opacity(0.12), in: Capsule())
            }
            bar("Heute", text, now / top, Glow.ink)
            bar(nil, thenText, then / top, Color(uiColor: .systemGray3))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): heute \(text), damals \(thenText), \(delta)")
    }

    private func bar(_ label: String?, _ value: String, _ f: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            GeometryReader { g in
                Capsule().fill(color).frame(width: max(6, g.size.width * f), height: 8)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 10)
            Text(value).font(.caption.weight(label == nil ? .regular : .semibold)).monospacedDigit()
                .foregroundStyle(label == nil ? Color.secondary : Color.primary)
                .frame(width: 64, alignment: .trailing)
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
            Image(systemName: sf).symbolA11y(sf).font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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

    var body: some View {
        if let it = det.item {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: it.logged ? "checkmark.circle.fill" : "applewatch.radiowaves.left.and.right")
                        .symbolA11y(it.logged ? "checkmark.circle.fill" : "applewatch.radiowaves.left.and.right")
                        .font(.title2)
                        .foregroundStyle(it.logged ? Color.green : Glow.ink)
                        .contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.logged ? "Satz eingetragen" : "Satz erkannt")
                            .font(.subheadline.weight(.semibold))
                        Text(Self.detail(it))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if it.logged {
                        Button("Ändern") {
                            det.dismiss()
                            if engine.live != nil { engine.liveOpen = true }
                        }
                        .font(.subheadline.weight(.semibold))
                        .fixedSize()
                    }
                }
                if !it.logged {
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
            }
            .padding(14)
            .glassCard(cornerRadius: 24)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .sensoryFeedback(.impact(weight: .medium), trigger: it.ref)
            .accessibilityElement(children: .contain)
        }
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
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("Wird auf der Uhr gerade geändert")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
