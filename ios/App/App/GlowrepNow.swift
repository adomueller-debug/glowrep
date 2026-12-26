import CoreLocation
import SwiftUI
import UserNotifications
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Home „Jetzt dran“ (Jonas 2026-12-15)
// Home zeigt immer nur die eine Sache, die jetzt dran ist: ein Satz wie von einem Coach, ein Knopf,
// darunter die Kacheln aus GlowrepHomeTiles.swift (Jonas 2026-12-24).
// Vorrang: Pause > Training läuft > Im Studio > Belohnung > Woche geschafft > Sport geschafft > Bewegung erkannt
//          > Abend/Nacht > Supplemente > müde Muskeln nach einer Tour > Training heute > Sportart > Ruhetag.
// Spec: docs/superpowers/specs/2026-12-15-home-jetzt-dran-design.md

enum NowKind: String {
    case pause, live, gym, place, reward, done, week, walk, sport, sleepAsk, bed, night, training, tour, sportAsk, open, act, rest, phase, back, flow
}

struct NowMoment: Equatable {
    var kind: NowKind
    var label: String
    var lead: String           // kurzer erster Satz (schwarz)
    var rest: String           // Rest (grau)
    var meta: String? = nil
    var action: String? = nil
    var secondary: String? = nil
    var chips: [String] = []
    var tour: TourHint? = nil  // Vorschlag nach einer Tour (eigene Knöpfe, GlowrepTour.swift)
    var sport: SportSession? = nil   // aufgezeichnete Einheit: der Knopf öffnet sie
    var links: [String] = []   // leise Antworten unter dem Knopf (Studio-Frage: „Nein“, „Hier wohne ich“)
    var night = false
    var step: NowStep? = nil   // Reihenfolge des Tages: was der Knopf tut
    var asks: Bool { [.place, .sleepAsk, .sportAsk].contains(kind) }   // Frage: kein „Warum?“, keine KI-Fassung
    var key: String { kind.rawValue + "|" + lead + "|" + rest }
}

// Knopf zum Moment „flow“: Sport abhaken, Training starten, kurze Fassung starten, Reha öffnen
// mini: „Nur 10 Minuten“ ansehen, more: danach noch eine Übung (GlowrepMini.swift)
enum NowStep: Equatable { case tick(FlowItem), start, short, reha, mini, more }

struct NowWeg: Equatable {
    var frac: Double
    var value: Double          // große Zahl der Ziel-Kachel
    var digits = 0
    var unit: String
    var sub: String            // Zeile darunter, z. B. „Ziel 78 kg“
    var weight = false         // Gewichtsziel (sonst Kraft in Prozent oder Woche)
    var down = false           // Abnehmen: die Kurve fällt zum Ziel, Aufbau: sie steigt (Jonas 2026-12-15)
    var kurs: Int? = nil       // gegenüber dem Zielkurs: 1 voraus, 0 im Plan, -1 leicht hinterher
    var ahead = 0              // ganze Wochen voraus (ab 2)

    var kursText: String? {
        switch kurs {
        case .some(1): return ahead >= 2 ? "\(ahead) Wochen voraus" : "Voraus"
        case .some(0): return "Im Plan"
        case .some(-1): return "Leicht hinterher"
        default: return nil
        }
    }
}

struct NowBest: Equatable {
    var name: String
    var value: Double
    var unit: String
    var delta: Double
    var start: Double? = nil   // erster Wert dieser Übung (Balken Start → bisher → jetzt)
}

struct NowSession: Equatable {
    var sid: String
    var title: String
    var minutes: Int
    var sets: Int
    var volume: Double
    var best: NowBest?
    var mini = false             // „Nur 10 Minuten“
    var ease = false             // wegen schwacher Tagesform leichter
    var more = false             // direkt danach: noch eine Übung möglich
    var past: [Double] = []      // Minuten der letzten Male mit demselben Training, das heutige zuletzt
}

// Was der eingeklappte Kopf beim Scrollen zeigt: Name des Moments
struct NowTop: Equatable {
    var kind: NowKind
    var label: String
    var night: Bool
}

// Eine Zeile im Faden „Dein Tag“
struct NowDayRow: Identifiable, Equatable {
    let id: String
    var time: String?          // nil: keine feste Uhrzeit
    var title: String
    var sub: String?
    var symbol: String
    var done: Bool
    var current: Bool
}

// MARK: - Zustand: Weg, heutiges Training, schon gesehene Momente

@MainActor
final class NowState: ObservableObject {
    @Published var weg: NowWeg?
    @Published var weekLine: String?         // „Woche 4 von 12“ unter dem Datum
    @Published var session: NowSession?
    @Published var weekKg: Double?
    @Published var goal = ""
    @Published var whyNight = false        // „Warum?“ zum Abendsatz: zuerst die Schlaf-Tipps
    @Published var wegWhy: String?            // Einordnung fürs „Warum?“: Gewicht im 7-Tage-Schnitt und was fürs Ziel passt
    @Published private(set) var seen: [String]

    private static let seenKey = "glowrep.now.seen"
    static let planKey = "glowrep.now.plan"      // Spiegel fürs Studio im Hintergrund: Tag, Titel, gestartet
    static let walksKey = "glowrep.now.walks"    // erkannte Bewegung: Startzeit → „Spaziergang“, „Mit Hund“, „Rad“

    init() { seen = UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? [] }

    func isSeen(_ id: String) -> Bool { seen.contains(id) }

    func ack(_ id: String) {
        guard !seen.contains(id) else { return }
        seen = Array((seen + [id]).suffix(80))
        UserDefaults.standard.set(seen, forKey: Self.seenKey)
    }

    func load(_ engine: GlowrepEngine) async {
        let expr = """
        (function(){var td=today(),wk=monday(td),bw=(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}),before=null;
          bw.forEach(function(x){if(x.d<wk)before=x.kg;});
          var bs=num(S.profile.bwStart),bn=bwNow(),bg=bwGoalVal(),pl=S.profile.plan||{},wi=weekInfo(td),o=overall(),fin=null;
          Object.keys(S.sessions).forEach(function(id){var s=S.sessions[id];if(s&&s.date===td&&s.finished&&(!fin||s.finished>S.sessions[fin].finished))fin=id;});
          var ses=null;
          if(fin){var s=S.sessions[fin],st=trSess(s),rec=recordsList().filter(function(r){return r.date===td;}).sort(function(a,b){return b.d-a.d;})[0];
            ses={sid:fin,title:(s.day&&DAYS[s.day]?dayName(s.day,s.date):'Training')+(s.mini?', kurz':''),mini:!!s.mini,ease:!!(dayAdj(td)||{}).ease,more:GW_MINI.canMore(fin),past:sessionsSorted().filter(function(x){return x[1].day===s.day&&x[1].date<=td;}).map(function(x){return trSess(x[1]).min||0;}).filter(function(v){return v>0;}).slice(-4),min:Math.round(st.min||0),sets:st.sets||0,vol:st.vol||0,
              best:rec?{n:EX[rec.ex]?EX[rec.ex].n:rec.ex,v:rec.v,d:rec.d,u:rec.t==='iso'?'s':rec.t==='bw'?'Wdh.':'kg',s:(function(){try{var b0=baselineOf(rec.ex),m=b0?metricOf(b0,rec.t):null;if(m==null){var h=exHistory(rec.ex);m=h.length?metricOf(h[0].best,rec.t):null;}return m;}catch(e){return null;}})()}:null};}
          // Gewicht geglättet (Gemini-Abgleich): Mittel der letzten 7 Tage bis zur letzten Messung, dazu der Schnitt 14 Tage davor
          var lastD=bw.length?bw[bw.length-1].d:null;
          function avgTo(e){var f=addDays(e,-6),xs=bw.filter(function(x){return x.d>=f&&x.d<=e&&num(x.kg)!=null;});return xs.length?[xs.reduce(function(a,x){return a+num(x.kg);},0)/xs.length,xs.length]:null;}
          var a7=lastD?avgTo(lastD):null,a7p=lastD?avgTo(addDays(lastD,-14)):null;
          var el=pl.date?Math.max(0,Math.round((parseISO(td)-parseISO(pl.date))/864e5)):null;
          var nf=Object.keys(S.sessions).filter(function(id){return S.sessions[id]&&S.sessions[id].finished;}).length;
          return {a7:a7?a7[0]:null,n7:a7?a7[1]:0,a7p:a7p?a7p[0]:null,el:el,nf:nf,bs:bs,bn:bn,bg:bg,span:+(pl.span||13),goal:pl.goal||'',w:(function(){var g=goalWeek(td);return g.pre?null:g.w;})(),pct:o.pct,ses:ses,
            wkKg:(before!=null&&bn!=null)?bn-before:null};})()
        """
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        goal = o["goal"] as? String ?? ""
        weekKg = n(o["wkKg"])
        let span = max(1, Int(n(o["span"]) ?? 13)), w = n(o["w"]).map { Int($0) }
        weekLine = w.flatMap { $0 <= span ? "Woche \($0) von \(span)" : nil }
        // Kurs: wo du nach der verstrichenen Zeit stehen solltest (Plan-Start bis Ende der Wochen), ab der zweiten Woche
        func kurs(_ f: Double) -> (Int?, Int) {
            guard let el = n(o["el"]), el >= 7, f < 1 else { return (nil, 0) }
            let exp = min(1, el / Double(span * 7)), d = f - exp
            let weeks = Int((d * Double(span)).rounded(.down))
            return (d >= 0.06 ? 1 : d <= -0.1 ? -1 : 0, weeks)
        }
        wegWhy = nil
        if let bs = n(o["bs"]), let bg = n(o["bg"]), abs(bs - bg) > 0.1 {
            // geglätteter Wert statt der letzten Messung: eine salzige Mahlzeit wirft den Weg nicht zurück
            let n7 = Int(n(o["n7"]) ?? 0)
            let bn = (n7 >= 2 ? n(o["a7"]) : nil) ?? n(o["bn"]) ?? bs
            let f = min(1, max(0, (bs - bn) / (bs - bg)))
            let k = kurs(f)
            // Kachel: letzte Messung wie in Trends, Plan und Profil; der Schnitt steht unter „Warum?“ (KI-Tester 2026-12-24)
            var w = NowWeg(frac: f, value: n(o["bn"]) ?? bn, digits: 1, unit: "kg", sub: f >= 1 ? "Ziel erreicht" : "Ziel \(Self.kg(bg).replacingOccurrences(of: " ", with: "\u{00A0}"))",
                           weight: true, down: bg < bs)
            w.kurs = k.0; w.ahead = k.1
            weg = w
            var why = n7 >= 2 ? "Im 7-Tage-Schnitt \(Self.kg(bn)), aus \(n7) Messungen. Einzelne Tage schwanken um 1 bis 2 kg." : "Letzte Messung \(Self.kg(bn))."
            if let p = n(o["a7p"]), n7 >= 2 {
                let d = bn - p
                why += abs(d) < 0.1 ? " In den letzten 2 Wochen gleich geblieben." : " In den letzten 2 Wochen \(d < 0 ? "−" : "+")\(Self.kg(abs(d)))."
            }
            let rate = abs(bg - bs) / Double(span)
            why += " Für dein Ziel passen etwa \(Self.num(rate)) kg pro Woche \(bg < bs ? "weniger" : "mehr")."
            wegWhy = why
        } else if let p = n(o["pct"]) {
            // Frisches Konto ohne ein einziges Training zeigte „15 % geschafft“ (KI-Tester): ohne Training steht der Weg auf 0
            let fresh = (n(o["nf"]) ?? 0) < 1
            let f = fresh ? 0 : min(1, max(0, p))
            var w = NowWeg(frac: f, value: (f * 100).rounded(), unit: "%", sub: "zum Kraftziel")
            if !fresh { let k = kurs(f); w.kurs = k.0; w.ahead = k.1 }
            weg = w
            if !fresh { wegWhy = "Der Weg misst deine Kraft bei den Zielübungen: geschätztes Maximum aus deinen besten Sätzen, nicht der Tagesform." }
        } else if let w = w {
            weg = NowWeg(frac: min(1, Double(w - 1) / Double(span)), value: Double(min(w, span)), unit: "von \(span)", sub: "Wochen im Plan")
        } else {
            weg = nil
        }
        if let s = o["ses"] as? [String: Any], let sid = s["sid"] as? String {
            let b = s["best"] as? [String: Any]
            session = NowSession(sid: sid, title: s["title"] as? String ?? "Training", minutes: Int(n(s["min"]) ?? 0),
                                 sets: Int(n(s["sets"]) ?? 0), volume: n(s["vol"]) ?? 0,
                                 best: b.map { NowBest(name: $0["n"] as? String ?? "", value: n($0["v"]) ?? 0, unit: $0["u"] as? String ?? "kg", delta: n($0["d"]) ?? 0, start: n($0["s"])) },
                                 mini: s["mini"] as? Bool ?? false, ease: s["ease"] as? Bool ?? false, more: s["more"] as? Bool ?? false,
                                 past: (s["past"] as? [NSNumber] ?? []).map(\.doubleValue))
        } else {
            session = nil
        }
    }

    // Fürs Studio im Hintergrund: was heute ansteht (die Region-Meldung kommt auch bei geschlossener App)
    static func mirror(_ train: HomeTraining) {
        var d: [String: Any] = ["day": GlowrepShared.day(Date()), "started": train.started != nil || train.finished != nil]
        if train.dayKey != nil { d["title"] = train.title ?? "Dein Training" }
        UserDefaults.standard.set(d, forKey: planKey)
    }

    static func kg(_ v: Double) -> String { num(v) + " kg" }

    static func num(_ v: Double, digits: Int = 1) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = digits
        return f.string(from: NSNumber(value: v)) ?? String(format: "%.1f", v)
    }
}

// MARK: - Auswahl: welcher Moment ist jetzt dran (feste Regeln)

@MainActor
enum NowEngine {
    struct Bed { var wind: Date; var bed: Date; var wake: Date; var need: Double }

    static func bed(_ now: Date) -> Bed {
        let d = UserDefaults.standard, cal = Calendar.current
        let wake = d.object(forKey: SleepPlan.wakeKey) as? Int ?? 420, wind = d.object(forKey: SleepPlan.windKey) as? Int ?? 30
        let need = SleepPlan.tonight().total
        var w = cal.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: now) ?? now
        if w <= now { w = cal.date(byAdding: .day, value: 1, to: w) ?? w }
        let b = w.addingTimeInterval(-need * 60)
        return Bed(wind: b.addingTimeInterval(-Double(wind) * 60), bed: b, wake: w, need: need)
    }

    static func and(_ n: [String]) -> String { n.count > 1 ? n.dropLast().joined(separator: ", ") + " und " + n.last! : n.first ?? "" }

    static func greeting(_ now: Date) -> String {
        let h = Calendar.current.component(.hour, from: now)
        return h < 11 ? "Guten Morgen" : h < 18 ? "Heute" : "Guten Abend"
    }

    private static let words = ["", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben"]

    // Sport aus Apple Health, der gerade fertig ist (höchstens 3 Stunden her, ab 10 min). Gehen fragt walk() nach.
    static func sport(_ list: [SportSession], now: Date, state: NowState) -> SportSession? {
        list.filter {
            $0.name != "Gehen" && $0.end > now.addingTimeInterval(-3 * 3600) && $0.end <= now
                && $0.minutes >= 10 && SportPrefs.shared.on($0.sport) && !sportSeen($0, state)
        }.max { $0.end < $1.end }
    }

    // Mit Zeiten statt Kennung: kommt derselbe Lauf später noch aus einer zweiten App, erscheint er nicht erneut
    static func sportID(_ s: SportSession) -> String { "sp|\(Int(s.start.timeIntervalSince1970))|\(Int(s.end.timeIntervalSince1970))" }
    static func sportSeen(_ s: SportSession, _ state: NowState) -> Bool {
        state.seen.contains { x in
            let p = x.split(separator: "|")
            guard p.count == 3, p[0] == "sp", let a = Double(p[1]), let b = Double(p[2]) else { return false }
            return min(b, s.end.timeIntervalSince1970) - max(a, s.start.timeIntervalSince1970) > 0
        }
    }

    // „10,2 km in 1:00 h, Puls im Schnitt 148.“ Was fehlt, fällt weg
    static func sportLine(_ s: SportSession) -> String {
        let t = SportMath.time(s.minutes), time = "\(t.0)\u{00A0}\(t.1)"
        var out = time
        if let m = s.meters, m >= 1000 { out = "\(SportMath.km(m))\u{00A0}km in \(time)" }
        if let h = s.avgHR, h > 0 { out += ", Puls im Schnitt \(Int(h.rounded()))" }
        return out + "."
    }

    // Erkannte Bewegung von der Uhr (Apple Health): Gehen in den letzten 3 Stunden, ab 10 min
    static func walk(_ t: CoachToday?, now: Date, state: NowState) -> CoachWorkout? {
        (t?.workouts ?? []).filter {
            $0.name == "Gehen" && $0.end > now.addingTimeInterval(-3 * 3600)
                && $0.end.timeIntervalSince($0.start) >= 600 && !state.isSeen(walkID($0))
                && SportPrefs.shared.on("spazieren")
        }.max { $0.end < $1.end }
    }

    static func walkID(_ w: CoachWorkout) -> String { "walk|\(Int(w.start.timeIntervalSince1970))" }

    static func dueSupps(_ items: [HomeSupp], now: Date) -> [HomeSupp] {
        let soon = now.addingTimeInterval(20 * 60)
        return items.filter { x in
            guard !x.taken, let at = GlowrepShared.date(GlowrepShared.day(now), time: x.time) else { return false }
            return at <= soon
        }
    }

    // Während des Trainings: leise Frage, ob hier das Studio ist (mit Namen aus Apple Karten, wenn bekannt)
    static func liveSecondary(_ ask: PlaceAsk?, studioSaved: Bool, inStudio: Bool) -> String? {
        if case .studio(let name)? = ask { return name.map { "Bei \($0)? Hier merken" } ?? "Studio hier merken" }
        if inStudio || studioSaved { return nil }
        return NowStudio.shared.canAddStudio ? "Studio hier merken" : nil
    }

    static func weekDone(_ week: HomeWeek) -> Bool {
        let planned = week.days.filter { ($0.train || $0.yoga || $0.act) && !$0.pause }
        return !planned.isEmpty && planned.allSatisfy(\.done)
    }

    static func pick(now: Date, t: CoachToday?, train: HomeTraining, supps: [HomeSupp], week: HomeWeek,
                     state: NowState, inStudio: Bool, studioSaved: Bool,
                     studioName: String? = nil, ask: PlaceAsk? = nil, sports: [SportSession] = []) -> NowMoment {
        let h = Calendar.current.component(.hour, from: now)
        let title = train.title ?? "Dein Training"
        let running = train.started != nil && train.finished == nil
        let planned = train.dayKey != nil && train.started == nil && train.finished == nil

        // Ein laufendes Training steht immer oben, auch wenn eine Pause eingetragen ist (Jonas 2026-12-23)
        if running {
            let m = max(1, Int(now.timeIntervalSince(train.started ?? now) / 60))
            return NowMoment(kind: .live, label: "Training läuft", lead: "\(title) läuft.",
                             rest: "Seit \(m) \(m == 1 ? "Minute" : "Minuten"). Mach bei der nächsten Übung weiter.",
                             action: "Weiter trainieren", secondary: liveSecondary(ask, studioSaved: studioSaved, inStudio: inStudio))
        }
        // „Alltag anders?“ (GlowrepPhase.swift): solange sie läuft, keine Studio-Fragen und kein „wartet noch“
        let away = train.phase?.active == true ? train.phase : nil
        let place = away == nil ? ask : nil
        if let p = t?.pause, away?.sport == nil, (away?.today?.what ?? "rest") == "rest" {
            let days = (Calendar.current.dateComponents([.day], from: GlowrepShared.date(p.from, time: "12:00") ?? now, to: now).day ?? 0) + 1
            return NowMoment(kind: .pause, label: away?.badge ?? "Pause", lead: (t?.headline).flatMap { $0.isEmpty ? nil : $0 } ?? "Du machst Pause.",
                             rest: t?.advice ?? "Erhol dich gut.", meta: days > 1 ? "Tag \(days) der Pause" : nil, action: "Pause beenden")
        }
        if inStudio && planned && away == nil {
            let first = train.exercises.first.map { " Los geht es mit \($0.name)." } ?? ""
            return NowMoment(kind: .gym, label: "Im Studio", lead: studioName.map { "Willkommen bei \($0)." } ?? "Du bist im Studio.",
                             rest: "\(title) ist bereit." + first,
                             meta: train.exercises.isEmpty ? nil : "\(train.exercises.count) Übungen", action: "Training starten")
        }
        // Studio erkennen (Jonas 2026-12-20, Variante A): die Frage ist für einen Augenblick der Moment auf Home.
        // Eine frische Belohnung nach dem Training hat Vorrang, die Frage kommt danach.
        let rewardPending = state.session.map { !state.isSeen("r|" + $0.sid) } ?? false
        switch rewardPending ? nil : place {
        case .studio(let name)?:
            return NowMoment(kind: .place, label: "Neuer Ort",
                             lead: name.map { "Bist du gerade bei \($0)?" } ?? "Bist du gerade im Studio?",
                             rest: "Dann merkt sich celado den Ort für nächstes Mal.",
                             meta: "Der Ort bleibt nur auf deinem iPhone.", action: "Ja, Studio merken",
                             links: ["Nein", "Hier wohne ich"])
        case .always(let name)?:
            return NowMoment(kind: .place, label: "Gemerkt", lead: "Das ist jetzt dein Studio.",
                             rest: "Soll celado dich bei \(name) begrüßen, auch wenn die App zu ist?",
                             meta: "Dafür braucht celado den Standort „Immer“.", action: "Ja, beim Ankommen melden",
                             links: ["Nur wenn ich die App öffne"])
        default:
            break
        }
        if let s = state.session, !state.isSeen("r|" + s.sid) {
            // Was die Einheit fürs Ziel bedeutet (Gemini-Abgleich): Kurs statt Tonnen
            let rest: String
            switch state.weg?.kurs {
            case .some(1): rest = "Gut gemacht. Du liegst vor deinem Zielkurs."
            case .some(0): rest = "Gut gemacht. Du bist auf Kurs zu deinem Ziel."
            case .some(-1): rest = "Gut gemacht. Jede Einheit bringt dich zurück auf Kurs."
            default: rest = "Gut gemacht."
            }
            if s.mini {
                var m = NowMoment(kind: .reward, label: "Geschafft", lead: "Geschafft.", rest: s.miniLine, action: "Training ansehen")
                if s.more { m.action = "Noch eine Übung"; m.step = .more; m.links = ["Fertig für heute"] }
                return m
            }
            return NowMoment(kind: .reward, label: s.best != nil ? "Neuer Bestwert" : "Geschafft", lead: "\(s.title) geschafft.",
                             rest: rest, action: "Training ansehen")
        }
        if weekDone(week), !week.week.isEmpty, !state.isSeen("w|" + week.week) {
            let n = week.days.filter { $0.train && !$0.pause }.count
            let yoga = week.days.contains { $0.yoga || ($0.act && $0.sport == "yoga") }
            var rest = n <= 0 ? "Alles erledigt, was geplant war" : n == 1 ? "Dein Training ist erledigt" : "Alle \(n < words.count ? words[n] : String(n)) Trainings"
            if yoga { rest += " und Yoga" }
            if let kg = state.weekKg, abs(kg) >= 0.1, (kg < 0) == (state.goal != "muscle") {
                rest += ", dazu \(NowState.num(abs(kg))) kg \(kg < 0 ? "leichter" : "schwerer")."
            } else {
                rest += "."
            }
            return NowMoment(kind: .week, label: "Woche \(Calendar(identifier: .iso8601).component(.weekOfYear, from: now))",
                             lead: "Woche geschafft.", rest: rest, action: "Wochenrückblick")
        }
        if let s = sport(sports, now: now, state: state), !inFlow(s, train) {
            return NowMoment(kind: .sport, label: "Geschafft", lead: "\(s.title) geschafft.", rest: sportLine(s),
                             action: "\(s.title) ansehen", sport: s, links: ["Weiter"])
        }
        // Neue Sportart aufgezeichnet, die nicht in „Deine Sportarten“ steht: einmal fragen (GlowrepSportPrefs.swift)
        if let s = SportPrefs.shared.newcomer {
            let cal = Calendar.current, name = SportPrefs.shared.name(s.sport)
            let when = cal.isDateInToday(s.start) ? "Heute" : "Gestern"
            return NowMoment(kind: .sportAsk, label: "Neue Sportart", lead: "\(name) ist neu dabei.",
                             rest: "\(when) \(Int(s.minutes.rounded())) Minuten. Soll celado \(name) ab jetzt mitplanen?",
                             action: "Ja, dazunehmen", links: ["Nein danke"])
        }
        if let w = walk(t, now: now, state: state) {
            let mins = Int(w.end.timeIntervalSince(w.start) / 60)
            return NowMoment(kind: .walk, label: "Bewegung erkannt", lead: "\(mins) Minuten unterwegs.",
                             rest: "Deine Uhr hat einen Spaziergang erkannt. Was war es?",
                             chips: ["Spaziergang", "Mit Hund", "Rad"])
        }
        // Uhr nachts nicht getragen (Jonas 2026-12-20): morgens einmal nach der Nacht fragen, daraus schätzt celado
        // Schlaf und Erholung (GlowrepSleepManual.swift). Kommt vor dem Training, damit die Empfehlung passt.
        if t?.askNight == true, h >= 5, h < 12 {
            return NowMoment(kind: .sleepAsk, label: "Letzte Nacht", lead: "Von heute Nacht fehlen Schlafdaten.",
                             rest: "Sag kurz, wie es war, dann schätzt celado Schlaf und Erholung.",
                             meta: "3 kurze Fragen, etwa 15 Sekunden", action: "Nacht schätzen",
                             links: ["Später"])
        }
        // Abend und Nacht: ab 15 min vor dem Abschalten bis zum Aufwachen
        // Nach Tagschlaf (Nachtschicht) passt die feste Schlafenszeit nicht: dann keine Uhrzeit nennen
        if t?.night?.byDay != true, h >= 12 || t?.carryDay != nil || (t?.night == nil && h < 5) {
            let b = bed(now)
            if now >= b.wind.addingTimeInterval(-900) {
                let early = h < 12
                // nach Mitternacht schon trainiert: nicht „Heute wartet …“ (KI-Tester 2026-12-24)
                let today: String? = train.finished == nil ? train.title.map { "Heute wartet \($0)." } : nil
                let say: String? = early ? today : train.tomorrow?.say
                let tomorrow: String = say.map { " " + $0 } ?? ""
                if now < b.bed {
                    return NowMoment(kind: .bed, label: "Gute Nacht", lead: "Um \(CoachMath.clock(b.bed)) ins Bett.",
                                     rest: "Dann schläfst du \(CoachMath.hm(b.need)) bis \(CoachMath.clock(b.wake))." + tomorrow,
                                     meta: "Zimmer auf \(SleepTips.room), Licht dimmen, Handy weg.", night: true)
                }
                let left = b.wake.timeIntervalSince(now) / 60
                return NowMoment(kind: .night, label: "Gute Nacht", lead: "Zeit zu schlafen.",
                                 rest: "Bis \(CoachMath.clock(b.wake)) bleiben noch \(CoachMath.hm(left))." + tomorrow, night: true)
            }
        }
        // Standort nie erlaubt: einmal an einem Trainingstag fragen, ob es ein Studio gibt
        if case .permission? = place, planned, !train.atHome {
            return NowMoment(kind: .place, label: "Studio", lead: train.atGym ? "Soll celado sich dein Studio merken?" : "Trainierst du in einem Studio?",
                             rest: train.atGym ? "Dann steht dein Training bereit, sobald du dort bist." : "celado kann es sich merken und dich dort mit deinem Training begrüßen.",
                             meta: "Der Ort bleibt nur auf deinem iPhone.", action: "Ja, Standort erlauben",
                             links: train.atGym ? ["Nicht jetzt"] : ["Nicht jetzt", "Ich trainiere zu Hause"])
        }
        // Alles Geplante ist geschafft: der Blick geht auf morgen (Jonas 2026-12-25, Entwurf A)
        if train.closed != nil {
            return NowMoment(kind: .done, label: "Geschafft", lead: "Für heute ist alles geschafft.", rest: train.tomorrow?.say ?? "")
        }
        // Training ist fertig, Sport oder Reha steht noch aus: gilt auch im Alltag
        if away != nil || train.finished != nil, let m = flowMoment(train, label: away?.badge ?? greeting(now), now: now) { return m }
        if let p = away, let m = phaseMoment(p, train: train, planned: planned) { return m }
        // Erster Trainingstag nach Krankheit oder langer Pause: anbieten, nie von selbst senken
        if planned, let days = train.back, train.adj == nil, !state.isSeen("back|" + GlowrepShared.day(now)) {
            return NowMoment(kind: .back, label: "Willkommen zurück", lead: "Schön, dass du wieder da bist.",
                             rest: "Dein letztes Krafttraining ist \(days) \(days == 1 ? "Tag" : "Tage") her. Fang ruhig leichter an: ein Satz weniger und etwas weniger Gewicht.",
                             action: "Leichter anfangen", links: ["Wie geplant"])
        }
        // Supplemente übernehmen nie den Coach-Satz (Gemini-Abgleich, Jonas 2026-12-15): sie bleiben eine ruhige Zeile in „Dein Tag“
        if planned {
            if let h = train.tour, (t?.level ?? 0) >= 0 {
                return NowMoment(kind: .tour, label: greeting(now), lead: h.lead, rest: h.rest, tour: h)
            }
            // Zwei Dinge heute: sagen, was zuerst kommt. Rat zu Pause oder Anpassung geht vor
            if train.adj == nil, !train.eased, (t?.level ?? 0) >= 0, !overdue(train, now), let m = flowMoment(train, label: greeting(now), now: now) { return m }
            if let time = train.shownTime, let at = GlowrepShared.date(GlowrepShared.day(now), time: time), now > at.addingTimeInterval(5400),
               (t?.level ?? 0) >= 0 {
                let mins = bed(now).wind.timeIntervalSince(now) / 60
                return NowMoment(kind: .open, label: "Noch offen", lead: "\(title) wartet noch.",
                                 rest: t?.night?.byDay == true ? "Du hast tagsüber geschlafen. Trainier, wenn es in deine Schicht passt." : mins >= 75 ? "Bis zum Abschalten um \(CoachMath.clock(bed(now).wind)) passt eine kompakte Einheit rein."
                                                  : "Heute wird es knapp. Schieb es lieber auf morgen, Schlaf bringt dir mehr.",
                                 action: "Training starten")
            }
            var rest: String
            switch t?.level {
            case .some(2): rest = "Du bist gut erholt. Leg heute ruhig etwas drauf."
            case .some(1): rest = "Deine Werte passen. Trainier wie geplant."
            case .some(0): rest = "Dein Körper ist noch müde. Nimm heute etwas weniger Gewicht."
            case .some(-1): return NowMoment(kind: .training, label: greeting(now), lead: "Heute lieber Pause.",
                                       rest: t?.advice ?? "Dein Körper braucht Ruhe.", action: "Training ansehen")
            default: rest = train.shownTime.map { "Um \($0) Uhr steht es im Plan." } ?? "Es steht heute im Plan."
            }
            // Schwache Tagesform: zwei Übungen statt absagen (Jonas 2026-12-25, Entwurf C1)
            if t?.level == 0, train.adj == nil, !train.eased, train.mini { return miniMoment(train, t: t, label: greeting(now)) }
            // Selbst angepasst über „Passt heute nicht“: der Satz bestätigt die neue Version
            switch train.adj {
            case .some(4): rest = "Zwei Übungen im Wechsel, rund zehn Minuten. Das zählt voll für deine Woche."
            case .some(3): rest = "Kurze Version: ein Satz weniger, kürzere Pausen."
            case .some(0): rest = "Leichtere Version: ein Satz weniger, etwas weniger Gewicht."
            default: if train.eased { rest = "Leichtere Version: Deine müden Muskeln bekommen einen Satz weniger und etwas weniger Gewicht." }
            }
            var meta: [String] = []
            if !train.exercises.isEmpty { meta.append("\(train.exercises.count) Übungen") }
            if let time = train.shownTime { meta.append("\(time) Uhr") }
            return NowMoment(kind: .training, label: greeting(now), lead: "Heute \(title).", rest: rest,
                             meta: meta.isEmpty ? nil : meta.joined(separator: ", "), action: "Training starten")
        }
        if !train.acts.isEmpty {
            let open = train.acts.filter { !$0.done }
            let easy = (open.map(\.intensity).max() ?? 1) == 1
            let l = t?.level ?? 1
            let rest = easy ? "Locker, das zählt als aktive Erholung."
                : t?.level == nil ? "Hör auf dein Gefühl, wie viel heute geht."
                : l >= 2 ? "Du bist gut erholt, gib ruhig Gas."
                : l == 1 ? "Deine Erholung passt, geh es wie gewohnt an."
                : "Dein Körper ist noch nicht ganz erholt. Mach es heute lockerer."
            return NowMoment(kind: .act, label: greeting(now), lead: "Heute \(and(open.map(\.name))).", rest: rest)
        }
        // Ruhetag = Vorbereitung auf die nächste Einheit (Gemini-Abgleich): Muskeln wachsen jetzt, Schlaf macht dich bereit
        let l = t?.level ?? 1, need = CoachMath.hm(bed(now).need)
        let rest: String
        if let next = train.nextTitle {
            rest = l >= 1 ? "Morgen wartet \(next). Mit \(need) Schlaf gehst du frisch hinein."
                          : "Dein Körper holt auf. Geh früh ins Bett, morgen wartet \(next)."
        } else {
            rest = l >= 1 ? "Ein Spaziergang hält dich locker. Plane heute \(need) Schlaf ein." : "Dein Körper holt auf. Geh heute früh ins Bett."
        }
        return NowMoment(kind: .rest, label: "Ruhetag", lead: "Heute ist Wachstumstag.", rest: rest)
    }

    // Kurze Nacht oder müder Körper: „Heute reichen zehn Minuten.“
    static func miniMoment(_ train: HomeTraining, t: CoachToday?, label: String) -> NowMoment {
        var rest = "Dein Körper ist noch müde. Zwei Übungen halten dich im Plan."
        let slept: Double = t?.night?.asleep ?? 0
        let need: Double = t?.sleepNeed ?? 480
        let hours = Int((slept / 60).rounded())
        let words = ["", "einer Stunde", "zwei", "drei", "vier", "fünf", "sechs"]
        if slept >= 60, slept < need - 60, hours >= 1, hours <= 6 {
            rest = "Nach \(hours == 1 ? words[1] : words[hours] + " Stunden") Schlaf halten dich zwei Übungen im Plan."
        }
        let full: String = train.minutes.map { "Ganzes Training, \(HomeDuration.short($0))" } ?? "Ganzes Training"
        return NowMoment(kind: .training, label: label, lead: "Heute reichen zehn Minuten.", rest: rest,
                         action: "10\u{00A0}Minuten starten", links: [full], step: .mini)
    }

    // Reihenfolge des Tages (GlowrepFlowSay.swift). nil: nur ein Punkt oder alles geschafft
    static func flowMoment(_ train: HomeTraining, label: String, now: Date) -> NowMoment? {
        guard let f = train.flow, let x = f.next else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        guard let say = FlowSay.line(f, minute: (c.hour ?? 0) * 60 + (c.minute ?? 0)) else { return nil }
        var m = NowMoment(kind: .flow, label: label, lead: say.lead, rest: say.rest)
        switch x.kind {
        case .act: m.action = "\(x.name) ist geschafft"; m.step = .tick(x)
        case .reha: m.action = "Reha starten"; m.step = .reha
        case .train:
            if f.hard != nil {
                m.action = "Kurzes Training starten"; m.step = .short
                m.links = ["Wie geplant, \(HomeDuration.text(x.minutes))"]
            } else { m.action = "Training starten"; m.step = .start }
        }
        return m
    }

    // Steht die Aufzeichnung schon als Haken in der Reihenfolge, sagt der nächste Satz „Ski geschafft“
    private static func inFlow(_ s: SportSession, _ train: HomeTraining) -> Bool {
        guard let f = train.flow, f.items.contains(where: { $0.kind == .act && $0.sport == s.sport && $0.done }) else { return false }
        return f.next != nil || (train.finished ?? .distantPast) > s.end
    }

    // Training war zuerst dran und ist seit 90 Minuten fällig: dann gilt „wartet noch“
    private static func overdue(_ train: HomeTraining, _ now: Date) -> Bool {
        guard train.flow?.next?.kind == .train, let time = train.shownTime, let at = GlowrepShared.date(GlowrepShared.day(now), time: time) else { return false }
        return now > at.addingTimeInterval(5400)
    }

    // Tag aus „Alltag anders?“. nil: Sportart, erledigt oder andere Momente übernehmen
    static func phaseMoment(_ p: PhaseState, train: HomeTraining, planned: Bool) -> NowMoment? {
        guard let d = p.today, train.finished == nil else { return nil }
        if d.what == "train", planned {
            // Gleiche Dauer wie in der Heute-Kachel, also mit Reha (Jonas 2026-12-25: oben 30, in der Kachel 40 Minuten)
            let time: String = HomeDuration.text(train.minutes ?? d.min)
            return NowMoment(kind: .phase, label: p.badge, lead: "Heute \(time) \(train.name ?? "Training").",
                             rest: (d.reha ? "Deine Reha ist schon mitgerechnet. " : "") + "Du brauchst keine Geräte, das geht auch im Zimmer.",
                             meta: train.exercises.isEmpty ? nil : "\(train.exercises.count) Übungen", action: "Training starten")
        }
        if d.what == "reha" {
            if planned { return NowMoment(kind: .phase, label: p.badge, lead: "Heute nur deine Reha.", rest: "Ein paar Minuten reichen, das geht überall.", action: "Reha starten") }
        }
        guard d.what == "rest" else { return nil }
        let open = train.acts.filter { !$0.done }
        if !open.isEmpty { return NowMoment(kind: .act, label: p.badge, lead: "Heute \(and(open.map(\.name))).", rest: "Viel Spaß. Dein Training wartet, bis du wieder im Alltag bist.") }
        if !train.acts.isEmpty { return nil }
        return NowMoment(kind: .rest, label: p.badge, lead: "Heute ist frei.", rest: "Dein Plan läuft ab \(p.next) weiter, deine Serie bleibt.")
    }

    // Zeilen unter den Kacheln: Supplemente je Uhrzeit, weitere Einheiten, Schlafengehen.
    // Was schon in der Heute-Kachel steht (`today`), kommt nicht noch einmal.
    static func rows(_ m: NowMoment, today: HomeTodayInfo, now: Date, train: HomeTraining, supps: [HomeSupp], sports: [SportSession] = []) -> [NowDayRow] {
        var rows: [(String, NowDayRow)] = []
        let byTime = Dictionary(grouping: supps, by: \.time)
        for (time, xs) in byTime {
            let due = !xs.allSatisfy(\.taken) && dueSupps(xs, now: now).count > 0
            rows.append((time, NowDayRow(id: "s" + time, time: time, title: xs.count == 1 ? xs[0].name : "\(xs.count) Supplemente",
                                         sub: suppLine(xs), symbol: "pills", done: xs.allSatisfy(\.taken), current: due)))
        }
        // Aufgezeichneter Sport mit Startzeit. Eine geplante Sportart und ihre Einheit sind eine Zeile.
        let done = sports.filter { $0.day == GlowrepShared.day(now) && $0.minutes >= 10 }
        // Die Reihenfolge zeigt je abgehaktem Sport eine Aufzeichnung selbst
        let shown = Set((train.listed?.items ?? []).filter { $0.kind == .act && $0.done }.compactMap { x in done.first { $0.sport == x.sport }?.id })
        for s in done where s.id != today.session && !shown.contains(s.id) {
            rows.append((CoachMath.clock(s.start), NowDayRow(id: "w" + s.id.uuidString, time: CoachMath.clock(s.start), title: s.title, sub: s.line,
                                                            symbol: s.symbol, done: true, current: m.sport?.id == s.id)))
        }
        var left = Dictionary(grouping: done, by: \.sport).mapValues(\.count)
        for (i, a) in train.acts.enumerated() {
            if a.done, a.sport != "andere", let n = left[a.sport], n > 0 { left[a.sport] = n - 1; continue }
            if i == today.act || train.listed != nil { continue }   // mit Reihenfolge stehen sie in FlowRows
            // gespeicherte Uhrzeit zeigen und danach sortieren (KI-Tester 2026-12-24)
            rows.append((a.time.map { $0 + ":\(i)" } ?? "12:0\(i)", NowDayRow(id: "a\(i)", time: a.time, title: a.name, sub: HomeDuration.text(a.minutes), symbol: a.symbol,
                                              done: a.done, current: m.kind == .act && !a.done)))
        }
        // Nach Mitternacht steht der Schlaf oben, der Rest gehört zum neuen Tag
        let b = bed(now)
        let night = Calendar.current.component(.hour, from: now) < 5
        // Schon über der Zeit: zeigen, was noch bleibt, statt einer Dauer, die nicht mehr stimmt
        let late = now >= b.bed
        let asleep = HomeDuration.text(Int(((late ? b.wake.timeIntervalSince(now) / 60 : b.need)).rounded()))
        if GlowrepCoach.shared.today?.night?.byDay != true, today.goto != .sleep { rows.append((night ? "00:00" : "23:59", NowDayRow(id: "bed", time: CoachMath.clock(b.bed), title: night ? "Schlafen" : "Ins Bett",
                                                        sub: late ? "Noch \(asleep) bis \(CoachMath.clock(b.wake))" : "Damit du auf \(asleep) kommst",
                                                        symbol: "moon", done: false, current: m.night))) }
        return rows.sorted { pad($0.0) < pad($1.0) }.map(\.1)
    }

    // „Kreatin, Magnesium und 5 weitere“, angefangen „3 von 7 genommen“
    static func suppLine(_ xs: [HomeSupp]) -> String {
        if xs.count == 1 { return xs[0].dose.isEmpty ? "Antippen zum Abhaken" : xs[0].dose }
        let taken = xs.filter(\.taken).count
        if taken > 0, taken < xs.count { return "\(taken) von \(xs.count) genommen" }
        let names = xs.map(\.name)
        return names.count <= 3 ? and(names) : names.prefix(2).joined(separator: ", ") + " und \(names.count - 2) weitere"
    }

    private static func pad(_ t: String) -> String { t.count == 4 ? "0" + t : t }

}

// MARK: - Ansicht

struct NowHome: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @ObservedObject var train: HomeTraining
    @ObservedObject var supps: HomeSupps
    @ObservedObject var week: HomeWeek
    @ObservedObject var state: NowState
    var minHeight: CGFloat = 0
    var ready = true            // erst zeigen, wenn Plan und Health geladen sind: sonst wechselt der Satz sichtbar
    var onTop: (NowTop) -> Void = { _ in }
    @ObservedObject private var studio = NowStudio.shared
    @ObservedObject private var sports = SportPrefs.shared
    @ObservedObject private var sessions = SportStore.shared
    @StateObject private var muscles = MuscleRecoveryData()   // Ruhetag: was sich noch erholt
    @Environment(\.openSport) private var openSport
    @Environment(\.openTrend) private var openTrend
    @ObservedObject private var phrase = NowPhrase.shared
    @ObservedObject private var theme = GlowTheme.shared
    @State private var review = false
    @State private var suppTime: String?   // Supplemente dieser Uhrzeit abhaken (Zeile in „Dein Tag“)
    @State private var why = false         // Begründung des Coach-Satzes
    @State private var tourPlan: TourHint?   // „Plan anpassen lassen“ nach einer Tour
    @State private var adjust = false      // „Passt heute nicht?“
    @State private var mini = false        // „Nur 10 Minuten“ ansehen und starten
    @State private var order = false       // „Was machst du heute zuerst?“
    @State private var endAsk = false      // „Pause beenden“ fragt nach, es löscht das ganze Programm
    @State private var nightAsk = false    // Fragen zur Nacht ohne Uhr laufen gerade (an Stelle des Moments)
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let m = NowEngine.pick(now: ctx.date, t: coach.today, train: train, supps: supps.items, week: week,
                                   state: state, inStudio: studio.inside, studioSaved: studio.saved,
                                   studioName: studio.insideName, ask: studio.ask, sports: sessions.recent)
            Group {
                if ready { content(m) } else { Color.clear.frame(height: max(minHeight, 320)) }
            }
                .task(id: m.key) { await phrase.refine(m) }
                .onAppear { onTop(NowTop(kind: m.kind, label: m.label, night: m.night)) }
                .onChange(of: NowTop(kind: m.kind, label: m.label, night: m.night)) { _, v in onTop(v) }
        }
        .task(id: "\(engine.ready)|\(train.finished != nil)|\(coach.today?.updated.timeIntervalSince1970 ?? 0)") { if engine.ready { await muscles.load(engine) } }
        // Beim Öffnen einmal schauen, ob du im Studio bist (GlowrepPlaces.swift: Regeln, Zuhause, Datenschutz)
        .task(id: "\(train.dayKey ?? "")|\(train.started != nil)|\(train.finished != nil)|\(train.trained)") { checkPlace() }
        .onChange(of: phase) { _, p in if p == .active { checkPlace() } }
        .sheet(isPresented: $review) {
            WeekReviewSheet(week: week).environmentObject(engine)
        }
        .sheet(isPresented: $why) {
            NowWhySheet(train: train, state: state).environmentObject(engine)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .modifier(TourSheetHost(hint: $tourPlan) { await train.load(engine, force: true); await week.load(engine) })
        .background {
            Color.clear.sheet(isPresented: $adjust) {
                NowAdjustSheet(train: train, week: week, start: startTraining).environmentObject(engine)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .background {
            Color.clear.sheet(isPresented: $order) {
                FlowDaySheet(more: { swap() }, done: { await refresh() }).environmentObject(engine)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .background {
            Color.clear.sheet(isPresented: $mini) {
                MiniSheet(train: train, week: week, ease: true) { mini = false; startLater() }.environmentObject(engine)
                    .presentationDragIndicator(.visible)
            }
        }
        .modifier(PhaseEndDialog(open: $endAsk) { await week.endPhase(engine); await train.load(engine, force: true) })
        .sheet(item: Binding(get: { suppTime.map { NowSuppSlot(time: $0) } }, set: { suppTime = $0?.time })) { slot in
            NowSuppSheet(time: slot.time, supps: supps).environmentObject(engine)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // Aufbau (Jonas 2026-12-24): Satz, dann Kacheln: heute und Tagesform, die drei Werte, Woche und Ziel, Zeilen
    @ViewBuilder private func content(_ m: NowMoment) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if m.kind == .reward, let s = state.session {
                    NowRewardView(session: s, kurs: m.rest.hasPrefix("Gut gemacht. ") ? String(m.rest.dropFirst(13)) : nil) { state.ack("r|" + s.sid) }
                } else if m.kind == .sleepAsk, nightAsk {
                    // Ein Ding nach dem anderen: die drei Fragen stehen dort, wo sonst der Satz steht
                    NightAskFlow(day: GlowrepShared.day(Date())) { nightAsk = false }
                } else {
                    moment(m)
                }
            }
            .id(m.kind.rawValue)
            .transition(.opacity)
            // Einmal nach dem dritten Training: zusätzlich sichern? Nie neben einer anderen Frage oder im Training
            AccountOfferHost(quiet: answersFirst(m) || nightAsk || m.night || (train.started != nil && train.finished == nil)).padding(.top, 18)
            tiles(m).padding(.top, 22)
        }
        .animation(.smooth(duration: 0.45), value: m.kind)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: minHeight, alignment: .top)
        // Für Uhr und Widgets bereitlegen (App Group): Stufe + nächstes Training
        .task(id: "\(coach.today?.level ?? 9)|\(train.title ?? "")|\(train.time ?? "")") {
            TagesStufe.publish(TagesStufe.from(coach.today),
                               next: train.title.map { t in train.shownTime.map { "\(t) \($0)" } ?? t })
        }
    }

    // Fragen und Angebote werden direkt unter dem Satz beantwortet, alles andere startet unter „Heute“
    private func answersFirst(_ m: NowMoment) -> Bool {
        // Im Training auch: unter den Kacheln läge „Weiter trainieren“ auf dem iPhone SE hinter der Pausenleiste
        m.asks || [.sport, .week, .tour, .back, .live].contains(m.kind)
    }

    @ViewBuilder private func tiles(_ m: NowMoment) -> some View {
        let t = coach.today
        let day = t?.carryDay ?? HealthDay.today
        let plain = HomeTodayInfo.make(train: train, muscles: muscles.groups, sports: sessions.recent, now: Date(), said: m.kind == .flow)
        let ahead: HomeTodayInfo? = train.closed == nil ? nil : m.night ? HomeTodayInfo.sleep(Date())
            : train.tomorrow.map { HomeTodayInfo.ahead($0, train: train, muscles: muscles.groups) }
        let today = ahead ?? (m.step == .mini ? plain.short(train.name) : plain)
        // Tag geschafft: nichts steht mehr groß, alle Punkte stehen abgehakt darunter
        let big: FlowItem? = train.closed != nil ? nil : train.flow?.main(said: m.kind == .flow, running: train.started != nil && train.finished == nil)
        // Vor dem ersten Training: nur das Training und was celado noch fehlt, keine leeren Werte (Entwurf A, Jonas 2026-12-26)
        if train.loaded, !train.trained, train.started == nil, !m.night {
            HomeFirstDays(info: today, train: train, scored: CoachKind.allCases.contains { CompactHead.score(t, $0) != nil }, open: { open(today) }) {
                if !answersFirst(m), m.action != nil || m.secondary != nil || train.left { actions(m).padding(.vertical, 2) }
                flowRows(big)
            } scores: { scoreRow(t, day) }
        } else {
        VStack(spacing: 10) {
            HomeTileRow {
                HomeTodayTile(info: today) { open(today) }
                HomeFormTile(stufe: TagesStufe.from(t), color: theme.day) { state.whyNight = false; why = true }
            }
            // Reihenfolge des Tages: steht Sport groß, kommt das Training gleich darunter, sonst zuerst der Knopf (Jonas: Entwurf 2A)
            let act: Bool = big?.kind == .act
            if act { flowRows(big) }
            if !answersFirst(m), m.action != nil || m.secondary != nil || (train.left && !m.night) { actions(m).padding(.vertical, 2) }
            if !act { flowRows(big) }
            scoreRow(t, day)
            HomeTileRow {
                HomeWeekTile(week: week, phase: train.phase) { engine.show("setup") }
                if let s = state.session, s.minutes > 0, train.finished != nil {
                    HomeDurationTile(session: s) { engine.js("openWorkout(\(jsString(s.sid)))") }
                } else {
                HomeGoalTile(weg: state.weg) { if state.weg == nil { engine.show("setup") } else { openTrend(.goal) } }
                }
            }
            HomeFactRow(context: factContext)
            HomeRows(rows: NowEngine.rows(m, today: today, now: Date(), train: train, supps: supps.items, sports: sessions.recent)) { r in
                if r.id.hasPrefix("w"), let s = sessions.recent.first(where: { "w" + $0.id.uuidString == r.id }) { openSport(s) }
                else if r.id.hasPrefix("s") { suppTime = String(r.id.dropFirst()) } else { showToday() }
            }
        }
        }
    }

    private func scoreRow(_ t: CoachToday?, _ day: String) -> some View {
        HomeTileRow(stackAt: .xxLarge) {
            ForEach(CoachKind.allCases, id: \.self) { k in
                ScoreTile(kind: k, score: CompactHead.score(t, k), day: day, tone: theme.day)
            }
        }
    }

    @ViewBuilder private func flowRows(_ big: FlowItem?) -> some View {
        if let f = train.listed {
            FlowRows(flow: f, main: big?.id, train: train, sports: sessions.recent,
                     start: startTraining, tick: tick, open: openItem)
        }
    }

    // Aufzeichnung, Zusammenfassung des fertigen Trainings oder der Tag in Fitness
    private func openItem(_ x: FlowItem, _ s: SportSession?) {
        if let s { openSport(s) } else if !x.sid.isEmpty {
            engine.js("(function(){try{openSummary(\(jsString(x.sid)));showSheet();}catch(e){}})()")
        } else { showToday() }
    }

    private func tick(_ x: FlowItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task { _ = await engine.json("GW_FLOW.tick(\(jsString(x.act)))"); await refresh() }
    }

    private func refresh() async {
        await train.load(engine, force: true)
        await week.load(engine)
        await NowNotes.schedule(engine, force: true)   // „Training heute“ richtet sich nach der Tageszeit
    }

    // Erst das eine Blatt schließen, dann das nächste öffnen
    private func swap() {
        order = false
        Task { try? await Task.sleep(for: .milliseconds(600)); adjust = true }
    }

    private func startLater() {
        Task { try? await Task.sleep(for: .milliseconds(600)); startTraining() }
    }

    private func startTraining() {
        engine.js("(function(){try{S.selDate=today();liveStart();}catch(e){}})()")
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            await train.load(engine, force: true)
        }
    }

    // Womit „Gut zu wissen“ den passenden Fakt aussucht und „Für dich heute“ füllt (bleibt auf dem Gerät)
    private var factContext: FactContext {
        let t = coach.today
        var c = FactContext(day: FactStore.day)
        if t?.night?.byDay != true { c.bed = NowEngine.bed(Date()).bed }
        if train.dayKey != nil, train.finished == nil { c.training = train.title; c.time = train.shownTime }
        c.next = train.nextTitle
        if let n = t?.night, n.asleep >= 60 { c.shortNight = n.asleep < (t?.sleepNeed ?? 480) - 45 }
        if let w = state.weg, w.weight { c.weight = w.value; c.losing = w.down }
        if sports.configured { c.sports = Set(sports.picks.map(\.id)) }
        return c
    }

    private func open(_ t: HomeTodayInfo) {
        switch t.goto {
        case .training: showToday()
        case .muscles: openTrend(.muscles)
        case .sport(let s): openSport(s)
        case .tomorrow(let d):
            engine.js("window.GW_SELECT&&GW_SELECT(\(jsString(d)))")
            engine.show("today")
        case .sleep: break   // die Kachel ist selbst der Weg zum Schlaf
        }
    }

    // Home meint immer heute: war in Fitness ein anderer Tag gewählt, startete sonst dieser (KI-Tester 2026-12-23)
    private func showToday() {
        engine.js("window.GW_SELECT&&GW_SELECT(today())")
        engine.show("today")
    }

    @ViewBuilder private func moment(_ m: NowMoment) -> some View {
        let line = phrase.line(m)
        // Uhrzeit, Dauer und Übungen stehen an Trainingstagen schon in der Heute-Kachel
        let meta: String? = [.training, .gym, .phase].contains(m.kind) ? nil : m.meta
        VStack(alignment: .leading, spacing: 0) {
            // Antippen zeigt, worauf der Satz beruht (Gemini-Abgleich: kein Blackbox-Satz)
            Button { if m.kind == .sport { act(m) } else if !m.asks { state.whyNight = m.night; why = true } } label: {
                NowSentence(lead: line.0, rest: line.1).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Bei Ort- und Schlaf-Frage tut der Satz nichts: dann auch kein Knopf für VoiceOver
            .accessibilityRemoveTraits(m.asks ? .isButton : [])
            .accessibilityHint(m.asks || m.kind == .sport ? "" : "Zeigt, worauf der Satz beruht")
            // KI-Satz (Funken): lange drücken zum Neu-Formulieren oder für eine Rückmeldung (Apple-Richtlinie: Retry + Feedback)
            .contextMenu {
                if line.2 {
                    Button { Task { await phrase.redo(m) } } label: { Label("Anders formulieren", systemImage: "arrow.clockwise") }
                    Button { AIFeedback.add("Home", answer: line.0 + " " + line.1, good: true) } label: { Label("Gefällt mir", systemImage: "hand.thumbsup") }
                    Button {
                        AIFeedback.add("Home", answer: line.0 + " " + line.1, good: false)
                        Task { await phrase.redo(m) }
                    } label: { Label("Passt nicht", systemImage: "hand.thumbsdown") }
                }
            }
            .padding(.top, 10)
            if let meta {
                Text(meta).font(.subheadline).foregroundStyle(.secondary).padding(.top, 12)
            }
            if !m.chips.isEmpty {
                HStack(spacing: 8) {
                    ForEach(m.chips, id: \.self) { c in
                        Button(c) { chip(c) }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Glow.ink)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(HomeTile.button, in: Capsule())
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 20)
            }
            if answersFirst(m) { actions(m).padding(.top, 22) }
        }
        .padding(.horizontal, 4)
    }

    // Nichts mehr zu tun oder nur abzuhaken: leiser Knopf
    private func soft(_ m: NowMoment) -> Bool {
        if case .tick? = m.step { return true }
        return m.kind == .reward
    }

    // Hauptknopf und leise Wege darunter
    @ViewBuilder private func actions(_ m: NowMoment) -> some View {
        VStack(spacing: 0) {
            if let a = m.action {
                // Nach dem Training ist nichts mehr zu tun: der Knopf bleibt leise
                Button(a) { act(m) }.buttonStyle(soft(m) ? AnyButtonStyle(SoftButtonStyle()) : AnyButtonStyle(NowPrimaryStyle()))
            } else if let h = m.tour {
                TourActions(hint: h) { js in
                    Task {
                        _ = await engine.json(js)
                        await train.load(engine, force: true)
                        await week.load(engine)
                    }
                } plan: { tourPlan = h }
            }
            if !m.links.isEmpty {
                // Nein (erste) und „Hier wohne ich“ (zweite); volle Breite geteilt, damit nichts abgeschnitten wird
                HStack(spacing: 0) {
                    ForEach(Array(m.links.enumerated()), id: \.offset) { i, l in
                        Button {
                            withAnimation(.smooth) {
                                if let s = m.sport {
                                    state.ack(NowEngine.sportID(s))
                                } else if m.step == .mini { startTraining()
                                } else if m.kind == .reward {
                                    if let s = state.session { state.ack("r|" + s.sid) }
                                } else if m.kind == .sleepAsk {
                                    CoachManual.later(GlowrepShared.day(Date()))
                                    coach.recompute()
                                } else if m.kind == .flow {
                                    Task { _ = await engine.json("GW_FLOW.full()"); await train.load(engine, force: true) }
                                } else if m.kind == .back {
                                    state.ack("back|" + GlowrepShared.day(Date()))
                                } else if m.kind == .sportAsk {
                                    if let s = sports.newcomer { sports.decline(s.sport) }
                                } else if case .permission? = studio.ask, i == 0 { studio.later()
                                } else if case .permission? = studio.ask { studio.answerNo()
                                } else if i == 0 { studio.answerNo() } else { studio.answerHome() }
                            }
                        } label: {
                            // Tippfläche im Label: außen dran reagierte nur der Text (KI-Tester 2026-12-24)
                            Text(l).font(.subheadline.weight(.semibold))
                                .foregroundStyle(i == 0 && m.kind != .sleepAsk && m.kind != .sport ? Glow.ink : Color.secondary)
                                .fixedSize()
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let s = m.secondary {
                quiet(s) { if case .studio? = studio.ask { studio.answerYes() } else { studio.remember() } }
            } else if m.kind == .gym {
                quiet("Nicht im Studio", .secondary) { studio.leave() }
            }
            // Widersprechen, wenn das Leben dazwischenkommt
            let fresh: Bool = train.started == nil && train.finished == nil
            let running: Bool = train.started != nil && train.finished == nil
            if fresh ? (m.kind == .flow || train.left || [.training, .open, .gym, .phase].contains(m.kind)) : (!running && (m.kind == .flow || train.left)) {
                // nach dem Training geht es nur noch um den Sport: gleich zur Reihenfolge
                quiet("Passt heute nicht?") { if !fresh || train.left || train.flow?.phase == true { order = true } else { adjust = true } }
            }
        }
    }

    // Leiser Textknopf in voller Breite, die ganze Fläche reagiert
    private func quiet(_ title: String, _ color: Color = Glow.ink, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func checkPlace() {
        studio.check(planned: train.dayKey != nil && train.started == nil && train.finished == nil,
                     running: train.started != nil && train.finished == nil, trained: train.trained)
    }

    private func act(_ m: NowMoment) {
        switch m.kind {
        case .place:
            studio.answerYes()
        case .sleepAsk:
            withAnimation(.snappy) { nightAsk = true }
        case .sportAsk:
            guard let s = sports.newcomer else { return }
            Task {
                await sports.run("add(\(jsString(s.sport)))", engine)
                await train.load(engine, force: true)   // zählt ab jetzt für müde Muskeln
            }
        case .pause:
            endAsk = true
        case .back:
            engine.js("setDayAdj(0)")
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                await train.load(engine, force: true)
            }
        case .live:
            // „Weiter trainieren“ öffnet direkt das Training, nicht die Fitness-Übersicht (Jonas 2026-12-20)
            engine.js("(function(){try{liveOpen();}catch(e){}})()")
        case .reward where m.step == .more:
            guard let s = state.session else { return }
            Task {
                _ = await engine.json("GW_MINI.more(\(jsString(s.sid)))")
                await train.load(engine, force: true)
                await state.load(engine)     // nach 20 Minuten geht es nicht mehr weiter, dann verschwindet der Knopf
            }
        case .reward:
            if let s = state.session {
                state.ack("r|" + s.sid)
                engine.js("(function(){try{openSummary(\(jsString(s.sid)));showSheet();}catch(e){}})()")
            }
        case .sport:
            if let s = m.sport { openSport(s); state.ack(NowEngine.sportID(s)) }
        case .week:
            state.ack("w|" + week.week)
            review = true
        case .training, .open, .gym:
            if m.step == .mini { mini = true; return }
            // „Training starten“ startet wirklich, nicht erst in Fitness (KI-Tester 2026-12-24). „Training ansehen“ zeigt nur.
            guard m.action == "Training starten" else { showToday(); return }
            startTraining()
        case .flow:
            switch m.step {
            case .tick(let x)?: tick(x)
            case .start?: startTraining()
            case .short?: Task { _ = await engine.json("GW_FLOW.short(true)"); startTraining() }
            default: showToday()
            }
        default:
            showToday()
        }
    }

    private func chip(_ c: String) {
        guard let w = NowEngine.walk(coach.today, now: Date(), state: state) else { return }
        var d = UserDefaults.standard.dictionary(forKey: NowState.walksKey) as? [String: String] ?? [:]
        d[String(Int(w.start.timeIntervalSince1970))] = c
        UserDefaults.standard.set(d, forKey: NowState.walksKey)
        withAnimation(.smooth) { state.ack(NowEngine.walkID(w)) }
    }
}

// Satz in zwei Stufen: erster Teil kräftig, Rest grau. Blendet beim Öffnen weich ein.
struct NowSentence: View {
    let lead: String
    let rest: String
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 31
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var on = false

    var body: some View {
        var a = AttributedString(lead)
        a.foregroundColor = Color.primary
        var b = AttributedString(rest.isEmpty ? "" : " " + rest)
        b.foregroundColor = Color.secondary
        return Text(a + b)
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.4)
            .lineSpacing(1)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
            .animation(.smooth, value: lead + rest)
            .opacity(on ? 1 : 0)
            .blur(radius: on ? 0 : 8)
            .offset(y: on ? 0 : 10)
            .onAppear {
                if still { on = true } else { withAnimation(.smooth(duration: 0.7).delay(0.25)) { on = true } }
            }
    }
}

// Vierzackiger Funke mit leicht eingezogenen Seiten
struct NowSpark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2, k = R * 0.18
        var p = Path()
        p.move(to: CGPoint(x: c.x, y: c.y - R))
        p.addQuadCurve(to: CGPoint(x: c.x + R, y: c.y), control: CGPoint(x: c.x + k, y: c.y - k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + R), control: CGPoint(x: c.x + k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x - R, y: c.y), control: CGPoint(x: c.x - k, y: c.y + k))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - R), control: CGPoint(x: c.x - k, y: c.y - k))
        p.closeSubpath()
        return p
    }
}

// MARK: - Schlaf-Tipps am Abend (Jonas 2026-12-24: konkret statt „Zimmer kühl“). Quellen: docs/wissen/stand.md
struct SleepTips {
    let title: String
    let symbol: String
    let text: String

    static let room = "16 bis 18\u{00A0}°C"
    static let all: [SleepTips] = [
        SleepTips(title: "Zimmer: \(room)", symbol: "thermometer.medium",
                  text: "Zum Einschlafen sinkt deine Körpertemperatur, ein kühles Zimmer hilft dabei. Frierst du, sind auch 20\u{00A0}°C in Ordnung. Unter 16\u{00A0}°C droht Schimmel, über 25\u{00A0}°C wird der Schlaf messbar schlechter."),
        SleepTips(title: "Licht: 3 Stunden vorher dimmen", symbol: "lightbulb",
                  text: "Helles Licht am Abend hält wach. Nachts sollte es im Zimmer so dunkel wie möglich sein."),
        SleepTips(title: "Handy: nicht mit ins Bett", symbol: "iphone",
                  text: "In einer Umfrage unter 45.000 Studierenden ging jede Stunde Bildschirm im Bett mit etwa 24 Minuten weniger Schlaf einher."),
        SleepTips(title: "Dusche: warm, 1 bis 2 Stunden vorher", symbol: "shower",
                  text: "Danach kühlt der Körper schneller ab. In Studien schliefen Menschen so im Schnitt etwa 10 Minuten schneller ein.")
    ]
}

struct NowPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Glow.onInk)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .fixedSize(horizontal: false, vertical: true)   // nach frame, sonst wird der Knopf gestaucht; umbrechen statt „…“ bei großer Schrift
            .background(Glow.ink, in: RoundedRectangle(cornerRadius: 27, style: .continuous))   // einzeilig eine Kapsel, mehrzeilig bleibt der Text in der Form
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

// MARK: - Dein Weg: eine Kurve vom Start zum Ziel, durchgezogen bis heute, gepunktet danach

struct NowWegCurve: Shape {
    var down = false
    // Steigend für Aufbau, gespiegelt (fallend) fürs Abnehmen
    private static func y(_ v: CGFloat, _ h: CGFloat, _ down: Bool) -> CGFloat { (down ? 1 - v : v) * h }
    private static func ctrl(_ s: CGSize, _ down: Bool) -> [CGPoint] {
        [CGPoint(x: 0.03 * s.width, y: y(0.82, s.height, down)), CGPoint(x: 0.38 * s.width, y: y(0.82, s.height, down)),
         CGPoint(x: 0.58 * s.width, y: y(0.2, s.height, down)), CGPoint(x: 0.97 * s.width, y: y(0.16, s.height, down))]
    }
    static func point(_ t: Double, in s: CGSize, down: Bool = false) -> CGPoint {
        let c = ctrl(s, down), u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, cc = 3 * u * t * t, d = t * t * t
        return CGPoint(x: a * c[0].x + b * c[1].x + cc * c[2].x + d * c[3].x, y: a * c[0].y + b * c[1].y + cc * c[2].y + d * c[3].y)
    }
    func path(in r: CGRect) -> Path {
        let c = Self.ctrl(r.size, down)
        var p = Path()
        p.move(to: c[0])
        p.addCurve(to: c[3], control1: c[1], control2: c[2])
        return p
    }
}

// MARK: - Belohnung nach dem Training: Funken-Explosion, rollende Zahl, Eckdaten

// Geschafft: Satz wie immer, bei einem Rekord dazu eine Kachel mit der Zahl, die hochzählt, und dem Balken
// über den alten Bestwert hinaus. Beim ersten Öffnen einmal Konfetti. Darunter steht Home wie an jedem Tag.
struct NowRewardView: View {
    let session: NowSession
    var kurs: String?
    let seen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false
    @State private var value: Double = 0
    @State private var party = false
    @State private var since = Date()
    private static let partyKey = "glowrep.now.confetti"

    private var facts: String {
        let sets: String = "\(session.sets)\u{00A0}\(session.sets == 1 ? "Satz" : "Sätze")"
        let time: String = "\(session.minutes)\u{00A0}\(session.minutes == 1 ? "Minute" : "Minuten")"
        return "\(sets) in \(time)." + (kurs.map { " " + $0 } ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            NowSentence(lead: session.mini ? "Geschafft." : "\(session.title) geschafft.", rest: session.mini ? session.miniLine : facts).padding(.horizontal, 4).padding(.top, 10)
            if let b = session.best { best(b) }
        }
        .overlay(alignment: .top) {
            if party {
                NowConfetti()
                    .frame(height: 760)
                    .offset(y: -140)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.success, trigger: shown)
        .onAppear(perform: start)
        // Einmal in Ruhe gesehen reicht. Kürzer zählt nicht, Home baut sich beim Öffnen neu auf.
        .onDisappear { if Date().timeIntervalSince(since) > 3 { seen() } }
    }

    private func best(_ b: NowBest) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(NowState.num(value)).scaledFont(size: 42, weight: .semibold)
                    .monospacedDigit().contentTransition(.numericText(value: value))
                Text(b.unit).font(.body).foregroundStyle(.secondary)
            }
            .fixedSize()
            Text("\(b.name), neuer Rekord").font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            bar(b).padding(.top, 16)
        }
        .modifier(TileBack())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(b.name), neuer Rekord: \(NowState.num(b.value)) \(b.unit), vorher \(NowState.num(b.value - b.delta)) \(b.unit)")
    }

    // Der alte Bestwert als Strich, der Balken wächst darüber hinaus
    private func bar(_ b: NowBest) -> some View {
        let old: Double = b.value - b.delta
        let lo: Double = min(b.start ?? old * 0.8, old * 0.95)
        let span: Double = max(0.0001, b.value - lo)
        let oldF: Double = (old - lo) / span
        let fill: Double = max(0, min(1, (value - lo) / span))
        return VStack(spacing: 8) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(HomeTile.track)
                    Capsule().fill(Glow.ink).frame(width: max(8, g.size.width * CGFloat(fill)))
                    Rectangle().fill(HomeTile.card).frame(width: 2.5)
                        .offset(x: g.size.width * CGFloat(oldF) - 1)
                }
            }
            .frame(height: 8)
            HStack {
                Text("Vorher \(NowState.num(old))\u{00A0}\(b.unit)").fixedSize()
                Spacer(minLength: 8)
                Text("+\(NowState.num(b.delta))\u{00A0}\(b.unit)").fontWeight(.semibold).foregroundStyle(.primary).fixedSize()
            }
            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    private func start() {
        since = Date()
        // Konfetti nur beim ersten Öffnen dieses Trainings
        var seen = UserDefaults.standard.stringArray(forKey: Self.partyKey) ?? []
        let first = session.best != nil && !seen.contains(session.sid)
        if first { seen = Array((seen + [session.sid]).suffix(30)); UserDefaults.standard.set(seen, forKey: Self.partyKey) }
        guard let b = session.best else { shown = true; return }
        if still { shown = true; value = b.value; return }
        value = b.value - b.delta
        if first { party = true }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.55).delay(0.25)) { shown = true }
        withAnimation(.smooth(duration: 1.2).delay(0.35)) { value = b.value }
        if first { DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { withAnimation(.easeOut(duration: 0.4)) { party = false } } }
    }
}

// Konfetti in den App-Farben, fällt einmal über die Seite (Canvas, ohne eigene Zustände pro Teilchen)
struct NowConfetti: View {
    private struct Bit { let x: Double; let delay: Double; let speed: Double; let spin: Double; let sway: Double; let color: Color; let round: Bool; let size: Double }
    private let bits: [Bit]
    @State private var t0 = Date()

    init() {
        let cols: [Color] = [Color(red: 0.886, green: 0.345, blue: 0.180), Color(red: 0.290, green: 0.416, blue: 0.561),
                             Color(red: 0.184, green: 0.620, blue: 0.384), Color(red: 0.949, green: 0.702, blue: 0.239),
                             Color(red: 0.498, green: 0.608, blue: 0.741)]
        var g = SystemRandomNumberGenerator()
        bits = (0..<80).map { i in
            Bit(x: Double.random(in: 0...1, using: &g), delay: Double.random(in: 0...0.6, using: &g),
                speed: Double.random(in: 260...480, using: &g), spin: Double.random(in: -6...6, using: &g),
                sway: Double.random(in: 10...36, using: &g), color: cols[i % cols.count], round: i % 3 == 0,
                size: Double.random(in: 6...10, using: &g))
        }
    }

    var body: some View {
        TimelineView(.animation) { ctx in
            Canvas { c, size in
                let t = ctx.date.timeIntervalSince(t0)
                for b in bits {
                    let tt = t - b.delay
                    guard tt > 0 else { continue }
                    let y = -20 + tt * b.speed
                    guard y < size.height + 20 else { continue }
                    let x = b.x * size.width + sin(tt * 3 + b.x * 10) * b.sway
                    let fade = max(0, min(1, (size.height - y) / 160))
                    var cc = c
                    cc.opacity = fade
                    cc.translateBy(x: x, y: y)
                    cc.rotate(by: .radians(tt * b.spin))
                    let r = CGRect(x: -b.size / 2, y: -b.size * 0.8, width: b.size, height: b.round ? b.size : b.size * 1.6)
                    cc.fill(b.round ? Path(ellipseIn: r) : Path(roundedRect: r, cornerRadius: 2), with: .color(b.color))
                }
            }
        }
        .onAppear { t0 = Date() }
    }
}

// MARK: - Sätze von Apples Modell auf dem Gerät (ab iOS 26, Apple Intelligence)
// Die Regeln entscheiden, was gesagt wird. Das Modell formuliert nur neu. Antworten mit fremden Zahlen
// oder zu langen Sätzen werden verworfen, dann bleibt der Regel-Satz. Ältere iPhones: immer Regel-Satz.

@MainActor
final class NowPhrase: ObservableObject {
    static let shared = NowPhrase()
    // Schlüssel ohne Zahlen: „7 h 41 min“ wird zu „# h # min“. Früher hing an jeder Minute ein neuer Schlüssel,
    // die KI-Fassung kam meist zu spät und war nie zu sehen (Jonas 2026-12-15: „wirkt wie vorhin“).
    // Gespeichert: [erster Satz, Rest, Zahlen der Vorlage]; beim Zeigen kommen die aktuellen Zahlen hinein.
    @Published private(set) var lines: [String: [String]]
    private var busy: Set<String> = []
    private static let key = "glowrep.now.ai3"
    nonisolated static let offKey = "glowrep.now.aiOff"

    private init() {
        let today = GlowrepShared.day(Date())
        let all = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [String]] ?? [:]
        lines = all.filter { $0.key.hasPrefix(today) }
    }

    static func template(_ s: String) -> String {
        var out = "", inNum = false
        for ch in s {
            if ch.isASCII && ch.isNumber { if !inNum { out.append("#") }; inNum = true } else { out.append(ch); inNum = false }
        }
        return out
    }

    // Zahlen in Reihenfolge, so wie sie im Text stehen
    static func ordered(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        for ch in s {
            if ch.isASCII && ch.isNumber { cur.append(ch) } else if !cur.isEmpty { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    private func id(_ m: NowMoment) -> String {
        GlowrepShared.day(Date()) + "|" + m.kind.rawValue + "|" + Self.template(m.lead + "|" + m.rest + "|" + (m.meta ?? ""))
    }

    private func source(_ m: NowMoment) -> String { m.lead + " " + m.rest + " " + (m.meta ?? "") }

    // Liefert den Text und ob ihn das Modell auf dem iPhone formuliert hat (für das Funken-Zeichen)
    // Was in diesem Besuch schon als Regel-Satz zu sehen war, bleibt so (Jonas 2026-12-20: der Satz wechselte kurz nach
    // dem Öffnen sichtbar auf die KI-Fassung). Die KI-Fassung wird gespeichert und beim nächsten Öffnen gleich gezeigt.
    private var plain: Set<String> = []
    func newVisit() { plain = [] }

    // Diese Sätze bleiben immer, wie sie sind. Aus „Danach deine Reha“ machte das Modell „Mach zuerst ohne Geräte“
    // (Jonas 2026-12-25), deshalb gilt das auch für das Programm der Ausnahme und die Reihenfolge des Tages.
    static func mayRephrase(_ m: NowMoment) -> Bool { !m.asks && ![.reward, .sport, .phase, .flow, .done].contains(m.kind) }

    func line(_ m: NowMoment) -> (String, String, Bool) {
        guard Self.mayRephrase(m) else { return (m.lead, m.rest, false) }
        let k = id(m)
        if plain.contains(k) { return (m.lead, m.rest, false) }
        guard !UserDefaults.standard.bool(forKey: Self.offKey), let l = lines[k], l.count == 3 else { plain.insert(k); return (m.lead, m.rest, false) }
        let old = l[2].isEmpty ? [] : l[2].components(separatedBy: ","), cur = Self.ordered(source(m))
        guard old.count == cur.count else { return (m.lead, m.rest, false) }
        var map: [String: String] = [:]
        for (o, c) in zip(old, cur) {
            if let had = map[o], had != c { return (m.lead, m.rest, false) }
            map[o] = c
        }
        func fill(_ s: String) -> String {
            var out = "", num = ""
            func flush() { if !num.isEmpty { out += map[num] ?? map[String(num.drop(while: { $0 == "0" }))] ?? num; num = "" } }
            for ch in s { if ch.isASCII && ch.isNumber { num.append(ch) } else { flush(); out.append(ch) } }
            flush()
            return out
        }
        return (fill(l[0]), fill(l[1]), true)
    }

    func refine(_ m: NowMoment) async {
        let k = id(m)
        guard lines[k] == nil, !busy.contains(k), !UserDefaults.standard.bool(forKey: Self.offKey), Self.mayRephrase(m) else { return }
        busy.insert(k)
        defer { busy.remove(k) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let a = await NowModel.attempt(m)
            if let r = a.line, let bad = Self.problem(r, m) {
                Self.log("Verworfen: \(bad). Vorschlag war: „\(r.0) \(r.1)“")
            } else if let r = a.line {
                lines[k] = [r.0, r.1, Self.ordered(source(m)).joined(separator: ",")]
                UserDefaults.standard.set(lines, forKey: Self.key)
                Self.log("Formuliert: „\(r.0) \(r.1)“")
            } else {
                Self.log(a.why ?? "Keine Antwort")
            }
        }
        #endif
    }

    // „Anders formulieren“: gespeicherte Fassung verwerfen und neu fragen
    func redo(_ m: NowMoment) async {
        plain.remove(id(m))
        lines[id(m)] = nil
        UserDefaults.standard.set(lines, forKey: Self.key)
        await refine(m)
    }

    // Letzter Versuch, für Einstellungen > Apple-KI (warum kein Funken zu sehen ist)
    nonisolated static let logKey = "glowrep.now.ai.log"
    static func log(_ s: String) {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"
        UserDefaults.standard.set(f.string(from: Date()) + " Uhr: " + s, forKey: logKey)
    }

    // Test aus den Einstellungen: ein Beispiel-Hinweis, ohne Cache
    func test() async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let m = NowMoment(kind: .rest, label: "Ruhetag", lead: "Heute ist Ruhetag.", rest: "Ein Spaziergang hält dich locker in Bewegung.",
                              meta: "Morgen: Ganzkörper um 16:30 Uhr")
            let a = await NowModel.attempt(m)
            guard let r = a.line else { return a.why ?? "Keine Antwort" }
            if let bad = Self.problem(r, m) { return "Antwort kam, wurde aber verworfen: \(bad). „\(r.0) \(r.1)“" }
            return "Klappt: „\(r.0) \(r.1)“"
        }
        #endif
        return "Braucht iOS 26."
    }

    // Alte Prüfung, aber mit Grund
    static func problem(_ r: (String, String), _ m: NowMoment) -> String? {
        let lead = r.0.trimmingCharacters(in: .whitespacesAndNewlines), rest = r.1.trimmingCharacters(in: .whitespacesAndNewlines)
        if lead.isEmpty { return "erster Satz leer" }
        if lead.count > 60 { return "erster Satz zu lang" }
        if rest.count > 160 { return "Rest zu lang" }
        if (lead + rest).contains("!") { return "Ausrufezeichen" }
        let known = numbers(m.lead + " " + m.rest + " " + (m.meta ?? ""))
        let extra = numbers(lead + " " + rest).subtracting(known)
        if !extra.isEmpty { return "neue Zahl " + extra.sorted().joined(separator: ", ") }
        // Keine erfundenen Zeitangaben: das Modell machte aus einem Ruhetag „Ende der Woche.“ (Jonas 2026-12-24)
        let days = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag", "gestern", "morgen"]
        let spans = ["woche", "monat", "wochenende", "abend", "mittag", "nacht", "stunde", "minute"]
        let src = (m.lead + " " + m.rest + " " + (m.meta ?? "")).lowercased(), out = (lead + " " + rest).lowercased()
        if let w = (days + spans).first(where: { out.contains($0) && !src.contains($0) }) { return "neue Zeitangabe: \(w)" }
        // Beim Tausch müssen die Tage genau dieselben sein wie in der Vorlage
        if m.kind == .tour, let w = (days + ["heute"]).first(where: { src.contains($0) != out.contains($0) }) { return "anderer Tag: \(w)" }
        return nil
    }

    // Ziffernfolgen ohne führende Nullen („03“ und „3“ gelten als gleich)
    static func numbers(_ s: String) -> Set<String> {
        var out = Set<String>(), cur = ""
        func flush() {
            guard !cur.isEmpty else { return }
            let t = String(cur.drop(while: { $0 == "0" }))
            out.insert(t.isEmpty ? "0" : t)
            cur = ""
        }
        for ch in s {
            if ch.isASCII && ch.isNumber { cur.append(ch) } else { flush() }
        }
        flush()
        return out
    }

    static func valid(_ r: (String, String), _ m: NowMoment) -> Bool { problem(r, m) == nil }

}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct NowLine {
    @Guide(description: "Kurzer erster Satz, höchstens sechs Wörter, endet mit einem Punkt.")
    var lead: String
    @Guide(description: "Ein oder zwei kurze Sätze, zusammen höchstens 18 Wörter.")
    var rest: String
}

@available(iOS 26.0, *)
enum NowModel {
    static func phrase(_ m: NowMoment) async -> (String, String)? { await attempt(m).line }

    // Mit Grund, falls es nicht klappt (für den Test in Einstellungen > Apple-KI)
    static func attempt(_ m: NowMoment) async -> (line: (String, String)?, why: String?) {
        switch SystemLanguageModel.default.availability {
        case .available: break
        case .unavailable(let r): return (nil, "Modell nicht bereit (\(r))")
        }
        let session = CeladoAI.session(instructions: """
        Du bist der ruhige Coach der Fitness-App celado. Du formulierst einen vorgegebenen Hinweis neu: freundlich, \
        direkt, in Du-Form, auf Deutsch, ohne Ausrufezeichen, ohne Emojis, ohne Fachbegriffe. Erfinde keine Fakten. \
        Übernimm Zahlen, Uhrzeiten und Namen genau so wie vorgegeben und füge keine neuen hinzu.
        """)
        let prompt = "Moment: \(m.label)\nHinweis: \(m.lead) \(m.rest)" + (m.meta.map { "\nZusatz: \($0)" } ?? "")
        do {
            let r = try await session.respond(to: prompt, generating: NowLine.self)
            return ((r.content.lead.trimmingCharacters(in: .whitespacesAndNewlines), r.content.rest.trimmingCharacters(in: .whitespacesAndNewlines)), nil)
        } catch {
            return (nil, "Fehler des Modells: \(error)")
        }
    }
}
#endif

// MARK: - Persönliche Mitteilungen (Jonas 2026-12-15)
// „Training heute“ zur geplanten Uhrzeit und „Bald ins Bett“ zur Abschalt-Zeit, je für die nächsten 3 Tage.
// Nur wenn Mitteilungen schon erlaubt sind (keine neue Abfrage). Auf iPhones mit Apple Intelligence
// formuliert Apples Modell den Text persönlicher; neue Zahlen werden verworfen (NowPhrase.valid).

@MainActor
enum NowNotes {
    nonisolated static let trainKey = "glowrep.note.train"
    nonisolated static let bedKey = "glowrep.note.bed"
    nonisolated static let weekKey = "glowrep.note.week"   // Wochenrückblick, erst nach Einschalten
    nonisolated static let backKey = "glowrep.note.back"   // „Es geht weiter“ nach einer Ausnahme
    private static let prefix = "glowrep.note."
    private static var last = Date.distantPast

    static func on(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    static func schedule(_ engine: GlowrepEngine, force: Bool = false) async {
        guard force || Date().timeIntervalSince(last) > 600 else { return }
        last = Date()
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let st = await center.notificationSettings().authorizationStatus
        guard st == .authorized || st == .provisional else { return }
        let now = Date(), cal = Calendar.current
        var cache: [String: (String, String)] = [:]

        if on(trainKey) {
            let js = """
            (function(){var out=[],c=calTimes();for(var i=0;i<3;i++){var d=addDays(today(),i),k=dayKeyFor(d);if(!(k in DAYS))continue;
              var wd=parseISO(d).getDay(),s=S.sessions[sidFor(d,k)];
              out.push({d:d,title:dayName(k,d).replace(' ohne Geräte',''),time:GW_FLOW.at(d)||(window.calT&&calT('k:'+k))||((wd===0||wd===6)?c.we:c.wk),n:dayItems(k,d).length,done:!!(s&&(s.started||s.finished))});}
              return out;})()
            """
            for x in await engine.json(js) as? [[String: Any]] ?? [] {
                guard (x["done"] as? Bool) != true, let d = x["d"] as? String, let time = x["time"] as? String,
                      let at = GlowrepShared.date(d, time: time), at > now else { continue }
                let title = x["title"] as? String ?? "Dein Training", n = (x["n"] as? NSNumber)?.intValue ?? 0
                let rule = ("\(title) steht an.", n > 0 ? "\(n) Übungen warten auf dich. Tippe, um zu starten." : "Tippe, um zu starten.")
                let text: (String, String)
                if let c = cache[title] { text = c } else { text = await phrase(rule, label: "Training heute"); cache[title] = text }
                add(center, id: prefix + "train." + d, title: text.0, body: text.1, at: at)
            }
        }
        if on(bedKey) {
            let d = UserDefaults.standard
            let wake = d.object(forKey: SleepPlan.wakeKey) as? Int ?? 420, wind = d.object(forKey: SleepPlan.windKey) as? Int ?? 30
            let need = SleepPlan.tonight().total
            for i in 0..<3 {
                guard let day = cal.date(byAdding: .day, value: i + 1, to: cal.startOfDay(for: now)),
                      let w = cal.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: day) else { continue }
                let bed = w.addingTimeInterval(-need * 60), at = bed.addingTimeInterval(-Double(wind) * 60)
                guard at > now else { continue }
                let rule = ("Bald ins Bett.", "Um \(CoachMath.clock(bed)) hinlegen, dann schläfst du \(CoachMath.hm(need)) bis \(CoachMath.clock(w)).")
                let text: (String, String)
                if let c = cache["bed"] { text = (c.0, rule.1) } else { text = await phrase(rule, label: "Abend"); cache["bed"] = text }
                add(center, id: prefix + "bed." + GlowrepShared.day(at), title: text.0, body: i == 0 ? text.1 : rule.1, at: at)
            }
        }
        if on(backKey), let p = await PhaseState.load(engine), let last = GlowrepShared.date(p.to, time: "09:00"),
           let at = cal.date(byAdding: .day, value: 1, to: last), at > now {
            add(center, id: prefix + "back", title: "Dein Plan geht weiter.", body: "\(p.label) ist vorbei. Schau, was heute ansteht.", at: at)
        }
        if UserDefaults.standard.bool(forKey: weekKey),
           let at = cal.nextDate(after: now, matching: DateComponents(hour: 18, minute: 0, weekday: 1), matchingPolicy: .nextTime) {
            add(center, id: prefix + "week." + GlowrepShared.day(at), title: "Deine Woche ist fertig.", body: "Der Rückblick steht auf Home.", at: at)
        }
    }

    private static func add(_ c: UNUserNotificationCenter, id: String, title: String, body: String, at: Date) {
        let n = UNMutableNotificationContent()
        n.title = title
        n.body = body
        QuietHours.soften(n, at: at)
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        c.add(UNNotificationRequest(identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }

    // Regel-Text, auf passenden iPhones von Apples Modell persönlicher formuliert
    private static func phrase(_ rule: (String, String), label: String) async -> (String, String) {
        let m = NowMoment(kind: .training, label: label, lead: rule.0, rest: rule.1)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), !UserDefaults.standard.bool(forKey: NowPhrase.offKey), let r = await NowModel.phrase(m), NowPhrase.valid(r, m) {
            return r
        }
        #endif
        return rule
    }
}


// MARK: - Tagesform als Wort (Jonas 2026-12-19: Idee aus Apples neuer Health-App, eigener Stil)
// Vier Stufen aus der bestehenden Tagesempfehlung (CoachToday.level): -1 Pause, 0 leichter, 1 wie geplant, 2 steigern.
enum TagesStufe: Int, CaseIterable {
    case schonen = -1, locker = 0, bereit = 1, vollekraft = 2

    var word: String {
        switch self {
        case .schonen: return "Schonen"
        case .locker: return "Locker"
        case .bereit: return "Bereit"
        case .vollekraft: return "Volle Kraft"
        }
    }
    var key: String {
        switch self {
        case .schonen: return "schonen"
        case .locker: return "locker"
        case .bereit: return "bereit"
        case .vollekraft: return "vollekraft"
        }
    }

    static func from(_ t: CoachToday?) -> TagesStufe? { t?.level.flatMap { TagesStufe(rawValue: $0) } }

    // Für die Uhr (Komplikation) und Widgets: App Group, Schlüssel siehe Absprache mit dem Uhr-Thread
    static let sharedKey = "celado.tagesform"
    static let nextKey = "celado.tagesform.next"
    static func publish(_ s: TagesStufe?, next: String?) {
        let d = GlowrepShared.groupDefaults ?? UserDefaults.standard
        d.set(s?.key, forKey: sharedKey)
        d.set(next, forKey: nextKey)
    }
}
