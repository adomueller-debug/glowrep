import SwiftUI

// MARK: - Reihenfolge des Tages (Jonas 2026-12-25, Entwurf 2A): Liste zum Ziehen, Blatt „nur heute“, Zeilen auf Home
// Daten und Sätze: GlowrepFlowSay.swift, gerechnet und gespeichert wird in index.html (window.GW_FLOW)

extension FlowItem {
    // Bild ohne Kenntnis der Übungen (Blätter)
    func picture(_ sex: String) -> String {
        switch kind {
        case .act: return HomeTodayInfo.image(sport)
        case .reha: return "sport_yoga"
        case .train: return HomeSculpture.ganz.image(sex)
        }
    }
    static func parse(_ v: Any?) -> [FlowItem] { (v as? [[String: Any]] ?? []).compactMap { FlowItem($0) } }
    // Reihenfolge für index.html: [{k:'ski',t:'m'}, …]
    static func js(_ list: [FlowItem]) -> String {
        "[" + list.map { "{k:\(jsString($0.id)),t:\(jsString($0.slot))}" }.joined(separator: ",") + "]"
    }
}

// MARK: Liste: an den Strichen ziehen, Tageszeit antippen

struct FlowOrderList: View {
    @Binding var items: [FlowItem]
    var off: Set<String> = []
    var bare = false        // Programm ohne Geräte (Ausnahme)
    let sub: (FlowItem) -> String
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var drag: String?
    @State private var shift: CGFloat = 0
    @State private var frames: [String: CGRect] = [:]
    @GestureState private var held = false

    private var shown: [FlowItem] { items.filter { !off.contains($0.id) } }
    private var target: String? {
        guard let d = drag, let f = frames[d] else { return nil }
        let y: CGFloat = f.midY + shift
        return shown.first { (frames[$0.id] ?? .zero).minY <= y && y < (frames[$0.id] ?? .zero).maxY }?.id
            ?? (y < f.midY ? shown.first?.id : shown.last?.id)
    }

    var body: some View {
        let goal: String? = target
        VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, x in
                row(i, x)
                    .background(drag == x.id ? HomeTile.card : Color.clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(drag == x.id ? 0.16 : 0), radius: 10, y: 4)
                    .overlay(alignment: .top) { if i > 0, drag == nil { Divider() } }
                    .overlay(alignment: below(goal) ? .bottom : .top) {
                        if let g = goal, g == x.id, g != drag { Capsule().fill(Glow.ink).frame(height: 3) }
                    }
                    .offset(y: drag == x.id ? shift : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("flow.list")) } action: { frames[x.id] = $0 }
                    .zIndex(drag == x.id ? 1 : 0)
            }
        }
        .coordinateSpace(.named("flow.list"))
        .padding(.horizontal, 16)
        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .sensoryFeedback(.selection, trigger: goal)
        // Geste abgebrochen (Anruf, Blatt zu): ohne Änderung loslassen
        .onChange(of: held) { _, now in
            guard !now else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                if !held, drag != nil { withAnimation(.snappy) { drag = nil; shift = 0 } }
            }
        }
    }

    private func below(_ goal: String?) -> Bool {
        guard let g = goal, let d = drag, let a = index(d), let b = index(g) else { return false }
        return b > a
    }

    private func index(_ id: String) -> Int? { items.firstIndex { $0.id == id } }

    @ViewBuilder private func row(_ i: Int, _ x: FlowItem) -> some View {
        let large: Bool = typeSize >= .xxxLarge
        HStack(spacing: 10) {
            Text("\(i + 1)").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                .accessibilityHidden(true)
            RowPicture(name: bare && x.kind == .train ? TrainingPicture.full(gear: false) : x.picture(MuscleFigure.resolve(figure)), size: 44)
            // Tageszeit daneben, wenn der Name ganz hineinpasst, sonst darunter: nie mitten im Wort umbrechen (iPhone SE)
            ViewThatFits(in: .horizontal) {
                if !large {
                    HStack(spacing: 10) {
                        label(x).fixedSize()
                        Spacer(minLength: 0)
                        slotMenu(i, x)
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    label(x).fixedSize(horizontal: false, vertical: true)
                    slotMenu(i, x)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "line.3.horizontal").font(.body.weight(.medium)).foregroundStyle(.secondary)
                .frame(width: 36, height: 60).contentShape(Rectangle())
                .highPriorityGesture(pull(x))
                .accessibilityLabel("\(x.name) verschieben, Platz \(i + 1) von \(shown.count)")
                .accessibilityAction(named: "Nach oben") { if i > 0 { move(x.id, shown[i - 1].id) } }
                .accessibilityAction(named: "Nach unten") { if i < shown.count - 1 { move(x.id, shown[i + 1].id) } }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 72)
    }

    private func label(_ x: FlowItem) -> some View {
        let s: String = sub(x)
        return VStack(alignment: .leading, spacing: 1) {
            Text(x.name).font(.body.weight(.semibold))
            if !s.isEmpty { Text(s).font(.footnote).foregroundStyle(.secondary) }
        }
        .multilineTextAlignment(.leading)
    }

    private func pull(_ x: FlowItem) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .updating($held) { _, s, _ in s = true }
            .onChanged { v in
                if drag == nil { drag = x.id }
                if drag == x.id { shift = v.translation.height }
            }
            .onEnded { _ in
                let to: String? = target
                withAnimation(.snappy) { drag = nil; shift = 0 }
                if let to, to != x.id { move(x.id, to) }
            }
    }

    private func slotMenu(_ i: Int, _ x: FlowItem) -> some View {
        Menu {
            Picker("Tageszeit", selection: Binding(get: { x.slot }, set: { set(x.id, $0) })) {
                ForEach(FlowSay.slots + (i > 0 ? ["d"] : []), id: \.self) { s in Text(FlowSay.word(s)).tag(s) }
            }
        } label: {
            Text(x.when).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tageszeit für \(x.name): \(x.when)")
    }

    private func move(_ id: String, _ to: String) {
        guard let a = index(id), let b = index(to) else { return }
        run("GW_FLOW.move(\(FlowItem.js(items)),\(a),\(b))")
    }

    private func set(_ id: String, _ slot: String) { run("GW_FLOW.slot(\(FlowItem.js(items)),\(jsString(id)),\(jsString(slot)))") }

    // Die Regeln stehen nur in index.html: Tageszeiten bleiben am Platz, Reha geht mit dem Training mit
    private func run(_ js: String) {
        Task {
            guard let out = await engine.json(js) as? [[String: Any]] else { return }
            var list: [FlowItem] = []
            for o in out {
                guard var x = items.first(where: { $0.id == o["k"] as? String }) else { continue }
                let slot: String = o["t"] as? String ?? ""
                x.slot = slot
                x.time = nil
                list.append(x)
            }
            guard list.count == items.count else { return }
            withAnimation(.snappy) { items = list }
        }
    }
}

// MARK: Blatt „nur heute anders“ (von „Passt heute nicht?“)

struct FlowDaySheet: View {
    var more: (() -> Void)?                 // „Etwas anderes passt nicht“
    let done: () async -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var items: [FlowItem] = []
    @State private var off: Set<String> = []
    @State private var phase = false
    @State private var locked = false       // heute schon angefangen: nur noch Sport weglassen
    @State private var short = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Was machst du heute zuerst?", meaning: "Morgen gilt wieder deine Reihenfolge.")
                    if items.contains(where: { !off.contains($0.id) }) {
                        FlowOrderList(items: $items, off: off, bare: phase) { x in x.kind == .act || x.minutes <= 0 ? "" : HomeDuration.short(x.minutes) }
                        SmallPrint("Zieh eine Zeile an den Strichen nach oben oder unten. Tippe auf die Tageszeit, um sie zu ändern.")
                    }
                    HomeSectionTitle(text: "Heute weglassen")
                    FlowLayout(spacing: 8) {
                        ForEach(items) { x in
                            let fixed: Bool = locked && x.kind != .act
                            ChoicePill(title: x.name, on: off.contains(x.id)) { toggle(x.id) }
                                .disabled(fixed).opacity(fixed ? 0.4 : 1)
                        }
                    }
                    if locked { SmallPrint("Du hast heute schon angefangen, deshalb bleiben Training und Reha stehen.") }
                    if short || more != nil {
                        LineCard {
                            if short { OpenRow(title: "Doch das ganze Training", sub: "Heute steht die kurze Fassung", symbol: "arrow.uturn.backward") { run("GW_FLOW.short(false)") } }
                            if short, more != nil { RowLine() }
                            if let more { OpenRow(title: "Etwas anderes passt nicht", sub: "Weniger Zeit, Schmerzen, Programm ändern", symbol: "ellipsis") { more() } }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Button("Nur heute so") { save(false) }.buttonStyle(NowPrimaryStyle())
                    // Weglassen gilt immer nur für heute
                    if off.isEmpty { Button("Ab jetzt immer so") { save(true) }.buttonStyle(PlainLinkStyle()) }
                }
                .disabled(busy || items.isEmpty)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Glow.bg)
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(.snappy, value: engine.toast) }
        .sensoryFeedback(.selection, trigger: off)
        .task { await load() }
    }

    private func load() async {
        guard items.isEmpty, let o = await engine.json("GW_FLOW.edit()") as? [String: Any] else { return }
        items = FlowItem.parse(o["items"])
        off = Set(o["off"] as? [String] ?? [])
        phase = o["phase"] as? Bool ?? false
        locked = o["locked"] as? Bool ?? false
        short = o["short"] as? Bool ?? false
    }

    private func toggle(_ id: String) {
        withAnimation(.snappy) { if off.contains(id) { off.remove(id) } else { off.insert(id) } }
    }

    private func save(_ always: Bool) {
        let gone: String = "[" + off.sorted().map { jsString($0) }.joined(separator: ",") + "]"
        run("GW_FLOW.set(\(FlowItem.js(items)),\(gone),\(always))")
    }

    private func run(_ js: String) {
        busy = true
        Task {
            _ = await engine.json(js)
            await done()
            dismiss()
        }
    }
}

// MARK: Home: was danach kommt und was schon geschafft ist

// Was unter der Heute-Kachel steht: die Punkte des Tages und jeder heute aufgezeichnete Sport, auch ungeplanter
// (Jonas 2026-12-26: der Lauf stand unten bei „Ins Bett“ statt beim abgehakten Ski). Was in der Kachel steht, fehlt hier
struct DayList: Equatable {
    var flow: DayFlow?                          // Reihenfolge, nil: nur einzelne erledigte Sportarten
    var items: [FlowItem] = []
    var recorded: [String: SportSession] = [:]  // Aufzeichnung je Punkt
    var extra: [SportSession] = []              // nicht geplant
    var isEmpty: Bool { items.isEmpty && extra.isEmpty }

    @MainActor
    init(train: HomeTraining, today: HomeTodayInfo, sports: [SportSession], now: Date) {
        flow = train.listed
        let day: String = GlowrepShared.day(now)
        let done: [SportSession] = sports.filter { $0.day == day && $0.minutes >= 10 && $0.id != today.session }.sorted { $0.start < $1.start }
        items = flow?.items ?? train.acts.enumerated().filter { $0.element.done && $0.offset != today.act }.compactMap { i, a in
            FlowItem(["k": "act\(i)", "kind": "act", "n": a.name, "sp": a.sport, "min": a.minutes, "done": true])
        }
        let m = FlowMatch.split(items, done.map(\.sport))
        recorded = m.planned.mapValues { done[$0] }
        extra = m.extra.map { done[$0] }
    }
}

struct FlowRows: View {
    let day: DayList
    let main: String?                       // steht schon groß in der Kachel
    let train: HomeTraining
    let start: () -> Void                   // Training starten
    let tick: (FlowItem) -> Void
    let session: (SportSession) -> Void
    let open: (FlowItem, SportSession?) -> Void
    @AppStorage(MuscleFigure.key) private var figure = "auto"
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let list = day.items.filter { $0.id != main }
        let after: String? = follower
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, x in
                row(x, after: x.id == after).overlay(alignment: .top) { if i > 0 { Divider() } }
            }
            ForEach(Array(day.extra.enumerated()), id: \.element.id) { i, s in
                sport(s).overlay(alignment: .top) { if i > 0 || !list.isEmpty { Divider() } }
            }
        }
        .padding(.horizontal, 16)
        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .animation(.smooth, value: day)
    }

    // Der nächste offene Punkt nach dem, was groß steht: „Danach …“
    private var follower: String? {
        guard let flow = day.flow, !flow.any, let i = flow.items.firstIndex(where: { $0.id == main }), !flow.items[i].done else { return nil }
        return flow.items.dropFirst(i + 1).first { !$0.done }?.id
    }

    private func sub(_ x: FlowItem, _ s: SportSession?) -> String {
        if let s { return s.line }
        if x.done { return x.did.isEmpty ? "Erledigt" : x.did }
        return x.info(phase: day.flow?.phase ?? false)
    }

    @ViewBuilder private func row(_ x: FlowItem, after: Bool) -> some View {
        let s = day.recorded[x.id]
        let large: Bool = typeSize >= .xxxLarge
        let lay: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        lay {
            Button { open(x, s) } label: {
                HStack(spacing: 13) {
                    RowPicture(name: x.kind == .train && !x.id.hasPrefix("sid:") ? train.picture(MuscleFigure.resolve(figure)) : x.picture(MuscleFigure.resolve(figure)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(after ? "Danach \(x.name)" : x.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Text(sub(x, s)).font(.footnote).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(s != nil ? "Öffnet die Aufzeichnung" : !x.sid.isEmpty ? "Öffnet die Zusammenfassung" : "Öffnet den Tag in Fitness")
            trailing(x)
        }
        .padding(.vertical, 12)
    }

    // Aufgezeichnet, aber nicht geplant. Ohne eigenes Bild steht das Zeichen der Sportart
    private func sport(_ s: SportSession) -> some View {
        Button { session(s) } label: {
            HStack(spacing: 13) {
                if HomeTodayInfo.pictured.contains(s.sport) { RowPicture(name: HomeTodayInfo.image(s.sport)) } else {
                    Image(systemName: s.symbol).font(.title3).foregroundStyle(Glow.ink).frame(width: 54, height: 54)
                        .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text(s.line).font(.footnote).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                circle(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.title), \(s.line), erledigt")
        .accessibilityHint("Öffnet die Aufzeichnung")
        .accessibilityAddTraits(.isButton)
        .padding(.vertical, 12)
    }

    @ViewBuilder private func trailing(_ x: FlowItem) -> some View {
        if x.kind == .act, !x.done || x.hand {
            // Von Hand abgehakt lässt sich zurücknehmen, Aufgezeichnetes nicht
            Button { tick(x) } label: { circle(x.done) }
                .buttonStyle(.plain)
                .accessibilityLabel("\(x.name) geschafft")
                .accessibilityAddTraits(x.done ? .isSelected : [])
        } else if x.done {
            circle(true).accessibilityLabel("Erledigt")
        } else if train.started == nil || train.finished != nil {
            Button { if x.kind == .train { start() } else { open(x, nil) } } label: {
                Text("Starten").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(HomeTile.button, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(TilePress())
            .accessibilityLabel("\(x.name) starten")
        }
    }

    private func circle(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2)
            .foregroundStyle(on ? Glow.ink : Color.secondary)
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
}
