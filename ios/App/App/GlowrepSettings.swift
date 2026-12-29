import SwiftUI
import Charts
import UIKit
import EventKit

// Plan: Daten, Woche, Training bearbeiten. Die Einstellungen stehen in GlowrepSettingsPages.swift.

// Text sicher als JavaScript-String einsetzen
func jsString(_ s: String) -> String {
    guard let d = safeJSONData([s]), let t = String(data: d, encoding: .utf8) else { return "''" }
    return String(t.dropFirst().dropLast())
}

extension GlowrepEngine {
    // JavaScript ausführen und JSON zurückbekommen
    func json(_ expr: String) async -> Any? {
        guard let s = await evaluate("(function(){try{return JSON.stringify(\(expr));}catch(e){return '';}})()"),
              let d = s.data(using: .utf8) else { return nil }
        // Auch einzelne Werte (true, 3): ohne diese Option kam ein Bool immer als nil an
        let v = try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed)
        return v is NSNull ? nil : v
    }
    // Profil ändern und speichern; die Web-App rechnet und synchronisiert danach selbst
    func saveProfile(_ js: String) {
        self.js("(function(){try{\(js);persist('profile');if(S.tab==='today')renderToday();else if(S.tab==='setup')renderSetup();window.dataChanged&&dataChanged();}catch(e){}})()")
    }
    // Die Einführung blendet die Web-Ansicht ein; ihr Ende meldet die Web-App nicht von selbst
    func watchTour() {
        js("""
        (function(){if(window.__glowTourWatch)return;window.__glowTourWatch=1;
          var f=function(){var on=!!document.querySelector('.tour.show');if(document.body.classList.contains('tour-open')!==on)document.body.classList.toggle('tour-open',on);};
          new MutationObserver(f).observe(document.body,{attributes:true,subtree:true,attributeFilter:['class']});f();})()
        """)
    }
}

// MARK: - Plan-Tab: Kacheln direkt änderbar (Gewicht, Ziel, Trainingsplan, Reha, Schmerzskala)

@MainActor
final class PlanBoardData: ObservableObject {
    @Published var bw: Double?
    @Published var bwFrom = ""     // Herkunft der neuesten Messung: „health“ oder leer (selbst eingetragen)
    @Published var bwWhen = ""     // „heute“, „gestern“ oder „3. Dez“
    @Published var goalW: Double?
    @Published var start: Double?
    @Published var series: [Double] = []
    @Published var trend: [(Date, Double)] = []   // Gewichtseinträge mit Datum, für die Prognose
    @Published var goal = ""
    @Published var until = ""
    @Published var pct: Double?
    @Published var goalsDone = 0
    @Published var goalsAll = 0
    @Published var days: [Int: String] = [:]    // Wochentag → Tag-Kürzel (A, B … oder Y für Yoga)
    @Published var reha = false
    @Published var areas: [String] = []
    @Published var groin = false
    @Published var pains: [Int] = []
    @Published var lastPainDate = ""
    @Published var copen = 1
    @Published var planWeek = 0     // „Woche X“ aus der Web-Engine (goalWeek), gleich wie im Fitness-Tab und auf Home
    @Published var planStart: Date?   // Beginn des Ziel-Zeitraums (S.profile.plan.date)
    @Published var weeks = 0          // Länge des Ziel-Zeitraums in Wochen
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        let expr = """
        (function(){var P=S.profile.plan||{},g=(GA_Q.find(function(x){return x.k==='goal';})||{o:[]}).o.find(function(o){return o[0]===P.goal;});
          var until='';if(P.date&&P.span){var d=parseISO(P.date);d.setDate(d.getDate()+7*(+P.span));until=d.getDate()+'. '+MON_S[d.getMonth()];}
          var ov=overall(),days={};Object.keys(WD_MAP).forEach(function(w){var k=WD_MAP[w];if(k&&(DAYS[k]||k==='Y'))days[w]=k;});
          var pain=sessionsSorted().filter(function(x){return x[1].pain!=null;}).map(function(x){return [x[1].date,x[1].pain];})
            .concat((S.profile.checks||[]).filter(function(c){return c.pain!=null;}).map(function(c){return [c.d,c.pain];})).sort(function(a,b){return a[0]<b[0]?-1:1;});
          var bl=(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}).pop();
          var bwWhen=!bl?'':bl.d===today()?'heute':bl.d===addDays(today(),-1)?'gestern':shortDate(bl.d);
          return {bw:num(bwNow()),bwFrom:bl&&bl.src||'',bwWhen:bwWhen,goalW:num(bwGoalVal()),start:num(S.profile.bwStart),series:(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}).slice(-10).map(function(x){return +x.kg;}),
            trend:(S.profile.bw||[]).slice().sort(function(a,b){return a.d<b.d?-1:1;}).slice(-40).map(function(x){return [x.d,+x.kg];}),
            goal:g?g[1]:'',until:until,pct:ov.pct,done:ov.done,n:ov.n,days:days,reha:rehaOn(),areas:rehaAreas().map(function(a){return REHA[a].t;}),groin:hasGroin(),
            pains:pain.slice(-10).map(function(x){return x[1];}),last:pain.length?shortDate(pain[pain.length-1][0]):'',copen:S.profile.copen||1,pdate:P.date||'',span:+P.span||0,pweek:(function(){var g=goalWeek(today());return g.pre?0:g.w;})()};})()
        """
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        func n(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        bw = n(o["bw"]); goalW = n(o["goalW"]); start = n(o["start"])
        bwFrom = o["bwFrom"] as? String ?? ""; bwWhen = o["bwWhen"] as? String ?? ""
        series = (o["series"] as? [Any] ?? []).compactMap { n($0) }
        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.dateFormat = "yyyy-MM-dd"
        trend = (o["trend"] as? [Any] ?? []).compactMap { e in
            guard let a = e as? [Any], a.count == 2, let ds = a[0] as? String, let d = iso.date(from: ds), let kg = n(a[1]) else { return nil }
            return (d, kg)
        }
        goal = o["goal"] as? String ?? ""
        until = o["until"] as? String ?? ""
        pct = n(o["pct"])
        goalsDone = Int(n(o["done"]) ?? 0); goalsAll = Int(n(o["n"]) ?? 0)
        var d: [Int: String] = [:]
        for (k, v) in o["days"] as? [String: Any] ?? [:] { if let w = Int(k), let s = v as? String { d[w] = s } }
        days = d
        reha = o["reha"] as? Bool ?? false
        areas = o["areas"] as? [String] ?? []
        groin = o["groin"] as? Bool ?? false
        pains = (o["pains"] as? [Any] ?? []).compactMap { n($0).map { Int($0) } }
        lastPainDate = o["last"] as? String ?? ""
        copen = Int(n(o["copen"]) ?? 1)
        planStart = (o["pdate"] as? String).flatMap { iso.date(from: $0) }
        weeks = Int(n(o["span"]) ?? 0)
        planWeek = Int(n(o["pweek"]) ?? 0)
        loaded = true
    }
}

// MARK: - Aufwärmen: Auswahl mit Bildern wie bei den Sportarten

struct WarmRow: View {
    let node: UINode
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 13) {
                LineSymbol(name: "flame", weight: .regular)
                Text("Aufwärmen").foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(node.str("value") ?? "").foregroundStyle(Glow.sub).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $open) { WarmPicker() }
    }
}

// Abwechslung (Übungen wöchentlich variieren) direkt als Schalter in der Zeile
struct RotateRow: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var on = false
    private var saved: Bool { node.str("value") == "An" }
    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 13) {
                LineSymbol(name: "shuffle", weight: .regular)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Abwechslung").foregroundStyle(.primary)
                    Text("Übungen wöchentlich variieren").font(.footnote).foregroundStyle(Glow.sub)
                }
            }
        }
        .tint(Glow.toggle)
        .onAppear { on = saved }
        .onChange(of: saved) { _, v in on = v }
        .onChange(of: on) { _, v in
            guard v != saved else { return }
            engine.saveProfile("S.profile.rotate=\(v)")
        }
    }
}

struct WarmPicker: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var sel = "erg"
    @State private var mob = true
    @State private var loaded = false

    static let options: [(String, String, String, String)] = [
        ("erg", "Rad-Ergometer", "figure.indoor.cycle", "5 bis 10 Minuten locker treten"),
        ("crosstrainer", "Crosstrainer", "figure.elliptical", "Schonend für die Gelenke"),
        ("treadincline", "Laufband", "figure.walk", "Zügig, gern bergauf"),
        ("stepper", "Stepper", "figure.stair.stepper", "Gleichmäßiges Tempo"),
        ("rower", "Rudergerät", "figure.rower", "Beine und Rücken"),
        ("sets", "Aufwärmsätze", "dumbbell", "2 leichte Sätze"),
        ("none", "Direkt los", "bolt", "Kein extra Aufwärmen")
    ]
    private struct Option: Identifiable { let id: String; let title: String; let symbol: String; let sub: String }
    private var rows: [Option] { Self.options.map { Option(id: $0.0, title: $0.1, symbol: $0.2, sub: $0.3) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "Wie wärmst du dich auf?", meaning: "Das steht dann vor jedem Training.")
                    RowCard(rows) { o in
                        Button { sel = o.id; save() } label: {
                            LineRow(title: o.title, sub: o.sub, symbol: o.symbol) { PickMark(on: sel == o.id) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(sel == o.id ? .isSelected : [])
                    }
                    LineCard { SwitchRow(title: "Mobilisation dazu", sub: "Waden, Hüfte und Brustwirbelsäule, etwa 5 Minuten", on: $mob) }
                    Button("Fertig") { dismiss() }.buttonStyle(NowPrimaryStyle()).padding(.top, 4)
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .sensoryFeedback(.selection, trigger: sel)
        .task {
            if let o = await engine.json("{w:S.profile.warm||'erg',m:S.profile.mob!==false}") as? [String: Any] {
                sel = o["w"] as? String ?? "erg"; mob = o["m"] as? Bool ?? true
            }
            loaded = true
        }
        .onChange(of: mob) { _, v in if loaded { engine.saveProfile("S.profile.mob=\(v)") } }
    }

    private func save() { if loaded { engine.saveProfile("S.profile.warm=\(jsString(sel))") } }
}

// Tempo beim Gewicht: Trend der letzten 6 Wochen (lineare Regression), eine Rechnung für Plan und Trends.
// Erst ab 3 Messungen über mindestens 10 Tage.
enum WeightPace {
    static func perWeek(_ all: [(Date, Double)]) -> Double? {
        let since = Date().addingTimeInterval(-42 * 86400)
        let pts = all.filter { $0.0 >= since }
        guard pts.count >= 3, let first = pts.first?.0, let last = pts.last?.0,
              last.timeIntervalSince(first) >= 10 * 86400 else { return nil }
        let xs: [Double] = pts.map { $0.0.timeIntervalSince(first) / 86400 }
        let ys: [Double] = pts.map { $0.1 }
        let mx: Double = xs.reduce(0, +) / Double(xs.count)
        let my: Double = ys.reduce(0, +) / Double(ys.count)
        var sxx = 0.0, sxy = 0.0
        for i in xs.indices {
            sxx += (xs[i] - mx) * (xs[i] - mx)
            sxy += (xs[i] - mx) * (ys[i] - my)
        }
        return sxx > 0 ? sxy / sxx * 7 : nil
    }
}

// Alter Wert beim Antippen markiert: die neue Zahl ersetzt ihn, statt davor zu landen („66,569,5“, KI-Tester 2026-12-24)
extension View {
    func selectsAllOnFocus() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
            guard let f = n.object as? UITextField else { return }
            DispatchQueue.main.async { f.selectAll(nil) }
        }
    }
}

// MARK: - Trainingsplan-Seite: Woche planen (Jonas 2026-12-08, Entwurf 2–4)
// „Diese Woche“ / „Nächste“ ändern nur die jeweilige Woche (profile.ovr/ovm/ovt), „Jede Woche“ den festen Plan.
// Ein Training gedrückt halten und auf einen anderen Tag ziehen. Freier Tag: einfach verschoben. Steht dort schon
// ein Training: kurze Frage (Tauschen / Ersetzen). Uhrzeit antippen zum Ändern. Mit Kalender-Erlaubnis zeigt die
// Seite Überschneidungen mit Terminen und schlägt freie Zeiten vor (GlowrepCalendarCheck).

struct PlanDay: Identifiable, Equatable {
    let id: String          // Datum (Woche) oder Wochentag (fester Plan)
    let wd: Int
    let d: Int?
    let key: String?
    let title: String
    let n: Int
    let min: Int
    let time: String?
    let own: Bool
    let past: Bool
    let today: Bool
    let logged: Bool
    let moved: String?
    let acts: [String]
    let lt: String?        // erledigter Tag: was wirklich trainiert wurde (Web loggedDay)
    let sport: String?     // Sportart am Ruhetag, für das Bild
    let phase: Bool        // gehört zu „Alltag anders?“: geändert wird im Blatt, nicht durch Ziehen
    let live: Bool         // Training läuft gerade: noch nicht erledigt, aber auch nicht mehr zu verschieben
    var locked: Bool { past || logged || phase || live }

    init(_ o: [String: Any], base: Bool) {
        wd = (o["wd"] as? NSNumber)?.intValue ?? 0
        id = base ? "\(wd)" : (o["date"] as? String ?? "")
        d = (o["d"] as? NSNumber)?.intValue
        key = o["key"] as? String
        title = o["title"] as? String ?? ""
        n = (o["n"] as? NSNumber)?.intValue ?? 0
        min = (o["min"] as? NSNumber)?.intValue ?? 0
        time = o["time"] as? String
        own = o["own"] as? Bool ?? false
        past = o["past"] as? Bool ?? false
        today = o["today"] as? Bool ?? false
        logged = o["logged"] as? Bool ?? false
        phase = o["phase"] as? Bool ?? false
        live = o["live"] as? Bool ?? false
        moved = o["moved"] as? String
        sport = o["sp"] as? String
        acts = o["acts"] as? [String] ?? []
        lt = o["lt"] as? String
    }
}

// Kalender: liest nur Zeiten und Titel eigener Termine, nichts wird geschrieben
@MainActor
final class GlowrepCalendarCheck: ObservableObject {
    static let shared = GlowrepCalendarCheck()
    // @Published statt @AppStorage: @AppStorage in einem ObservableObject meldet keine Änderung an die Ansichten
    @Published var on = UserDefaults.standard.bool(forKey: "glow.calCheck") {
        didSet { UserDefaults.standard.set(on, forKey: "glow.calCheck"); cache = [:] }
    }
    @Published var allowed = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    private let store = EKEventStore()
    /// Termine je Tag, gemerkt bis sich der Kalender ändert (die Plan-Woche fragt sonst bei jedem Bild,
    /// beim Ziehen also 7 Kalenderabfragen pro Bild)
    private var cache: [String: (at: Date, events: [EKEvent])] = [:]
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            Task { @MainActor in GlowrepCalendarCheck.shared.cache = [:] }
        }
    }

    func enable() async -> Bool {
        let ok = (try? await store.requestFullAccessToEvents()) ?? false
        allowed = ok; on = ok
        return ok
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    func start(_ date: String, _ hm: String) -> Date? {
        Self.stamp.date(from: "\(date) \(hm)")
    }

    // Termine des Tages ohne ganztägige und ohne die abonnierten celado-Trainings
    func events(on date: String) -> [EKEvent] {
        guard on, allowed, let d0 = start(date, "00:00") else { return [] }
        if let c = cache[date], Date().timeIntervalSince(c.at) < 60 { return c.events }
        // Tagesende über den Kalender (an Tagen mit Zeitumstellung hat der Tag 23 oder 25 Stunden)
        let d1 = Calendar.current.date(byAdding: .day, value: 1, to: d0) ?? d0.addingTimeInterval(86400)
        let pred = store.predicateForEvents(withStart: d0, end: d1, calendars: nil)
        let list = store.events(matching: pred).filter { e in
            !e.isAllDay && e.availability != .free
                && !(e.title ?? "").lowercased().hasPrefix("celado")
                && !e.calendar.title.lowercased().contains("celado") && !e.calendar.title.lowercased().contains("glowrep")
        }
        cache[date] = (Date(), list)
        return list
    }

    func conflict(_ day: PlanDay) -> EKEvent? {
        guard let t = day.time, day.key != nil, !day.locked, let s = start(day.id, t) else { return nil }
        let e = s.addingTimeInterval(Double(max(day.min, 15)) * 60)
        return events(on: day.id).first { $0.startDate < e && $0.endDate > s }
    }

    // freie Zeit am selben Tag: die nächste vor und die nächste nach dem Termin (06:00–22:00, 15-Minuten-Schritte)
    func freeSlots(_ day: PlanDay) -> (before: String?, after: String?) {
        guard let t = day.time, let s0 = start(day.id, t), let lo = start(day.id, "06:00"), let hi = start(day.id, "22:00") else { return (nil, nil) }
        let ev = events(on: day.id), len = Double(max(day.min, 15)) * 60
        let free: (Date) -> Bool = { s in s >= lo && s.addingTimeInterval(len) <= hi && !ev.contains { $0.startDate < s.addingTimeInterval(len) && $0.endDate > s } }
        var before: Date?, after: Date?
        var x = s0
        while x > lo { x = x.addingTimeInterval(-900); if free(x) { before = x; break } }
        x = s0
        while x < hi { x = x.addingTimeInterval(900); if free(x) { after = x; break } }
        // nicht in der Vergangenheit vorschlagen
        if let b = before, b < Date() { before = nil }
        return (before.map(CalendarSettings.hm), after.map(CalendarSettings.hm))
    }

    func freeAt(_ date: String, _ hm: String, minutes: Int) -> Bool {
        guard let s = start(date, hm) else { return false }
        let e = s.addingTimeInterval(Double(max(minutes, 15)) * 60)
        return !events(on: date).contains { $0.startDate < e && $0.endDate > s }
    }
}

// „Plan importieren“ liegt unten in den Aktions-Kacheln; nach dem Import lädt der Wochenplan neu
final class PlanImportTrigger: ObservableObject {
    static let shared = PlanImportTrigger()
    @Published var done = 0
    var applied = false     // Plan übernommen: Die Vorlagenwahl darunter schließt sich auch
}

// Unten auf „Mein Trainingsplan“: zwei gleich große Glas-Kacheln, Icon über kurzem Wort (Jonas 2026-12-09, Entwurf A)
struct PlanActions: View {
    let act: String?
    @EnvironmentObject var engine: GlowrepEngine
    @State private var importing = false
    var body: some View {
        LineCard {
            OpenRow(title: "Vorlage ändern", symbol: "square.grid.2x2") { engine.tap(act) }
            RowLine()
            OpenRow(title: "Plan importieren", symbol: "doc") { importing = true }
        }
        .sheet(isPresented: $importing, onDismiss: { PlanImportTrigger.shared.done += 1; PlanImportTrigger.shared.applied = false }) {
            PlanImportSheet().environmentObject(engine)
        }
    }
}

struct PlanWeekBoard: View {
    // compact: Plan-Hauptseite (Entwurf A, Jonas 2026-12-14). Kopf „Diese Woche“ mit Pfeil zur nächsten Woche statt
    // Umschalter, kein Hilfetext, Tippen auf ein Training öffnet den Trainingsplan.
    let compact: Bool
    let open: ((PlanDay) -> Void)?           // Übungen eines Trainings ansehen (Trainingsseite)
    init(compact: Bool = false, open: ((PlanDay) -> Void)? = nil) { self.compact = compact; self.open = open }
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var planFocus = PlanFocus.shared
    @ObservedObject private var cal = GlowrepCalendarCheck.shared
    @State private var mode = 0                 // 0 diese Woche, 1 nächste, 2 jede Woche
    @State private var days: [PlanDay] = []
    @State private var target: String?
    @State private var ask: (from: PlanDay, to: PlanDay)?
    @State private var asking = false
    @State private var timeFor: PlanDay?
    @State private var clash: PlanDay?
    @State private var stats = ""
    @ObservedObject private var importer = PlanImportTrigger.shared
    // Ziehen mit eigener Geste: in einer Liste würde .draggable alle Trainings der Zeile gleichzeitig anheben (Jonas 2026-12-09)
    @State private var dragID: String?
    @State private var dragOff: CGSize = .zero
    @State private var frames: [String: CGRect] = [:]
    @State private var dragStart: CGPoint = .zero
    @State private var landing = false            // Training liegt schon auf dem neuen Tag, die nächste Woche aus load() löst es ab
    @State private var moving = false
    @State private var phaseOpen = false         // Tag einer Ausnahme: öffnet „Alltag anders?“
    @State private var moveFor: PlanDay?          // Antippen: Blatt mit Uhrzeit, Tag-Kacheln, Nur diese/Jede Woche (Jonas 2026-12-16, Entwurf A)
    @Environment(\.dynamicTypeSize) private var typeSize

    private var base: Bool { mode == 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if compact {
                weekHead
            } else {
                Picker("Woche", selection: $mode) {
                    Text("Diese Woche").tag(0); Text("Nächste").tag(1); Text("Jede Woche").tag(2)
                }
                .modifier(SegmentStyle())
            }
            VStack(spacing: 0) {
                ForEach(days) { day in
                    row(day)
                        .overlay(alignment: .top) { if day.id != days.first?.id { RowLine() } }
                        .zIndex(dragID == day.id ? 1 : 0)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[day.id] = $0 }
                }
            }
            .padding(.horizontal, 16)
            .background(HomeTile.face, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            .animation(GlowMotion.swap, value: days)
            if compact { SmallPrint("Halte ein Training gedrückt und zieh es auf einen anderen Tag.") } else { footer }
        }
        .task(id: "\(mode)|\(engine.app?.str("title") ?? "")|\(engine.dataRev)") { await load() }
        // initial: Der Plan-Tab entsteht vielleicht erst durch den Tipp im Wochenrückblick
        .onChange(of: planFocus.openWeek, initial: true) { _, w in
            guard compact, let w else { return }
            mode = w
            planFocus.openWeek = nil
        }
        .onChange(of: asking) { _, open in if !open { askClosed() } }
        .confirmationDialog(askTitle, isPresented: $asking, titleVisibility: .visible) {
            if let a = ask {
                Button("Tauschen") { run(a.from, a.to, "swap") }
                if !base { Button("Ersetzen (\(label(a.to)) fällt aus)", role: .destructive) { run(a.from, a.to, "replace") } }
                DialogCancel()
            }
        } message: {
            if let a = ask { Text(base ? "\(label(a.from)) und \(label(a.to)) tauschen jede Woche die Tage." : "Tauschen: \(label(a.to)) rückt auf \(dayName(a.from)). Ersetzen: \(label(a.to)) fällt in dieser Woche aus.") }
        }
        .background { Color.clear.sheet(isPresented: $phaseOpen) { PhaseSheet(done: { await load() }).environmentObject(engine) } }
        .sheet(item: Binding(get: { timeFor }, set: { timeFor = $0 })) { d in
            TimeSheet(day: d, base: base) { hm in setTime(d, hm) }
                .presentationDetents([.large])
        }
        .sheet(item: Binding(get: { clash }, set: { clash = $0 })) { d in
            ClashSheet(day: d, week: days) { choice in resolve(d, choice) }
                .presentationDetents([.medium, .large])
        }
        .sensoryFeedback(.selection, trigger: target)
        .sensoryFeedback(.impact(weight: .medium), trigger: dragID) { _, new in new != nil }
        .onChange(of: importer.done) { Task { await load() } }
        .sheet(item: $moveFor) { day in
            MoveSheet(day: day, week: days, base: base, title: label(day),
                      save: { to, every, hm in applyMove(day, to, every, hm) },
                      skip: base || day.key == "Y" ? nil : { skip(day) },
                      showTraining: open == nil ? nil : { open?(day) })
                .presentationDetents([.large])
        }
    }

    private var askTitle: String {
        guard let a = ask else { return "" }
        return "Am \(dayName(a.to)) ist schon \(label(a.to))"
    }

    private func label(_ d: PlanDay) -> String { d.key == "Y" ? "Yoga" : planFocus.title(d.key ?? "") }

    // Kopf der kompakten Woche: „Diese Woche · 14.–20. Dez.“ und ein Pfeil zur nächsten Woche (und zurück)
    private var weekHead: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(mode == 0 ? "Diese Woche" : "Nächste Woche").font(.title3.weight(.semibold))
            Spacer()
            Text(range).font(.subheadline).foregroundStyle(Glow.sub).monospacedDigit()
            Button { withAnimation(GlowMotion.swap) { mode = mode == 0 ? 1 : 0 } } label: {
                Image(systemName: mode == 0 ? "chevron.right" : "chevron.left").symbolA11y(mode == 0 ? "chevron.right" : "chevron.left")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(mode == 0 ? "Nächste Woche" : "Diese Woche")
        }
        .padding(.leading, 6).padding(.top, 10)
    }

    private var range: String {
        let iso = DateFormatter(); iso.calendar = Calendar(identifier: .gregorian); iso.locale = Locale(identifier: "en_US_POSIX"); iso.dateFormat = "yyyy-MM-dd"
        guard let a = days.first.flatMap({ iso.date(from: $0.id) }), let b = days.last.flatMap({ iso.date(from: $0.id) }) else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "d."; let s = f.string(from: a)
        f.dateFormat = "d. MMM"
        let same = Calendar.current.isDate(a, equalTo: b, toGranularity: .month)
        if !same { let g = DateFormatter(); g.locale = f.locale; g.dateFormat = "d. MMM"; return "\(g.string(from: a))–\(f.string(from: b))" }
        return "\(s)–\(f.string(from: b))"
    }
    private func dayName(_ d: PlanDay) -> String { CalendarSettings.dayName(d.wd) }

    @ViewBuilder private func row(_ day: PlanDay) -> some View {
        HStack(spacing: 12) {
            VStack(spacing: 1) {
                Text(String(CalendarSettings.dayName(day.wd).prefix(2))).font(.footnote).foregroundStyle(Glow.sub)
                if let d = day.d {
                    Text("\(d)").font(.body.weight(day.today ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(day.today ? Color.primary : Glow.sub)
                }
            }
            .fixedSize()
            .frame(minWidth: 26)
            .opacity(day.past && !day.logged ? 0.55 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CalendarSettings.dayName(day.wd) + (day.today ? ", heute" : ""))
            slot(day)
        }
    }

    @ViewBuilder private func slot(_ day: PlanDay) -> some View {
        let hit: Bool = target == day.id
        let shape = RoundedRectangle(cornerRadius: HomeTile.nest(8), style: .continuous)
        Group {
            if let k = day.key {
                training(day, k)
                    .padding(.vertical, 10)
                    .background { if dragID == day.id { shape.fill(HomeTile.lift).padding(.horizontal, -8) } }
                    .opacity(day.past && !day.logged ? 0.55 : 1)
                    .contentShape(Rectangle())
                    .scaleEffect(dragID == day.id ? 1.03 : 1)
                    .shadow(color: .black.opacity(dragID == day.id ? 0.18 : 0), radius: 12, x: 0, y: 6)
                    .offset(dragID == day.id ? dragOff : .zero)
                    // Halten und ziehen als UIKit-Geste (HoldDrag): ab iOS 18 blockiert die SwiftUI-Geste sonst das Scrollen
                    .modifier(HoldDrag(began: { p in pickUp(day, p) }, changed: { p in dragTo(day, p) }, ended: { ok in release(day, ok) }))
                    .onTapGesture { tapped(day, k) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(named: "Verschieben") { if !day.locked { moveFor = day } }
                    .accessibilityAction(named: "Übungen ansehen") { if k != "Y", !day.phase { open?(day) } }
            } else {
                rest(day, hit)
            }
        }
        .overlay { if hit { shape.strokeBorder(Glow.ink, lineWidth: 2).padding(.vertical, 3).padding(.horizontal, -8) } }
    }

    private func tapped(_ day: PlanDay, _ k: String) {
        guard dragID == nil else { return }
        if day.phase { if !day.past { phaseOpen = true } }
        else if day.locked { if k != "Y" { open?(day) } }
        else { moveFor = day }
    }

    private func picture(_ day: PlanDay, _ k: String) -> String {
        k == "Y" ? "sport_yoga" : TrainingPicture.image(k == "_F" ? day.title : day.lt ?? planFocus.title(k))
    }

    // Name nie abschneiden (Jonas 2026-12-15): Titel und zweite Zeile dürfen umbrechen
    private func training(_ day: PlanDay, _ k: String) -> some View {
        let c = cal.conflict(day)
        let large: Bool = typeSize.isAccessibilitySize
        return HStack(spacing: 12) {
            RowPicture(name: picture(day, k), size: 48)
            VStack(alignment: .leading, spacing: 1) {
                Text(slotTitle(day, k)).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                if let c {
                    Button { clash = day } label: {
                        Label("\(CalendarSettings.hm(c.startDate)) \(c.title ?? "Termin")", systemImage: "exclamationmark.triangle")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Überschneidet sich, zeigt freie Zeiten")
                } else {
                    Text(meta(day)).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                }
                // Sport am selben Tag gehört dazu, auch neben dem Training (Nachttest 2026-12-26)
                if !day.acts.isEmpty {
                    Text("Dazu \(day.acts.joined(separator: ", "))").font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                }
                // große Schrift: Uhrzeit unter dem Namen statt daneben, damit der Name Platz hat
                if large { timeButton(day) }
            }
            Spacer(minLength: 4)
            if day.logged {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Glow.ink).accessibilityLabel("Erledigt")
            } else if day.live {
                Text("Läuft").font(.footnote.weight(.semibold)).foregroundStyle(Glow.sub).fixedSize()
            } else if !large {
                timeButton(day)
            }
        }
    }

    @ViewBuilder private func timeButton(_ day: PlanDay) -> some View {
        if let t = day.time, !day.locked {
            Button { timeFor = day } label: {
                Text(t).font(.body.monospacedDigit()).foregroundStyle(.primary).fixedSize()
                    .frame(minWidth: 50, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Uhrzeit \(t) ändern")
        }
    }

    // Ruhetag schmal und leise, mit Bild nur bei einer Sportart. Beim Ziehen wird er zur Ablage.
    private func rest(_ day: PlanDay, _ hit: Bool) -> some View {
        let text: String = hit ? "Hier ablegen" : day.acts.isEmpty ? "Ruhetag" : day.acts.joined(separator: ", ")
        return HStack(spacing: 12) {
            if let sp = day.sport { RowPicture(name: HomeTodayInfo.image(sp), size: 48) }
            Text(text)
                .font(.body.weight(hit || day.sport != nil ? .semibold : .regular))
                .foregroundStyle(hit ? Glow.ink : day.sport != nil ? Color.primary : Glow.sub)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: dragID != nil ? 60 : 48)
        .animation(GlowMotion.press, value: dragID)
        .opacity(day.past ? 0.55 : 1)
    }

    // Halten, dann ziehen: nur dieses eine Training hebt sich ab und folgt dem Finger
    private func pickUp(_ day: PlanDay, _ p: CGPoint) {
        guard !day.locked, dragID == nil else { return }
        dragStart = p
        withAnimation(GlowMotion.press) { dragID = day.id }
    }

    private func dragTo(_ day: PlanDay, _ p: CGPoint) {
        guard dragID == day.id else { return }
        dragOff = CGSize(width: p.x - dragStart.x, height: p.y - dragStart.y)
        let hit = frames.first { $0.key != day.id && $0.value.contains(p) }?.key
        let ok = hit.flatMap { h in days.first { $0.id == h } }.map { !$0.locked } ?? false
        let t = ok ? hit : nil
        if t != target { target = t }
    }

    private func release(_ day: PlanDay, _ ok: Bool) {
        guard dragID == day.id else { return }
        guard ok, let t = target, let to = days.first(where: { $0.id == t }), day.key != nil, !day.locked else { putBack(); return }
        // Gleich auf dem neuen Tag landen. dragID bleibt, bis die neue Woche da ist, sonst spränge das Training erst zurück.
        let down: CGFloat = (frames[t]?.minY ?? 0) - (frames[day.id]?.minY ?? 0)
        withAnimation(GlowMotion.swap) { dragOff = CGSize(width: 0, height: down); target = nil }
        drop(day, on: to)
    }

    // Rückfrage ohne Auswahl geschlossen: Das Training geht zurück auf seinen Tag
    private func askClosed() {
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            if !moving, dragID != nil { putBack() }
        }
    }

    private func putBack() {
        landing = false
        withAnimation(GlowMotion.swap) { dragID = nil; dragOff = .zero; target = nil }
    }

    private func slotTitle(_ day: PlanDay, _ k: String) -> String {
        if k == "Y" { return "Yoga" }
        if let lt = day.lt { return lt.components(separatedBy: " · ").first ?? lt }
        return k == "_F" ? day.title : head(k)
    }
    // „Oberkörper · Arme & Schultern“ → Titel „Oberkörper“, Rest steht in der Zeile darunter
    private func head(_ k: String) -> String {
        let t = planFocus.title(k)
        return t.components(separatedBy: " · ").first ?? t
    }
    private func sub(_ k: String?) -> String? {
        guard let k, k != "Y" else { return nil }
        let parts = planFocus.title(k).components(separatedBy: " · ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: ", ") : nil
    }

    private func meta(_ d: PlanDay) -> String {
        var p: [String] = []
        if let lt = d.lt {
            let parts = lt.components(separatedBy: " · ")
            if parts.count > 1 { p.append(parts.dropFirst().joined(separator: ", ")) }
        } else if let s = sub(d.key) { p.append(s) }
        p.append(d.min > 0 ? HomeDuration.short(d.min) : "noch ohne Übungen")
        if let m = d.moved { p.append("verschoben von \(m)") }
        return p.joined(separator: ", ")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(base ? "Halte ein Training gedrückt und zieh es auf einen anderen Tag. Das gilt ab jetzt jede Woche."
                      : "Halte ein Training gedrückt und zieh es auf einen anderen Tag. Das gilt nur für diese Woche.")
                .font(.footnote).foregroundStyle(Glow.sub)
            if !base {
                Toggle(isOn: Binding(get: { cal.on && cal.allowed }, set: { v in
                    if v { Task { _ = await cal.enable(); await load() } } else { cal.on = false; Task { await load() } }
                })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kalender beachten").font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Text("Zeigt, wenn ein Termin mit einem Training kollidiert, und schlägt freie Zeiten vor. Nichts verlässt dein iPhone.")
                            .font(.caption).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Glow.toggle)
                .padding(.top, 4)
            }
        }
    }

    private func load() async {
        let asked: Int = mode
        let expr = base ? "GW_PLAN.base()" : "GW_PLAN.week(\(mode))"
        guard let a = await engine.json(expr) as? [[String: Any]] else { return }
        let list = a.map { PlanDay($0, base: base) }
        await planFocus.load(engine)
        guard asked == mode else { return }   // inzwischen andere Woche gewählt: die alte Antwort würde sie überschreiben
        if landing {
            landing = false
            withAnimation(GlowMotion.swap) { days = list; dragID = nil; dragOff = .zero }
        } else {
            days = list
        }
    }

    private func drop(_ from: PlanDay, on to: PlanDay) {
        if to.key != nil { ask = (from, to); asking = true } else { run(from, to, "swap") }
    }

    private func run(_ from: PlanDay, _ to: PlanDay, _ how: String) {
        let code = base ? "GW_PLAN.moveBase(\(from.wd),\(to.wd))" : "GW_PLAN.move(\(jsString(from.id)),\(jsString(to.id)),\(jsString(how)))"
        moving = true
        Task {
            _ = await engine.json(code)
            landing = dragID == from.id
            await load()
            moving = false
            if landing { putBack() }      // nichts geladen (andere Woche gewählt)
        }
    }

    // aus dem Verschieben-Blatt: Tag (diese Woche oder jede Woche) und/oder Uhrzeit
    private func applyMove(_ from: PlanDay, _ to: PlanDay?, _ every: Bool, _ hm: String?) {
        Task {
            if let to {
                if every { _ = await engine.json("GW_PLAN.moveBase(\(from.wd),\(to.wd))") }
                else { _ = await engine.json("GW_PLAN.move(\(jsString(from.id)),\(jsString(to.id)),'swap')") }
            }
            if let hm {
                if every { _ = await engine.json("GW_PLAN.baseTime(\(jsString(from.key ?? "")),\(jsString(hm)))") }
                else { _ = await engine.json("GW_PLAN.time(\(jsString(to?.id ?? from.id)),\(jsString(hm)))") }
            }
            await load()
        }
    }

    private func skip(_ d: PlanDay) {
        Task { _ = await engine.json("GW_PLAN.skip(\(jsString(d.id)))"); await load() }
    }

    private func setTime(_ d: PlanDay, _ hm: String?) {
        let code = base ? "GW_PLAN.baseTime(\(jsString(d.key ?? "")),\(hm.map(jsString) ?? "null"))" : "GW_PLAN.time(\(jsString(d.id)),\(hm.map(jsString) ?? "null"))"
        Task { _ = await engine.json(code); await load() }
    }

    // Vorschlag aus dem Konflikt-Blatt: gleiche Woche, anderer Tag und/oder andere Zeit
    private func resolve(_ d: PlanDay, _ c: ClashSheet.Choice) {
        Task {
            if c.date != d.id { _ = await engine.json("GW_PLAN.move(\(jsString(d.id)),\(jsString(c.date)),'swap')") }
            _ = await engine.json("GW_PLAN.time(\(jsString(c.date)),\(jsString(c.time)))")
            await load()
        }
    }
}

// MARK: - Plan: Trainings, Vorlagen, Ziel (Entwurf celado/plan-seite/plan-trainings-ziel.png, Jonas 2026-12-15)

struct TrainCard: Identifiable, Hashable {
    let key: String, name: String, base: String, emph: String, wd: Int, n: Int, min: Int, time: String, mus: [String]
    var id: String { "\(key)|\(wd)" }
    init(_ o: [String: Any]) {
        key = o["key"] as? String ?? ""
        name = o["name"] as? String ?? ""
        base = o["base"] as? String ?? name
        emph = o["emph"] as? String ?? ""
        wd = (o["wd"] as? NSNumber)?.intValue ?? 1
        n = (o["n"] as? NSNumber)?.intValue ?? 0
        min = (o["min"] as? NSNumber)?.intValue ?? 0
        time = o["time"] as? String ?? ""
        mus = o["mus"] as? [String] ?? []
    }
    static func parse(_ v: Any?) -> [TrainCard] { (v as? [[String: Any]] ?? []).map(TrainCard.init) }
    // Titel = Trainingsart, Schwerpunkt darunter (nie A/B/C oder Nummern)
    var title: String { name.components(separatedBy: " · ").first ?? name }
    var picture: String { TrainingPicture.image(name) }
    // „Brust, Schultern und Trizeps“
    var muscles: String {
        guard let last = mus.last else { return "" }
        return mus.count == 1 ? last : mus.dropLast().joined(separator: ", ") + " und " + last
    }
}

// Ein Training: Wochentag, Uhrzeit, Übungen mit Start → Ziel. „Bearbeiten“ schaltet die Seite selbst um (Jonas 2026-12-16):
// löschen, ziehen zum Sortieren, Antippen zeigt Sätze, Wdh. und Pause. Die extra Trainingsplan-Seite braucht es dafür nicht mehr.
struct TrainItem: Identifiable, Equatable {
    let id: String
    let ex: String
    let name: String
    var sets: Int
    var reps: String
    var rest: Int
    let unit: String
    let start: String?
    let goal: String?
    var kg: Double? = nil        // Gewicht beim nächsten Mal
    var inc: Double? = nil       // Schritt beim Steigern, nil = Übung ohne Gewicht
    var hand = false             // Gewicht je Hantel
    var next: String? = nil      // Übung danach, mit der sich diese abwechseln lässt
    var pair = false
    var spare = 0                // Minuten, die der Wechsel spart

    // „3 Sätze, 8 bis 12 Wdh.“
    var plan: String {
        let s: String = sets == 1 ? "1 Satz" : "\(sets) Sätze"
        let n: String = reps.replacingOccurrences(of: "–", with: " bis ")
        if unit == "s" { return "\(s), \(n)\u{00A0}s" }
        return reps.rangeOfCharacter(from: .letters) != nil ? "\(s), \(n)" : "\(s), \(n)\u{00A0}Wdh."
    }
}

// Sätze, Wiederholungen und Pause einer Übung. Gesichert wird beim Schließen, auch beim Wegwischen.
struct SetsSheet: View {
    @State private var it: TrainItem
    let save: (TrainItem) -> Void
    private let old: TrainItem
    @Environment(\.dismiss) private var dismiss
    @State private var typing = false
    @State private var text = ""
    @State private var typingKg = false
    @State private var kgText = ""
    @State private var picture: UIImage?
    @EnvironmentObject var engine: GlowrepEngine
    private static let rests = [30, 45, 60, 75, 90, 120, 150, 180, 240]

    init(item: TrainItem, save: @escaping (TrainItem) -> Void) {
        _it = State(initialValue: item); old = item; self.save = save
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "\(it.name).", meaning: meaning)
                    if let img = picture {
                        Image(uiImage: img).resizable().scaledToFit()
                            .frame(maxWidth: .infinity).frame(height: 190)
                            .background(HomeTile.tray)
                            .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
                            .modifier(TileBack(inset: 6))
                            .accessibilityHidden(true)
                    }
                    StepTile(value: "\(it.sets)", unit: it.sets == 1 ? "Satz" : "Sätze", step: { it.sets = min(10, max(1, it.sets + $0)) }, hint: "", edit: {})
                    StepTile(value: it.reps.replacingOccurrences(of: "–", with: " bis "), unit: it.unit == "s" ? "Sekunden" : "Wiederholungen",
                             step: { it.reps = Self.shift(it.reps, $0 * (it.unit == "s" ? 5 : 1)) }, hint: "Öffnet die Eingabe", edit: { text = it.reps; typing = true })
                    if it.inc != nil {
                        StepTile(value: it.kg.map(Self.num) ?? "", unit: it.hand ? "kg je Hantel" : "kg", step: weight, hint: "Öffnet die Eingabe",
                                 edit: { kgText = it.kg.map(Self.num) ?? ""; typingKg = true })
                    }
                    LineCard {
                        if !it.pair {
                            PickRow(title: "Pause danach", symbol: "clock", pick: restPick, options: restOptions)
                        }
                        if it.inc != nil {
                            if !it.pair { RowLine() }
                            PickRow(title: "Steigern", sub: rule, symbol: "arrow.up", pick: incPick, options: incOptions)
                        }
                        if let n = it.next {
                            if !it.pair || it.inc != nil { RowLine() }
                            SwitchRow(title: "Mit \(n) im Wechsel", sub: it.spare > 0 ? "Spart etwa \(it.spare)\u{00A0}min" : "Ohne Pause dazwischen", symbol: "arrow.left.arrow.right", on: $it.pair)
                        }
                    }
                    Button("Fertig") { dismiss() }.buttonStyle(NowPrimaryStyle()).padding(.top, 4)
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .calmBar()
            .toolbar { SheetClose { dismiss() } }
        }
        .alert(it.unit == "s" ? "Sekunden" : "Wiederholungen", isPresented: $typing) {
            TextField("8–12", text: $text)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { let t: String = text.trimmingCharacters(in: .whitespaces); if !t.isEmpty { it.reps = String(t.prefix(12)) } }
        } message: { Text("Eine Zahl oder ein Bereich wie 8–12.") }
        .alert(it.hand ? "kg je Hantel" : "Gewicht in kg", isPresented: $typingKg) {
            TextField("20", text: $kgText).keyboardType(.decimalPad)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { if let v = ProfileEditor.num(kgText), v >= 0, v <= 500 { it.kg = v } }
        } message: { Text("Damit startest du beim nächsten Mal.") }
        .task(id: engine.dark) {
            if let u = await engine.json("GW.poster(\(jsString(it.ex)))") as? String { picture = GlowrepEngine.image(fromDataURL: u) }
        }
        .onDisappear { if it != old { save(it) } }
    }

    private static func num(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "de_DE"))) }

    private func weight(_ n: Int) {
        let step: Double = it.inc ?? 2.5
        guard let now = it.kg else { it.kg = step; return }
        it.kg = min(500, max(0, now + Double(n) * step))
    }

    // „Wenn 3 mal 12 gelingen“
    private var rule: String {
        let top: String = it.reps.split(whereSeparator: { !$0.isNumber }).last.map(String.init) ?? ""
        return top.isEmpty ? "Wenn alle Sätze gelingen" : "Wenn \(it.sets)\u{00A0}mal \(top) gelingen"
    }

    private var restPick: Binding<String> { Binding(get: { "\(it.rest)" }, set: { if let v = Int($0) { it.rest = v } }) }
    private var restOptions: [[String]] { Set(Self.rests + [it.rest]).sorted().map { ["\($0)", Self.rest($0)] } }
    private var incPick: Binding<String> { Binding(get: { "\(it.inc ?? 2.5)" }, set: { if let v = Double($0) { it.inc = v } }) }
    private var incOptions: [[String]] { Set([0.5, 1, 1.25, 2, 2.5, 5, it.inc ?? 2.5]).sorted().map { ["\($0)", "+\u{00A0}\(Self.num($0))\u{00A0}kg"] } }

    private var meaning: String {
        guard let s = it.start else { return it.inc == nil ? "Stell ein, wie viel du machst." : "Das Gewicht gilt für das nächste Mal." }
        return it.goal.map { "Du startest mit \(s), dein Ziel sind \($0)." } ?? "Du startest mit \(s)."
    }

    static func rest(_ s: Int) -> String {
        if s < 60 { return "\(s)\u{00A0}s" }
        return s % 60 == 0 ? "\(s / 60)\u{00A0}min" : String(format: "%d:%02d\u{00A0}min", s / 60, s % 60)
    }

    // „8–12“ → „9–13“. Texte ohne Zahl bleiben, wie sie sind.
    static func shift(_ t: String, _ n: Int) -> String {
        var out = "", num = ""
        func flush() {
            if let v = Int(num) { out += "\(max(1, v + n))" }
            num = ""
        }
        for c in t {
            if c.isASCII, c.isNumber { num.append(c) } else { flush(); out.append(c) }
        }
        flush()
        return out
    }
}

struct TrainingSheet: View {
    let key: String
    @State private var wd: Int
    // echter EditMode statt .constant: so erscheinen Löschen-/Ziehen-Griffe in derselben Animation wie der Rest
    // (Jonas 2026-12-20: Bearbeiten erschien erst nachträglich und die Ansicht sprang)
    @State private var mode: EditMode
    private var editing: Bool { mode == .active }
    init(key: String, wd: Int, editing: Bool = false) {
        self.key = key
        _wd = State(initialValue: wd)
        _mode = State(initialValue: editing ? .active : .inactive)
    }
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var card: TrainCard?
    @State private var used: Set<Int> = []
    @State private var items: [TrainItem] = []
    @State private var time = Date()
    @State private var loaded = false
    @State private var info = false
    @State private var open: TrainItem?       // Übung, deren Sätze gerade eingestellt werden
    @State private var picking = false
    @State private var askDelete = false
    @State private var solo = false

    var body: some View {
        NavigationStack {
            List {
                if let c = card {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            PageSay(fact: editing ? "\(c.title) bearbeiten." : c.title == CalendarSettings.dayName(c.wd) ? "\(c.title)." : "\(c.title) am \(CalendarSettings.dayName(c.wd)).", meaning: editing ? "Ziehen sortiert, Antippen ändert die Sätze." : about(c))
                            if !editing { when(c) }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    }
                    Section {
                        if items.isEmpty {
                            Text(editing ? "Noch keine Übungen." : "Noch keine Übungen. Tippe auf „Bearbeiten“, um welche hinzuzufügen.")
                                .font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(items) { it in
                            exRow(it)
                                .modifier(ListFace(first: it.id == items.first?.id))
                                .deleteDisabled(!editing)
                                .moveDisabled(!editing)
                        }
                        .onDelete { remove($0) }
                        .onMove { move($0, $1) }
                        if editing {
                            Button { picking = true } label: {
                                Label("Übung hinzufügen", systemImage: "plus").font(.body.weight(.semibold)).foregroundStyle(Glow.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                            }
                        }
                    } footer: {
                        if !editing, items.contains(where: { $0.goal != nil }) {
                            Button { info = true } label: {
                                Label("Rechts stehen Start und Ziel", systemImage: "info.circle").font(.footnote).foregroundStyle(Glow.sub)
                                    .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if editing {
                        Section {
                            Button(role: .destructive) { askDelete = true } label: {
                                Text("Training löschen").frame(maxWidth: .infinity)
                            }
                            .disabled(solo)
                        } footer: {
                            if solo { Text("Ein Training muss im Plan bleiben.") }
                        }
                    }
                } else if loaded {
                    Text("Dieses Training gibt es nicht mehr.").foregroundStyle(Glow.sub)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Glow.bg.ignoresSafeArea())
            .environment(\.editMode, $mode)
            .calmBar()
            .toolbar {
                if editing {
                    ToolbarItem(placement: .confirmationAction) { Button("Fertig") { finishEdit() }.fontWeight(.semibold) }
                } else {
                    SheetClose { dismiss() }
                    if card != nil {
                        ToolbarItem(placement: .primaryAction) { Button("Bearbeiten") { withAnimation(GlowMotion.swap) { mode = .active } } }
                    }
                }
            }
            .contentMargins(.top, 0, for: .scrollContent)
            .alert("Start und Ziel", isPresented: $info) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Start ist dein Wert aus dem ersten Training. Das Ziel rechnet celado aus deiner Erfahrung und dem Zeitraum deines Ziels aus.")
            }
            .confirmationDialog("Training löschen?", isPresented: $askDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    Task { _ = await engine.json("GW_EDIT.del(\(jsString(key)))"); dismiss() }
                }
                DialogCancel()
            } message: {
                Text("Das Training verschwindet aus dem Plan. Bisherige Trainings bleiben in Trends erhalten.")
            }
            .sheet(isPresented: $picking, onDismiss: { Task { await load() } }) {
                PlanExercisePickSheet(key: key, have: Set(items.map(\.ex)))
            }
            .sheet(item: $open) { it in
                SetsSheet(item: it) { new in change(new) }.environmentObject(engine)
            }
        }
        .task { await load() }
        .onChange(of: time) { _, t in
            guard loaded, let c = card else { return }
            let hm = CalendarSettings.hm(t)
            guard hm != (c.time.isEmpty ? "16:30" : c.time) else { return }
            Task { _ = await engine.json("GW_PLAN.baseTime(\(jsString(c.key)),\(jsString(hm)))") }
        }
    }

    private func about(_ c: TrainCard) -> String {
        if items.isEmpty { return "Hier fehlen noch Übungen." }
        let m: String = c.muscles
        return m.isEmpty ? "Etwa \(HomeDuration.text(c.min))." : "\(m) in \(HomeDuration.text(c.min))."
    }

    // Bild und Sätze nebeneinander, darunter Wochentag und Uhrzeit
    private func when(_ c: TrainCard) -> some View {
        let sets: Int = items.reduce(0) { $0 + $1.sets }
        let n: Int = items.count
        return VStack(alignment: .leading, spacing: HomeTile.gap) {
            TileGrid {
                PictureTile(title: c.title, sub: "Jeden \(CalendarSettings.dayName(c.wd))") { Image(decorative: c.picture).resizable().scaledToFit().padding(12) }
                ValueTile(value: "\(sets)", unit: sets == 1 ? "Satz" : "Sätze", label: n == 1 ? "Eine Übung" : "\(CountWord.of(n, start: true)) Übungen") {
                    SetTicks(groups: items.map { (done: 0, total: $0.sets) })
                }
            }
            LineCard {
                HStack(spacing: 13) {
                    LineSymbol(name: "clock")
                    DatePicker("Uhrzeit", selection: $time, displayedComponents: .hourAndMinute).font(.body.weight(.semibold))
                }
                .frame(minHeight: 60)
            }
            DayPills(on: [c.wd], note: { used.contains($0) ? ", schon ein Training, wird getauscht" : "" }) { moveTo($0) }
        }
        .padding(.bottom, 4)
    }

    private func exRow(_ v: TrainItem) -> some View {
        HStack(spacing: 12) {
            ExercisePicture(ex: v.ex)
            VStack(alignment: .leading, spacing: 1) {
                Text(v.name).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Text(v.plan).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                if v.pair, let n = v.next { Text("Im Wechsel mit \(n)").font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if !editing, let st = v.start {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(st).font(.body)
                    if let g = v.goal { Text("Ziel \(g)").font(.footnote).foregroundStyle(Glow.sub) }
                }
                .monospacedDigit().multilineTextAlignment(.trailing).fixedSize()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { open = v }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Sätze, Wiederholungen und Pause ändern")
    }

    private func change(_ new: TrainItem) {
        guard let i = items.firstIndex(where: { $0.id == new.id }) else { return }
        let old: TrainItem = items[i]
        items[i] = new
        Task {
            if old.sets != new.sets { _ = await engine.json(setJS(i, "sets", "\(new.sets)")) }
            if old.reps != new.reps { _ = await engine.json(setJS(i, "reps", new.reps)) }
            if old.rest != new.rest { _ = await engine.json(setJS(i, "rest", "\(new.rest)")) }
            if old.kg != new.kg, let v = new.kg { _ = await engine.json(setJS(i, "kg", "\(v)")) }
            if old.inc != new.inc, let v = new.inc { _ = await engine.json(setJS(i, "inc", "\(v)")) }
            if old.pair != new.pair { _ = await engine.json("GW_EDIT.pair(\(jsString(key)),\(i),\(new.pair))") }
            await load()
        }
    }

    private func setJS(_ i: Int, _ f: String, _ v: String) -> String { "GW_EDIT.set(\(jsString(key)),\(i),\(jsString(f)),\(jsString(v)))" }

    private func remove(_ set: IndexSet) {
        let list = set.sorted(by: >)
        items.remove(atOffsets: set)
        Task {
            for i in list { _ = await engine.json("GW_EDIT.rm(\(jsString(key)),\(i))") }
            await PlanFocus.shared.load(engine, force: true)
        }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        guard let a = from.first else { return }
        items.move(fromOffsets: from, toOffset: to)
        let b = to > a ? to - 1 : to
        guard a != b else { return }
        Task { _ = await engine.json("GW_EDIT.mv(\(jsString(key)),\(a),\(b))") }
    }

    private func finishEdit() {
        withAnimation(GlowMotion.swap) { mode = .inactive }
        Task { try? await Task.sleep(nanoseconds: 300_000_000); await load() }
    }

    private func load() async {
        guard let o = await engine.json("GW_TRAIN.detail(\(jsString(key)),\(wd))") as? [String: Any], o["key"] as? String == key else { loaded = true; card = nil; return }
        let c = TrainCard(o)
        card = c
        used = Set((o["used"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue })
        solo = o["solo"] as? Bool ?? false
        var seen: [String: Int] = [:]
        let fresh = (o["items"] as? [[String: Any]] ?? []).map { it in
            let ex = it["ex"] as? String ?? ""
            let n = seen[ex, default: 0]; seen[ex] = n + 1
            return TrainItem(id: "\(ex)#\(n)", ex: ex, name: it["name"] as? String ?? ex,
                             sets: (it["sets"] as? NSNumber)?.intValue ?? 3, reps: it["reps"] as? String ?? "",
                             rest: (it["rest"] as? NSNumber)?.intValue ?? 90, unit: it["unit"] as? String ?? "",
                             start: it["start"] as? String, goal: it["goal"] as? String,
                             kg: (it["kg"] as? NSNumber)?.doubleValue, inc: (it["inc"] as? NSNumber)?.doubleValue, hand: it["hand"] as? Bool ?? false,
                             next: it["next"] as? String, pair: it["pair"] as? Bool ?? false, spare: (it["save"] as? NSNumber)?.intValue ?? 0)
        }
        // nur ändern, was sich wirklich geändert hat: sonst baut die Liste nach „Fertig“ alles neu und springt
        if fresh != items {
            if items.isEmpty { items = fresh } else { withAnimation(GlowMotion.swap) { items = fresh } }
        }
        loaded = false
        time = CalendarSettings.date(c.time.isEmpty ? "16:30" : c.time)
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }

    // anderer Wochentag: steht dort schon ein Training, tauschen die beiden (wie Ziehen in „Jede Woche“)
    private func moveTo(_ w: Int) {
        guard let c = card, w != c.wd else { return }
        Task { _ = await engine.json("GW_PLAN.moveBase(\(c.wd),\(w))"); wd = w; await load() }
    }
}

// Übung zum Training hinzufügen (Jonas 2026-12-20): Kategorien als Kapseln, Liste nach Kategorie mit Bild links.
// Ein Tipp fügt die Übung hinzu und schließt das Blatt, damit man sofort die Trainingsseite mit der neuen Übung sieht
// (vorher blieb das Blatt offen, man tippte mehrmals und hatte die Übung doppelt). Übungen, die schon im Training sind, sind gesperrt.
struct PlanExercisePickSheet: View {
    struct Hit: Identifiable { let id: String; let name: String; let cap: String }
    struct CatGroup: Identifiable { let id: String; let rows: [Hit] }
    let key: String
    var have: Set<String> = []
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var cat = ""
    @State private var groups: [CatGroup] = []
    @State private var busy = false
    @StateObject private var thumbs = PickThumbs()
    // Übung per Foto (Jonas 2026-12-17: auch hier, nicht nur in „Übung hinzufügen“ im Training)
    @ObservedObject private var photo = PhotoExerciseFlow.shared
    private static let cats = ["Brust", "Rücken", "Schultern", "Bizeps", "Trizeps", "Beine", "Po", "Bauch", "Waden", "Cardio"]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    catBar
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if q.isEmpty && cat.isEmpty {
                    Section {
                        Button { byPhoto() } label: {
                            Label {
                                Text("Übung per Foto erkennen").fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: "camera").symbolA11y("camera")
                            }
                            .font(.body.weight(.semibold))
                        }
                        .tint(Glow.ink)
                        .modifier(ListFace(first: true))
                    }
                }
                ForEach(groups) { g in
                    Section {
                        ForEach(g.rows) { h in row(h).modifier(ListFace(first: h.id == g.rows.first?.id)) }
                    } header: {
                        Text(g.id).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.sub).textCase(nil)
                    }
                }
                if groups.isEmpty && !q.isEmpty {
                    Text("Keine Übung gefunden. Versuch es mit einem Muskel oder Gerät, z. B. „Rücken“ oder „Kabel“.")
                        .font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Glow.bg.ignoresSafeArea())
            .sheet(item: $photo.req) { r in PhotoExerciseSheet(req: r).environmentObject(engine) }
            .onChange(of: engine.dark) { _, _ in thumbs.redraw(engine) }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Suchen, z. B. Brust, Maschine, Curl")
            .navigationTitle("Übung hinzufügen").inlineBar()
            .toolbar { SheetClose { dismiss() } }
            .task(id: "\(q)|\(cat)") {
                if !q.isEmpty { try? await Task.sleep(nanoseconds: 150_000_000) }
                guard !Task.isCancelled else { return }
                let a = await engine.json("GW_EDIT.pick(\(jsString(q)),\(jsString(cat)))") as? [[String: Any]] ?? []
                guard !Task.isCancelled else { return }
                groups = a.map { g in
                    CatGroup(id: g["g"] as? String ?? "", rows: (g["rows"] as? [[String: Any]] ?? []).map {
                        Hit(id: $0["id"] as? String ?? "", name: $0["n"] as? String ?? "", cap: $0["c"] as? String ?? "")
                    })
                }
            }
        }
    }

    // Kategorien: Alle + Muskelgruppen, wie beim Tauschen im Training
    private var catBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ChoicePill(title: "Alle", on: cat.isEmpty) { withAnimation(GlowMotion.swap) { cat = "" } }
                ForEach(Self.cats, id: \.self) { c in ChoicePill(title: c, on: cat == c) { withAnimation(GlowMotion.swap) { cat = c } } }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .sensoryFeedback(.selection, trigger: cat)
        .contentMargins(.horizontal, 0, for: .scrollContent)   // nicht die Seitenränder für breite Bildschirme erben (iPhone Duo)
        .modifier(EdgeFade())
    }

    @ViewBuilder private func row(_ h: Hit) -> some View {
        let inside = have.contains(h.id)
        Button { add(h.id) } label: {
            HStack(spacing: 12) {
                ExerciseThumb(image: thumbs.img[h.id], size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.name).font(.body).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                    Text(inside ? "Schon im Training" : h.cap).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                IconSwap(inside) { on in
                    Image(systemName: on ? "checkmark.circle.fill" : "plus.circle.fill")
                        .symbolA11y(on ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.title2).foregroundStyle(on ? AnyShapeStyle(HierarchicalShapeStyle.tertiary) : AnyShapeStyle(Glow.ink))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(inside || busy)
        .opacity(inside ? 0.6 : 1)
        .onAppear { thumbs.want(h.id, engine) }
        .accessibilityLabel(h.name)
        .accessibilityValue(inside ? "schon im Training" : h.cap)
        .accessibilityHint(inside ? "" : "Fügt die Übung hinzu und schließt die Auswahl")
    }

    // ein Tipp: hinzufügen, kurz bestätigen, Blatt schließen (die Trainingsseite lädt danach neu)
    private func add(_ id: String) {
        guard !busy else { return }
        // schon im Training (z. B. per Foto erkannt): kurz warnen statt stumm nichts tun
        guard !have.contains(id) else { UINotificationFeedbackGenerator().notificationOccurred(.warning); return }
        busy = true
        Task {
            let ok = await engine.json("GW_EDIT.add(\(jsString(key)),\(jsString(id)))") as? Bool ?? false
            guard ok else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                busy = false
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        }
    }

    private func byPhoto() {
        Task {
            let cats = await engine.json("PICK_CATS") as? [String] ?? []
            let eq = await engine.json("[...new Set(Object.values(EQ).concat('Körpergewicht'))]") as? [String] ?? []
            guard let id = await PhotoExerciseFlow.shared.start(cats: cats, eq: eq) else { return }
            add(id)
        }
    }
}

// Bilder der Übungen erst laden, wenn ihre Zeile erscheint, und gesammelt (sie werden in der Web-Ansicht gezeichnet)
@MainActor
final class PickThumbs: ObservableObject {
    @Published var img: [String: UIImage] = [:]
    private var queue: [String] = []
    private var asked: Set<String> = []
    private var running = false

    func want(_ id: String, _ engine: GlowrepEngine) {
        guard !id.isEmpty, !asked.contains(id) else { return }
        asked.insert(id); queue.append(id)
        guard !running else { return }
        running = true
        Task { await drain(engine) }
    }

    // Nach dem Wechsel zwischen hell und dunkel: alles Gezeigte noch einmal
    func redraw(_ engine: GlowrepEngine) {
        let old: [String] = Array(asked)
        asked = []
        old.forEach { want($0, engine) }
    }

    private func drain(_ engine: GlowrepEngine) async {
        while !queue.isEmpty {
            try? await Task.sleep(nanoseconds: 60_000_000)
            let batch = Array(queue.prefix(10)); queue.removeFirst(batch.count)
            let list = batch.map { jsString($0) }.joined(separator: ",")
            if let o = await engine.json("GW.thumbs([\(list)])") as? [String: Any] {
                var m = img
                for (k, v) in o { if let s = v as? String, let i = GlowrepEngine.image(fromDataURL: s) { m[k] = i } }
                img = m
            }
        }
        running = false
    }
}

// Home: Hinweis oben, wenn ein Training heute oder morgen mit einem Kalendertermin kollidiert (Jonas 2026-12-16)
struct ClashBanner: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var cal = GlowrepCalendarCheck.shared
    @AppStorage("glowrep.clash.ok") private var okKey = ""
    private var checkOn: Bool { GlowrepCalendarCheck.shared.on }
    @State private var week: [PlanDay] = []
    @State private var hit: PlanDay?
    @State private var text = ""
    @State private var fix: PlanDay?

    var body: some View {
        Group {
            if let d = hit {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Training und Termin überschneiden sich").font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text(text).font(.subheadline).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Andere Zeit") { fix = d }.buttonStyle(SoftButtonStyle())
                        Button("Passt so") { withAnimation(GlowMotion.swap) { okKey = "\(d.id)|\(d.time ?? "")" } }.buttonStyle(PlainLinkStyle())
                    }
                    .padding(.top, 10)
                }
                .modifier(TileBack())
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .task(id: "\(engine.dataRev)|\(checkOn)|\(cal.allowed)|\(okKey)") { await load() }
        .sheet(item: $fix) { d in
            ClashSheet(day: d, week: week) { c in resolve(d, c) }
                .presentationDetents([.medium, .large])
        }
    }

    private func load() async {
        guard checkOn, cal.allowed else { hit = nil; return }
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: Date()), tomorrow = f.string(from: Date().addingTimeInterval(86400))
        var all: [PlanDay] = []
        for w in [0, 1] {
            if let a = await engine.json("GW_PLAN.week(\(w))") as? [[String: Any]] { all += a.map { PlanDay($0, base: false) } }
        }
        await PlanFocus.shared.load(engine)
        for d in all where (d.id == today || d.id == tomorrow) && "\(d.id)|\(d.time ?? "")" != okKey {
            guard let e = cal.conflict(d), let t = d.time else { continue }
            let name = d.key == "Y" ? "Yoga" : PlanFocus.shared.title(d.key ?? "")
            let when = d.id == today ? "Heute" : "Morgen"
            text = "\(when) \(name) um \(t), „\(e.title ?? "Termin")“ \(CalendarSettings.hm(e.startDate)) bis \(CalendarSettings.hm(e.endDate))."
            let i = all.firstIndex { $0.id == d.id } ?? 0
            week = i < 7 ? Array(all.prefix(7)) : Array(all.dropFirst(7))
            withAnimation(GlowMotion.swap) { hit = d }
            return
        }
        withAnimation(GlowMotion.swap) { hit = nil }
    }

    private func resolve(_ d: PlanDay, _ c: ClashSheet.Choice) {
        Task {
            if c.date != d.id { _ = await engine.json("GW_PLAN.move(\(jsString(d.id)),\(jsString(c.date)),'swap')") }
            _ = await engine.json("GW_PLAN.time(\(jsString(c.date)),\(jsString(c.time)))")
            await load()
        }
    }
}

