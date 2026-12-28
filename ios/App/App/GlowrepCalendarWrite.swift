import EventKit
import SwiftUI
import UIKit

// Eigener Kalender „celado“ auf dem iPhone (Jonas 2026-12-25): geht ohne Konto und ohne Abo.
// Geschrieben werden echte Tage der nächsten acht Wochen aus GW_CAL.days (index.html), Reha und Krankheit nie.
// Eigene Termine erkennt celado an der Adresse „celado://plan“, alles andere im Kalender bleibt unangetastet.
@MainActor
final class CalendarWriter: ObservableObject {
    static let shared = CalendarWriter()

    struct Entry: Identifiable, Hashable {
        let id: String
        let day: String       // JJJJ-MM-TT
        let time: String?     // fehlt: ganztägig
        let minutes: Int
        let title: String
        let notes: String
    }

    @Published private(set) var on = UserDefaults.standard.bool(forKey: Key.on)
    @Published private(set) var next: [Entry] = []
    @Published var sport = UserDefaults.standard.bool(forKey: Key.sport) { didSet { UserDefaults.standard.set(sport, forKey: Key.sport); last = "" } }
    @Published var alarm = UserDefaults.standard.bool(forKey: Key.alarm) { didSet { UserDefaults.standard.set(alarm, forKey: Key.alarm); last = "" } }

    private enum Key {
        static let on = "glow.cal.write", sport = "glow.cal.sport", alarm = "glow.cal.alarm", id = "glow.cal.id"
    }
    private static let mark = "celado://plan"
    private static let span = 56
    private let store = EKEventStore()
    private var last = ""         // zuletzt geschriebener Stand, spart unnötige Abgleiche
    private var busy = false
    private var again = false

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    // MARK: An und aus

    /// Erlaubnis holen, Kalender anlegen, eintragen. false: iOS erlaubt es nicht.
    func turnOn(_ engine: GlowrepEngine) async -> Bool {
        let ok: Bool = (try? await store.requestFullAccessToEvents()) ?? false
        guard ok, calendar(create: true) != nil else { return false }
        GlowrepCalendarCheck.shared.allowed = true
        set(true)
        await sync(engine, force: true)
        return true
    }

    /// Kommende Einträge verschwinden, vergangene Trainings bleiben stehen. Ein leerer Kalender wird mit entfernt.
    func turnOff() {
        set(false)
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, let cal = calendar(create: false) else { return }
        for e in mine(in: cal, from: Calendar.current.startOfDay(for: Date()), days: 400) { try? store.remove(e, span: .thisEvent, commit: false) }
        try? store.commit()
        let from: Date = Calendar.current.date(byAdding: .year, value: -2, to: Date()) ?? Date()
        let to: Date = Calendar.current.date(byAdding: .year, value: 2, to: Date()) ?? Date()
        let rest = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: [cal]))
        if rest.isEmpty { try? store.removeCalendar(cal, commit: true) }
    }

    private func set(_ v: Bool) {
        on = v
        last = ""
        UserDefaults.standard.set(v, forKey: Key.on)
    }

    // MARK: Abgleich

    func sync(_ engine: GlowrepEngine, force: Bool = false) async {
        await load(engine)
        guard on, let list = loaded else { return }
        if busy { again = true; return }
        busy = true
        defer { busy = false }
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        // Den Kalender hat jemand gelöscht: das ist ein Nein, also nicht neu anlegen
        guard let cal = calendar(create: false) else { set(false); return }
        let state: String = "\(HealthDay.today)|\(sport)|\(alarm)|\(list.hashValue)"
        if !force, state == last { return }
        write(list, to: cal)
        last = state
        if again { again = false; Task { await self.sync(engine) } }
    }

    private var loaded: [Entry]?

    /// Nächste Tage für die Vorschau und den Abgleich
    func load(_ engine: GlowrepEngine) async {
        let expr = "(S.syncSettled&&window.GW_CAL&&!needsSetup())?GW_CAL.days(\(Self.span),\(sport)):null"
        guard let raw = await engine.json(expr) as? [[String: Any]] else { loaded = nil; return }
        let list: [Entry] = raw.map { o in
            Entry(id: o["id"] as? String ?? "", day: o["d"] as? String ?? "", time: o["hm"] as? String,
                  minutes: (o["min"] as? NSNumber)?.intValue ?? 60, title: o["title"] as? String ?? "Training", notes: o["notes"] as? String ?? "")
        }
        loaded = list
        let few: [Entry] = Array(list.prefix(4))
        if few != next { next = few }
    }

    private func write(_ list: [Entry], to cal: EKCalendar) {
        let today: Date = Calendar.current.startOfDay(for: Date())
        var old: [String: EKEvent] = [:]
        for e in mine(in: cal, from: today, days: Self.span + 30) {
            let k: String = signature(e)
            if old[k] == nil { old[k] = e } else { try? store.remove(e, span: .thisEvent, commit: false) }
        }
        for x in list {
            guard let e = event(x, cal) else { continue }
            if old.removeValue(forKey: signature(e)) == nil { try? store.save(e, span: .thisEvent, commit: false) }
        }
        for e in old.values { try? store.remove(e, span: .thisEvent, commit: false) }
        try? store.commit()
    }

    private func event(_ x: Entry, _ cal: EKCalendar) -> EKEvent? {
        guard let start = Self.stamp.date(from: "\(x.day) \(x.time ?? "00:00")") else { return nil }
        let e = EKEvent(eventStore: store)
        e.calendar = cal
        e.title = x.title
        e.startDate = start
        e.isAllDay = x.time == nil
        e.endDate = x.time == nil ? start : start.addingTimeInterval(Double(max(x.minutes, 5)) * 60)
        e.url = URL(string: Self.mark)
        if !x.notes.isEmpty { e.notes = x.notes }
        if x.time == nil { e.availability = .free }
        if alarm, x.time != nil { e.addAlarm(EKAlarm(relativeOffset: -1800)) }
        return e
    }

    private func signature(_ e: EKEvent) -> String {
        let start: String = Self.stamp.string(from: e.startDate)
        // Ganztägige Einträge gibt iOS mit 23:59 Uhr als Ende zurück: nur der Tag zählt
        let end: String = e.isAllDay ? "tag" : Self.stamp.string(from: e.endDate)
        let bell: String = (e.alarms ?? []).isEmpty ? "" : "30"
        return [start, end, e.title ?? "", e.notes ?? "", bell].joined(separator: "|")
    }

    private func mine(in cal: EKCalendar, from: Date, days: Int) -> [EKEvent] {
        let to: Date = Calendar.current.date(byAdding: .day, value: days, to: from) ?? from
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: [cal]))
            .filter { $0.url?.absoluteString == Self.mark }
    }

    // MARK: Kalender finden oder anlegen

    private func calendar(create: Bool) -> EKCalendar? {
        if let id = UserDefaults.standard.string(forKey: Key.id), let c = store.calendar(withIdentifier: id), c.allowsContentModifications { return c }
        // Kennungen wechseln, wenn iCloud den Kalender abgleicht oder ein neues iPhone eingerichtet ist
        if let c = store.calendars(for: .event).first(where: { $0.title == "celado" && $0.allowsContentModifications && $0.type != .subscription }) {
            UserDefaults.standard.set(c.calendarIdentifier, forKey: Key.id)
            return c
        }
        guard create else { return nil }
        let local: EKSource? = store.sources.first { $0.sourceType == .local }
        let cloud: EKSource? = store.sources.first { $0.sourceType == .calDAV && $0.title.lowercased().contains("icloud") }
        for source in [store.defaultCalendarForNewEvents?.source, cloud, local].compactMap({ $0 }) {
            let c = EKCalendar(for: .event, eventStore: store)
            c.title = "celado"
            c.source = source
            c.cgColor = UIColor(red: 0.290, green: 0.416, blue: 0.561, alpha: 1).cgColor   // Nebelblau #4A6A8F
            // Manche Konten erlauben keine neuen Kalender: dann die nächste Quelle
            if (try? store.saveCalendar(c, commit: true)) != nil {
                UserDefaults.standard.set(c.calendarIdentifier, forKey: Key.id)
                return c
            }
        }
        return nil
    }
}

// Abgleich nach jeder Änderung am Plan und beim Öffnen der App
struct CalendarSync: ViewModifier {
    @ObservedObject var engine: GlowrepEngine
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.task(id: "\(engine.ready)|\(engine.gated)|\(engine.dataRev)|\(phase == .active)") {
            guard engine.ready, !engine.gated, phase == .active, CalendarWriter.shared.on else { return }
            try? await Task.sleep(for: .seconds(2))   // mehrere Änderungen hintereinander in einem Rutsch
            guard !Task.isCancelled else { return }
            await CalendarWriter.shared.sync(engine)
        }
    }
}

// Oberer Teil der Seite „Kalender“ (A5)
struct CalendarWriteCard: View {
    let linked: Bool      // Link für andere: braucht ein Konto
    let subscribed: Bool
    let account: () -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var writer = CalendarWriter.shared
    @State private var denied = false
    @State private var shared = false      // es gibt einen Link
    @State private var askLink = false
    @State private var askRevoke = false
    @State private var busy = false

    private static let days: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "EEEE, d. MMMM"
        return f
    }()
    private static let iso: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private func day(_ e: CalendarWriter.Entry) -> String {
        guard let d = Self.iso.date(from: e.day) else { return e.day }
        if Calendar.current.isDateInToday(d) { return "Heute" }
        if Calendar.current.isDateInTomorrow(d) { return "Morgen" }
        return Self.days.string(from: d)
    }

    // Der Link gehört weitergegeben, nicht hier abonniert: hier steht schon der eigene Kalender
    private func shareLink() async {
        let made = await engine.call("(async()=>{if(!calEvents().length)return {};calToken();if(!(S.profile.cal||{}).on){S.profile.cal=Object.assign({},S.profile.cal,{on:1,link:1});persist('profile');}await syncCalDoc(true);return {url:calFeedURL().replace(/^webcal:/,'https:')};})()")
        guard let text = made?["url"] as? String, let url = URL(string: text) else {
            engine.receive(["type": "toast", "text": "Der Link ließ sich gerade nicht erstellen"])
            return
        }
        guard let top = GlowrepExtras.topController() else { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(vc, animated: true)
    }

    private func readShared() async {
        shared = await engine.json("!!((S.profile.cal||{}).token)") as? Bool ?? false
    }

    private func revoke() async {
        let done = await engine.call("(async()=>({ok:await calRevoke()}))()")
        let ok: Bool = done?["ok"] as? Bool ?? false
        engine.receive(["type": "toast", "text": ok ? "Link zurückgezogen" : "Das hat gerade nicht geklappt. Prüf deine Verbindung."])
        await readShared()
    }

    private var main: Binding<Bool> {
        Binding(get: { writer.on }, set: { v in
            denied = false
            if v {
                busy = true
                Task { denied = !(await writer.turnOn(engine)); busy = false }
            } else {
                writer.turnOff()
            }
        })
    }
    private func option(_ key: ReferenceWritableKeyPath<CalendarWriter, Bool>) -> Binding<Bool> {
        Binding(get: { writer[keyPath: key] }, set: { v in
            writer[keyPath: key] = v
            Task { await writer.sync(engine) }
        })
    }

    var body: some View {
        LineCard {
            SwitchRow(title: "Trainings eintragen", sub: "Übungen stehen in den Notizen", symbol: "calendar.badge.plus", on: main).disabled(busy)
            if writer.on {
                RowLine()
                SwitchRow(title: "Sport auch eintragen", sub: "Deine festen Sporttage", symbol: "figure.run", on: option(\.sport))
                RowLine()
                SwitchRow(title: "Erinnerung vorher", sub: "30\u{00A0}Minuten vor dem Training", symbol: "bell", on: option(\.alarm))
            }
        }
        if denied {
            NoteTile(title: "celado darf nicht in den Kalender", text: "Erlaube in den iPhone-Einstellungen den vollen Zugriff auf Kalender. celado fasst nur seinen eigenen Kalender an.")
            Button("iPhone-Einstellungen öffnen") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                .buttonStyle(SoftButtonStyle())
        }
        if writer.on, subscribed {
            NoteTile(title: "Steht alles doppelt da?", text: "Du hast celado früher als Kalender abonniert. Lösch das Abo in der Kalender-App, der neue Kalender ersetzt es.")
        }
        if writer.on, !writer.next.isEmpty {
            HomeSectionTitle(text: "Die nächsten Tage").padding(.top, 8)
            RowCard(writer.next) { e in
                HStack(spacing: 12) {
                    RowPicture(name: TrainingPicture.image(e.title), size: 48)
                    LineRow(title: e.title, sub: day(e)) {
                        Text(e.time ?? "Ganzer Tag").monospacedDigit().foregroundStyle(Glow.sub).fixedSize()
                    }
                }
            }
        }
        LineCard {
            OpenRow(title: "Link für andere", sub: linked ? "Zum Beispiel für die Familie" : "Braucht ein Konto", symbol: "link") {
                if !linked { account() } else if shared { Task { await shareLink() } } else { askLink = true }
            }
            if linked, shared {
                RowLine()
                OpenRow(title: "Link zurückziehen", sub: "Der alte Link zeigt dann nichts mehr", symbol: "xmark.circle") { askRevoke = true }
            }
        }
        .confirmationDialog("Link zu deinem Trainingskalender erstellen?", isPresented: $askLink, titleVisibility: .visible) {
            Button("Link erstellen") { Task { await shareLink(); await readShared() } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Deine Trainingstage und Übungen liegen dafür auf dem Server von celado. Wer den Link hat, kann sie sehen. Du kannst ihn jederzeit zurückziehen.")
        }
        .confirmationDialog("Link zurückziehen?", isPresented: $askRevoke, titleVisibility: .visible) {
            Button("Link zurückziehen", role: .destructive) { Task { await revoke() } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Alle, die den Kalender abonniert haben, sehen deine Trainings dann nicht mehr. Das gilt auch für dein eigenes Abo.")
        }
        .task(id: engine.dataRev) { await readShared() }
        SmallPrint("Änderungen am Plan erscheinen, sobald du celado öffnest. Reha und Krankheit stehen nie im Kalender.")
            .task(id: engine.dataRev) { await writer.load(engine) }
    }
}
