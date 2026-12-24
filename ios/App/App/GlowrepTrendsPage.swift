import SwiftUI
import Charts

// MARK: - Trends-Seite (neu, Jonas 2026-12-14)
// Eine Frage: „Komme ich voran?“. Oben die Antwort als Satz mit EINEM Bild, umschaltbar zwischen
// Kraft (Kraftkurve), Rhythmus (12 Wochen als Feld-Raster) und Vergleich (damals und heute als Linien),
// als drei Karten nebeneinander zum Wischen.
// Darunter eine ruhige Liste, die in die bestehenden Detailseiten führt (GlowrepTrendsDetail.swift),
// und die neuesten Bestwerte. Neue Nutzer sehen statt Nullen eine Einladung.
// Entwurf: Projektdateien celado/trends-neu/.

struct TrendsRecord: Identifiable {
    let id: String
    let name: String
    let value: Double
    let delta: Double
    let unit: String
    let day: String
}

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
    @Published var records: [TrendsRecord] = []
    @Published var gain: (name: String, kg: Double, pts: [Double])?   // stärkster Anstieg im Zeitraum (Gewicht)
    @Published var volume: [VolumeWeek] = []         // bewegtes Gewicht der letzten 4 Wochen, die laufende zuletzt
    @Published var volumeBefore = 0.0                 // Vorwoche bis zum selben Wochentag
    @Published var loaded = false

    var strengthPct: Double? {
        guard strength.count >= 2, let last = strength.last?.1 else { return nil }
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
          var w0=addDays(monday(td),-77),cp=[];for(var i=0;i<84;i++){var dt=addDays(w0,i),act=actAny(dt),pl=(dayKeyFor(dt) in DAYS)&&!pauseOn(dt);
            cp.push(dt>td?'f':gym[dt]?'k':act?'y':pauseOn(dt)?'p':(pl&&dt<td)?'x':'');}
          var dn=0,nd=0,wk=monday(from);for(;wk<=td;wk=addDays(wk,7)){var c=weekCount(wk),need=weekNeed(wk);
            if(wk===monday(td)){var so=0;for(var j=0;j<7;j++){var q=addDays(wk,j);if(q<=td&&(dayKeyFor(q) in DAYS)&&!pauseOn(q))so++;}need=Math.min(need,Math.max(so,c));}
            dn+=Math.min(c,need);nd+=need;}
          var ws=[];for(var k=3;k>=0;k--){var a=addDays(monday(td),-7*k);ws.push([weekCount(a),weekNeed(a)]);}
          var vol=function(a,b){return trSessions(a,b).reduce(function(x,y){return x+trSess(y[1]).vol;},0);},vw=[];
          for(var q3=3;q3>=0;q3--){var vm=addDays(monday(td),-7*q3);vw.push([vm,vol(vm,addDays(vm,6))]);}
          var bw=(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}),b0=null,b1=null;
          bw.forEach(function(x){if(x.d<=from)b0=+x.kg;b1=+x.kg;});if(b0==null){var f=bw.find(function(x){return x.d>=from;});b0=f?+f.kg:null;}
          var rc=recordsList().filter(function(r){return r.date>=from&&r.date<=to&&EX[r.ex];}).sort(function(a,b){return a.date<b.date?1:-1;}).filter(function(r,i,a){return a.findIndex(function(q){return q.ex===r.ex;})===i;}).slice(0,3)
            .map(function(r){return {ex:r.ex,n:EX[r.ex].n,v:r.v,d:r.d,u:r.t==='iso'?'s':r.t==='bw'?'Wdh.':'kg',day:r.date};});
          return JSON.stringify({n:all.length,kr:kr,cp:cp,st:streak(),dn:dn,nd:nd,ws:ws,vw:vw,vb:vol(addDays(monday(td),-7),addDays(td,-7)),b0:b0,b1:b1,goal:bwGoalVal(),rc:rc,gn:gn});
        }catch(e){return '';}})(\(jsString(String(days))))
        """
        guard let s = await engine.evaluate(js), let d = s.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { loaded = true; return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        sessions = Int(n(o["n"]) ?? 0)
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
        records = (o["rc"] as? [[String: Any]] ?? []).enumerated().map { i, r in
            TrendsRecord(id: "\(r["ex"] as? String ?? "")-\(i)", name: r["n"] as? String ?? "", value: n(r["v"]) ?? 0,
                         delta: n(r["d"]) ?? 0, unit: r["u"] as? String ?? "", day: r["day"] as? String ?? "")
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
    @AppStorage("glowrep.trends.hero") private var hero = 0
    @StateObject private var data = TrendsPageData()
    @StateObject private var muscles = MuscleRecoveryData()
    @StateObject private var week = HomeWeek()          // Wochenrückblick (Sonntag/Montag), vom Home umgezogen
    @Environment(\.openTrend) private var openTrend

    private var days: Int { TrendsSpan.valid(storedDays) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Nur Sport, noch kaum Krafttraining: Liste zeigen, die Kraft-Karten weglassen
            if data.loaded && data.sessions < 2 && sport.isEmpty {
                empty
            } else {
                Picker("Zeitraum", selection: Binding(get: { days }, set: { storedDays = $0 })) {
                    ForEach(TrendsSpan.all, id: \.0) { Text($0.1).tag($0.0) }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: storedDays)
                // Aufgefallen: die größten Veränderungen als Sätze (Jonas 2026-12-19, Idee aus Apples Health-App)
                let notes = TrendsNoticed.build(data: data, today: coach.today, days: days)
                if data.sessions >= 2 && !notes.isEmpty { TrendsNoticedCard(items: notes).padding(.top, 18) }
                if data.sessions >= 2 || !data.loaded { carousel.padding(.top, 18) }
                // Nur mit Gewichten im Zeitraum: reine Körpergewicht-Pläne hätten hier lauter Nullen
                if data.volume.contains(where: { $0.kg > 0 }) {
                    VolumeCard(weeks: data.volume, before: data.volumeBefore).padding(.top, 18)
                }
                overview.padding(.top, 18)
                if !data.records.isEmpty { bests.padding(.top, 26) }
            }
        }
        .padding(.bottom, 8)
        .sheet(isPresented: $addWeight) {
            WeightEntrySheet(start: data.weightNow) { day, kg in
                Task {
                    await GlowrepHealth.shared.addManualWeight(engine, day: day, kilograms: kg)
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    await data.load(engine, days: days)
                }
            }
            .presentationDetents([.medium])
        }
        .task(id: "\(days)-\(coach.today?.updated.timeIntervalSince1970 ?? 0)") { sport = await SportStore.shared.period(days).filter { SportPrefs.shared.on($0.sport) } }
        .task(id: "\(days)-\(engine.ready)-\(engine.dataRev)") {
            if engine.ready {
                await data.load(engine, days: days); await muscles.load(engine); await week.load(engine)
                play(heroID ?? hero)     // neue Daten (z. B. anderer Zeitraum): Karte zeichnet sich neu
            }
        }
    }

    // MARK: Drei Karten nebeneinander: wischen, links und rechts schaut die Nachbarkarte heraus (Jonas 2026-12-14)

    @State private var heroID: Int?
    @State private var sport: [SportSession] = []     // Sport aus Apple Health im Zeitraum
    // Animation beim Sichtbarwerden jeder Karte (Jonas 2026-12-15): Kraftkurve zeichnet sich, Rhythmus-Felder
    // füllen sich Woche für Woche, Vergleich-Linien wachsen von damals nach heute, Wochenrückblick blendet ein.
    // Läuft jedes Mal, wenn eine Karte in die Mitte kommt oder Trends geöffnet wird. Reduce Motion: sofort fertig.
    @State private var shown: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func play(_ i: Int?) {
        guard let i else { return }
        if reduceMotion { shown.insert(i); return }
        shown.remove(i)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            shown.insert(i)
        }
    }

    private func on(_ i: Int) -> Bool { shown.contains(i) }
    @State private var addWeight = false     // Blatt „Messung eintragen“ direkt aus Trends (KI-Tester: Gewicht nur im Profil änderbar)

    private static let heroTitles = ["Kraft", "Rhythmus", "Vergleich", "Deine Woche"]

    // Sonntag und Montag steht der Wochenrückblick als erste Karte vorn (3), sonst nur Kraft, Rhythmus, Vergleich
    private var cards: [Int] { week.showReview ? [3, 0, 1, 2] : [0, 1, 2] }

    private var carousel: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(cards, id: \.self) { i in
                        heroCard(i)
                            .containerRelativeFrame(.horizontal) { w, _ in max(200, w - 64) }
                            .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 32, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $heroID)
            .frame(height: Glow.largeText ? 460 : 360)
            .padding(.horizontal, -20)          // Karten bis an den Bildschirmrand, damit die Nachbarn herausschauen
            .onAppear {
                if heroID == nil { heroID = week.showReview ? 3 : (cards.contains(hero) ? hero : 0) }
                play(heroID ?? hero)
            }
            .onDisappear { shown.removeAll() }
            .onChange(of: heroID) { _, v in
                if let v, v < 3 { hero = v }
                play(v)
            }
            .onChange(of: week.showReview) { _, on in if on { heroID = 3 } }
            .sensoryFeedback(.selection, trigger: heroID)
            HStack(spacing: 6) {
                ForEach(cards, id: \.self) { i in
                    Circle().fill((heroID ?? hero) == i ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary)).frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private func heroCard(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.heroTitles[i]).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            switch i {
            case 0: strengthHero
            case 1: rhythmHero
            case 3: reviewHero
            default: compareHero
            }
        }
        .padding(18)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func say(_ t: String) -> some View {
        Text(t).scaledFont(size: 22, weight: .bold).tracking(-0.3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Kraft

    private var strengthSentence: String {
        guard let p = data.strengthPct else { return "Deine Kraftkurve entsteht gerade." }
        let r = Int(p.rounded())
        if r >= 1 { return "Du bist \(r) % stärker als vor \(TrendsSpan.ago(days))." }
        if r <= -1 { return "\(abs(r)) % weniger Kraft als vor \(TrendsSpan.ago(days))." }
        return "Du hältst deine Kraft von vor \(TrendsSpan.ago(days))."
    }

    private var strengthHero: some View {
        Button { openTrend(.progress) } label: {
            VStack(alignment: .leading, spacing: 10) {
                say(strengthSentence)
                let pts = data.strength
                if pts.count >= 2 {
                    let lo = min(98, (pts.map(\.1).min() ?? 100) - 1), hi = max(102, (pts.map(\.1).max() ?? 100) + 1)
                    Chart {
                        RuleMark(y: .value("Start", 100))
                            .foregroundStyle(Color.secondary.opacity(0.5))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                            // weicher Verlauf unter der Linie statt grauer Fläche bis zum Boden (Jonas 2026-12-15)
                            AreaMark(x: .value("Tag", p.0), yStart: .value("Basis", lo), yEnd: .value("Kraft", p.1))
                                .interpolationMethod(.monotone)
                                .foregroundStyle(LinearGradient(colors: [Glow.ink.opacity(0.14), Glow.ink.opacity(0)], startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("Tag", p.0), y: .value("Kraft", p.1))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                                .foregroundStyle(Glow.ink)
                        }
                        if let last = pts.last {
                            PointMark(x: .value("Tag", last.0), y: .value("Kraft", last.1))
                                .symbolSize(70).foregroundStyle(Glow.ink)
                        }
                    }
                    .chartYScale(domain: lo...hi)
                    .chartYAxis(.hidden)
                    .chartXAxis(.hidden)
                    .mask(alignment: .leading) {
                        GeometryReader { g in
                            Rectangle().frame(width: on(0) ? g.size.width + 8 : 0)
                                .animation(reduceMotion ? nil : .easeInOut(duration: 1.1), value: on(0))
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .accessibilityHidden(true)
                    HStack {
                        Text(TrendFmt.short(GlowrepShared.day(pts.first!.0)))
                        Spacer()
                        Text("Heute")
                    }
                    .font(.caption2).foregroundStyle(.tertiary)
                }
                Text("Gestrichelt: dein Stand vor \(TrendsSpan.ago(days)).")
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
    }

    // MARK: Rhythmus

    private static let numberWords = ["", "Eine", "Zwei", "Drei", "Vier", "Fünf", "Sechs", "Sieben", "Acht", "Neun", "Zehn", "Elf", "Zwölf"]

    private var rhythmSentence: String {
        let s = data.streak
        if s >= 2 { return "\(s < Self.numberWords.count ? Self.numberWords[s] : "\(s)") Wochen in Folge nach Plan trainiert." }
        if s == 1 { return "Diese Woche läuft nach Plan." }
        if data.need > 0 { return "\(data.done) von \(data.need) geplanten Trainings geschafft." }
        return "Jede Spalte ist eine Woche."
    }

    private var rhythmHero: some View {
        Button { openTrend(.training) } label: {
            VStack(alignment: .leading, spacing: 14) {
                say(rhythmSentence)
                let cells = data.carpet
                if cells.count == 84 {
                    HStack(spacing: 4) {
                        ForEach(0..<12, id: \.self) { w in
                            VStack(spacing: 4) {
                                ForEach(0..<7, id: \.self) { d in
                                    cell(cells[w * 7 + d])
                                        .scaleEffect(on(1) ? 1 : 0.4)
                                        .opacity(on(1) ? 1 : 0)
                                        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.3).delay(Double(w) * 0.05 + Double(d) * 0.015), value: on(1))
                                }
                            }
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .accessibilityHidden(true)
                }
                if let st = loadStatus {
                    Text(st).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 16) {
                    legend("Training") { RoundedRectangle(cornerRadius: 3).fill(Glow.ink) }
                    legend("Sportart") { RoundedRectangle(cornerRadius: 3).fill(Glow.ink.opacity(0.35)) }
                    legend("ausgelassen") { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.secondary, lineWidth: 1.5) }
                }
            }
            .padding(.top, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePress())
    }

    // Belastungs-Korridor aus „Dein Rhythmus“ (früher Home): 7-Tage-Last im Bereich deiner 4-Wochen-Last
    private var loadStatus: String? {
        if coach.today?.pause != nil { return "Pause: dein Rhythmus ruht, die Serie bleibt." }
        guard let last = coach.today?.path.last else { return nil }
        switch last.state {
        case 1: return "Belastung höher als gewohnt. Ein ruhiger Tag hält dich im Rhythmus."
        case -1: return "Belastung unter deinem gewohnten Bereich. Du hast Luft nach oben."
        default: return "Belastung im gewohnten Bereich."
        }
    }

    @ViewBuilder private func cell(_ c: String) -> some View {
        let r = RoundedRectangle(cornerRadius: 4, style: .continuous)
        switch c {
        case "k": r.fill(Glow.ink).aspectRatio(1, contentMode: .fit)
        case "y": r.fill(Glow.ink.opacity(0.35)).aspectRatio(1, contentMode: .fit)
        case "x": r.strokeBorder(Color.secondary.opacity(0.8), lineWidth: 1.5).aspectRatio(1, contentMode: .fit)
        case "p": r.fill(Glow.ink.opacity(0.12)).overlay(Image(systemName: "pause.fill").font(.system(size: 6, weight: .bold)).foregroundStyle(.secondary).accessibilityHidden(true)).aspectRatio(1, contentMode: .fit)
        case "f": r.fill(Color.clear).aspectRatio(1, contentMode: .fit)
        default: r.fill(Color(uiColor: .tertiarySystemFill)).aspectRatio(1, contentMode: .fit)
        }
    }

    private func legend<S: View>(_ t: String, @ViewBuilder _ shape: () -> S) -> some View {
        HStack(spacing: 6) {
            shape().frame(width: 10, height: 10)
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Vergleich: damals und heute als Linien

    private struct Slope: Identifiable {
        let id: String
        let name: String
        let from: String
        let to: String
        let change: Double      // relative Änderung, steuert die Neigung
        let color: Color
    }

    /// Ganzer Verlauf eines Werts (nicht nur die 30 Tage aus coach.today.long), damit 3 Monate und Jahr stimmen
    private func history(_ kind: CoachKind) -> [CoachPoint] {
        guard coach.today != nil else { return [] }
        return CoachHistory.shared.scores(kind).map { CoachPoint(day: $0.key, value: $0.value) }.sorted { $0.day < $1.day }
    }

    private func healthAvg(_ kind: CoachKind, first: Bool) -> Double? {
        let all = history(kind)
        guard !all.isEmpty else { return nil }
        let today = GlowrepShared.day(Date())
        let start = CoachMath.addDays(today, -(days - 1))
        let pts = all.filter { $0.day >= start }
        guard pts.count >= 4 else { return nil }
        let k = max(2, min(7, pts.count / 3))
        let part = first ? Array(pts.prefix(k)) : Array(pts.suffix(k))
        return Double(part.map(\.value).reduce(0, +)) / Double(part.count)
    }

    private var slopes: [Slope] {
        var out: [Slope] = []
        if let p = data.strengthPct {
            out.append(Slope(id: "kraft", name: "Kraft", from: "100", to: "\(Int((100 + p).rounded()))", change: p / 100, color: Glow.ink))
        }
        if let a = data.weightStart, let b = data.weightNow, a > 0 {
            out.append(Slope(id: "kg", name: "Gewicht", from: "\(ProfileEditor.fmt(a)) kg", to: "\(ProfileEditor.fmt(b)) kg", change: (b - a) / a * 4, color: Glow.ink))
        }
        if let a = healthAvg(.recovery, first: true), let b = healthAvg(.recovery, first: false) {
            out.append(Slope(id: "rec", name: "Erholung", from: "\(Int(a.rounded()))", to: "\(Int(b.rounded()))", change: (b - a) / 100,
                             color: CoachColors.colors(.recovery, nil).last ?? .green))
        }
        return out
    }

    private var compareSentence: String {
        let s = slopes
        if s.isEmpty { return "Für den Vergleich fehlen noch Messwerte." }
        let good = s.filter { $0.id == "kg" ? weightGood($0.change) : $0.change > 0.005 }.count
        if good == s.count { return s.count == 1 ? "Seit \(sinceWord) geht es in die richtige Richtung." : "Seit \(sinceWord) zeigt alles in die richtige Richtung." }
        if good == 0 { return "Seit \(sinceWord) ist noch nichts in Bewegung." }
        return "Seit \(sinceWord): \(good) von \(s.count) Werten in die richtige Richtung."
    }

    private var sinceWord: String {
        switch days { case 7: return "einer Woche"; case 90: return "drei Monaten"; case 365: return "einem Jahr"; default: return "einem Monat" }
    }

    // Gewicht: richtig ist die Richtung zum Ziel
    private func weightGood(_ change: Double) -> Bool {
        guard let g = data.weightGoal, let a = data.weightStart else { return false }
        return g < a ? change < -0.002 : g > a ? change > 0.002 : abs(change) < 0.01
    }

    private var compareHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            say(compareSentence)
            let s = slopes
            if !s.isEmpty {
                GeometryReader { g in
                    let lane = g.size.height / CGFloat(s.count)
                    let x0: CGFloat = 74, x1 = g.size.width - 100
                    ZStack(alignment: .topLeading) {
                        Path { p in p.move(to: CGPoint(x: x0, y: 0)); p.addLine(to: CGPoint(x: x0, y: g.size.height)) }
                            .stroke(Color(uiColor: .separator), lineWidth: 1)
                        Path { p in p.move(to: CGPoint(x: x1, y: 0)); p.addLine(to: CGPoint(x: x1, y: g.size.height)) }
                            .stroke(Color(uiColor: .separator), lineWidth: 1)
                        ForEach(Array(s.enumerated()), id: \.element.id) { i, l in
                            let mid = lane * (CGFloat(i) + 0.5)
                            let tilt = max(-lane * 0.38, min(lane * 0.38, CGFloat(l.change) * lane * 4))
                            let y0 = mid + tilt, y1 = mid - tilt
                            let delay = Double(i) * 0.15
                            Path { p in p.move(to: CGPoint(x: x0, y: y0)); p.addLine(to: CGPoint(x: x1, y: y1)) }
                                .trim(from: 0, to: on(2) ? 1 : 0)
                                .stroke(l.color, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.8).delay(delay), value: on(2))
                            Circle().strokeBorder(l.color, lineWidth: 2).background(Circle().fill(Glow.bg))
                                .frame(width: 9, height: 9).position(x: x0, y: y0)
                            Circle().fill(l.color).frame(width: 10, height: 10)
                                .scaleEffect(on(2) ? 1 : 0.01)
                                .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.4).delay(delay + 0.75), value: on(2))
                                .position(x: x1, y: y1)
                            Text(l.from).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                                .frame(width: x0 - 12, alignment: .trailing).position(x: (x0 - 12) / 2, y: y0)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(l.to).font(.headline).monospacedDigit()
                                Text(l.name).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: g.size.width - x1 - 12, alignment: .leading)
                            .opacity(on(2) ? 1 : 0)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.3).delay(delay + 0.8), value: on(2))
                            .position(x: x1 + 12 + (g.size.width - x1 - 12) / 2, y: y1 + 6)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(s.map { "\($0.name) von \($0.from) auf \($0.to)" }.joined(separator: ", "))
                HStack {
                    Text("vor \(sinceWord)").frame(width: 130, alignment: .leading)
                    Spacer()
                    Text("heute").frame(width: 100, alignment: .leading)
                }
                .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Trainiere ein paar Mal und trag dein Gewicht ein, dann erscheinen hier Kraft, Gewicht und Erholung im Vergleich.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if data.weightNow == nil {
                    Button("Gewicht eintragen") { addWeight = true }
                        .glowStyle(prominent: false)
                }
                Spacer()
            }
        }
        .padding(.top, 6)
    }

    // MARK: Wochenrückblick (Sonntag und Montag), vom Home umgezogen

    private func pct(_ a: Double, _ b: Double) -> Int? { b > 0 ? Int(((a / b - 1) * 100).rounded()) : nil }

    private var reviewSentence: String {
        if week.streak >= 2 { return "\(week.streak) Wochen in Folge im Plan." }
        if week.cur.t >= week.perWeek { return "Alle Trainings der Woche geschafft." }
        return "\(week.cur.t) von \(week.perWeek) Trainings. Jede Woche ist ein neuer Anfang."
    }

    private var reviewHero: some View {
        let base: (t: Double, s: Double, v: Double) = week.avg4 ?? (t: Double(week.prev.t), s: Double(week.prev.s), v: week.prev.v)
        let t = coach.today
        func avg(_ pts: [CoachPoint], _ from: String) -> Int? {
            let to = CoachMath.addDays(from, 7)
            let v = pts.filter { $0.day >= from && $0.day < to }.map(\.value)
            return v.isEmpty ? nil : Int((Double(v.reduce(0, +)) / Double(v.count)).rounded())
        }
        let sl = t.flatMap { avg($0.sleep.long, week.reviewWeek) }, rc = t.flatMap { avg($0.recovery.long, week.reviewWeek) }
        return VStack(alignment: .leading, spacing: 12) {
            say(reviewSentence)
            Text(week.label).font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                reviewTile("\(week.cur.t)", "Trainings", pct(Double(week.cur.t), base.t)).rise(on(3), 0, reduceMotion)
                reviewTile("\(week.cur.s)", "Sätze", pct(Double(week.cur.s), base.s)).rise(on(3), 1, reduceMotion)
                reviewTile(TrendsBoard.fmt("vol", week.cur.v), "Volumen", pct(week.cur.v, base.v)).rise(on(3), 2, reduceMotion)
            }
            if sl != nil || rc != nil {
                HStack(spacing: 8) {
                    if let sl { reviewTile("Ø \(sl)", "Schlaf", nil).rise(on(3), 3, reduceMotion) }
                    if let rc { reviewTile("Ø \(rc)", "Erholung", nil).rise(on(3), 4, reduceMotion) }
                }
            }
            if let top = week.top {
                Text("Größter Sprung: \(top.0) +\(ProfileEditor.fmt(top.1)) \(top.2)").font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Text(week.avg4 != nil ? "Verglichen mit deinem Schnitt der letzten 4 Wochen" : "Verglichen mit der Vorwoche")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.top, 6)
    }

    private func reviewTile(_ v: String, _ l: String, _ d: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                Text(l).font(.caption).foregroundStyle(.secondary)
                if let d, abs(d) >= 1 {
                    Text("\(d > 0 ? "+" : "−")\(abs(d)) %").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Liste unter dem Bild

    private func row<T: View>(_ title: String, _ sub: String?, _ route: TrendRoute, @ViewBuilder trailing: () -> T) -> some View {
        Button { openTrend(route) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                    if let sub { Text(sub).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 8)
                trailing()
                Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 13).padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var healthAverages: [(CoachKind, Int)] {
        guard coach.today != nil else { return [] }
        let start = CoachMath.addDays(GlowrepShared.day(Date()), -(days - 1))
        return CoachKind.allCases.compactMap { k in
            let pts = history(k).filter { $0.day >= start }
            guard !pts.isEmpty else { return nil }
            return (k, Int((Double(pts.map(\.value).reduce(0, +)) / Double(pts.count)).rounded()))
        }
    }

    private var overview: some View {
        VStack(spacing: 0) {
            row("Regelmäßigkeit", data.need > 0 ? "\(data.done) von \(data.need) geplanten Trainings" : "Trainings im Zeitraum", .training) {
                weekBars
            }
            if !sport.isEmpty {
                Divider().padding(.leading, 16)
                let t = SportMath.time(sport.map(\.minutes).reduce(0, +))
                row("Sport", SportSum.line(sport), .sport) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(t.0).font(.headline).monospacedDigit()
                        Text(t.1).font(.footnote).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                }
            }
            Divider().padding(.leading, 16)
            weightRow
            let h = healthAverages
            if !h.isEmpty {
                Divider().padding(.leading, 16)
                // Gesundheit: Schlaf, Erholung, Belastung als eigene Felder, jedes öffnet seine Seite (vorher öffnete alles Erholung)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Gesundheit").font(.body.weight(.semibold))
                        Spacer()
                        Text("Schnitt im Zeitraum").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    HStack(spacing: 8) {
                        ForEach(h, id: \.0) { item in
                            let k = item.0, v = item.1
                            Button { openTrend(.health(k)) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(v)").font(.title3.weight(.bold)).monospacedDigit()
                                    HStack(spacing: 4) {
                                        Circle().fill(CoachColors.colors(k, nil).last ?? .gray).frame(width: 7, height: 7)
                                        Text(k.title).font(.caption).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 10).padding(.horizontal, 12)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(TilePress())
                            .accessibilityLabel("\(k.title) \(v), Verlauf öffnen")
                        }
                    }
                }
                .padding(.vertical, 13).padding(.horizontal, 16)
            }
            // Körperwerte: letzter Wert je Messung aus dem Verlauf (nachts gab es „heute“ nur die HRV, Jonas 2026-12-15)
            let vs = VitalsSummary.count()
            if vs.all > 0 {
                Divider().padding(.leading, 16)
                row("Körperwerte", vs.off.isEmpty ? "Ruhepuls, HRV, Atmung und mehr" : "\(vs.off.prefix(2).joined(separator: " und ")) \(vs.off.count == 1 ? "weicht" : "weichen") ab", .vitals) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(vs.ok)").font(.headline).monospacedDigit()
                        Text("von \(vs.all) normal").font(.footnote).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    }
                }
            }
            // Fitnessalter (Jonas 2026-12-19): eigene Seite, hier nur der Wert der Woche
            Divider().padding(.leading, 16)
            row("Fitnessalter", "Schätzung aus Ausdauer, Schlaf, Kraft und mehr", .fitAge) {
                if let v = FitAgeModel.current {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(v)").font(.headline).monospacedDigit()
                        Text("Jahre").font(.footnote).foregroundStyle(.secondary).fixedSize()
                    }
                }
            }
            if muscles.anyTrained {
                Divider().padding(.leading, 16)
                let ready = muscles.groups.filter { $0.level == .ready }.count
                row("Muskeln", musclesSub, .muscles) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(ready)").font(.headline).monospacedDigit()
                        Text("von \(muscles.groups.count) bereit").font(.footnote).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    }
                }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // Satz passt zur Zahl: wenige bereit -> die bereiten nennen, sonst die, die sich noch erholen (mit „weitere“)
    private var musclesSub: String {
        let g = muscles.groups
        let ready = g.filter { $0.level == .ready }.map(\.name)
        let busy = g.filter { $0.level != .ready }.sorted { $0.pct < $1.pct }.map(\.name)
        if busy.isEmpty { return "Alle Muskeln sind erholt" }
        if ready.isEmpty { return "Alle Muskeln erholen sich noch" }
        if ready.count <= 2 { return "Bereit: \(ready.joined(separator: " und "))" }
        if busy.count <= 2 { return "\(busy.joined(separator: " und ")) \(busy.count == 1 ? "erholt" : "erholen") sich noch" }
        return "\(busy[0]), \(busy[1]) und \(busy.count - 2) weitere erholen sich noch"
    }

    // Körpergewicht: mit Wert öffnet die Zeile „Ziel & Gewicht“, ohne Wert gleich das Eintragen
    @ViewBuilder private var weightRow: some View {
        if let w = data.weightNow {
            row("Körpergewicht", weightSub, .goal) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(ProfileEditor.fmt(w)).font(.headline).monospacedDigit()
                    Text("kg").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } else {
            Button { addWeight = true } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Körpergewicht").font(.body.weight(.semibold))
                        Text("Noch kein Gewicht eingetragen").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Text("Eintragen").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                }
                .padding(.vertical, 13).padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var weightSub: String? {
        guard let w = data.weightNow, let g = data.weightGoal else { return nil }
        let d = abs(w - g)
        if d < 0.3 { return "Ziel \(ProfileEditor.fmt(g)) kg erreicht" }
        return "noch \(ProfileEditor.fmt((d * 10).rounded() / 10)) kg bis \(ProfileEditor.fmt(g)) kg"
    }

    private var weekBars: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(data.weeks.enumerated()), id: \.offset) { _, w in
                let need = max(1, w.1)
                let f = min(1, CGFloat(w.0) / CGFloat(need))
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(w.0 >= w.1 && w.1 > 0 ? Glow.ink : Color.secondary.opacity(0.45))
                    .frame(width: 9, height: max(3, 26 * f))
            }
        }
        .frame(height: 26, alignment: .bottom)
        .accessibilityHidden(true)
    }

    // MARK: Neue Bestwerte

    private var bests: some View {
        VStack(alignment: .leading, spacing: 10) {
            HomeSectionTitle(text: "Neue Bestwerte")
            VStack(spacing: 0) {
                ForEach(data.records) { r in
                    row(r.name, "am \(TrendFmt.date(r.day, "d. MMMM"))", .progress) {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(ProfileEditor.fmt(r.value)) \(r.unit)").font(.subheadline.weight(.bold)).monospacedDigit()
                            Text("+\(ProfileEditor.fmt(r.delta)) \(r.unit)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    Divider().padding(.leading, 16)
                }
                row("Alle Übungen", "Verlauf jeder Übung", .progress) { EmptyView() }
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    // MARK: Neue Nutzer: Einladung statt Nullen

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            say(data.sessions == 1 ? "Noch ein Training, dann siehst du deinen ersten Trend." : "Nach zwei Trainings siehst du hier deinen ersten Trend.")
            Canvas { ctx, size in
                var p = Path()
                let n = 6
                for i in 0..<n {
                    let x = size.width * CGFloat(i) / CGFloat(n - 1)
                    let y = size.height * (0.85 - 0.5 * pow(CGFloat(i) / CGFloat(n - 1), 1.1))
                    i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
                }
                ctx.stroke(p, with: .color(.secondary.opacity(0.6)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]))
            }
            .frame(height: 90)
            .accessibilityHidden(true)
            Text("Hier siehst du dann, wie deine Kraft wächst, wie regelmäßig du trainierst und wie sich dein Gewicht entwickelt.")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Zum Training") { engine.show("today") }
                .glowStyle(prominent: true)
                .controlSize(.large)
                .padding(.top, 4)
            // Liste schon jetzt: nach dem ersten Training ist die Muskel-Erholung hier zu finden (KI-Tester)
            overview.padding(.top, 14)
        }
        .padding(.top, 14)
    }
}

// Wochenrückblick-Kacheln: von unten einblenden, nacheinander
private extension View {
    func rise(_ on: Bool, _ i: Int, _ reduce: Bool) -> some View {
        self.opacity(on ? 1 : 0)
            .offset(y: on ? 0 : 12)
            .animation(reduce ? nil : .spring(duration: 0.5, bounce: 0.25).delay(Double(i) * 0.08), value: on)
    }
}


// MARK: - Aufgefallen (Jonas 2026-12-19): höchstens drei Sätze mit kleiner Kurve, Warnungen zuerst
struct TrendsNote: Identifiable {
    let id: String
    let title: String
    let sub: String
    let points: [Double]
    let tone: Int          // 1 gut, 0 neutral, -1 aufpassen
    let route: TrendRoute
}

@MainActor
enum TrendsNoticed {
    static func build(data: TrendsPageData, today t: CoachToday?, days: Int) -> [TrendsNote] {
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
                if d >= 3 { warn.append(TrendsNote(id: "rhr", title: "Ruhepuls \(d) Schläge höher als sonst.", sub: "Seit ein paar Tagen. Oft zu wenig Schlaf, Stress oder ein Infekt.", points: h, tone: -1, route: .vitals)) }
                else if d <= -3 { good.append(TrendsNote(id: "rhr", title: "Ruhepuls \(-d) Schläge niedriger als sonst.", sub: "Ein gutes Zeichen für deine Ausdauer und Erholung.", points: h, tone: 1, route: .vitals)) }
            } else {
                let p = Int(((a / b - 1) * 100).rounded())
                if p <= -12 { warn.append(TrendsNote(id: "hrv", title: "HRV \(-p) % unter deinem Schnitt.", sub: "Dein Körper steht unter mehr Belastung. Plane einen leichteren Tag ein.", points: h, tone: -1, route: .vitals)) }
                else if p >= 12 { good.append(TrendsNote(id: "hrv", title: "HRV \(p) % über deinem Schnitt.", sub: "Du bist gerade gut erholt.", points: h, tone: 1, route: .vitals)) }
            }
        }
        // Kraft: stärkster Anstieg einer Übung im Zeitraum
        if let g = data.gain, g.pts.count >= 2 {
            good.insert(TrendsNote(id: "gain", title: "\(g.name) \(fmt(g.kg)) kg mehr als vor \(TrendsSpan.ago(days)).",
                                   sub: "Dein stärkster Anstieg in diesem Zeitraum.", points: g.pts, tone: 1, route: .progress), at: 0)
        }
        // Schlaf: letzte 7 Tage gegen die Wochen davor (Schlafwert)
        if let pts = t?.sleep.long, pts.count >= 14 {
            let v = pts.map { Double($0.value) }
            let a = avg(Array(v.suffix(7))), b = avg(Array(v.dropLast(7)))
            let d = Int((a - b).rounded())
            if d <= -8 { warn.append(TrendsNote(id: "sleep", title: "Du schläfst diese Woche schlechter als sonst.", sub: "Schlafwert im Schnitt \(-d) Punkte unter den Wochen davor.", points: v, tone: -1, route: .health(.sleep))) }
            else if d >= 8 { good.append(TrendsNote(id: "sleep", title: "Du schläfst diese Woche besser als sonst.", sub: "Schlafwert im Schnitt \(d) Punkte über den Wochen davor.", points: v, tone: 1, route: .health(.sleep))) }
        }
        // Gewicht: Veränderung im Zeitraum, in Richtung Ziel gut
        if let s = data.weightStart, let n = data.weightNow, abs(n - s) >= 0.5 {
            let toward = data.weightGoal.map { abs($0 - n) < abs($0 - s) } ?? false
            let title = "\(fmt(abs(n - s))) kg \(n < s ? "weniger" : "mehr") als vor \(TrendsSpan.ago(days))."
            let note = TrendsNote(id: "bw", title: title, sub: toward ? "Du kommst deinem Zielgewicht näher." : "Weg von deinem Zielgewicht, behalte es im Blick.",
                                  points: [s, n], tone: toward ? 1 : 0, route: .goal)
            if toward { good.append(note) } else { warn.append(note) }
        }
        // Regelmäßigkeit
        if data.streak >= 3 {
            good.append(TrendsNote(id: "streak", title: "\(data.streak) Wochen am Stück im Plan.", sub: "Regelmäßigkeit bringt am meisten.", points: [], tone: 1, route: .training))
        }
        return Array((warn + good).prefix(3))
    }
}

struct TrendsNoticedCard: View {
    let items: [TrendsNote]
    @Environment(\.openTrend) private var openTrend

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Aufgefallen").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 2)
            ForEach(Array(items.enumerated()), id: \.element.id) { i, n in
                if i > 0 { Divider().padding(.leading, 16) }
                Button { openTrend(n.route) } label: {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(n.title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                            Text(n.sub).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        if n.points.count >= 2 {
                            NoticedSpark(points: n.points)
                                .stroke(color(n.tone), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                .frame(width: 64, height: 26)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.vertical, 12).padding(.horizontal, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.bottom, 2)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func color(_ tone: Int) -> Color { tone > 0 ? .green : tone < 0 ? .orange : Glow.onSoft }
}

struct NoticedSpark: Shape {
    let points: [Double]
    func path(in r: CGRect) -> Path {
        var p = Path()
        guard points.count >= 2, let lo = points.min(), let hi = points.max() else { return p }
        let span = max(hi - lo, 0.0001)
        for (i, v) in points.enumerated() {
            let pt = CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(points.count - 1),
                             y: r.maxY - 2 - (r.height - 4) * CGFloat((v - lo) / span))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }
}
