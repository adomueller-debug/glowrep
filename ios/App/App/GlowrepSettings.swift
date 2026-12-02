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
                            Text("Ziele, Körper, Training, Reha und Konto").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                NavigationLink { CalendarSettings() } label: { SettingLabel(title: "Kalender", symbol: "calendar", color: .red) }
                Toggle(isOn: $sound) { SettingLabel(title: "Pausen-Ton", symbol: "bell.fill", color: .orange) }
                    .onChange(of: sound) { _, v in engine.saveProfile("S.profile.sound=\(v ? "true" : "false")") }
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
                NavigationLink { HealthSetup() } label: { SettingLabel(title: "Apple Health", symbol: "heart.fill", color: .pink) }
            } header: { Text("Gesundheit") }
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

// MARK: - Profil: alles aus dem Onboarding als Übersicht, direkt änderbar

struct ProfileEditor: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @AppStorage(GlowrepUser.key) private var name = ""
    @ObservedObject private var coach = GlowrepCoach.shared
    @State private var draft = ""
    @State private var loaded = false
    @State private var weight = ""
    @State private var goalWeight = ""
    @State private var goal = ""
    @State private var span = ""
    @State private var rate = ""
    @State private var exp = ""
    @State private var focus = ""
    @State private var warm = ""
    @State private var mob = true
    @State private var reha = false
    @State private var areas: Set<String> = []
    @State private var lvl = "2"
    @State private var days: [(Int, String, String)] = []    // Wochentag, Tag, Titel
    @State private var sports: [(String, String)] = []       // Name, Wann
    @State private var opts: [String: [[String]]] = [:]
    @State private var email = ""
    @State private var count = 0
    @State private var age: Int?
    @State private var health: (Date, Double)?
    @FocusState private var focused: Bool

    private var dataRow: UINode? {
        guard engine.tab == "setup", engine.app?.node("back") == nil else { return nil }
        return NodePrune.find(engine.app?.list("nodes") ?? []) { $0.t == "row" && $0.str("title") == "Daten & Backup" }
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    Text(GlowrepUser.initials(of: draft).isEmpty ? "?" : GlowrepUser.initials(of: draft))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 88)
                        .background(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    if !email.isEmpty { Text(email).font(.footnote).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section("Name") {
                TextField("Vorname", text: $draft)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit(saveName)
            }
            Section {
                LabeledContent("Alter", value: age.map { "\($0) Jahre" } ?? "–")
                HStack {
                    Text("Gewicht")
                    Spacer()
                    TextField("kg", text: $weight).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                    Text("kg").foregroundStyle(.secondary)
                }
                if let h = health, abs(h.1 - (Self.num(weight) ?? 0)) >= 0.1 {
                    Button("Aus Apple Health übernehmen: \(Self.fmt(h.1)) kg") { weight = Self.fmt(h.1); saveWeight() }
                        .font(.subheadline)
                }
                HStack {
                    Text("Zielgewicht")
                    Spacer()
                    TextField("kg", text: $goalWeight).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                    Text("kg").foregroundStyle(.secondary)
                }
            } header: { Text("Körper") } footer: {
                Text(age == nil ? "Das Alter kommt aus Apple Health (Geburtsdatum), dort kannst du es eintragen." : "Alter aus Apple Health.")
            }
            Section("Ziel") {
                picker("Hauptziel", $goal, "goal")
                picker("Zeitraum", $span, "span")
                if goal == "fat" || goal == "recomp" { picker("Tempo beim Abnehmen", $rate, "rate") }
            }
            Section {
                NavigationLink { CalendarSettings() } label: {
                    LabeledContent("Trainingstage", value: days.map { String(CalendarSettings.days[$0.0].prefix(2)) }.joined(separator: ", "))
                }
                LabeledContent("Schwerpunkt", value: label("focus", focus))
                picker("Erfahrung", $exp, "exp")
                picker("Aufwärmen", $warm, "warm")
                Toggle("Mobilisation zum Aufwärmen", isOn: $mob)
                Button("Plan neu erstellen …") {
                    engine.closeSettings()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { engine.js("openWizard(true)") }
                }
            } header: { Text("Training") } footer: {
                Text("Tage und Uhrzeiten änderst du unter Trainingstage. Für einen anderen Schwerpunkt erstellt Glowrep den Plan neu.")
            }
            Section {
                if sports.isEmpty {
                    Text("Noch keine").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(sports.enumerated()), id: \.offset) { _, s in
                        HStack(spacing: 12) {
                            SportIcon(name: s.0, emoji: "🏅", size: 22).frame(width: 30)
                            Text(s.0)
                            Spacer()
                            Text(s.1).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text("Sportarten") } footer: {
                Text("Neue Sportarten trägst du im Fitness-Tab unter „Sportart eintragen“ ein.")
            }
            Section {
                Toggle("Reha-Übungen und Schmerzskala", isOn: $reha)
                if reha {
                    ForEach(opts["reha"] ?? [], id: \.self) { o in
                        Button {
                            if areas.contains(o[0]) { areas.remove(o[0]) } else { areas.insert(o[0]) }
                            saveAreas()
                        } label: {
                            HStack {
                                Text(o[1]).foregroundStyle(.primary)
                                Spacer()
                                if areas.contains(o[0]) { Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold) }
                            }
                        }
                    }
                    picker("Wann spürst du es?", $lvl, "lvl")
                }
            } header: { Text("Beschwerden & Reha") }
            Section {
                LabeledContent("Gespeicherte Trainings", value: "\(count)")
                if let r = dataRow {
                    Button("Backup, Abmelden & Zurücksetzen") {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.tap(r.str("act")) }
                    }
                }
            } header: { Text("Konto & Daten") }
        }
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { saveName(); saveWeight() }
        .onChange(of: goal) { _, v in planSet("goal", v) }
        .onChange(of: span) { _, v in planSet("span", v) }
        .onChange(of: rate) { _, v in planSet("rate", v) }
        .onChange(of: exp) { _, v in if loaded { engine.saveProfile("S.profile.exp=\(jsString(v));S.profile.plan&&(S.profile.plan.exp=\(jsString(v)))") } }
        .onChange(of: warm) { _, v in if loaded { engine.saveProfile("S.profile.warm=\(jsString(v))") } }
        .onChange(of: mob) { _, v in if loaded { engine.saveProfile("S.profile.mob=\(v)") } }
        .onChange(of: reha) { _, v in if loaded { engine.saveProfile("S.profile.reha=\(v);syncCopen()") } }
        .onChange(of: lvl) { _, v in if loaded { engine.js("(function(){try{S.profile.rehaLvl=\(Int(v) ?? 2);setRehaAreas(function(L){return L;});}catch(e){}})()") } }
        .onChange(of: goalWeight) { _, v in
            if loaded, let n = Self.num(v), n >= 30, n <= 250 { engine.saveProfile("S.profile.bwGoal=\(n)") }
        }
    }

    private func picker(_ title: String, _ sel: Binding<String>, _ key: String) -> some View {
        Picker(title, selection: sel) {
            if !(opts[key] ?? []).contains(where: { $0.first == sel.wrappedValue }) { Text("–").tag(sel.wrappedValue) }
            ForEach(opts[key] ?? [], id: \.self) { o in Text(o.count > 1 ? o[1] : o[0]).tag(o[0]) }
        }
    }

    private func label(_ key: String, _ v: String) -> String {
        (opts[key] ?? []).first { $0.first == v }.map { $0.count > 1 ? $0[1] : $0[0] } ?? "–"
    }

    static func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }
    static func fmt(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: ",0", with: "") }

    private func planSet(_ k: String, _ v: String) {
        guard loaded else { return }
        engine.saveProfile("S.profile.plan=Object.assign({date:today()},S.profile.plan,{\(k):\(jsString(v))})")
    }

    private func saveName() {
        let n = draft.trimmingCharacters(in: .whitespaces)
        guard loaded, n != name else { return }
        name = n
        engine.saveProfile("S.profile.name=\(jsString(n))")
    }

    private func saveWeight() {
        guard loaded, let n = Self.num(weight), n >= 30, n <= 250 else { return }
        engine.saveProfile("if(bwNow()!==\(n)){S.profile.bw=(S.profile.bw||[]).filter(function(x){return x.d!==today();}).concat([{d:today(),kg:\(n)}]);if(S.profile.bwStart==null)S.profile.bwStart=\(n);}")
    }

    private func saveAreas() {
        let list = areas.sorted().map { jsString($0) }.joined(separator: ",")
        engine.js("(function(){try{setRehaAreas(function(){return [\(list)];});}catch(e){}})()")
    }

    private func load() async {
        let expr = """
        (function(){var P=S.profile.plan||{},q=function(k){var x=GA_Q.find(function(g){return g.k===k;});return x?x.o:[];};
          var acc=window.GB_ACCOUNT?((GB_ACCOUNT().match(/<b[^>]*>([^<]*)<\\/b>/)||[])[1]||''):'';
          return {bw:bwNow(),goalW:bwGoalVal(),goal:P.goal||'',span:P.span||'',rate:P.rate||'',exp:String(S.profile.exp||P.exp||''),
            focus:S.profile.focus||'',warm:S.profile.warm||'erg',mob:S.profile.mob!==false,reha:rehaOn(),areas:rehaAreas(),lvl:String(rehaLvl()),
            days:Object.keys(DAYS).filter(function(k){return DAYS[k].items&&DAYS[k].items.length;}).map(function(k){return [DAYS[k].wd,k,DAYS[k].title];}),
            sports:actList().map(function(a){return [actName(a),a.wd!=null?WD[a.wd]:a.d];}),
            email:acc,n:Object.keys(S.sessions).length,
            opts:{goal:q('goal'),span:q('span'),rate:q('rate'),exp:LVL.map(function(x){return [x[0],x[1]];}),focus:FOCUS.map(function(x){return [x[0],x[1]];}),
              warm:WARM_OPT.map(function(x){return [x[0],x[1]];}),reha:Object.keys(REHA).map(function(k){return [k,REHA[k].t];}),
              lvl:REHA_LVL.map(function(x){return [String(x[0]),x[1]];})}};})()
        """
        loaded = false
        draft = name
        age = coach.age()
        if let o = await engine.json(expr) as? [String: Any] {
            weight = (o["bw"] as? NSNumber).map { Self.fmt($0.doubleValue) } ?? ""
            goalWeight = (o["goalW"] as? NSNumber).map { Self.fmt($0.doubleValue) } ?? ""
            goal = o["goal"] as? String ?? ""
            span = o["span"] as? String ?? ""
            rate = o["rate"] as? String ?? ""
            exp = o["exp"] as? String ?? ""
            focus = o["focus"] as? String ?? ""
            warm = o["warm"] as? String ?? "erg"
            mob = o["mob"] as? Bool ?? true
            reha = o["reha"] as? Bool ?? false
            areas = Set(o["areas"] as? [String] ?? [])
            lvl = o["lvl"] as? String ?? "2"
            days = (o["days"] as? [[Any]] ?? []).compactMap { a in
                guard a.count >= 3, let wd = (a[0] as? NSNumber)?.intValue else { return nil }
                return (wd, a[1] as? String ?? "", a[2] as? String ?? "")
            }.sorted { ($0.0 + 6) % 7 < ($1.0 + 6) % 7 }
            sports = (o["sports"] as? [[Any]] ?? []).map { ($0.first as? String ?? "", $0.count > 1 ? ($0[1] as? String ?? "") : "") }
            email = o["email"] as? String ?? ""
            count = (o["n"] as? NSNumber)?.intValue ?? 0
            if let op = o["opts"] as? [String: Any] {
                var out: [String: [[String]]] = [:]
                for (k, v) in op { out[k] = (v as? [[Any]] ?? []).map { $0.map { "\($0)" } } }
                opts = out
            }
        }
        health = await coach.bodyMass()
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }
}

// MARK: - Apple Health: was Glowrep liest, Freigaben anfragen und in Health ändern

struct HealthSetup: View {
    @ObservedObject private var coach = GlowrepCoach.shared

    private let kinds: [(String, String, String, Color)] = [
        ("sleep", "Schlaf", "bed.double.fill", .indigo), ("hrv", "Herzfrequenzvariabilität", "waveform.path.ecg", .pink),
        ("rhr", "Ruhepuls", "heart.fill", .red), ("hr", "Puls", "heart.text.square.fill", .red),
        ("resp", "Atemfrequenz", "lungs.fill", .teal), ("temp", "Hauttemperatur im Schlaf", "thermometer.medium", .orange),
        ("steps", "Schritte", "figure.walk", .green), ("workouts", "Trainings", "figure.strengthtraining.traditional", .orange)
    ]

    var body: some View {
        List {
            Section {
                ForEach(kinds, id: \.0) { k in
                    HStack {
                        SettingLabel(title: k.1, symbol: k.2, color: k.3)
                        Spacer()
                        if coach.found.contains(k.0) {
                            Label("Daten da", systemImage: "checkmark.circle.fill").labelStyle(.iconOnly).foregroundStyle(.green)
                        } else {
                            Text("keine Daten").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: { Text("Was Glowrep liest") } footer: {
                Text("Dazu Gewicht, Größe und Geburtsdatum für dein Profil. Glowrep liest nur und schreibt nichts in Health. Alles wird auf dem iPhone gerechnet.")
            }
            Section {
                Button { Task { await coach.askAgain() } } label: {
                    SettingLabel(title: "Freigaben anfragen", symbol: "checkmark.shield.fill", color: .blue)
                }
                .foregroundStyle(.primary)
                Button { Task { await coach.load(force: true) } } label: {
                    SettingLabel(title: "Daten neu laden", symbol: "arrow.clockwise", color: .green)
                }
                .foregroundStyle(.primary)
            } footer: {
                Text("„Freigaben anfragen“ zeigt das Fenster von Apple, solange es noch Datenarten gibt, die du noch nicht beantwortet hast.")
            }
            Section {
                Button {
                    if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) }
                } label: {
                    HStack {
                        SettingLabel(title: "Health-App öffnen", symbol: "heart.fill", color: .pink)
                        Spacer()
                        Image(systemName: "arrow.up.forward.app").foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 8) {
                    step(1, "Oben rechts auf dein Profilbild tippen")
                    step(2, "„Apps“ unter Datenschutz wählen")
                    step(3, "„Glowrep“ antippen")
                    step(4, "Datenarten ein- oder ausschalten")
                }
                .padding(.vertical, 4)
            } header: { Text("Freigaben ändern oder entfernen") } footer: {
                Text("Apple erlaubt Apps nicht, direkt zu dieser Seite zu springen. Danach hier „Daten neu laden“ tippen.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Color.pink, in: Circle())
            Text(text).font(.subheadline)
        }
    }
}

// MARK: - Kalender

// Ein Termin im Wochenplan: Trainingstag (Tag A …) oder eigene Sportart
struct CalEvent: Identifiable, Equatable {
    let id: String        // „k:A“ oder „a:<id>“
    let title: String
    let minutes: Int
    var wd: Int           // 0 = Sonntag … 6 = Samstag
    var time: String
    var own: Bool         // eigene Uhrzeit statt Standard
}

struct CalendarSettings: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var wk = Date()
    @State private var we = Date()
    @State private var events: [CalEvent] = []
    @State private var on = false
    @State private var ok = false
    @State private var loaded = false

    static let days = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]
    static let order = [1, 2, 3, 4, 5, 6, 0]

    static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 16, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    var body: some View {
        Form {
            if !events.isEmpty {
                Section {
                    ForEach(events) { e in
                        NavigationLink { CalEventEditor(event: e) { changed in apply(old: e, new: changed) } } label: {
                            HStack(spacing: 12) {
                                Text(String(Self.days[e.wd].prefix(2)))
                                    .font(.footnote.weight(.bold))
                                    .frame(width: 34, height: 34)
                                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(e.title).font(.body.weight(.semibold))
                                    Text("\(Self.days[e.wd]) · ca. \(e.minutes) min").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(e.time).font(.body.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Deine Trainingstage") } footer: {
                    Text("Antippen, um Wochentag oder Uhrzeit zu ändern. Liegt auf dem neuen Tag schon ein Training, tauschen die beiden.")
                }
            }
            Section {
                DatePicker("Montag bis Freitag", selection: $wk, displayedComponents: .hourAndMinute)
                DatePicker("Samstag und Sonntag", selection: $we, displayedComponents: .hourAndMinute)
            } header: { Text("Standard-Uhrzeit") } footer: {
                Text("Gilt für alle Termine ohne eigene Uhrzeit. Danach richten sich Kalender und Energie-Vorschau auf Home.")
            }
            if ok {
                Section {
                    Button(on ? "Kalender erneut abonnieren" : "Kalender abonnieren") { engine.js("calSubscribe()") }
                } footer: {
                    Text(on ? "Abonniert. Änderungen an Tagen oder Uhrzeiten erscheinen automatisch, je nach Kalender nach einiger Zeit."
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
        reload()
    }

    private func reload() { Task { try? await Task.sleep(nanoseconds: 400_000_000); await load() } }

    // Tag und Uhrzeit eines Termins speichern
    private func apply(old: CalEvent, new: CalEvent) {
        if new.wd != old.wd {
            if old.id.hasPrefix("k:") {
                let k = jsString(String(old.id.dropFirst(2)))
                engine.js("""
                (function(){try{var k=\(k),w=\(new.wd);peEdit(function(P){var d=P.days[k];if(!d)return;
                  Object.keys(P.days).forEach(function(x){if(x!==k&&P.days[x].wd===w)P.days[x].wd=d.wd;});d.wd=w;});}catch(e){}})()
                """)
            } else {
                let id = jsString(String(old.id.dropFirst(2)))
                engine.saveProfile("(S.profile.acts||[]).forEach(function(a){if(a.id===\(id)&&a.wd!=null)a.wd=\(new.wd);})")
            }
        }
        if new.own != old.own || (new.own && new.time != old.time) {
            let v = new.own ? jsString(new.time) : "undefined"
            engine.saveProfile("var c=Object.assign({},S.profile.cal);c.t=Object.assign({},c.t);c.t[\(jsString(old.id))]=\(v);if(c.t[\(jsString(old.id))]===undefined)delete c.t[\(jsString(old.id))];S.profile.cal=c")
        }
        reload()
    }

    private func load() async {
        let expr = """
        (function(){var T=calTimes();return {wk:T.wk,we:T.we,on:!!(S.profile.cal&&S.profile.cal.on),ok:!!calSubOK(),
          ev:calEvents().map(function(e){var id=e.act?'a:'+e.act:'k:'+e.k;return {id:id,wd:e.wd,title:e.act?e.lbl:'Tag '+e.k+' · '+((DAYS[e.k]||{}).title||''),mn:e.mn,own:!!calT(id),t:e.start.slice(9,11)+':'+e.start.slice(11,13)};})};})()
        """
        guard let o = await engine.json(expr) as? [String: Any] else { return }
        loaded = false
        wk = Self.date(o["wk"] as? String ?? "16:30")
        we = Self.date(o["we"] as? String ?? "11:00")
        on = o["on"] as? Bool ?? false
        ok = o["ok"] as? Bool ?? false
        events = (o["ev"] as? [[String: Any]] ?? []).map {
            CalEvent(id: $0["id"] as? String ?? "", title: $0["title"] as? String ?? "", minutes: ($0["mn"] as? NSNumber)?.intValue ?? 0,
                     wd: ($0["wd"] as? NSNumber)?.intValue ?? 1, time: $0["t"] as? String ?? "", own: $0["own"] as? Bool ?? false)
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        loaded = true
    }
}

// Einen Termin ändern: Wochentag und (eigene) Uhrzeit
struct CalEventEditor: View {
    let event: CalEvent
    let save: (CalEvent) -> Void
    @State private var draft: CalEvent
    @State private var time = Date()

    init(event: CalEvent, save: @escaping (CalEvent) -> Void) {
        self.event = event
        self.save = save
        _draft = State(initialValue: event)
        _time = State(initialValue: CalendarSettings.date(event.time))
    }

    var body: some View {
        Form {
            Section("Wochentag") {
                Picker("Wochentag", selection: $draft.wd) {
                    ForEach(CalendarSettings.order, id: \.self) { d in Text(CalendarSettings.days[d]).tag(d) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Toggle("Eigene Uhrzeit", isOn: $draft.own)
                if draft.own {
                    DatePicker("Beginn", selection: $time, displayedComponents: .hourAndMinute)
                }
            } header: { Text("Uhrzeit") } footer: {
                Text(draft.own ? "Nur für diesen Termin." : "Es gilt die Standard-Uhrzeit (unter der Woche oder am Wochenende).")
            }
        }
        .navigationTitle(event.title)
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            var d = draft
            d.time = CalendarSettings.hm(time)
            if d != event { save(d) }
        }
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
