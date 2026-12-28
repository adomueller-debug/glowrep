import SwiftUI
import HealthKit

// MARK: - Deine Sportarten (Jonas 2026-12-24)
// Jeder wählt selbst, was celado neben dem Krafttraining zeigt, fragt und plant. Gespeichert und gerechnet wird in
// index.html (window.GW_SPORTS, S.profile.sports). Abfragen überall mit SportPrefs.shared.on("ski").
// Noch nie gewählt: on() ist immer true. Eine aufgezeichnete Einheit bleibt auch ohne Auswahl im Verlauf sichtbar.

struct SportDay: Identifiable, Equatable {
    let id: String
    let wd: Int          // 0 = Sonntag
    var minutes: Int
    var intensity: Int   // 1 locker, 2 intensiv, 3 sehr hart
    var game = false     // Spiel: davor und danach keine schweren Beine
    var time: String?    // selbst gewählte Uhrzeit
}

struct SportPick: Identifiable, Equatable {
    let id: String       // Schlüssel aus SPORTS in index.html
    let name: String
    var from: Int?       // Saison in Monaten, nil = ganzes Jahr
    var to: Int?
    var plan = true
    var play = false            // Sportart mit Spielen
    var legs = true
    var muscles: [String] = []  // Muskeln, die celado für die Sportart mitzählt, leer = keine
    var days: [SportDay] = []

    static let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
    static let week = [1, 2, 3, 4, 5, 6, 0]
    static let short = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
    static let long = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]

    var season: String {
        guard let a = from, let b = to else { return "ganzes Jahr" }
        return a == b ? "nur \(Self.months[a - 1])" : "\(Self.months[a - 1]) bis \(Self.months[b - 1])"
    }
    var sub: String {
        let d = days.map { Self.short[$0.wd] }
        let t = d.count > 1 ? d.dropLast().joined(separator: ", ") + " und " + d[d.count - 1] : d.first
        return t.map { "\($0), \(season)" } ?? (from == nil ? "Keine festen Tage" : season)
    }
}

struct SportName: Identifiable, Hashable {
    let id: String
    let name: String
    var count = 0   // Einheiten in 30 Tagen
}

@MainActor
final class SportPrefs: ObservableObject {
    static let shared = SportPrefs()
    @Published private(set) var configured = false
    @Published private(set) var picks: [SportPick] = []
    @Published private(set) var all: [SportName] = []
    private static let noKey = "celado.sport.declined"   // „Nein danke“ auf Home, nur auf dem iPhone

    func on(_ key: String) -> Bool {
        let k = key == "langlauf" ? "ski" : key
        return !configured || k == "andere" || picks.contains { $0.id == k }
    }

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("GW_SPORTS.get()") as? [String: Any] else { return }
        func int(_ v: Any?) -> Int? { (v as? NSNumber)?.intValue }
        all = (o["all"] as? [[String: Any]] ?? []).compactMap { x in
            guard let k = x["k"] as? String else { return nil }
            return SportName(id: k, name: x["n"] as? String ?? k)
        }
        let list = (o["sel"] as? [[String: Any]] ?? []).compactMap { x -> SportPick? in
            guard let k = x["k"] as? String else { return nil }
            let s = x["s"] as? [Any] ?? []
            return SportPick(id: k, name: x["n"] as? String ?? k, from: s.count == 2 ? int(s[0]) : nil, to: s.count == 2 ? int(s[1]) : nil,
                             plan: x["plan"] as? Bool ?? true, play: x["play"] as? Bool ?? false, legs: x["leg"] as? Bool ?? true, muscles: x["musN"] as? [String] ?? [],
                             days: (x["days"] as? [[String: Any]] ?? []).compactMap { d in
                                 guard let id = d["id"] as? String, let wd = int(d["wd"]), (0...6).contains(wd) else { return nil }
                                 return SportDay(id: id, wd: wd, minutes: int(d["min"]) ?? 60, intensity: int(d["int"]) ?? 1, game: d["game"] as? Bool ?? false, time: d["t"] as? String)
                             })
        }
        if list != picks { picks = list }
        let c = o["conf"] as? Bool ?? false
        if c != configured { configured = c }
    }

    // Ändern und neu lesen: GW_SPORTS speichert selbst
    func run(_ call: String, _ engine: GlowrepEngine) async {
        _ = await engine.json("GW_SPORTS.\(call)")
        await load(engine)
    }

    // Aufgezeichnet, aber nicht gewählt: Home fragt höchstens einen Tag lang, damit die Frage ohne Antwort nichts blockiert. Spazieren geht jeder, danach fragt celado nicht.
    var newcomer: SportSession? {
        guard configured else { return nil }
        let no = UserDefaults.standard.stringArray(forKey: Self.noKey) ?? []
        return SportStore.shared.recent.first { s in
            s.end > Date().addingTimeInterval(-86400) && s.minutes >= 20 && s.sport != "spazieren" && !on(s.sport)
                && !no.contains(s.sport) && all.contains { $0.id == s.sport }
        }
    }
    func name(_ key: String) -> String { all.first { $0.id == key }?.name ?? key }
    // Bewusst nicht gewählt: Home fragt danach nicht noch einmal
    func declineRest() { Set(SportStore.shared.recent.map(\.sport)).filter { !on($0) }.forEach { decline($0) } }
    func decline(_ key: String) {
        let l = UserDefaults.standard.stringArray(forKey: Self.noKey) ?? []
        UserDefaults.standard.set(l.filter { $0 != key } + [key], forKey: Self.noKey)
        objectWillChange.send()
    }
}

// MARK: - Seite in den Einstellungen (Entwurf F6)

// Gewählte Sportarten tragen einen Rahmen und öffnen ihre Seite, die anderen kommen mit einem Tipp dazu
struct SportsPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var prefs = SportPrefs.shared
    @ObservedObject private var store = SportStore.shared
    @State private var more = false
    @State private var order: [String] = []   // Reihenfolge beim Öffnen: eine gewählte Kachel springt nicht weg
    @State private var before: [SportPick]?   // Stand beim Öffnen: nach einer Änderung passt der Plan vielleicht nicht mehr
    @State private var around: AroundPlan?
    @State private var added: String?         // gerade gewählt: Tage gleich festlegen
    private static let top = 8

    private func count(_ id: String) -> Int { store.recent.filter { $0.sport == id && $0.minutes >= 20 }.count }
    // Gewählte zuerst, dann in Apple Health gefundene, dann die häufigsten
    private var list: [SportName] {
        let on: Set<String> = Set(prefs.picks.map(\.id))
        let mine: [SportName] = prefs.picks.map { SportName(id: $0.id, name: $0.name) }
        let rest: [SportName] = prefs.all.filter { !on.contains($0.id) }.map { SportName(id: $0.id, name: $0.name, count: count($0.id)) }
        let now: [SportName] = mine + rest.filter { $0.count > 0 } + rest.filter { $0.count == 0 }
        guard !order.isEmpty else { return now }
        let place: [String: Int] = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return now.sorted { (place[$0.id] ?? Int.max) < (place[$1.id] ?? Int.max) }
    }
    private var shown: [SportName] {
        if more { return list }
        // Gewählte bleiben immer sichtbar, auch wenn sie weiter unten stehen
        let on: Set<String> = Set(prefs.picks.map(\.id))
        let first: [SportName] = Array(list.prefix(Self.top))
        return first + list.dropFirst(Self.top).filter { on.contains($0.id) }
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: "Was machst du neben dem Studio?", meaning: "celado plant drumherum und zeigt nur, was du wählst.")
            TileGrid {
                ForEach(shown) { s in
                    if let p = prefs.picks.first(where: { $0.id == s.id }) {
                        NavigationLink { SportDetailSettings(id: p.id) } label: { SportTile(id: p.id, name: p.name, sub: p.sub, on: true) }
                            .buttonStyle(TilePress())
                            .accessibilityAddTraits(.isSelected)
                    } else {
                        Button { Task { await prefs.run("add(\(jsString(s.id)))", engine); added = s.id } } label: {
                            SportTile(id: s.id, name: s.name, sub: s.count > 0 ? "\(s.count)-mal in 30\u{00A0}Tagen" : "Nicht dabei")
                        }
                        .buttonStyle(TilePress())
                        .accessibilityHint("Nimmt die Sportart dazu und öffnet die Tage")
                    }
                }
            }
            if !more, list.count > shown.count {
                Button("Alle \(list.count) zeigen") { withAnimation(GlowMotion.swap) { more = true } }.buttonStyle(PlainLinkStyle())
            }
            if !prefs.configured {
                Button("Nur Fitnessstudio") {
                    Task { await prefs.run("choose([])", engine); prefs.declineRest() }
                }
                .buttonStyle(SoftButtonStyle())
            }
            LineCard { PageRow(title: "Deine Apps und Uhren", sub: "Woher Touren und Puls kommen", symbol: "link") { ConnectAppsPage() } }.padding(.top, 6)
            SmallPrint("Aufgezeichnete Einheiten bleiben gespeichert, auch wenn du eine Sportart entfernst.")
        }
        .animation(GlowMotion.swap, value: prefs.picks)
        .sensoryFeedback(.selection, trigger: prefs.picks.count)
        .navigationDestination(isPresented: Binding(get: { added != nil }, set: { if !$0 { added = nil } })) {
            if let added { SportDetailSettings(id: added) }
        }
        .task {
            await prefs.load(engine)
            if order.isEmpty { order = list.map(\.id) }
            if let before, before != prefs.picks { around = AroundPlan(await engine.json("GW_AROUND.look()")) }
            before = prefs.picks
        }
        .sheet(item: $around) { AroundSheet(plan: $0).environmentObject(engine) }
    }
}

struct SportTile: View {
    let id: String
    let name: String
    let sub: String
    var on = false
    var body: some View {
        PictureTile(title: name, sub: sub, height: 100, selected: on) {
            Image(HomeTodayInfo.image(id)).resizable().scaledToFit().padding(8)
        }
    }
}

// MARK: - Eine Sportart: übliche Tage, Saison, was celado damit macht (Entwurf F7)

struct SportDetailSettings: View {
    let id: String
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var prefs = SportPrefs.shared
    @State private var removing = false

    private var key: String { jsString(id) }
    private func run(_ call: String) { Task { await prefs.run(call, engine) } }

    var body: some View {
        SettingsPage {
            if let p = prefs.picks.first(where: { $0.id == id }) { page(p) }
        }
        .confirmationDialog("\(prefs.name(id)) entfernen?", isPresented: $removing, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                Task {
                    await prefs.run("remove(\(key))", engine)
                    prefs.decline(id)
                    dismiss()
                }
            }
            Button("Abbrechen", role: .cancel) { }
        } message: { Text("Feste Tage entfallen ab jetzt. Was du schon gemacht hast, bleibt gespeichert.") }
    }

    private func fact(_ p: SportPick) -> String {
        guard let a = p.from, let b = p.to else { return "\(p.name), das ganze Jahr." }
        return a == b ? "\(p.name), nur im \(SportPick.months[a - 1])." : "\(p.name), von \(SportPick.months[a - 1]) bis \(SportPick.months[b - 1])."
    }
    private func meaning(_ p: SportPick) -> String {
        if p.from != nil { return "Danach verschwindet es von selbst." }
        return p.days.isEmpty ? "Ohne feste Tage zählt, was du wirklich machst." : "Deine festen Tage stehen im Plan."
    }

    @ViewBuilder private func page(_ p: SportPick) -> some View {
        PageSay(fact: fact(p), meaning: meaning(p))
        Image(HomeTodayInfo.image(id)).resizable().scaledToFit().padding(14)
            .frame(maxWidth: .infinity).frame(height: 180)
            .background(HomeTile.tray)
            .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
            .modifier(TileBack(inset: 6))
            .accessibilityHidden(true)
        season(p)
        HomeSectionTitle(text: "Feste Tage")
        DayPills(on: Set(p.days.map(\.wd))) { run("day(\(key),\($0))") }
        AroundHint()
        ForEach(p.days) { d in day(d, play: p.play && p.legs) }
        LineCard {
            SwitchRow(title: "In der Woche einplanen", sub: "Feste Tage stehen auf Home und im Plan", on: Binding(get: { p.plan }, set: { run("flag(\(key),'plan',\($0))") }))
            if !p.muscles.isEmpty {
                RowLine()
                SwitchRow(title: "Ins Training einrechnen", sub: "Müde Muskeln bekommen Pause", on: Binding(get: { p.legs }, set: { run("flag(\(key),'leg',\($0))") }))
            }
        }
        .padding(.top, 6)
        if !p.muscles.isEmpty, p.legs { NoteTile(title: "Diese Muskeln zählen mit", text: Self.join(p.muscles)) }
        Button("Sportart entfernen") { removing = true }.buttonStyle(DangerButtonStyle()).padding(.top, 10)
    }

    private static func join(_ l: [String]) -> String {
        l.count > 1 ? l.dropLast().joined(separator: ", ") + " und " + l[l.count - 1] : l.first ?? ""
    }

    private func day(_ d: SportDay, play: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Stepper(value: Binding(get: { d.minutes }, set: { run("tune(\(jsString(d.id)),\($0),\(d.intensity))") }), in: 15...600, step: 15) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(SportPick.long[d.wd]).font(.body.weight(.semibold))
                    Text(d.minutes < 60 ? "\(d.minutes)\u{00A0}min" : CoachMath.hm(Double(d.minutes))).font(.footnote).foregroundStyle(Glow.sub).monospacedDigit()
                }
            }
            Picker("Härte am \(SportPick.long[d.wd])", selection: Binding(get: { d.intensity }, set: { run("tune(\(jsString(d.id)),\(d.minutes),\($0))") })) {
                Text("Locker").tag(1)
                Text("Intensiv").tag(2)
                Text("Sehr hart").tag(3)
            }
            .modifier(SegmentStyle())
            if play {
                SwitchRow(title: "Ist ein Spiel", sub: "Am Tag davor keine schweren Beine", on: Binding(get: { d.game }, set: { run("game(\(jsString(d.id)),\($0))") }))
            }
            if let t = d.time {
                HStack(spacing: 8) {
                    DatePicker("Uhrzeit", selection: Binding(get: { CalendarSettings.date(t) }, set: { run("time(\(jsString(d.id)),\(jsString(CalendarSettings.hm($0))))") }), displayedComponents: .hourAndMinute)
                        .frame(minHeight: 44)
                    Button { run("time(\(jsString(d.id)),'')") } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).accessibilityLabel("Uhrzeit entfernen")
                }
            } else {
                Button("Uhrzeit festlegen") { run("time(\(jsString(d.id)),'18:00')") }.buttonStyle(PlainLinkStyle())
            }
        }
        .modifier(TileBack())
    }

    private func season(_ p: SportPick) -> some View {
        LineCard {
            SwitchRow(title: "Ganzes Jahr", symbol: "sun.max", on: Binding(get: { p.from == nil }, set: { run($0 ? "season(\(key))" : (id == "ski" ? "season(\(key),12,3)" : "season(\(key),4,10)")) }))
            if let a = p.from, let b = p.to {
                RowLine()
                month("Von", a) { run("season(\(key),\($0),\(b))") }
                RowLine()
                month("Bis", b) { run("season(\(key),\(a),\($0))") }
            }
        }
    }

    private func month(_ title: String, _ v: Int, _ set: @escaping (Int) -> Void) -> some View {
        let options: [[String]] = (1...12).map { ["\($0)", SportPick.months[$0 - 1]] }
        return PickRow(title: title, pick: Binding(get: { "\(v)" }, set: { set(Int($0) ?? v) }), options: options)
    }
}

// MARK: - Welche Apps und Uhren wirklich Daten liefern

struct HealthSource: Identifiable, Equatable {
    let id: String        // Bundle-Kennung
    var name: String
    var kinds: [String]
    var last: Date

    var sub: String {
        let cal = Calendar.current
        let when: String
        if cal.isDateInToday(last) { when = "heute" } else if cal.isDateInYesterday(last) { when = "gestern" } else {
            let n = cal.dateComponents([.day], from: cal.startOfDay(for: last), to: cal.startOfDay(for: Date())).day ?? 0
            when = "vor \(n) Tagen"
        }
        let k = kinds.count > 1 ? kinds.dropLast().joined(separator: ", ") + " und " + kinds[kinds.count - 1] : kinds.first ?? ""
        return "\(k), zuletzt \(when)"
    }

    // Alle Quellen, die in den letzten 30 Tagen Trainings, Schlaf oder Puls geschrieben haben
    static func load() async -> [HealthSource] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let store = HKHealthStore()
        let span = HKQuery.predicateForSamples(withStart: Date().addingTimeInterval(-30 * 86400), end: Date(), options: [])
        let types: [(HKSampleType, String)] = [(HKObjectType.workoutType(), "Trainings"), (HKCategoryType(.sleepAnalysis), "Schlaf"),
                                               (HKQuantityType(.heartRate), "Puls"), (HKQuantityType(.heartRateVariabilitySDNN), "Herzfrequenzvariabilität")]
        var out: [String: HealthSource] = [:]
        for (type, kind) in types {
            let sources: Set<HKSource> = await withCheckedContinuation { c in
                store.execute(HKSourceQuery(sampleType: type, samplePredicate: span) { _, s, _ in c.resume(returning: s ?? []) })
            }
            for s in sources where !s.bundleIdentifier.hasPrefix("com.adomueller.glowrep") {
                let p = NSCompoundPredicate(andPredicateWithSubpredicates: [span, HKQuery.predicateForObjects(from: [s])])
                let date: Date? = await withCheckedContinuation { c in
                    store.execute(HKSampleQuery(sampleType: type, predicate: p, limit: 1,
                                                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, r, _ in
                        c.resume(returning: r?.first?.endDate)
                    })
                }
                guard let date else { continue }
                var x = out[s.bundleIdentifier] ?? HealthSource(id: s.bundleIdentifier, name: s.name, kinds: [], last: date)
                x.kinds.append(kind)
                x.last = max(x.last, date)
                out[s.bundleIdentifier] = x
            }
        }
        return out.values.sorted { $0.last > $1.last }
    }
}
