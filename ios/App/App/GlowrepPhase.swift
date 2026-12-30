import SwiftUI
import UserNotifications

// MARK: - Alltag anders? (Jonas 2026-12-24)
// Urlaub, unterwegs, krank, verletzt oder Auszeit: für einen Zeitraum gilt ein eigenes Programm (ohne Geräte, Reha, Sportart
// oder Ruhe), danach läuft der Plan unverändert weiter. Rechnen und Speichern in index.html (window.GW_PHASE), hier nur
// die Eingabe (PhaseSheet), die Karte auf der Plan-Seite (PhaseCard) und die Worte für Frag celado (PhaseWords).

struct PhaseKind: Identifiable {
    let id: String, title: String, sub: String, picture: String
    static let all = [PhaseKind(id: "urlaub", title: "Urlaub", sub: "Übungen ohne Geräte", picture: "urlaub_sommer"),
                      PhaseKind(id: "reise", title: "Unterwegs", sub: "Kurz und überall", picture: "sport_wandern"),
                      PhaseKind(id: "krank", title: "Krank", sub: "Pause, dann sanft", picture: "sport_yoga"),
                      PhaseKind(id: "verletzt", title: "Verletzt", sub: "Rest weiter trainieren", picture: "sport_kampfsport"),
                      PhaseKind(id: "auszeit", title: "Auszeit", sub: "Einfach mal nichts", picture: "")]
    static func of(_ id: String) -> PhaseKind { all.first { $0.id == id } ?? all[0] }
    // Urlaub: November bis März und bei Ski die Schneelandschaft, sonst Palme und Meer. Monat des ersten Tages, ohne Angabe heute.
    func image(from: String = "", sport: String = "") -> String {
        guard id == "urlaub" else { return picture }
        let day: String = from.isEmpty ? GlowrepShared.day(Date()) : from
        let month: Int = Int(day.dropFirst(5).prefix(2)) ?? 6
        return sport == "ski" || month >= 11 || month <= 3 ? "urlaub_winter" : "urlaub_sommer"
    }
    // „So sieht dein Urlaub aus“
    static func headline(_ id: String) -> String {
        switch id {
        case "urlaub": return "So sieht dein Urlaub aus"
        case "auszeit": return "So sieht deine Auszeit aus"
        default: return "So sehen deine Tage aus"
        }
    }
}

// Ein Tag des Programms
struct PhaseDay: Identifiable, Equatable {
    let id: String             // Datum
    let what: String           // train, reha, rest
    let reha: Bool
    let min: Int
    let sport: String

    init?(_ o: [String: Any]?) {
        guard let o, let d = o["d"] as? String else { return nil }
        id = d
        what = o["what"] as? String ?? "rest"
        reha = o["reha"] as? Bool ?? false
        min = (o["min"] as? NSNumber)?.intValue ?? 0
        sport = o["spn"] as? String ?? ""
    }

    // „Ski fahren, 30 Min Training, Reha“ / „Frei“
    var text: String {
        var p: [String] = []
        if !sport.isEmpty { p.append(sport) }
        if what == "train" { p.append("\(min)\u{00A0}Min Training") }
        if reha { p.append("Reha") }
        return p.isEmpty ? "Frei" : p.joined(separator: ", ")
    }
}

struct PhaseSport: Identifiable, Equatable { let id: String, name: String }

// Laufende oder geplante Ausnahme
struct PhaseState: Equatable {
    var active = false, kind = "", label = "", until = "", next = "", from = "", to = ""
    var left = 1, train = 0, min = 30
    var reha = false, rest = false, rehaDone = false
    var sport: String?
    var sportName = ""
    var today: PhaseDay?
    var days: [PhaseDay] = []
    var order = "null"       // Reihenfolge des Tages als JS: null (nichts gewählt), 'any' (egal) oder Liste
    var hard = true           // nach einem harten Tag kürzer vorschlagen
    var later = ""            // „Urlaub ab Samstag, 2. Januar“: wartet, bis diese Ausnahme vorbei ist

    init?(_ v: Any?) {
        guard let o = v as? [String: Any], let k = o["kind"] as? String else { return nil }
        func n(_ x: String) -> Int { (o[x] as? NSNumber)?.intValue ?? 0 }
        func s(_ x: String) -> String { o[x] as? String ?? "" }
        kind = k
        active = o["active"] as? Bool ?? false
        label = s("label"); until = s("until"); next = s("next"); from = s("from"); to = s("to"); later = s("later")
        left = n("left"); train = n("train"); min = n("min")
        reha = o["reha"] as? Bool ?? false
        rest = o["rest"] as? Bool ?? false
        rehaDone = o["rehaDone"] as? Bool ?? false
        sport = o["sp"] as? String
        sportName = s("spn")
        today = PhaseDay(o["today"] as? [String: Any])
        days = (o["days"] as? [[String: Any]] ?? []).compactMap { PhaseDay($0) }
        hard = o["hard"] as? Bool ?? true
        if o["flow"] as? String == "any" { order = "'any'" }
        else if let f = o["flow"] as? [[String: Any]], !f.isEmpty {
            order = "[" + f.map { "{k:\(jsString($0["k"] as? String ?? "")),t:\(jsString($0["t"] as? String ?? ""))}" }.joined(separator: ",") + "]"
        }
    }

    @MainActor static func load(_ engine: GlowrepEngine) async -> PhaseState? { PhaseState(await engine.json("GW_PHASE.state()")) }

    // „Urlaub, noch 4 Tage“
    var badge: String { left <= 1 ? "\(label), letzter Tag" : "\(label), noch \(left) Tage" }
    // „Ganzkörper, Reha und Ski fahren“
    var program: String {
        var p: [String] = []
        if days.contains(where: { $0.what == "train" }) { p.append("Ganzkörper") }
        if days.contains(where: \.reha) { p.append("Reha") }
        if !sportName.isEmpty { p.append(sportName) }
        guard let last = p.last else { return "Kein Training, deine Serie bleibt" }
        return p.count == 1 ? last : p.dropLast().joined(separator: ", ") + " und " + last
    }
}

// MARK: - Blatt: drei Fragen, darunter sofort jeder Tag

struct PhaseSheet: View {
    var kind: String? = nil                 // vorgewählter Anlass (Frag celado, Befinden „Krank“)
    var close: (() -> Void)? = nil          // gesetzt: Seite in einem offenen Blatt, schließt am Ende das ganze Blatt
    var done: () async -> Void = {}
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var step = 0             // 0 Anlass, 1 Zeitraum und Programm, 2 Reihenfolge
    @State private var flow: [FlowItem] = []   // was zuerst kommt
    @State private var order = "null"          // gespeicherte Reihenfolge (PhaseState.order)
    @State private var hard = true
    @State private var picked = "urlaub"
    @State private var from = Date()
    @State private var to = Date()
    @State private var datesTouched = false
    @State private var trainOn = true
    @State private var perWeek = 2
    @State private var min = 30
    @State private var reha = false
    @State private var sport = ""
    @State private var edits: [String: String] = [:]     // Tage, die der Nutzer selbst umgestellt hat
    @State private var hasReha = false
    @State private var sports: [PhaseSport] = []
    @State private var days: [PhaseDay] = []
    @State private var next = ""
    @State private var why = ""
    @State private var lost = ""           // andere Ausnahme, die beim Übernehmen wegfällt
    @State private var keep = ""           // andere Ausnahme, die bleibt: „Urlaub ab Samstag, 2. Januar“
    @State private var ready = false
    @AppStorage(NowNotes.backKey) private var remind = true
    @State private var busy = false
    // Das Bild der angetippten Kachel fliegt in den Kopf der nächsten Seite und zurück (Jonas 2026-12-30)
    @State private var tiles: [String: CGRect] = [:]
    @State private var slot: CGRect = .zero
    @State private var flight: Flight?

    private struct Flight: Equatable { let kind: String, image: String; var rect: CGRect }
    private static let space = "phaseSheet"

    private struct Input: Equatable { var kind, from, to: String; var train, min: Int; var reha: Bool; var sport: String; var edits: [String: String] }
    private var input: Input {
        Input(kind: picked, from: GlowrepShared.day(from), to: GlowrepShared.day(to), train: trainOn ? perWeek : 0, min: min,
              reha: reha, sport: sport, edits: edits)
    }

    var body: some View {
        PageStack(pushed: close != nil) {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    if step == 0 { reasons } else if step == 2 { ordering } else {
                        heading
                        period
                        program
                        list
                        LineCard { SwitchRow(title: "Erinnern, wenn es weitergeht", sub: "Am Morgen danach um 9:00\u{00A0}Uhr", symbol: "bell", on: $remind) }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .glowStep(step)
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar {
                if step == 0 {
                    if close == nil { SheetClose { dismiss() } }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { if step == 2, order != "'any'" { order = FlowItem.js(flow) }; back() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Zurück")
                    }
                }
            }
            .navigationBarBackButtonHidden(step > 0)
            .safeAreaInset(edge: .bottom) {
                if step == 2 {
                    VStack(spacing: 0) {
                        Button("Übernehmen") { Task { await apply(FlowItem.js(flow)) } }.buttonStyle(NowPrimaryStyle())
                        Button("Reihenfolge egal") { Task { await apply("'any'") } }.buttonStyle(PlainLinkStyle())
                    }
                    .disabled(busy)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Glow.bg)
                }
                if step == 1 {
                    Button(asksOrder ? "Weiter" : ["urlaub", "auszeit"].contains(picked) ? "\(PhaseKind.of(picked).title) \(later ? "eintragen" : "starten")" : "Übernehmen") { Task { await advance() } }
                        .buttonStyle(NowPrimaryStyle())
                        .disabled(busy || days.isEmpty).opacity(days.isEmpty ? 0.4 : 1)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Glow.bg)
                }
            }
        }
        .coordinateSpace(name: Self.space)
        .overlay(alignment: .topLeading) {
            if let f = flight {
                Image(f.image).resizable().scaledToFit()
                    .frame(width: f.rect.width, height: f.rect.height)
                    .offset(x: f.rect.minX, y: f.rect.minY)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast) }
        .task { await setup() }
        .task(id: input) { if ready { await preview() } }
        .sensoryFeedback(.selection, trigger: picked)
        .sensoryFeedback(.selection, trigger: edits)
    }

    // Was kommt zuerst? Nur, wenn es neben der Sportart noch Training oder Reha gibt
    @ViewBuilder private var ordering: some View {
        PageSay(fact: "Was kommt zuerst?", meaning: "So läuft jeder Tag, bis du etwas änderst.")
        FlowOrderList(items: $flow, bare: true, sub: orderSub)
        SmallPrint("Zieh eine Zeile an den Strichen nach oben oder unten. Tippe auf die Tageszeit, um sie zu ändern.")
        if order == "'any'" { SmallPrint("Bisher ist dir die Reihenfolge egal. Mit „Übernehmen“ gilt diese hier.") }
        if flow.contains(where: { $0.kind == .train }) {
            LineCard { SwitchRow(title: "Nach einem harten Tag kürzer", sub: "celado schlägt es vor, du entscheidest", on: $hard) }
        }
    }

    private func orderSub(_ x: FlowItem) -> String {
        let n: String = x.days == length ? "jeden Tag" : x.days == 1 ? "1 Tag" : "\(x.days) Tage"
        if x.minutes > 0 { return "\(HomeDuration.short(x.minutes)), \(n)" }
        return String(n.prefix(1)).uppercased() + String(n.dropFirst())
    }

    // Neben der Sportart gibt es noch Training oder Reha
    private var asksOrder: Bool { !sport.isEmpty && days.contains { $0.what != "rest" } }

    // Beginnt erst an einem anderen Tag
    private var later: Bool { GlowrepShared.day(from) > GlowrepShared.day(Date()) }

    private func advance() async {
        if asksOrder {
            let list = FlowItem.parse(await engine.json("GW_FLOW.plan(\(Self.js(input, flow: order, hard: hard)))"))
            if list.count > 1 {
                flow = list
                withAnimation(GlowMotion.swap) { step = 2 }
                return
            }
        }
        await apply(order)
    }

    private func head(_ t: String) -> some View { HomeSectionTitle(text: t) }

    private var length: Int {
        let cal = Calendar.current
        return (cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: to)).day ?? 0) + 1
    }
    private var fact: String { "\(PhaseKind.of(picked).title) bis \(TrendFmt.date(GlowrepShared.day(to), length > 6 ? "d. MMMM" : "EEEE"))." }
    private var meaning: String {
        let n: String = length == 1 ? "Ein Tag" : "\(CountWord.of(length, start: true)) Tage"
        return "\(n), danach geht dein Plan normal weiter."
    }

    // Was ist los?
    @ViewBuilder private var reasons: some View {
        PageSay(fact: "Was ist los bei dir?", meaning: "celado legt den Plan zur Seite und holt dich danach ab.")
        TileGrid {
            ForEach(PhaseKind.all.filter { !$0.picture.isEmpty }) { k in
                Button { go(k.id) } label: {
                    PictureTile(title: k.title, sub: k.sub) {
                        Image(k.image()).resizable().scaledToFit()
                            .opacity(flight?.kind == k.id ? 0 : 1)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { tiles[k.id] = $0 }
                            .padding(12)
                    }
                }
                .buttonStyle(TilePress())
            }
        }
        LineCard {
            ForEach(PhaseKind.all.filter { $0.picture.isEmpty }) { k in
                OpenRow(title: k.title, sub: k.sub, symbol: "moon") { go(k.id) }
            }
        }
    }

    private func go(_ k: String) {
        choose(k)
        let from: CGRect? = tiles[k]
        slot = .zero
        if flies, let r = from { flight = Flight(kind: k, image: PhaseKind.of(k).image(), rect: r) }
        withAnimation(GlowMotion.swap) { step = 1 }
        // Bleibt der Platz im Kopf aus, darf das Bild nicht in der Luft hängen
        guard flight != nil else { return }
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if slot == .zero { flight = nil }
        }
    }

    private func back() {
        if step == 1, flies, slot != .zero, let r = tiles[picked] {
            flight = Flight(kind: picked, image: PhaseKind.of(picked).image(), rect: slot)
            withAnimation(GlowMotion.swap) { step = 0 }
            fly(to: r)
        } else {
            withAnimation(GlowMotion.swap) { step -= 1 }
        }
    }

    private func fly(to r: CGRect) {
        withAnimation(GlowMotion.card) { flight?.rect = r } completion: { flight = nil }
    }

    // Kein Bild bei Auszeit und bei sehr großer Schrift, dort braucht der Satz die Breite
    private var pictured: Bool { typeSize < .xxxLarge && !PhaseKind.of(picked).picture.isEmpty }
    private var flies: Bool { pictured && !GlowMotion.calm }

    @ViewBuilder private var heading: some View {
        if pictured {
            HStack(alignment: .top, spacing: 8) {
                PageSay(fact: fact, meaning: meaning)
                Image(PhaseKind.of(picked).image()).resizable().scaledToFit()
                    .frame(width: 88, height: 88)
                    .opacity(flight == nil ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { r in
                        let first: Bool = slot == .zero
                        slot = r
                        if first, flight != nil { fly(to: r) }
                    }
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
        } else {
            PageSay(fact: fact, meaning: meaning)
        }
    }

    // Bis wann? Höchstens 28 Tage
    private var period: some View { RangeCalendar(from: $from, to: $to) { datesTouched = true } }

    // Was machst du trotzdem?
    private var program: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Was machst du trotzdem?")
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { trainOn }, set: { trainOn = $0; edits = [:] })) { label("figure.core.training", "Ohne Geräte", "Liegestütze, Beine, Bauch") }
                    .tint(Glow.toggle)
                if trainOn {
                    Text("Trainings pro Woche").font(.subheadline).foregroundStyle(Glow.sub).accessibilityHidden(true)
                    Picker("Trainings pro Woche", selection: Binding(get: { perWeek }, set: { perWeek = $0; edits = [:] })) {
                        ForEach(1...4, id: \.self) { n in Text("\(n)×").tag(n).accessibilityLabel("\(n)-mal pro Woche") }
                    }
                    .modifier(SegmentStyle())
                    Picker("Dauer", selection: $min) { Text("20 Min").tag(20); Text("30 Min").tag(30); Text("45 Min").tag(45) }
                        .modifier(SegmentStyle())
                }
                RowLine()
                if hasReha {
                    Toggle(isOn: Binding(get: { reha }, set: { reha = $0; edits = [:] })) { label("cross.case", "Reha", "Deine Übungen wie gewohnt") }
                        .tint(Glow.toggle)
                } else {
                    label("cross.case", "Reha", "Wähle zuerst auf der Plan-Seite bei Reha, was weh tut")
                }
                RowLine()
                Menu {
                    Picker("Sportart", selection: $sport) {
                        Text("Keine").tag("")
                        ForEach(sports) { s in Text(s.name).tag(s.id) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        label(sport.isEmpty ? "figure.run" : HomeAct.icon(sport), "Sportart", sport.isEmpty ? "Zum Beispiel Ski fahren oder Wandern" : "\(sportName), jeden Tag")
                        Spacer(minLength: 4)
                        Text("Ändern").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        }
        .animation(GlowMotion.swap, value: trainOn)
    }

    private var sportName: String { sports.first { $0.id == sport }?.name ?? "" }

    private func label(_ symbol: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 12) {
            LineSymbol(name: symbol)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(sub).font(.footnote).foregroundStyle(Glow.sub).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // Jeder Tag, antippen wechselt Training → Reha → frei
    @ViewBuilder private var list: some View {
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    head(PhaseKind.headline(picked))
                    SmallPrint("Tippe auf einen Tag, um ihn zu ändern.")
                }
                VStack(spacing: 0) {
                    ForEach(days) { d in
                        Button { cycle(d) } label: { dayRow(d) }
                            .buttonStyle(.plain)
                            .accessibilityHint(reha ? "Wechselt zwischen Training, Reha und frei" : "Wechselt zwischen Training und frei")
                    }
                }
                .padding(.vertical, 6)
                .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                SmallPrint("Dein Plan läuft ab \(next) weiter. Deine Serie bleibt.")
                if !keep.isEmpty { SmallPrint("„\(keep)“ bleibt eingetragen.") }
                if !lost.isEmpty {
                    Label("Das überschneidet sich. „\(lost)“ fällt damit weg.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if !why.isEmpty {
            Text(why).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dayRow(_ d: PhaseDay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(Self.short(d.id)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Glow.sub)
                .fixedSize().frame(minWidth: 58, alignment: .leading)
            Image(systemName: d.what == "rest" ? "circle" : "circle.fill").font(.system(size: 8))
                .foregroundStyle(d.what == "rest" ? Glow.sub : Glow.ink).accessibilityHidden(true)
            Text(d.text).font(.body.weight(d.what == "train" ? .semibold : .regular)).foregroundStyle(.primary)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private static let shortFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEEEE d."
        return f
    }()
    // „Mo 28.“
    static func short(_ day: String) -> String { GlowrepShared.date(day, time: "12:00").map { shortFmt.string(from: $0) } ?? "" }

    private func cycle(_ d: PhaseDay) {
        let order = reha ? ["train", "reha", "rest"] : ["train", "rest"]
        let i = order.firstIndex(of: d.what) ?? order.count - 1
        edits[d.id] = order[(i + 1) % order.count]
    }

    private func choose(_ k: String) {
        guard k != picked else { return }
        picked = k
        // Krank ist man jetzt: Zeitraum und Sportart eines geplanten Urlaubs passen dann nicht mehr
        if ["krank", "verletzt"].contains(k) {
            from = Calendar.current.startOfDay(for: Date())
            datesTouched = false
        }
        if ["krank", "verletzt", "auszeit"].contains(k) { sport = "" }
        Task { await defaults(k) }
    }

    private func defaults(_ k: String) async {
        let o = await engine.json("GW_PHASE.defaults(\(jsString(k)))") as? [String: Any]
        guard picked == k else { return }
        let n = (o?["train"] as? NSNumber)?.intValue ?? 0
        trainOn = n > 0
        if n > 0 { perWeek = n }
        reha = o?["reha"] as? Bool ?? false
        edits = [:]
        if !datesTouched { to = Calendar.current.date(byAdding: .day, value: k == "krank" ? 2 : 6, to: from) ?? from }
    }

    private func setup() async {
        guard !ready else { return }
        if let i = await engine.json("GW_PHASE.info()") as? [String: Any] {
            hasReha = i["hasReha"] as? Bool ?? false
            sports = (i["sports"] as? [[String: Any]] ?? []).compactMap { s in
                guard let k = s["k"] as? String, let n = s["n"] as? String else { return nil }
                return PhaseSport(id: k, name: n)
            }
        }
        let old = await PhaseState.load(engine)
        if let s = old, kind == nil || kind == s.kind {
            picked = s.kind
            step = 1
            let start = Calendar.current.startOfDay(for: Date())
            from = Swift.max(start, GlowrepShared.date(s.from, time: "12:00") ?? start)
            to = Swift.max(from, GlowrepShared.date(s.to, time: "12:00") ?? from)
            datesTouched = true
            trainOn = s.train > 0
            perWeek = s.train > 0 ? Swift.min(4, s.train) : 2
            min = s.min >= 45 ? 45 : 30
            reha = s.reha
            sport = s.sport ?? ""
            order = s.order
            hard = s.hard
            if !sport.isEmpty, !sports.contains(where: { $0.id == sport }) { sports.append(PhaseSport(id: sport, name: s.sportName)) }
            // Selbst geänderte Tage wiederfinden: dort weicht das Programm vom Vorschlag ab
            let plain = await fetch(input).days
            for d in s.days {
                if let p = plain.first(where: { $0.id == d.id }), p.what != d.what { edits[d.id] = d.what }
            }
        } else {
            picked = kind ?? "urlaub"
            if kind != nil { step = 1 }
            await defaults(picked)
        }
        ready = true
        await preview()
    }

    private static func js(_ i: Input, flow: String = "null", hard: Bool = true) -> String {
        let sp: String = i.sport.isEmpty ? "null" : jsString(i.sport)
        let e: String = i.edits.map { "\(jsString($0.key)):\(jsString($0.value))" }.joined(separator: ",")
        return "{kind:\(jsString(i.kind)),from:\(jsString(i.from)),to:\(jsString(i.to)),train:\(i.train),min:\(i.min),reha:\(i.reha),sp:\(sp),flow:\(flow),hard:\(hard),days:{\(e)}}"
    }

    private func fetch(_ i: Input) async -> (days: [PhaseDay], next: String, why: String, keep: String, lost: String) {
        guard let o = await engine.json("GW_PHASE.preview(\(Self.js(i)))") as? [String: Any] else { return ([], "", "", "", "") }
        return ((o["days"] as? [[String: Any]] ?? []).compactMap { PhaseDay($0) }, o["next"] as? String ?? "", o["why"] as? String ?? "", o["keep"] as? String ?? "", o["lost"] as? String ?? "")
    }

    private func preview() async {
        let r = await fetch(input)
        guard !Task.isCancelled else { return }
        withAnimation(GlowMotion.swap) { days = r.days; next = r.next; why = r.why; keep = r.keep; lost = r.lost }
    }

    private func apply(_ flow: String) async {
        busy = true
        defer { busy = false }
        guard await engine.json("GW_PHASE.start(\(Self.js(input, flow: flow, hard: hard)))") as? Bool == true else {
            why = "Das hat gerade nicht geklappt. Versuch es bitte noch einmal."
            days = []
            step = 1
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if remind, await GlowrepReminders.shared.status() == "ask" {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
        await NowNotes.schedule(engine, force: true)
        await done()
        if let close { close() } else { dismiss() }
    }
}

// MARK: - Beenden immer mit Rückfrage (Plan und Home): Das restliche Programm fällt weg

struct PhaseEndDialog: ViewModifier {
    @Binding var open: Bool
    let end: () async -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Ausnahme beenden?", isPresented: $open, titleVisibility: .visible) {
            Button("Beenden") { Task { await end() } }
            DialogCancel()
        } message: {
            Text("Dein Plan läuft sofort weiter. Was du schon trainiert hast, bleibt.")
        }
    }
}

// MARK: - Plan-Seite: leise Zeile ohne Ausnahme, Karte mit „Ändern“ und „Beenden“, wenn eine läuft oder geplant ist

struct PhaseCard: View {
    // Plan-Seite: läuft eine Ausnahme, steht sie oben, sonst unter der Woche der Weg dorthin
    enum Place { case running, entry }
    var place: Place
    var rev = 0
    var changed: () async -> Void = {}
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var state: PhaseState?
    @State private var loaded = false
    @State private var open = false
    @State private var ending = false

    var body: some View {
        Group {
            if let s = state {
                if place == .running { running(s) }
            } else if place == .entry, loaded {
                Button { open = true } label: {
                    VStack(spacing: 1) {
                        Text("Alltag anders?")
                        Text("Urlaub, krank oder unterwegs").font(.footnote).foregroundStyle(Glow.sub)
                    }
                }
                .buttonStyle(SoftButtonStyle())
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task(id: "\(engine.dataRev)|\(rev)") { state = await PhaseState.load(engine); loaded = true }
        .sheet(isPresented: $open) {
            PhaseSheet(done: { await reload() }).environmentObject(engine)
        }
        .modifier(PhaseEndDialog(open: $ending) { _ = await engine.json("GW_PHASE.end()"); await reload() })
    }

    private func reload() async {
        state = await PhaseState.load(engine)
        await changed()
    }

    private func running(_ s: PhaseState) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                let pic: String = PhaseKind.of(s.kind).image(from: s.from, sport: s.sport ?? "")
                if !pic.isEmpty { RowPicture(name: pic) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.active ? s.until : "\(s.label) geplant").font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(s.active ? s.program : "\(PhaseSheet.short(s.from)) bis \(PhaseSheet.short(s.to))\n\(s.program)")
                        .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    if !s.later.isEmpty {
                        Text("Danach \(s.later)").font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            let lay = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            lay {
                button("Ändern") { open = true }
                button("Beenden") { ending = true }
            }
        }
        .modifier(TileBack())
    }

    private func button(_ t: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(HomeTile.button, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Frag celado: „Ich bin nächste Woche im Urlaub“ öffnet das Blatt mit passendem Anlass
enum PhaseWords {
    private static let words: [(String, [String])] = [
        ("krank", [" krank ", " krank,", " krank.", " krank!", "erkältet", "grippe", "fieber"]),
        ("verletzt", ["verletzt", "gezerrt", "verstaucht"]),
        ("reise", ["verreist", "verreise", "dienstreise", "geschäftsreise", "auf reisen", "unterwegs"]),
        ("urlaub", ["urlaub", "ferien", "skiurlaub"]),
        ("auszeit", ["auszeit", "pausieren", "trainingspause", "pause vom training"])]
    // Rückblick („war ich im Urlaub?“) und Fragen nach Daten sind keine Bitte
    private static let past = [" war ", " waren ", " hatte ", "letzte", "letzten", "nach dem", "nach der", "seit dem"]

    static func kind(_ s: String) -> String? {
        let t = " " + s.lowercased() + " "
        guard !TodayWords.isQuestion(s), !past.contains(where: { t.contains($0) }) else { return nil }
        return words.first { w in w.1.contains { t.contains($0) } }?.0
    }
}
