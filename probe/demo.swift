
// NUR PROBE, nie ins Repo
struct ProbeRoot: View {
    let page: String
    @State private var clip: FormClip?
    @State private var one: FormSet?
    @StateObject private var data = FormCheckData()
    @EnvironmentObject var engine: GlowrepEngine
    var body: some View {
        Group {
            if let c = clip, let s = one {
                switch page {
                case "result": NavigationStack { FormResultPage(set: s, clip: c, again: {}, close: {}) }
                case "figure": NavigationStack { FormResultPage(set: s) }
                case "compare": NavigationStack { FormComparePage(shot: s, clip: c) }
                case "page": NavigationStack { FormPage {} }
                case "choose": NavigationStack { FormChoose { _ in } }
                case "voice": NavigationStack { FormVoicePage() }
                case "intro": NavigationStack { FormIntro(ex: "gobletsq", video: true) {} }
                case "flow": FormFlow(target: FormTarget(ex: "gobletsq", name: "Goblet Squat", kg: 24, goal: 8)) {}
                case "tests": NavigationStack { FormTestResult(entry: Self.now, before: data.last, data: data, list: FormCheckTest.allCases) {} }
                default: Text(page)
                }
            } else { ProgressView() }
        }
        .task {
            let e = ProcessInfo.processInfo.environment
            guard let v = e["CELADO_PROBE"], let j = e["CELADO_TRACK"], let d = FileManager.default.contents(atPath: j), let t = try? JSONDecoder().decode(FormTrack.self, from: d) else { return }
            let left = FormSide.left(t.l.map(\.q)), u = FileManager.default.temporaryDirectory.appendingPathComponent("probe.mp4")
            try? FileManager.default.removeItem(at: u)
            try? FileManager.default.copyItem(at: URL(fileURLWithPath: v), to: u)
            let r = FormCounter.all(t.l, .squat, left: left)
            var old = FormSet(id: "2026-12-02T18:00:00", ex: "gobletsq", name: "Goblet Squat", kind: .squat, kg: 22, reps: r, left: left)
            for i in 0..<3 where i < old.reps.count { old.reps[i].faults = [.depth] }
            FormStore.shared.save(old)
            let s = FormSet(id: FormStore.stamp(), ex: "gobletsq", name: "Goblet Squat", kind: .squat, kg: 24, reps: r, left: left)
            FormStore.shared.save(s)
            await data.load(engine)
            one = s; clip = FormClip(url: u, track: t)
            let again = await FormCamera.fill(u, [], ratio: t.ratio, lying: false) { _ in }
            print("PROBE fill im Simulator", again.count, "von", t.l.count)
        }
    }
    static var now: FormCheckEntry { var e = FormCheckEntry(d: "2026-12-27"); e.push = 14; e.squat = 2; e.left = 24; e.right = 41; e.balance = 24; e.plank = 75; e.camera = true; return e }
}
