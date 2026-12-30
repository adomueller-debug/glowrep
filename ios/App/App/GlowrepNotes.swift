import SwiftUI
import UserNotifications

// MARK: - Mitteilungen planen (Jonas 2026-12-30)
// Eine einzige Stelle plant alles: Supplemente, Training, Schlafenszeit, Wochenrückblick, Ende einer Ausnahme.
// Was wann zusammen kommt und wie es heißt, entscheidet NotePlan (GlowrepNotePlan.swift). Die Daten liefert GW_NOTES (index.html).
// Nur wenn Mitteilungen schon erlaubt sind (keine neue Abfrage).

@MainActor
enum NowNotes {
    nonisolated static let trainKey = "glowrep.note.train"
    nonisolated static let bedKey = "glowrep.note.bed"
    nonisolated static let weekKey = "glowrep.note.week"   // Wochenrückblick, erst nach Einschalten
    nonisolated static let backKey = "glowrep.note.back"   // „Es geht weiter“ nach einer Ausnahme
    private static let plannedKey = "glowrep.note.planned" // was wann angekündigt wird: [Kennung: Zeitpunkt], ohne Namen
    nonisolated static let prefix = "glowrep.note."
    private static let oldPrefix = "glowrep.supp."         // frühere eigene Planung der Supplemente
    private static var last = Date.distantPast
    private static var running: Task<Void, Never>?
    private static var turn = 0
    private static weak var engine: GlowrepEngine?

    static func on(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    static func schedule(_ engine: GlowrepEngine, force: Bool = false) async {
        self.engine = engine
        guard force || Date().timeIntervalSince(last) > 600 else { return }
        last = Date()
        // Nacheinander planen, sonst bleiben Mitteilungen eines älteren Laufs liegen. Wartet schon ein neuerer, reicht der.
        turn += 1
        let mine = turn, before = running
        let job = Task { @MainActor in
            await before?.value
            if mine == turn { await run(engine) }
        }
        running = job
        await job.value
    }

    // Die Web-App hat Supplemente geändert (GlowrepReminders.sync)
    static func reschedule() async {
        if let engine { await schedule(engine, force: true) }
    }

    private static func run(_ engine: GlowrepEngine) async {
        let center = UNUserNotificationCenter.current()
        let st = await center.notificationSettings().authorizationStatus
        guard st == .authorized || st == .provisional || st == .ephemeral else { return }
        // Ohne Antwort der Web-App bleibt stehen, was geplant ist
        guard let data = await engine.json("GW_NOTES.data()") as? [String: Any] else { return }
        var x = NoteInput()
        x.supps = supps(data)
        if on(trainKey) { x.trains = trains(data) }
        if on(bedKey) { x.beds = beds() }
        if on(backKey), let p = await PhaseState.load(engine), let end = GlowrepShared.date(p.to, time: "09:00") {
            x.back = Calendar.current.date(byAdding: .day, value: 1, to: end)
        }
        let now = Date()
        if UserDefaults.standard.bool(forKey: weekKey) {
            x.week = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 18, minute: 0, weekday: 1), matchingPolicy: .nextTime)
        }
        var planned: [String: Double] = told(now)
        // iOS erlaubt höchstens 64 geplante Mitteilungen, ein paar Plätze bleiben für „Später erinnern“
        let notes: [Note] = Array(NotePlan.build(x, now: now, told: Set(planned.keys)).prefix(56))

        let pending = await center.pendingNotificationRequests()
        let old: [String] = pending.map(\.identifier).filter { $0.hasPrefix(prefix) || $0.hasPrefix(oldPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: old + GlowrepReminders.doneSnoozes(pending, data))
        for n in notes {
            let c = content(n)
            QuietHours.soften(c, at: n.at)
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: n.at)
            let req = UNNotificationRequest(identifier: prefix + (n.told.first ?? n.target.rawValue), content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            guard (try? await center.add(req)) != nil else { continue }
            for k in n.told { planned[k] = n.at.timeIntervalSince1970 }
        }
        UserDefaults.standard.set(planned, forKey: plannedKey)
    }

    // Schon angekündigt: der geplante Zeitpunkt ist vorbei (zwei Tage merken genügt)
    private static func told(_ now: Date) -> [String: Double] {
        let all = UserDefaults.standard.dictionary(forKey: plannedKey) as? [String: Double] ?? [:]
        let t = now.timeIntervalSince1970
        return all.filter { $0.value <= t && $0.value > t - 2 * 86400 }
    }

    nonisolated static func content(_ n: Note) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = n.title
        c.body = n.body
        var info: [String: Any] = ["target": n.target.rawValue, "told": n.told]
        if let first = n.supps.first {
            c.categoryIdentifier = GlowrepReminders.category
            info["date"] = first.day
            info["time"] = first.time
            info["keys"] = n.supps.map(\.key)
        }
        c.userInfo = info
        return c
    }

    // Im Studio angekommen: die Erinnerung ans Training ist erledigt. Mit Supplementen zusammen bleibt sie.
    static func arrived() {
        Task {
            let center = UNUserNotificationCenter.current()
            let today = "train." + GlowrepShared.day(Date())
            let open: [UNNotificationRequest] = await center.pendingNotificationRequests().filter { isTrain($0, today) }
            var planned = UserDefaults.standard.dictionary(forKey: plannedKey) as? [String: Double] ?? [:]
            for r in open {
                for k in r.content.userInfo["told"] as? [String] ?? [] where k.hasPrefix(today) { planned[k] = Date().timeIntervalSince1970 }
            }
            UserDefaults.standard.set(planned, forKey: plannedKey)
            center.removePendingNotificationRequests(withIdentifiers: open.map(\.identifier))
            let shown: [UNNotificationRequest] = await center.deliveredNotifications().map(\.request).filter { isTrain($0, today) }
            center.removeDeliveredNotifications(withIdentifiers: shown.map(\.identifier))
        }
    }

    nonisolated private static func isTrain(_ r: UNNotificationRequest, _ today: String) -> Bool {
        let told = r.content.userInfo["told"] as? [String] ?? []
        return r.content.userInfo["target"] as? String == Note.Target.train.rawValue && told.contains { $0.hasPrefix(today) }
    }

    // MARK: Daten

    private static func supps(_ o: [String: Any]) -> [NoteSupp] {
        let taken = o["taken"] as? [String: [String: Any]] ?? [:]
        let cal = Calendar.current, start = cal.startOfDay(for: Date())
        var out: [NoteSupp] = []
        for i in 0..<14 {
            guard let d = cal.date(byAdding: .day, value: i, to: start) else { continue }
            let day = GlowrepShared.day(d)
            for s in o["supps"] as? [[String: Any]] ?? [] {
                guard let id = s["id"] as? String, let time = s["t"] as? String, let at = GlowrepShared.date(day, time: time) else { continue }
                let item = NoteSupp(id: id, name: s["n"] as? String ?? "", dose: s["dose"] as? String ?? "", day: day, time: time, at: at)
                if taken[day]?[item.key] == nil { out.append(item) }
            }
        }
        return out
    }

    private static func trains(_ o: [String: Any]) -> [NoteTrain] {
        (o["train"] as? [[String: Any]] ?? []).compactMap { t -> NoteTrain? in
            guard let day = t["d"] as? String, let time = t["time"] as? String, let at = GlowrepShared.date(day, time: time) else { return nil }
            return NoteTrain(day: day, title: t["title"] as? String ?? "Training", count: (t["n"] as? NSNumber)?.intValue ?? 0,
                             minutes: (t["min"] as? NSNumber)?.intValue ?? 0, at: at, own: t["own"] as? Bool ?? false)
        }
    }

    private static func beds() -> [NoteBed] {
        let d = UserDefaults.standard, cal = Calendar.current
        let wake = d.object(forKey: SleepPlan.wakeKey) as? Int ?? 420, wind = d.object(forKey: SleepPlan.windKey) as? Int ?? 30
        let need: Double = SleepPlan.tonight().total
        return (0..<3).compactMap { i -> NoteBed? in
            guard let day = cal.date(byAdding: .day, value: i + 1, to: cal.startOfDay(for: Date())),
                  let up = cal.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: day) else { return nil }
            let bed = up.addingTimeInterval(-need * 60)
            return NoteBed(day: GlowrepShared.day(up), remind: bed.addingTimeInterval(-Double(wind) * 60), bed: bed, minutes: need)
        }
    }
}

// MARK: - Tipp auf eine Mitteilung öffnet genau ihr Ziel (MainTabs hängt das an, ausgelöst über CeladoRoute)

struct NoteTargets: ViewModifier {
    @EnvironmentObject var engine: GlowrepEngine
    @Binding var open: Open?
    @StateObject private var supps = HomeSupps()
    @StateObject private var week = HomeWeek()

    enum Open: Identifiable, Equatable {
        case supps([String]), bed, week
        var id: String {
            switch self {
            case .supps(let t): return "supps" + t.joined()
            case .bed: return "bed"
            case .week: return "week"
            }
        }
    }

    func body(content: Content) -> some View {
        content.background {
            Color.clear.sheet(item: $open, onDismiss: { engine.dataRev += 1 }) { o in   // Home zeigt Abgehaktes sofort
                switch o {
                case .supps(let times):
                    NowSuppSheet(times: times, supps: supps).environmentObject(engine)
                        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
                        .task { await supps.load(engine) }
                case .bed:
                    SleepPlanSheet().environmentObject(engine)
                case .week:
                    WeekReviewSheet(week: week).environmentObject(engine)
                        .task { await week.load(engine) }
                }
            }
        }
    }
}
