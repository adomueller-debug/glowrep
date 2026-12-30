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
                    .background(drag == x.id ? HomeTile.lift : Color.clear, in: RoundedRectangle(cornerRadius: HomeTile.nest(16), style: .continuous))
                    .shadow(color: .black.opacity(drag == x.id ? 0.16 : 0), radius: 10, y: 4)
                    .overlay(alignment: .top) { if i > 0, drag == nil { RowLine() } }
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
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .sensoryFeedback(.selection, trigger: goal)
        // Geste abgebrochen (Anruf, Blatt zu): ohne Änderung loslassen
        .onChange(of: held) { _, now in
            guard !now else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                if !held, drag != nil { withAnimation(GlowMotion.swap) { drag = nil; shift = 0 } }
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
            Text("\(i + 1)").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Glow.sub).fixedSize()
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
            Image(systemName: "line.3.horizontal").font(.body.weight(.medium)).foregroundStyle(Glow.sub)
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
            if !s.isEmpty { Text(s).font(.footnote).foregroundStyle(Glow.sub) }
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
                withAnimation(GlowMotion.swap) { drag = nil; shift = 0 }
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
            withAnimation(GlowMotion.swap) { items = list }
        }
    }
}

// MARK: Blatt „nur heute anders“ (von „Passt heute nicht?“)

struct FlowDaySheet: View {
    var more: (() -> Void)?                 // „Etwas anderes passt nicht“
    let done: () async -> Void
    var close: (() -> Void)? = nil          // gesetzt: Seite in einem offenen Blatt, schließt am Ende das ganze Blatt
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var items: [FlowItem] = []
    @State private var off: Set<String> = []
    @State private var phase = false
    @State private var locked = false       // heute schon angefangen: nur noch Sport weglassen
    @State private var short = false
    @State private var busy = false

    var body: some View {
        PageStack(pushed: close != nil) {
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
            .toolbar { if close == nil { SheetClose { dismiss() } } }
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
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast) }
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
        withAnimation(GlowMotion.swap) { if off.contains(id) { off.remove(id) } else { off.insert(id) } }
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
            if let close { close() } else { dismiss() }
        }
    }
}

// MARK: Home: „Dein Tag“, der ganze Tag auf einer Achse (Jonas 2026-12-26, Entwurf B)

// Sport, Training, Supplemente, jetzt und „Ins Bett“ der Reihe nach. Einziger Ort dafür auf Home.
struct DayStop: Identifiable, Equatable {
    enum What: Equatable { case item(FlowItem, SportSession?), sport(SportSession), supps(String), now, bed }
    let id: String
    let what: What
    let rank: Int
    var minute: Int?            // Uhrzeit links, nil: keine feste
    var title: String
    var sub: String = ""
    var late: String?           // „Seit 2 Stunden offen“
    var done = false

    @MainActor
    static func list(train: HomeTraining, supps: [HomeSupp], sports: [SportSession], now: Date) -> [DayStop] {
        let minute: Int = Self.minute(now)
        let day: String = GlowrepShared.day(now)
        let items: [FlowItem] = train.day?.items ?? []
        let phase: Bool = train.day?.phase ?? false
        let rec: [SportSession] = sports.filter { $0.day == day && $0.minutes >= 10 }.sorted { $0.start < $1.start }
        let match = FlowMatch.split(items, rec.map(\.sport))
        let starts: [String: Int] = match.planned.mapValues { Self.minute(rec[$0].start) }
        let ranks: [String: Int] = DayOrder.ranks(items, starts: starts, minute: minute)
        var out: [DayStop] = [DayStop(id: "now", what: .now, rank: DayOrder.rank(minute, DayOrder.now), minute: minute, title: "Jetzt")]
        for x in items {
            let s: SportSession? = match.planned[x.id].map { rec[$0] }
            let at: Int? = x.done ? starts[x.id] ?? x.at : DayOrder.minutes(x.time)
            out.append(DayStop(id: x.id, what: .item(x, s), rank: ranks[x.id] ?? 0, minute: at, title: x.name,
                               sub: line(x, s, phase: phase, minute: minute), done: x.done))
        }
        for i in match.extra {
            let s = rec[i], at: Int = Self.minute(s.start)
            out.append(DayStop(id: s.id.uuidString, what: .sport(s), rank: DayOrder.rank(min(at, minute), 31), minute: at, title: s.title, sub: s.line, done: true))
        }
        for (time, xs) in Dictionary(grouping: supps, by: \.time) {
            let at: Int? = DayOrder.minutes(time)
            let taken: Bool = xs.allSatisfy(\.taken)
            out.append(DayStop(id: "s" + time, what: .supps(time), rank: DayOrder.rank(at ?? minute, 40), minute: at,
                               title: xs.count == 1 ? xs[0].name : "\(xs.count) Supplemente", sub: NowEngine.suppLine(xs),
                               late: taken ? nil : at.flatMap { DayOrder.late(minute - $0) }, done: taken))
        }
        if GlowrepCoach.shared.today?.night?.byDay != true { out.append(bed(now, minute)) }
        return out.sorted { ($0.rank, $0.id) < ($1.rank, $1.id) }
    }

    // Ende des Tages. Nach Mitternacht steht der Schlaf gleich nach jetzt, der Rest gehört zum neuen Tag
    @MainActor
    private static func bed(_ now: Date, _ minute: Int) -> DayStop {
        let night: Bool = minute < 300
        var b = NowEngine.bed(now)
        // Früh auf: Der Tag hat begonnen, gemeint ist der kommende Abend (KI-Tester 2026-12-28: „Ins Bett, noch 9 Minuten“ nach dem Training)
        if !night, minute < 12 * 60, now >= b.bed { b = NowEngine.bed(b.wake.addingTimeInterval(60)) }
        let late: Bool = now >= b.bed   // über der Zeit: zeigen, was noch bleibt
        let left: Double = late ? b.wake.timeIntervalSince(now) / 60 : b.need
        let asleep: String = HomeDuration.text(Int(left.rounded()))
        return DayStop(id: "bed", what: .bed, rank: night ? DayOrder.rank(minute, DayOrder.now + 5) : Int.max, minute: late ? nil : Self.minute(b.bed),
                       title: night ? "Schlafen" : "Ins Bett", sub: late ? "Noch \(asleep) bis \(CoachMath.clock(b.wake))" : "Damit du auf \(asleep) kommst")
    }

    private static func line(_ x: FlowItem, _ s: SportSession?, phase: Bool, minute: Int) -> String {
        if let s { return s.line }
        if x.done { return x.did.isEmpty ? "Erledigt" : x.did }
        if x.begun { return "Läuft gerade" }
        let long: String? = x.minutes > 0 && !(phase && x.kind == .act) ? HomeDuration.short(x.minutes) + (x.plus ? " mit Reha" : "") : nil
        // Steht die Uhrzeit links, nicht noch einmal. Eine Tageszeit, die vorbei ist, auch nicht
        let over: Bool = x.slot == "m" && minute >= 12 * 60 || x.slot == "n" && minute >= 18 * 60
        let when: String? = x.time != nil ? nil : over ? "Noch offen" : x.slot.isEmpty ? (phase ? "Egal wann" : nil) : FlowSay.word(x.slot)
        return [when, long].compactMap { $0 }.joined(separator: ", ")
    }

    private static func minute(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

struct DayAxis: View {
    let stops: [DayStop]
    let main: String?                       // dafür steht der Knopf schon über der Achse
    let canStart: Bool
    let start: () -> Void                   // Training starten
    let tick: (FlowItem) -> Void
    let take: (String) -> Void              // Supplemente dieser Uhrzeit abhaken
    let open: (DayStop) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var column: CGFloat = 44
    @ScaledMetric(relativeTo: .body) private var head: CGFloat = 26
    @ScaledMetric(relativeTo: .body) private var sign: CGFloat = 26   // Spalte der Zeichen wächst mit der Schrift

    private var large: Bool { typeSize >= .xxxLarge }   // Uhrzeit über dem Titel, sonst wird es zu eng
    private var inset: CGFloat { large ? 0 : column + 10 }

    var body: some View {
        let now: Int = stops.firstIndex { $0.what == .now } ?? 0
        let closed: Bool = self.closed
        VStack(alignment: .leading, spacing: 0) {
            Text("Dein Tag").font(.headline).padding(.bottom, 14).accessibilityAddTraits(.isHeader)
            ForEach(Array(stops.enumerated()), id: \.element.id) { i, x in
                let last: Bool = i == stops.count - 1
                row(x)
                    .padding(.bottom, last ? 0 : 20)
                    .background(alignment: .topLeading) {
                        // Strich bis zur Mitte des nächsten Zeichens, das deckend darüber liegt
                        if !last {
                            let run: Bool = i < now || closed
                            Rectangle().fill(HomeTile.track).frame(width: 2)
                                .overlay {
                                    Rectangle().fill(Glow.ink).scaleEffect(y: run ? 1 : 0, anchor: .top)
                                        .animation(flowing(i < now ? 0 : i - now), value: run)
                                }
                                .padding(.top, head / 2).padding(.bottom, -head / 2).padding(.leading, inset + sign / 2 - 1)
                        }
                    }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .animation(GlowMotion.swap, value: stops)
    }

    // Alles von heute erledigt: Der Strich läuft weiter bis zum Mond
    private var closed: Bool {
        let todo: [DayStop] = stops.filter { $0.what != .now && $0.what != .bed }
        return !todo.isEmpty && todo.allSatisfy(\.done)
    }

    // Stück für Stück, das nächste beginnt, wenn das vorige ankommt
    private func flowing(_ step: Int) -> Animation {
        GlowMotion.calm ? GlowMotion.swap : .easeInOut(duration: 0.3).delay(0.35 + Double(step) * 0.28)
    }

    @ViewBuilder private func row(_ x: DayStop) -> some View {
        let lay: AnyLayout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        lay {
            switch x.what {
            case .now: label(x).accessibilityElement(children: .ignore).accessibilityLabel("Jetzt, \(DayOrder.clock(x.minute ?? 0)) Uhr")
            case .bed: CoachLink(kind: CoachKind.sleep) { label(x) }.buttonStyle(.plain)
            default:
                Button { open(x) } label: { label(x) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(x))
                    .accessibilityHint(hint(x))
                    .accessibilityAddTraits(.isButton)
            }
            trailing(x).padding(.leading, large ? sign + 10 : 0)
        }
    }

    private func label(_ x: DayStop) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if !large {
                Text(x.minute.map(DayOrder.clock) ?? "").font(.subheadline.weight(x.what == .now ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(x.what == .now ? Glow.ink : Glow.sub).fixedSize()
                    .frame(width: column, height: head, alignment: .trailing)
            }
            mark(x).frame(width: sign, height: head)
            VStack(alignment: .leading, spacing: 1) {
                if large, let m = x.minute { Text(DayOrder.clock(m)).font(.subheadline).monospacedDigit().foregroundStyle(Glow.sub) }
                Text(x.title).font(.body.weight(.semibold)).foregroundStyle(x.what == .now ? Glow.ink : Color.primary).frame(minHeight: head)
                if let l = x.late { Text(l).font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink) }
                if !x.sub.isEmpty { Text(x.sub).font(.footnote).foregroundStyle(Glow.sub) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    // Haken = erledigt, Ring = offen, Punkt = jetzt, Mond = Ende des Tages
    @ViewBuilder private func mark(_ x: DayStop) -> some View {
        switch x.what {
        case .now:
            Circle().fill(Glow.ink).frame(width: 14, height: 14)
                .background { Circle().fill(HomeTile.button).frame(width: 24, height: 24) }
        case .bed:
            Image(systemName: "moon").font(.body).foregroundStyle(Glow.ink)
                .overlay {
                    // Füllt sich, wenn der Strich angekommen ist
                    Image(systemName: "moon.fill").font(.body).foregroundStyle(Glow.ink).opacity(closed ? 1 : 0)
                        .animation(flowing(stops.count - 1), value: closed)
                }
                .background { Circle().fill(HomeTile.card).frame(width: sign * 0.85, height: sign * 0.85) }
        default:
            DrawnCheck(done: x.done, size: sign * 0.85)
        }
    }

    // Offenes direkt von hier abhaken oder starten. Zurücknehmen geht nach einem Tipp auf die Zeile
    @ViewBuilder private func trailing(_ x: DayStop) -> some View {
        if !x.done {
            switch x.what {
            case .supps(let time): circle("\(x.title) genommen") { take(time) }
            case .item(let f, _):
                if f.kind == .act {
                    if !f.act.isEmpty { circle("\(f.name) geschafft") { tick(f) } }
                } else if canStart, f.id != main {
                    Button { if f.kind == .train { start() } else { open(x) } } label: {
                        Text("Starten").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(HomeTile.button, in: Capsule()).contentShape(Capsule())
                    }
                    .buttonStyle(TilePress())
                    .accessibilityLabel("\(f.name) starten")
                }
            default: EmptyView()
            }
        }
    }

    private func circle(_ name: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: "circle").font(.title2).foregroundStyle(Glow.sub)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    private func spoken(_ x: DayStop) -> String {
        let time: String? = x.minute.map { DayOrder.clock($0) + " Uhr" }
        let parts: [String?] = [time, x.title, x.late, x.sub.isEmpty || x.sub == "Erledigt" ? nil : x.sub, x.done ? "erledigt" : "offen"]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    private func hint(_ x: DayStop) -> String {
        switch x.what {
        case .sport: return "Öffnet die Aufzeichnung"
        case .supps: return "Öffnet deine Supplemente"
        case .item(let f, let s): return s != nil ? "Öffnet die Aufzeichnung" : f.sid.isEmpty ? "Öffnet den Tag in Fitness" : "Öffnet die Zusammenfassung"
        default: return ""
        }
    }
}
