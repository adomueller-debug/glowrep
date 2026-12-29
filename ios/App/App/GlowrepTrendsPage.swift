import SwiftUI
import Charts

// MARK: - Trends-Seite (Jonas 2026-12-14, im Stil von Home seit 2026-12-25)
// Eine Frage: „Komme ich voran?“. Oben die Antwort als Satz, darunter das Gewicht mit Aussicht aufs Ziel,
// dann je Thema eine Kachel, die genau ihre Detailseite öffnet (GlowrepTrendsDetail.swift).
// Neue Nutzer sehen statt Nullen eine Einladung. Entwurf: Projektdateien celado/alle-seiten/ (D1, D2).

@MainActor
final class TrendsPageData: ObservableObject {
    @Published var sessions = 0                       // alle Trainings mit erledigten Sätzen
    @Published var strength: [(Date, Double)] = []    // Kraftindex, 100 = Stand zu Beginn des Zeitraums
    @Published var carpet: [String] = []              // 84 Tage ab Montag vor 11 Wochen: k Training, y Sportart, x ausgelassen, f Zukunft, "" frei
    @Published var streak = 0
    @Published var done = 0
    @Published var need = 0
    @Published var weeks: [(Int, Int)] = []           // letzte 4 Wochen: erledigt, geplant
    @Published var weightStart: Double?
    @Published var weightNow: Double?
    @Published var weightGoal: Double?
    @Published var weights: [(Date, Double)] = []    // alle Messungen, älteste zuerst
    @Published var gain: (name: String, kg: Double, pts: [Double])?   // stärkster Anstieg im Zeitraum (Gewicht)
    @Published var volume: [VolumeWeek] = []         // bewegtes Gewicht der letzten 4 Wochen, die laufende zuletzt
    @Published var volumeBefore = 0.0                 // Vorwoche bis zum selben Wochentag
    @Published var loaded = false

    @Published var since = 0                          // Tage seit dem ersten Training

    // Erst nach einer Woche gibt es etwas zu vergleichen, vorher stand am ersten Tag „So stark wie vor einem Monat“
    var strengthPct: Double? {
        guard since >= 7, strength.count >= 2, let last = strength.last?.1 else { return nil }
        return last - 100
    }

    func load(_ engine: GlowrepEngine, days: Int) async {
        let js = """
        (function(p){try{
          var R=trRange(p),from=R.from,to=R.to,td=today();
          var has=function(s){return s.day&&s.day!=='Y'&&Object.keys(s.ex||{}).some(function(k){return doneSets(s,k).length;});};
          var all=sessionsSorted().filter(function(x){return has(x[1]);}),gym={};all.forEach(function(x){gym[x[1].date]=1;});
          var step=p==='365'?7:p==='90'?3:1,days=[];for(var d=from;d<=to;d=addDays(d,step))days.push(d);if(days[days.length-1]!==to)days.push(to);
          var exs=[],gn=null;Object.keys(TRACK).forEach(function(ex){var t=TRACK[ex].type;if(t==='cardio'||!EX[ex])return;var h=exHistory(ex);if(!h.length)return;
            var val=function(x){return (t==='w'||t==='carry')?(x.best.e||x.best.kg||0):(metricOf(x.best,t)||0);};
            var bef=h.filter(function(x){return x.date<from;}),inR=h.filter(function(x){return x.date>=from&&x.date<=to;});
            var ref=bef.length?Math.max.apply(null,bef.map(val)):null;if(!inR.length&&ref==null)return;
            exs.push({ref:ref,pts:inR.map(function(x){return [x.date,val(x)];})});
            if(t==='w'&&ref!=null&&inR.length){var mx=Math.max.apply(null,inR.map(function(x){return x.best.kg||0;})),rk=Math.max.apply(null,bef.map(function(x){return x.best.kg||0;})),g=mx-rk;
              if(g>0&&(!gn||g/Math.max(1,rk)>gn.r))gn={n:EX[ex].n,d:g,r:g/Math.max(1,rk),pts:[rk].concat(inR.map(function(x){return x.best.kg||0;}))};}});
          var kr=days.map(function(d){var s=0,n=0;exs.forEach(function(e){var ref=e.ref,best=ref;e.pts.forEach(function(q){if(q[0]<=d){if(ref==null){ref=q[1];best=q[1];}if(q[1]>best)best=q[1];}});if(ref&&ref>0){s+=best/ref;n++;}});return [d,n?s/n*100:100];});
          var w0=addDays(monday(td),-77),cp=[];for(var i=0;i<84;i++){var dt=addDays(w0,i),act=actAny(dt),pl=dayTrains(dt);
            cp.push(dt>td?'f':gym[dt]?'k':act?'y':dayPauses(dt)?'p':(pl&&dt<td&&dt>=planFrom())?'x':'');}
          var dn=0,nd=0,wk=monday(from);for(;wk<=td;wk=addDays(wk,7)){var c=weekCount(wk),need=weekNeed(wk);
            if(wk===monday(td)){var so=0;for(var j=0;j<7;j++){var q=addDays(wk,j);if(q<=td&&dayTrains(q))so++;}need=Math.min(need,Math.max(so,c));}
            dn+=c;nd+=Math.max(need,c);}
          var ws=[];for(var k=3;k>=0;k--){var a=addDays(monday(td),-7*k);ws.push([weekCount(a),weekNeed(a)]);}
          var vol=function(a,b){return trSessions(a,b).reduce(function(x,y){return x+trSess(y[1]).vol;},0);},vw=[];
          for(var q3=3;q3>=0;q3--){var vm=addDays(monday(td),-7*q3);vw.push([vm,vol(vm,addDays(vm,6))]);}
          var bw=(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}),b0=null,b1=null;
          bw.forEach(function(x){if(x.d<=from)b0=+x.kg;b1=+x.kg;});if(b0==null){var f=bw.find(function(x){return x.d>=from;}),st=num(S.profile.bwStart);b0=f?(st!=null?st:+f.kg):null;}
          return JSON.stringify({n:all.length,f0:all.length?Math.round((parseISO(td)-parseISO(all[0][1].date))/864e5):0,kr:kr,cp:cp,st:streak(),dn:dn,nd:nd,ws:ws,vw:vw,vb:vol(addDays(monday(td),-7),addDays(td,-7)),b0:b0,b1:b1,goal:bwGoalVal(),bw:bw.map(function(x){return [x.d,+x.kg];}),gn:gn});
        }catch(e){return '';}})(\(jsString(String(days))))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        sessions = Int(n(o["n"]) ?? 0)
        since = Int(n(o["f0"]) ?? 0)
        strength = (o["kr"] as? [[Any]] ?? []).compactMap { a in
            guard let day = a.first as? String, let date = GlowrepShared.date(day, time: "12:00"), let v = n(a.count > 1 ? a[1] : nil) else { return nil }
            return (date, v)
        }
        carpet = (o["cp"] as? [Any] ?? []).map { $0 as? String ?? "" }
        streak = Int(n(o["st"]) ?? 0)
        done = Int(n(o["dn"]) ?? 0)
        need = Int(n(o["nd"]) ?? 0)
        weeks = (o["ws"] as? [[Any]] ?? []).map { (Int(n($0.first) ?? 0), Int(n($0.count > 1 ? $0[1] : nil) ?? 0)) }
        volume = (o["vw"] as? [[Any]] ?? []).compactMap { a in
            guard let day = a.first as? String, let kg = n(a.count > 1 ? a[1] : nil) else { return nil }
            return VolumeWeek(id: day, kg: kg)
        }
        volumeBefore = n(o["vb"]) ?? 0
        weightStart = n(o["b0"]); weightNow = n(o["b1"]); weightGoal = n(o["goal"])
        weights = (o["bw"] as? [[Any]] ?? []).compactMap { a in
            guard let day = a.first as? String, let date = GlowrepShared.date(day, time: "12:00"), let kg = n(a.count > 1 ? a[1] : nil) else { return nil }
            return (date, kg)
        }
        if let g = o["gn"] as? [String: Any], let name = g["n"] as? String, let d = n(g["d"]) {
            gain = (name, d, (g["pts"] as? [Any] ?? []).compactMap { n($0) })
        } else { gain = nil }
        loaded = true
    }
}

// Zeitraum für die ganze Seite und die Detailseiten: 7, 30, 90 oder 365 Tage
enum TrendsSpan {
    static let all: [(Int, String)] = [(7, "Woche"), (30, "Monat"), (90, "3 Monate"), (365, "Jahr")]
    static func valid(_ d: Int) -> Int { all.contains { $0.0 == d } ? d : 30 }
    // „als vor …“
    static func ago(_ d: Int) -> String {
        switch d { case 7: return "einer Woche"; case 90: return "drei Monaten"; case 365: return "einem Jahr"; default: return "einem Monat" }
    }
}

struct TrendsPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(TrendsPeriod.key) private var storedDays = 30
    @StateObject private var data = TrendsPageData()
    @StateObject private var muscles = MuscleRecoveryData()
    @StateObject private var balance = BalanceData()
    @StateObject private var week = HomeWeek()          // Wochenrückblick, hier an jedem Tag
    @State private var sport: [SportSession] = []       // Sport aus Apple Health im Zeitraum
    @State private var addWeight = false
    @State private var review = false
    @State private var fitAge: Int? = FitAgeModel.current
    @Environment(\.openTrend) private var openTrend
    @Environment(\.dynamicTypeSize) private var typeSize

    private var days: Int { TrendsSpan.valid(storedDays) }

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            SpanPicker(days: Binding(get: { days }, set: { storedDays = $0 }))
            // Nur Sport, noch kaum Krafttraining: Kacheln zeigen, Kraft weglassen
            if data.loaded && data.sessions < 2 && sport.isEmpty { empty } else { full }
        }
        .fixedSize(horizontal: false, vertical: true)   // sonst staucht die Listenzeile bei sehr großer Schrift die Zeilen ineinander
        .padding(.bottom, 8)
        .sheet(isPresented: $addWeight) {
            WeightEntrySheet(start: data.weightNow, weights: data.weights) { day, kg in
                Task {
                    await GlowrepHealth.shared.addManualWeight(engine, day: day, kilograms: kg)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await data.load(engine, days: days)
                }
            }
        }
        .sheet(isPresented: $review) { WeekReviewSheet(week: week).environmentObject(engine) }
        .task(id: "\(days)-\(coach.today?.updated.timeIntervalSince1970 ?? 0)") { sport = await SportStore.shared.period(days).filter { SportPrefs.shared.on($0.sport) } }
        .task(id: "\(days)-\(engine.ready)-\(engine.dataRev)") {
            guard engine.ready else { return }
            await data.load(engine, days: days)
            await muscles.load(engine)
            await balance.load(engine, period: "30")
            await week.load(engine)
        }
        .task(id: "\(engine.ready)-\(engine.dataRev)-\(coach.today?.updated.timeIntervalSince1970 ?? 0)") {
            guard engine.ready else { return }
            await FitAgeModel.refresh(engine)
            fitAge = FitAgeModel.current
        }
    }

    // MARK: Satz

    private var strength: Int? { data.strengthPct.map { Int($0.rounded()) } }

    // Veränderung zum Ziel hin, erst ab einem halben Kilo
    private var weightStep: (kg: Double, good: Bool)? {
        guard let a = data.weightStart, let b = data.weightNow, let g = data.weightGoal, abs(b - a) >= 0.5 else { return nil }
        return (b - a, abs(g - b) < abs(g - a))
    }

    private var say: (String, String) {
        // Kürzer dabei als der Zeitraum: Der Vergleich beginnt beim ersten Training bzw. bei der ersten Messung
        let ago: String = data.since < days ? "am Anfang" : "vor \(TrendsSpan.ago(days))"
        let up: Int = strength ?? 0
        if let w = weightStep, w.good {
            let first: Date? = data.weights.map(\.0).min()
            let full: Bool = first.map { $0 <= (Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? $0) } ?? false
            let since: String = full ? "vor \(TrendsSpan.ago(days))" : "am Anfang"
            let kg = "\(TrendFmt.num(abs(w.kg)))\u{00A0}kg \(w.kg < 0 ? "weniger" : "mehr") als \(since)"
            if up >= 1 { return ("Du wirst stärker und \(w.kg < 0 ? "leichter" : "schwerer").", "\(kg), Kraft plus \(up)\u{00A0}%.") }
            return ("Du kommst deinem Ziel näher.", kg + (up <= -1 ? ", Kraft minus \(-up)\u{00A0}%." : strength == nil ? "." : ", deine Kraft bleibt."))
        }
        if up >= 1 { return ("Du wirst stärker.", "\(up)\u{00A0}% mehr Kraft als \(ago).") }
        if data.streak >= 2 { return ("\(CountWord.of(data.streak, start: true)) Wochen in Folge im Plan.", "Regelmäßigkeit bringt am meisten.") }
        if data.strengthPct != nil {
            return up <= -1 ? ("Deine Kraft macht gerade Pause.", "\(-up)\u{00A0}% weniger als \(ago).") : ("Du hältst deine Kraft.", "So stark wie \(ago).")
        }
        return ("Dein Verlauf entsteht gerade.", "Mit jedem Training wird er genauer.")
    }

    // MARK: Kacheln

    @ViewBuilder private var full: some View {
        if data.loaded { PageSay(fact: say.0, meaning: say.1) }
        weightTile
        if data.sessions >= 2 {
            HomeTileRow {
                strengthTile
                trainingTile
            }
        }
        if muscles.anyTrained {
            HomeTileRow {
                Button { openTrend(.muscles) } label: { MuscleTile(data: muscles) }.buttonStyle(TilePress())
                VStack(spacing: HomeTile.gap) {
                    volumeTile
                    ageTile
                }
            }
        } else {
            ageTile
        }
        let nights = scores(.sleep)
        if !sport.isEmpty || nights.count >= 2 {
            HomeTileRow {
                if !sport.isEmpty { sportTile }
                if nights.count >= 2 { sleepTile(nights) }
            }
        }
        let notes = TrendsNoticed.build(data: data, today: coach.today)
        if !notes.isEmpty {
            HomeSectionTitle(text: "Aufgefallen")
            RowCard(notes) { n in
                Button { openTrend(n.route) } label: {
                    LineRow(title: n.title, sub: n.sub) { if n.points.count >= 2 { MiniLine(values: n.points).frame(width: 64, height: 28) } }
                }
                .buttonStyle(.plain)
            }
        }
        more.padding(.top, 4)
    }

    private var weightTile: some View {
        Button { if data.weightNow == nil { addWeight = true } else { openTrend(.goal) } } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    if let w = data.weightNow {
                        ValueText(value: ProfileEditor.fmt(w), unit: "kg", size: 40)
                    } else {
                        Text("Dein Gewicht").font(.headline)
                    }
                    Spacer(minLength: 8)
                    if let g = data.weightGoal, data.weightNow != nil {
                        let end: Date? = WeightCurve.arrival(data.weights, goal: g)
                        Text("Ziel \(ProfileEditor.fmt(g))\u{00A0}kg" + (end.map { "\nim \(WeightCurve.month($0))" } ?? ""))
                            .font(.subheadline).foregroundStyle(Glow.sub).multilineTextAlignment(.trailing).fixedSize()
                    }
                }
                WeightCurve(all: data.weights, goal: data.weightGoal,
                            from: Calendar.current.date(byAdding: .day, value: -max(days, 30), to: Date()) ?? .distantPast)
                if data.weightNow == nil {
                    Text("Messung eintragen").font(.callout.weight(.semibold)).foregroundStyle(Glow.ink)
                }
            }
            .modifier(TileBack())
        }
        .buttonStyle(TilePress())
    }

    private var strengthTile: some View {
        let r: Int = strength ?? 0
        let text: String = r > 0 ? "+\(r)" : r < 0 ? "−\(-r)" : "±0"
        return Button { openTrend(.progress) } label: {
            ValueTile(value: strength == nil ? "–" : text, unit: strength == nil ? "" : "%", label: "Kraft") {
                if strength == nil {
                    Text("Vergleich ab der zweiten Woche").font(.footnote).foregroundStyle(Glow.sub)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                } else {
                    MiniLine(values: thin(data.strength.map(\.1))).frame(height: 40)
                }
            }
        }
        .buttonStyle(TilePress())
    }

    private func thin(_ v: [Double]) -> [Double] {
        guard v.count > 14 else { return v }
        return (0..<14).map { v[$0 * (v.count - 1) / 13] }
    }

    private var trainingTile: some View {
        let bars: [DayBars.Bar] = data.weeks.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: "", value: Double($0.element.0)) }
        return Button { openTrend(.training) } label: {
            ValueTile(value: "\(data.done)", unit: data.need > 0 ? "von \(data.need)" : "", label: data.done == 1 && data.need == 0 ? "Training" : "Trainings") {
                DayBars(bars: bars, on: bars.last?.id, height: 40)
            }
        }
        .buttonStyle(TilePress())
    }

    private var volumeTile: some View {
        let bars: [DayBars.Bar] = data.volume.map { DayBars.Bar(id: $0.id, label: "", value: $0.kg) }
        let v: (String, String) = VolumeText.parts(data.volume.last?.kg ?? 0)
        return Button { openTrend(.volume) } label: {
            ValueTile(value: v.0, unit: v.1, label: "bewegt, diese Woche") {
                // Ein einzelner Balken sagt nichts, er füllte die Kachel als weißer Block
                if bars.filter({ ($0.value ?? 0) > 0 }).count >= 2 { DayBars(bars: bars, on: bars.last?.id, height: 34) }
            }
        }
        .buttonStyle(TilePress())
    }

    private var ageTile: some View {
        Button { openTrend(.fitAge) } label: {
            ValueTile(value: fitAge.map { "\($0)" } ?? "Offen", unit: fitAge == nil ? "" : "Jahre", label: "Fitnessalter")
        }
        .buttonStyle(TilePress())
    }

    private var sportTile: some View {
        let t = SportMath.time(sport.map(\.minutes).reduce(0, +))
        // Dieselbe Sportart, die auf der Unterseite „Vor allem …“ heißt
        let top: String? = SportSum.of(sport).first?.id
        let main: String = sport.first { $0.name == top }?.sport ?? "joggen"
        return Button { openTrend(.sport) } label: {
            PictureTile(title: "Sport", sub: "\(sport.count) \(sport.count == 1 ? "Einheit" : "Einheiten"), \(t.0)\u{00A0}\(t.1)", height: 104) {
                Image(HomeTodayInfo.image(main)).resizable().scaledToFit().padding(10)
            }
        }
        .buttonStyle(TilePress())
    }

    /// Ganzer Verlauf eines Werts (nicht nur die 30 Tage aus coach.today.long), damit 3 Monate und Jahr stimmen
    private func scores(_ kind: CoachKind) -> [CoachPoint] {
        guard coach.today != nil else { return [] }
        let start: String = CoachMath.addDays(GlowrepShared.day(Date()), -(days - 1))
        return CoachHistory.shared.scores(kind).filter { $0.key >= start }.map { CoachPoint(day: $0.key, value: $0.value) }.sorted { $0.day < $1.day }
    }

    private func mean(_ p: [CoachPoint]) -> Int {
        Int((Double(p.map(\.value).reduce(0, +)) / Double(max(1, p.count))).rounded())
    }

    private func sleepTile(_ p: [CoachPoint]) -> some View {
        let last: [CoachPoint] = Array(p.suffix(7))
        return Button { openTrend(.health(.sleep)) } label: {
            ValueTile(value: "\(mean(p))", unit: "%", label: "Schlaf im Schnitt") {
                DayBars(bars: last.map { DayBars.Bar(id: $0.day, label: "", value: Double($0.value)) }, on: last.last?.day, color: ScoreTile.color(.sleep), height: 56, top: 100)
            }
        }
        .buttonStyle(TilePress())
    }

    // MARK: Zeilen darunter

    private var more: some View {
        let rows: [CoachKind] = [.recovery, .strain].filter { !scores($0).isEmpty }
        let vs = VitalsSummary.count()
        return VStack(spacing: 0) {
            if week.hasReview {
                line("Deine Woche im Rückblick", week.label, "calendar") { review = true }
                RowLine()
            }
            line("Muskelbalance", balanceText, "chart.bar") { openTrend(.balance) }
            ForEach(rows, id: \.self) { k in
                RowLine()
                Button { openTrend(.health(k)) } label: {
                    LineRow(title: k.title, sub: "Schnitt im Zeitraum", symbol: k == .recovery ? "heart" : "flame") {
                        Text("\(mean(scores(k)))\u{00A0}%").font(.body).monospacedDigit().fixedSize()
                    }
                }
                .buttonStyle(.plain)
            }
            RowLine()
            line("Körperwerte", vs.off.isEmpty ? "Gewicht, Umfänge, Ruhepuls und mehr" : "\(vs.off.prefix(2).joined(separator: " und ")) \(vs.off.count == 1 ? "weicht" : "weichen") ab", "person") { openTrend(.vitals) }
            // Ohne Gewicht steht der Weg schon oben (Knopf oder Gewichts-Kachel)
            if data.weightNow != nil, data.sessions >= 2 || !sport.isEmpty {
                RowLine()
                line("Messung eintragen", "", "plus") { addWeight = true }
            }
        }
        .padding(.horizontal, 16)
        .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
    }

    private func line(_ title: String, _ sub: String, _ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { LineRow(title: title, sub: sub, symbol: symbol) }.buttonStyle(.plain)
    }

    private var balanceText: String {
        guard balance.groups.contains(where: { $0.1 > 0 }) else { return "Sätze je Muskel und Woche" }
        if balance.early { return "Nach der ersten Woche mehr" }
        guard let low = balance.weakest(weeks: balance.weeks(30)) else { return "Gut ausgeglichen" }
        return "\(low) \(MuscleNoun.many(low) ? "kommen" : "kommt") etwas zu kurz"
    }

    // MARK: Neue Nutzer: Einladung statt Nullen

    @ViewBuilder private var empty: some View {
        PageSay(fact: "Hier wächst dein Verlauf.", meaning: data.sessions == 1 ? "Nach dem nächsten Training siehst du deine erste Kurve." : "Nach zwei Trainings siehst du deine erste Kurve.")
        ValueTile(value: "\(data.sessions)", unit: "von 2 Trainings", label: data.sessions == 1 ? "Noch eins bis zur Kraftkurve" : "Noch zwei bis zur Kraftkurve") {
            MeterBar(share: Double(data.sessions) / 2)
        }
        if data.weights.count >= 2 { weightTile }
        HomeTileRow {
            if data.weights.count < 2 {
            Button { if data.weightNow == nil { addWeight = true } else { openTrend(.goal) } } label: {
                ValueTile(value: data.weightNow.map(ProfileEditor.fmt) ?? "Offen", unit: data.weightNow == nil ? "" : "kg", label: "Dein Start") {
                    Text("Ab der zweiten Messung mit Kurve").font(.footnote).foregroundStyle(Glow.sub)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .buttonStyle(TilePress())
            }
            ageTile
        }
        Button("Messung eintragen") { addWeight = true }.buttonStyle(NowPrimaryStyle())
        Button("Zum Training") { engine.show("today") }.buttonStyle(PlainLinkStyle())
        more
    }
}

// MARK: - Aufgefallen (Jonas 2026-12-19): höchstens drei Sätze mit kleiner Kurve, Auffälliges zuerst.
// Gewicht, Kraft insgesamt und Serie stehen schon im Satz der Seite.
struct TrendsNote: Identifiable {
    let id: String
    let title: String
    let sub: String
    let points: [Double]
    let route: TrendRoute
}

@MainActor
enum TrendsNoticed {
    static func build(data: TrendsPageData, today t: CoachToday?) -> [TrendsNote] {
        var warn: [TrendsNote] = [], good: [TrendsNote] = []
        func avg(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        func fmt(_ x: Double) -> String { ProfileEditor.fmt((x * 10).rounded() / 10) }
        // Ruhepuls und HRV: letzte 4 Tage gegen die 10 Tage davor
        for key in ["rhr", "hrv"] {
            guard let v = t?.vitals.first(where: { $0.key == key }) else { continue }
            let h = v.history.map(\.v)
            guard h.count >= 8 else { continue }
            let recent = Array(h.suffix(4)), before = Array(h.dropLast(4))
            let a = avg(recent), b = avg(before)
            guard b > 0 else { continue }
            if key == "rhr" {
                let d = Int((a - b).rounded())
                if d >= 3 { warn.append(TrendsNote(id: "rhr", title: "Ruhepuls \(d) Schläge höher als sonst.", sub: "Seit ein paar Tagen. Oft steckt zu wenig Schlaf oder Stress dahinter.", points: h, route: .vitals)) }
                else if d <= -3 { good.append(TrendsNote(id: "rhr", title: "Ruhepuls \(-d) Schläge niedriger als sonst.", sub: "Ein gutes Zeichen für deine Ausdauer und Erholung.", points: h, route: .vitals)) }
            } else {
                let p = Int(((a / b - 1) * 100).rounded())
                if p <= -12 { warn.append(TrendsNote(id: "hrv", title: "HRV \(-p) % unter deinem Schnitt.", sub: "Dein Körper steht unter mehr Belastung. Plane einen leichteren Tag ein.", points: h, route: .vitals)) }
                else if p >= 12 { good.append(TrendsNote(id: "hrv", title: "HRV \(p) % über deinem Schnitt.", sub: "Du bist gerade gut erholt.", points: h, route: .vitals)) }
            }
        }
        // Stärkster Anstieg einer Übung im Zeitraum
        if let g = data.gain, g.pts.count >= 2 {
            good.append(TrendsNote(id: "gain", title: "\(g.name) \(fmt(g.kg))\u{00A0}kg mehr.", sub: "Dein stärkster Anstieg in diesem Zeitraum.", points: g.pts, route: .progress))
        }
        // Schlaf: letzte 7 Tage gegen die Wochen davor (Schlafwert)
        if let pts = t?.sleep.long, pts.count >= 14 {
            let v = pts.map { Double($0.value) }
            let a = avg(Array(v.suffix(7))), b = avg(Array(v.dropLast(7)))
            let d = Int((a - b).rounded())
            if d <= -8 { warn.append(TrendsNote(id: "sleep", title: "Du schläfst diese Woche schlechter als sonst.", sub: "Schlafwert im Schnitt \(-d) Punkte unter den Wochen davor.", points: v, route: .health(.sleep))) }
            else if d >= 8 { good.append(TrendsNote(id: "sleep", title: "Du schläfst diese Woche besser als sonst.", sub: "Schlafwert im Schnitt \(d) Punkte über den Wochen davor.", points: v, route: .health(.sleep))) }
        }
        return Array((warn + good).prefix(3))
    }
}

