import Foundation
import HealthKit
import SwiftUI

// Gesundheits-Coach für die Startseite „Home“: liest Apple-Health-Daten (vor allem von der Apple Watch)
// und berechnet daraus drei Werte von 0 bis 100: Schlaf, Erholung und Belastung.
// Alles wird auf dem iPhone gerechnet, keine Gesundheitsdaten verlassen das Gerät.
//
// Grundidee: Jeder Wert vergleicht dich mit dir selbst (deinem Normalbereich der letzten 30–60 Tage),
// nicht mit Durchschnittsmenschen. Gewichte und Schwellen stammen aus der Forschung, Quellen stehen
// bei den einzelnen Rechnungen (Abschnitte Belastung, Schlaf, Erholung).
//
// Erholung  = 35 % HRV der Nacht + 15 % HRV-Trend (7 Nächte) + 20 % Ruhepuls + 20 % Schlaf
//             + 10 % Belastung der Vortage (7 zu 28 Tage), Abzug bei Infekt-Zeichen. Normaler Tag ≈ 58.
// Schlaf    = 40 Dauer/Bedarf + 10 Schlafmangel + 15 Effizienz + 10 Wachphasen + 10 Phasen + 15 Regelmäßigkeit.
// Belastung = Trainingsimpuls (TRIMP nach Banister) aus dem Puls, Kraft-Ausgleich, Schritte;
//             100 · (1 − e^(−TRIMP / 120)). Ziel = typischer Trainingstag × Faktor nach Erholung.

// MARK: - Rohdaten einer Nacht

struct CoachNight {
    var day: String            // Tag des Aufwachens
    var asleep: Double = 0     // Minuten Schlaf
    var deep: Double = 0
    var rem: Double = 0
    var core: Double = 0
    var awake: Double = 0
    var bed: Date = .distantPast
    var wake: Date = .distantPast
    var wakeups = 0
    var manual = false         // von Hand geschätzt (Uhr nachts nicht getragen, GlowrepSleepManual.swift)
    var quality = 3            // nur geschätzt: 1 mies … 5 super
    var stages: [CoachStage] = []   // Verlauf der Phasen, für die Kurve der Nacht
    var wakeAnswer = 1         // nur geschätzt: 0 nie, 1 ein- bis zweimal, 2 öfter wach
    // Tagschlaf nach einer Nachtschicht: Einschlafen zwischen 5 und 15 Uhr, mindestens 2 h
    var byDay: Bool {
        guard bed > .distantPast, asleep >= 120 else { return false }
        return (5..<15).contains(Calendar.current.component(.hour, from: bed))
    }
    var hasStages: Bool { deep + rem + core > 0 }
    var span: Double { max(asleep, wake.timeIntervalSince(bed) / 60) }
    var efficiency: Double { span > 0 ? asleep / span : 0 }
}

// Ein Stück der Nacht in einer Phase
struct CoachStage: Identifiable {
    enum Kind: Int { case awake = 0, rem, core, deep }
    let from: Date
    let to: Date
    let kind: Kind
    var id: Date { from }
}

struct CoachRaw {
    var nights: [String: CoachNight] = [:]
    var hrv: [String: Double] = [:]          // ms, Schnitt der Nacht
    var rhr: [String: Double] = [:]          // Schläge/min
    var resp: [String: Double] = [:]         // Atemzüge/min im Schlaf
    var temp: [String: Double] = [:]         // °C Handgelenk im Schlaf
    var steps: [String: Double] = [:]
    var spo2: [String: Double] = [:]         // % Sauerstoffsättigung im Schlaf
    var energy: [String: Double] = [:]       // kcal aktive Energie je Tag
    var vo2: [String: Double] = [:]          // VO2max (ml/kg/min), Schätzung der Apple Watch beim Gehen/Laufen im Freien
    var hrMinutes: [String: [(Date, Double)]] = [:]  // Puls je Minute (letzte 31 Tage, für Belastung + Trends)
    var stepBins: [String: [(Date, Double)]] = [:]   // Schritte je 15 Minuten (letzte 31 Tage, Alltagsaktivität)
    var hrvAll: [(Date, Double)] = []                // alle HRV-Messungen, auch die von tagsüber
    var workouts: [CoachWorkout] = []                // Trainings aus Apple Health seit gestern
    var inBed: [String: (Date, Date)] = [:]          // „Im Bett“ der Schlafenszeit (auch ohne Uhr vom iPhone), Vorschlag fürs Schätzen
    var hrMax: Double = 190
    var female = false
    var age: Int?
    var loadedAt = Date()
}

// MARK: - Ergebnis für die Anzeige

struct CoachFactor: Identifiable {
    // Feste Identität aus dem Namen (UUID hieß: bei jeder Neuberechnung neue Zeilen)
    var id: String { name }
    let name: String
    let detail: String
    let effect: Int   // +1 hilft, 0 neutral, -1 drückt
    var push = 0.0    // wie stark, −1…1 (Balken nach rechts oder links), gleiche Richtung wie effect
}

struct CoachScore {
    var value: Int?
    var calibrating = false
    var provisional = false  // Erholung ohne HRV der Nacht: vorläufig, bis die Messung da ist
    var estimated = false    // aus deinen Antworten geschätzt, Uhr nachts nicht getragen (Anzeige mit ≈)
    var word = ""          // gut / mittel / niedrig
    var sub = ""           // kleine Zeile unter dem Ring
    var summary = ""
    var driver = ""        // Erholung: was den Wert heute am meisten bewegt
    var factors: [CoachFactor] = []
    var morning: Int?                // Erholung: Wert vom Morgen, wenn der Tag ihn schon verändert hat
    var history: [CoachPoint] = []   // letzte 7 Tage (Details)
    var long: [CoachPoint] = []      // letzte 30 Tage (Trends)
}

struct CoachPoint: Identifiable {
    let day: String
    let value: Int
    var id: String { day }
}

struct CoachVital: Identifiable {
    let key: String        // hrv, rhr, hr, resp, temp, steps
    let name: String
    let value: String
    let unit: String
    let range: String
    let pos: Double?       // 0…1 auf der Skala, Normalbereich liegt bei 0.3…0.7
    let ok: Bool
    var when = ""          // „um 14:20“, „heute Nacht“ …
    var high = false       // über dem Normalbereich (sonst darunter, wenn nicht ok)
    var normal = ""        // Normalbereich als Text für die Erklärung
    var history: [CoachValuePoint] = []    // letzte 14 Tage
    var curve: [CoachEnergyPoint] = []     // Verlauf heute (Puls)
    var id: String { key }
}

struct CoachValuePoint: Identifiable {
    let day: String
    let v: Double
    var id: String { day }
}

struct CoachWorkout: Identifiable {
    let start: Date
    let end: Date
    let name: String
    let symbol: String
    var strength = false   // Kraft, Core, HIIT: der Puls unterschätzt hier die Belastung
    var id: Date { start }
}

struct CoachTip: Identifiable {
    let id = UUID()
    let symbol: String
    let color: Color
    let title: String
    let text: String
}

struct CoachChip: Identifiable {
    let id = UUID()
    let text: String
    let tone: Int  // +1 grün, 0 grau, -1 orange
}

struct CoachEnergyPoint: Identifiable {
    let t: Date
    let v: Double
    var id: Date { t }
}

// Energie über den Tag: lädt im Schlaf auf, sinkt tagsüber (Grundverbrauch + Puls-Belastung)
struct CoachEnergy {
    var points: [CoachEnergyPoint] = []   // vom Einschlafen bis jetzt
    var bed: Date?
    var wake: Date?
    var start = 0.0       // beim Einschlafen
    var atWake = 0.0      // beim Aufwachen (= Tagesform)
    var now = 0.0
    var spent = 0.0       // durch Aktivität seit dem Aufwachen
    static let perHour = 1.5       // Grundverbrauch wach, % je Stunde (16 h wach ≈ 24 %)
    static let perTrimp = 0.2      // TRIMP 120 (hartes Training) ≈ 24 %
    // Tagesform 0…100 → Energie beim Aufwachen 40…100 (normaler Tag mit Form 60 ≈ 76 %)
    static func wakeLevel(_ form: Double) -> Double { 40 + 0.6 * form }
}

struct CoachToday {
    var sleep = CoachScore()
    var recovery = CoachScore()
    var strain = CoachScore()
    var strainTarget: ClosedRange<Int>?
    var targetNote = ""                   // warum das Ziel so liegt (Erholung, typischer Trainingstag, Lastverhältnis)
    var acwr: Double?                     // akute (7 Tage) zu chronischer (28 Tage) Belastung
    var zones: (easy: Int, mid: Int, hard: Int) = (0, 0, 0)
    var night: CoachNight?
    var sleepNeed: Double = 480
    var headline = ""
    var advice = ""
    var symbol = "sun.max.fill"
    var chips: [CoachChip] = []
    var vitals: [CoachVital] = []
    var tips: [CoachTip] = []
    var hasWatchData = false
    var energy: CoachEnergy?
    var workouts: [CoachWorkout] = []     // heute erledigte Trainings (Apple Health)
    var steps: Double?
    var updated = Date()
    var level: Int?        // Empfehlung: 2 steigern, 1 wie geplant, 0 leichter, -1 Pause
    var carryDay: String?  // Nachts bis zum Aufwachen: Ringe zeigen noch den Stand dieses Tages (gestern), siehe CoachMath.home
    var path: [CoachPathPoint] = []   // „Dein Rhythmus“: 7-Tage-Last im Korridor deiner 4-Wochen-Last, letzte 14 Tage
    var pathDays = 0                  // Tage mit Belastungsdaten (Korridor ab 14 Tagen)
    var feel: CoachFeel?              // Befinden heute (selbst eingetragen)
    var pause: CoachPause?            // laufende Pause (krank, verletzt, Auszeit)
    var askNight = false              // Home fragt nach der Nacht (Uhr nicht getragen), siehe CoachManual.shouldAsk
    var sick = false                  // Infekt-Zeichen in der Nacht
    var nightMissing = false          // Nacht fehlt noch und lässt sich nachtragen (bis Mitternacht), siehe CoachManual.missing
}

// Ein Tag im Rhythmus-Korridor (Werte als Belastung in %, wie die Kachel)
struct CoachPathPoint: Identifiable {
    let day: String
    let v: Double     // gleitende 7-Tage-Last
    let lo: Double    // Korridor unten: 0,8 × 4-Wochen-Last
    let hi: Double    // Korridor oben: 1,3 × 4-Wochen-Last (Gabbett 2016)
    var id: String { day }
    var state: Int { v > hi ? 1 : v < lo ? -1 : 0 }
}

// Befinden mit einem Tipp (Jonas 2026-12-09): das eigene Gefühl zählt neben den Messwerten
enum CoachFeel: Int, CaseIterable, Identifiable {
    case great = 1, good, okay, tired, sick
    var id: Int { rawValue }
    var title: String { ["Topfit", "Gut", "Geht so", "Schlapp", "Krank"][rawValue - 1] }
    static let key = "glowrep.feel"
    static let askKey = "glowrep.feel.ask"   // "off" (nur wenn Werte auffällig, Standard), "always", "never"
    static func get(_ day: String) -> CoachFeel? {
        ((UserDefaults.standard.dictionary(forKey: key) as? [String: Int])?[day]).flatMap(CoachFeel.init(rawValue:))
    }
    static func set(_ day: String, _ f: CoachFeel?) {
        var d = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        d[day] = f?.rawValue
        let keep = CoachMath.addDays(day, -60)
        UserDefaults.standard.set(d.filter { $0.key >= keep }, forKey: key)
    }
}

// Pause: Spiegel aus der Web-App (GW_PHASE.state().rest: krank, verletzt oder Auszeit ohne Training), hier für Ziel und Tageskarte
struct CoachPause {
    let from: String
    let why: String   // krank, verletzt, auszeit
    static let key = "glowrep.pause"
    static var current: CoachPause? {
        guard let d = UserDefaults.standard.dictionary(forKey: key), let f = d["from"] as? String else { return nil }
        return CoachPause(from: f, why: d["why"] as? String ?? "auszeit")
    }
    static func mirror(_ o: [String: Any]?) {
        if let o = o, o["from"] is String { UserDefaults.standard.set(o, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
    var title: String { why == "krank" ? "Krank" : why == "verletzt" ? "Verletzt" : "Auszeit" }
    var symbol: String { why == "krank" ? "cross.case.fill" : why == "verletzt" ? "bandage.fill" : "leaf.fill" }
}

// Anstrengung nach dem Training (0–10, Session-RPE nach Foster 2001), je Tag; korrigiert den Kraft-Ausgleich der Belastung
enum CoachRPE {
    static let key = "glowrep.rpe"
    static func get(_ day: String) -> Int? { (UserDefaults.standard.dictionary(forKey: key) as? [String: Int])?[day] }
    static func set(_ day: String, _ v: Int?) {
        var d = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        d[day] = v
        let keep = CoachMath.addDays(day, -90)
        UserDefaults.standard.set(d.filter { $0.key >= keep }, forKey: key)
    }
    static func word(_ v: Int) -> String {
        v <= 2 ? "sehr leicht" : v <= 4 ? "leicht" : v <= 6 ? "mittel" : v <= 8 ? "hart" : v == 9 ? "sehr hart" : "maximal"
    }
}

// MARK: - Coach

@MainActor
final class GlowrepCoach: ObservableObject {
    nonisolated static let shared = GlowrepCoach()
    nonisolated init() {}
    static let needKey = "glowrep.sleepNeed"   // Schlafbedarf in Minuten (Standard 8 h)
    static let askedKey = "glowrep.coach.asked.v2"   // v2: Sauerstoffsättigung dazu, fragt einmal neu

    @Published var today: CoachToday?
    @Published var loading = false
    @Published var available = HKHealthStore.isHealthDataAvailable()

    private let store = HKHealthStore()
    private(set) var base: CoachRaw?     // nur Apple Health
    private(set) var raw: CoachRaw?      // Apple Health + von Hand geschätzte Nächte (gemessene haben Vorrang)

    var sleepNeed: Double {
        get { let v = UserDefaults.standard.double(forKey: Self.needKey); return v >= 300 ? v : 480 }
        set { UserDefaults.standard.set(newValue, forKey: Self.needKey); recompute() }
    }

    private var readTypes: Set<HKObjectType> {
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

    // Fragt nur einmal nach (iOS zeigt nur Daten, die noch nicht beantwortet sind)
    func requestAccess() async {
        guard available else { return }
        try? await store.requestAuthorization(toShare: [], read: readTypes)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        await load(force: true)
    }

    func loadIfNeeded() async {
        // Erst erklären, dann fragen: Das Fenster von Apple kommt erst nach „Weiter“ auf der Erklärkarte in Home
        if !UserDefaults.standard.bool(forKey: Self.askedKey) { recompute(); return }
        startObserving()
        askSportOnce()
        if let r = raw, Date().timeIntervalSince(r.loadedAt) < 60 { recompute(); return }
        await load(force: false)
    }

    // Strecke und Route kamen später dazu: einmal nachfragen, Apple zeigt nur die neuen Zeilen
    private func askSportOnce() {
        let key = "celado.sport.asked"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        Task {
            guard await hasOpenRequests() else { return }
            await askAgain()
        }
    }

    private var dirty = false
    func load(force: Bool) async {
        guard available else { return }
        if loading { dirty = true; return }
        loading = true
        do {
            base = try await fetch()
            await SportStore.shared.load()   // vor recompute: Home lädt danach den Tour-Vorschlag
            recompute()
        } catch {
            print("celado Coach:", error)
        }
        loading = false
        if dirty { dirty = false; await load(force: true) }
    }

    // MARK: Live: neue Daten in Apple Health (Watch synchronisiert Puls, Schritte, Training …) lösen eine Neuberechnung aus
    private var observers: [HKObserverQuery] = []
    private var pending: Task<Void, Never>?

    func startObserving() {
        guard available, observers.isEmpty, UserDefaults.standard.bool(forKey: Self.askedKey) else { return }
        let types: [HKSampleType] = [
            HKQuantityType(.heartRate), HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.restingHeartRate), HKQuantityType(.respiratoryRate),
            HKCategoryType(.sleepAnalysis), HKObjectType.workoutType()
        ]
        for type in types {
            let q = Self.observer(type)
            store.execute(q)
            observers.append(q)
        }
    }

    // nonisolated: HealthKit ruft das im Hintergrund auf, der Sprung auf den Main-Thread passiert erst im Task
    nonisolated private static func observer(_ type: HKSampleType) -> HKObserverQuery {
        HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in
            done()
            Task { @MainActor in GlowrepCoach.shared.scheduleRefresh() }
        }
    }

    // Viele kleine Updates kurz hintereinander werden gesammelt: höchstens einmal pro Minute neu laden
    func scheduleRefresh() {
        guard pending == nil else { return }
        let since = raw.map { Date().timeIntervalSince($0.loadedAt) } ?? 999
        let wait = max(5, 60 - since)
        pending = Task {
            try? await Task.sleep(for: .seconds(wait))
            pending = nil
            await load(force: true)
        }
    }

    func recompute() {
        // Ohne Health-Freigabe zählen wenigstens die selbst eingetragenen Nächte (KI-Tester 2026-12-24)
        guard let fetched = self.base ?? (CoachManual.any ? CoachRaw() : nil) else { return }
        let raw = CoachManual.merge(fetched)
        self.raw = raw
        var t = CoachMath.home(raw: raw, need: sleepNeed)
        t.askNight = CoachManual.shouldAsk(base: fetched)
        t.nightMissing = CoachManual.missing(base: fetched, day: GlowrepShared.day(Date()))
        today = t
        // Für die Uhr: Pulsgrenze „sehr hoch“ (90 % Pulsreserve, an schwachen Tagen 85 %) und die Empfehlung von heute
        let day = GlowrepShared.day(Date())
        let rhrBase = CoachMath.baseline(raw.rhr, before: day)
        let rest = raw.rhr[day] ?? (rhrBase.isEmpty ? 60 : CoachMath.mean(rhrBase))
        let lvl = today?.level ?? 1
        let hrHi = rest + (lvl <= 0 ? 0.85 : 0.9) * max(40, raw.hrMax - rest)
        UserDefaults.standard.set(["hrHi": hrHi.rounded(), "lvl": lvl], forKey: GlowrepWatchLink.coachKey)
        var f = Set<String>()
        if !raw.nights.isEmpty { f.insert("sleep") }
        if !raw.hrvAll.isEmpty { f.insert("hrv") }
        if !raw.rhr.isEmpty { f.insert("rhr") }
        if !raw.hrMinutes.isEmpty { f.insert("hr") }
        if !raw.resp.isEmpty { f.insert("resp") }
        if !raw.temp.isEmpty { f.insert("temp") }
        if !raw.steps.isEmpty { f.insert("steps") }
        if !raw.workouts.isEmpty { f.insert("workouts") }
        found = f
    }

    @Published var found: Set<String> = []   // welche Datenarten celado in Apple Health gefunden hat

    // Neuestes Körpergewicht und Alter aus Apple Health (für das Profil)
    func bodyMass() async -> (Date, Double)? {
        guard available else { return nil }
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
                                        sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let s = try? await q.result(for: store).first else { return nil }
        return (s.endDate, s.quantity.doubleValue(for: .gramUnit(with: .kilo)))
    }

    // Apple Health zuerst, sonst selbst eingetragen (GlowrepBodyIntro.swift)
    func age() -> Int? { healthAge() ?? BodyFacts.age }

    func healthAge() -> Int? {
        guard let dob = try? store.dateOfBirthComponents(), let y = dob.year else { return nil }
        let now = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        var a = (now.year ?? y) - y
        if let m = dob.month, let d = dob.day, (now.month ?? 1, now.day ?? 1) < (m, d) { a -= 1 }
        return a
    }

    // Fragt neue Datenarten an (iOS zeigt das Fenster nur, wenn noch etwas unbeantwortet ist)
    // Gibt es noch Datenarten, die du nicht beantwortet hast? Sonst zeigt Apple kein Fenster mehr.
    func hasOpenRequests() async -> Bool {
        guard available else { return false }
        return (try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)) == .shouldRequest
    }

    func askAgain() async {
        guard available else { return }
        try? await store.requestAuthorization(toShare: [], read: readTypes)
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        startObserving()
        await load(force: true)
    }

    // MARK: Health-Abfragen

    private func fetch() async throws -> CoachRaw {
        var r = CoachRaw()
        let cal = Calendar.current, now = Date()
        // 100 Tage: 60 Tage Normalbereich für die HRV (Plews et al. 2012/2013 empfehlen lange Referenzzeiträume)
        // und gut drei Monate für den Monatskalender
        let start = cal.date(byAdding: .day, value: -100, to: cal.startOfDay(for: now)) ?? now
        let bpm = HKUnit.count().unitDivided(by: .minute())

        r.nights = try await nights(from: start, to: now)
        r.inBed = (try? await inBed(from: cal.date(byAdding: .day, value: -2, to: now) ?? now, to: now)) ?? [:]

        // HRV: Messungen in der Nacht (Schlaffenster), sonst zwischen 0 und 10 Uhr
        let hrvSamples = try await samples(HKQuantityType(.heartRateVariabilitySDNN), from: start, to: now)
        r.hrvAll = hrvSamples.map { ($0.startDate, $0.quantity.doubleValue(for: .secondUnit(with: .milli))) }.filter { $0.1 > 0 }
        r.hrv = Self.nightly(r.hrvAll, nights: r.nights, log: true)

        let respSamples = try await samples(HKQuantityType(.respiratoryRate), from: start, to: now)
        r.resp = Self.nightly(respSamples.map { ($0.startDate, $0.quantity.doubleValue(for: bpm)) }, nights: r.nights, log: false)

        let tempSamples = try await samples(HKQuantityType(.appleSleepingWristTemperature), from: start, to: now)
        for s in tempSamples { r.temp[CoachMath.nightKey(s.endDate)] = s.quantity.doubleValue(for: .degreeCelsius()) }

        // Sauerstoffsättigung im Schlaf (Apple Watch misst nachts), in Prozent
        if let o2 = try? await samples(HKQuantityType(.oxygenSaturation), from: start, to: now) {
            r.spo2 = Self.nightly(o2.map { ($0.startDate, $0.quantity.doubleValue(for: .percent()) * 100) }, nights: r.nights, log: false)
        }
        r.energy = (try? await perDay(HKQuantityType(.activeEnergyBurned), .cumulativeSum, .kilocalorie(), from: start, to: now)) ?? [:]

        r.rhr = try await perDay(HKQuantityType(.restingHeartRate), .discreteAverage, bpm, from: start, to: now)
        // Ausdauer (VO2max) fürs Fitnessalter: die Watch schätzt sie nur ab und zu, deshalb ein Jahr zurück
        let vStart = cal.date(byAdding: .day, value: -365, to: now) ?? start
        r.vo2 = (try? await perDay(HKQuantityType(.vo2Max), .discreteAverage, HKUnit(from: "ml/kg*min"), from: vStart, to: now)) ?? [:]
        r.steps = try await perDay(HKQuantityType(.stepCount), .cumulativeSum, .count(), from: start, to: now)

        // Puls je Minute der letzten 8 Tage (für die Belastung)
        let hrStart = cal.date(byAdding: .day, value: -30, to: cal.startOfDay(for: now)) ?? now
        let q = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: hrStart, end: now)),
            options: [.discreteAverage, .discreteMax], anchorDate: cal.startOfDay(for: now), intervalComponents: DateComponents(minute: 1))
        var minutes: [String: [(Date, Double)]] = [:]
        var seenMax = 0.0
        try await q.result(for: store).enumerateStatistics(from: hrStart, to: now) { s, _ in
            if let v = s.averageQuantity()?.doubleValue(for: bpm) {
                minutes[GlowrepShared.day(s.startDate), default: []].append((s.startDate, v))
            }
            if let m = s.maximumQuantity()?.doubleValue(for: bpm) { seenMax = max(seenMax, m) }
        }
        r.hrMinutes = minutes

        // Schritte je 15 Minuten: Alltagsaktivität (Gehen, Treppen …) zählt zur Belastung, auch ohne hohen Puls
        let sq = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: HKQuery.predicateForSamples(withStart: hrStart, end: now)),
            options: .cumulativeSum, anchorDate: cal.startOfDay(for: now), intervalComponents: DateComponents(minute: 15))
        var bins: [String: [(Date, Double)]] = [:]
        try await sq.result(for: store).enumerateStatistics(from: hrStart, to: now) { s, _ in
            if let v = s.sumQuantity()?.doubleValue(for: .count()), v > 0 {
                bins[GlowrepShared.day(s.startDate), default: []].append((s.startDate, v))
            }
        }
        r.stepBins = bins

        // Trainings der letzten 30 Tage (Energiekurve, Krafttraining in der Belastung)
        let wq = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: hrStart, end: now))],
                                         sortDescriptors: [SortDescriptor(\.startDate)], limit: 300)
        r.workouts = try await wq.result(for: store).map {
            let n = Self.workoutName($0.workoutActivityType)
            let strength: Set<HKWorkoutActivityType> = [.traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining, .highIntensityIntervalTraining, .crossTraining]
            return CoachWorkout(start: $0.startDate, end: $0.endDate, name: n.0, symbol: n.1, strength: strength.contains($0.workoutActivityType))
        }

        // Maximalpuls: Formel nach Tanaka (208 − 0,7 × Alter) oder der höchste gemessene Wert, je nachdem was höher ist
        var age: Int?
        if let dob = try? store.dateOfBirthComponents(), let y = dob.year {
            age = cal.component(.year, from: now) - y
        } else { age = BodyFacts.age }
        let formula = age.map { 208 - 0.7 * Double($0) } ?? 190
        r.hrMax = max(formula, min(seenMax, 220))
        r.age = age
        r.female = (try? store.biologicalSex().biologicalSex) == .female
        r.loadedAt = now
        return r
    }

    nonisolated static func workoutName(_ t: HKWorkoutActivityType) -> (String, String) {
        switch t {
        case .traditionalStrengthTraining, .functionalStrengthTraining: return ("Kraft", "dumbbell.fill")
        case .running: return ("Laufen", "figure.run")
        case .walking: return ("Gehen", "figure.walk")
        case .hiking: return ("Wandern", "figure.hiking")
        case .cycling: return ("Rad", "figure.outdoor.cycle")
        case .swimming: return ("Schwimmen", "figure.pool.swim")
        case .yoga: return ("Yoga", "figure.yoga")
        case .tennis: return ("Tennis", "tennis.racket")
        case .soccer: return ("Fußball", "figure.soccer")
        case .basketball: return ("Basketball", "figure.basketball")
        case .highIntensityIntervalTraining: return ("HIIT", "figure.highintensity.intervaltraining")
        case .pickleball, .racquetball, .squash, .badminton, .paddleSports: return ("Schläger", "figure.racquetball")
        case .coreTraining: return ("Core", "figure.core.training")
        case .downhillSkiing: return ("Ski", "figure.skiing.downhill")
        case .snowboarding: return ("Snowboard", "figure.snowboarding")
        case .crossCountrySkiing: return ("Langlauf", "figure.skiing.crosscountry")
        case .rowing: return ("Rudern", "figure.rower")
        case .climbing: return ("Klettern", "figure.climbing")
        case .socialDance, .cardioDance: return ("Tanzen", "figure.dance")
        case .martialArts, .kickboxing, .boxing: return ("Kampfsport", "figure.kickboxing")
        case .flexibility, .cooldown: return ("Dehnen", "figure.flexibility")
        default: return ("Training", "figure.mixed.cardio")
        }
    }

    private func samples(_ type: HKQuantityType, from: Date, to: Date) async throws -> [HKQuantitySample] {
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 20000)
        // Neueste zuerst holen, damit bei vielen Messungen (z. B. mehrere Apps schreiben HRV/Atmung) nie die letzte Nacht abgeschnitten wird
        return try await Array(q.result(for: store).reversed())
    }

    private func perDay(_ type: HKQuantityType, _ options: HKStatisticsOptions, _ unit: HKUnit, from: Date, to: Date) async throws -> [String: Double] {
        let cal = Calendar.current
        let q = HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: from, end: to)),
                                                      options: options, anchorDate: cal.startOfDay(for: to), intervalComponents: DateComponents(day: 1))
        var result: [String: Double] = [:]
        try await q.result(for: store).enumerateStatistics(from: from, to: to) { s, _ in
            let qty = options.contains(.cumulativeSum) ? s.sumQuantity() : s.averageQuantity()
            if let v = qty?.doubleValue(for: unit) { result[GlowrepShared.day(s.startDate)] = v }
        }
        return result
    }

    // Schlaf je Nacht mit Phasen. Pro Quelle getrennt, die Quelle mit dem meisten Schlaf zählt (meist die Apple Watch).
    private func nights(from: Date, to: Date) async throws -> [String: CoachNight] {
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                                                     predicate: HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-12 * 3600), end: to))],
                                        sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 30000)
        var groups: [String: [String: [HKCategorySample]]] = [:]
        let cal = Calendar.current
        for s in try await q.result(for: store).reversed() {
            let h = cal.component(.hour, from: s.endDate)
            if h >= 14 && h < 19 { continue } // Mittagsschlaf zählt nicht zur Nacht
            groups[CoachMath.nightKey(s.endDate), default: [:]][s.sourceRevision.source.bundleIdentifier, default: []].append(s)
        }
        var out: [String: CoachNight] = [:]
        for (day, bySource) in groups {
            var best: CoachNight?
            for (_, list) in bySource {
                let n = Self.night(day: day, list)
                if n.asleep > (best?.asleep ?? 0) { best = n }
            }
            if let b = best, b.asleep >= 60 { out[day] = b }
        }
        return out
    }

    // „Im Bett“ je Nacht (Schlafenszeit des iPhones schreibt das auch ohne Uhr): frühester Beginn, spätestes Ende
    private func inBed(from: Date, to: Date) async throws -> [String: (Date, Date)] {
        let q = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                                                     predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
                                        sortDescriptors: [SortDescriptor(\.startDate)], limit: 2000)
        var out: [String: (Date, Date)] = [:]
        for s in try await q.result(for: store) where s.value == HKCategoryValueSleepAnalysis.inBed.rawValue {
            let h = Calendar.current.component(.hour, from: s.endDate)
            if h >= 14 && h < 19 { continue }
            let k = CoachMath.nightKey(s.endDate)
            if let o = out[k] { out[k] = (min(o.0, s.startDate), max(o.1, s.endDate)) } else { out[k] = (s.startDate, s.endDate) }
        }
        return out
    }

    private static func night(day: String, _ list: [HKCategorySample]) -> CoachNight {
        var n = CoachNight(day: day)
        let asleepValues: Set<Int> = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let sleeps = list.filter { asleepValues.contains($0.value) }.sorted { $0.startDate < $1.startDate }
        guard let first = sleeps.first else { return n }
        n.bed = first.startDate
        var end = first.startDate
        for s in sleeps {
            let m = s.endDate.timeIntervalSince(s.startDate) / 60
            n.asleep += m
            switch HKCategoryValueSleepAnalysis(rawValue: s.value) ?? .asleepUnspecified {
            case .asleepDeep: n.deep += m; n.stages.append(CoachStage(from: s.startDate, to: s.endDate, kind: .deep))
            case .asleepREM: n.rem += m; n.stages.append(CoachStage(from: s.startDate, to: s.endDate, kind: .rem))
            case .asleepCore: n.core += m; n.stages.append(CoachStage(from: s.startDate, to: s.endDate, kind: .core))
            default: break
            }
            if s.startDate.timeIntervalSince(end) >= 5 * 60 { n.wakeups += 1 } // Lücke ab 5 min = aufgewacht
            end = max(end, s.endDate)
        }
        n.wake = end
        let up = list.filter { $0.value == HKCategoryValueSleepAnalysis.awake.rawValue && $0.startDate >= n.bed && $0.endDate <= n.wake }
        n.awake = up.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) / 60 }
        n.stages += up.map { CoachStage(from: $0.startDate, to: $0.endDate, kind: .awake) }
        n.stages.sort { $0.from < $1.from }
        return n
    }

    // Wert je Nacht: Messungen im Schlaffenster (±30 min), sonst 0–10 Uhr am Morgen
    private static func nightly(_ values: [(Date, Double)], nights: [String: CoachNight], log: Bool) -> [String: Double] {
        var inWindow: [String: [Double]] = [:], near: [String: [Double]] = [:], morning: [String: [Double]] = [:]
        let cal = Calendar.current
        for (t, v) in values where v > 0 {
            let key = CoachMath.nightKey(t)
            if let n = nights[key], t >= n.bed.addingTimeInterval(-1800), t <= n.wake.addingTimeInterval(1800) {
                inWindow[key, default: []].append(log ? Foundation.log(v) : v)
            } else if let n = nights[key], t >= n.bed.addingTimeInterval(-7200), t <= n.wake.addingTimeInterval(7200) {
                near[key, default: []].append(log ? Foundation.log(v) : v)   // knapp vor dem Einschlafen / nach dem Aufwachen (Ruhe)
            } else if cal.component(.hour, from: t) < 10 {
                morning[GlowrepShared.day(t), default: []].append(log ? Foundation.log(v) : v)
            }
        }
        var out: [String: Double] = [:]
        for (k, list) in morning { out[k] = CoachMath.mean(list) }
        for (k, list) in near { out[k] = CoachMath.mean(list) }
        for (k, list) in inWindow { out[k] = CoachMath.mean(list) }
        if log { for (k, v) in out { out[k] = exp(v) } }
        return out
    }
}

// MARK: - Rechnen (ohne HealthKit, reine Mathematik)

enum CoachMath {
    // Nacht-Zuordnung: was bis 14 Uhr endet, gehört zum selben Tag, was am Abend endet, zum nächsten Morgen
    static func nightKey(_ end: Date) -> String { GlowrepShared.day(end.addingTimeInterval(10 * 3600)) }

    static func mean(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
    static func sd(_ a: [Double]) -> Double {
        guard a.count > 1 else { return 0 }
        let m = mean(a)
        return sqrt(a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(a.count - 1))
    }
    static func phi(_ x: Double) -> Double { 0.5 * (1 + erf(x / 2.0.squareRoot())) }
    static func clamp(_ x: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, x)) }
    // 1 innerhalb [a, b], linear auf 0 bis lo bzw. hi
    static func band(_ x: Double, lo: Double, a: Double, b: Double, hi: Double) -> Double {
        if x < a { return clamp((x - lo) / (a - lo)) }
        if x > b { return clamp((hi - x) / (hi - b)) }
        return 1
    }

    static func addDays(_ day: String, _ n: Int) -> String {
        guard let d = GlowrepShared.date(day, time: "12:00"), let x = Calendar.current.date(byAdding: .day, value: n, to: d) else { return day }
        return GlowrepShared.day(x)
    }

    static func hm(_ min: Double) -> String {
        let m = Int(min.rounded())
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
    static func clock(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func word(_ v: Int, inverted: Bool = false) -> String {
        if inverted { return v >= 67 ? "hoch" : v >= 34 ? "mittel" : "niedrig" }
        return v >= 67 ? "gut" : v >= 34 ? "mittel" : "niedrig"
    }
    static func pct(_ x: Double) -> String { "\(x >= 0 ? "+" : "−")\(Int(abs(x * 100).rounded())) %" }
    static func thousands(_ x: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: x.rounded())) ?? "\(Int(x.rounded()))"
    }

    // Werte der 30 Tage vor `day` (ohne den Tag selbst)
    static func baseline(_ dict: [String: Double], before day: String, days: Int = 30) -> [Double] {
        let from = addDays(day, -days)
        return dict.filter { $0.key < day && $0.key >= from }.map(\.value)
    }

    // MARK: Belastung
    //
    // Grundlage: Trainingsimpuls (TRIMP) nach Banister (1991): Minuten × Pulsreserve-Anteil × a·e^(b·Anteil),
    // a/b getrennt für Männer (0,64/1,92) und Frauen (0,86/1,67). Die Gewichtung bildet den Laktat-Anstieg ab:
    // eine Minute bei 85 % Pulsreserve zählt etwa 4-mal so viel wie eine Minute bei 50 %.
    // Krafttraining: Der Puls unterschätzt die Belastung (kurze Sätze, lange Pausen). Für Kraft-, Core- und
    // HIIT-Einheiten aus Apple Health rechnet celado deshalb mindestens mit einer Belastung wie bei 60 %
    // Pulsreserve über die ganze Dauer (entspricht einer Einheit mit Session-RPE ≈ 7, Foster 2001, Day 2004).

    struct StrainResult { var trimp = 0.0; var value = 0; var easy = 0.0; var mid = 0.0; var hard = 0.0; var steps = 0.0; var stepTrimp = 0.0; var strengthTrimp = 0.0; var strengthMin = 0.0 }

    // Ein Stück Belastung: eine Pulsminute (zone 0–2), 15 Minuten Schritte ohne erhöhten Puls (zone 3)
    // oder der Kraft-Ausgleich einer Trainingseinheit (zone 4)
    struct LoadBit { let t: Date; let trimp: Double; let minutes: Double; let zone: Int }
    static let trimpPerStep = 0.0015   // 1000 Schritte ≈ 1,5 TRIMP (10 000 Schritte Alltag ≈ 12 % Belastung)
    static let trimpScale = 120.0      // Belastung % = 100 · (1 − e^(−TRIMP / 120)): 60 min Lauf bei 70 % Pulsreserve ≈ 58 %
    static let strengthHRR = 0.6       // Mindest-Intensität für Krafttraining (Anteil Pulsreserve)

    static func percent(_ trimp: Double) -> Int { Int((100 * (1 - exp(-max(0, trimp) / trimpScale))).rounded()) }
    static func trimpFor(percent p: Double) -> Double { -trimpScale * log(1 - clamp(p / 100, 0, 0.99)) }

    static func loadBits(raw: CoachRaw, day: String) -> [LoadBit] {
        let base = baseline(raw.rhr, before: day)
        let rest = raw.rhr[day] ?? (base.isEmpty ? 60 : mean(base))
        let reserve = max(40, raw.hrMax - rest)
        let (a, b) = raw.female ? (0.86, 1.67) : (0.64, 1.92)
        var out: [LoadBit] = []
        var covered = Set<Int>()   // 15-Minuten-Blöcke, in denen der Puls schon zählt
        let sorted = (raw.hrMinutes[day] ?? []).sorted { $0.0 < $1.0 }
        for (i, m) in sorted.enumerated() {
            let next = i + 1 < sorted.count ? sorted[i + 1].0 : m.0.addingTimeInterval(60)
            let dt = min(5, max(1, next.timeIntervalSince(m.0) / 60))
            let hrr = (m.1 - rest) / reserve
            guard hrr >= 0.2 else { continue }
            covered.insert(Int(m.0.timeIntervalSince1970 / 900))
            out.append(LoadBit(t: m.0, trimp: dt * hrr * a * exp(b * hrr), minutes: dt, zone: hrr < 0.5 ? 0 : hrr < 0.7 ? 1 : 2))
        }
        // Krafttraining: fehlende Belastung bis zur Mindest-Intensität ergänzen
        // Eigene Angabe nach dem Training (Anstrengung 0–10) ersetzt die Annahme „RPE ≈ 7“: 7 → 60 %, 10 → 75 %, 3 → 40 % Pulsreserve
        let hrr = CoachRPE.get(day).map { clamp(0.25 + 0.05 * Double($0), 0.3, 0.75) } ?? strengthHRR
        let perMin = hrr * a * exp(b * hrr)
        for w in raw.workouts where w.strength && GlowrepShared.day(w.start) == day {
            let minutes = min(150, w.end.timeIntervalSince(w.start) / 60)
            guard minutes >= 5 else { continue }
            let measured = out.filter { $0.zone <= 2 && $0.t >= w.start && $0.t < w.end }.reduce(0) { $0 + $1.trimp }
            let extra = minutes * perMin - measured
            if extra > 0 {
                out.append(LoadBit(t: w.end.addingTimeInterval(-60), trimp: extra, minutes: minutes, zone: 4))
                for k in stride(from: w.start.timeIntervalSince1970, to: w.end.timeIntervalSince1970, by: 900) { covered.insert(Int(k / 900)) }
            }
        }
        for s in raw.stepBins[day] ?? [] where !covered.contains(Int(s.0.timeIntervalSince1970 / 900)) {
            out.append(LoadBit(t: s.0, trimp: s.1 * trimpPerStep, minutes: s.1, zone: 3))
        }
        return out.sorted { $0.t < $1.t }
    }

    static func strain(raw: CoachRaw, day: String) -> StrainResult? {
        guard raw.hrMinutes[day]?.isEmpty == false || raw.stepBins[day]?.isEmpty == false else { return nil }
        var r = StrainResult()
        for bit in loadBits(raw: raw, day: day) {
            r.trimp += bit.trimp
            switch bit.zone {
            case 0: r.easy += bit.minutes
            case 1: r.mid += bit.minutes
            case 2: r.hard += bit.minutes
            case 4: r.strengthTrimp += bit.trimp; r.strengthMin += bit.minutes
            default: r.stepTrimp += bit.trimp
            }
        }
        r.steps = (raw.stepBins[day] ?? []).reduce(0) { $0 + $1.1 }
        r.value = percent(r.trimp)
        return r
    }

    // Tageslast (TRIMP) für alle Tage mit Daten
    // Ergebnis gemerkt, solange dieselben Health-Daten da sind: home/today/CoachHistory riefen das
    // sonst mehrmals pro Neuberechnung auf (jeweils alle Tage × Minutenpuls)
    private static let loadsLock = NSLock()
    nonisolated(unsafe) private static var loadsCache: (key: String, loads: [String: Double])?

    static func dailyLoads(raw: CoachRaw) -> [String: Double] {
        let key = "\(raw.loadedAt.timeIntervalSince1970)|\(raw.hrMinutes.count)|\(raw.stepBins.count)|\(raw.workouts.count)|\(raw.rhr.count)|\(raw.hrMax)|\(raw.female)"
        loadsLock.lock()
        if let c = loadsCache, c.key == key { loadsLock.unlock(); return c.loads }
        loadsLock.unlock()
        var out: [String: Double] = [:]
        for d in Set(raw.hrMinutes.keys).union(raw.stepBins.keys) {
            if let s = strain(raw: raw, day: d) { out[d] = s.trimp }
        }
        loadsLock.lock()
        loadsCache = (key, out)
        loadsLock.unlock()
        return out
    }

    // Akute (7 Tage) und chronische (28 Tage) Last als exponentiell gewichtete Mittel (Williams et al. 2017),
    // jeweils bis einschließlich dem Vortag von `day`. nil, solange weniger als 14 Tage Daten da sind.
    struct LoadState { var acute: Double; var chronic: Double; var ratio: Double?; var typical: Double; var days: Int }

    static func loadState(_ loads: [String: Double], before day: String) -> LoadState? {
        let known = loads.keys.filter { $0 < day }.sorted()
        guard let first = known.first else { return nil }
        let la = 2.0 / (7 + 1), lc = 2.0 / (28 + 1)
        var a = 0.0, c = 0.0, d = first, n = 0
        while d < day && n < 400 {
            let l = loads[d] ?? 0
            if n == 0 { a = l; c = l } else { a = la * l + (1 - la) * a; c = lc * l + (1 - lc) * c }
            d = addDays(d, 1); n += 1
        }
        // typischer Trainingstag: Median der Tage mit mindestens 25 % Belastung in den letzten 28 Tagen
        let from = addDays(day, -28)
        let train = known.filter { $0 >= from }.compactMap { loads[$0] }.filter { $0 >= trimpFor(percent: 25) }.sorted()
        let typical = train.count >= 3 ? train[train.count / 2] : trimpFor(percent: 50)
        return LoadState(acute: a, chronic: c, ratio: n >= 14 && c >= 8 ? a / c : nil, typical: typical, days: n)
    }

    // Zielbelastung: dein typischer Trainingstag × Faktor nach Erholung, gebremst, wenn die letzten 7 Tage
    // schon deutlich über deinem 4-Wochen-Schnitt lagen (Lastverhältnis > 1,3; Gabbett 2016, Williams 2017).
    static func strainTarget(recovery rv: Int, sick: Bool, load: LoadState?) -> (ClosedRange<Int>, String) {
        let typical = load?.typical ?? trimpFor(percent: 50)
        let f: (Double, Double), why: String
        if sick { f = (0, 0.2); why = "Infekt-Zeichen in der Nacht, daher nur leichte Bewegung." }
        else if rv >= 67 { f = (0.9, 1.3); why = "Gut erholt: ein normaler bis etwas härterer Trainingstag als sonst." }
        else if rv >= 34 { f = (0.6, 1.0); why = "Mittel erholt: höchstens ein normaler Trainingstag." }
        else { f = (0.2, 0.55); why = "Wenig erholt: deutlich leichter als an einem normalen Trainingstag." }
        var lo = typical * f.0, hi = typical * f.1
        var note = why
        if let r = load?.ratio, !sick {
            if r > 1.5 { lo *= 0.65; hi *= 0.65; note += " Die letzten 7 Tage lagen \(Int(((r - 1) * 100).rounded())) % über deinem 4-Wochen-Schnitt, daher deutlich weniger." }
            else if r > 1.3 { lo *= 0.8; hi *= 0.8; note += " Die letzten 7 Tage lagen \(Int(((r - 1) * 100).rounded())) % über deinem 4-Wochen-Schnitt, daher etwas weniger." }
        }
        var a = percent(lo), b = percent(hi)
        if b - a < 10 { b = min(100, a + 10) }
        if sick { a = 0; b = min(b, 20) }
        a = max(0, a)
        note += " Dein typischer Trainingstag liegt bei \(percent(typical)) %."
        return (a...b, note)
    }

    // MARK: Rhythmus und Befinden

    // Akute (7 Tage) und chronische (28 Tage) Last wie in loadState, aber bis einschließlich `day` und als Reihe.
    // Der Korridor 0,8–1,3 × chronisch ist der Bereich, in dem die Belastung zu dem passt, was der Körper gewohnt ist.
    static func path(_ loads: [String: Double], through day: String, show: Int = 14) -> (points: [CoachPathPoint], days: Int) {
        guard let first = loads.keys.filter({ $0 <= day }).min() else { return ([], 0) }
        let la = 2.0 / (7 + 1), lc = 2.0 / (28 + 1)
        func pc(_ x: Double) -> Double { 100 * (1 - exp(-max(0, x) / trimpScale)) }
        var a = 0.0, c = 0.0, d = first, n = 0
        var out: [CoachPathPoint] = []
        let from = addDays(day, -(show - 1))
        while d <= day && n < 400 {
            let l = loads[d] ?? 0
            if n == 0 { a = l; c = l } else { a = la * l + (1 - la) * a; c = lc * l + (1 - lc) * c }
            n += 1
            if d >= from && n >= 14 { out.append(CoachPathPoint(day: d, v: pc(a), lo: pc(c * 0.8), hi: pc(c * 1.3))) }
            d = addDays(d, 1)
        }
        return (out, n)
    }

    // Befinden und Pause in Empfehlung und Ziel einrechnen
    static func adjust(_ t: inout CoachToday) {
        if let p = t.pause {
            t.level = -1
            t.symbol = p.symbol
            t.headline = "Pause: \(p.title)"
            t.advice = p.why == "krank" ? "Gute Besserung. Kein Trainingsziel, deine Serie bleibt. Ruh dich aus, trink viel und schlaf genug. Fühlst du dich wieder fit, beende sie einfach."
                : p.why == "verletzt" ? "Schon die Stelle. Das Belastungsziel ruht, deine Serie bleibt. Reha-Übungen und Spaziergänge helfen, solange sie schmerzfrei gehen."
                : "Eine Auszeit gehört dazu. Das Belastungsziel ruht, deine Serie bleibt. Leichte Bewegung tut trotzdem gut."
            t.strainTarget = 0...min(25, t.strainTarget?.upperBound ?? 25)
            t.targetNote = "Pause: nur leichte Bewegung."
            if t.strain.value != nil { t.strain.sub = "Ziel 0–\(t.strainTarget!.upperBound)" }
            return
        }
        guard let f = t.feel else { return }
        t.chips.insert(CoachChip(text: "Befinden: \(f.title)", tone: f.rawValue <= 2 ? 1 : f.rawValue >= 4 ? -1 : 0), at: 0)
        switch f {
        case .sick:
            t.level = -1; t.symbol = "cross.case.fill"; t.headline = "Heute: Pause"
            t.advice = "Du fühlst dich krank. Lass das Training heute aus. Dauert es länger, trag „Krank“ ein: Dann ruht das Ziel und deine Serie bleibt."
            t.strainTarget = 0...20
            t.targetNote = "Du fühlst dich krank, daher nur leichte Bewegung."
        case .tired:
            if (t.level ?? 1) >= 1 {
                t.level = 0; t.symbol = "tortoise.fill"; t.headline = "Heute: Gang runter"
                t.advice = "Die Werte sehen okay aus, aber du fühlst dich schlapp. Dein Gefühl zählt: ein Satz weniger und etwa 10 % weniger Gewicht."
            }
            if let tg = t.strainTarget {
                let lo = tg.lowerBound * 3 / 4, hi = max(lo + 10, tg.upperBound * 3 / 4)
                t.strainTarget = lo...min(100, hi)
                t.targetNote = "Du fühlst dich schlapp, daher ein Viertel weniger als sonst. " + t.targetNote
            }
        case .great:
            if t.level == 0 { t.advice += " Du fühlst dich aber gut: Starte normal und entscheide nach dem ersten Satz." }
        default: break
        }
        if let tg = t.strainTarget, t.strain.value != nil { t.strain.sub = "Ziel \(tg.lowerBound)–\(tg.upperBound)" }
    }

    // MARK: Energie

    static func energy(raw: CoachRaw, day: String, t: CoachToday) -> CoachEnergy? {
        let form: Double
        switch (t.recovery.morning ?? t.recovery.value, t.sleep.value) {
        case let (r?, s?): form = 0.65 * Double(r) + 0.35 * Double(s)
        case let (r?, nil): form = Double(r)
        case let (nil, s?): form = Double(s)
        default: return nil
        }
        let cal = Calendar.current, now = Date()
        var e = CoachEnergy()
        e.atWake = clamp(CoachEnergy.wakeLevel(form), 5, 100)
        var pts: [CoachEnergyPoint] = []
        let wake: Date
        if let n = t.night, n.wake > n.bed {
            // Nachtladung: 15…60 Punkte je nach Schlafwert, am Anfang (Tiefschlaf) schneller
            let charge = 15 + 45 * Double(t.sleep.value ?? 50) / 100
            e.start = max(3, e.atWake - charge)
            e.bed = n.bed; e.wake = n.wake
            let span = n.wake.timeIntervalSince(n.bed)
            var x = n.bed
            while x < n.wake {
                let f = x.timeIntervalSince(n.bed) / span
                pts.append(CoachEnergyPoint(t: x, v: e.start + (e.atWake - e.start) * (1 - pow(1 - f, 1.6))))
                x = x.addingTimeInterval(900)
            }
            wake = n.wake
        } else {
            wake = cal.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now
            e.start = e.atWake; e.wake = wake
        }
        guard now > wake else {
            pts.append(CoachEnergyPoint(t: now, v: e.atWake)); e.points = pts; e.now = e.atWake; return e
        }
        // Tagsüber: Grundverbrauch + Belastung aus Puls und Schritten (gleiche Rechnung wie der Belastungswert)
        let bits = loadBits(raw: raw, day: day).filter { $0.t >= wake }
        var level = e.atWake, x = wake, i = 0
        pts.append(CoachEnergyPoint(t: wake, v: level))
        while x < now {
            let nx = min(now, x.addingTimeInterval(600))
            var cost = nx.timeIntervalSince(x) / 3600 * CoachEnergy.perHour
            while i < bits.count && bits[i].t < nx {
                let c = bits[i].trimp * CoachEnergy.perTrimp
                cost += c; e.spent += c
                i += 1
            }
            level = max(0, level - cost)
            x = nx
            pts.append(CoachEnergyPoint(t: x, v: level))
        }
        e.points = pts
        e.now = level
        return e
    }

    // MARK: Schlaf
    //
    // Gewichte (Summe 100):
    //  40 Dauer im Verhältnis zum Bedarf (Watson et al. 2015, AASM/SRS: Erwachsene ≥ 7 h; Bedarf einstellbar)
    //  10 Schlafmangel der letzten 7 Nächte, neuere Nächte zählen mehr (Van Dongen et al. 2003: Defizite summieren sich)
    //  15 Effizienz: ≥ 85 % gut, ≤ 74 % schlecht (Ohayon et al. 2017, National Sleep Foundation)
    //  10 Wachzeit nach dem Einschlafen und Aufwachen > 5 min: ≤ 20 min / ≤ 1-mal gut, ≥ 51 min / ≥ 4-mal schlecht (Ohayon 2017)
    //  10 Tief- und REM-Anteil, Tiefschlaf-Normalbereich sinkt mit dem Alter (Ohayon et al. 2004).
    //     Bewusst niedrig gewichtet: Uhren erkennen Schlafphasen nur mäßig genau.
    //  15 Regelmäßigkeit der Schlafzeiten (Windred et al. 2024: Regelmäßigkeit sagt Gesundheit besser vorher als die Dauer)

    struct SleepResult { var value = 0; var factors: [CoachFactor] = []; var need = 480.0; var parts: [(String, Double)] = []; var debt = 0.0 }

    // Gewichtetes Schlafdefizit der 7 Nächte vor `day` in Minuten (Gewicht 1, 0,8, 0,64 …)
    static func sleepDebt(raw: CoachRaw, day: String, needBase: Double) -> Double {
        var debt = 0.0, w = 1.0
        for i in 1...7 {
            if let p = raw.nights[addDays(day, -i)] { debt += w * max(0, needBase - p.asleep) }
            w *= 0.8
        }
        return debt
    }

    static func sleep(raw: CoachRaw, day: String, needBase: Double) -> SleepResult? {
        guard let n = raw.nights[day] else { return nil }
        // Bedarf: Grundbedarf + ein Viertel des Schlafmangels (max. 1 h) + 15 min nach harter Belastung gestern
        let debt = sleepDebt(raw: raw, day: day, needBase: needBase)
        var need = needBase + min(60, debt * 0.25)
        let yStrain = strain(raw: raw, day: addDays(day, -1))?.value ?? 0
        if yStrain >= 60 { need += 15 }

        var parts: [(String, Double, Double)] = [] // Name, Gewicht, Punkte 0…1
        parts.append(("Dauer", 40, clamp((n.asleep / need - 0.6) / 0.4)))
        parts.append(("Schlafmangel", 10, clamp(1 - debt / 240)))
        let waso = max(0, n.span - n.asleep)
        if n.manual {
            // Ohne Uhr: Effizienz und Wachphasen (25) werden zu „Erholsamkeit“ (20) aus deinen Antworten, Phasen fallen weg
            let q = clamp(Double(n.quality - 1) / 4), w = [1.0, 0.6, 0.15][max(0, min(2, n.wakeAnswer))]
            parts.append(("Erholsamkeit", 20, 0.6 * q + 0.4 * w))
        } else {
            parts.append(("Effizienz", 15, clamp((n.efficiency - 0.74) / 0.11)))
            let wasoPts = clamp(1 - (waso - 20) / 31), wakePts = clamp(1 - Double(max(0, n.wakeups - 1)) / 3)
            parts.append(("Wachphasen", 10, n.hasStages ? 0.6 * wasoPts + 0.4 * wakePts : wasoPts))
        }
        if n.hasStages {
            let age = Double(raw.age ?? 30)
            let deepA = age < 30 ? 0.13 : age < 50 ? 0.11 : 0.08
            let deepShare = n.deep / n.asleep, remShare = n.rem / n.asleep
            let st = (band(deepShare, lo: 0.03, a: deepA, b: 0.25, hi: 0.38) + band(remShare, lo: 0.08, a: 0.18, b: 0.26, hi: 0.38)) / 2
            parts.append(("Phasen", 10, st))
        }
        let week = (0..<7).compactMap { raw.nights[addDays(day, -$0)] }
        if week.count >= 3 {
            // Uhrzeiten als Minuten ab 18 Uhr des Vorabends (damit Mitternacht kein Sprung ist)
            func rel(_ d: Date, _ key: String) -> Double {
                guard let ref = GlowrepShared.date(addDays(key, -1), time: "18:00") else { return 0 }
                return d.timeIntervalSince(ref) / 60
            }
            let sdBed = sd(week.map { rel($0.bed, $0.day) }), sdWake = sd(week.map { rel($0.wake, $0.day) })
            parts.append(("Regelmäßigkeit", 15, clamp(1 - ((sdBed + sdWake) / 2 - 30) / 60)))
        }
        let total = parts.reduce(0) { $0 + $1.1 }
        var score = parts.reduce(0) { $0 + $1.1 * $1.2 } / total * 100
        // Geschätzt: höchstens 90 (ohne Messung keine Bestnote), auf 5 gerundet (keine falsche Genauigkeit)
        if n.manual { score = min(90, (score / 5).rounded() * 5) }
        func pts(_ name: String) -> Double? { parts.first(where: { $0.0 == name })?.2 }
        func share(_ name: String) -> String {
            guard let p = parts.first(where: { $0.0 == name }) else { return "" }
            return " · \(Int((p.2 * p.1).rounded())) von \(Int(p.1)) Punkten"
        }
        func eff(_ p: Double?) -> Int { guard let p = p else { return 0 }; return p >= 0.8 ? 1 : p < 0.5 ? -1 : 0 }

        var f: [CoachFactor] = []
        if n.manual {
            f.append(CoachFactor(name: "Dauer (geschätzt)", detail: "≈ \(hm(n.asleep)) von \(hm(need)) Bedarf · \(hm(n.span)) im Bett" + share("Dauer"), effect: eff(pts("Dauer"))))
            f.append(CoachFactor(name: "Schlafmangel vor dieser Nacht", detail: (debt < 15 ? "kein" : "\(hm(debt)) gewichtet") + share("Schlafmangel"), effect: eff(pts("Schlafmangel"))))
            let qw = CoachManual.qualityWords[max(0, min(4, n.quality - 1))], ww = CoachManual.wakeWords[max(0, min(2, n.wakeAnswer))]
            f.append(CoachFactor(name: "Wie die Nacht war", detail: "„\(qw)“, wach: \(ww) (deine Angabe)" + share("Erholsamkeit"), effect: eff(pts("Erholsamkeit"))))
            if let reg = pts("Regelmäßigkeit") {
                f.append(CoachFactor(name: "Regelmäßigkeit", detail: (reg >= 0.8 ? "feste Schlafzeiten" : reg < 0.4 ? "Schlafzeiten schwanken stark" : "Schlafzeiten schwanken etwas") + share("Regelmäßigkeit"), effect: eff(reg)))
            }
            f.append(CoachFactor(name: "Tiefschlaf und REM", detail: "Ohne Uhr nicht messbar, zählt heute nicht", effect: 0))
            return SleepResult(value: Int(score.rounded()), factors: pushed(f, parts), need: need, parts: parts.map { ($0.0, $0.2) }, debt: debt)
        }
        f.append(CoachFactor(name: "Dauer", detail: "\(hm(n.asleep)) von \(hm(need)) Bedarf" + share("Dauer"), effect: eff(pts("Dauer"))))
        f.append(CoachFactor(name: "Schlafmangel vor dieser Nacht", detail: (debt < 15 ? "kein" : "\(hm(debt)) gewichtet") + share("Schlafmangel"), effect: eff(pts("Schlafmangel"))))
        f.append(CoachFactor(name: "Effizienz", detail: "\(Int((n.efficiency * 100).rounded())) % der Zeit im Bett geschlafen" + share("Effizienz"), effect: eff(pts("Effizienz"))))
        f.append(CoachFactor(name: "Wachphasen", detail: "\(Int(waso.rounded())) min wach" + (n.hasStages ? ", \(n.wakeups)-mal aufgewacht" : "") + share("Wachphasen"), effect: eff(pts("Wachphasen"))))
        if n.hasStages {
            f.append(CoachFactor(name: "Tiefschlaf und REM",
                                 detail: "Tief \(Int((n.deep / n.asleep * 100).rounded())) % · REM \(Int((n.rem / n.asleep * 100).rounded())) %" + share("Phasen"),
                                 effect: eff(pts("Phasen"))))
        }
        if let reg = pts("Regelmäßigkeit") {
            f.append(CoachFactor(name: "Regelmäßigkeit", detail: (reg >= 0.8 ? "feste Schlafzeiten" : reg < 0.4 ? "Schlafzeiten schwanken stark" : "Schlafzeiten schwanken etwas") + share("Regelmäßigkeit"), effect: eff(reg)))
        }
        return SleepResult(value: Int(score.rounded()), factors: pushed(f, parts), need: need, parts: parts.map { ($0.0, $0.2) }, debt: debt)
    }

    // Wie stark jeder Baustein den Schlafwert hebt oder senkt. Schwellen wie bei `effect` (ab 80 % hebt, unter 50 % senkt),
    // schwere Bausteine bekommen den längeren Balken.
    private static func pushed(_ f: [CoachFactor], _ parts: [(String, Double, Double)]) -> [CoachFactor] {
        let part: [String: String] = ["Dauer": "Dauer", "Dauer (geschätzt)": "Dauer", "Schlafmangel vor dieser Nacht": "Schlafmangel",
                                      "Effizienz": "Effizienz", "Wachphasen": "Wachphasen", "Tiefschlaf und REM": "Phasen",
                                      "Regelmäßigkeit": "Regelmäßigkeit", "Wie die Nacht war": "Erholsamkeit"]
        return f.map { x in
            var y = x
            guard x.effect != 0, let name = part[x.name], let p = parts.first(where: { $0.0 == name }) else { return y }
            let weight: Double = 0.5 + 0.5 * p.1 / 40
            let size: Double = x.effect > 0 ? 0.4 + (p.2 - 0.8) * 3 : 0.4 + (0.5 - p.2) * 1.2
            y.push = Double(x.effect) * clamp(size, 0.2, 1) * weight
            return y
        }
    }

    // MARK: Erholung
    //
    // Jeder Baustein wird als Abweichung von deinem eigenen Normalbereich gemessen (z-Wert = Abweichung / Streuung):
    //  35 % HRV der letzten Nacht (ln SDNN der Apple Watch) gegen deine letzten 60 Tage
    //  15 % HRV-Trend: Schnitt der letzten 7 Nächte gegen deinen Normalbereich. Plews et al. (2012, 2013):
    //       der 7-Tage-Schnitt zeigt Ermüdung zuverlässiger als ein einzelner Tag; außerhalb ±0,5 Streuung zählt.
    //  20 % Ruhepuls gegen deine letzten 30 Tage (erhöht = Ermüdung, Stress oder Infekt; Buchheit 2014)
    //  20 % Schlaf-Score der Nacht
    //  10 % Belastung der Vortage: Verhältnis 7-Tage- zu 28-Tage-Last (Williams et al. 2017)
    // Abzüge: Atemfrequenz > +1/min oder Hauttemperatur > +0,5 °C über normal (frühe Infekt-Zeichen,
    // Mishra et al. 2020, Natarajan et al. 2020). Ergebnis über die Normalverteilung auf 1–99: ein normaler Tag ≈ 58.

    struct RecoveryResult { var value: Int?; var calibrating = false; var hrvNights = 0; var missingHRV = false; var factors: [CoachFactor] = []; var zHRV: Double?; var dRHR: Double?; var hrvPct: Double?; var sick = false; var z = 0.0; var driver = "" }

    static func recovery(raw: CoachRaw, day: String, sleepScore: Int?, load: LoadState? = nil) -> RecoveryResult {
        var r = RecoveryResult()
        let hrvBase = baseline(raw.hrv, before: day, days: 60).filter { $0 > 0 }
        let rhrBase = baseline(raw.rhr, before: day).filter { $0 > 0 }
        r.hrvNights = hrvBase.count
        // Normalbereich: mindestens 7 Nächte mit HRV in den 60 Tagen davor
        guard hrvBase.count >= 7 else {
            r.calibrating = raw.hrv[day] != nil || raw.nights[day] != nil
            return r
        }
        var parts: [(String, Double, Double)] = []   // Name, Gewicht, z
        func tag(_ z: Double) -> Int { z >= 0.3 ? 1 : z <= -0.5 ? -1 : 0 }
        // Nacht ohne Uhr, von Hand geschätzt: Befinden ersetzt einen Teil der fehlenden Messungen
        // (Saw et al. 2016, Review: Selbstauskunft zeigt Ermüdung oft empfindlicher als Messwerte)
        let manual = raw.nights[day]?.manual == true
        let lnBase = hrvBase.map { log($0) }
        let m = mean(lnBase), s = max(0.08, sd(lnBase))

        // HRV heute. Die Apple Watch misst die HRV nur ab und zu im Hintergrund; in manchen Nächten fehlt eine Messung.
        // Dann rechnet celado ohne sie (Trend, Ruhepuls, Schlaf, Belastung) statt gar keinen Wert zu zeigen.
        if let hrv = raw.hrv[day] {
            let zH = clamp((log(hrv) - m) / s, -3, 3)
            parts.append(("hrv", 0.35, zH))
            r.zHRV = zH
            r.hrvPct = hrv / exp(m) - 1
            r.factors.append(CoachFactor(name: "HRV letzte Nacht", detail: "\(Int(hrv.rounded())) ms · Normal \(Int(exp(m - s).rounded()))–\(Int(exp(m + s).rounded())) ms · 35 %", effect: tag(zH)))
        } else {
            r.missingHRV = true
            r.factors.append(CoachFactor(name: "HRV letzte Nacht", detail: manual ? "Uhr nicht getragen · Wert geschätzt" : "Keine Messung von Uhr oder Band · Wert ohne HRV der Nacht", effect: 0))
        }

        // HRV-Trend (7 Nächte inkl. heute). Fehlt die HRV der Nacht, trägt der Trend mehr (30 %).
        let last7 = (0..<7).compactMap { raw.hrv[addDays(day, -$0)] }.filter { $0 > 0 }
        if last7.count >= 4 {
            let m7 = mean(last7.map { log($0) })
            let z7 = clamp((m7 - m) / s, -3, 3)   // innerhalb ±0,5 Streuung (kleinste relevante Änderung) gilt als stabil
            let w = r.missingHRV ? (manual ? 0.25 : 0.3) : 0.15
            parts.append(("trend", w, z7))
            let d = exp(m7) / exp(m) - 1
            r.factors.append(CoachFactor(name: "HRV-Trend (7 Nächte)", detail: "Schnitt \(Int(exp(m7).rounded())) ms · \(CoachMath.pct(d)) zum Normalwert · \(Int(w * 100)) %", effect: abs(m7 - m) < 0.5 * s ? 0 : tag(z7)))
        }

        // Ruhepuls
        if let rhr = raw.rhr[day], rhrBase.count >= 7 {
            let mr = mean(rhrBase), sr = max(1.5, sd(rhrBase))
            let zR = clamp(-(rhr - mr) / sr, -3, 3)
            parts.append(("rhr", 0.2, zR))
            r.dRHR = rhr - mr
            r.factors.append(CoachFactor(name: "Ruhepuls", detail: "\(Int(rhr.rounded())) S/min · Normal \(Int((mr - sr).rounded()))–\(Int((mr + sr).rounded())) · 20 %", effect: tag(zR)))
        }

        // Schlaf
        if let sc = sleepScore {
            let zS = clamp((Double(sc) - 70) / 15, -3, 3)
            let w = manual && r.missingHRV ? 0.25 : 0.2
            parts.append(("sleep", w, zS))
            r.factors.append(CoachFactor(name: "Schlaf", detail: (manual ? "geschätzt ≈ \(sc)" : "Schlaf-Score \(sc)") + " · \(Int(w * 100)) %", effect: sc >= 75 ? 1 : sc < 60 ? -1 : 0))
        }

        // Befinden (nur bei geschätzter Nacht ohne HRV-Messung)
        if manual, r.missingHRV, let f = CoachFeel.get(day) {
            let zF: Double = [1.0, 0.5, 0, -0.8, -1.6][f.rawValue - 1]
            parts.append(("feel", 0.35, zF))
            r.factors.append(CoachFactor(name: "Befinden", detail: "„\(f.title)“ (deine Angabe) · 35 %", effect: zF > 0 ? 1 : zF < 0 ? -1 : 0))
        }

        // Belastung der Vortage
        if let ratio = load?.ratio {
            // 0,8–1,3 gilt als ausgewogen; darüber zieht es ab, deutlich darunter (Entlastung) hilft etwas
            let zL = ratio > 1.3 ? -clamp((ratio - 1.3) / 0.2, 0, 3) : ratio < 0.8 ? clamp((0.8 - ratio) / 0.4, 0, 1) : 0
            let wL = manual && r.missingHRV ? 0.15 : 0.1
            parts.append(("load", wL, zL))
            r.factors.append(CoachFactor(name: "Belastung der letzten 7 Tage",
                                         detail: "\(Int((ratio * 100).rounded())) % deines 4-Wochen-Schnitts · \(Int(wL * 100)) %",
                                         effect: ratio > 1.3 ? -1 : ratio < 0.8 ? 1 : 0))
        }

        // Ohne HRV der Nacht braucht es mindestens den HRV-Trend oder den Ruhepuls und dazu den Schlaf oder den anderen Wert
        if r.missingHRV {
            let have = Set(parts.map(\.0))
            guard (have.contains("trend") || have.contains("rhr") || have.contains("feel")), have.subtracting(["load"]).count >= 2 else {
                r.factors = []
                return r
            }
        }

        // Was den Wert heute am meisten bewegt (Gewicht × Abweichung)
        let names = ["hrv": "deine HRV der letzten Nacht", "trend": "dein HRV-Trend der letzten 7 Nächte", "rhr": "dein Ruhepuls",
                     "sleep": "dein Schlaf", "load": "deine Belastung der letzten Tage", "feel": "dein Befinden"]
        if let lo = parts.min(by: { $0.1 * $0.2 < $1.1 * $1.2 }), lo.1 * lo.2 <= -0.1 {
            r.driver = "Am stärksten drückt heute \(names[lo.0] ?? lo.0)."
        } else if let hi = parts.max(by: { $0.1 * $0.2 < $1.1 * $1.2 }), hi.1 * hi.2 >= 0.1 {
            r.driver = "Am stärksten hilft heute \(names[hi.0] ?? hi.0)."
        }
        let wsum = parts.reduce(0) { $0 + $1.1 }
        var z = parts.reduce(0) { $0 + $1.1 * $1.2 } / wsum

        // Infekt-Zeichen
        var penalty = 0.0, notes: [String] = []
        let respBase = baseline(raw.resp, before: day)
        if let resp = raw.resp[day], respBase.count >= 7 {
            let d = resp - mean(respBase)
            if d > 1 { penalty += (d - 1) * 1.5; notes.append("Atmung +\(String(format: "%.1f", d))/min") }
        }
        let tempBase = baseline(raw.temp, before: day)
        if let t = raw.temp[day], tempBase.count >= 5 {
            let d = t - mean(tempBase)
            if d > 0.5 { penalty += (d - 0.5) * 3; notes.append("Temperatur +\(String(format: "%.1f", d)) °C") }
        }
        if let d = r.dRHR, d >= 5 { penalty += (d - 4) * 0.15; notes.append("Ruhepuls +\(Int(d.rounded()))") }
        z -= 0.9 * min(3, penalty)
        r.sick = penalty >= 0.75
        r.factors.append(CoachFactor(name: "Infekt-Zeichen", detail: notes.isEmpty ? "Atmung und Temperatur normal · Abzug nur bei Abweichung" : notes.joined(separator: " · "), effect: notes.isEmpty ? 0 : -1))
        r.z = z
        r.value = Int((100 * clamp(phi(0.2 + 1.25 * z), 0.01, 0.99)).rounded())
        // Geschätzt: auf 5 gerundet, damit keine falsche Genauigkeit entsteht
        if manual && r.missingHRV, let v = r.value { r.value = max(5, min(95, Int((Double(v) / 5).rounded()) * 5)) }
        return r
    }

    // MARK: Alles für heute

    // Der Tag auf Home endet nicht um Mitternacht, sondern mit dem Aufwachen (wie bei Whoop/Bevel):
    // Bis die Nacht in Apple Health steht, zeigen die Ringe den Stand von gestern (Schlaf und Erholung vom
    // gestrigen Morgen, Erholung live bis zum Abend, Belastung des ganzen Tages) statt leerer Ringe.
    // Spätestens 3 h nach der eingestellten Aufwachzeit (Schlafplan, Standard 7:00), höchstens bis 12 Uhr, beginnt der neue Tag.
    static func carryDay(raw: CoachRaw, now: Date = Date()) -> String? {
        let cal = Calendar.current
        let today = GlowrepShared.day(now)
        guard raw.nights[today] == nil else { return nil }
        let wake = UserDefaults.standard.object(forKey: "glowrep.sleep.wake") as? Int ?? 420
        let until = min(12 * 60, wake + 180)
        let c = cal.dateComponents([.hour, .minute], from: now)
        guard (c.hour ?? 0) * 60 + (c.minute ?? 0) < until else { return nil }
        let y = addDays(today, -1)
        let has = raw.nights[y] != nil || raw.hrv[y] != nil || raw.hrMinutes[y] != nil || raw.steps[y] != nil
        return has ? y : nil
    }

    // Was Home zeigt: tagsüber heute, nachts die Ringe von gestern, Körperwerte und Tipps aber immer aktuell
    static func home(raw: CoachRaw, need: Double) -> CoachToday {
        let t = today(raw: raw, need: need)
        guard let y = carryDay(raw: raw) else { return t }
        var c = today(raw: raw, need: need, day: y, live: true)
        c.carryDay = y
        c.vitals = t.vitals
        c.tips = t.tips
        c.steps = t.steps
        c.workouts = t.workouts
        c.chips = []
        c.updated = t.updated
        return c
    }

    // Ohne `day` rechnet es heute (mit Live-Werten), mit `day` einen vergangenen Tag (Kalender, Detailseiten).
    // `live` rechnet einen anderen Tag wie heute (nachts für gestern, siehe home)
    static func today(raw: CoachRaw, need: Double, day pick: String? = nil, live: Bool = false) -> CoachToday {
        let day = pick ?? GlowrepShared.day(Date())
        let isToday = live || day == GlowrepShared.day(Date())
        var t = CoachToday()
        t.night = raw.nights[day]
        t.hasWatchData = !raw.hrv.isEmpty || !raw.hrMinutes.isEmpty

        // Schlaf
        let sl = sleep(raw: raw, day: day, needBase: need)
        t.sleepNeed = sl?.need ?? need
        if let sl = sl, let n = t.night {
            t.sleep.value = sl.value
            t.sleep.word = word(sl.value)
            t.sleep.sub = hm(n.asleep)
            t.sleep.factors = sl.factors
            let rest = n.byDay ? "Du hast tagsüber geschlafen. Leg dich nach der Schicht möglichst gleich hin, dunkel und ruhig."
                : "Heute Abend früher ins Bett hilft am meisten."
            t.sleep.summary = sl.value >= 80 ? "Erholsame Nacht. Dauer, Phasen und Rhythmus passen."
                : sl.value >= 60 ? "Ordentliche Nacht, aber nicht ganz das, was dein Körper braucht."
                : "Zu wenig oder unruhiger Schlaf. " + rest
            if n.manual {
                t.sleep.estimated = true
                t.sleep.sub = "≈ " + hm(n.asleep)
                t.sleep.summary = (sl.value >= 75 ? "Klingt nach einer guten Nacht." : sl.value >= 60 ? "Eine ordentliche Nacht, aber nicht ganz, was dein Körper braucht."
                    : "Eher wenig oder unruhiger Schlaf. " + rest)
                    + " Geschätzt aus deinen Antworten, weil die Apple Watch nachts nicht getragen wurde. Tiefschlaf und REM lassen sich so nicht schätzen. Kommen noch Daten der Uhr, ersetzen sie die Schätzung."
            }
        } else {
            t.sleep.sub = "keine Daten"
            t.sleep.summary = "Für heute Nacht gibt es keine Schlafdaten. Ohne Uhr kannst du die Nacht mit „Nacht nachtragen“ schätzen, mit Apple Watch und Schlaf-Fokus misst celado sie selbst."
        }

        // Erholung
        let loads = dailyLoads(raw: raw)
        let load = loadState(loads, before: day)
        t.acwr = load?.ratio
        let rec = recovery(raw: raw, day: day, sleepScore: sl?.value, load: load)
        t.recovery.value = rec.value
        t.sick = rec.sick
        t.recovery.calibrating = rec.calibrating
        t.recovery.provisional = rec.missingHRV && rec.value != nil
        t.recovery.factors = rec.factors
        if let v = rec.value {
            t.recovery.word = word(v)
            t.recovery.sub = rec.missingHRV ? "vorläufig" : word(v)
            t.recovery.summary = rec.sick ? "Atmung, Hauttemperatur oder Ruhepuls sind deutlich erhöht. Das kann ein Infekt sein: heute lieber Pause."
                : v >= 67 ? "Gut erholt. Dein Nervensystem ist im Gleichgewicht, du kannst heute normal bis intensiv trainieren."
                : v >= 34 ? "Mittel erholt. Normal trainieren geht, steigere nur, wenn sich die ersten Sätze gut anfühlen."
                : "Wenig erholt. Dein Körper arbeitet noch an den letzten Tagen. Heute leichter trainieren oder aktiv erholen."
            t.recovery.driver = rec.driver
            if !rec.sick && !rec.driver.isEmpty { t.recovery.summary += " " + rec.driver }
            if rec.missingHRV, t.night?.manual == true {
                t.recovery.estimated = true
                t.recovery.sub = "geschätzt"
                t.recovery.summary += " Geschätzt: Ohne Uhr fehlen HRV und Ruhepuls der Nacht. Der Wert stützt sich auf dein Befinden, deinen geschätzten Schlaf, den HRV-Trend der Nächte davor und deine Belastung."
            } else if rec.missingHRV { t.recovery.summary += " Vorläufig: Für letzte Nacht fehlt die HRV-Messung deiner Uhr oder deines Bands, der Wert stützt sich deshalb auf HRV-Trend, Ruhepuls und Schlaf. Kommt die Messung noch in Apple Health an, rechnet celado neu." }
        } else {
            t.recovery.sub = rec.calibrating ? "kalibriert" : "keine Daten"
            t.recovery.summary = rec.calibrating ? "Trag die Uhr auch nachts: Nach 7 Nächten kennt celado deinen Normalbereich und zeigt hier einen Wert. Bisher \(rec.hrvNights == 1 ? "ist es 1 Nacht" : "sind es \(rec.hrvNights) Nächte")."
                : t.night != nil ? "Für letzte Nacht fehlen HRV und Ruhepuls. Sobald sie in Apple Health stehen, erscheint hier der Wert."
                : "Für die Erholung braucht celado HRV-Messungen deiner Uhr oder deines Bands aus der Nacht."
        }

        // Belastung + Ziel je nach Erholung
        if let rv = rec.value {
            let tg = strainTarget(recovery: rv, sick: rec.sick, load: load)
            t.strainTarget = tg.0
            t.targetNote = tg.1
        }
        if let st = strain(raw: raw, day: day) {
            t.strain.value = st.value
            t.strain.word = st.value >= 67 ? "hoch" : st.value >= 34 ? "mittel" : "locker"
            t.strain.sub = t.strainTarget.map { "Ziel \($0.lowerBound)–\($0.upperBound)" } ?? t.strain.word
            t.zones = (Int(st.easy.rounded()), Int(st.mid.rounded()), Int(st.hard.rounded()))
            t.strain.factors = [
                CoachFactor(name: "Locker (20–50 % Pulsreserve)", detail: "\(Int(st.easy.rounded())) min", effect: 0),
                CoachFactor(name: "Mittel (50–70 %)", detail: "\(Int(st.mid.rounded())) min", effect: 0),
                CoachFactor(name: "Hart (über 70 %)", detail: "\(Int(st.hard.rounded())) min", effect: 0),
                CoachFactor(name: "Alltag (Schritte)", detail: "\(thousands(st.steps)) Schritte · +\(percent(st.stepTrimp)) %", effect: 0)
            ]
            if st.strengthTrimp > 0 {
                let rpe = CoachRPE.get(day).map { " · Anstrengung \($0)/10" } ?? " (Puls unterschätzt Kraftsätze)"
                t.strain.factors.append(CoachFactor(name: "Krafttraining-Ausgleich", detail: "\(Int(st.strengthMin.rounded())) min Training · +\(percent(st.strengthTrimp)) %" + rpe, effect: 0))
            }
            if let tg = t.strainTarget {
                t.strain.summary = (st.value < tg.lowerBound ? "Noch unter deinem Ziel für heute (\(tg.lowerBound)–\(tg.upperBound) %)."
                    : st.value > tg.upperBound ? "Über deinem Ziel für heute (\(tg.lowerBound)–\(tg.upperBound) %). Mehr ist heute nicht nötig, gönn dir Erholung."
                    : "Genau im Ziel für heute (\(tg.lowerBound)–\(tg.upperBound) %). Gut dosiert.") + " " + t.targetNote
            } else {
                t.strain.summary = "Belastung aus deinem Puls über den Tag. Je länger und höher der Puls, desto mehr."
            }
        } else {
            t.strain.sub = "keine Daten"
            t.strain.summary = "Für die Belastung braucht celado Puls- oder Schrittdaten aus Apple Health."
        }

        // Erholung live: der Morgenwert ist die Basis, die Belastung des Tages zehrt daran,
        // frische HRV-Messungen von tagsüber (Apple Watch misst mehrmals am Tag) korrigieren leicht
        if let v = rec.value, !rec.sick, isToday {
            var live = Double(v) - 0.2 * Double(t.strain.value ?? 0)
            // nachts (live für gestern) zählt der Tag ab dem gestrigen Mitternacht, Messungen der laufenden Nacht nicht
            let startToday = Calendar.current.startOfDay(for: GlowrepShared.date(day, time: "12:00") ?? Date())
            let wakeT = t.night?.wake ?? startToday.addingTimeInterval(9 * 3600)
            if let last = raw.hrvAll.last, last.0 > wakeT.addingTimeInterval(1800), last.0 < startToday.addingTimeInterval(86400) {
                let from = startToday.addingTimeInterval(-30 * 86400)
                let dayBase = raw.hrvAll.filter { $0.0 >= from && $0.0 < startToday && Calendar.current.component(.hour, from: $0.0) >= 10 }.map { log($0.1) }
                if dayBase.count >= 10 {
                    let z = (log(last.1) - mean(dayBase)) / max(0.1, sd(dayBase))
                    live += clamp(z, -1.5, 1.5) * 4
                }
            }
            let lv = Int(clamp(live.rounded(), 1, 99))
            if lv != v {
                t.recovery.morning = v
                t.recovery.value = lv
                t.recovery.sub = "morgens \(v)" + (t.recovery.estimated ? " · geschätzt" : rec.missingHRV ? " · vorläufig" : "")
                t.recovery.summary += lv < v ? " Seit dem Morgen ist der Wert durch deine Aktivität auf \(lv) gesunken." : " Frische Messungen von tagsüber heben den Wert auf \(lv)."
            }
        }

        // Verlauf der letzten 30 Tage (Trends), davon 7 Tage für die Details
        let week = addDays(day, -6)
        for i in stride(from: 29, through: 0, by: -1) {
            let d = addDays(day, -i)
            let s = sleep(raw: raw, day: d, needBase: need)
            if let v = s?.value { t.sleep.long.append(CoachPoint(day: d, value: v)) }
            if let v = recovery(raw: raw, day: d, sleepScore: s?.value, load: loadState(loads, before: d)).value { t.recovery.long.append(CoachPoint(day: d, value: v)) }
            if let v = loads[d] { t.strain.long.append(CoachPoint(day: d, value: percent(v))) }
        }
        t.sleep.history = t.sleep.long.filter { $0.day >= week }
        t.recovery.history = t.recovery.long.filter { $0.day >= week }
        t.strain.history = t.strain.long.filter { $0.day >= week }

        // Tageskarte
        let sv = t.sleep.value, rv = rec.value
        if rec.sick {
            t.headline = "Heute: Pause"; t.symbol = "cross.case.fill"; t.level = -1
            t.advice = "Atmung, Hauttemperatur oder Ruhepuls sind in der Nacht erhöht. Das ist oft ein früher Infekt. Lass das Training heute aus, trink viel und geh früh schlafen."
        } else if let rv = rv {
            if rv >= 67 && (sv ?? 100) >= 70 {
                t.headline = "Heute: Gas geben"; t.symbol = "flame.fill"; t.level = 2
                t.advice = "Dein Körper ist bereit. Trainiere wie geplant, bei den schweren Sätzen darfst du heute eine Stufe höher gehen."
            } else if rv >= 67 {
                t.headline = "Heute: locker steigern"; t.symbol = "sun.max.fill"; t.level = 1
                t.advice = "Gut erholt, aber der Schlaf war knapp. Trainiere normal und " + (t.night?.byDay == true ? "schlaf nach der nächsten Schicht etwas länger." : "geh heute Abend früher ins Bett.")
            } else if rv >= 34 {
                t.headline = "Heute: normal trainieren"; t.symbol = "figure.strengthtraining.traditional"; t.level = 1
                t.advice = "Ein ganz normaler Tag. Steigere nur, wenn sich die ersten Sätze gut anfühlen."
            } else {
                t.headline = "Heute: Gang runter"; t.symbol = "tortoise.fill"; t.level = 0
                t.advice = "Dein Körper ist noch nicht erholt. Nimm 10–20 % weniger Gewicht, einen Satz weniger, oder mach Yoga oder einen Spaziergang."
            }
        } else if let sv = sv {
            t.headline = sv >= 70 ? "Gut geschlafen" : "Kurze Nacht"; t.symbol = "moon.stars.fill"; t.level = 1
            t.advice = sv >= 70 ? "Gute Grundlage für heute. Für die Erholung lernt celado noch deinen Normalbereich."
                : "Der Schlaf war knapp. Trainiere normal, aber steigere heute nicht."
        } else {
            t.headline = "Willkommen bei Home"; t.symbol = "applewatch"
            t.advice = "Trag die Apple Watch auch nachts. Dann zeigt celado hier jeden Morgen Schlaf, Erholung und Belastung mit einer Empfehlung."
        }
        if let p = rec.hrvPct { t.chips.append(CoachChip(text: "HRV \(pct(p))", tone: p >= 0.03 ? 1 : p <= -0.1 ? -1 : 0)) }
        if let d = rec.dRHR { t.chips.append(CoachChip(text: "Ruhepuls \(d >= 0 ? "+" : "−")\(Int(abs(d).rounded()))", tone: d <= -1 ? 1 : d >= 3 ? -1 : 0)) }
        if let n = t.night {
            let diff = n.asleep - t.sleepNeed
            t.chips.append(CoachChip(text: abs(diff) < 15 ? "Schlaf \(hm(n.asleep))" : "Schlaf \(diff > 0 ? "+" : "−")\(hm(abs(diff)))", tone: diff >= -15 ? 1 : diff < -60 ? -1 : 0))
        }

        // Dein Rhythmus: Korridor aus der eigenen Belastung (heute inklusive, steigt mit dem Tag)
        let pa = path(loads, through: day)
        t.path = pa.points
        t.pathDays = pa.days

        // Eigenes Befinden und Pause gehen vor die Messwerte
        if isToday {
            t.feel = CoachFeel.get(day)
            t.pause = CoachPause.current
            adjust(&t)
        }

        // Vergangene Tage: Scores reichen, Körperwerte und Energie gibt es nur live
        if !isToday {
            if let v = t.strain.value, let tg = t.strainTarget {
                t.strain.summary = v < tg.lowerBound ? "An diesem Tag unter deinem Ziel (\(tg.lowerBound)–\(tg.upperBound) %)."
                    : v > tg.upperBound ? "An diesem Tag über deinem Ziel (\(tg.lowerBound)–\(tg.upperBound) %)."
                    : "An diesem Tag genau im Ziel."
            }
            t.steps = raw.steps[day]
            t.updated = raw.loadedAt
            return t
        }

        // Körperwerte: immer der neueste Wert, verglichen mit deinem Normalbereich (Schnitt ± 1 Streuung)
        let now = Date(), cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        func when(_ d: Date) -> String {
            let m = now.timeIntervalSince(d) / 60
            if m < 15 { return "gerade eben" }
            if m < 60 { return "vor \(Int(m)) min" }
            return cal.isDate(d, inSameDayAs: now) ? "heute \(clock(d))" : "gestern \(clock(d))"
        }
        func hist(_ dict: [String: Double]) -> [CoachValuePoint] {
            (0..<14).reversed().compactMap { i in let d = addDays(day, -i); return dict[d].map { CoachValuePoint(day: d, v: $0) } }
        }
        func vital(_ key: String, _ name: String, _ v: Double?, _ base: [Double], unit: String, digits: Int, minSD: Double,
                   lowerIsBetter: Bool = false, higherIsBetter: Bool = false, signed: Bool = false, when w: String, history: [CoachValuePoint] = []) {
            guard let v = v else { return }
            let fmtV = { (x: Double) -> String in
                digits == 0 ? thousands(x) : String(format: "%.\(digits)f", x).replacingOccurrences(of: ".", with: ",")
            }
            guard base.count >= 7 else {
                t.vitals.append(CoachVital(key: key, name: name, value: fmtV(v), unit: unit, range: "Normalbereich folgt", pos: nil, ok: true, when: w, history: history)); return
            }
            let m = mean(base), s = max(minSD, sd(base))
            let pos = clamp(0.5 + (v - m) / s * 0.2, 0.04, 0.96)
            let ok = abs(v - m) <= s || (lowerIsBetter && v < m) || (higherIsBetter && v > m)
            let normal = "\(fmtV(max(0, m - s)))–\(fmtV(m + s)) \(unit)"
            if signed {
                let d = v - m
                t.vitals.append(CoachVital(key: key, name: name, value: (d >= 0 ? "+" : "−") + fmtV(abs(d)), unit: unit, range: "Abweichung zum Schnitt",
                                           pos: pos, ok: d <= s, when: w, high: d > s, normal: "±\(fmtV(s)) \(unit) um deinen Schnitt", history: history))
            } else {
                t.vitals.append(CoachVital(key: key, name: name, value: fmtV(v), unit: unit, range: "Normal: \(fmtV(max(0, m - s)))–\(fmtV(m + s))",
                                           pos: pos, ok: ok, when: w, high: v > m, normal: normal, history: history))
            }
        }
        // HRV: letzte Messung (die Watch misst auch tagsüber), Normalbereich aus allen Messungen der letzten 30 Tage
        if let last = raw.hrvAll.last, now.timeIntervalSince(last.0) < 36 * 3600 {
            let from = startToday.addingTimeInterval(-30 * 86400)
            let base = raw.hrvAll.filter { $0.0 >= from && $0.0 < startToday }.map(\.1)
            vital("hrv", "HRV", last.1, base, unit: "ms", digits: 0, minSD: 3, higherIsBetter: true, when: when(last.0), history: hist(raw.hrv))
        }
        vital("rhr", "Ruhepuls", raw.rhr[day], baseline(raw.rhr, before: day), unit: "S/min", digits: 0, minSD: 1.5, lowerIsBetter: true,
              when: "heute", history: hist(raw.rhr))
        // Puls gerade: letzte Minute mit Messung, dazu der Verlauf des Tages
        if let mins = raw.hrMinutes[day], let last = mins.max(by: { $0.0 < $1.0 }), now.timeIntervalSince(last.0) < 3 * 3600 {
            let rest = raw.rhr[day] ?? mean(baseline(raw.rhr, before: day))
            let curve = mins.sorted { $0.0 < $1.0 }.enumerated().filter { $0.offset % 5 == 0 }.map { CoachEnergyPoint(t: $0.element.0, v: $0.element.1) }
            let inWorkout = raw.workouts.contains { $0.start <= last.0 && $0.end >= last.0.addingTimeInterval(-300) }
            let ok = inWorkout || rest <= 0 || last.1 < rest + 45
            t.vitals.append(CoachVital(key: "hr", name: "Puls", value: "\(Int(last.1.rounded()))", unit: "S/min",
                                       range: rest > 0 ? "Ruhepuls \(Int(rest.rounded()))" : "", pos: nil, ok: ok, when: when(last.0),
                                       high: !ok, normal: rest > 0 ? "\(Int(rest.rounded()))–\(Int((rest + 45).rounded())) S/min im Alltag" : "", curve: curve))
        }
        vital("resp", "Atemfrequenz", raw.resp[day], baseline(raw.resp, before: day), unit: "/min", digits: 1, minSD: 0.4,
              when: "heute Nacht", history: hist(raw.resp))
        vital("temp", "Hauttemperatur", raw.temp[day], baseline(raw.temp, before: day), unit: "°C", digits: 1, minSD: 0.2, signed: true,
              when: "heute Nacht", history: hist(raw.temp))
        if let st = raw.steps[day], st > 0 {
            vital("steps", "Schritte", st, baseline(raw.steps, before: day), unit: "", digits: 0, minSD: 500, higherIsBetter: true,
                  when: "heute bis jetzt", history: hist(raw.steps))
        }
        t.steps = raw.steps[day]
        t.workouts = raw.workouts.filter { $0.end > startToday }
        t.updated = raw.loadedAt

        t.tips = tips(raw: raw, day: day, t: t)
        t.energy = energy(raw: raw, day: day, t: t)
        return t
    }

    // MARK: Insights & Biohacks: nur, wenn deine Daten einen Anlass geben

    static func tips(raw: CoachRaw, day: String, t: CoachToday) -> [CoachTip] {
        var out: [CoachTip] = []
        let week = (0..<7).compactMap { raw.nights[addDays(day, -$0)] }
        func rel(_ d: Date) -> Double { // Minuten nach 18 Uhr
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            return m >= 18 * 60 ? m - 18 * 60 : m + 6 * 60
        }
        if week.count >= 4 {
            let beds = week.map { rel($0.bed) }
            if let lo = beds.min(), let hi = beds.max(), hi - lo >= 75,
               let early = week.min(by: { rel($0.bed) < rel($1.bed) }), let late = week.max(by: { rel($0.bed) < rel($1.bed) }) {
                out.append(CoachTip(symbol: "moon.fill", color: .indigo, title: "Feste Schlafenszeit",
                                    text: "Du bist diese Woche zwischen \(clock(early.bed)) und \(clock(late.bed)) eingeschlafen. Ein fester Rhythmus (±30 min) verbessert Tiefschlaf und HRV."))
            }
            // Spätes Einschlafen und Tiefschlaf im Vergleich (30 Tage)
            let month = (0..<30).compactMap { raw.nights[addDays(day, -$0)] }.filter { $0.hasStages }
            let lateN = month.filter { rel($0.bed) > 5.5 * 60 }, earlyN = month.filter { rel($0.bed) <= 5.5 * 60 }
            if lateN.count >= 3 && earlyN.count >= 3 {
                let dl = mean(lateN.map { $0.deep }), de = mean(earlyN.map { $0.deep })
                if de - dl >= 8 {
                    out.append(CoachTip(symbol: "bed.double.fill", color: .purple, title: "Früher schlafen, mehr Tiefschlaf",
                                        text: "In Nächten nach 23:30 hattest du im Schnitt \(Int((de - dl).rounded())) min weniger Tiefschlaf als in früheren Nächten."))
                }
            }
        }
        if let n = t.night, n.asleep < t.sleepNeed - 45 {
            // auf volle halbe Stunden gerundet (22:30 statt 22:29)
            let secs = (Calendar.current.date(byAdding: .minute, value: -Int(t.sleepNeed + 15), to: n.wake.addingTimeInterval(86400)) ?? n.wake).timeIntervalSince1970
            let bedtime = Date(timeIntervalSince1970: (secs / 1800).rounded() * 1800)
            out.append(CoachTip(symbol: "cup.and.saucer.fill", color: .brown, title: "Koffein bis \(clock(bedtime.addingTimeInterval(-9 * 3600)))",
                                text: "Koffein wirkt 6–9 Stunden nach. Für \(clock(bedtime)) Schlafenszeit ist das die letzte Tasse."))
        }
        if let st = raw.steps[addDays(day, -1)], st < 7000 {
            out.append(CoachTip(symbol: "figure.walk", color: .green, title: "10 Minuten gehen nach dem Essen",
                                text: "Senkt den Blutzucker-Anstieg und hilft beim Fettabbau. Gestern \(Int(st).formatted(.number.locale(Locale(identifier: "de_DE")))) Schritte, gut sind 8.000 und mehr."))
        }
        if let rv = t.recovery.value, rv < 34 {
            out.append(CoachTip(symbol: "wind", color: .teal, title: "Langsam atmen",
                                text: "5 Minuten ruhig atmen (4 s ein, 6 s aus) aktiviert den Ruhenerv und hebt die HRV kurzfristig."))
        }
        if let tg = t.strainTarget, let rv = t.recovery.value, rv >= 67 {
            out.append(CoachTip(symbol: "flame.fill", color: .orange, title: "Belastung nach Erholung",
                                text: "Gut erholt verträgst du mehr. Heute sind \(tg.lowerBound)–\(tg.upperBound) % Belastung ein gutes Ziel."))
        }
        if out.count < 2 {
            out.append(CoachTip(symbol: "sun.horizon.fill", color: .yellow, title: "Morgenlicht",
                                text: "10 Minuten Tageslicht kurz nach dem Aufstehen stellen die innere Uhr und machen abends früher müde."))
        }
        return Array(out.prefix(4))
    }
}
