import SwiftUI
import UIKit

// Einstellungen hinter dem Initialen-Knopf: Profil, Kalender, Pausen-Ton, Daten, Gesundheit, Supplements.
// Die Daten liegen weiter in der Web-App (S.profile); diese Seiten lesen und schreiben sie per JavaScript.

// Text sicher als JavaScript-String einsetzen
func jsString(_ s: String) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: [s]), let t = String(data: d, encoding: .utf8) else { return "''" }
    return String(t.dropFirst().dropLast())
}

extension GlowrepEngine {
    // JavaScript ausführen und JSON zurückbekommen
    func json(_ expr: String) async -> Any? {
        guard let s = await evaluate("(function(){try{return JSON.stringify(\(expr));}catch(e){return '';}})()"),
              let d = s.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }
    // Profil ändern und speichern; die Web-App rechnet und synchronisiert danach selbst
    func saveProfile(_ js: String) {
        self.js("(function(){try{\(js);persist('profile');if(S.tab==='today')renderToday();else if(S.tab==='setup')renderSetup();}catch(e){}})()")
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

struct SettingsScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(GlowrepUser.key) private var name = ""
    @State private var need: Double = 480
    @State private var sound = true

    // Die Web-App zeigt gerade einen Abschnitt aus „Plan“ (z. B. Daten & Backup)?
    private var section: UINode? {
        guard engine.tab == "setup", let app = engine.app, app.node("back") != nil else { return nil }
        return app
    }

    private var dataRow: UINode? {
        guard engine.tab == "setup", engine.app?.node("back") == nil else { return nil }
        return NodePrune.find(engine.app?.list("nodes") ?? []) { $0.t == "row" && $0.str("title") == "Daten & Backup" }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let sec = section {
                    // Name steht jetzt im Profil, nicht mehr bei den Daten
                    NodeList(nodes: NodePrune.prune(sec.list("nodes")) { ($0.str("label") ?? "").hasPrefix("Dein Name") }, eyebrow: nil, showModeSwitch: false)
                        .navigationTitle(sec.str("title") ?? "")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button { engine.tap(sec.node("back")?.str("act")) } label: {
                                    HStack(spacing: 3) { Image(systemName: "chevron.backward").fontWeight(.semibold); Text("Einstellungen") }
                                }
                            }
                        }
                } else {
                    root
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fertig") { engine.closeSettings() }.fontWeight(.semibold)
                }
            }
        }
        .sheet(isPresented: Binding(get: { engine.settingsOpen && engine.sheetShown.wrappedValue },
                                    set: { engine.sheetShown.wrappedValue = $0 })) {
            SheetScreen().environmentObject(engine)
        }
    }

    private var root: some View {
        List {
            Section {
                NavigationLink { ProfileEditor() } label: {
                    HStack(spacing: 14) {
                        Text(GlowrepUser.initials(of: name).isEmpty ? "?" : GlowrepUser.initials(of: name))
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name.isEmpty ? "Dein Profil" : name).font(.title3.weight(.semibold))
                            Text("Profil bearbeiten").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                NavigationLink { CalendarSettings() } label: { SettingLabel(title: "Kalender", symbol: "calendar", color: .red) }
                Toggle(isOn: $sound) { SettingLabel(title: "Pausen-Ton", symbol: "bell.fill", color: .orange) }
                    .onChange(of: sound) { _, v in engine.saveProfile("S.profile.sound=\(v ? "true" : "false")") }
                if let r = dataRow {
                    Button { engine.tap(r.str("act")) } label: {
                        HStack {
                            SettingLabel(title: "Daten & Backup", symbol: "externaldrive.fill", color: .gray)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                Button {
                    engine.closeSettings()
                    engine.watchTour()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { engine.js("window.openTour && openTour()") }
                } label: { SettingLabel(title: "App-Einführung ansehen", symbol: "play.fill", color: .blue) }
                .foregroundStyle(.primary)
            } header: { Text("Allgemein") }
            Section {
                Stepper(value: $need, in: 360...600, step: 15) {
                    HStack {
                        SettingLabel(title: "Schlafbedarf", symbol: "bed.double.fill", color: .indigo)
                        Spacer()
                        Text(CoachMath.hm(need)).foregroundStyle(.secondary)
                    }
                }
                .onChange(of: need) { _, v in coach.sleepNeed = v }
                NavigationLink { SuppEditor() } label: { SettingLabel(title: "Supplements", symbol: "pills.fill", color: .purple) }
                Button {
                    if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) }
                } label: {
                    HStack {
                        SettingLabel(title: "Apple Health öffnen", symbol: "heart.fill", color: .pink)
                        Spacer()
                        Image(systemName: "arrow.up.forward.app").foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
                Button { Task { await coach.requestAccess(); await coach.load(force: true) } } label: {
                    SettingLabel(title: "Health-Daten neu laden", symbol: "arrow.clockwise", color: .green)
                }
                .foregroundStyle(.primary)
            } header: { Text("Gesundheit") } footer: {
                Text("Welche Daten Glowrep lesen darf, stellst du in der Health-App unter Profil → Apps → Glowrep ein.")
            }
            Section {
                Button("Bisherige Ansicht verwenden") { engine.closeSettings(); GlowrepMode.switchTo(native: false) }
            } header: { Text("iPhone-App") } footer: {
                Text("Wechselt zur bisherigen Ansicht der App. Zurück geht es unter Einstellungen → Glowrep.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Einstellungen")
        .onAppear { need = coach.sleepNeed }
        .task {
            if let v = await engine.json("S.profile.sound!==false") as? Bool { sound = v }
        }
    }
}

// Zeile wie in der Einstellungen-App: farbige Kachel mit Symbol, dann Titel
struct SettingLabel: View {
    let title: String
    let symbol: String
    let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title).foregroundStyle(.primary)
        }
    }
}

// MARK: - Profil

struct ProfileEditor: View {
    @EnvironmentObject var engine: GlowrepEngine
    @AppStorage(GlowrepUser.key) private var name = ""
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    Text(GlowrepUser.initials(of: draft).isEmpty ? "?" : GlowrepUser.initials(of: draft))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 88)
                        .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
            Section {
                TextField("Vorname", text: $draft)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit(save)
            } header: { Text("Name") } footer: {
                Text("Für die Begrüßung und den runden Knopf oben rechts.")
            }
        }
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { draft = name }
        .onDisappear(perform: save)
    }

    private func save() {
        let n = draft.trimmingCharacters(in: .whitespaces)
        guard n != name else { return }
        name = n
        engine.saveProfile("S.profile.name=\(jsString(n))")
    }
}

// MARK: - Kalender

struct CalendarSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var wk = Date()
    @State private var we = Date()
    @State private var events: [[String: Any]] = []
    @State private var on = false
    @State private var ok = false
    @State private var loaded = false

    private static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 16, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    private static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var body: some View {
        Form {
            Section {
                DatePicker("Montag bis Freitag", selection: $wk, displayedComponents: .hourAndMinute)
                DatePicker("Samstag und Sonntag", selection: $we, displayedComponents: .hourAndMinute)
            } header: { Text("Trainingsbeginn") } footer: {
                Text("Danach richten sich die Termine im Kalender und die Energie-Vorschau auf Home.")
            }
            if !events.isEmpty {
                Section("Deine Termine") {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, e in
                        HStack(spacing: 12) {
                            Text(String((e["wd"] as? String ?? "").prefix(2)))
                                .font(.footnote.weight(.bold))
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(e["title"] as? String ?? "").font(.body.weight(.semibold))
                                Text("\(e["wd"] as? String ?? "") · ca. \(e["mn"] as? Int ?? 0) min").font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(e["t"] as? String ?? "").font(.body.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if ok {
                Section {
                    Button(on ? "Kalender erneut abonnieren" : "Kalender abonnieren") { engine.js("calSubscribe()") }
                } footer: {
                    Text(on ? "Abonniert. Änderungen an Plan oder Uhrzeiten erscheinen automatisch, je nach Kalender nach einiger Zeit."
                            : "Deine Trainingstage als wöchentliche Termine im Apple- oder Google-Kalender, mit allen Übungen in den Notizen.")
                }
            }
        }
        .navigationTitle("Kalender")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onChange(of: wk) { _, v in if loaded { set("wk", v) } }
        .onChange(of: we) { _, v in if loaded { set("we", v) } }
    }

    private func set(_ key: String, _ d: Date) {
        engine.saveProfile("S.profile.cal=Object.assign({},S.profile.cal,{\(key):\(jsString(Self.hm(d)))})")
        Task { try? await Task.sleep(nanoseconds: 300_000_000); await load() }
    }

    private func load() async {
        let expr = """
        (function(){var T=calTimes();return {wk:T.wk,we:T.we,on:!!(S.profile.cal&&S.profile.cal.on),ok:!!calSubOK(),
          ev:calEvents().map(function(e){return {wd:WD[e.wd],title:e.act?e.lbl:'Tag '+e.k,mn:e.mn,t:e.start.slice(9,11)+':'+e.start.slice(11,13)};})};})()
        """
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        loaded = false
        wk = Self.date(o["wk"] as? String ?? "16:30")
        we = Self.date(o["we"] as? String ?? "11:00")
        on = o["on"] as? Bool ?? false
        ok = o["ok"] as? Bool ?? false
        events = o["ev"] as? [[String: Any]] ?? []
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }
}

// MARK: - Supplements

struct SuppItem: Identifiable, Equatable {
    var id: String
    var name: String
    var dose: String
    var times: [String]
}

@MainActor
final class SuppStore: ObservableObject {
    @Published var items: [SuppItem] = []
    @Published var notify = true
    @Published var loaded = false

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("{l:suppList(),n:(function(){try{return localStorage.getItem('glowrep.suppNotify')!=='off';}catch(e){return true;}})()}") as? [String: Any] else { return }
        items = (o["l"] as? [[String: Any]] ?? []).map {
            SuppItem(id: "\($0["id"] ?? "")", name: $0["n"] as? String ?? "", dose: $0["dose"] as? String ?? "", times: ($0["times"] as? [String] ?? []).filter { !$0.isEmpty })
        }
        notify = o["n"] as? Bool ?? true
        loaded = true
    }

    func save(_ engine: GlowrepEngine) {
        let arr = items.map { ["id": $0.id, "n": $0.name.trimmingCharacters(in: .whitespaces), "dose": $0.dose.trimmingCharacters(in: .whitespaces), "times": $0.times.sorted()] as [String: Any] }
        guard let d = try? JSONSerialization.data(withJSONObject: arr), let j = String(data: d, encoding: .utf8) else { return }
        engine.saveProfile("S.profile.supps=\(j)")
    }

    func setNotify(_ on: Bool, _ engine: GlowrepEngine) {
        notify = on
        engine.saveProfile("try{localStorage.setItem('glowrep.suppNotify',\(on ? "'on'" : "'off'"));}catch(e){}")
    }

    func add() -> SuppItem {
        let s = SuppItem(id: "s" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36), name: "", dose: "", times: ["08:00"])
        items.append(s)
        return s
    }
}

struct SuppEditor: View {
    @EnvironmentObject var engine: GlowrepEngine
    @StateObject private var store = SuppStore()
    @State private var editing: SuppItem?

    var body: some View {
        List {
            Section {
                if store.items.isEmpty && store.loaded {
                    Text("Noch keine Supplements angelegt.").foregroundStyle(.secondary)
                }
                ForEach(store.items) { s in
                    Button { editing = s } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "pills.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.purple, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name.isEmpty ? "Ohne Namen" : s.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                Text(([s.dose].filter { !$0.isEmpty } + [s.times.isEmpty ? "keine Uhrzeit" : s.times.sorted().joined(separator: ", ") + " Uhr"]).joined(separator: " · "))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
                .onDelete { idx in store.items.remove(atOffsets: idx); store.save(engine) }
                Button {
                    editing = store.add()
                } label: {
                    Label("Supplement hinzufügen", systemImage: "plus.circle.fill")
                }
            } footer: {
                if !store.items.isEmpty { Text("Zum Löschen nach links wischen.") }
            }
            Section {
                Toggle("Erinnerungen", isOn: Binding(get: { store.notify }, set: { store.setNotify($0, engine) }))
            } footer: {
                Text("Dein iPhone erinnert dich zu jeder Uhrzeit, auch wenn Glowrep geschlossen ist. In der Mitteilung tippst du direkt auf „Genommen“.")
            }
        }
        .navigationTitle("Supplements")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load(engine) }
        .sheet(item: $editing) { s in
            NavigationStack {
                SuppDetail(item: s) { updated in
                    if let i = store.items.firstIndex(where: { $0.id == updated.id }) { store.items[i] = updated }
                    store.save(engine)
                } onDelete: {
                    store.items.removeAll { $0.id == s.id }
                    store.save(engine)
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct SuppDetail: View {
    @State var item: SuppItem
    let onSave: (SuppItem) -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    private static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 8, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    private static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name, z. B. Kreatin", text: $item.name)
                TextField("Dosis, z. B. 5 g", text: $item.dose)
            }
            Section("Uhrzeiten") {
                ForEach(Array(item.times.enumerated()), id: \.offset) { i, t in
                    DatePicker("Einnahme \(i + 1)", selection: Binding(get: { Self.date(t) }, set: { item.times[i] = Self.hm($0) }),
                               displayedComponents: .hourAndMinute)
                }
                .onDelete { item.times.remove(atOffsets: $0) }
                Button {
                    item.times.append(item.times.isEmpty ? "08:00" : "20:00")
                } label: { Label("Uhrzeit hinzufügen", systemImage: "plus.circle.fill") }
            }
            Section {
                Button("Supplement löschen", role: .destructive) { onDelete(); dismiss() }
            }
        }
        .navigationTitle(item.name.isEmpty ? "Neues Supplement" : item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Fertig") { onSave(item); dismiss() }.fontWeight(.semibold)
            }
        }
    }
}
