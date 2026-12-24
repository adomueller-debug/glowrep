import SwiftUI

// MARK: - Alltag anders? (Jonas 2026-12-24)
// Urlaub, unterwegs, krank, verletzt oder Auszeit: für einen Zeitraum gilt ein eigenes Programm (ohne Geräte, Reha, Sportart
// oder Ruhe), danach läuft der Plan unverändert weiter. Rechnen und Speichern in index.html (window.GW_PHASE), hier nur
// die Eingabe (PhaseSheet), die Karte auf der Plan-Seite (PhaseCard) und die Worte für Frag celado (PhaseWords).

struct PhaseKind: Identifiable {
    let id: String, title: String, symbol: String
    static let all = [PhaseKind(id: "urlaub", title: "Urlaub", symbol: "sun.max"), PhaseKind(id: "reise", title: "Unterwegs", symbol: "suitcase"),
                      PhaseKind(id: "krank", title: "Krank", symbol: "bed.double"), PhaseKind(id: "verletzt", title: "Verletzt", symbol: "bandage"),
                      PhaseKind(id: "auszeit", title: "Auszeit", symbol: "pause")]
    static func of(_ id: String) -> PhaseKind { all.first { $0.id == id } ?? all[0] }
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

    // „Ski, 30 Min Training, Reha“ / „Frei“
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

    init?(_ v: Any?) {
        guard let o = v as? [String: Any], let k = o["kind"] as? String else { return nil }
        func n(_ x: String) -> Int { (o[x] as? NSNumber)?.intValue ?? 0 }
        func s(_ x: String) -> String { o[x] as? String ?? "" }
        kind = k
        active = o["active"] as? Bool ?? false
        label = s("label"); until = s("until"); next = s("next"); from = s("from"); to = s("to")
        left = n("left"); train = n("train"); min = n("min")
        reha = o["reha"] as? Bool ?? false
        rest = o["rest"] as? Bool ?? false
        rehaDone = o["rehaDone"] as? Bool ?? false
        sport = o["sp"] as? String
        sportName = s("spn")
        today = PhaseDay(o["today"] as? [String: Any])
        days = (o["days"] as? [[String: Any]] ?? []).compactMap { PhaseDay($0) }
    }

    @MainActor static func load(_ engine: GlowrepEngine) async -> PhaseState? { PhaseState(await engine.json("GW_PHASE.state()")) }

    // „Urlaub, noch 4 Tage“
    var badge: String { left <= 1 ? "\(label), letzter Tag" : "\(label), noch \(left) Tage" }
    // „Ohne Geräte, Reha und Ski“
    var program: String {
        var p: [String] = []
        if days.contains(where: { $0.what == "train" }) { p.append("Ohne Geräte") }
        if days.contains(where: \.reha) { p.append("Reha") }
        if !sportName.isEmpty { p.append(sportName) }
        guard let last = p.last else { return "Kein Training, deine Serie bleibt" }
        return p.count == 1 ? last : p.dropLast().joined(separator: ", ") + " und " + last
    }
}

// MARK: - Blatt: drei Fragen, darunter sofort jeder Tag

struct PhaseSheet: View {
    var kind: String? = nil                 // vorgewählter Anlass (Frag celado, Befinden „Krank“)
    var done: () async -> Void = {}
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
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
    @State private var replaces: String?   // andere Ausnahme, die beim Übernehmen wegfällt
    @State private var ready = false
    @State private var busy = false

    private struct Input: Equatable { var kind, from, to: String; var train, min: Int; var reha: Bool; var sport: String; var edits: [String: String] }
    private var input: Input {
        Input(kind: picked, from: GlowrepShared.day(from), to: GlowrepShared.day(to), train: trainOn ? perWeek : 0, min: min,
              reha: reha, sport: sport, edits: edits)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Alltag anders?").font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                    reasons
                    period
                    program
                    list
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button { Task { await apply() } } label: {
                    Text("Übernehmen").font(.headline).frame(maxWidth: .infinity).frame(minHeight: 30)
                }
                .glowStyle(prominent: true, floating: true)
                .disabled(busy || days.isEmpty)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(.snappy, value: engine.toast) }
        .task { await setup() }
        .task(id: input) { if ready { await preview() } }
        .sensoryFeedback(.selection, trigger: picked)
        .sensoryFeedback(.selection, trigger: edits)
    }

    private func head(_ t: String) -> some View { Text(t).font(.headline).fixedSize(horizontal: false, vertical: true) }

    // Was ist los?
    private var reasons: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Was ist los?")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : typeSize >= .xLarge ? 2 : 3), spacing: 8) {
                ForEach(PhaseKind.all) { k in
                    let on = picked == k.id
                    Button { choose(k.id) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: k.symbol).font(.system(size: 19, weight: .medium)).frame(height: 24).accessibilityHidden(true)
                            Text(k.title).font(.subheadline.weight(.semibold)).fixedSize()
                        }
                        .foregroundStyle(on ? Glow.ink : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Glow.ink : .clear, lineWidth: 2))
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    // Bis wann? Höchstens 28 Tage
    private var period: some View {
        let start = Calendar.current.startOfDay(for: Date())
        let last = Calendar.current.date(byAdding: .day, value: 27, to: from) ?? from
        return VStack(alignment: .leading, spacing: 10) {
            head("Bis wann?")
            VStack(spacing: 0) {
                DatePicker("Von", selection: Binding(get: { from }, set: { moveStart($0) }), in: start..., displayedComponents: .date)
                    .frame(minHeight: 52)
                Divider()
                DatePicker("Bis", selection: Binding(get: { to }, set: { to = $0; datesTouched = true }), in: from...last, displayedComponents: .date)
                    .frame(minHeight: 52)
            }
            .tint(Glow.ink)
            .padding(.horizontal, 14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .environment(\.locale, Locale(identifier: "de_DE"))
    }

    // Was machst du trotzdem?
    private var program: some View {
        VStack(alignment: .leading, spacing: 10) {
            head("Was machst du trotzdem?")
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { trainOn }, set: { trainOn = $0; edits = [:] })) { label("figure.core.training", "Ohne Geräte", "Liegestütze, Beine, Bauch") }
                    .tint(Glow.toggle)
                if trainOn {
                    Picker("Trainings pro Woche", selection: Binding(get: { perWeek }, set: { perWeek = $0; edits = [:] })) {
                        ForEach(1...4, id: \.self) { n in Text("\(n)×").tag(n).accessibilityLabel("\(n)-mal pro Woche") }
                    }
                    .pickerStyle(.segmented)
                    Picker("Dauer", selection: $min) { Text("20 Min").tag(20); Text("30 Min").tag(30); Text("45 Min").tag(45) }
                        .pickerStyle(.segmented)
                }
                Divider()
                if hasReha {
                    Toggle(isOn: Binding(get: { reha }, set: { reha = $0; edits = [:] })) { label("cross.case", "Reha", "Deine Übungen wie gewohnt") }
                        .tint(Glow.toggle)
                } else {
                    label("cross.case", "Reha", "Wähle zuerst auf der Plan-Seite bei Reha, was weh tut")
                }
                Divider()
                Menu {
                    Picker("Sportart", selection: $sport) {
                        Text("Keine").tag("")
                        ForEach(sports) { s in Text(s.name).tag(s.id) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        label(sport.isEmpty ? "figure.run" : HomeAct.icon(sport), "Sportart", sport.isEmpty ? "Zum Beispiel Ski oder Wandern" : "\(sportName), jeden Tag")
                        Spacer(minLength: 4)
                        Text("Ändern").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .animation(.snappy(duration: 0.25), value: trainOn)
    }

    private var sportName: String { sports.first { $0.id == sport }?.name ?? "" }

    private func label(_ symbol: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 12) {
            GlowIcon(symbol: symbol, size: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(sub).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // Jeder Tag, antippen wechselt Training → Reha → frei
    @ViewBuilder private var list: some View {
        if !days.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(PhaseKind.headline(picked)).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    Text("Tippe auf einen Tag, um ihn zu ändern.").font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(days) { d in
                        Button { cycle(d) } label: { dayRow(d) }
                            .buttonStyle(.plain)
                            .accessibilityHint(reha ? "Wechselt zwischen Training, Reha und frei" : "Wechselt zwischen Training und frei")
                    }
                }
                .padding(.vertical, 6)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Text("Dein Plan bleibt, wie er ist, und läuft ab \(next) weiter. Deine Serie bleibt.")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let r = replaces {
                    Label("Es geht nur eine Ausnahme zur Zeit. „\(r)“ fällt damit weg.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if !why.isEmpty {
            Text(why).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dayRow(_ d: PhaseDay) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(Self.short(d.id)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                .fixedSize().frame(minWidth: 58, alignment: .leading)
            Image(systemName: d.what == "rest" ? "circle" : "circle.fill").font(.system(size: 8))
                .foregroundStyle(d.what == "rest" ? Color.secondary : Glow.ink).accessibilityHidden(true)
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

    private func moveStart(_ d: Date) {
        let cal = Calendar.current
        let len = Swift.max(0, cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: to)).day ?? 0)
        from = d
        to = cal.date(byAdding: .day, value: Swift.min(len, 27), to: d) ?? d
        datesTouched = true
    }

    private func choose(_ k: String) {
        guard k != picked else { return }
        picked = k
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
            let start = Calendar.current.startOfDay(for: Date())
            from = Swift.max(start, GlowrepShared.date(s.from, time: "12:00") ?? start)
            to = Swift.max(from, GlowrepShared.date(s.to, time: "12:00") ?? from)
            datesTouched = true
            trainOn = s.train > 0
            perWeek = s.train > 0 ? Swift.min(4, s.train) : 2
            min = s.min >= 45 ? 45 : 30
            reha = s.reha
            sport = s.sport ?? ""
            if !sport.isEmpty, !sports.contains(where: { $0.id == sport }) { sports.append(PhaseSport(id: sport, name: s.sportName)) }
            // Selbst geänderte Tage wiederfinden: dort weicht das Programm vom Vorschlag ab
            let plain = await fetch(input).days
            for d in s.days {
                if let p = plain.first(where: { $0.id == d.id }), p.what != d.what { edits[d.id] = d.what }
            }
        } else {
            replaces = old?.label
            picked = kind ?? "urlaub"
            await defaults(picked)
        }
        ready = true
        await preview()
    }

    private static func js(_ i: Input) -> String {
        let sp: String = i.sport.isEmpty ? "null" : jsString(i.sport)
        let e: String = i.edits.map { "\(jsString($0.key)):\(jsString($0.value))" }.joined(separator: ",")
        return "{kind:\(jsString(i.kind)),from:\(jsString(i.from)),to:\(jsString(i.to)),train:\(i.train),min:\(i.min),reha:\(i.reha),sp:\(sp),days:{\(e)}}"
    }

    private func fetch(_ i: Input) async -> (days: [PhaseDay], next: String, why: String) {
        guard let o = await engine.json("GW_PHASE.preview(\(Self.js(i)))") as? [String: Any] else { return ([], "", "") }
        return ((o["days"] as? [[String: Any]] ?? []).compactMap { PhaseDay($0) }, o["next"] as? String ?? "", o["why"] as? String ?? "")
    }

    private func preview() async {
        let r = await fetch(input)
        guard !Task.isCancelled else { return }
        withAnimation(.snappy(duration: 0.2)) { days = r.days; next = r.next; why = r.why }
    }

    private func apply() async {
        busy = true
        defer { busy = false }
        guard await engine.json("GW_PHASE.start(\(Self.js(input)))") as? Bool == true else {
            why = "Das hat gerade nicht geklappt. Versuch es bitte noch einmal."
            days = []
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        await done()
        dismiss()
    }
}

// MARK: - Beenden immer mit Rückfrage (Plan und Home): Das restliche Programm fällt weg

struct PhaseEndDialog: ViewModifier {
    @Binding var open: Bool
    let end: () async -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("Ausnahme beenden?", isPresented: $open, titleVisibility: .visible) {
            Button("Beenden") { Task { await end() } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dein Plan läuft sofort weiter. Was du schon trainiert hast, bleibt.")
        }
    }
}

// MARK: - Plan-Seite: leise Zeile ohne Ausnahme, Karte mit „Ändern“ und „Beenden“, wenn eine läuft oder geplant ist

struct PhaseCard: View {
    var changed: () async -> Void = {}
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var state: PhaseState?
    @State private var open = false
    @State private var ending = false

    var body: some View {
        Group {
            if let s = state { running(s) } else { entry }
        }
        .task(id: engine.dataRev) { state = await PhaseState.load(engine) }
        .sheet(isPresented: $open) {
            PhaseSheet { await reload() }.environmentObject(engine)
        }
        .modifier(PhaseEndDialog(open: $ending) { _ = await engine.json("GW_PHASE.end()"); await reload() })
    }

    private func reload() async {
        state = await PhaseState.load(engine)
        await changed()
    }

    private var entry: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                GlowIcon(symbol: "calendar", size: 34).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Alltag anders?").font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text("Urlaub, krank oder unterwegs").font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(14)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func running(_ s: PhaseState) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                GlowIcon(symbol: PhaseKind.of(s.kind).symbol, size: 34).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.active ? s.until : "\(s.label) geplant").font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(s.active ? s.program : "\(PhaseSheet.short(s.from)) bis \(PhaseSheet.short(s.to))\n\(s.program)")
                        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            let lay = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            lay {
                button("Ändern") { open = true }
                button("Beenden") { ending = true }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func button(_ t: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.onSoft)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Glow.soft, in: Capsule())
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
