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
}

struct SportPick: Identifiable, Equatable {
    let id: String       // Schlüssel aus SPORTS in index.html
    let name: String
    var from: Int?       // Saison in Monaten, nil = ganzes Jahr
    var to: Int?
    var plan = true
    var legs = true
    var muscles = false  // celado weiß, welche Muskeln die Sportart belastet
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
                             plan: x["plan"] as? Bool ?? true, legs: x["leg"] as? Bool ?? true, muscles: x["mus"] as? Bool ?? false,
                             days: (x["days"] as? [[String: Any]] ?? []).compactMap { d in
                                 guard let id = d["id"] as? String, let wd = int(d["wd"]), (0...6).contains(wd) else { return nil }
                                 return SportDay(id: id, wd: wd, minutes: int(d["min"]) ?? 60, intensity: int(d["int"]) ?? 1)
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

// MARK: - Seite in den Einstellungen

struct SportsPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var prefs = SportPrefs.shared
    @ObservedObject private var store = SportStore.shared
    @State private var picking = false
    @State private var loaded = false

    // In Apple Health gefunden, aber nicht gewählt
    private var found: [SportName] {
        guard prefs.configured else { return [] }
        return prefs.all.compactMap { s in
            let n = store.recent.filter { $0.sport == s.id && $0.minutes >= 20 }.count
            return n > 0 && !prefs.on(s.id) ? SportName(id: s.id, name: s.name, count: n) : nil
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(prefs.picks) { p in
                    NavigationLink { SportDetailSettings(id: p.id) } label: {
                        SportPickRow(id: p.id, title: p.name, sub: p.sub)
                    }
                }
                Button { picking = true } label: {
                    SportPickRow(id: nil, title: prefs.configured ? "Auswahl ändern" : "Sportarten auswählen", sub: nil)
                }
                .foregroundStyle(Glow.ink)
            } footer: {
                Text(prefs.configured
                     ? "Nicht gewählte Sportarten bekommen keinen Platz auf Home und im Plan. Aufgezeichnete Einheiten bleiben gespeichert."
                     : "Wähle, was du neben dem Krafttraining machst. celado zeigt dir dann nur das.")
            }
            if !found.isEmpty {
                Section("In Apple Health gefunden") {
                    ForEach(found) { f in
                        HStack(spacing: 12) {
                            SportPickRow(id: f.id, title: f.name, sub: "\(f.count)-mal in 30 Tagen")
                            Spacer(minLength: 4)
                            Button("Dazu") { Task { await prefs.run("add(\(jsString(f.id)))", engine) } }
                                .font(.body.weight(.semibold)).foregroundStyle(Glow.ink)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                                .buttonStyle(.borderless)
                                .accessibilityLabel("\(f.name) dazunehmen")
                        }
                    }
                }
            }
            Section {
                NavigationLink { ConnectAppsPage() } label: {
                    SettingLabel(title: "Deine Apps und Uhren", symbol: "link", color: .blue)
                }
            } header: { Text("Woher die Daten kommen") }
        }
        .listStyle(.insetGrouped)
        .readableWidth()
        .navigationTitle("Deine Sportarten")
        .task {
            await prefs.load(engine)
            // Beim allerersten Besuch direkt fragen
            if !loaded, !prefs.configured, prefs.picks.isEmpty { picking = true }
            loaded = true
        }
        .sheet(isPresented: $picking) { SportPickSheet().environmentObject(engine) }
    }
}

private struct SportPickRow: View {
    let id: String?
    let title: String
    let sub: String?
    var body: some View {
        HStack(spacing: 12) {
            GlowIcon(symbol: id.map(HomeAct.icon) ?? "plus", size: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                if let sub { Text(sub).font(.footnote).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 44)
    }
}

// MARK: - „Was machst du außer Fitnessstudio?“

struct SportPickSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var prefs = SportPrefs.shared
    @State private var chosen: Set<String> = []
    @State private var more = false
    @State private var saving = false
    private static let top = 7   // die häufigsten stehen in GW_SPORTS vorn

    private var shown: [SportName] {
        more ? prefs.all : Array(prefs.all.prefix(Self.top))
    }
    // Abgewählte Sportarten mit festen Tagen: vorher sagen, was passiert
    private var ending: [String] { prefs.picks.filter { !chosen.contains($0.id) && !$0.days.isEmpty }.map(\.name) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Was machst du außer Fitnessstudio?").font(.title.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("celado zeigt dir nur, was du auswählst. Du kannst es jederzeit ändern.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    LazyVGrid(columns: Glow.columns(2, spacing: 10), spacing: 10) {
                        ForEach(shown) { s in tile(s.id, s.name) }
                        if !more {
                            Button { withAnimation(.smooth) { more = true } } label: { face("plus", "Weitere", on: false) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 12)
                }
                .padding(20)
            }
            .background(Glow.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 4) {
                    if !ending.isEmpty {
                        Text("Die festen Tage für \(ending.joined(separator: " und ")) entfallen ab jetzt.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 4)
                    }
                    Button("Speichern") { save(Array(chosen)) }
                        .buttonStyle(NowPrimaryStyle())
                        .disabled(chosen.isEmpty || saving)
                        .opacity(chosen.isEmpty ? 0.4 : 1)
                    Button("Nur Fitnessstudio") { save([]) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .disabled(saving)
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(.bar)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(.snappy, value: engine.toast).environmentObject(engine) }
        .onAppear {
            chosen = Set(prefs.picks.map(\.id))
            more = !chosen.isSubset(of: Set(prefs.all.prefix(Self.top).map(\.id)))
        }
    }

    private func save(_ keys: [String]) {
        saving = true
        let list = prefs.all.map(\.id).filter { keys.contains($0) }.map(jsString).joined(separator: ",")
        Task {
            await prefs.run("choose([\(list)])", engine)
            prefs.declineRest()
            dismiss()
        }
    }

    private func tile(_ id: String, _ name: String) -> some View {
        let on = chosen.contains(id)
        return Button {
            if on { chosen.remove(id) } else { chosen.insert(id) }
        } label: { face(HomeAct.icon(id), name, on: on) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .sensoryFeedback(.selection, trigger: on)
    }

    private func face(_ symbol: String, _ name: String, on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium)).foregroundStyle(on ? Glow.ink : Color.secondary)
                Spacer(minLength: 4)
                if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Glow.ink) }
            }
            .frame(height: 24)
            .accessibilityHidden(true)
            Text(name).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Glow.ink, lineWidth: on ? 2 : 0))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Eine Sportart: übliche Tage, Saison, was celado damit macht

struct SportDetailSettings: View {
    let id: String
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var prefs = SportPrefs.shared
    @State private var removing = false

    private var key: String { jsString(id) }
    private func run(_ call: String) { Task { await prefs.run(call, engine) } }

    var body: some View {
        List {
            if let p = prefs.picks.first(where: { $0.id == id }) {
                days(p)
                season(p)
                Section {
                    Toggle("In der Woche einplanen", isOn: Binding(get: { p.plan }, set: { run("flag(\(key),'plan',\($0))") }))
                    if p.muscles {
                        Toggle("Für müde Muskeln zählen", isOn: Binding(get: { p.legs }, set: { run("flag(\(key),'leg',\($0))") }))
                    }
                } header: { Text("Was celado damit macht") } footer: {
                    Text(p.muscles
                         ? "Zählt die Sportart für müde Muskeln, schlägt celado nach harten Einheiten ein passendes Krafttraining vor."
                         : "Eingeplante Tage stehen auf Home und in deiner Woche.")
                }
                .tint(Glow.toggle)
                Section {
                    Button("Sportart entfernen", role: .destructive) { removing = true }
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .listStyle(.insetGrouped)
        .readableWidth()
        .navigationTitle(prefs.name(id))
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

    private func days(_ p: SportPick) -> some View {
        Section {
            HStack(spacing: 0) {
                ForEach(SportPick.week, id: \.self) { w in
                    let on = p.days.contains { $0.wd == w }
                    Button { run("day(\(key),\(w))") } label: {
                        Text(SportPick.short[w]).font(.footnote.weight(.bold)).fixedSize()
                            .foregroundStyle(on ? Glow.onInk : Color.secondary)
                            .frame(width: 36, height: 36)
                            .background(on ? Glow.ink : Color(uiColor: .tertiarySystemFill), in: Circle())
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(SportPick.long[w])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
            ForEach(p.days) { d in
                VStack(alignment: .leading, spacing: 10) {
                    Stepper(value: Binding(get: { d.minutes }, set: { run("tune(\(jsString(d.id)),\($0),\(d.intensity))") }), in: 15...600, step: 15) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(SportPick.long[d.wd]).font(.body.weight(.semibold))
                            Text(d.minutes < 60 ? "\(d.minutes) min" : CoachMath.hm(Double(d.minutes))).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    Picker("Härte am \(SportPick.long[d.wd])", selection: Binding(get: { d.intensity }, set: { run("tune(\(jsString(d.id)),\(d.minutes),\($0))") })) {
                        Text("Locker").tag(1)
                        Text("Intensiv").tag(2)
                        Text("Sehr hart").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.vertical, 4)
            }
        } header: { Text("Übliche Tage") } footer: {
            if p.days.isEmpty { Text("Ohne feste Tage zählt celado nur, was du wirklich machst.") }
        }
    }

    private func season(_ p: SportPick) -> some View {
        Section("Saison") {
            Toggle("Ganzes Jahr", isOn: Binding(get: { p.from == nil }, set: { run($0 ? "season(\(key))" : (id == "ski" ? "season(\(key),12,3)" : "season(\(key),4,10)")) }))
                .tint(Glow.toggle)
            if let a = p.from, let b = p.to {
                month("Von", a) { run("season(\(key),\($0),\(b))") }
                month("Bis", b) { run("season(\(key),\(a),\($0))") }
            }
        }
    }

    private func month(_ title: String, _ v: Int, _ set: @escaping (Int) -> Void) -> some View {
        Picker(title, selection: Binding(get: { v }, set: set)) {
            ForEach(1...12, id: \.self) { Text(SportPick.months[$0 - 1]).tag($0) }
        }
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
