import SwiftUI

// MARK: - Vier Tests mit der Kamera, alle vier Wochen (Jonas 2026-12-27, Entwürfe B1 und B2)
// Hier entsteht kein Video. Die Werte stehen wie vorher in S.profile.fc, damit der Verlauf bleibt.

struct FormCheckEntry: Identifiable, Equatable {
    let d: String
    var push: Int?        // saubere Liegestütze am Stück
    var squat: Int?       // Kniebeuge: 2 tief, 1 fast tief, 0 noch nicht tief
    var balance: Int?     // Einbeinstand in Sekunden, das schwächere Bein
    var plank: Int?       // Unterarmstütz in Sekunden
    var left: Int?        // Einbeinstand auf dem linken Bein
    var right: Int?
    var camera = false    // false: früher selbst eingetippt
    var id: String { d }

    init(d: String) { self.d = d }
    init?(_ o: [String: Any]) {
        guard let d = o["d"] as? String else { return nil }
        func n(_ k: String) -> Int? { (o[k] as? NSNumber)?.intValue }
        self.d = d
        push = n("p"); squat = n("s"); balance = n("b"); plank = n("k"); left = n("l"); right = n("r"); camera = n("c") == 1
        // Früher hieß 1 „tief, aber Fersen heben sich“
        if !camera, squat == 1 { squat = 2 }
    }
    var js: String {
        func v(_ x: Int?) -> String { x.map(String.init) ?? "null" }
        return "{d:\(jsString(d)),p:\(v(push)),s:\(v(squat)),b:\(v(balance)),k:\(v(plank)),l:\(v(left)),r:\(v(right)),c:1}"
    }
    func number(_ t: FormCheckTest) -> Int? { t == .push ? push : t == .squat ? squat : t == .balance ? balance : plank }

    static let depth = ["Noch nicht tief", "Fast tief", "Tief"]
    // Für Zeilen und Kacheln, nil: noch nie gemacht
    static func value(_ t: FormCheckTest, _ e: FormCheckEntry) -> String? {
        guard let n = e.number(t) else { return nil }
        switch t {
        case .push: return n == 1 ? "1\u{00A0}Stück" : "\(n)\u{00A0}Stück"
        case .squat: return depth[max(0, min(2, n))]
        case .balance, .plank: return "\(n)\u{00A0}Sekunden"
        }
    }
}

enum FormCheckTest: Int, CaseIterable, Identifiable {
    case push, squat, balance, plank
    var id: Int { rawValue }
    var name: String { ["Liegestütze", "Kniebeuge", "Einbeinstand", "Unterarmstütz"][rawValue] }
    var time: String { ["2 Minuten", "1 Minute", "3 Minuten", "3 Minuten"][rawValue] }
    var picture: String { ["pushup", "airsquat", "balance", "plank"][rawValue] }
    var how: String {
        switch self {
        case .push: return "So viele saubere wie möglich am Stück. Halbe zählen nicht."
        case .squat: return "Dreimal langsam, so tief es gut geht."
        case .balance: return "Auf einem Bein stehen, Hände an der Hüfte. Erst das eine, dann das andere, höchstens 60 Sekunden."
        case .plank: return "Unterarme unter den Schultern, Körper gerade. Die Zeit stoppt, wenn die Hüfte absinkt."
        }
    }
    var job: FormJob {
        switch self {
        case .push: return FormJob(title: name, view: .lying, kind: .push, quiet: 6, strict: true)
        case .squat: return FormJob(title: name, view: .side, kind: .squat, goal: 3, ends: true)
        case .balance: return FormJob(title: name, view: .front, hold: .balance)
        case .plank: return FormJob(title: name, view: .lying, hold: .plank)
        }
    }
    // Übung, die genau das trainiert
    var help: (ex: String, name: String) {
        switch self {
        case .push: return ("pushup", "Liegestütze")
        case .squat: return ("gobletsq", "Goblet Squat")
        case .balance: return ("slrdl", "Einbeiniges Kreuzheben")
        case .plank: return ("plank", "Unterarmstütz")
        }
    }
}

@MainActor
final class FormCheckData: ObservableObject {
    @Published private(set) var entries: [FormCheckEntry] = []
    @Published private(set) var loaded = false

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("(S.profile.fc||[])") as? [[String: Any]] else { return }
        entries = o.compactMap(FormCheckEntry.init).sorted { $0.d < $1.d }
        loaded = true
    }

    var last: FormCheckEntry? { entries.last }
    // Der letzte Check ist vier Wochen her oder es gab noch keinen
    var due: Bool { last.map { $0.d <= CoachMath.addDays(GlowrepShared.day(Date()), -28) } ?? true }
    var when: String {
        guard let l = last else { return "Alle vier Wochen, zusammen etwa 10 Minuten. So siehst du, wie du fitter wirst." }
        return due ? "Es sind vier Wochen um, Zeit für den nächsten Check." : "Alle vier Wochen, zusammen etwa 10 Minuten. Nächster ab \(TrendFmt.date(CoachMath.addDays(l.d, 28), "d. MMMM"))."
    }

    func save(_ e: FormCheckEntry, _ engine: GlowrepEngine) {
        entries.removeAll { $0.d == e.d }
        entries.append(e)
        entries.sort { $0.d < $1.d }
        engine.saveProfile("S.profile.fc=(S.profile.fc||[]).filter(function(x){return x.d!==\(jsString(e.d));}).concat([\(e.js)])")
    }
}

struct FormTestPlan: Identifiable {
    let id = UUID()
    let list: [FormCheckTest]
}

// Ein Test nach dem anderen, ohne das iPhone anzufassen
struct FormTestFlow: View {
    let plan: FormTestPlan
    @ObservedObject var data: FormCheckData
    let close: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage("glowrep.form.intro.tests") private var known = false
    @StateObject private var run: FormRun
    @State private var step = 0
    @State private var rest: Int?
    @State private var over = false
    @State private var entry: FormCheckEntry
    @State private var before: FormCheckEntry?
    @State private var pause: Task<Void, Never>?
    @State private var changed = false

    init(plan: FormTestPlan, data: FormCheckData, close: @escaping () -> Void) {
        self.plan = plan
        self.data = data
        self.close = close
        let today: String = GlowrepShared.day(Date())
        // Einzelne Tests am selben Tag ergänzen den Eintrag von heute
        let same: FormCheckEntry? = data.entries.last { $0.d == today }
        _entry = State(initialValue: same ?? FormCheckEntry(d: today))
        _before = State(initialValue: data.entries.last { $0.d < today })
        _run = StateObject(wrappedValue: FormRun((plan.list.first ?? .push).job))
    }
    private var test: FormCheckTest { plan.list[min(step, plan.list.count - 1)] }

    var body: some View {
        NavigationStack {
            if !known {
                FormIntro(ex: test.picture, video: false) { withAnimation(GlowMotion.swap) { known = true } }.toolbar { SheetClose { close() } }
            } else if over {
                FormTestResult(entry: entry, before: before, data: data, list: plan.list, close: close)
            } else if let r = rest {
                breather(r).toolbar { SheetClose { stop() } }
            } else {
                FormLive(run: run, last: lastText, skip: plan.list.count > 1 ? { next(nil) } : nil)
                    .toolbar { SheetClose { stop() } }
                    .task {
                        run.done = { next($0) }
                        await run.begin()
                        if run.phase == .setup { run.voice.say("\(test.name). \(test.how)") }
                    }
            }
        }
        .onDisappear { pause?.cancel(); run.end() }
    }

    private var lastText: String {
        guard let b = before, let n = b.number(test), test != .squat else { return "" }
        return "letztes Mal \(n)"
    }

    private func breather(_ r: Int) -> some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: "Kurz durchatmen.", meaning: "Gleich kommt: \(test.name). \(test.how)", size: 24)
            FormPoster(ex: test.picture).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            ValueText(value: "\(r)", unit: "Sekunden", size: 44).frame(maxWidth: .infinity)
            Button("Gleich weiter") { resume() }.buttonStyle(NowPrimaryStyle())
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .background(Glow.bg.ignoresSafeArea())
        .navigationTitle("Test \(step + 1) von \(plan.list.count)").inlineBar()
    }

    private func next(_ o: FormOutcome?) {
        if let o { note(o) }
        guard step + 1 < plan.list.count else { finish(); return }
        step += 1
        rest = 20
        run.voice.say("Geschafft. Kurz durchatmen. Als Nächstes: \(test.name). \(test.how)", now: true)
        pause = Task {
            while let r = rest, r > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                rest = r - 1
            }
            resume()
        }
    }
    private func resume() {
        pause?.cancel()
        run.load(test.job)
        withAnimation(GlowMotion.swap) { rest = nil }
    }
    private func finish() {
        run.end()
        if changed { data.save(entry, engine) }
        if changed { withAnimation(GlowMotion.card) { over = true } } else { close() }
    }
    // Abgebrochen: Was schon geschafft ist, bleibt
    private func stop() {
        pause?.cancel()
        run.end()
        if changed { data.save(entry, engine) }
        close()
    }

    private func note(_ o: FormOutcome) {
        switch test {
        case .push:
            let n: Int = o.reps.filter { !$0.faults.contains(.depth) }.count
            guard !o.reps.isEmpty else { return }
            entry.push = n
        case .squat:
            guard let s = o.reps.map(\.share).max() else { return }
            entry.squat = s >= 0.975 ? 2 : s >= 0.8 ? 1 : 0
        case .balance:
            guard !o.seconds.isEmpty else { return }
            for (s, up) in zip(o.seconds, o.leftUp) { if up { entry.right = Int(s) } else { entry.left = Int(s) } }     // linker Fuß oben: man steht rechts
            entry.balance = o.seconds.map { Int($0) }.min()
        case .plank:
            guard let s = o.seconds.first else { return }
            entry.plank = Int(s)
        }
        changed = true
    }
}

// MARK: Ergebnis der Tests

struct FormTestResult: View {
    let entry: FormCheckEntry
    let before: FormCheckEntry?
    @ObservedObject var data: FormCheckData
    let list: [FormCheckTest]
    let close: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @State private var trainings: [TrainCard] = []
    @State private var planned = ""

    private var done: [FormCheckTest] { FormCheckTest.allCases.filter { entry.number($0) != nil } }
    private var compared: [FormCheckTest] { done.filter { before?.number($0) != nil } }
    private var better: [FormCheckTest] { compared.filter { (entry.number($0) ?? 0) > (before?.number($0) ?? 0) } }
    // Was am ehesten Übung braucht: schlechter geworden, sonst weit unter dem, was gut ist
    private var weak: FormCheckTest? {
        func level(_ t: FormCheckTest) -> Double { Double(entry.number(t) ?? 0) / [15.0, 2, 45, 75][t.rawValue] }
        return done.filter { level($0) < 1 }.min { level($0) < level($1) }
    }
    private var curve: (FormCheckTest, [FormCheckEntry])? {
        for t in list + done {
            let l: [FormCheckEntry] = data.entries.filter { $0.number(t) != nil }
            if t != .squat, l.count >= 2 { return (t, l) }
        }
        return nil
    }
    private var say: (String, String) {
        let side: String = {
            guard let l = entry.left, let r = entry.right, abs(l - r) >= 8 else { return "" }
            return "Beim Gleichgewicht ist \(l < r ? "links" : "rechts") noch Luft."
        }()
        guard !compared.isEmpty else { return (done.count == 1 ? "Geschafft." : "\(CountWord.of(done.count, start: true)) Tests geschafft.", side.isEmpty ? "In vier Wochen siehst du, was sich getan hat." : side) }
        let n = better.count, all = compared.count
        let head: String = n == 0 ? "Diesmal nichts besser." : all == 1 ? "Besser als letztes Mal." : n == all ? "Alles besser als letztes Mal." : "\(n == 1 ? "Eins" : CountWord.of(n, start: true)) von \(CountWord.of(all)) \(n == 1 ? "ist" : "sind") besser."
        return (head, side.isEmpty ? (n == 0 ? "Schlaf und müde Muskeln machen viel aus." : "Weiter so.") : side)
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: say.0, meaning: say.1)
            TileGrid {
                ForEach(done) { t in
                    PictureTile(title: FormCheckEntry.value(t, entry) ?? "", sub: sub(t), height: 96) { FormPoster(ex: t.picture).padding(.vertical, 4) }
                }
            }
            if let c = curve {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.0.name).font(.headline)
                    Text("Seit dem ersten Check").font(.subheadline).foregroundStyle(Glow.sub)
                    MiniLine(values: c.1.map { Double($0.number(c.0) ?? 0) }).frame(height: 84).padding(.top, 12)
                    AxisLabels(TrendFmt.short(c.1[0].d), TrendFmt.short(c.1[c.1.count - 1].d))
                }
                .modifier(TileBack())
                .accessibilityElement(children: .combine)
            }
            if let w = weak {
                if !planned.isEmpty {
                    Label(planned, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                } else if !trainings.isEmpty {
                    Menu {
                        ForEach(trainings) { t in Button(t.title) { Task { await add(w.help, t) } } }
                    } label: {
                        LineRow(title: "\(w.help.name) einplanen", sub: "Hilft dir beim \(w == .push ? "nächsten Liegestütz-Test" : w == .squat ? "Tiefgehen" : w.name)", symbol: "plus")
                            .padding(.horizontal, 16)
                            .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Wähle das Training")
                }
            }
            Button("Fertig", action: close).buttonStyle(NowPrimaryStyle()).padding(.top, 6)
        }
        .navigationTitle("Form-Check").inlineBar()
        .toolbar { SheetClose(action: close) }
        .task {
            var seen: Set<String> = []
            trainings = TrainCard.parse(await engine.json("GW_TRAIN.list()")).filter { seen.insert($0.key).inserted }
        }
    }

    private func sub(_ t: FormCheckTest) -> String {
        var s: String = t.name
        if t == .balance, let l = entry.left, let r = entry.right { s += "\nLinks \(l), rechts \(r)" }
        if let b = before, let v = FormCheckEntry.value(t, b) { s += "\nLetztes Mal \(t == .squat ? v.prefix(1).lowercased() + v.dropFirst() : v)" }
        return s
    }

    private func add(_ h: (ex: String, name: String), _ t: TrainCard) async {
        let js: String = "(function(){var k=\(jsString(t.key)),e=\(jsString(h.ex));if(((DAYS[k]||{}).items||[]).some(function(i){return i.ex===e;}))return 'da';return GW_EDIT.add(k,e)?'ok':'';})()"
        let r: String = await engine.json(js) as? String ?? ""
        withAnimation(GlowMotion.swap) {
            planned = r == "ok" ? "\(h.name) steht jetzt in \(t.title)." : r == "da" ? "\(h.name) steht schon in \(t.title)." : "Das hat gerade nicht geklappt."
        }
    }
}
