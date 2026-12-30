import Foundation
import HealthKit
import UIKit
import UserNotifications
import WidgetKit

// Supplemente in Mitteilungen abhaken, Puls aus Apple Health und Daten fürs Widget.
// Die Web-App fragt über "glowrepAsk" mit {type: "extra", action: ...} an (native-extras.js).

// Ruhezeit (Entwurf F14): Mitteilungen kommen an, aber ohne Ton und ohne den Bildschirm zu wecken
enum QuietHours {
    static let onKey = "glowrep.quiet", fromKey = "glowrep.quiet.from", toKey = "glowrep.quiet.to"
    static let standard = (from: 1350, to: 420)     // 22:30 bis 7:00, Minuten seit Mitternacht
    static var from: Int { UserDefaults.standard.object(forKey: fromKey) as? Int ?? standard.from }
    static var to: Int { UserDefaults.standard.object(forKey: toKey) as? Int ?? standard.to }
    static func contains(_ d: Date) -> Bool {
        guard UserDefaults.standard.bool(forKey: onKey), from != to else { return false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let m: Int = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return from < to ? m >= from && m < to : m >= from || m < to
    }
    static func soften(_ c: UNMutableNotificationContent, at: Date) {
        let quiet: Bool = contains(at)
        c.sound = quiet ? nil : .default
        c.interruptionLevel = quiet ? .passive : .active
    }
}

enum GlowrepExtras {
    @MainActor static func handle(_ body: [String: Any]) async throws -> Any {
        let num = { (k: String) in (body[k] as? NSNumber)?.doubleValue ?? 0 }
        let ms = { (k: String) in Date(timeIntervalSince1970: num(k) / 1000) }
        // Tage aus JS begrenzen: Int(riesige Zahl/NaN) würde abstürzen
        let days = { (v: Double) -> Int in v.isFinite ? Int(min(3650, max(0, v))) : 0 }
        switch body["action"] as? String ?? "" {
        // Feste Dateien (GlowrepStore.swift). Fehler gehen als abgelehnte Antwort an die Web-App, nie als „leer“
        case "storeLoad":
            let name: String = body["name"] as? String ?? ""
            let text: String = try await Task.detached { try GlowrepStore.load(name) }.value
            return ["ok": true, "text": text] as [String: Any]
        case "storeSave":
            let name: String = body["name"] as? String ?? ""
            let text: String = body["data"] as? String ?? ""
            let fresh: Bool = body["fresh"] as? Bool ?? false
            try await Task.detached { try GlowrepStore.save(name, text, fresh: fresh) }.value
            return ["ok": true] as [String: Any]
        // Mitteilungen
        case "notifyStatus": return await GlowrepReminders.shared.status()
        case "notifySync": return await GlowrepReminders.shared.sync(body)
        case "notifySettings":
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { _ = await UIApplication.shared.open(url) }
            return true
        case "pending": return GlowrepShared.takePending()
        // Widget
        case "widget":
            guard let json = body["snap"] as? String, let data = json.data(using: .utf8),
                  let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return false }
            GlowrepShared.saveSnapshot(snap)
            WidgetCenter.shared.reloadAllTimelines()
            return GlowrepShared.canShare
        // Apple Health: Puls & Co.
        case "hkRequest": return try await GlowrepHeart.shared.request()
        case "hr": return try await GlowrepHeart.shared.heartRate(from: ms("start"), to: ms("end"))
        case "kcal": return try await GlowrepHeart.shared.activeEnergy(from: ms("start"), to: ms("end"))
        case "resting": return try await GlowrepHeart.shared.restingHeartRate(days: days(num("days")))
        case "daily": return try await GlowrepHeart.shared.daily(days: days(num("days")))
        // Teilen-Bild nach dem Training (GlowrepShareCard.swift)
        case "shareTraining":
            guard let nat = body["nat"] as? [String: Any] else { return false }
            guard let image = ShareTraining.image(UINode(nat), pics: body["pics"] as? [String: String] ?? [:]) else { return false }
            return ShareShot.present(image, title: "Mein Training")
        // Backup als Datei teilen (Dateien, AirDrop, Mail). Der Download-Link der Web-App tat in der App nichts (KI-Tester 2026-12-24)
        case "shareFile":
            guard let name = body["name"] as? String, let text = body["data"] as? String, let top = topController() else { return false }
            let safe = name.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe.isEmpty ? "celado-backup.json" : safe)
            do { try Data(text.utf8).write(to: url, options: .atomic) } catch { return false }
            let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            vc.popoverPresentationController?.sourceView = top.view
            vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            top.present(vc, animated: true)
            return true
        // Apple Watch (GlowrepWatch.swift)
        case "watchCtx": return GlowrepWatchLink.shared.sendContext(body["ctx"] as? String ?? "")
        case "watchTake": return GlowrepWatchLink.shared.pending()
        case "watchDone": return GlowrepWatchLink.shared.remove(ids: body["ids"] as? [String] ?? [])
        case "watchLaunch": return await GlowrepWatchLink.shared.launchWatchWorkout()
        case "watchStatus": return GlowrepWatchLink.shared.status
        // Apples Modell auf dem Gerät (GlowrepAI.swift)
        case "aiOn": return CeladoAI.available
        case "aiPick": return await CeladoAI.pick(body)
        // Übung per Foto (GlowrepPhotoExercise.swift): wartet auf die bestätigte Übung, nil = abgebrochen
        case "photoEx":
            if let id = await PhotoExerciseFlow.shared.start(cats: body["cats"] as? [String] ?? [], eq: body["eq"] as? [String] ?? []) { return id }
            return false
        default: return false
        }
    }

    // Oberster sichtbarer Bildschirm (auch über einem offenen Sheet)
    @MainActor static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
        while let p = top?.presentedViewController, !p.isBeingDismissed { top = p }
        return top
    }
}

// MARK: - Supplement-Mitteilungen

final class GlowrepReminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = GlowrepReminders()
    private let center = UNUserNotificationCenter.current()
    static let category = "glowrep.supp"
    private static let snoozePrefix = "glowrep.snooze."

    // Früh beim App-Start (AppDelegate), damit Tipps auf "Genommen" auch bei geschlossener App ankommen
    func setup() {
        center.delegate = self
        let take = UNNotificationAction(identifier: "take", title: "Genommen", options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark.circle"))
        let later = UNNotificationAction(identifier: "later", title: "In 15 Minuten erinnern", options: [], icon: UNNotificationActionIcon(systemImageName: "clock"))
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.category, actions: [take, later], intentIdentifiers: [], options: [])])
    }

    func status() async -> String {
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "on"
        case .denied: return "denied"
        default: return "ask"
        }
    }

    // Die Web-App meldet geänderte Supplemente: { on, ask }. Geplant wird alles zusammen in NowNotes (GlowrepNotes.swift)
    func sync(_ body: [String: Any]) async -> String {
        if body["ask"] as? Bool == true, await status() == "ask" {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        await NowNotes.reschedule()
        return await status()
    }

    // Später-Erinnerungen, die niemand mehr braucht: inzwischen abgehakt oder Supplement-Erinnerungen aus
    static func doneSnoozes(_ pending: [UNNotificationRequest], _ data: [String: Any]) -> [String] {
        let taken = data["taken"] as? [String: [String: Any]] ?? [:]
        let on = data["suppOn"] as? Bool ?? true
        return pending.filter { r in
            guard r.identifier.hasPrefix(snoozePrefix), let d = r.content.userInfo["date"] as? String,
                  let keys = r.content.userInfo["keys"] as? [String] else { return false }
            return !on || keys.allSatisfy { taken[d]?[$0] != nil }
        }.map(\.identifier)
    }

    // „In 30 Minuten erinnern“ im Supplement-Blatt
    func remindLater(_ items: [HomeSupp], minutes: Int) async -> Bool {
        if await status() == "ask" { _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge]) }
        guard await status() == "on", !items.isEmpty else { return false }
        let at = Date().addingTimeInterval(Double(minutes) * 60), day = GlowrepShared.day(Date())
        let list: [NoteSupp] = items.map { NoteSupp(id: $0.id, name: $0.name, dose: $0.dose, day: day, time: $0.time, at: at) }
        let text = NotePlan.supps(list)
        let content = NowNotes.content(Note(at: at, title: text.0, body: text.1, target: .supp, told: [], supps: list))
        QuietHours.soften(content, at: at)
        let req = UNNotificationRequest(identifier: "\(Self.snoozePrefix)\(day).\(list[0].time)", content: content,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes) * 60, repeats: false))
        return (try? await center.add(req)) != nil
    }

    // Mitteilung auch zeigen, wenn celado gerade offen ist
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            let target = content.userInfo["target"] as? String ?? "", keys = content.userInfo["keys"] as? [String] ?? []
            Task { @MainActor in
                CeladoRoute.shared.open(note: target, keys: keys)
                completionHandler()
            }
            return
        }
        guard let day = content.userInfo["date"] as? String, let keys = content.userInfo["keys"] as? [String] else {
            completionHandler(); return
        }
        switch response.actionIdentifier {
        case "take":
            GlowrepShared.addPending(date: day, keys: keys, taken: true)
            WidgetCenter.shared.reloadAllTimelines()
            completionHandler()
        case "later":
            let again = (content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
            QuietHours.soften(again, at: Date().addingTimeInterval(15 * 60))
            let req = UNNotificationRequest(identifier: "\(Self.snoozePrefix)\(day).\(content.userInfo["time"] as? String ?? "")",
                                            content: again, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 15 * 60, repeats: false))
            center.add(req) { _ in completionHandler() }
        default:
            completionHandler()
        }
    }
}

// MARK: - Puls, Kalorien, Ruhepuls aus Apple Health

final class GlowrepHeart {
    static let shared = GlowrepHeart()
    private let store = HKHealthStore()
    private let bpm = HKUnit.count().unitDivided(by: .minute())
    private var heart: HKQuantityType { HKQuantityType(.heartRate) }
    private var energy: HKQuantityType { HKQuantityType(.activeEnergyBurned) }
    private var resting: HKQuantityType { HKQuantityType(.restingHeartRate) }
    private var hrv: HKQuantityType { HKQuantityType(.heartRateVariabilitySDNN) }
    private var steps: HKQuantityType { HKQuantityType(.stepCount) }
    private var sleep: HKCategoryType { HKCategoryType(.sleepAnalysis) }

    func request() async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        try await GlowrepHealth.shared.requestAll()
        return true
    }

    // Alle Pulswerte im Zeitraum: [[Zeit in ms, Schläge pro Minute]]
    func heartRate(from: Date, to: Date) async throws -> [[Double]] {
        guard HKHealthStore.isHealthDataAvailable(), to > from else { return [] }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: heart, predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 5000)
        return try await q.result(for: store).map { [($0.startDate.timeIntervalSince1970 * 1000).rounded(), $0.quantity.doubleValue(for: bpm).rounded()] }
    }

    // Aktive Kalorien im Zeitraum (kcal)
    func activeEnergy(from: Date, to: Date) async throws -> Double {
        guard HKHealthStore.isHealthDataAvailable(), to > from else { return 0 }
        let q = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: energy, predicate: HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)),
                                            options: .cumulativeSum)
        return (try await q.result(for: store)?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0).rounded()
    }

    // Ruhepuls je Tag: [{d, bpm}]
    func restingHeartRate(days: Int) async throws -> [[String: Any]] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let cal = Calendar.current, end = Date()
        let start = cal.date(byAdding: .day, value: -max(1, days), to: cal.startOfDay(for: end)) ?? end
        let q = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: resting, predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
                                                      options: .discreteAverage, anchorDate: cal.startOfDay(for: end), intervalComponents: DateComponents(day: 1))
        var out: [[String: Any]] = []
        try await q.result(for: store).enumerateStatistics(from: start, to: end) { s, _ in
            if let v = s.averageQuantity()?.doubleValue(for: self.bpm) { out.append(["d": GlowrepShared.day(s.startDate), "bpm": v.rounded()]) }
        }
        return out
    }

    // Tageswerte für den Erholungs-Hinweis: [{d, steps, hrv (ms), rhr, sleep (Minuten, Nacht vor diesem Morgen)}]
    func daily(days: Int) async throws -> [[String: Any]] {
        guard HKHealthStore.isHealthDataAvailable() else { return [] }
        let cal = Calendar.current, end = Date()
        let start = cal.date(byAdding: .day, value: -max(1, days), to: cal.startOfDay(for: end)) ?? end
        var out: [String: [String: Any]] = [:]
        for (key, values) in [("steps", try await perDay(steps, .cumulativeSum, .count(), from: start, to: end)),
                              ("hrv", try await perDay(hrv, .discreteAverage, .secondUnit(with: .milli), from: start, to: end)),
                              ("rhr", try await perDay(resting, .discreteAverage, bpm, from: start, to: end)),
                              ("sleep", try await sleepMinutes(from: start, to: end))] {
            for (d, v) in values { out[d, default: ["d": d]][key] = v }
        }
        return out.keys.sorted().compactMap { out[$0] }
    }

    private func perDay(_ type: HKQuantityType, _ options: HKStatisticsOptions, _ unit: HKUnit, from: Date, to: Date) async throws -> [String: Double] {
        let cal = Calendar.current
        let q = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to)),
                                                      options: options, anchorDate: cal.startOfDay(for: to), intervalComponents: DateComponents(day: 1))
        var result: [String: Double] = [:]
        try await q.result(for: store).enumerateStatistics(from: from, to: to) { s, _ in
            let qty = options.contains(.cumulativeSum) ? s.sumQuantity() : s.averageQuantity()
            if let v = qty?.doubleValue(for: unit) { result[GlowrepShared.day(s.startDate)] = v.rounded() }
        }
        return result
    }

    // Schlaf je Morgen (Tag des Aufwachens). Pro Quelle (Uhr, iPhone, App) summiert, die Quelle mit dem meisten Schlaf zählt.
    private func sleepMinutes(from: Date, to: Date) async throws -> [String: Double] {
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: sleep, predicate: HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-12 * 3600), end: to))],
                                        sortDescriptors: [], limit: 20000)
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue)
        var perSource: [String: [String: Double]] = [:]
        for s in try await q.result(for: store) where asleep.contains(s.value) {
            let day = GlowrepShared.day(s.endDate), src = s.sourceRevision.source.bundleIdentifier
            perSource[day, default: [:]][src, default: 0] += s.endDate.timeIntervalSince(s.startDate) / 60
        }
        return perSource.mapValues { ($0.values.max() ?? 0).rounded() }
    }

    // Hat schon eine andere App (z. B. die Apple Watch) ein Workout in diesem Zeitraum gespeichert?
    func otherWorkout(from: Date, to: Date) async -> Bool {
        let p = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-3600), end: to.addingTimeInterval(3600)),
            NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default()))
        ])
        let q = HKSampleQueryDescriptor(predicates: [.workout(p)], sortDescriptors: [], limit: 20)
        guard let found = try? await q.result(for: store) else { return false }
        let mine = to.timeIntervalSince(from)
        return found.contains { w in
            let overlap = min(w.endDate, to).timeIntervalSince(max(w.startDate, from))
            return mine > 0 && overlap / mine > 0.5
        }
    }
}
