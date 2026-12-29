import AVFoundation
import SwiftUI

// MARK: - Form-Check (Jonas 2026-12-27: „Beides, Satz prüfen zuerst“, Entwürfe A1 bis A6)
// Übersicht, Satz filmen, Ergebnis mit Video und Vergleich. Kamera und Stimme: GlowrepFormCamera.swift, Rechnen: GlowrepFormMath.swift,
// die vier Tests: GlowrepFormTests.swift. Geprüfte Sätze und Videos liegen nur auf dem iPhone, nie in S.profile oder S.sessions.

struct FormTarget: Identifiable, Hashable {
    let ex: String, name: String
    var kg: Double?
    var goal: Int?
    var id: String { ex }
    static func can(_ ex: String) -> Bool { FormKind.of(ex) != nil }
}

@MainActor
final class FormStore: ObservableObject {
    static let shared = FormStore()
    nonisolated static let temp = "celado-form-"
    @Published private(set) var sets: [FormSet] = []        // neueste zuerst

    private static var folder: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let u = base.appendingPathComponent("FormCheck", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static func file(_ id: String, _ kind: String) -> URL? { folder?.appendingPathComponent(id.replacingOccurrences(of: ":", with: "-") + kind) }
    private static var list: URL? { folder?.appendingPathComponent("saetze.json") }

    init() {
        load()
        // Nicht behaltene Videos von einem Absturz oder Abbruch
        let t = FileManager.default.temporaryDirectory
        for n in (try? FileManager.default.contentsOfDirectory(atPath: t.path)) ?? [] where n.hasPrefix(Self.temp) { try? FileManager.default.removeItem(at: t.appendingPathComponent(n)) }
    }
    private func load() {
        guard let u = Self.list, let d = try? Data(contentsOf: u), let l = try? JSONDecoder().decode([FormSet].self, from: d) else { return }
        sets = l
    }
    private func write() {
        guard let u = Self.list, let d = try? JSONEncoder().encode(sets) else { return }
        try? d.write(to: u, options: [.atomic, .completeFileProtection])
    }

    func save(_ s: FormSet) {
        if let i = sets.firstIndex(where: { $0.id == s.id }) { sets[i] = s } else { sets.insert(s, at: 0) }
        write()
    }
    func remove(_ s: FormSet) {
        drop(s)
        sets.removeAll { $0.id == s.id }
        write()
    }
    func history(_ ex: String) -> [FormSet] { sets.filter { $0.ex == ex && !$0.reps.isEmpty } }

    // „Video behalten“: aus dem Zwischenordner in den geschützten Ordner
    func keep(_ s: FormSet, _ c: FormClip) -> FormClip? {
        guard let to = Self.file(s.id, ".mp4"), let info = Self.file(s.id, ".json"), let d = try? JSONEncoder().encode(c.track) else { return nil }
        do {
            try? FileManager.default.removeItem(at: to)
            try d.write(to: info, options: [.atomic, .completeFileProtection])
            try FileManager.default.copyItem(at: c.url, to: to)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: to.path)
            // Videos gehen auch nicht in die iPhone-Sicherung
            var u = to, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try u.setResourceValues(v)
        } catch {
            try? FileManager.default.removeItem(at: to)
            return nil
        }
        var n = s
        n.kept = true
        save(n)
        return FormClip(url: to, track: c.track)
    }
    func clip(_ s: FormSet) -> FormClip? {
        guard s.kept, let u = Self.file(s.id, ".mp4"), FileManager.default.fileExists(atPath: u.path), let i = Self.file(s.id, ".json"),
              let d = try? Data(contentsOf: i), let t = try? JSONDecoder().decode(FormTrack.self, from: d) else { return nil }
        return FormClip(url: u, track: t)
    }
    func drop(_ s: FormSet) {
        for k in [".mp4", ".json"] { if let u = Self.file(s.id, k) { try? FileManager.default.removeItem(at: u) } }
        guard let i = sets.firstIndex(where: { $0.id == s.id }), sets[i].kept else { return }
        sets[i].kept = false
        write()
    }
    static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.string(from: Date())
    }
}

extension View {
    // Von überall einen Satz prüfen: Übersicht, laufendes Training, Übungsseite
    func formCheck(_ t: Binding<FormTarget?>) -> some View { modifier(FormHost(target: t)) }
}

struct FormHost: ViewModifier {
    @Binding var target: FormTarget?
    @EnvironmentObject var engine: GlowrepEngine
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $target) { t in FormFlow(target: t) { target = nil }.environmentObject(engine) }
    }
}

// MARK: - Zeile auf der Plan-Seite

struct FormCard: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = FormStore.shared
    @StateObject private var data = FormCheckData()
    @State private var open = false
    private var sub: String {
        if data.loaded, data.last != nil, data.due { return "Die vier Tests sind wieder dran" }
        if let s = store.sets.first(where: { !$0.reps.isEmpty }) { return "\(s.name), \(s.ok) von \(s.reps.count) sauber" }
        return "Film einen Satz und sieh, wie sauber er war"
    }
    var body: some View {
        LineCard { OpenRow(title: "Form-Check", sub: sub, symbol: "figure.strengthtraining.traditional") { open = true } }
            .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
            .sheet(isPresented: $open) { NavigationStack { FormPage { open = false } }.environmentObject(engine) }
    }
}

// MARK: - Übersicht

struct FormPage: View {
    let close: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = FormStore.shared
    @StateObject private var data = FormCheckData()
    @State private var target: FormTarget?
    @State private var tests: FormTestPlan?

    private var checked: [FormSet] { Array(store.sets.filter { !$0.reps.isEmpty }.prefix(5)) }

    var body: some View {
        SettingsPage {
            PageSay(fact: "Wie sauber trainierst du?", meaning: "Prüf einen echten Satz oder mach die vier Tests.")
            NavigationLink { FormChoose { target = $0 } } label: {
                VStack(alignment: .leading, spacing: 0) {
                    FormPoster(ex: "gobletsq").frame(maxWidth: .infinity).frame(height: 210)
                        .background(HomeTile.tray)
                        .overlay(alignment: .topLeading) {
                            Text("Deine Übung, dein Gewicht").font(.subheadline.weight(.semibold)).foregroundStyle(.primary).fixedSize()
                                .padding(.horizontal, 12).padding(.vertical, 7).background(HomeTile.card, in: Capsule()).padding(10)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Satz prüfen").font(.headline).foregroundStyle(.primary)
                        FormFacts(time: "Ein Satz")
                    }
                    .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
                }
                .modifier(TileBack(inset: 6))
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(TilePress())

            if !checked.isEmpty {
                HomeSectionTitle(text: "Zuletzt geprüft")
                RowCard(checked) { s in
                    NavigationLink { FormResultPage(set: s) } label: {
                        HStack(spacing: 12) {
                            ExercisePicture(ex: s.ex)
                            LineRow(title: s.name, sub: TrendFmt.date(s.day, "d. MMMM"), chevron: true) {
                                Text("\(s.ok) von\u{00A0}\(s.reps.count)").monospacedDigit().foregroundStyle(Glow.sub).fixedSize()
                                    .accessibilityLabel("\(s.ok) von \(s.reps.count) sauber")
                            }
                        }
                    }
                    .buttonStyle(TilePress())
                }
            }

            HomeSectionTitle(text: "Vier Tests")
            Text(data.when).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
            TileGrid {
                ForEach(FormCheckTest.allCases) { t in
                    Button { tests = FormTestPlan(list: [t]) } label: {
                        PictureTile(title: t.name, sub: data.last.flatMap { FormCheckEntry.value(t, $0) } ?? t.time, height: 104) { FormPoster(ex: t.picture).padding(.vertical, 4) }
                    }
                    .buttonStyle(TilePress())
                    .accessibilityHint("Startet nur diesen Test")
                }
            }
            Button("Alle vier starten") { tests = FormTestPlan(list: FormCheckTest.allCases) }.buttonStyle(NowPrimaryStyle()).padding(.top, 6)
            LineCard { PageRow(title: "Stimme", sub: "Ansagen und Mitzählen", symbol: "speaker.wave.2") { FormVoicePage() } }
            SmallPrint("Kamerabild und Video werden nur auf deinem iPhone ausgewertet. Mach nur mit, was nicht weh tut. Der Form-Check ersetzt keine Untersuchung.")
        }
        .navigationTitle("Form-Check").inlineBar()
        .toolbar { SheetClose(action: close) }
        .task(id: "\(engine.ready)|\(engine.dataRev)") { if engine.ready { await data.load(engine) } }
        .formCheck($target)
        .fullScreenCover(item: $tests) { p in FormTestFlow(plan: p, data: data) { tests = nil }.environmentObject(engine) }
    }
}

// Dauer und „Mit Kamera“
struct FormFacts: View {
    let time: String
    var body: some View {
        HStack(spacing: 14) {
            Label(time, systemImage: "clock").fixedSize()
            Label("Mit Kamera", systemImage: "camera").fixedSize()
        }
        .labelStyle(FormFactStyle()).font(.subheadline).foregroundStyle(Glow.sub)
    }
}
private struct FormFactStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon; configuration.title } }
}

// Großes Bild der Übung
struct FormPoster: View {
    let ex: String
    @EnvironmentObject private var engine: GlowrepEngine
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?
    // Der Schatten der Figur läuft am Bildrand aus, statt hart zu enden
    private static let soft = LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing)
    // Liegende Figuren reichen bis an den Rand, dort würde das Auslaufen den Kopf treffen
    private static let wide: Set<String> = ["pushup", "plank", "diamondpush", "declinepush", "inclinepush", "kneepush"]
    private static let full = LinearGradient(colors: [.black, .black], startPoint: .leading, endPoint: .trailing)
    var body: some View {
        ZStack { if let i = image { Image(uiImage: i).resizable().scaledToFit().mask(Self.wide.contains(ex) ? Self.full : Self.soft) } else { Color.clear } }
            .accessibilityHidden(true)
            .task(id: "\(ex)|\(scheme == .dark)|\(engine.ready)") {
                guard engine.ready else { return }
                for _ in 0..<6 {
                    if let u = await engine.json("GW.poster(\(jsString(ex)))") as? String, let i = GlowrepEngine.image(fromDataURL: u) { image = i; return }
                    try? await Task.sleep(nanoseconds: 700_000_000)   // das 3D-Modul lädt noch
                    if Task.isCancelled { return }
                }
            }
    }
}

// MARK: Übung wählen

struct FormChoose: View {
    let pick: (FormTarget) -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @State private var mine: [FormTarget] = []
    @State private var more: [FormTarget] = []
    @State private var loaded = false

    var body: some View {
        SettingsPage {
            PageSay(fact: "Welche Übung?", meaning: "Bei diesen sieht die Kamera genug, um sie zu bewerten.")
            if !mine.isEmpty { HomeSectionTitle(text: "Aus deinem Plan"); rows(mine) }
            if !more.isEmpty { HomeSectionTitle(text: mine.isEmpty ? "Übungen" : "Weitere"); rows(more) }
        }
        .navigationTitle("Satz prüfen").inlineBar()
        .task(id: engine.ready) {
            guard engine.ready, !loaded else { return }
            await load()
            loaded = true
        }
    }
    private func rows(_ l: [FormTarget]) -> some View {
        RowCard(l) { t in
            Button { pick(t) } label: {
                HStack(spacing: 12) {
                    ExercisePicture(ex: t.ex)
                    LineRow(title: t.name, sub: Self.sub(t), chevron: true)
                }
            }
            .buttonStyle(TilePress())
        }
    }
    private static func sub(_ t: FormTarget) -> String { t.kg.map { $0 > 0 ? "Zuletzt \(FormWord.kg($0))" : "" } ?? "" }

    private func load() async {
        let keys: String = FormKind.catalog.map { jsString($0.ex) }.joined(separator: ",")
        let js: String = """
        (function(){var p={};Object.keys(DAYS).forEach(function(k){((DAYS[k]||{}).items||[]).forEach(function(i){p[i.ex]=1;});});
        return [\(keys)].filter(function(e){return EX[e]&&TRACK[e];}).map(function(e){var h=[];try{h=exHistory(e);}catch(x){}var b=h.length?h[h.length-1].best:null;
        return {ex:e,n:EX[e].n,p:!!p[e],kg:b&&b.kg!=null?Number(b.kg):null};});})()
        """
        let l: [[String: Any]] = await engine.json(js) as? [[String: Any]] ?? []
        var a: [FormTarget] = [], b: [FormTarget] = []
        for o in l {
            guard let ex = o["ex"] as? String, let n = o["n"] as? String else { continue }
            let t = FormTarget(ex: ex, name: n, kg: (o["kg"] as? NSNumber)?.doubleValue)
            if (o["p"] as? NSNumber)?.boolValue == true { a.append(t) } else { b.append(t) }
        }
        withAnimation(GlowMotion.swap) { mine = a; more = b }
    }
}

// MARK: Stimme

struct FormVoicePage: View {
    @AppStorage(FormVoice.key) private var on = true
    @State private var voice = FormVoice()
    @State private var natural = FormVoice.natural
    var body: some View {
        SettingsPage {
            PageSay(fact: "Die Stimme zählt mit.", meaning: "So musst du beim Training nicht auf das iPhone schauen.")
            LineCard { SwitchRow(title: "Ansagen", sub: "Aufstellen, Mitzählen und kurze Hinweise", symbol: "speaker.wave.2", on: $on) }
            if on {
                Button("Probe hören") {
                    voice = FormVoice()
                    voice.open()
                    voice.say("Gut so, bleib kurz stehen. Los geht's. Eins. Zwei. Drei. Etwas tiefer.", now: true)
                }
                .buttonStyle(SoftButtonStyle())
                if !natural {
                    NoteTile(title: "Natürlichere Stimme laden", text: "Apple bietet deutsche Stimmen mit dem Zusatz „Premium“ oder „Erweitert“ an. Öffne die Einstellungen des iPhones, dann Bedienungshilfen, und such dort bei den vorgelesenen Inhalten nach Stimmen und Deutsch. celado nimmt danach von selbst die beste.")
                }
            }
        }
        .navigationTitle("Stimme").inlineBar()
        .onAppear { natural = FormVoice.natural }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in natural = FormVoice.natural }
        .onDisappear { voice.close() }
    }
}

// MARK: - Ablauf für einen Satz

struct FormFlow: View {
    let target: FormTarget
    let close: () -> Void
    @AppStorage("glowrep.form.intro") private var known = false
    @StateObject private var run: FormRun
    @State private var result: FormSet?
    @State private var clip: FormClip?

    init(target: FormTarget, close: @escaping () -> Void) {
        self.target = target
        self.close = close
        let k: FormKind = FormKind.of(target.ex) ?? .squat
        _run = StateObject(wrappedValue: FormRun(FormJob(title: target.name, view: FormKind.view(target.ex), kind: k, goal: target.goal, video: true)))
    }

    var body: some View {
        NavigationStack {
            if !known {
                FormIntro(ex: target.ex, video: true) { withAnimation(GlowMotion.swap) { known = true } }
                    .toolbar { SheetClose { close() } }
            } else if let s = result {
                FormResultPage(set: s, clip: clip, again: { again() }, close: { leave() })
            } else {
                FormLive(run: run)
                    .toolbar { SheetClose { run.end(); close() } }
                    .task {
                        run.done = finished
                        await run.begin()
                    }
            }
        }
        .onDisappear { run.end(); trash() }
    }

    private func finished(_ o: FormOutcome) {
        run.end()
        guard let k = run.job.kind else { return }
        let s = FormSet(id: FormStore.stamp(), ex: target.ex, name: target.name, kind: k, kg: target.kg, reps: o.reps, left: o.left)
        if !o.reps.isEmpty { FormStore.shared.save(s) }
        clip = o.clip
        withAnimation(GlowMotion.swap) { result = s }
    }
    private func again() {
        trash()
        run.load(run.job)
        withAnimation(GlowMotion.swap) { result = nil }
    }
    private func leave() { trash(); close() }
    // Nicht behalten heißt gelöscht. Das behaltene Video ist eine eigene Datei
    private func trash() {
        if let c = clip { try? FileManager.default.removeItem(at: c.url) }
        clip = nil
    }
}

// MARK: Gut zu wissen, vor der ersten Aufnahme

struct FormIntro: View {
    let ex: String
    let video: Bool
    let go: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    FormPoster(ex: ex).padding(20).frame(maxWidth: .infinity).frame(height: 200)
                        .overlay { FormCorners().stroke(Glow.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round)).padding(26) }
                        .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
                        .accessibilityHidden(true)
                    PageSay(fact: video ? "Dein Video bleibt bei dir." : "Die Kamera zählt mit.", meaning: "So läuft es ab.")
                    row("iphone", "iPhone hinstellen", "Hochkant auf den Boden oder eine Bank, zwei bis drei Meter weit weg. Die Frontkamera zeigt zu dir.")
                    row("lock", "Bleibt auf dem iPhone", video ? "celado liest die Lage deiner Gelenke aus dem Bild. Das Video hat keinen Ton und wird gelöscht, wenn du es nicht behältst."
                                                         : "celado liest nur die Lage deiner Gelenke aus dem Bild. Bei den Tests wird kein Video aufgenommen.")
                    row("heart", "Kein Ersatz für eine Untersuchung", "Mach nur mit, was nicht weh tut.")
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            Button("Weiter", action: go).buttonStyle(NowPrimaryStyle()).padding(.horizontal, 16).padding(.bottom, 12).background { ButtonGround() }
        }
        .background(Glow.bg.ignoresSafeArea())
        .navigationTitle("Gut zu wissen").inlineBar()
    }
    private func row(_ s: String, _ t: String, _ x: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: s).font(.system(size: 22, weight: .semibold)).foregroundStyle(Glow.ink).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.body.weight(.semibold))
                Text(x).font(.subheadline).foregroundStyle(Glow.sub)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6).padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

struct FormCorners: Shape {
    func path(in r: CGRect) -> Path {
        let l: CGFloat = 30, k: CGFloat = 9
        var p = Path()
        for (x, y, sx, sy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
            p.move(to: CGPoint(x: x, y: y + l * sy))
            p.addLine(to: CGPoint(x: x, y: y + k * sy))
            p.addQuadCurve(to: CGPoint(x: x + k * sx, y: y), control: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x + l * sx, y: y))
        }
        return p
    }
}

// MARK: - Vor der Kamera

struct FormLive: View {
    @ObservedObject var run: FormRun
    var last: String = ""                       // Test: „letztes Mal 11“
    var skip: (() -> Void)?
    @AppStorage(FormVoice.key) private var voice = true

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            PageSay(fact: say.0, meaning: say.1, size: 22).animation(GlowMotion.swap, value: say.0)
            switch run.phase {
            case .setup:
                stage
                if run.wait == nil { ticks }
                if run.wait == nil { Button("In acht Sekunden starten") { run.startSoon() }.buttonStyle(SoftButtonStyle()) }
                if let skip { Button("Test überspringen", action: skip).buttonStyle(PlainLinkStyle()) }
            case .running:
                stage
                Button(run.job.video ? "Satz beenden" : "Fertig") { run.finish() }.buttonStyle(SoftButtonStyle())
            case .work:
                Spacer(minLength: 0)
                if run.job.video { MeterBar(share: run.progress).padding(.horizontal, 6) }
                Spacer(minLength: 0)
            case .denied:
                Button("iPhone-Einstellungen öffnen") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(NowPrimaryStyle())
                Spacer(minLength: 0)
            case .ask, .missing: Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
        .background(Glow.bg.ignoresSafeArea())
        .navigationTitle(run.job.title).inlineBar()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { voice.toggle() } label: { IconSwap(voice) { on in Image(systemName: on ? "speaker.wave.2" : "speaker.slash") } }
                    .accessibilityLabel(voice ? "Ansagen ausschalten" : "Ansagen einschalten")
            }
        }
    }

    private var say: (String, String) {
        switch run.phase {
        case .ask: return ("Einen Moment.", "Die Kamera startet.")
        case .denied: return ("Die Kamera ist aus.", "Erlaube sie in den iPhone-Einstellungen, dann kann celado deine Bewegung ansehen.")
        case .missing: return ("Keine Kamera gefunden.", "Der Form-Check braucht die Frontkamera.")
        case .setup:
            if let w = run.wait { return ("Los in \(w).", run.job.view == .slant ? "Stell dich schräg und ganz ins Bild." : run.job.view == .front ? "Stell dich von vorn und ganz ins Bild." : "Stell dich seitlich und ganz ins Bild.") }
            return (FormRun.words(run.step, run.job), run.step == .turn || run.step == .front ? run.job.why : run.step == .person ? "Zwei bis drei Meter vor das iPhone." : "")
        case .running:
            if let h = run.hint { return (h, "") }
            if run.job.hold != nil { return run.seconds > 0 ? ("Halten.", run.job.why) : (run.job.hold == .balance ? "Heb ein Bein." : "Körper gerade.", "Die Zeit startet von selbst.") }
            if run.job.strict { return run.fault == .depth ? ("Tiefer.", "Halbe Wiederholungen zählen nicht.") : ("Sauber weiter.", "Ich zähle laut mit.") }
            if let f = run.fault, let k = run.job.kind { return (FormWord.cue(f, k), f == .depth && k == .squat ? "Die Hüfte soll bis zur Linie." : "") }
            return run.count == 0 ? ("Los.", run.job.video ? "Mach deinen Satz wie immer." : "Langsam und so tief, wie es gut geht.") : ("Sauber weiter.", "")
        case .work: return ("Einen Moment.", run.job.video ? "Ich sehe mir jede Wiederholung noch einmal an." : "")
        }
    }

    // Was fürs Starten noch fehlt
    private var ticks: some View {
        let n: Int = run.step.ticks
        let l: [String] = ["Ganz im Bild", run.job.placeName, "Ruhig"]
        return VStack(alignment: .leading, spacing: 11) {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 10) {
                    IconSwap(i < n) { on in Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Glow.ink : Glow.sub) }
                    Text(l[i]).font(.body.weight(i == n ? .semibold : .regular)).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(l[i]), \(i < n ? "passt" : "fehlt noch")")
            }
        }
        .animation(GlowMotion.press, value: n)
        .modifier(TileBack())
        .fixedSize(horizontal: false, vertical: true)
    }

    private var stage: some View {
        GeometryReader { g in
            // Bild in seinem Seitenverhältnis einpassen, damit die Punkte genau auf dem Körper liegen
            let k = CGFloat(max(0.3, run.ratio)), h: CGFloat = min(g.size.height, g.size.width / k), w: CGFloat = h * k
            ZStack(alignment: .topLeading) {
                if let s = run.session { FormPreview(session: s) }
                Canvas { ctx, size in
                    // Die Vorschau ist gespiegelt wie ein Spiegel, die Punkte sind es nicht
                    let kind: FormKind = run.job.kind ?? .push
                    FormDraw.body(ctx, run.pose, run.phase == .running && run.job.kind != nil ? run.left : nil, kind, run.phase == .running ? run.fault : nil, guide: run.phase == .running && run.job.kind != nil, width: size.width) {
                        CGPoint(x: size.width - $0.x * size.height, y: size.height * (1 - $0.y))
                    }
                }
                if run.phase == .setup { FormCorners().stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 4, lineCap: .round)).padding(16) }
                if run.phase == .running { number.padding(12) }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }

    // Groß genug, um sie aus drei Metern zu lesen
    private var number: some View {
        let hold: Bool = run.job.hold != nil
        let sub: String = !last.isEmpty ? last : hold ? "Sekunden" : run.job.goal.map { "von \($0)" } ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(hold ? run.seconds : run.count)").font(.system(size: 64, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                .animation(GlowMotion.press, value: run.count)
            if !sub.isEmpty { Text(sub).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub).fixedSize() }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.nest(12), style: .continuous))
    }
}

// MARK: - Zeichnen

// Gelenklinien der Seite, die zur Kamera zeigt, dazu die Ziellinie und ein Ring am auffälligen Gelenk
enum FormDraw {
    static func body(_ ctx: GraphicsContext, _ q: FormPose, _ left: Bool?, _ kind: FormKind, _ fault: FormFault?, guide: Bool, width: CGFloat, line: Color = .white, dark: Color = .black, at: (FormPoint) -> CGPoint) {
        var bones: [(FormJoint, FormJoint)] = []
        if left != false { bones += [(.lSho, .lHip), (.lHip, .lKnee), (.lKnee, .lAnk), (.lSho, .lElb), (.lElb, .lWri)] }
        if left != true { bones += [(.rSho, .rHip), (.rHip, .rKnee), (.rKnee, .rAnk), (.rSho, .rElb), (.rElb, .rWri)] }
        if left == nil { bones += [(.lSho, .rSho), (.lHip, .rHip)] }
        if guide, kind == .squat, let k = left == false ? q.p[.rKnee] ?? q.p[.lKnee] : q.p[.lKnee] ?? q.p[.rKnee] {
            var l = Path()
            let y: CGFloat = at(k).y
            l.move(to: CGPoint(x: 12, y: y)); l.addLine(to: CGPoint(x: width - 12, y: y))
            ctx.stroke(l, with: .color(dark.opacity(0.45)), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, dash: [2, 8]))
            ctx.stroke(l, with: .color(line), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 8]))
        }
        var p = Path()
        var dots: Set<FormJoint> = []
        for (a, b) in bones {
            guard let u = q.p[a], let v = q.p[b] else { continue }
            p.move(to: at(u)); p.addLine(to: at(v))
            dots.insert(a); dots.insert(b)
        }
        ctx.stroke(p, with: .color(dark.opacity(0.35)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
        ctx.stroke(p, with: .color(line), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        for j in dots {
            guard let u = q.p[j] else { continue }
            let c = at(u)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6.5, y: c.y - 6.5, width: 13, height: 13)), with: .color(dark.opacity(0.6)))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)), with: .color(line))
        }
        if let f = fault, f != .fast, let j = joint(f, kind, left ?? true), let u = q.p[j] {
            let c = at(u), r = CGRect(x: c.x - 18, y: c.y - 18, width: 36, height: 36)
            ctx.stroke(Path(ellipseIn: r), with: .color(dark), lineWidth: 6)
            ctx.stroke(Path(ellipseIn: r), with: .color(line), lineWidth: 3)
        }
    }
    private static func joint(_ f: FormFault, _ k: FormKind, _ l: Bool) -> FormJoint? {
        switch f {
        case .depth: return k == .squat ? (l ? .lHip : .rHip) : k == .hinge ? (l ? .lSho : .rSho) : (l ? .lElb : .rElb)
        case .trunk: return l ? .lSho : .rSho
        case .knee: return l ? .lKnee : .rKnee
        case .rise, .sag, .pike: return l ? .lHip : .rHip
        case .fast: return nil
        }
    }
}

// Figur aus den Gelenkpunkten, wenn es kein Video (mehr) gibt
struct FormFigure: View {
    let pose: FormPose
    let left: Bool
    let kind: FormKind
    var fault: FormFault?
    var body: some View {
        Canvas { ctx, size in
            let v: [FormPoint] = Array(pose.p.values)
            guard let x0 = v.map(\.x).min(), let x1 = v.map(\.x).max(), let y0 = v.map(\.y).min(), let y1 = v.map(\.y).max() else { return }
            let k: Double = min(Double(size.width) * 0.72 / max(x1 - x0, 0.05), Double(size.height) * 0.66 / max(y1 - y0, 0.05))
            let mx: Double = (x0 + x1) / 2, my: Double = (y0 + y1) / 2
            func at(_ q: FormPoint) -> CGPoint { CGPoint(x: Double(size.width) / 2 + (q.x - mx) * k, y: Double(size.height) * 0.56 - (q.y - my) * k) }
            if let s = FormSide(pose, left: left), s.trunk > 0.01 {
                let c = at(FormPoint(x: s.sho.x + (s.sho.x - s.hip.x) * 0.42, y: s.sho.y + (s.sho.y - s.hip.y) * 0.42)), r: Double = max(9, s.trunk * k * 0.19)
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Glow.ink))
            }
            FormDraw.body(ctx, pose, left, kind, fault, guide: true, width: size.width, line: Glow.ink, dark: .clear, at: at)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Ergebnis

@MainActor
final class FormPlayer: ObservableObject {
    @Published private(set) var t: Double = 0
    @Published private(set) var playing = false
    @Published var slow = false { didSet { if playing { player.rate = slow ? 0.35 : 1 } } }
    let player: AVPlayer
    private(set) var length: Double = 1
    private var watch: Any?
    private var ended: NSObjectProtocol?

    init(_ c: FormClip) {
        player = AVPlayer(url: c.url)
        player.isMuted = true
        player.actionAtItemEnd = .pause
        length = max(0.5, c.track.l.last?.t ?? 1)
        watch = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] x in
            MainActor.assumeIsolated { if let self, self.playing { self.t = CMTimeGetSeconds(x) } }
        }
        ended = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.playing = false }
        }
    }
    func seek(_ x: Double) {
        t = min(length, max(0, x))
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func show(_ x: Double) { pause(); seek(x) }
    func toggle() {
        if playing { pause(); return }
        if t > length - 0.2 { seek(0) }
        playing = true
        player.rate = slow ? 0.35 : 1
    }
    func pause() { player.pause(); playing = false }
    func close() {
        pause()
        if let w = watch { player.removeTimeObserver(w) }
        if let e = ended { NotificationCenter.default.removeObserver(e) }
        watch = nil; ended = nil
    }
}

private struct FormVideo: UIViewRepresentable {
    let player: AVPlayer
    final class Box: UIView { override class var layerClass: AnyClass { AVPlayerLayer.self } }
    func makeUIView(context: Context) -> Box {
        let v = Box()
        (v.layer as? AVPlayerLayer)?.player = player
        (v.layer as? AVPlayerLayer)?.videoGravity = .resize
        return v
    }
    func updateUIView(_ v: Box, context: Context) {}
}

struct FormResultPage: View {
    @State private var shot: FormSet
    @State var clip: FormClip?
    var again: (() -> Void)?
    var close: (() -> Void)?
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var store = FormStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var sel = 1
    @State private var player: FormPlayer?
    @State private var keep = ""
    @State private var taken = false
    @State private var ask = false

    init(set: FormSet, clip: FormClip? = nil, again: (() -> Void)? = nil, close: (() -> Void)? = nil) {
        _shot = State(initialValue: set)
        _clip = State(initialValue: clip)
        self.again = again
        self.close = close
        _sel = State(initialValue: set.worst?.n ?? 1)
    }
    private var rep: FormRep? { shot.reps.first { $0.n == sel } }

    var body: some View {
        SettingsPage {
            PageSay(fact: shot.say.0, meaning: shot.say.1)
            if shot.reps.isEmpty { empty } else { full }
        }
        .navigationTitle(shot.name).inlineBar()
        .toolbar { bar }
        .task {
            if clip == nil { clip = store.clip(shot) }
            if player == nil, let c = clip { player = FormPlayer(c) }
            if let r = rep { player?.seek(r.turn) }
        }
        .onDisappear { player?.pause() }
        .confirmationDialog("Ergebnis löschen?", isPresented: $ask, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { store.remove(shot); if let close { close() } else { dismiss() } }
            DialogCancel()
        } message: { Text(shot.kept ? "Das Video wird mit gelöscht." : "Der Satz zählt dann nicht mehr im Verlauf.") }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if let close { SheetClose(action: close) }
        if !shot.reps.isEmpty {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    ShareLink(item: "\(shot.name) im Form-Check: \(shot.say.0) \(shot.say.1)") { Label("Ergebnis teilen", systemImage: "square.and.arrow.up") }
                    if shot.kept { Button { dropVideo() } label: { Label("Video löschen", systemImage: "video.slash") } }
                    Button(role: .destructive) { ask = true } label: { Label("Ergebnis löschen", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").menuName("Mehr") }
            }
        }
    }

    @ViewBuilder private var empty: some View {
        NoteTile(title: "So klappt es", text: "Stell das iPhone zwei bis drei Meter weg, stell dich so hin, wie celado es ansagt, und bleib vom Kopf bis zu den Füßen im Bild. Gutes Licht und enge Kleidung helfen.")
        if let again { Button("Noch einmal", action: again).buttonStyle(NowPrimaryStyle()) }
    }

    @ViewBuilder private var full: some View {
        if let p = player, let c = clip { FormPlayerCard(player: p, clip: c, shot: shot, sel: $sel) } else { figure }
        bars
        RowCard(shot.items) { i in
            LineRow(title: i.name, sub: i.text) { Text("\(i.ok) von\u{00A0}\(i.of)").monospacedDigit().foregroundStyle(i.ok == i.of ? Glow.sub : Color.primary).fixedSize() }
                .accessibilityElement(children: .combine)
        }
        if shot.reps.count >= 2 || store.history(shot.ex).count >= 2 {
            LineCard { PageRow(title: "Vergleich", sub: "Beste und schwächste Wiederholung, Verlauf", symbol: "square.split.2x1") { FormComparePage(shot: shot, clip: clip) } }
        }
        NoteTile(title: "Fürs nächste Mal", text: shot.next)
        SmallPrint("Gemessen aus dem Kamerabild. Einen runden Rücken oder angehobene Fersen erkennt die Kamera nicht, das zeigt dir nur das Video.")
        actions
    }

    @ViewBuilder private var actions: some View {
        if taken {
            Label("\(shot.kg.map(FormWord.kg) ?? "") stehen fürs nächste Mal bereit.", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
        } else if again != nil, shot.main != nil, let kg = shot.kg, kg > 0 {
            Button("So übernehmen") { take(kg) }.buttonStyle(NowPrimaryStyle())
        } else if let close { Button("Fertig", action: close).buttonStyle(NowPrimaryStyle()) }
        if clip != nil, !shot.kept {
            Button("Video behalten") { keepVideo() }.buttonStyle(PlainLinkStyle())
        }
        if !keep.isEmpty { SmallPrint(keep) }
        if let again { Button("Noch einen Satz prüfen", action: again).buttonStyle(PlainLinkStyle()) }
    }

    // Balken je Wiederholung. Voll: sauber, Umriss: nicht sauber
    private var bars: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(shot.kind.measure) je Wiederholung").font(.headline)
            Text(clip == nil ? "Antippen zeigt die Haltung. Umriss heißt nicht sauber." : "Antippen zeigt die Stelle im Video. Umriss heißt nicht sauber.").font(.subheadline).foregroundStyle(Glow.sub)
            HStack(alignment: .bottom, spacing: shot.reps.count > 12 ? 3 : 7) {
                ForEach(shot.reps) { r in
                    Button { sel = r.n; player?.show(r.turn) } label: { bar(r) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Wiederholung \(r.n), \(r.clean ? "sauber" : FormWord.cue(r.main ?? .depth, shot.kind))")
                        .accessibilityAddTraits(r.n == sel ? .isSelected : [])
                }
            }
            .padding(.top, 14)
            if let r = rep, shot.reps.count > 1, again != nil {
                Button("Wiederholung \(r.n) war keine") { drop(r) }.font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).frame(minHeight: 44)
                    .accessibilityHint("Nimmt sie aus der Wertung, zum Beispiel wenn du nur das Gewicht abgestellt hast")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .modifier(TileBack())
    }
    private func bar(_ r: FormRep) -> some View {
        let shape = RoundedRectangle(cornerRadius: shot.reps.count > 12 ? 4 : 8, style: .continuous)
        return VStack(spacing: 6) {
            ZStack { if r.clean { shape.fill(Glow.ink) } else { shape.strokeBorder(Glow.ink, lineWidth: 2) } }
                .frame(height: CGFloat(20 + 54 * min(1.05, r.share)))
            if shot.reps.count <= 12 || r.n % 5 == 0 || r.n == sel {
                Text("\(r.n)").font(.footnote.weight(r.n == sel ? .bold : .regular)).foregroundStyle(r.n == sel ? Color.primary : Glow.sub).monospacedDigit().fixedSize().frame(width: 10)
            } else { Text(" ").font(.footnote) }
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }

    @ViewBuilder private var figure: some View {
        if let r = rep {
            VStack(alignment: .leading, spacing: 0) {
                FormFigure(pose: r.pose, left: shot.left, kind: shot.kind, fault: r.main).frame(maxWidth: .infinity).frame(height: 260)
                    .background(HomeTile.tray).clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                Text("Wiederholung \(r.n)").font(.headline).padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
            }
            .modifier(TileBack(inset: 6))
        }
    }

    private func drop(_ r: FormRep) {
        withAnimation(GlowMotion.swap) {
            shot.drop(r.n)
            sel = min(sel, shot.reps.count)
        }
        store.save(shot)
    }
    private func keepVideo() {
        guard let c = clip else { return }
        if let n = store.keep(shot, c) {
            // Weiter aus dem Original abspielen, die Kopie liegt sicher im Ordner
            _ = n
            withAnimation(GlowMotion.swap) { shot.kept = true; keep = "Das Video liegt nur auf diesem iPhone. Du findest es im Form-Check unter „Zuletzt geprüft“." }
        } else { keep = "Das Video ließ sich nicht sichern. Vielleicht ist der Speicher voll." }
    }
    private func dropVideo() {
        store.drop(shot)
        withAnimation(GlowMotion.swap) { shot.kept = false; keep = ""; if again == nil { player?.close(); player = nil; clip = nil } }
    }
    // Gewicht fürs nächste Mal. Läuft das Training noch, zählt der heutige Tag schon mit, sonst verfiele der Wert sofort
    private func take(_ kg: Double) {
        let e: String = jsString(shot.ex)
        engine.saveProfile("var L=window.GW&&GW.live&&GW.live();var n=L?exHistory(\(e),L.sid).length+1:exHistory(\(e)).length;S.profile.kgNext=Object.assign({},S.profile.kgNext,{[\(e)]:{kg:\(kg),n:n}})")
        withAnimation(GlowMotion.swap) { taken = true }
    }
}

// Video mit Gelenklinien, Leiste mit Marken je Wiederholung, Zeitlupe
struct FormPlayerCard: View {
    @ObservedObject var player: FormPlayer
    let clip: FormClip
    let shot: FormSet
    @Binding var sel: Int

    private var current: FormRep? { shot.reps.last { $0.start <= player.t + 0.05 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
                // Auf dem kleinen iPhone müssen Leiste und Knöpfe noch auf den Bildschirm passen
                .containerRelativeFrame(.vertical) { h, _ in min(400, max(250, h * 0.47)) }
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                .onTapGesture { player.toggle() }
                .accessibilityElement().accessibilityLabel("Video deines Satzes").accessibilityAddTraits(.isButton)
                .accessibilityAction { player.toggle() }
            VStack(spacing: 8) {
                scrub.frame(height: 32)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { title; Spacer(minLength: 6); buttons }
                    VStack(alignment: .leading, spacing: 8) { title; buttons }
                }
            }
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 8)
        }
        .modifier(TileBack(inset: 6))
        .onChange(of: current?.n) { _, n in if player.playing, let n { sel = n } }
    }

    private var title: some View { Text("Wiederholung \(sel)").font(.headline).monospacedDigit().fixedSize() }
    private var buttons: some View {
        HStack(spacing: 8) {
            Button { player.slow.toggle() } label: {
                Text("Zeitlupe").font(.subheadline.weight(.semibold)).foregroundStyle(player.slow ? Glow.onInk : Glow.ink).fixedSize()
                    .padding(.horizontal, 16).frame(height: 44).background(player.slow ? Glow.ink : HomeTile.button, in: Capsule()).contentShape(Capsule())
            }
            .buttonStyle(GlowPressStyle()).accessibilityAddTraits(player.slow ? .isSelected : [])
            Button { player.toggle() } label: {
                IconSwap(player.playing) { on in Image(systemName: on ? "pause.fill" : "play.fill").foregroundStyle(Glow.ink) }.frame(width: 44, height: 44)
                    .background(HomeTile.button, in: Circle()).contentShape(Circle())
            }
            .buttonStyle(GlowPressStyle()).accessibilityLabel(player.playing ? "Pause" : "Abspielen")
        }
    }

    private var picture: some View {
        GeometryReader { g in
            let c: FormCrop = FormCrop.make(shot.reps.map(\.pose) + [clip.track.l.first?.q ?? FormPose()], ratio: clip.track.ratio, width: Double(g.size.width), height: Double(g.size.height))
            let fault: FormFault? = shot.reps.first { $0.start <= player.t && player.t <= $0.end }?.main
            ZStack(alignment: .topLeading) {
                FormVideo(player: player.player).frame(width: c.scale * clip.track.ratio, height: c.scale).offset(x: c.x, y: c.y)
                Canvas { ctx, size in
                    guard let q = clip.track.at(player.t) else { return }
                    FormDraw.body(ctx, q, shot.left, shot.kind, fault, guide: true, width: size.width) { CGPoint(x: $0.x * c.scale + c.x, y: (1 - $0.y) * c.scale + c.y) }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .background(HomeTile.tray)
        }
    }

    private var scrub: some View {
        GeometryReader { g in
            let w: CGFloat = g.size.width - 12
            let x: (Double) -> CGFloat = { t in 6 + w * CGFloat(min(1, max(0, t / player.length))) }
            ZStack(alignment: .topLeading) {
                Capsule().fill(HomeTile.track).frame(width: w + 12, height: 4).offset(y: 14)
                Capsule().fill(Glow.ink).frame(width: x(player.t), height: 4).offset(y: 14)
                ForEach(shot.reps) { r in
                    Circle().fill(r.clean ? Glow.ink : HomeTile.card).overlay(Circle().strokeBorder(Glow.ink, lineWidth: 2)).frame(width: 11, height: 11).position(x: x(r.turn), y: 16)
                }
                Capsule().fill(Color.primary).frame(width: 5, height: 24).position(x: x(player.t), y: 16)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                player.show(Double((d.location.x - 6) / max(1, w)) * player.length)
                if let n = current?.n { sel = n }
            })
        }
        .accessibilityElement().accessibilityLabel("Stelle im Video").accessibilityValue("Wiederholung \(sel) von \(shot.reps.count)")
        .accessibilityAdjustableAction { d in
            let n: Int = min(shot.reps.count, max(1, sel + (d == .increment ? 1 : -1)))
            sel = n
            if let r = shot.reps.first(where: { $0.n == n }) { player.show(r.turn) }
        }
    }
}

// MARK: - Vergleich

struct FormComparePage: View {
    let shot: FormSet
    let clip: FormClip?
    @ObservedObject private var store = FormStore.shared
    @State private var mode = 0
    @State private var stills: [String: UIImage] = [:]

    private var earlier: FormSet? { store.history(shot.ex).filter { $0.id < shot.id }.max { $0.id < $1.id } }
    private var line: [FormSet] { store.history(shot.ex).filter { $0.id <= shot.id }.sorted { $0.id < $1.id } }

    // Zwei Haltungen nebeneinander
    private var pair: [(title: String, sub: String, set: FormSet, rep: FormRep)] {
        if mode == 1, let e = earlier, let a = e.best, let b = shot.best {
            return [("Damals", TrendFmt.date(e.day, "d. MMMM"), e, a), ("Jetzt", "Wiederholung \(b.n)", shot, b)]
        }
        guard let a = shot.best, let b = shot.worst, a.n != b.n else { return shot.best.map { [("Beste", "Wiederholung \($0.n)", shot, $0)] } ?? [] }
        return [("Beste", "Wiederholung \(a.n)", shot, a), ("Schwächste", "Wiederholung \(b.n)", shot, b)]
    }

    private var say: (String, String) {
        if mode == 1, let e = earlier {
            let a: Double = share(e), b: Double = share(shot)
            let d: String = "Damals waren \(e.ok) von \(e.reps.count) sauber, jetzt \(shot.ok) von \(shot.reps.count)."
            return (b > a + 0.05 ? "Es wird sauberer." : b < a - 0.05 ? "Letztes Mal war es sauberer." : "Etwa gleich sauber.", d)
        }
        guard let f = shot.main, let w = shot.worst else { return ("Kaum ein Unterschied.", "Alle Wiederholungen waren sauber.") }
        return ("Das ist der Unterschied.", FormWord.told(w.main == .fast ? f : w.main ?? f, shot.kind, FormWord.place([w.n], shot.reps.count)))
    }
    private func share(_ s: FormSet) -> Double { Double(s.ok) / Double(max(1, s.reps.count)) }

    var body: some View {
        SettingsPage {
            PageSay(fact: say.0, meaning: say.1)
            if let e = earlier {
                Picker("Vergleich", selection: $mode) {
                    Text("In diesem Satz").tag(0)
                    Text("Mit dem \(TrendFmt.date(e.day, "d. MMM"))").tag(1)
                }
                .modifier(SegmentStyle())
            }
            TileGrid {
                ForEach(Array(pair.enumerated()), id: \.offset) { _, p in
                    PictureTile(title: p.title, sub: p.sub, height: 230) { picture(p.set, p.rep) }
                }
            }
            if line.count >= 2 {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Seit dem ersten Mal").font(.headline)
                    Text("Anteil sauberer Wiederholungen, zuletzt \(Int((share(shot) * 100).rounded()))\u{00A0}%").font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    MiniLine(values: line.map(share)).frame(height: 84).padding(.top, 12)
                    AxisLabels(TrendFmt.short(line[0].day), TrendFmt.short(shot.day))
                }
                .modifier(TileBack())
                .accessibilityElement(children: .combine)
            }
            if let f = shot.main { NoteTile(title: "Das hilft", text: FormWord.tip(f, shot.kind)) }
        }
        .navigationTitle("Vergleich").inlineBar()
        .task(id: mode) { await load() }
    }

    @ViewBuilder private func picture(_ s: FormSet, _ r: FormRep) -> some View {
        if let i = stills["\(s.id)|\(r.n)"] { Image(uiImage: i).resizable().scaledToFill().frame(minWidth: 0, maxWidth: .infinity).frame(height: 230).clipped() }
        else { FormFigure(pose: r.pose, left: s.left, kind: s.kind, fault: r.main) }
    }

    // Standbilder aus dem Video, mit Gelenklinien
    private func load() async {
        for p in pair {
            let key: String = "\(p.set.id)|\(p.rep.n)"
            guard stills[key] == nil, let c = p.set.id == shot.id ? clip : store.clip(p.set) else { continue }
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: c.url))
            g.appliesPreferredTrackTransform = true
            g.requestedTimeToleranceBefore = .zero
            g.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)
            guard let img = try? await g.image(at: CMTime(seconds: p.rep.turn, preferredTimescale: 600)).image else { continue }
            stills[key] = Self.paint(UIImage(cgImage: img), p.set, p.rep, c.track.ratio)
        }
    }
    @MainActor private static func paint(_ img: UIImage, _ s: FormSet, _ r: FormRep, _ ratio: Double) -> UIImage? {
        let w = 180.0, h = 230.0
        let c: FormCrop = FormCrop.make(s.reps.map(\.pose), ratio: ratio, width: w, height: h)
        let v = ZStack(alignment: .topLeading) {
            Image(uiImage: img).resizable().frame(width: c.scale * ratio, height: c.scale).offset(x: c.x, y: c.y)
            Canvas { ctx, size in
                FormDraw.body(ctx, r.pose, s.left, s.kind, r.main, guide: true, width: size.width) { CGPoint(x: $0.x * c.scale + c.x, y: (1 - $0.y) * c.scale + c.y) }
            }
        }
        .frame(width: w, height: h, alignment: .topLeading).clipped()
        let p = ImageRenderer(content: v)
        p.scale = 3
        return p.uiImage
    }
}
