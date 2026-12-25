import SwiftUI
import Charts
import UIKit
import EventKit

// Einstellungen hinter dem Initialen-Knopf: Profil, Kalender, Pausen-Ton, Daten, Gesundheit, Supplements.
// Die Daten liegen weiter in der Web-App (S.profile); diese Seiten lesen und schreiben sie per JavaScript.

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

struct SettingsScreen: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(GlowrepUser.key) private var name = ""
    @ObservedObject private var sports = SportPrefs.shared
    private var sportsValue: String {
        if sports.picks.count == 1 { return sports.picks[0].name }
        if !sports.picks.isEmpty { return "\(sports.picks.count)" }
        return sports.configured ? "Keine" : "Auswählen"
    }
    @State private var need: Double = 480
    @State private var sound = true
    @State private var savedSound: Bool?   // zuletzt gespeicherter Wert: Laden löst kein erneutes Speichern aus

    // Die Web-App zeigt gerade einen Abschnitt aus „Plan“ (z. B. Daten & Backup)?
    private var section: UINode? {
        guard engine.appTab == "setup", let app = engine.app, app.node("back") != nil else { return nil }
        return app
    }

    private var dataRow: UINode? {
        guard engine.appTab == "setup", engine.app?.node("back") == nil else { return nil }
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
                                    HStack(spacing: 3) { Image(systemName: "chevron.backward").symbolA11y("chevron.backward").fontWeight(.semibold); Text("Einstellungen") }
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

    @State private var calValue = ""
    @State private var calSub = ""
    @State private var suppCount = 0
    @State private var aiShort = CeladoAI.short

    // Einstellungen als Kacheln wie im Rest der App (Jonas 2026-12-04): oben das Profil, darunter je Eintrag eine Kachel.
    // Datenschutz und Konto löschen stehen jetzt ganz unten im Profil.
    private var root: some View {
        ScrollView {
            VStack(spacing: 14) {
                NavigationLink { ProfileEditor() } label: {
                    HStack(spacing: 14) {
                        Text(GlowrepUser.initials(of: name).isEmpty ? "?" : GlowrepUser.initials(of: name))
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                            .foregroundStyle(Glow.onInk)
                            .frame(width: 60, height: 60)
                            .background(Glow.ink, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name.isEmpty ? "Dein Profil" : name).font(.title3.weight(.bold))
                            Text("Ziele, Körper, Training, Reha und Konto").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .glowCardBackground()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                GlowSectionLabel(text: "Allgemein")
                LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
                    NavigationLink { CalendarSettings() } label: {
                        SettingTile(symbol: "calendar", title: "Kalender", value: calValue.isEmpty ? "Termine" : calValue,
                                    sub: calSub.isEmpty ? "Tage und Uhrzeiten" : calSub, chevron: true, color: .red)
                    }
                    .buttonStyle(.plain)
                    SettingTile(symbol: sound ? "bell.fill" : "bell.slash.fill", title: "Pausen-Ton", value: sound ? "An" : "Aus", sub: "Ton am Ende der Pause", color: .orange) {
                        Toggle("Pausen-Ton", isOn: $sound).labelsHidden().tint(Glow.toggle)
                    }
                    Button {
                        engine.closeSettings()
                        engine.watchTour()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { engine.js("window.openTour && openTour()") }
                    } label: {
                        SettingTile(symbol: "play.fill", title: "Einführung", value: "Ansehen", sub: "Die App in 1 Minute", chevron: true, color: .blue)
                    }
                    .buttonStyle(.plain)
                    // Apple-KI als vierte Kachel unter Allgemein (Jonas 2026-12-15)
                    NavigationLink { AISettings() } label: {
                        SettingTile(symbol: "sparkles", title: "Apple-KI", value: aiShort,
                                    sub: "Texte und Sprache", chevron: true, color: .purple)
                    }
                    .buttonStyle(.plain)
                }

                GlowSectionLabel(text: "Gesundheit")
                LazyVGrid(columns: Glow.columns(2, spacing: 12), spacing: 12) {
                    SettingTile(symbol: "bed.double.fill", title: "Schlafbedarf", value: CoachMath.hm(need), sub: "pro Nacht", color: .indigo) {
                        HStack(spacing: 6) {
                            stepButton("minus") { need = max(360, need - 15) }
                            stepButton("plus") { need = min(600, need + 15) }
                        }
                    }
                    NavigationLink { SuppEditor() } label: {
                        SettingTile(symbol: "pills.fill", title: "Supplements", value: suppCount == 0 ? "Keine" : "\(suppCount)",
                                    sub: suppCount == 0 ? "Tippen zum Einrichten" : "eingetragen", chevron: true, color: .mint)
                    }
                    .buttonStyle(.plain)
                    NavigationLink { SportsPage() } label: {
                        SettingTile(symbol: "figure.run", title: "Deine Sportarten",
                                    value: sportsValue,
                                    sub: "Außer Fitnessstudio", chevron: true, color: .green)
                    }
                    .buttonStyle(.plain)
                    NavigationLink { HealthSetup() } label: {
                        SettingTile(symbol: "heart.fill", title: "Apple Health", value: coach.found.isEmpty ? "Einrichten" : coach.found.count == 1 ? "1 Datenart" : "\(coach.found.count) Datenarten",
                                    sub: "Freigaben und Daten", chevron: true, color: .pink)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Glow.bg)
        .navigationTitle("Einstellungen")
        .onAppear { need = coach.sleepNeed; aiShort = CeladoAI.short }
        .task { await sports.load(engine) }
        .onChange(of: need) { _, v in coach.sleepNeed = v }
        .onChange(of: sound) { _, v in
            guard v != savedSound else { return }
            savedSound = v
            engine.saveProfile("S.profile.sound=\(v ? "true" : "false")")
        }
        .sensoryFeedback(.selection, trigger: need)
        .task {
            if let v = await engine.json("S.profile.sound!==false") as? Bool { savedSound = v; sound = v }
            if let o = await engine.json("(function(){var T=calTimes(),a=!!(S.profile.cal&&S.profile.cal.on&&calSubOK());return {cal:a?'Abonniert':T.wk+' Uhr',sub:a?'im iPhone-Kalender':'Wochenende '+T.we+' Uhr',n:suppList().length};})()") as? [String: Any] {
                calValue = o["cal"] as? String ?? ""
                calSub = o["sub"] as? String ?? ""
                suppCount = (o["n"] as? NSNumber)?.intValue ?? 0
            }
        }
    }

    private func stepButton(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).symbolA11y(symbol).font(.caption.weight(.bold)).frame(width: 14, height: 14)
        }
        .glowStyle(prominent: false).buttonBorderShape(.circle).controlSize(.small)
        .accessibilityLabel(symbol == "plus" ? "Mehr" : "Weniger")
    }
}

// MARK: - Apple-KI: was sie in celado macht, ob sie läuft, und ein Schalter für die Texte

struct AISettings: View {
    @AppStorage(NowPhrase.offKey) private var aiOff = false
    @AppStorage(NowPhrase.logKey) private var lastLog = ""
    @State private var testing = false
    @State private var testResult: String?
    @State private var status = CeladoAI.status
    @State private var on = CeladoAI.available
    @State private var feedback = AIFeedback.all
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                GlowCard("Stand", symbol: "sparkles", color: .purple) {
                    HStack(spacing: 10) {
                        Circle().fill(on ? Color.green : Color.secondary.opacity(0.5)).frame(width: 9, height: 9)
                        Text(on ? "Läuft auf diesem iPhone" : "Läuft gerade nicht").font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    Text(status).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !on {
                        Button {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        } label: {
                            Text("iPhone-Einstellungen öffnen").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                        }
                        .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.regular)
                    }
                }
                // Test: zeigt genau, ob und warum ein Home-Text (mit Funken) kommt oder nicht
                GlowCard("Test", symbol: "checkmark.seal.fill") {
                    Text(lastLog.isEmpty ? "Noch kein Home-Text versucht. Öffne Home einmal." : "Letzter Home-Text: " + lastLog)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Task { testing = true; testResult = await NowPhrase.shared.test(); testing = false }
                    } label: {
                        HStack(spacing: 8) {
                            if testing { ProgressView() }
                            Text(testing ? "Teste …" : "Jetzt testen").font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.regular)
                    .disabled(testing)
                    if let testResult {
                        Text(testResult).font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                // Rückmeldungen (Daumen in Frag celado, lange drücken auf den Home-Satz): ansehen, teilen, löschen
                if !feedback.isEmpty {
                    GlowCard("Deine Rückmeldungen", symbol: "hand.thumbsup.fill") {
                        let good = feedback.filter { $0["gut"] == "1" }.count
                        Text("\(good) gut, \(feedback.count - good) passt nicht. Teile sie, damit die Texte besser werden.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ShareLink(item: AIFeedback.text) {
                            Text("Rückmeldungen teilen").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                        }
                        .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.regular)
                        Button(role: .destructive) { AIFeedback.clear(); feedback = [] } label: {
                            Text("Löschen").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                GlowCard("Was die KI macht", symbol: "text.bubble.fill") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Self.uses, id: \.0) { u in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.0).font(.subheadline.weight(.semibold))
                                Text(u.1).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Divider()
                    GlowCardRow("Texte vom iPhone formulieren") {
                        Toggle("Texte vom iPhone formulieren", isOn: Binding(get: { !aiOff }, set: { aiOff = !$0 }))
                            .labelsHidden().tint(Glow.toggle)
                    }
                    Text("Alles läuft auf dem iPhone. Deine Daten verlassen das Gerät nicht.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
            .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(Glow.bg)
        .navigationTitle("Apple-KI")
        .navigationBarTitleDisplayMode(.inline)
        // Zurück aus den iPhone-Einstellungen: Stand neu lesen
        .onChange(of: phase) { _, p in if p == .active { refresh() } }
        .onAppear { refresh() }
    }

    private func refresh() { status = CeladoAI.status; on = CeladoAI.available; feedback = AIFeedback.all }

    private static let uses: [(String, String)] = [
        ("Home-Texte", "Formuliert den Satz auf Home persönlicher. Erkennbar am Funken-Zeichen."),
        ("Frag celado", "Fragen an deine Trainingsdaten, unten auf Home."),
        ("Sprache", "Sätze per Mikrofon eintragen, auch mit Siri."),
        ("Siri und Suche", "„Starte mein Training in celado“, „Was steht heute in celado an?“, „Frag celado“. Übungen findest du auch in der iPhone-Suche."),
        ("Beschwerden", "Beschreib in eigenen Worten, was weh tut."),
        ("Übungssuche", "Suche in Alltagssprache, zum Beispiel „etwas für den Rücken ohne Geräte“.")
    ]
}

// MARK: - Kacheln für Einstellungen und Profil (gleiches Aussehen wie die Plan-Kacheln)

extension View {
    // Kartenhintergrund wie überall in celado
    func glowCardBackground() -> some View {
        background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// Graphit-Symbol im abgerundeten Quadrat (Rot nur für Reha und Löschen)
struct GlowIcon: View {
    let symbol: String
    var color: Color? = nil
    var size: CGFloat = 28
    var body: some View {
        Image(systemName: symbol).symbolA11y(symbol).font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(color == nil ? Glow.onSoft : Color.white)
            .frame(width: size, height: size)
            .background(color ?? Glow.soft, in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
    }
}

// Kleine Überschrift über einer Gruppe von Kacheln
struct GlowSectionLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 6)
    }
}

// Eine Einstellung als Kachel: Symbol, Titel, großer Wert, Hinweis; rechts oben ein Pfeil oder ein Bedienelement
struct SettingTile<Accessory: View>: View {
    let symbol: String
    let title: String
    let value: String
    var sub: String? = nil
    var chevron = false
    var color: Color? = nil
    let accessory: Accessory

    init(symbol: String, title: String, value: String, sub: String? = nil, chevron: Bool = false, color: Color? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.symbol = symbol; self.title = title; self.value = value; self.sub = sub; self.chevron = chevron; self.color = color
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                GlowIcon(symbol: symbol, color: color)
                Spacer(minLength: 4)
                accessory
                if chevron {
                    Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .frame(height: 32)
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                Text(value).font(.title3.weight(.bold)).foregroundStyle(.primary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                if let sub = sub {
                    Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .topLeading)
        .glowCardBackground()
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension SettingTile where Accessory == EmptyView {
    init(symbol: String, title: String, value: String, sub: String? = nil, chevron: Bool = false, color: Color? = nil) {
        self.init(symbol: symbol, title: title, value: value, sub: sub, chevron: chevron, color: color) { EmptyView() }
    }
}

// Karte mit Kopf (Symbol + Titel) und Inhalt, für das Profil
struct GlowCard<Content: View>: View {
    let title: String
    let symbol: String
    var color: Color? = nil
    let content: Content
    init(_ title: String, symbol: String, color: Color? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.symbol = symbol; self.color = color; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GlowIcon(symbol: symbol, color: color)
                Text(title).font(.headline)
                Spacer()
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .glowCardBackground()
    }
}

// Zeile in einer Karte: Titel links, Wert oder Bedienelement rechts
struct GlowCardRow<Trailing: View>: View {
    let title: String
    let trailing: Trailing
    init(_ title: String, @ViewBuilder trailing: () -> Trailing) { self.title = title; self.trailing = trailing() }
    var body: some View {
        // Passt alles in eine Zeile: Titel links, Wert rechts. Sonst steht der Wert unter dem Titel,
        // statt dass beide Texte umbrechen und sich überlagern.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                Text(title).foregroundStyle(.primary).lineLimit(1).fixedSize()
                Spacer(minLength: 12)
                trailing.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                trailing.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 44)
    }
}

// Zeile wie in der Einstellungen-App: farbige Kachel mit Symbol, dann Titel
struct SettingLabel: View {
    let title: String
    let symbol: String
    let color: Color
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).symbolA11y(symbol)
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
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(GlowrepUser.key) private var name = ""
    @AppStorage(MuscleFigure.key) private var figure = "auto"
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
    @State private var pickAreas = false
    @State private var painOpen = false   // Beschwerden in eigenen Worten (GlowrepPain.swift)
    @AppStorage(NowNotes.trainKey) private var noteTrain = true
    @AppStorage(NowNotes.bedKey) private var noteBed = true
    @State private var lvl = "2"
    @State private var days: [(Int, String, String)] = []    // Wochentag, Tag, Titel
    @State private var sports: [(String, String)] = []       // Name, Wann
    @State private var opts: [String: [[String]]] = [:]
    @State private var email = ""
    @State private var count = 0
    @State private var age: Int?
    @State private var health: (Date, Double)?
    @State private var askDelete = false
    @FocusState private var focused: Bool
    @FocusState private var field: Int?

    private var dataRow: UINode? {
        guard engine.appTab == "setup", engine.app?.node("back") == nil else { return nil }
        return NodePrune.find(engine.app?.list("nodes") ?? []) { $0.t == "row" && $0.str("title") == "Daten & Backup" }
    }

    var body: some View {
        // Jeder Bereich als eigene Kachel wie im Rest der App (Jonas 2026-12-04); ganz unten Datenschutz und Konto löschen
        ScrollView {
            VStack(spacing: 14) {
                heroCard
                bodyCard
                goalCard
                trainingCard
                sportsCard
                rehaCard
                dataCard
                accountCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Glow.bg)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            // Nur wenn ein eigenes Feld aktiv ist: sonst zweimal „Fertig“ über der Tastatur (Frontend-Prüfung)
            ToolbarItemGroup(placement: .keyboard) {
                if focused || field != nil {
                    Spacer()
                    Button("Fertig") { focused = false; field = nil; saveName(); saveWeight() }
                }
            }
        }
        .confirmationDialog("Konto löschen?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Konto endgültig löschen", role: .destructive) {
                engine.closeSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.js("window.GB&&GB.deleteAccount&&GB.deleteAccount(true)") }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dein Konto und alle Daten werden endgültig gelöscht. Das lässt sich nicht rückgängig machen.")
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

    // Auswahl-Zeile: eigenes Menü-Label statt Picker-Knopf, damit lange Werte sauber umbrechen
    // und die Zeile mitwächst (vorher lagen „Hauptziel“ und „Zeitraum“ übereinander).
    private func picker(_ title: String, _ sel: Binding<String>, _ key: String) -> some View {
        let current = (opts[key] ?? []).first { $0.first == sel.wrappedValue }.map { $0.count > 1 ? $0[1] : $0[0] } ?? "–"
        return GlowCardRow(title) {
            Menu {
                Picker(title, selection: sel) {
                    if !(opts[key] ?? []).contains(where: { $0.first == sel.wrappedValue }) { Text("–").tag(sel.wrappedValue) }
                    ForEach(opts[key] ?? [], id: \.self) { o in Text(o.count > 1 ? o[1] : o[0]).tag(o[0]) }
                }
            } label: {
                HStack(alignment: .center, spacing: 5) {
                    Text(current)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.up.chevron.down").symbolA11y("chevron.up.chevron.down").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Kacheln

    private var heroCard: some View {
        VStack(spacing: 12) {
            Text(GlowrepUser.initials(of: draft).isEmpty ? "?" : GlowrepUser.initials(of: draft))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(Glow.onInk)
                .frame(width: 88, height: 88)
                .background(Glow.ink, in: Circle())
            TextField("Vorname", text: $draft)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .textContentType(.givenName)
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(saveName)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                .frame(maxWidth: 260)
            if !email.isEmpty { Text(email).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20).padding(.horizontal, 16)
        .glowCardBackground()
    }

    private var bodyCard: some View {
        // Große Schrift: Alter, Gewicht, Ziel untereinander, sonst wurde „62,5“ zu „6…“ (KI-Tester 2026-12-24)
        let row: AnyLayout = typeSize >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return GlowCard("Körper", symbol: "figure.stand", color: .blue) {
            row {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Alter").font(.caption).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(age.map { "\($0)" } ?? "–").scaledFont(size: 24, weight: .bold, design: .rounded).monospacedDigit()
                        Text("J.").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .tertiarySystemFill).opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .frame(maxWidth: .infinity)
                kgField("Gewicht", $weight, 1)
                kgField("Ziel", $goalWeight, 2)
            }
            if let h = health, abs(h.1 - (Self.num(weight) ?? 0)) >= 0.1 {
                Button { weight = Self.fmt(h.1); saveWeight() } label: {
                    Label("Aus Apple Health: \(Self.fmt(h.1)) kg", systemImage: "heart.fill").font(.footnote.weight(.semibold))
                }
                .tint(.pink)
                .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.small)
            }
            Text(age == nil ? "Das Alter kommt aus Apple Health (Geburtsdatum), dort kannst du es eintragen." : "Alter aus Apple Health.")
                .font(.footnote).foregroundStyle(.secondary)
            Divider()
            GlowCardRow("Figur bei Muskel-Erholung") {
                Picker("Figur", selection: $figure) {
                    Text(MuscleFigure.healthFemale ? "Automatisch (Frau)" : "Automatisch").tag("auto")
                    Text("Mann").tag("m")
                    Text("Frau").tag("w")
                }
                .pickerStyle(.menu)
                .tint(.secondary)
            }
        }
    }

    private func kgField(_ label: String, _ text: Binding<String>, _ id: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                TextField("–", text: text)
                    .scaledFont(size: 24, weight: .bold, design: .rounded).monospacedDigit()
                    .keyboardType(.decimalPad)
                    .focused($field, equals: id)
                Text("kg").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .frame(maxWidth: .infinity)
    }

    // Zielgewicht, Zeitraum und Tempo passen nicht zusammen (KI-Tester 2026-12-24: 8 kg in 3 Monaten bei „ca. 0,5 %“)
    private var paceHint: String? {
        guard let now = Self.num(weight), let to = Self.num(goalWeight), let weeks = Double(span), let r = Double(rate),
              now > to, weeks > 0, r > 0 else { return nil }
        let need: Double = (now - to) / weeks, pace: Double = now * r / 100
        guard need > pace * 1.2 else { return nil }
        func one(_ v: Double) -> String { Self.fmt((v * 10).rounded() / 10) }
        return "Für \(one(to))\u{00A0}kg in diesem Zeitraum wären etwa \(one(need))\u{00A0}kg pro Woche nötig. Dein Tempo bringt etwa \(one(pace))\u{00A0}kg."
    }

    private var goalCard: some View {
        GlowCard("Ziel", symbol: "target", color: .orange) {
            VStack(spacing: 0) {
                picker("Hauptziel", $goal, "goal")
                Divider()
                picker("Zeitraum", $span, "span")
                if goal == "fat" || goal == "recomp" {
                    Divider()
                    picker("Tempo beim Abnehmen", $rate, "rate")
                    if let paceHint {
                        Text(paceHint).font(.footnote).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                    }
                }
            }
        }
    }

    private var trainingCard: some View {
        GlowCard("Training", symbol: "dumbbell.fill", color: .green) {
            NavigationLink { CalendarSettings() } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Trainingstage").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 6) {
                        ForEach(CalendarSettings.order, id: \.self) { wd in
                            let on = days.contains { $0.0 == wd }
                            Text(String(CalendarSettings.dayName(wd).prefix(2)))
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity).frame(height: 30)
                                .foregroundStyle(on ? Glow.onInk : Color.secondary)
                                .background(on ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)),
                                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) {
                Divider()
                GlowCardRow("Schwerpunkt") { Text(label("focus", focus)).foregroundStyle(.secondary) }
                Divider()
                picker("Erfahrung", $exp, "exp")
                Divider()
                picker("Aufwärmen", $warm, "warm")
                Divider()
                GlowCardRow("Mobilisation zum Aufwärmen") { Toggle("Mobilisation", isOn: $mob).labelsHidden().tint(Glow.toggle) }
                // Persönliche Mitteilungen (GlowrepNow.swift, NowNotes)
                Divider()
                GlowCardRow("Erinnern ans Training") { Toggle("Erinnern ans Training", isOn: $noteTrain).labelsHidden().tint(Glow.toggle) }
                Divider()
                GlowCardRow("Erinnern ans Schlafengehen") { Toggle("Erinnern ans Schlafengehen", isOn: $noteBed).labelsHidden().tint(Glow.toggle) }
                Divider()
                StudioSettingsRow()
            }
            .onChange(of: noteTrain) { _, _ in Task { await NowNotes.schedule(engine, force: true) } }
            .onChange(of: noteBed) { _, _ in Task { await NowNotes.schedule(engine, force: true) } }
            Button {
                engine.closeSettings()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { engine.js("openWizard(true)") }
            } label: {
                Label("Plan neu erstellen", systemImage: "arrow.triangle.2.circlepath").font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.regular)
            Text("Tage und Uhrzeiten änderst du unter Trainingstage. Für einen anderen Schwerpunkt erstellt celado den Plan neu.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var sportsCard: some View {
        GlowCard("Feste Sport-Tage", symbol: "figure.run", color: .teal) {
            if sports.isEmpty {
                Text("Noch keine").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sports.enumerated()), id: \.offset) { i, s in
                        if i > 0 { Divider() }
                        HStack(spacing: 12) {
                            SportIcon(name: s.0, emoji: "🏅", size: 22).frame(width: 30)
                            Text(s.0)
                            Spacer()
                            Text(s.1).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 40)
                    }
                }
            }
            Text("Welche Sportarten celado zeigt, wählst du in den Einstellungen unter „Deine Sportarten“.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var rehaCard: some View {
        GlowCard("Beschwerden & Reha", symbol: "cross.case.fill", color: .red) {
            Toggle(isOn: $reha) {
                Text("Reha-Übungen und Schmerzskala").font(.subheadline.weight(.semibold))
            }
            .tint(Glow.toggle)
            // „Schulter zwickt beim Drücken“: Bereich erkennen, Reha und schonendere Übungen vorschlagen
            Button { painOpen = true } label: {
                Label("In eigenen Worten beschreiben", systemImage: "text.bubble").font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Glow.ink)
            .sheet(isPresented: $painOpen) { PainSheet().environmentObject(engine) }
            if reha {
                // Gewählte Bereiche als Marken, alle Bereiche im Auswahl-Sheet
                let all = (opts["reha"] ?? []).map { ($0[0], $0.count > 1 ? $0[1] : $0[0]) }
                if !areas.isEmpty {
                    FlowChips(items: all.filter { areas.contains($0.0) }, selected: areas) { k in
                        areas.remove(k)
                        saveAreas()
                    }
                }
                Button { pickAreas = true } label: {
                    HStack {
                        Text(areas.isEmpty ? "Bereiche auswählen" : "Bereiche ändern").font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(all.count) Bereiche").font(.subheadline).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $pickAreas, onDismiss: saveAreas) {
                    RehaAreaPicker(items: opts["reha"] ?? [], selected: $areas)
                }
                Divider()
                picker("Wann spürst du es?", $lvl, "lvl")
            }
        }
    }

    private var dataCard: some View {
        GlowCard("Konto & Daten", symbol: "externaldrive.fill", color: .gray) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(count)").scaledFont(size: 30, weight: .bold, design: .rounded).monospacedDigit()
                Text(count == 1 ? "gespeichertes Training" : "gespeicherte Trainings").font(.subheadline).foregroundStyle(.secondary)
            }
            if let r = dataRow {
                Button {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { engine.tap(r.str("act")) }
                } label: {
                    Label("Backup, Abmelden & Zurücksetzen", systemImage: "arrow.up.doc").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.regular)
            }
        }
    }

    // Ganz unten: Datenschutz und Konto löschen (vorher in den Einstellungen)
    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                Link(destination: URL(string: "https://adomueller-debug.github.io/glowrep/datenschutz.html")!) {
                    HStack(spacing: 12) {
                        GlowIcon(symbol: "hand.raised.fill", color: .blue)
                        Text("Datenschutzerklärung").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right").symbolA11y("arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 40)
                Button { askDelete = true } label: {
                    HStack(spacing: 12) {
                        GlowIcon(symbol: "person.crop.circle.badge.xmark", color: .red)
                        Text("Konto löschen").foregroundStyle(.red)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .glowCardBackground()
            Text("„Konto löschen“ entfernt dein Konto und alle Trainings, Ziele und Gewichte endgültig vom Server. Was in Apple Health gespeichert ist, bleibt dort.")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        }
        .padding(.top, 6)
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
        engine.saveProfile("if(bwNow()!==\(n)){S.profile.bw=(S.profile.bw||[]).filter(function(x){return x.d!==today();}).concat([{d:today(),kg:\(n),t:Date.now()}]);if(S.profile.bwStart==null)S.profile.bwStart=\(n);}")
    }

    private func saveAreas() {
        let list = areas.sorted().map { jsString($0) }.joined(separator: ",")
        engine.js("(function(){try{setRehaAreas(function(){return [\(list)];});}catch(e){}})()")
    }

    private func load() async {
        let expr = """
        (function(){var P=S.profile.plan||{},q=function(k){var x=GA_Q.find(function(g){return g.k===k;});return x?x.o:[];};
          var acc=window.GB_ACCOUNT?((GB_ACCOUNT().match(/<b[^>]*>([^<]*)<\\/b>/)||[])[1]||''):'';
          return {bw:num(bwNow()),goalW:num(bwGoalVal()),goal:P.goal||'',span:P.span||'',rate:P.rate||'',exp:String(S.profile.exp||P.exp||''),
            focus:S.profile.focus||'',warm:S.profile.warm||'erg',mob:S.profile.mob!==false,reha:rehaOn(),areas:rehaAreas(),lvl:String(rehaLvl()),
            days:Object.keys(DAYS).filter(function(k){return DAYS[k].items&&DAYS[k].items.length;}).map(function(k){return [DAYS[k].wd,k,dayName(k)];}),
            sports:actList().map(function(a){return [actName(a),a.wd!=null?WD[a.wd]:a.d];}),
            email:acc,n:Object.keys(S.sessions).length,
            opts:{goal:q('goal'),span:q('span'),rate:q('rate'),exp:LVL.map(function(x){return [x[0],x[1]];}),focus:FOCUS.map(function(x){return [x[0],x[1]];}),
              warm:WARM_OPT.map(function(x){return [x[0],x[1]];}),reha:Object.keys(REHA).map(function(k){return [k,REHA[k].t,(typeof rehaGrpOf==='function'?rehaGrpOf(k):''),REHA[k].s||'',REHA[k].q||''];}),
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

// Marken nebeneinander, die in die nächste Zeile umbrechen (z. B. Reha-Bereiche)
// Alle Beschwerde-Bereiche, nach Körperregion gruppiert, mit Suche (Liste kommt aus REHA in app.js)
struct RehaAreaPicker: View {
    let items: [[String]]            // Schlüssel, Name, Gruppe, Beispiel, Suchwörter
    @Binding var selected: Set<String>
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var groups: [(String, [[String]])] {
        let q = query.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let hit: ([String]) -> Bool = { it in
            q.isEmpty || it.dropFirst().contains { $0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).contains(q) }
        }
        var out: [(String, [[String]])] = []
        for it in items where hit(it) {
            let g = it.count > 2 ? it[2] : ""
            if let i = out.firstIndex(where: { $0.0 == g }) { out[i].1.append(it) } else { out.append((g, [it])) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.0) { g in
                    Section(g.0) {
                        ForEach(g.1, id: \.self) { it in
                            let on = selected.contains(it[0])
                            Button {
                                if on { selected.remove(it[0]) } else { selected.insert(it[0]) }
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(it.count > 1 ? it[1] : it[0]).foregroundStyle(.primary)
                                        if it.count > 3, !it[3].isEmpty { Text(it[3]).font(.footnote).foregroundStyle(.secondary) }
                                    }
                                    Spacer()
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").symbolA11y(on ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(on ? Color.primary : Color.secondary.opacity(0.5))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if groups.isEmpty {
                    Text("Nichts gefunden. Wähle den Bereich, der am nächsten liegt.").foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Suchen, z. B. Finger, Ferse")
            .navigationTitle("Wo hast du Beschwerden?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() }.fontWeight(.semibold) }
            }
            .sensoryFeedback(.selection, trigger: selected)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct FlowChips: View {
    let items: [(String, String)]   // Schlüssel, Name
    let selected: Set<String>
    let tap: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.0) { it in
                let on = selected.contains(it.0)
                Button { tap(it.0) } label: {
                    HStack(spacing: 5) {
                        if on { Image(systemName: "checkmark").symbolA11y("checkmark").font(.caption.weight(.bold)) }
                        Text(it.1).font(.footnote.weight(.semibold))
                    }
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .foregroundStyle(on ? Color.red : Color.primary)
                    .background(on ? Color.red.opacity(0.12) : Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}

// MARK: - Apple Health: was celado liest, Freigaben anfragen und in Health ändern

struct HealthSetup: View {
    @ObservedObject private var coach = GlowrepCoach.shared
    @AppStorage(CoachFeel.askKey) private var feelAsk = "off"
    @State private var asking = false
    @State private var reloading = false
    @State private var note: String?     // Rückmeldung nach „Freigaben anfragen“ / „Daten neu laden“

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
                            Text("keine Daten").font(.footnote).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        }
                    }
                }
            } header: { Text("Was celado liest") } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    // Warum „keine Daten“? (Jonas 2026-12-15: Puls und Trainings fehlten)
                    if !coach.found.contains("hr") {
                        Text("Puls fehlt: Den schreibt die Apple Watch laufend. Fehlt er, ist in Health die Freigabe „Herzfrequenz“ für celado aus.")
                    }
                    if !coach.found.contains("workouts") {
                        Text("Trainings: celado zählt Trainings, die Uhr oder andere Apps in den letzten 30 Tagen in Health gespeichert haben. Training, das du nur in celado einträgst, steht dort nicht.")
                    }
                    Text("Dazu Gewicht, Größe und Geburtsdatum für dein Profil. In Health schreibt celado nur deine Trainings und dein Gewicht. Alles wird auf dem iPhone gerechnet.")
                }
            }
            Section {
                NavigationLink { ConnectAppsPage() } label: {
                    SettingLabel(title: "Deine Apps und Uhren", symbol: "link", color: .blue)
                }
            } footer: {
                Text("Touren, Puls und Schlaf aus anderen Apps und von anderen Uhren oder Bändern.")
            }
            Section {
                // Schalter in der Zeile, Häufigkeit nur wenn an (Jonas 2026-12-15: Auswahl untereinander sah unaufgeräumt aus)
                Toggle(isOn: Binding(get: { feelAsk != "never" }, set: { feelAsk = $0 ? "off" : "never" })) {
                    SettingLabel(title: "Befinden abfragen", symbol: "face.smiling", color: .teal)
                }
                .tint(Glow.toggle)
                if feelAsk != "never" {
                    Picker("Wann", selection: $feelAsk) {
                        Text("Wenn auffällig").tag("off")
                        Text("Jeden Tag").tag("always")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            } footer: {
                Text("Auf Home fragt celado mit einem Tipp, wie du dich fühlst. Dein Gefühl fließt in die Empfehlung und das Belastungsziel ein.")
            }
            Section {
                Button {
                    Task {
                        asking = true
                        if await coach.hasOpenRequests() {
                            await coach.askAgain()
                            note = "Fertig. \(coach.found.count) von \(kinds.count) Datenarten gefunden."
                        } else {
                            note = "Du hast alle Freigaben schon beantwortet, Apple zeigt das Fenster deshalb nicht noch einmal. Fehlende Datenarten schaltest du in der Health-App frei (Schritte unten)."
                        }
                        asking = false
                    }
                } label: {
                    actionRow("Freigaben anfragen", symbol: "checkmark.shield.fill", color: .blue, busy: asking)
                }
                .disabled(asking)
                Button {
                    Task {
                        reloading = true
                        await coach.load(force: true)
                        reloading = false
                        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"
                        note = "Neu geladen um \(f.string(from: Date())) Uhr. \(coach.found.count) von \(kinds.count) Datenarten gefunden."
                    }
                } label: {
                    actionRow("Daten neu laden", symbol: "arrow.clockwise", color: .green, busy: reloading)
                }
                .disabled(reloading)
                if let note {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            } footer: {
                Text("„Freigaben anfragen“ zeigt das Fenster von Apple, solange es noch Datenarten gibt, die du noch nicht beantwortet hast.")
            }
            .animation(.smooth, value: note)
            Section {
                Button {
                    if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) }
                } label: {
                    HStack {
                        SettingLabel(title: "Health-App öffnen", symbol: "heart.fill", color: .pink)
                        Spacer()
                        Image(systemName: "arrow.up.forward.app").symbolA11y("arrow.up.forward.app").foregroundStyle(.tertiary)
                    }
                }
                .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 8) {
                    step(1, "Oben rechts auf dein Profilbild tippen")
                    step(2, "„Apps“ unter Datenschutz wählen")
                    step(3, "„celado“ antippen")
                    step(4, "Datenarten ein- oder ausschalten")
                }
                .padding(.vertical, 4)
            } header: { Text("Freigaben ändern oder entfernen") } footer: {
                Text("Apple erlaubt Apps nicht, direkt zu dieser Seite zu springen. Danach hier „Daten neu laden“ tippen.")
            }
        }
        .listStyle(.insetGrouped)
        .readableWidth()
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
    }

    // Antippbar erkennbar: Titel in der Knopffarbe, rechts Pfeil oder Ladekreis
    private func actionRow(_ title: String, symbol: String, color: Color, busy: Bool) -> some View {
        HStack {
            SettingLabel(title: title, symbol: symbol, color: color)
            Spacer()
            if busy { ProgressView() } else {
                Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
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
    @ObservedObject private var calCheck = GlowrepCalendarCheck.shared
    private var checkOn: Bool { GlowrepCalendarCheck.shared.on }
    @State private var wk = Date()
    @State private var we = Date()
    @State private var events: [CalEvent] = []
    @State private var on = false
    @State private var ok = false
    @State private var loaded = false
    @State private var adding = false
    @State private var toDelete: CalEvent?

    static let days = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]

    /// Wochentag sicher (ein wd außerhalb 0…6 aus den Daten ließ die App abstürzen)

    static func dayName(_ wd: Int) -> String { days.indices.contains(wd) ? days[wd] : "" }
    static let order = [1, 2, 3, 4, 5, 6, 0]

    static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 16, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }
    static func hm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // Wochentage, an denen noch kein Trainingstag (Tag A …) liegt
    private var freeDays: [Int] {
        let used = Set(events.filter { $0.id.hasPrefix("k:") }.map(\.wd))
        return Self.order.filter { !used.contains($0) }
    }
    private var planDayCount: Int { events.filter { $0.id.hasPrefix("k:") }.count }

    var body: some View {
        Form {
            if !events.isEmpty || loaded {
                Section {
                    ForEach(events) { e in
                        NavigationLink { CalEventEditor(event: e) { changed in apply(old: e, new: changed) } } label: {
                            HStack(spacing: 12) {
                                Text(String(Self.dayName(e.wd).prefix(2)))
                                    .font(.footnote.weight(.bold))
                                    .frame(width: 34, height: 34)
                                    .background(Glow.ink.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .foregroundStyle(Glow.ink)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(e.title).font(.body.weight(.semibold))
                                    Text("\(Self.dayName(e.wd)) · ca. \(e.minutes) min").font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(e.time).font(.body.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        // Wischen zum Löschen wie in Apple-Listen; ein Trainingstag muss mindestens bleiben
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if !(e.id.hasPrefix("k:") && planDayCount <= 1) {
                                Button(role: .destructive) { toDelete = e } label: { Label("Löschen", systemImage: "trash") }
                            }
                        }
                    }
                    if !freeDays.isEmpty {
                        Button { adding = true } label: {
                            Label("Trainingstag hinzufügen", systemImage: "plus.circle.fill")
                                .symbolRenderingMode(.hierarchical)
                                .font(.body.weight(.semibold))
                        }
                    }
                } header: { Text("Deine Trainingstage") } footer: {
                    Text("Antippen, um Wochentag oder Uhrzeit zu ändern. Liegt auf dem neuen Tag schon ein Training, tauschen die beiden. Zum Löschen nach links wischen.")
                }
            }
            // „Kalender beachten“ zog von der alten Trainingsplan-Seite hierher (Jonas 2026-12-16)
            Section {
                Toggle("Termine prüfen", isOn: Binding(get: { checkOn && calCheck.allowed }, set: { v in
                    if v { Task { _ = await calCheck.enable() } } else { calCheck.on = false }
                }))
                .tint(Glow.toggle)
            } header: { Text("Überschneidungen") } footer: {
                Text("Kollidiert ein Training mit einem Termin, zeigt Home oben einen Hinweis mit freien Zeiten. Nichts verlässt dein iPhone.")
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
        .readableWidth()
        .navigationTitle("Kalender")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) {
            AddTrainingDay(free: freeDays) { wd, name in addDay(wd: wd, name: name) }
                .presentationDetents([.medium, .large])
        }
        .confirmationDialog(toDelete.map { "„\($0.title)“ löschen?" } ?? "",
                            isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if let e = toDelete { delete(e) }; toDelete = nil }
            Button("Abbrechen", role: .cancel) { toDelete = nil }
        } message: {
            Text(toDelete?.id.hasPrefix("k:") == true
                 ? "Der Tag und seine Übungen verschwinden aus dem Plan. Bisherige Trainings bleiben gespeichert."
                 : "Die Sportart wird ab heute nicht mehr wöchentlich eingeplant. Bisherige Einträge bleiben.")
        }
        .task { await load() }
        .onChange(of: wk) { _, v in if loaded { set("wk", v) } }
        .onChange(of: we) { _, v in if loaded { set("we", v) } }
    }

    private func set(_ key: String, _ d: Date) {
        engine.saveProfile("S.profile.cal=Object.assign({},S.profile.cal,{\(key):\(jsString(Self.hm(d)))})")
        reload()
    }

    private func reload() { Task { try? await Task.sleep(nanoseconds: 400_000_000); await load() } }

    // Neuer Trainingstag ohne Übungen; die Übungen kommen im Plan-Tab dazu
    private func addDay(wd: Int, name: String) {
        let t = jsString(name.trimmingCharacters(in: .whitespaces).isEmpty ? "Training" : name.trimmingCharacters(in: .whitespaces))
        engine.js("""
        (function(){try{peEdit(function(P){if(Object.keys(P.days).some(function(k){return P.days[k].wd===\(wd);}))return;
          P.days[newDayKey(P)]={wd:\(wd),title:\(t),items:[]};});toast('Trainingstag hinzugefügt');}catch(e){}})()
        """)
        reload()
    }

    // Trainingstag aus dem Plan nehmen bzw. wöchentliche Sportart austragen
    private func delete(_ e: CalEvent) {
        let id = jsString(String(e.id.dropFirst(2)))
        if e.id.hasPrefix("k:") {
            engine.js("""
            (function(){try{if(Object.keys(DAYS).length<=1){toast('Mindestens ein Trainingstag');return;}
              peEdit(function(P){delete P.days[\(id)];});toast('Tag entfernt');}catch(e){}})()
            """)
        } else {
            // Wöchentliche Sportart endet gestern: bisherige Einträge bleiben im Verlauf
            engine.saveProfile("(S.profile.acts||[]).forEach(function(a){if(String(a.id)===\(id)&&a.wd!=null)a.to=addDays(today(),-1);})")
        }
        withAnimation { events.removeAll { $0.id == e.id } }
        reload()
    }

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
          ev:calEvents().map(function(e){var id=e.act?'a:'+e.act:'k:'+e.k;return {id:id,wd:e.wd,title:e.act?e.lbl:dayName(e.k),mn:e.mn,own:!!calT(id),t:e.start.slice(9,11)+':'+e.start.slice(11,13)};})};})()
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
                    ForEach(CalendarSettings.order, id: \.self) { d in Text(CalendarSettings.dayName(d)).tag(d) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Toggle("Eigene Uhrzeit", isOn: $draft.own).tint(Glow.toggle)
                if draft.own {
                    DatePicker("Beginn", selection: $time, displayedComponents: .hourAndMinute)
                }
            } header: { Text("Uhrzeit") } footer: {
                Text(draft.own ? "Nur für diesen Termin." : "Es gilt die Standard-Uhrzeit (unter der Woche oder am Wochenende).")
            }
        }
        .readableWidth()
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
        guard let d = safeJSONData(arr), let j = String(data: d, encoding: .utf8) else { return }
        engine.saveProfile("S.profile.supps=\(j)")
    }

    func setNotify(_ on: Bool, _ engine: GlowrepEngine) {
        notify = on
        engine.saveProfile("try{localStorage.setItem('glowrep.suppNotify',\(on ? "'on'" : "'off'"));}catch(e){}")
    }

    /// Neuer Entwurf – kommt erst beim Speichern in die Liste (sonst blieb beim Wegwischen ein
    /// „Ohne Namen“-Eintrag mit 08:00-Erinnerung stehen).
    func add() -> SuppItem {
        SuppItem(id: "s" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36), name: "", dose: "", times: ["08:00"])
    }

    /// Übernimmt einen bearbeiteten oder neuen Eintrag. Ein neuer Eintrag ohne Namen wird verworfen.
    func upsert(_ updated: SuppItem) -> Bool {
        if let i = items.firstIndex(where: { $0.id == updated.id }) {
            guard items[i] != updated else { return false }
            items[i] = updated
            return true
        }
        guard !updated.name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        items.append(updated)
        return true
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
                            Image(systemName: "pills.fill").symbolA11y("pills.fill")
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
                            Image(systemName: "chevron.right").symbolA11y("chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
                .onDelete { idx in store.items.remove(atOffsets: idx); store.save(engine) }
                .onMove { from, to in store.items.move(fromOffsets: from, toOffset: to); store.save(engine) }
                Button {
                    editing = store.add()
                } label: {
                    Label("Supplement hinzufügen", systemImage: "plus.circle.fill")
                }
            } footer: {
                if !store.items.isEmpty { Text(store.items.count > 1 ? "Zum Löschen nach links wischen. Zum Sortieren gedrückt halten und ziehen." : "Zum Löschen nach links wischen.") }
            }
            Section {
                Toggle("Erinnerungen", isOn: Binding(get: { store.notify }, set: { store.setNotify($0, engine) })).tint(Glow.toggle)
            } footer: {
                Text("Dein iPhone erinnert dich zu jeder Uhrzeit, auch wenn celado geschlossen ist. In der Mitteilung tippst du direkt auf „Genommen“.")
            }
        }
        .navigationTitle("Supplements")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load(engine) }
        .sheet(item: $editing) { s in
            NavigationStack {
                SuppDetail(item: s) { updated in
                    if store.upsert(updated) { store.save(engine) }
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
    @State private var deleted = false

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
                Button("Supplement löschen", role: .destructive) { deleted = true; onDelete(); dismiss() }
            }
        }
        .readableWidth()
        .navigationTitle(item.name.isEmpty ? "Neues Supplement" : item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Fertig") { dismiss() }.fontWeight(.semibold)
            }
        }
        // Auch beim Wegwischen speichern (vorher gingen Änderungen dann verloren)
        .onDisappear { if !deleted { onSave(item) } }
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
                LineSymbol(name: "flame")
                Text("Aufwärmen").foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(node.str("value") ?? "").foregroundStyle(.secondary).multilineTextAlignment(.trailing)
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
                LineSymbol(name: "shuffle")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Abwechslung").foregroundStyle(.primary)
                    Text("Übungen wöchentlich variieren").font(.footnote).foregroundStyle(.secondary)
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
            .navigationBarTitleDisplayMode(.inline)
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
    var locked: Bool { past || logged || phase }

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
        .sheet(isPresented: $importing, onDismiss: { PlanImportTrigger.shared.done += 1 }) {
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
                .pickerStyle(.segmented)
            }
            VStack(spacing: 0) {
                ForEach(days) { day in
                    row(day)
                        .overlay(alignment: .top) { if day.id != days.first?.id { Divider() } }
                        .zIndex(dragID == day.id ? 1 : 0)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[day.id] = $0 }
                }
            }
            .padding(.horizontal, 16)
            .background(HomeTile.card, in: RoundedRectangle(cornerRadius: HomeTile.radius, style: .continuous))
            .animation(.snappy(duration: 0.28), value: days)
            if compact { SmallPrint("Halte ein Training gedrückt und zieh es auf einen anderen Tag.") } else { footer }
        }
        .task(id: "\(mode)|\(engine.app?.str("title") ?? "")|\(engine.dataRev)") { await load() }
        .confirmationDialog(askTitle, isPresented: $asking, titleVisibility: .visible) {
            if let a = ask {
                Button("Tauschen") { run(a.from, a.to, "swap") }
                if !base { Button("Ersetzen (\(label(a.to)) fällt aus)", role: .destructive) { run(a.from, a.to, "replace") } }
                Button("Abbrechen", role: .cancel) {}
            }
        } message: {
            if let a = ask { Text(base ? "\(label(a.from)) und \(label(a.to)) tauschen jede Woche die Tage." : "Tauschen: \(label(a.to)) rückt auf \(dayName(a.from)). Ersetzen: \(label(a.to)) fällt in dieser Woche aus.") }
        }
        .background { Color.clear.sheet(isPresented: $phaseOpen) { PhaseSheet { await load() }.environmentObject(engine) } }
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
            Text(range).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            Button { withAnimation(.snappy) { mode = mode == 0 ? 1 : 0 } } label: {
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
                Text(String(CalendarSettings.dayName(day.wd).prefix(2))).font(.footnote).foregroundStyle(.secondary)
                if let d = day.d {
                    Text("\(d)").font(.body.weight(day.today ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(day.today ? Color.primary : Color.secondary)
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
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Group {
            if let k = day.key {
                training(day, k)
                    .padding(.vertical, 10)
                    .background { if dragID == day.id { shape.fill(HomeTile.card).padding(.horizontal, -8) } }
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
                    Text(meta(day)).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                // große Schrift: Uhrzeit unter dem Namen statt daneben, damit der Name Platz hat
                if large { timeButton(day) }
            }
            Spacer(minLength: 4)
            if day.logged {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Glow.ink).accessibilityLabel("Erledigt")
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
                .foregroundStyle(hit ? Glow.ink : day.sport != nil ? Color.primary : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: dragID != nil ? 60 : 48)
        .animation(.snappy(duration: 0.2), value: dragID)
        .opacity(day.past ? 0.55 : 1)
    }

    // Halten, dann ziehen: nur dieses eine Training hebt sich ab und folgt dem Finger
    private func pickUp(_ day: PlanDay, _ p: CGPoint) {
        guard !day.locked, dragID == nil else { return }
        dragStart = p
        withAnimation(.snappy(duration: 0.2)) { dragID = day.id }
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
        let t = target
        withAnimation(.snappy) { dragID = nil; dragOff = .zero; target = nil }
        if ok, let t, let to = days.first(where: { $0.id == t }) { drop(day, on: to) }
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
        p.append(HomeDuration.short(d.min))
        if let m = d.moved { p.append("verschoben von \(m)") }
        return p.joined(separator: ", ")
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(base ? "Halte ein Training gedrückt und zieh es auf einen anderen Tag. Das gilt ab jetzt jede Woche."
                      : "Halte ein Training gedrückt und zieh es auf einen anderen Tag. Das gilt nur für diese Woche.")
                .font(.footnote).foregroundStyle(.secondary)
            if !base {
                Toggle(isOn: Binding(get: { cal.on && cal.allowed }, set: { v in
                    if v { Task { _ = await cal.enable(); await load() } } else { cal.on = false; Task { await load() } }
                })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Kalender beachten").font(.subheadline.weight(.semibold))
                        Text("Zeigt, wenn ein Termin mit einem Training kollidiert, und schlägt freie Zeiten vor. Nichts verlässt dein iPhone.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(Glow.toggle)
                .padding(.top, 4)
            }
        }
    }

    private func load() async {
        let expr = base ? "GW_PLAN.base()" : "GW_PLAN.week(\(mode))"
        guard let a = await engine.json(expr) as? [[String: Any]] else { return }
        let list = a.map { PlanDay($0, base: base) }
        await planFocus.load(engine)
        days = list
    }

    private func drop(_ from: PlanDay, on to: PlanDay) {
        target = nil
        guard from.key != nil, !from.locked else { return }
        if to.key != nil { ask = (from, to); asking = true } else { run(from, to, "swap") }
    }

    private func run(_ from: PlanDay, _ to: PlanDay, _ how: String) {
        let code = base ? "GW_PLAN.moveBase(\(from.wd),\(to.wd))" : "GW_PLAN.move(\(jsString(from.id)),\(jsString(to.id)),\(jsString(how)))"
        Task { _ = await engine.json(code); await load() }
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
    private static let rests = [30, 45, 60, 75, 90, 120, 150, 180, 240]

    init(item: TrainItem, save: @escaping (TrainItem) -> Void) {
        _it = State(initialValue: item); old = item; self.save = save
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: HomeTile.gap) {
                    PageSay(fact: "\(it.name).", meaning: meaning)
                    StepTile(value: "\(it.sets)", unit: it.sets == 1 ? "Satz" : "Sätze", step: { it.sets = min(10, max(1, it.sets + $0)) }, hint: "", edit: {})
                    StepTile(value: it.reps.replacingOccurrences(of: "–", with: " bis "), unit: it.unit == "s" ? "Sekunden" : "Wiederholungen",
                             step: { it.reps = Self.shift(it.reps, $0 * (it.unit == "s" ? 5 : 1)) }, hint: "Öffnet die Eingabe", edit: { text = it.reps; typing = true })
                    StepTile(value: Self.rest(it.rest), unit: "Pause danach", step: pause, hint: "", edit: {})
                    Button("Fertig") { dismiss() }.buttonStyle(NowPrimaryStyle()).padding(.top, 4)
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
                .readableWidth()
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetClose { dismiss() } }
        }
        .alert(it.unit == "s" ? "Sekunden" : "Wiederholungen", isPresented: $typing) {
            TextField("8–12", text: $text)
            Button("Abbrechen", role: .cancel) {}
            Button("Übernehmen") { let t: String = text.trimmingCharacters(in: .whitespaces); if !t.isEmpty { it.reps = String(t.prefix(12)) } }
        } message: { Text("Eine Zahl oder ein Bereich wie 8–12.") }
        .onDisappear { if it != old { save(it) } }
    }

    private var meaning: String {
        guard let s = it.start else { return "Das Gewicht stellst du beim Training ein." }
        return it.goal.map { "Du startest mit \(s), dein Ziel sind \($0)." } ?? "Du startest mit \(s)."
    }

    private func pause(_ n: Int) {
        let next: Int? = n > 0 ? Self.rests.first { $0 > it.rest } : Self.rests.last { $0 < it.rest }
        if let v = next { it.rest = v }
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
    private static let ease = Animation.smooth(duration: 0.3)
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
                            PageSay(fact: editing ? "\(c.title) bearbeiten." : "\(c.title) am \(CalendarSettings.dayName(c.wd)).", meaning: editing ? "Ziehen sortiert, Antippen ändert die Sätze." : about(c))
                            if !editing { when(c) }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    }
                    Section {
                        if items.isEmpty {
                            Text(editing ? "Noch keine Übungen." : "Noch keine Übungen. Tippe auf „Bearbeiten“, um welche hinzuzufügen.")
                                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(items) { it in
                            exRow(it)
                                .listRowBackground(HomeTile.card)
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
                                Label("Rechts stehen Start und Ziel", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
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
                    Text("Dieses Training gibt es nicht mehr.").foregroundStyle(.secondary)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Glow.bg.ignoresSafeArea())
            .environment(\.editMode, $mode)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editing {
                    ToolbarItem(placement: .confirmationAction) { Button("Fertig") { finishEdit() }.fontWeight(.semibold) }
                } else {
                    SheetClose { dismiss() }
                    if card != nil {
                        ToolbarItem(placement: .primaryAction) { Button("Bearbeiten") { withAnimation(Self.ease) { mode = .active } } }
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
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Das Training verschwindet aus dem Plan. Bisherige Trainings bleiben in Trends erhalten.")
            }
            .sheet(isPresented: $picking, onDismiss: { Task { await load() } }) {
                PlanExercisePickSheet(key: key, have: Set(items.map(\.ex)))
            }
            .sheet(item: $open) { it in
                SetsSheet(item: it) { new in change(new) }
            }
        }
        .task { await load() }
        .onChange(of: time) { _, t in
            guard loaded, let c = card else { return }
            let hm = CalendarSettings.hm(t)
            guard hm != c.time else { return }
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
                PictureTile(title: c.title, sub: "Jeden \(CalendarSettings.dayName(c.wd))") { Image(c.picture).resizable().scaledToFit().padding(12) }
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
                Text(v.plan).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if !editing, let st = v.start {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(st).font(.body)
                    if let g = v.goal { Text("Ziel \(g)").font(.footnote).foregroundStyle(.secondary) }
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
        withAnimation(Self.ease) { mode = .inactive }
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
                             start: it["start"] as? String, goal: it["goal"] as? String)
        }
        // nur ändern, was sich wirklich geändert hat: sonst baut die Liste nach „Fertig“ alles neu und springt
        if fresh != items {
            if items.isEmpty { items = fresh } else { withAnimation(Self.ease) { items = fresh } }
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
                    }
                }
                ForEach(groups) { g in
                    Section {
                        ForEach(g.rows) { h in row(h) }
                    } header: {
                        Text(g.id).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).textCase(nil)
                    }
                }
                if groups.isEmpty && !q.isEmpty {
                    Text("Keine Übung gefunden. Versuch es mit einem Muskel oder Gerät, z. B. „Rücken“ oder „Kabel“.")
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Glow.bg.ignoresSafeArea())
            .sheet(item: $photo.req) { r in PhotoExerciseSheet(req: r).environmentObject(engine) }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Suchen, z. B. Brust, Maschine, Curl")
            .navigationTitle("Übung hinzufügen").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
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
                chip("", "Alle")
                ForEach(Self.cats, id: \.self) { c in chip(c, c) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .contentMargins(.horizontal, 0, for: .scrollContent)   // nicht die Seitenränder für breite Bildschirme erben (iPhone Duo)
        .scrollClipDisabled()
    }

    private func chip(_ v: String, _ t: String) -> some View {
        let on = cat == v
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.snappy) { cat = v }
        } label: {
            Text(t).font(.subheadline.weight(.semibold)).fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .background(on ? AnyShapeStyle(Glow.ink) : AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func row(_ h: Hit) -> some View {
        let inside = have.contains(h.id)
        Button { add(h.id) } label: {
            HStack(spacing: 12) {
                ExerciseThumb(image: thumbs.img[h.id], size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.name).font(.body).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                    Text(inside ? "Schon im Training" : h.cap).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: inside ? "checkmark.circle.fill" : "plus.circle.fill")
                    .symbolA11y(inside ? "checkmark.circle.fill" : "plus.circle.fill")
                    .font(.title2).foregroundStyle(inside ? AnyShapeStyle(HierarchicalShapeStyle.tertiary) : AnyShapeStyle(Glow.ink))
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
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").symbolA11y("exclamationmark.triangle.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.orange)
                        .frame(width: 34, height: 34).background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Training und Termin überschneiden sich").font(.headline).fixedSize(horizontal: false, vertical: true)
                        Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { otherButton(d); okButton(d) }
                            VStack(alignment: .leading, spacing: 8) { otherButton(d); okButton(d) }
                        }
                        .padding(.top, 6)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .task(id: "\(engine.dataRev)|\(checkOn)|\(cal.allowed)|\(okKey)") { await load() }
        .sheet(item: $fix) { d in
            ClashSheet(day: d, week: week) { c in resolve(d, c) }
                .presentationDetents([.medium, .large])
        }
    }

    private func otherButton(_ d: PlanDay) -> some View {
        Button { fix = d } label: { Text("Andere Zeit").font(.subheadline.weight(.semibold)).fixedSize() }
            .glowStyle(prominent: true).buttonBorderShape(.capsule).controlSize(.small)
    }
    private func okButton(_ d: PlanDay) -> some View {
        Button { withAnimation(.snappy) { okKey = "\(d.id)|\(d.time ?? "")" } } label: { Text("Passt so").font(.subheadline.weight(.semibold)).fixedSize() }
            .tint(Glow.ink).glowStyle(prominent: false).buttonBorderShape(.capsule).controlSize(.small)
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
            withAnimation(.snappy) { hit = d }
            return
        }
        withAnimation(.snappy) { hit = nil }
    }

    private func resolve(_ d: PlanDay, _ c: ClashSheet.Choice) {
        Task {
            if c.date != d.id { _ = await engine.json("GW_PLAN.move(\(jsString(d.id)),\(jsString(c.date)),'swap')") }
            _ = await engine.json("GW_PLAN.time(\(jsString(c.date)),\(jsString(c.time)))")
            await load()
        }
    }
}

