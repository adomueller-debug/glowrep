import AVFoundation
import SwiftUI

// MARK: - Home-Kacheln (Jonas 2026-12-24: „Die Anordnung finde ich gut“)
// Unter dem Coach-Satz: Heute + Tagesform, Schlaf + Erholung + Belastung, Woche + Ziel, darunter Supplemente und Schlaf
// als Zeilen. Jede Kachel zeigt eine Sache und öffnet genau ihr Ziel.
// Krafttraining zeigt die passende Station (Assets HomeGear), Ruhetag und Training ohne Geräte eine Skulptur des Bereichs
// (Assets HomeBody), Sport ein Objekt (Assets HomeSport):
// Schieferblau im hellen Modus, kühles Weiß im dunklen. Beim Öffnen läuft die Bewegung einmal, danach ist alles ruhig.
// Nur das Bild in der Heute-Kachel bewegt sich weiter (HomeSpin, Videos in HomeDreh).

enum HomeTile {
    static let radius: CGFloat = 26
    static let gap: CGFloat = 10
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let track = Color(uiColor: .tertiarySystemFill)
    // Zweitknopf: im Dunkeln dunkelgrau, sonst sähe er aus wie der helle Hauptknopf
    // Knöpfe auf Karten im Blatt: `button` ist dort im Dunkeln so hell wie die Karte selbst
    static let knob = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.tertiarySystemFill.resolvedColor(with: $0) : UIColor(HomeTile.button).resolvedColor(with: $0) })
    static let button = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.173, green: 0.173, blue: 0.180, alpha: 1)       // #2C2C2E
        : UIColor(red: 0.890, green: 0.918, blue: 0.953, alpha: 1) })    // #E3EAF3
    // Schale hinter Skulptur und Objekt
    static let tray = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.137, green: 0.137, blue: 0.149, alpha: 1)       // #232326
        : UIColor(red: 0.933, green: 0.941, blue: 0.953, alpha: 1) })    // #EEF0F3
}

// Dauer in Worten: „50 Minuten“, „5 Stunden“, „1 h 30 min“ (vorher „300 min“)
enum HomeDuration {
    // „50 min“, „1 h 15 min“, mit festen Leerzeichen, damit kein Wert umbricht
    static func short(_ min: Int) -> String {
        if min < 60 { return "\(min)\u{00A0}min" }
        return min % 60 == 0 ? "\(min / 60)\u{00A0}h" : "\(min / 60)\u{00A0}h\u{00A0}\(min % 60)\u{00A0}min"
    }
    static func text(_ min: Int) -> String {
        if min < 60 { return "\(min)\u{00A0}\(min == 1 ? "Minute" : "Minuten")" }
        if min % 60 == 0 { return min == 60 ? "1\u{00A0}Stunde" : "\(min / 60)\u{00A0}Stunden" }
        return short(min)
    }
}

// MARK: - Was die Heute-Kachel zeigt

// Welche Skulptur zu den Muskeln des Tages passt (Assets skulptur_<m|w>_<Name>)
enum HomeSculpture: String, CaseIterable {
    case ganz, brust, ruecken, schulter, arm, bauch, bein, beine

    // Für die Frauenfigur gibt es nicht jeden Ausschnitt einzeln
    func image(_ sex: String) -> String {
        guard sex == "w" else { return "skulptur_m_\(rawValue)" }
        switch self {
        case .bauch: return "skulptur_w_brust"
        case .bein: return "skulptur_w_beine"
        default: return "skulptur_w_\(rawValue)"
        }
    }

    // Station für denselben Bereich (Assets geraet_<Name>)
    var gear: String {
        switch self {
        case .ganz: return "geraet_rack"
        case .brust: return "geraet_bank"
        case .ruecken: return "geraet_latzug"
        case .schulter: return "geraet_kurzhanteln"
        case .arm: return "geraet_szstange"
        case .bauch: return "geraet_bauchrad"
        case .bein, .beine: return "geraet_beinpresse"
        }
    }

    // Bild eines Trainings: mit Gewichten die Station, sonst die Skulptur des Bereichs (ganzer Körper: Liegestütz)
    func training(gear on: Bool) -> HomeTodayInfo.Picture {
        if on { return .object(gear) }
        return self == .ganz ? .object(TrainingPicture.full(gear: false)) : .sculpture(self)
    }

    // Gewicht je Muskelgruppe: beim Training Sätze (Hilfsmuskeln halb), am Ruhetag, wie müde sie noch ist
    static func pick(_ w: [String: Double]) -> HomeSculpture {
        let all: Double = w.values.reduce(0, +)
        guard all > 0 else { return .ganz }
        func share(_ ids: [String]) -> Double {
            let sum: Double = ids.reduce(0) { $0 + (w[$1] ?? 0) }
            return sum / all
        }
        let legs = share(["quad", "ham", "glute", "calf"])
        if legs > 0.7 { return share(["glute"]) >= 0.3 ? .beine : .bein }
        if legs >= 0.25 { return .ganz }
        if share(["bi", "tri"]) > 0.5 { return .arm }
        if share(["delt"]) > 0.45 { return .schulter }
        if share(["abs"]) > 0.5 { return .bauch }
        return share(["back", "erector"]) > share(["chest"]) ? .ruecken : .brust
    }

    // Ruhetag: was sich noch erholt
    static func recovering(_ groups: [MuscleGroupRecovery]) -> HomeSculpture {
        var w: [String: Double] = [:]
        for g in groups where g.trained && g.level != .ready { w[g.id] = g.level == .fresh ? 0.75 : 0.45 }
        return pick(w)
    }
}

struct HomeTodayInfo: Equatable {
    enum Picture: Equatable { case sculpture(HomeSculpture), object(String) }
    enum Goto: Equatable { case training, muscles, sport(SportSession), tomorrow(String), sleep }
    var picture: Picture
    var title: String
    var info: String
    var done = false
    var goto: Goto
    var act: Int? = nil          // diese Sportart steht in der Kachel, nicht noch einmal als Zeile
    var session: UUID? = nil     // ebenso ihre Aufzeichnung

    // Sportarten ohne eigenes Bild
    static let pictured: Set<String> = ["fussball", "padel", "joggen", "rad", "schwimmen", "tennis", "basketball", "volleyball", "handball",
                                        "hockey", "badminton", "tischtennis", "klettern", "wandern", "yoga", "kampfsport", "tanzen", "rudern", "ski", "hiit"]
    static func image(_ sport: String) -> String {
        "sport_" + (pictured.contains(sport) ? sport : "joggen")
    }

    // Alles geschafft: morgen steht in der Kachel, heute abgehakt in den Zeilen darunter (Jonas 2026-12-25)
    @MainActor
    static func ahead(_ n: NextDay, train: HomeTraining, muscles: [MuscleGroupRecovery]) -> HomeTodayInfo {
        let pic: Picture
        switch n.item?.kind {
        case .some(.act): pic = .object(image(n.item?.sport ?? ""))
        case .some(.reha): pic = .object("sport_yoga")
        case .some(.train): pic = train.tomorrowPicture
        case .none: pic = .sculpture(.recovering(muscles))
        }
        return HomeTodayInfo(picture: pic, title: n.title, info: n.info, goto: .tomorrow(n.date))
    }

    // Kurz vor der Schlafenszeit und danach
    @MainActor
    static func sleep(_ now: Date) -> HomeTodayInfo {
        let b = NowEngine.bed(now)
        let late: Bool = now >= b.bed
        return HomeTodayInfo(picture: .object("nacht"), title: late ? "Schlafen" : "Ins Bett",
                             info: (late ? "Bis " : "") + CoachMath.clock(late ? b.wake : b.bed) + "\u{00A0}Uhr", goto: .sleep)
    }

    // Vorschlag „Nur 10 Minuten“: die Kachel zeigt, was der Knopf darunter startet
    func short(_ name: String?) -> HomeTodayInfo {
        var x = self
        x.title = (name ?? "Training") + ", kurz"
        x.info = "2\u{00A0}Übungen, 10\u{00A0}min"
        return x
    }

    @MainActor
    static func make(train: HomeTraining, muscles: [MuscleGroupRecovery], sports: [SportSession], now: Date, said: Bool) -> HomeTodayInfo {
        // Reihenfolge des Tages: groß steht, was jetzt dran ist
        let running: Bool = train.started != nil && train.finished == nil
        if !running, let f = train.flow, let x = f.main(said: said, running: false), !x.done {
            let cut: FlowCut? = said ? f.hard : nil   // Vorschlag nur zusammen mit seinem Satz und Knopf
            let len: String = HomeDuration.short(cut?.minutes ?? x.minutes) + (x.plus ? " mit Reha" : "")
            switch x.kind {
            case .act:
                return HomeTodayInfo(picture: .object(image(x.sport)), title: x.title, info: x.info(phase: f.phase), goto: .training)
            case .reha:
                return HomeTodayInfo(picture: .object("sport_yoga"), title: x.name, info: len, goto: .training)
            case .train:
                if let c = cut { return HomeTodayInfo(picture: .sculpture(c.area == "up" ? .bauch : .beine), title: c.title, info: len, goto: .training) }
                return HomeTodayInfo(picture: train.part, title: x.name, info: x.time.map { FlowSay.clock($0) + ", " + len } ?? len, goto: .training)
            }
        }
        if train.dayKey != nil {
            let rehaDone = train.phase?.active == true && train.phase?.today?.what == "reha" && train.phase?.rehaDone == true
            let done = train.finished != nil || rehaDone
            var info = ""
            if done { info = "Erledigt" } else if train.started != nil { info = "Läuft gerade" } else {
                info = [train.shownTime.map { "\($0)\u{00A0}Uhr" }, train.minutes.map { HomeDuration.short($0) }]
                    .compactMap { $0 }.joined(separator: ", ")
            }
            return HomeTodayInfo(picture: train.part, title: train.name ?? "Training", info: info, done: done, goto: .training)
        }
        if let i = train.acts.firstIndex(where: { !$0.done }) ?? train.acts.indices.first {
            let a = train.acts[i]
            let rec = a.done ? sports.first { $0.sport == a.sport && $0.day == GlowrepShared.day(now) } : nil
            let plan = a.time.map { "\($0)\u{00A0}Uhr, \(HomeDuration.text(a.minutes))" } ?? "\(HomeDuration.text(a.minutes)) geplant"
            return HomeTodayInfo(picture: .object(image(a.sport)), title: a.name == "Ski" ? "Ski fahren" : a.name, info: rec?.line ?? (a.done ? "Erledigt" : plan), done: a.done,
                                 goto: rec.map { HomeTodayInfo.Goto.sport($0) } ?? HomeTodayInfo.Goto.training, act: i, session: rec?.id)
        }
        let next = train.nextTitle ?? train.nextActs.first
        return HomeTodayInfo(picture: .sculpture(.recovering(muscles)), title: train.phase?.active == true ? "Frei" : "Ruhetag",
                             info: next.map { "Morgen: \($0)" } ?? "Erholung", goto: .muscles)
    }
}

// MARK: - Bewegung beim Öffnen

// Läuft beim Erscheinen einmal von 0 auf 1. „Bewegung reduzieren“: sofort fertig.
struct HomeEnter: ViewModifier {
    @Binding var p: Double
    let delay: Double
    var duration = 0.9
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.onAppear {
            guard p == 0 else { return }
            if still { p = 1 } else { withAnimation(.smooth(duration: duration).delay(delay)) { p = 1 } }
        }
    }
}

// Zahl, die hochzählt
struct HomeCount: View, Animatable {
    var value: Double
    var digits = 0
    var animatableData: Double { get { value } set { value = newValue } }
    var body: some View { Text(HomeCount.format(value, digits)).monospacedDigit() }
    static func format(_ v: Double, _ digits: Int) -> String {
        digits == 0 ? String(Int(v.rounded())) : String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: ",")
    }
}

// Kachel-Grund. innen links bündig, gleich hoch wie die Nachbarn
private struct HomeTileBack: ViewModifier {
    var inset: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
    }
}

// Zwei oder drei Kacheln nebeneinander, bei großer Schrift untereinander
struct HomeTileRow<Content: View>: View {
    var stackAt: DynamicTypeSize = .xxxLarge
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let tall = typeSize >= stackAt
        let lay: AnyLayout = tall ? AnyLayout(VStackLayout(spacing: HomeTile.gap)) : AnyLayout(HStackLayout(alignment: .top, spacing: HomeTile.gap))
        lay { content() }.fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Heute

struct HomeTodayTile: View {
    let info: HomeTodayInfo
    let open: () -> Void

    var body: some View {
        Group {
            if info.goto == .sleep { CoachLink(kind: CoachKind.sleep) { card } } else { Button(action: open) { card } }
        }
        .buttonStyle(TilePress())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(ahead ? "" : "Heute: ")\(info.title), \(info.info)")
        .accessibilityHint(hint)
    }

    private var ahead: Bool {
        switch info.goto {
        case .tomorrow, .sleep: return true
        default: return false
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HomeTray(picture: info.picture)
                .frame(maxWidth: .infinity).frame(height: 146)
                .background(HomeTile.tray)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.radius - 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).font(.headline).foregroundStyle(.primary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if info.done {
                        Image(systemName: "checkmark").font(.caption.weight(.bold)).accessibilityHidden(true)
                    }
                    Text(info.info).font(.subheadline)
                }
                .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 10)
        }
        .modifier(HomeTileBack(inset: 6))
    }

    private var hint: String {
        switch info.goto {
        case .training: return "Öffnet den Tag in Fitness"
        case .muscles: return "Zeigt, welche Muskeln sich noch erholen"
        case .sport: return "Öffnet die Aufzeichnung"
        case .tomorrow: return "Öffnet morgen in Fitness"
        case .sleep: return "Öffnet deinen Schlaf"
        }
    }
}

// Skulptur oder Objekt, gleitet beim Öffnen einmal herein und bewegt sich dann passend
struct HomeTray: View {
    let picture: HomeTodayInfo.Picture
    @AppStorage(MuscleFigure.key) private var setting = "auto"
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var p: Double = 0
    @State private var spinning: URL?      // dieses Video zeigt schon ein Bild

    var body: some View {
        let film: URL? = still ? nil : HomeSpin.url(name, dark: scheme == .dark)
        let runs: Bool = film != nil && spinning == film
        ZStack {
            image.opacity(runs ? 0 : 1)
            if let film {
                HomeSpin(url: film) { spinning = film }
                    .aspectRatio(HomeSpin.ratio, contentMode: .fit)
                    .mask { Rectangle().padding(3).blur(radius: 3) }   // Rand läuft in die Schale aus
                    .opacity(runs ? 1 : 0)
                    .id(film)
            }
        }
        .animation(.easeOut(duration: 0.25), value: runs)
        .offset(x: slidesIn ? -34 * (1 - p) : 0, y: slidesIn ? 0 : 14 * (1 - p))
        .scaleEffect(slidesIn ? 0.94 + 0.06 * p : 1)
        .opacity(p)
        .modifier(HomeEnter(p: $p, delay: 0.25))
        .accessibilityHidden(true)
    }

    private var slidesIn: Bool {
        if case .object = picture { return true }
        return false
    }

    private var name: String {
        switch picture {
        case .sculpture(let part): return part.image(MuscleFigure.resolve(setting))
        case .object(let name): return name
        }
    }

    @ViewBuilder private var image: some View {
        switch picture {
        case .sculpture(let part): HomeSculptureView(part: part)
        case .object(let name): Image(name).resizable().scaledToFit().padding(.vertical, 10).padding(.horizontal, 12)
        }
    }
}

// Das Bild zeigt die passende Bewegung: kurzes Video in Schleife (HomeDreh/<Bildname>_l.mp4 und _d.mp4). Der Grund im Video ist genau
// HomeTile.tray, es braucht deshalb keine Transparenz. Läuft auch im Stromsparmodus (Jonas 2026-12-24). Ohne Video bleibt das stehende Bild.
private struct HomeSpin: UIViewRepresentable {
    static let ratio: CGFloat = 480.0 / 432.0
    let url: URL
    let ready: () -> Void

    static func url(_ name: String, dark: Bool) -> URL? {
        Bundle.main.url(forResource: name + (dark ? "_d" : "_l"), withExtension: "mp4", subdirectory: "HomeDreh")
    }

    func makeUIView(context: Context) -> HomeSpinView { HomeSpinView(url: url, ready: ready) }
    func updateUIView(_ view: HomeSpinView, context: Context) {}
    static func dismantleUIView(_ view: HomeSpinView, coordinator: ()) { view.stop() }
}

final class HomeSpinView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var watch: NSKeyValueObservation?

    init(url: URL, ready: @escaping () -> Void) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false   // sonst geht das iPhone auf Home nie in den Ruhezustand
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        guard let film = layer as? AVPlayerLayer else { return }
        film.videoGravity = .resizeAspect
        film.player = player
        watch = film.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { ready() }
        }
        // iOS hält das Video im Hintergrund an
        NotificationCenter.default.addObserver(self, selector: #selector(run), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht benutzt") }

    // Nicht mehr zu sehen (anderer Tab): anhalten, beim Zurückkommen weiterdrehen
    override func didMoveToWindow() {
        super.didMoveToWindow()
        run()
    }

    @objc private func run() {
        if window == nil { player.pause() } else { player.play() }
    }

    func stop() {
        watch = nil
        player.pause()
        looper?.disableLooping()
        looper = nil
    }
}

// Beim Öffnen streicht einmal ein Licht über die Skulptur
struct HomeSculptureView: View {
    let part: HomeSculpture
    @AppStorage(MuscleFigure.key) private var setting = "auto"
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var light: Double = 0

    var body: some View {
        let name = part.image(MuscleFigure.resolve(setting))
        Image(name).resizable().scaledToFit()
            .overlay { if !still { shine.mask { Image(name).resizable().scaledToFit() } } }
            .padding(.top, 10)
            .padding(.bottom, part == .ganz ? 0 : 10)   // der ganze Körper ist angeschnitten und steht unten auf
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .modifier(HomeEnter(p: $light, delay: 0.7, duration: 1.3))
    }

    private var shine: some View {
        GeometryReader { g in
            let w: CGFloat = g.size.width
            LinearGradient(colors: [.white.opacity(0), .white.opacity(0.42), .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                .frame(width: w * 0.5, height: g.size.height * 1.5)
                .rotationEffect(.degrees(18))
                .offset(x: -w * 0.75 + w * 2 * CGFloat(light), y: -g.size.height * 0.25)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Tagesform: Skala mit vier Vierteln, das heutige gefärbt

struct HomeFormTile: View {
    let stufe: TagesStufe?
    let color: Color
    let open: () -> Void
    @State private var p: Double = 0

    var body: some View {
        Button(action: open) {
            VStack(spacing: 0) {
                Text("Tagesform").font(.subheadline).foregroundStyle(.secondary)
                HomeFan(p: p, quarter: stufe.map { $0.rawValue + 1 }, color: color)
                    .aspectRatio(1.85, contentMode: .fit)
                    .frame(maxWidth: 190)
                    .overlay(alignment: .bottom) {
                        Text(stufe?.word ?? "Offen")
                            .scaledFont(size: 21, weight: .semibold)
                            .foregroundStyle(stufe == nil ? Color.secondary : Color.primary)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: 104)
                    }
                    .padding(.top, 12)
                Spacer(minLength: 14)
                HStack(spacing: 5) {
                    Text("Warum?")
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
            }
            .frame(maxWidth: .infinity)
            .modifier(HomeTileBack())
        }
        .buttonStyle(TilePress())
        .modifier(HomeEnter(p: $p, delay: 0.35, duration: 1.0))
        .animation(.smooth, value: stufe)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Tagesform: \(stufe?.word ?? "noch offen")")
        .accessibilityHint("Zeigt, was die Tagesform hebt und senkt")
    }
}

struct HomeFan: View, Animatable {
    var p: Double
    let quarter: Int?
    let color: Color
    var animatableData: Double { get { p } set { p = newValue } }

    var body: some View {
        Canvas { c, size in
            let n = 40
            let r: CGFloat = min(size.width / 2, size.height) - 2
            let mid = CGPoint(x: size.width / 2, y: size.height - 2)
            for i in 0..<n {
                let share = Double(i) / Double(n - 1)
                let a = Double.pi * (1 + share)
                let dx = CGFloat(cos(a)), dy = CGFloat(sin(a))
                var line = Path()
                line.move(to: CGPoint(x: mid.x + dx * (r - 15), y: mid.y + dy * (r - 15)))
                line.addLine(to: CGPoint(x: mid.x + dx * r, y: mid.y + dy * r))
                let on = quarter == i / 10 && Double(i % 10) / 10 < p
                c.stroke(line, with: .color(on ? color : HomeTile.track), style: StrokeStyle(lineWidth: on ? 2.6 : 2.2, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Schlaf, Erholung, Belastung

struct ScoreTile: View {
    let kind: CoachKind
    let score: CoachScore?
    let day: String              // Tag der Werte (nach Mitternacht noch gestern)
    var tone: Color = Glow.ink   // Tagesfarbe für die Erholung
    @State private var p: Double = 0

    static func color(_ kind: CoachKind) -> Color { CoachColors.colors(kind, nil).last ?? Glow.ink }

    var body: some View {
        let v = score?.value
        CoachLink(kind: kind) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    if let v {
                        if score?.estimated == true { Text("≈").font(.subheadline).foregroundStyle(.secondary) }
                        HomeCount(value: Double(v) * p).scaledFont(size: 26, weight: .semibold)
                        Text("%").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("–").scaledFont(size: 26, weight: .semibold).foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
                Text(kind.title).font(.footnote).foregroundStyle(.secondary).fixedSize()
                Spacer(minLength: 16)
                chart(v).frame(height: 32, alignment: .bottom)
            }
            .modifier(HomeTileBack(inset: 14))
        }
        .buttonStyle(TilePress())
        .modifier(HomeEnter(p: $p, delay: delay))
        .animation(.smooth, value: v)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(kind.title)
        .accessibilityValue(v.map { (score?.estimated == true ? "etwa " : "") + "\($0) Prozent" + (score?.estimated == true ? ", geschätzt" : "") } ?? "keine Daten")
    }

    private var delay: Double { kind == .sleep ? 0.45 : kind == .recovery ? 0.55 : 0.65 }

    @ViewBuilder private func chart(_ v: Int?) -> some View {
        switch kind {
        case .sleep: nights
        case .recovery: HomeTicks(p: p * Double(v ?? 0) / 100, color: tone)
        case .strain:
            GeometryReader { g in
                let w = g.size.width * CGFloat(p) * CGFloat(min(100, max(0, v ?? 0))) / 100
                ZStack(alignment: .leading) {
                    Capsule().fill(HomeTile.track)
                    if let v, v > 0 { Capsule().fill(Self.color(.strain)).frame(width: max(5, w)) }
                }
            }
            .frame(height: 5)
        }
    }

    // Die letzten 7 Nächte, heute in Farbe. Nächte ohne Messung bleiben flach.
    private var nights: some View {
        let days: [String] = (0..<7).map { CoachMath.addDays(day, $0 - 6) }
        let by = Dictionary((score?.history ?? []).map { ($0.day, $0.value) }, uniquingKeysWith: { _, b in b })
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(days, id: \.self) { d in
                let v: Int? = d == day ? (score?.value ?? by[d]) : by[d]
                let h: CGFloat = 4 + 28 * CGFloat(v ?? 0) / 100 * CGFloat(p)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(d == day && v != nil ? Self.color(.sleep) : HomeTile.track)
                    .frame(height: h)
            }
        }
    }
}

private struct HomeTicks: View, Animatable {
    var p: Double
    let color: Color
    var animatableData: Double { get { p } set { p = newValue } }
    var body: some View {
        Canvas { c, size in
            let n = 20
            let step = (size.width - 2) / CGFloat(n - 1)
            for i in 0..<n {
                let on = Double(i) + 0.5 < p * Double(n)
                let x = 1 + CGFloat(i) * step
                var line = Path()
                line.move(to: CGPoint(x: x, y: 1))
                line.addLine(to: CGPoint(x: x, y: size.height - 1))
                c.stroke(line, with: .color(on ? color : HomeTile.track), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .frame(height: 18)
    }
}

// MARK: - Woche und Ziel

// Kleine Kachel mit Zahl, Zeile und Grafik unten
private struct HomeSmallTile<Graphic: View>: View {
    let big: AnyView
    let unit: String
    let sub: String
    @ViewBuilder let graphic: () -> Graphic
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                big.scaledFont(size: 26, weight: .semibold)
                if !unit.isEmpty { Text(unit).font(.footnote).foregroundStyle(.secondary) }
            }
            .fixedSize()
            Text(sub).font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 14)
            graphic()
        }
        .modifier(HomeTileBack())
    }
}

struct HomeWeekTile: View {
    @ObservedObject var week: HomeWeek
    let phase: PhaseState?
    let open: () -> Void
    @State private var p: Double = 0

    var body: some View {
        // Soll und Ist aus denselben Tagen wie die Punkte, damit Zahl und Bild zusammenpassen (Jonas 2026-12-16)
        let plan = week.days.filter { $0.train && !$0.pause }
        let need = plan.count
        let done = plan.filter { $0.done || $0.act }.count
        let away: PhaseState? = phase?.active == true ? phase : nil
        let resting = away?.rest == true
        let big: AnyView = resting ? AnyView(Text("Pause")) : need == 0 ? AnyView(Text("Frei")) : AnyView(HomeCount(value: Double(done) * p))
        let sub: String = resting ? "\(away?.label ?? "Auszeit"), Plan ruht" : need == 0 ? "Kein Training geplant" : "Diese Woche"
        Button(action: open) {
            HomeSmallTile(big: big, unit: resting || need == 0 ? "" : "von \(need)", sub: sub) {
                HStack(spacing: 0) {
                    ForEach(week.days) { d in
                        VStack(spacing: 5) {
                            HomeWeekDot(day: d)
                            Text(String(d.label.prefix(1)))
                                .font(.caption2.weight(d.today ? .bold : .regular))
                                .foregroundStyle(d.today ? Color.primary : Color.secondary)
                        }
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                    }
                }
                .opacity(0.3 + 0.7 * p)
            }
        }
        .buttonStyle(TilePress())
        .modifier(HomeEnter(p: $p, delay: 0.75))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(resting || need == 0 ? "Diese Woche: \(sub)" : "Diese Woche: \(done) von \(need) Trainings erledigt")
        .accessibilityHint("Öffnet die Woche im Plan")
    }
}

// Voll = Training erledigt, Ring = Training geplant, gestrichelt = ausgelassen, zart = Sportart oder Auszeit, grau = frei
struct HomeWeekDot: View {
    let day: WeekPlanDay
    var body: some View {
        let size: CGFloat = 13
        Group {
            if day.pause {
                Circle().fill(Glow.ink.opacity(0.35))
            } else if day.train {
                if day.done || day.act { Circle().fill(Glow.ink) }
                else if day.today || day.future { Circle().strokeBorder(Glow.ink, lineWidth: 2) }
                else { Circle().strokeBorder(Glow.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2.5])) }
            } else if day.yoga || day.act || day.sport != nil {
                Circle().fill(Glow.ink.opacity(0.35))
            } else {
                Circle().fill(HomeTile.track)
            }
        }
        .frame(width: size, height: size)
    }
}

struct HomeGoalTile: View {
    let weg: NowWeg?
    let open: () -> Void
    @State private var p: Double = 0

    var body: some View {
        Button(action: open) {
            if let w = weg {
                let big = AnyView(HomeCount(value: w.weight ? w.value : w.value * p, digits: w.digits))
                HomeSmallTile(big: big, unit: w.unit, sub: w.sub) {
                    HomeGoalCurve(t: w.frac * p, down: w.down).frame(height: 32)
                }
            } else {
                HomeSmallTile(big: AnyView(Text("Ziel")), unit: "", sub: "Noch keins gesetzt") { EmptyView() }
            }
        }
        .buttonStyle(TilePress())
        .modifier(HomeEnter(p: $p, delay: 0.85, duration: 1.2))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(weg.map { w in
            "Dein Ziel: \(HomeCount.format(w.value, w.digits)) \(w.unit), \(w.sub)" + (w.kursText.map { ", \($0)" } ?? "")
        } ?? "Dein Ziel: noch keins gesetzt")
        .accessibilityHint("Öffnet Ziel und Gewicht")
    }
}

// Nach dem Training (Entwurf B6): wie lange es gedauert hat, neben den letzten Malen
struct HomeDurationTile: View {
    let session: NowSession
    let open: () -> Void
    @State private var p: Double = 0

    var body: some View {
        Button(action: open) {
            HomeSmallTile(big: AnyView(HomeCount(value: Double(session.minutes) * p, digits: 0)), unit: "min", sub: "Dauer von \(session.title)") {
                if session.past.count > 1 {
                    DayBars(bars: session.past.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: "", value: $0.element * p) }, on: "\(session.past.count - 1)", height: 32, top: session.past.max())
                }
            }
        }
        .buttonStyle(TilePress())
        .modifier(HomeEnter(p: $p, delay: 0.85, duration: 0.9))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(session.title) dauerte \(session.minutes) \(session.minutes == 1 ? "Minute" : "Minuten")")
        .accessibilityHint("Öffnet die Zusammenfassung")
    }
}

// Weg vom Start zum Ziel, kräftig bis heute, der Punkt gleitet beim Öffnen dorthin
private struct HomeGoalCurve: View, Animatable {
    var t: Double
    let down: Bool
    var animatableData: Double { get { t } set { t = newValue } }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                NowWegCurve(down: down).stroke(HomeTile.track, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                NowWegCurve(down: down).trim(from: 0, to: t).stroke(Glow.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                Circle().fill(Glow.ink).frame(width: 9, height: 9)
                    .position(NowWegCurve.point(t, in: g.size, down: down))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Zeilen: Supplemente, weitere Einheiten, Schlafengehen

struct HomeRows: View {
    let rows: [NowDayRow]
    let onTap: (NowDayRow) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                Group {
                    if r.id == "bed" {
                        CoachLink(kind: CoachKind.sleep) { row(r) }
                    } else {
                        Button { onTap(r) } label: { row(r) }
                    }
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { if i > 0 { Divider() } }
            }
        }
        .padding(.horizontal, 16)
        .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        .animation(.smooth, value: rows)
    }

    private func row(_ r: NowDayRow) -> some View {
        HStack(spacing: 14) {
            Image(systemName: r.done ? "checkmark" : r.symbol)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.body.weight(r.current ? .semibold : .medium))
                    .foregroundStyle(r.done ? Color.secondary : Color.primary)
                if let sub = r.sub { Text(sub).font(.subheadline).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let time = r.time {
                Text(time).font(.body).monospacedDigit().foregroundStyle(.primary).fixedSize()
            }
        }
        .padding(.vertical, 13)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(r.time.map { $0 + " Uhr, " } ?? "")\(r.title)\(r.sub.map { ", " + $0 } ?? "")\(r.done ? ", erledigt" : r.current ? ", jetzt" : "")")
        .accessibilityAddTraits(.isButton)
    }
}

// Ziel- und Ruhetag-Kachel öffnen ihre Seite aus Trends direkt von Home
struct HomeTrendPages: ViewModifier {
    @State private var route: TrendRoute?
    @EnvironmentObject var engine: GlowrepEngine
    func body(content: Content) -> some View {
        content
            .environment(\.openTrend) { route = $0 }
            .navigationDestination(item: $route) { r in TrendRouteView(route: r).environmentObject(engine) }
    }
}
