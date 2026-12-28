import Foundation
import HealthKit

// Apple Health: Workouts speichern, Gewicht speichern und lesen.
// Die Web-App fragt über den Kanal "glowrepAsk" an (siehe nativeTabs() in app.js).

final class GlowrepHealth {
    static let shared = GlowrepHealth()
    private let store = HKHealthStore()
    private let kg = HKUnit.gramUnit(with: .kilo)

    var available: Bool { HKHealthStore.isHealthDataAvailable() }
    private var bodyMass: HKQuantityType { HKQuantityType(.bodyMass) }

    func status() -> [String: Any] {
        guard available else { return ["available": false] }
        return [
            "available": true,
            "workouts": store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized,
            "weight": store.authorizationStatus(for: bodyMass) == .sharingAuthorized
        ]
    }

    // Zeigt Apples Health-Freigabe-Fenster (nur beim ersten Mal, danach in der Health-App änderbar)
    func requestAccess() async throws -> [String: Any] {
        guard available else { return status() }
        try await requestAll()
        return status()
    }

    // Eine Abfrage für alles. Vorher fragten Trainings, Puls und Tagesform getrennt, das Apple-Fenster kam dreimal (Nachttest 2026-12-26).
    // Jede Stelle, die Health braucht, ruft das hier auf; schon Beantwortetes zeigt iOS nicht noch einmal.
    func requestAll() async throws {
        guard available else { return }
        try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
    }

    // Gibt es noch etwas, das nicht beantwortet ist? Sonst zeigt Apple kein Fenster mehr.
    func hasOpenRequests() async -> Bool {
        guard available else { return false }
        return (try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)) == .shouldRequest
    }

    static let askedKey = "glowrep.coach.asked.v2"   // v2: Sauerstoffsättigung dazu, fragt einmal neu
    static var shareTypes: Set<HKSampleType> { [HKObjectType.workoutType(), HKQuantityType(.bodyMass)] }
    static var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis),
            HKQuantityType(.heartRateVariabilitySDNN),
            HKQuantityType(.restingHeartRate),
            HKQuantityType(.heartRate),
            HKQuantityType(.respiratoryRate),
            HKQuantityType(.oxygenSaturation),
            HKQuantityType(.stepCount),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.appleSleepingWristTemperature),
            HKQuantityType(.bodyMass),
            HKQuantityType(.height),
            HKQuantityType(.vo2Max),
            HKObjectType.workoutType()
        ]
        s.formUnion(SportStore.readTypes)
        if let dob = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) { s.insert(dob) }
        if let sex = HKObjectType.characteristicType(forIdentifier: .biologicalSex) { s.insert(sex) }
        return s
    }

    // Krafttraining als Workout speichern. id verhindert doppelte Einträge.
    func saveWorkout(id: String, start: Date, end: Date) async throws -> Bool {
        guard available, end > start else { return false }
        if try await samples(HKObjectType.workoutType(), externalID: id).isEmpty == false { return false }
        // Hat die Apple Watch (oder eine andere App) das Training schon aufgezeichnet, kein zweites Workout anlegen
        if await GlowrepHeart.shared.otherWorkout(from: start, to: end) { return false }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)
        try await builder.addMetadata([HKMetadataKeyExternalUUID: id, HKMetadataKeyIndoorWorkout: true])
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
        return true
    }

    // Gewicht eines Tages speichern (ersetzt einen älteren celado-Eintrag desselben Tages)
    func saveWeight(day: String, kilograms: Double) async throws -> Bool {
        guard available, kilograms > 0, let date = Self.noon(of: day) else { return false }
        let id = "glowrep-bw-\(day)"
        let old = try await samples(bodyMass, externalID: id)
        if let q = old.first as? HKQuantitySample, old.count == 1, abs(q.quantity.doubleValue(for: kg) - kilograms) < 0.01 { return false }
        let sample = HKQuantitySample(type: bodyMass, quantity: HKQuantity(unit: kg, doubleValue: kilograms),
                                      start: date, end: date, metadata: [HKMetadataKeyExternalUUID: id])
        // Erst den neuen Wert speichern, dann den alten löschen: schlägt das Speichern fehl, bleibt der alte erhalten
        try await store.save(sample)
        if !old.isEmpty { try? await store.delete(old) }
        return true
    }

    // Von celado eingetragenes Gewicht eines Tages auch in Health löschen. Werte einer Waage gehören anderen Apps und bleiben dort
    func deleteWeight(day: String) async {
        guard available, let old = try? await samples(bodyMass, externalID: "glowrep-bw-\(day)"), !old.isEmpty else { return }
        try? await store.delete(old)
    }

    // Gewichte der letzten Tage aus anderen Quellen (Waage, andere Apps), je Tag der letzte Wert
    func readWeights(days: Int) async throws -> [[String: Any]] {
        guard available else { return [] }
        let from = Calendar.current.date(byAdding: .day, value: -max(1, days), to: Date()) ?? Date()
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: from, end: Date()),
            NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default()))
        ])
        let found = try await query(bodyMass, predicate: predicate, limit: HKObjectQueryNoLimit)
        var perDay: [String: (Double, Date)] = [:]
        for case let s as HKQuantitySample in found.sorted(by: { $0.startDate < $1.startDate }) {
            perDay[Self.day(s.startDate)] = (s.quantity.doubleValue(for: kg), s.startDate)
        }
        // t = Zeitpunkt der Messung (ms), damit eine spätere Waagen-Messung einen früheren Eintrag desselben Tages ablöst
        return perDay.keys.sorted().map { ["d": $0, "kg": perDay[$0]!.0, "t": (perDay[$0]!.1.timeIntervalSince1970 * 1000).rounded()] }
    }

    // MARK: - Hilfen

    private func samples(_ type: HKSampleType, externalID: String) async throws -> [HKSample] {
        let byID = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID, allowedValues: [externalID])
        let mine = HKQuery.predicateForObjects(from: HKSource.default())
        return try await query(type, predicate: NSCompoundPredicate(andPredicateWithSubpredicates: [byID, mine]), limit: 10)
    }

    private func query(_ type: HKSampleType, predicate: NSPredicate, limit: Int) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { cont in
            let q = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: nil) { _, results, error in
                if let error = error { cont.resume(throwing: error) } else { cont.resume(returning: results ?? []) }
            }
            store.execute(q)
        }
    }

    private static func day(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private static func noon(of day: String) -> Date? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }
}

// MARK: - Körpergewicht zwischen Apple Health und celado abgleichen
// Health → celado: Messungen der Waage (oder anderer Apps) werden automatisch übernommen, die neueste ist das aktuelle Gewicht.
// celado → Health: selbst eingetragene Messungen (z. B. beim Arzt gewogen) werden in Health gespeichert.
extension GlowrepHealth {
    // Muss celado für das Gewicht noch um Freigabe bitten? (Lesen + Schreiben)
    func weightNeedsAccess() async -> Bool {
        guard available else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: [bodyMass], read: [bodyMass])
        return status == .shouldRequest
    }

    func requestWeightAccess() async {
        guard available else { return }
        try? await store.requestAuthorization(toShare: [bodyMass], read: [bodyMass])
    }

    // Holt die Messungen der letzten 120 Tage und trägt sie in die Gewichtsliste ein.
    // Regeln: Tag ohne Eintrag → Health-Wert. Eintrag stammt aus Health → aktualisieren.
    // Selbst eingetragen → bleibt, außer die Waage hat am selben Tag später gemessen.
    // Gibt die Zahl der geänderten Tage zurück.
    @MainActor @discardableResult
    func syncWeights(_ engine: GlowrepEngine) async -> Int {
        guard available, let got = try? await readWeights(days: 120), !got.isEmpty,
              let data = safeJSONData(got), let list = String(data: data, encoding: .utf8) else { return 0 }
        let js = """
        (function(){if(!S.syncSettled||!S.profile)return 0;var got=\(list),bw=(S.profile.bw||[]).slice(),ch=0,t=today();
          got.forEach(function(x){if(!x||!x.d||!(x.kg>0)||x.d>t||GW_BW.hidden(x))return;var kg=Math.round(x.kg*10)/10,i=-1;
            bw.forEach(function(e,j){if(e&&e.d===x.d)i=j;});
            if(i<0){bw.push({d:x.d,kg:kg,src:'health',t:x.t});ch++;return;}
            var e=bw[i];if(e.src==='health'){if(Math.abs(e.kg-kg)>=0.05||e.t!==x.t){bw[i]={d:x.d,kg:kg,src:'health',t:x.t};ch++;}return;}
            if(e.t&&x.t>e.t&&Math.abs(e.kg-kg)>=0.05){bw[i]={d:x.d,kg:kg,src:'health',t:x.t};ch++;}});
          if(!ch)return 0;S.profile.bw=bw;if(S.profile.bwStart==null)S.profile.bwStart=bwNow();
          persist('profile');try{rerender();}catch(e){}return ch;})()
        """
        return (await engine.json(js) as? NSNumber)?.intValue ?? 0
    }

    // Selbst gewogen: Messung für einen Tag eintragen (ersetzt den Eintrag dieses Tages) und in Health speichern
    @MainActor
    func addManualWeight(_ engine: GlowrepEngine, day: String, kilograms: Double) async {
        guard kilograms >= 30, kilograms <= 250, day.count == 10, day.allSatisfy({ $0.isNumber || $0 == "-" }) else { return }
        let kg = (kilograms * 10).rounded() / 10
        engine.saveProfile("var _t=Date.now();S.profile.bw=(S.profile.bw||[]).filter(function(x){return x&&x.d!=='\(day)';}).concat([{d:'\(day)',kg:\(kg),t:_t}]);if(S.profile.bwStart==null)S.profile.bwStart=bwNow()")
        engine.say("\(ProfileEditor.fmt(kg))\u{00A0}kg gespeichert")
        saveInHealth(day: day, kilograms: kg)
    }

    // Eine Messung ändern (auch auf einen anderen Tag) oder löschen
    @MainActor
    func changeWeight(_ engine: GlowrepEngine, old: String, day: String, kilograms: Double) async {
        let kg = (kilograms * 10).rounded() / 10
        guard await engine.json("GW_BW.set(\(jsString(old)),\(jsString(day)),\(kg))") as? Bool == true else { return }
        engine.dataRev += 1
        engine.say("\(ProfileEditor.fmt(kg))\u{00A0}kg gespeichert")
        if old != day { await deleteWeight(day: old) }
        saveInHealth(day: day, kilograms: kg)
    }

    @MainActor
    func removeWeight(_ engine: GlowrepEngine, day: String) async {
        guard await engine.json("GW_BW.del(\(jsString(day)))") as? Bool == true else { return }
        engine.dataRev += 1
        engine.say("Messung gelöscht")
        await deleteWeight(day: day)
    }

    @MainActor
    private func saveInHealth(day: String, kilograms kg: Double) {
        guard available else { return }
        // Nicht auf Health warten: Bleibt die Freigabe offen, hätte die Seite den neuen Wert erst nach einem Neustart gezeigt
        Task {
            // „Später“ bei Apple Health gilt auch hier: dann nur in celado speichern (KI-Tester 2026-12-28)
            if await weightNeedsAccess() {
                guard !UserDefaults.standard.bool(forKey: HealthPrimer.laterKey) else { return }
                await requestWeightAccess()
            }
            _ = try? await saveWeight(day: day, kilograms: kg)
        }
    }
}
