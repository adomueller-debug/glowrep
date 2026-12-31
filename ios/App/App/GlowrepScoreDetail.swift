import SwiftUI

// Detailseiten Schlaf, Erholung und Belastung im Stil von Home (Entwürfe A1 bis A9, Jonas 2026-12-25).
// Oben der Satz, darunter der Wert mit seiner Grafik, dann Kacheln. Gerechnet wird in GlowrepCoach.swift.

// MARK: - Der Satz

@MainActor
enum ScoreSay {
    static func make(_ kind: CoachKind, _ t: CoachToday?, day: String, canAdd: Bool, planned: String?) -> (fact: String, meaning: String) {
        switch kind {
        case .sleep: return sleep(t, day: day, canAdd: canAdd)
        case .recovery: return recovery(t, day: day, canAdd: canAdd)
        case .strain: return strain(t, day: day, planned: planned)
        }
    }

    private static func isToday(_ day: String) -> Bool { day == HealthDay.today }

    static func hours(_ min: Double) -> String {
        let m = Int(min.rounded())
        if m < 60 { return "\(m)\u{00A0}\(m == 1 ? "Minute" : "Minuten")" }
        let h: String = m / 60 == 1 ? "1\u{00A0}Stunde" : "\(m / 60)\u{00A0}Stunden"
        if m % 60 == 0 { return h }
        return "\(h) und \(m % 60)\u{00A0}\(m % 60 == 1 ? "Minute" : "Minuten")"
    }

    // Vergangenheit: „In dieser Nacht“ statt „heute“
    private static func sleep(_ t: CoachToday?, day: String, canAdd: Bool) -> (String, String) {
        guard let t, let n = t.night, t.sleep.value != nil else {
            if canAdd {
                return (isToday(day) ? "Für heute Nacht fehlt die Messung." : "Für diese Nacht fehlt die Messung.",
                        "Drei kurze Fragen, dann schätzt celado deinen Schlaf.")
            }
            return ("Für diese Nacht gibt es keine Daten.", "Mit Apple Watch und Schlaf-Fokus misst celado sie selbst.")
        }
        let gap: Double = t.sleepNeed - n.asleep
        let length: String
        if gap < 15 { length = "genug für deinen Bedarf" }
        else if gap < 45 { length = "etwa eine halbe Stunde zu kurz" }
        else if gap < 90 { length = "etwa eine Stunde zu kurz" }
        else { length = "rund \(Int((gap / 60).rounded())) Stunden zu kurz" }
        let calm: Int = t.sleep.factors.first { $0.name == "Wachphasen" }?.effect ?? 0
        let meaning: String
        if calm > 0 { meaning = gap < 15 ? "Ruhig und \(length)." : "Ruhig, aber \(length)." }
        else if calm < 0 { meaning = gap < 15 ? "Unruhig, aber \(length)." : "Unruhig und \(length)." }
        else { meaning = length.prefix(1).uppercased() + length.dropFirst() + "." }
        return ((n.manual ? "Etwa " : "") + hours(n.asleep) + " geschlafen.", meaning)
    }

    private static func recovery(_ t: CoachToday?, day: String, canAdd: Bool) -> (String, String) {
        guard let t else { return ("Noch keine Daten.", "Für die Erholung braucht celado Ruhepuls und Schlaf aus der Nacht.") }
        guard let v = t.recovery.value else {
            if t.recovery.calibrating { return ("celado lernt dich noch kennen.", "Nach 7 Nächten mit Uhr oder Band siehst du hier deinen Wert.") }
            if canAdd { return ("Für die Erholung fehlt die Nacht.", "Drei kurze Fragen, dann schätzt celado deinen Wert.") }
            return ("Für die Erholung fehlt die Messung.", "celado braucht Ruhepuls und Schlaf von deiner Uhr oder deinem Band.")
        }
        let now: Bool = isToday(day) || t.carryDay == day
        if t.sick { return (now ? "Deine Nacht war auffällig." : "Diese Nacht war auffällig.", now ? "Atmung, Temperatur oder Ruhepuls sind erhöht. Heute lieber Pause." : "Atmung, Temperatur oder Ruhepuls waren erhöht.") }
        let fact: String = v >= 67 ? (now ? "Du bist gut erholt." : "Du warst gut erholt.")
            : v >= 34 ? (now ? "Du bist mittel erholt." : "Du warst mittel erholt.")
            : (now ? "Du bist noch müde." : "Du warst noch müde.")
        // „heute“ passt nur zum heutigen Tag
        let why: String = now ? t.recovery.driver : t.recovery.driver.replacingOccurrences(of: "drückt heute", with: "drückte").replacingOccurrences(of: "hilft heute", with: "half")
        if !why.isEmpty { return (fact, why) }
        if !now { return (fact, "Alle Werte lagen nah an deinem Normalbereich.") }
        return (fact, v >= 67 ? "Du kannst normal bis hart trainieren." : v >= 34 ? "Normal trainieren geht gut." : "Heute besser leichter trainieren.")
    }

    private static func strain(_ t: CoachToday?, day: String, planned: String?) -> (String, String) {
        guard let t, let v = t.strain.value else { return ("Noch keine Belastung gemessen.", "Dafür braucht celado Puls oder Schritte aus Apple Health. Deine Sätze zählen trotzdem für die Erholung der Muskeln.") }
        let now: Bool = isToday(day)
        let size: String = v >= 67 ? "harter" : v >= 34 ? "normaler" : "leichter"
        let fact: String = now ? "Bisher ein \(size) Tag." : "Das war ein \(size) Tag."
        guard let g = t.strainTarget else { return (fact, "Je länger und höher dein Puls, desto höher der Wert.") }
        if t.pause != nil { return (fact, "Du hast Pause, nur leichte Bewegung ist dran.") }
        if v > g.upperBound { return (fact, now ? "Mehr ist heute nicht nötig, gönn dir Erholung." : "Das lag über deinem Ziel.") }
        if v >= g.lowerBound { return (fact, now ? "Du bist genau in deinem Ziel." : "Du warst genau in deinem Ziel.") }
        if !now { return (fact, "Das lag unter deinem Ziel.") }
        if let p = planned { return (fact, "Mit dem Training um \(p)\u{00A0}Uhr kommst du deinem Ziel näher.") }
        return (fact, "Bis zu deinem Ziel fehlen noch \(g.lowerBound - v)\u{00A0}Punkte.")
    }
}

// MARK: - Seite

struct ScoreDetail: View {
    @State private var kind: CoachKind
    @State private var day: String
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @ObservedObject private var theme = GlowTheme.shared
    @StateObject private var train = HomeTraining()
    @StateObject private var muscles = MuscleRecoveryData()
    @State private var calendar = false
    @State private var scrolled = false
    @State private var editNight = false
    @State private var method = false
    @State private var tips = false
    @State private var showMuscles = false
    @State private var metric: HealthMetric?

    init(kind: CoachKind, day: String? = nil) {
        _kind = State(initialValue: kind)
        _day = State(initialValue: day ?? HealthDay.today)
    }

    private var isToday: Bool { day == HealthDay.today }

    var body: some View {
        let t = CoachHistory.shared.day(day)
        let s: CoachScore? = t.map { kind == .sleep ? $0.sleep : kind == .recovery ? $0.recovery : $0.strain }
        let canAdd: Bool = kind != .strain && CoachManual.missing(base: coach.base ?? CoachRaw(), day: day, skippedToo: true, anyone: true)
        let planned: String? = isToday && train.dayKey != nil && train.finished == nil ? train.shownTime : nil
        let say = ScoreSay.make(kind, t, day: day, canAdd: canAdd, planned: planned)
        // Ohne Wert bleibt die Seite neutral
        let tint: Color? = s?.value.map { kind == .recovery ? GlowTone.from(recovery: $0).color : ScoreTile.color(kind) }
        ScrollView {
            VStack(alignment: .leading, spacing: HomeTile.gap) {
                VStack(alignment: .leading, spacing: 2) {
                    // so groß wie die Titel von Fitness, Trends und Plan (MorphTitle)
                    Text(kind.title).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    DateChevron(text: HealthDay.label(day), font: .subheadline, tint: tint == nil ? Glow.sub : PageTint.text) { calendar = true }
                }
                .padding(.horizontal, 6)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .named("scoreDetail")).maxY < 0 } action: { scrolled = $0 }
                PageSay(fact: say.fact, meaning: say.meaning, soft: tint == nil ? Glow.sub : PageTint.text)
                switch kind {
                case .sleep: sleepPage(t, s, canAdd)
                case .recovery: recoveryPage(t, s, canAdd)
                case .strain: strainPage(t, s)
                }
                if isToday { FactRows(topics: kind == .sleep ? [.sleep] : kind == .recovery ? [.recovery] : [.endurance, .daily]) }
                VStack(spacing: 0) {
                    if kind == .sleep {
                        Button { tips = true } label: { LineRow(title: "Schlaftipps", sub: "Zimmer \(SleepTips.room), Licht, Handy, Dusche", symbol: "thermometer.medium", chevron: true) }
                            .buttonStyle(.plain)
                        RowLine()
                    }
                    Button { method = true } label: { LineRow(title: "So rechnet celado", sub: ScoreMethodSheet.sub(kind), symbol: "list.bullet", chevron: true) }
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
            .background(alignment: .top) { PageTint(color: tint) }
        }
        .coordinateSpace(name: "scoreDetail")
        .readableWidth()
        .barRoom()
        .background(Glow.bg.ignoresSafeArea())
        .navigationTitle(kind.title)
        .inlineBar()
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(kind.title).font(.headline).opacity(scrolled ? 1 : 0).animation(.easeOut(duration: 0.15), value: scrolled)
                    .accessibilityHidden(!scrolled)
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .modifier(ScoreSheets(kind: $kind, day: $day, calendar: $calendar, editNight: $editNight, method: $method, tips: $tips, metric: $metric))
        .navigationDestination(isPresented: $showMuscles) { MuscleRecoveryDetail().environmentObject(engine) }
        .task(id: "\(kind.rawValue)-\(day)-\(engine.ready)") {
            guard engine.ready, isToday else { return }
            if kind == .strain { await train.load(engine) }
            if kind == .recovery { await muscles.load(engine) }
        }
    }

    // MARK: Fehlende oder geschätzte Nacht

    @ViewBuilder private func nightHelp(_ s: CoachScore?, _ canAdd: Bool) -> some View {
        if canAdd {
            VStack(spacing: 2) {
                Button("Nacht nachtragen") { editNight = true }.buttonStyle(NowPrimaryStyle())
                if isToday, CoachManual.get(day) == nil, !CoachManual.skipped(day) {
                    Button("Heute ohne Werte") {
                        CoachManual.skip(day)
                        withAnimation(GlowMotion.swap) { coach.recompute() }
                    }
                    .buttonStyle(PlainLinkStyle())
                }
            }
        }
    }

    // Hinweis unter dem Wert: geschätzt oder vorläufig
    @ViewBuilder private func basis(_ s: CoachScore?) -> some View {
        if s?.estimated == true {
            HStack(alignment: .center, spacing: 10) {
                Text("Geschätzt aus deinen Antworten. Kommen noch Daten der Uhr, ersetzen sie die Schätzung.")
                    .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if CoachManual.get(day) != nil {
                    Button { editNight = true } label: {
                        Text("Ändern").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 12)
        } else if s?.provisional == true {
            Text(s?.noHRV == true ? "Vorläufig, aus Ruhepuls und Schlaf. Mit einer Apple Watch in der Nacht wird der Wert genauer." : "Vorläufig, weil die HRV der Nacht fehlt. Kommt sie noch in Apple Health an, rechnet celado neu.")
                .font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    // Große Zahl links, zwei kurze Zeilen rechts
    private func hero(_ s: CoachScore, _ right: Text?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ValueText(value: (s.estimated ? "≈\u{202F}" : "") + (s.value.map { "\($0)" } ?? "–"), unit: "%", size: 44)
                .animation(GlowMotion.swap, value: s.value)
            Spacer(minLength: 0)
            if let right {
                right.font(.subheadline).foregroundStyle(Glow.sub).multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func history(_ s: CoachScore?) -> [String: Double] {
        Dictionary((s?.history ?? []).map { ($0.day, Double($0.value)) }, uniquingKeysWith: { _, b in b })
    }

    // MARK: Schlaf

    @ViewBuilder private func sleepPage(_ t: CoachToday?, _ s: CoachScore?, _ canAdd: Bool) -> some View {
        nightHelp(s, canAdd)
        if let s, s.value != nil, let n = t?.night {
            HomeCard {
                VStack(alignment: .leading, spacing: 0) {
                    hero(s, Text("\(CoachMath.clock(n.bed)) bis \(CoachMath.clock(n.wake))"))
                    if n.hasStages { NightStages(night: n).padding(.top, 16) }
                    basis(s)
                }
            }
            HomeTileRow {
                needTile(n, t?.sleepNeed ?? 480)
                if let r = bedtimes() { regularTile(r) }
            }
        } else if let last = lastScore() {
            // Ohne Messung: der letzte Wert, damit die Seite nicht leer ist
            ValueTile(value: "\(last.value)", unit: "%", label: HealthDay.label(last.day)) {
                DayBars(bars: DayBars.week(day, lastWeek()), on: last.day, color: ScoreTile.color(.sleep), height: 48, top: 100)
            }
        }
        if isToday { SleepPlanCard() }
        if let s, !s.factors.isEmpty { effects(s.factors) }
        MetricTrends(kind: .sleep, day: day, skipScore: true)
    }

    private func lastScore() -> CoachPoint? {
        let all = CoachHistory.shared.scores(kind).filter { $0.key < day }
        guard let k = all.keys.max(), let v = all[k], k >= CoachMath.addDays(day, -6) else { return nil }
        return CoachPoint(day: k, value: v)
    }

    private func lastWeek() -> [String: Double] { CoachHistory.shared.scores(kind).mapValues(Double.init) }

    private func needTile(_ n: CoachNight, _ need: Double) -> some View {
        let gap = Int((need - n.asleep).rounded())
        let f: (String, String) = gap >= 60 ? (CoachMath.hm(Double(gap)).replacingOccurrences(of: "\u{00A0}min", with: ""), "") : ("\(abs(gap))", "min")
        let over: String = -gap >= 60 ? CoachMath.hm(Double(-gap)).replacingOccurrences(of: "\u{00A0}min", with: "") : "\(-gap)"
        return ValueTile(value: gap > 0 ? f.0 : over, unit: gap > 0 ? f.1 : -gap >= 60 ? "" : "min",
                         label: gap > 0 ? "fehlen zum Bedarf" : "über deinem Bedarf") {
            VStack(spacing: 0) {
                MeterBar(share: need > 0 ? n.asleep / need : 0, color: ScoreTile.color(.sleep))
                AxisLabels("0", CoachMath.hm(need).replacingOccurrences(of: "\u{00A0}min", with: ""))
            }
        }
    }

    // Schlafenszeiten der 7 Nächte bis zu diesem Tag, in Minuten ab 18 Uhr des Vorabends
    private func bedtimes() -> [(day: String, min: Double)]? {
        guard let raw = coach.raw else { return nil }
        var out: [(day: String, min: Double)] = []
        for i in 0..<7 {
            let d = CoachMath.addDays(day, i - 6)
            guard let n = raw.nights[d], let ref = GlowrepShared.date(CoachMath.addDays(d, -1), time: "18:00") else { continue }
            out.append((d, n.bed.timeIntervalSince(ref) / 60))
        }
        return out.count >= 3 ? out : nil
    }

    private func regularTile(_ list: [(day: String, min: Double)]) -> some View {
        let spread = Int(CoachMath.sd(list.map(\.min)).rounded())
        return ValueTile(value: "±\(spread)", unit: "min", label: spread <= 30 ? "regelmäßig im Bett" : "Schwankung beim Zubettgehen") {
            BedDots(day: day, list: list)
        }
    }

    private func effects(_ f: [CoachFactor]) -> some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            HomeSectionTitle(text: "Was den Wert hebt und senkt")
            RowCard(f) { x in
                LineRow(title: x.name.replacingOccurrences(of: " vor dieser Nacht", with: ""), sub: ScoreMethodSheet.plain(x.detail)) {
                    EffectBar(effect: x.push != 0 ? x.push : Double(x.effect) * 0.5)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(x.effect > 0 ? "hebt den Wert" : x.effect < 0 ? "senkt den Wert" : "neutral")
            }
        }
    }

    // MARK: Erholung

    @ViewBuilder private func recoveryPage(_ t: CoachToday?, _ s: CoachScore?, _ canAdd: Bool) -> some View {
        let tone: Color = GlowTone.from(recovery: s?.value).color
        nightHelp(s, canAdd)
        if let s, let v = s.value {
            HomeCard {
                VStack(alignment: .leading, spacing: 0) {
                    hero(s, s.morning.map { Text("Heute Morgen \($0)\u{00A0}%") } ?? Text(versusNormal(v)))
                    TickBar(share: Double(v) / 100, color: tone, count: 46, height: 46).padding(.top, 18)
                    NormalMark(share: 0.58).padding(.top, 4)
                    basis(s)
                }
            }
        }
        let rows = ownRows(t)
        if !rows.isEmpty {
            HomeSectionTitle(text: "Verglichen mit dir selbst")
            RowCard(rows) { r in OwnRow(row: r, turn: rows.firstIndex { $0.id == r.id } ?? 0) { if let m = r.metric { metric = m } } }
            Text("Graues Stück: dein Normalbereich der letzten 30 Tage.")
                .font(.footnote).foregroundStyle(Glow.sub).padding(.horizontal, 6).fixedSize(horizontal: false, vertical: true)
        }
        let week = history(s)
        HomeTileRow {
            if isToday, muscles.anyTrained {
                Button { showMuscles = true } label: { MuscleTile(data: muscles) }.buttonStyle(TilePress())
            }
            if week.count >= 2 {
                let mean = Int(CoachMath.mean(Array(week.values)).rounded())
                ValueTile(value: "\(mean)", unit: "%", label: "Schnitt der letzten 7 Tage") {
                    DayBars(bars: DayBars.week(day, week), on: day, color: tone, height: 88, top: 100)
                }
            }
        }
        MetricTrends(kind: .recovery, day: day, skipScore: true)
    }

    private func versusNormal(_ v: Int) -> String {
        let d = v - 58
        if abs(d) < 4 { return "wie an\nnormalen Tagen" }
        return "\(abs(d)) \(d > 0 ? "mehr" : "weniger") als\nan normalen Tagen"
    }

    private func ownRows(_ t: CoachToday?) -> [OwnRowData] {
        guard let t else { return [] }
        var out: [OwnRowData] = []
        func add(_ m: HealthMetric, _ name: String, high: String, low: String) {
            let st = MetricStats(m, CoachHistory.shared.series(m), day: day)
            guard let v = st.value, let b = st.band else { return }
            let f = m.format(v)
            let sub: String = st.status == .high ? high : st.status == .low ? low : "wie immer"
            out.append(OwnRowData(id: name, sub: sub, value: f.0 + (f.1.isEmpty || f.1 == "S/min" || f.1 == "/min" ? "" : "\u{00A0}" + f.1), pos: OwnRange.place(v, b), metric: m))
        }
        add(.hrv, "HRV der Nacht", high: "über deinem Schnitt", low: "unter deinem Schnitt")
        add(.rhr, "Ruhepuls", high: "höher als sonst", low: "ruhiger als sonst")
        add(.sleepScore, "Schlaf", high: "besser als sonst", low: "schlechter als sonst")
        if let r = t.acwr {
            // 0,8 bis 1,3 ist der Bereich, den der Körper gewohnt ist
            let sub: String = r > 1.3 ? "anstrengender als sonst" : r < 0.8 ? "leichter als sonst" : "wie gewohnt"
            out.append(OwnRowData(id: "Letzte Tage", sub: sub, value: "\(Int((r * 100).rounded()))\u{00A0}%", pos: OwnRange.place(r, 0.8...1.3), metric: nil))
        }
        add(.resp, "Atmung", high: "schneller als sonst", low: "langsamer als sonst")
        add(.temp, "Hauttemperatur", high: "wärmer als sonst", low: "kühler als sonst")
        return out
    }

    // MARK: Belastung

    @ViewBuilder private func strainPage(_ t: CoachToday?, _ s: CoachScore?) -> some View {
        let color: Color = ScoreTile.color(.strain)
        if let t, let s, let v = s.value {
            HomeCard {
                VStack(alignment: .leading, spacing: 0) {
                    hero(s, t.strainTarget.map { g in
                        Text(isToday ? "Ziel heute\n" : "Ziel\n") + Text("\(g.lowerBound) bis \(g.upperBound)\u{00A0}%").fontWeight(.semibold).foregroundStyle(Color.primary)
                    })
                    MeterBar(share: Double(v) / 100, color: color, height: 10,
                             zone: t.strainTarget.map { Double($0.lowerBound) / 100...Double($0.upperBound) / 100 })
                        .padding(.top, 14)
                    DayHours(day: day, plan: planHours()).padding(.top, 22)
                    if !t.targetNote.isEmpty {
                        Text(t.targetNote).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                    }
                }
            }
            HomeTileRow {
                if let st = CoachHistory.shared.series(.steps).first(where: { $0.day == day })?.v ?? (isToday ? t.steps : nil) {
                    ValueTile(value: CoachMath.thousands(st), label: "Schritte") { MeterBar(share: st / 8000, color: color) }
                }
                let kcal = CoachHistory.shared.series(.energy)
                if let e = kcal.first(where: { $0.day == day })?.v {
                    ValueTile(value: CoachMath.thousands(e), unit: "kcal", label: "durch Bewegung") {
                        DayBars(bars: DayBars.week(day, Dictionary(kcal.map { ($0.day, $0.v) }, uniquingKeysWith: { _, b in b })), on: day, color: color, height: 34)
                    }
                }
            }
            HomeSectionTitle(text: "Pulszonen")
            zones(t, color)
            if isToday { doneAndPlanned(t) }
            weekLoad(t, s, color)
        } else if let last = lastScore() {
            ValueTile(value: "\(last.value)", unit: "%", label: HealthDay.label(last.day)) {
                DayBars(bars: DayBars.week(day, lastWeek()), on: last.day, color: color, height: 48, top: 100)
            }
        }
        MetricTrends(kind: .strain, day: day, skipScore: true)
    }

    // Stunden des geplanten Trainings, solange es noch offen ist
    private func planHours() -> ClosedRange<Int>? {
        guard isToday, train.dayKey != nil, train.started == nil, train.finished == nil, let time = train.shownTime,
              let h = time.split(separator: ":").first.flatMap({ Int($0) }) else { return nil }
        let m: Int = time.split(separator: ":").last.flatMap { Int($0) } ?? 0
        let end: Int = min(23, (h * 60 + m + max(30, train.minutes ?? 60) - 1) / 60)
        return h...max(h, end)
    }

    private func zones(_ t: CoachToday, _ color: Color) -> some View {
        let r = ZoneBars.range(coach.raw, day: day)
        func beat(_ x: Double) -> Int { Int(((r?.0 ?? 0) + (r?.1 ?? 0) * x).rounded()) }
        let list: [(id: String, sub: String, min: Int, shade: Double)] = [
            ("Locker", r == nil ? "" : "\(beat(0.2)) bis \(beat(0.5) - 1) Schläge", t.zones.easy, 0.5),
            ("Mittel", r == nil ? "" : "\(beat(0.5)) bis \(beat(0.7) - 1)", t.zones.mid, 0.75),
            ("Hart", r == nil ? "" : "ab \(beat(0.7))", t.zones.hard, 1)
        ]
        let peak = Double(max(1, list.map(\.min).max() ?? 1))
        let extra: [CoachFactor] = t.strain.factors.filter { $0.name.hasPrefix("Alltag") || $0.name.hasPrefix("Kraft") }
        return VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, z in
                LineRow(title: z.id, sub: z.sub) {
                    MeterBar(share: Double(z.min) / peak, color: color.opacity(z.shade)).frame(width: 104)
                    Text("\(z.min)\u{00A0}min").font(.body.weight(.semibold)).monospacedDigit().fixedSize().frame(minWidth: 58, alignment: .trailing)
                }
                .overlay(alignment: .top) { if i > 0 { RowLine() } }
                .accessibilityElement(children: .combine)
            }
            // Alltag (Schritte) und, falls vorhanden, der Ausgleich fürs Krafttraining
            ForEach(extra) { f in
                LineRow(title: f.name.hasPrefix("Alltag") ? "Alltag" : "Krafttraining", sub: ScoreMethodSheet.commas(f.detail))
                    .overlay(alignment: .top) { RowLine() }
                    .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
    }

    @ViewBuilder private func doneAndPlanned(_ t: CoachToday) -> some View {
        let open: Bool = train.dayKey != nil && train.finished == nil
        if !t.workouts.isEmpty || open {
            HomeSectionTitle(text: "Gemacht und geplant")
            VStack(spacing: 0) {
                ForEach(Array(t.workouts.enumerated()), id: \.element.id) { i, w in
                    LineRow(title: w.name, sub: "\(CoachMath.clock(w.start)) bis \(CoachMath.clock(w.end))", symbol: w.symbol.replacingOccurrences(of: ".fill", with: "")) {
                        Text(HomeDuration.short(max(1, Int((w.end.timeIntervalSince(w.start) / 60).rounded())))).monospacedDigit().fixedSize()
                    }
                    .overlay(alignment: .top) { if i > 0 { RowLine() } }
                    .accessibilityElement(children: .combine)
                }
                if open {
                    let sub: String = [train.shownTime.map { "\($0)\u{00A0}Uhr" }, train.started != nil ? "läuft gerade" : "geplant"].compactMap { $0 }.joined(separator: ", ")
                    LineRow(title: train.title ?? "Training", sub: sub, symbol: "dumbbell") {
                        if let m = train.minutes { Text(HomeDuration.short(m)).foregroundStyle(Glow.sub).monospacedDigit().fixedSize() }
                    }
                    .overlay(alignment: .top) { if !t.workouts.isEmpty { RowLine() } }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
            .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
        }
    }

    @ViewBuilder private func weekLoad(_ t: CoachToday, _ s: CoachScore, _ color: Color) -> some View {
        let week = history(s)
        if week.count >= 2 {
            let mean = Int(CoachMath.mean(Array(week.values)).rounded())
            let r: Double? = t.acwr
            let word: String = r == nil ? "Schnitt \(mean)\u{00A0}%" : r! > 1.5 ? "Viel mehr als sonst" : r! > 1.3 ? "Mehr als sonst" : r! < 0.8 ? "Weniger als sonst" : "Wie gewohnt"
            let sub: String = r == nil ? "Der Vergleich mit deinen letzten 4 Wochen folgt nach 14 Tagen."
                : r! > 1.3 ? "Deine letzten 7 Tage waren anstrengender als dein Schnitt aus 4 Wochen." : r! < 0.8 ? "Deine letzten 7 Tage waren leichter als dein Schnitt aus 4 Wochen."
                : "Deine letzten 7 Tage passen zu dem, was dein Körper kennt."
            HomeSectionTitle(text: "Letzte 7 Tage")
            ValueTile(value: word, unit: r == nil ? "" : "Schnitt \(mean)\u{00A0}%", label: sub) {
                DayBars(bars: DayBars.week(day, week), on: day, color: color, height: 58)
            }
        }
    }

    static func weekday(_ day: String) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00") else { return day }
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EE"
        return f.string(from: d).replacingOccurrences(of: ".", with: "")
    }
}

// Alle Blätter der Seite (eigener Modifier, sonst gibt der Compiler bei der langen Kette auf)
private struct ScoreSheets: ViewModifier {
    @Binding var kind: CoachKind
    @Binding var day: String
    @Binding var calendar: Bool
    @Binding var editNight: Bool
    @Binding var method: Bool
    @Binding var tips: Bool
    @Binding var metric: HealthMetric?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $editNight) { NightAskSheet(day: day) }
            .sheet(isPresented: $method) { ScoreMethodSheet(kind: kind, day: day) }
            .sheet(isPresented: $tips) { SleepTipsSheet() }
            .sheet(item: $metric) { m in MetricDetail(metric: m, day: day) }
            .sheet(isPresented: $calendar) {
                HealthCalendar(kind: kind, selected: day) { k, d in withAnimation(GlowMotion.swap) { kind = k; day = d } }
            }
    }
}

// MARK: - Grafiken

// Verlauf der Phasen über die Nacht, darunter die Dauer je Phase
struct NightStages: View {
    let night: CoachNight

    private static func color(_ k: CoachStage.Kind) -> Color {
        let base: Color = ScoreTile.color(.sleep)
        switch k {
        case .deep: return base
        case .rem: return base.opacity(0.66)
        case .core: return base.opacity(0.38)
        case .awake: return Color.secondary.opacity(0.6)
        }
    }

    var body: some View {
        let span: Double = max(60, night.wake.timeIntervalSince(night.bed))
        VStack(alignment: .leading, spacing: 0) {
            if !night.stages.isEmpty {
                Canvas { c, size in
                    let rowH: CGFloat = 15
                    let step: CGFloat = (size.height - rowH) / 3
                    var last: CGPoint?
                    for s in night.stages {
                        let x: CGFloat = CGFloat(s.from.timeIntervalSince(night.bed) / span) * size.width
                        let w: CGFloat = max(3, CGFloat(s.to.timeIntervalSince(s.from) / span) * size.width)
                        let y: CGFloat = CGFloat(s.kind.rawValue) * step
                        if let l = last {
                            var line = Path()
                            line.move(to: CGPoint(x: x, y: l.y))
                            line.addLine(to: CGPoint(x: x, y: y + rowH / 2))
                            c.stroke(line, with: .color(HomeTile.track), lineWidth: 1)
                        }
                        c.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: rowH), cornerRadius: min(5, w / 2)), with: .color(Self.color(s.kind)))
                        last = CGPoint(x: x + w, y: y + rowH / 2)
                    }
                }
                .frame(height: 104)
                .accessibilityHidden(true)
                AxisLabels(list: (0...3).map { i in CoachMath.clock(night.bed.addingTimeInterval(span * Double(i) / 3)) })
            }
            let rest: Double = max(0, night.asleep - night.deep - night.rem - night.core)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) { legend(rest) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 2), alignment: .leading, spacing: 10) { legend(rest) }
            }
            .padding(.top, 16)
        }
    }

    @ViewBuilder private func legend(_ rest: Double) -> some View {
        item("Tief", night.deep, .deep)
        item("REM", night.rem, .rem)
        item("Kern", night.core + rest, .core)
        item("Wach", night.awake, .awake)
    }

    private func item(_ name: String, _ min: Double, _ k: CoachStage.Kind) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(min < 60 ? "\(Int(min.rounded()))\u{00A0}min" : CoachMath.hm(min).replacingOccurrences(of: "\u{00A0}min", with: "").replacingOccurrences(of: " ", with: "\u{00A0}"))
                .font(.body.weight(.semibold)).monospacedDigit()
            HStack(spacing: 5) {
                Circle().fill(Self.color(k)).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(name).font(.footnote).foregroundStyle(Glow.sub)
            }
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// Wann du ins Bett gegangen bist: höher = früher
private struct BedDots: View {
    let day: String
    let list: [(day: String, min: Double)]
    var body: some View {
        let mean: Double = CoachMath.mean(list.map(\.min))
        let reach: Double = max(45, list.map { abs($0.min - mean) }.max() ?? 45)
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d: String = CoachMath.addDays(day, i - 6)
                let v: Double? = list.first { $0.day == d }?.min
                VStack(spacing: 6) {
                    ZStack {
                        if let v {
                            Circle().fill(d == day ? ScoreTile.color(.sleep) : HomeTile.track).frame(width: 9, height: 9)
                                .offset(y: CGFloat((v - mean) / reach) * 11)
                        }
                    }
                    .frame(height: 32)
                    Text(String(ScoreDetail.weekday(d).prefix(1))).font(.caption2.weight(d == day ? .bold : .regular))
                        .foregroundStyle(d == day ? Color.primary : Glow.sub).fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

// Kleine Marke unter der Strichskala
private struct NormalMark: View {
    let share: Double
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let big: Bool = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { g in
                VStack(spacing: 2) {
                    Image(systemName: "arrowtriangle.up.fill").font(.system(size: 7)).foregroundStyle(Glow.sub)
                    if !big { note.fixedSize() }
                }
                .position(x: g.size.width * CGFloat(share), y: big ? 5 : 14)
            }
            .frame(height: big ? 10 : 28)
            // große Schrift: unter der Marke liefe der Text aus der Karte, deshalb eigene Zeile
            if big { note.fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ein normaler Tag liegt bei 58 Prozent")
    }

    private var note: some View { Text("Normaler Tag: 58").font(.footnote).foregroundStyle(Glow.sub) }
}

struct OwnRowData: Identifiable {
    let id: String
    let sub: String
    let value: String
    let pos: Double
    let metric: HealthMetric?
}

private struct OwnRow: View {
    let row: OwnRowData
    let turn: Int
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        Button(action: open) {
            LineRow(title: row.id, sub: row.sub) {
                if typeSize < .xxxLarge { OwnRange(pos: row.pos, turn: turn).frame(width: 96) }
                Text(row.value).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(.primary).fixedSize()
                    .frame(minWidth: 62, alignment: .trailing)
            }
        }
        .buttonStyle(.plain)
        .disabled(row.metric == nil)
        .accessibilityElement(children: .combine)
        .accessibilityHint(row.metric == nil ? "" : "Öffnet den Verlauf")
    }
}

// Belastung je Stunde, das geplante Training gestrichelt
private struct DayHours: View {
    let day: String
    let plan: ClosedRange<Int>?
    @ObservedObject private var coach = GlowrepCoach.shared
    var body: some View {
        let hours: [Double] = Self.hours(coach.raw, day)
        let peak: Double = max(8, hours.max() ?? 0)
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<24, id: \.self) { h in
                    let v: Double = hours[h]
                    let planned: Bool = plan?.contains(h) == true && v < peak * 0.3
                    ZStack(alignment: .bottom) {
                        if planned {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(ScoreTile.color(.strain), style: StrokeStyle(lineWidth: 1.4, dash: [3, 2.5])).frame(height: 52)
                        }
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(v > 0.2 ? ScoreTile.color(.strain) : HomeTile.track)
                            .frame(height: v > 0.2 ? max(4, 58 * CGFloat(v / peak)) : 2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 60, alignment: .bottom)
            AxisLabels("0 Uhr", "6", "12", "18", "24 Uhr")
        }
        .accessibilityHidden(true)
    }

    private static func hours(_ raw: CoachRaw?, _ day: String) -> [Double] {
        var out = [Double](repeating: 0, count: 24)
        guard let raw else { return out }
        let cal = Calendar.current
        for b in CoachMath.loadBits(raw: raw, day: day) { out[cal.component(.hour, from: b.t)] += b.trimp }
        return out
    }
}

// MARK: - So rechnet celado

struct ScoreMethodSheet: View {
    let kind: CoachKind
    let day: String
    @Environment(\.dismiss) private var dismiss

    private struct Part: Identifiable { let id: String; let sub: String; let share: Int }

    static func sub(_ kind: CoachKind) -> String {
        switch kind {
        case .sleep: return "Sechs Bausteine und ihre Quellen"
        case .recovery: return "Fünf Bausteine und ihre Quellen"
        case .strain: return "Puls, Krafttraining und Schritte"
        }
    }

    // „7 h von 8 h Bedarf · 34 von 40 Punkten“: ohne die Punkte
    static func plain(_ s: String) -> String {
        s.components(separatedBy: " · ").filter { !$0.hasSuffix("Punkten") }.joined(separator: ", ")
    }
    static func commas(_ s: String) -> String { s.replacingOccurrences(of: " · ", with: ", ") }

    private var parts: [Part] {
        switch kind {
        case .sleep: return [Part(id: "Dauer", sub: "im Verhältnis zu deinem Bedarf", share: 40), Part(id: "Regelmäßigkeit", sub: "gleiche Schlafzeiten", share: 15),
                             Part(id: "Effizienz", sub: "ab 85 % der Zeit im Bett voll", share: 15), Part(id: "Fehlender Schlaf", sub: "die letzten 7 Nächte", share: 10),
                             Part(id: "Wachphasen", sub: "bis 20 Minuten voll", share: 10), Part(id: "Tiefschlaf und REM", sub: "Norm nach Alter", share: 10)]
        case .recovery: return [Part(id: "HRV der Nacht", sub: "gegen deine letzten 60 Tage", share: 35), Part(id: "Ruhepuls", sub: "gegen deine letzten 30 Tage", share: 20),
                                Part(id: "Schlaf", sub: "Wert der Nacht", share: 20), Part(id: "HRV-Trend", sub: "die letzten 7 Nächte", share: 15),
                                Part(id: "Belastung", sub: "7 Tage gegen 4 Wochen", share: 10)]
        case .strain: return []
        }
    }

    private var say: (String, String) {
        switch kind {
        case .sleep: return ("Sechs Bausteine, ein Wert.", "Am meisten zählt, ob du genug schläfst.")
        case .recovery: return ("Fünf Bausteine, ein Wert.", "Jeder vergleicht dich nur mit dir selbst.")
        case .strain: return ("Jede Minute mit erhöhtem Puls zählt.", "Je höher der Puls, desto mehr.")
        }
    }

    private var notes: [(id: String, text: String)] {
        switch kind {
        case .sleep: return [("Ohne Uhr", "Dann schätzt celado aus deinen drei Antworten. Tiefschlaf und REM zählen in dieser Nacht nicht.")]
        case .recovery: return [("Fehlt eine Messung?", "Dann verteilt celado ihr Gewicht auf die anderen und nennt den Wert vorläufig."),
                                ("Zeichen für einen Infekt", "Schnellere Atmung, wärmere Haut oder ein deutlich höherer Ruhepuls ziehen den Wert zusätzlich nach unten."),
                                ("Über den Tag", "Deine Belastung zieht etwas vom Morgenwert ab. Ein normaler Tag liegt bei etwa 58\u{00A0}%.")]
        case .strain: return [("Krafttraining", "Der Puls unterschätzt schwere Sätze. Eine Krafteinheit zählt deshalb mindestens wie 60\u{00A0}% deiner Pulsreserve über die ganze Dauer."),
                              ("Alltag", "Schritte ohne erhöhten Puls zählen auch: 1.000 Schritte sind etwa 1\u{00A0}%."),
                              ("Dein Ziel", "Es richtet sich nach deiner Erholung und deinem üblichen Trainingstag der letzten 4 Wochen. Waren die letzten 7 Tage viel anstrengender, sinkt es.")]
        }
    }

    private var studies: String {
        switch kind {
        case .recovery: return "Plews et al. 2012 und 2013 (HRV-Trend), Buchheit 2014 (Ruhepuls), Williams et al. 2017 (Lastverhältnis), Mishra et al. 2020 (Infekt-Zeichen), Saw et al. 2016 (Befinden)."
        case .sleep: return "AASM-Empfehlung 2015 (Dauer), National Sleep Foundation 2017, Ohayon et al. (Effizienz, Wachzeit), Ohayon et al. 2004 (Phasen nach Alter), Van Dongen et al. 2003 (Schlafmangel), Windred et al. 2024 (Regelmäßigkeit)."
        case .strain: return "Banister 1991 (Trainingsimpuls), Foster 2001 und Day 2004 (Krafttraining), Gabbett 2016 und Williams et al. 2017 (Verhältnis der letzten 7 Tage zu 4 Wochen)."
        }
    }

    var body: some View {
        let t = CoachHistory.shared.day(day)
        let today: [CoachFactor] = kind == .recovery ? (t?.recovery.factors ?? []) : []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: say.0, meaning: say.1)
                    if !parts.isEmpty {
                        RowCard(parts) { p in
                            LineRow(title: p.id, sub: p.sub) {
                                MeterBar(share: Double(p.share) / 40, color: Glow.ink).frame(width: 90)
                                Text("\(p.share)\u{00A0}%").font(.body.weight(.semibold)).monospacedDigit().fixedSize().frame(minWidth: 46, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                    ForEach(notes, id: \.id) { n in
                        HomeCard {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(n.id).font(.body.weight(.semibold))
                                Text(n.text).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !today.isEmpty {
                        HomeSectionTitle(text: HealthDay.label(day))
                        RowCard(today) { f in
                            LineRow(title: f.name, sub: Self.commas(f.detail)) { EffectBar(effect: Double(f.effect) * 0.6) }
                                .accessibilityElement(children: .combine)
                                .accessibilityValue(f.effect > 0 ? "hebt den Wert" : f.effect < 0 ? "senkt den Wert" : "neutral")
                        }
                    }
                    HomeCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Quellen").font(.body.weight(.semibold))
                            Text(studies).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Text("Kein Ersatz für ärztlichen Rat.").font(.footnote).foregroundStyle(Glow.sub).padding(.horizontal, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("So rechnet celado").inlineBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .presentationDragIndicator(.visible)
    }
}

struct SleepTipsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Gut einschlafen.", meaning: "Vier Dinge, die nachweislich helfen.")
                    RowCard(data: SleepTips.all, id: \.title) { t in
                        LineRow(title: t.title, sub: t.text, symbol: t.symbol).accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle("Schlaftipps").inlineBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
