import CoreLocation
import MapKit
import SwiftUI
import UIKit
import UserNotifications

// MARK: - Deine Orte: Studio erkennen und auf Home fragen (Jonas 2026-12-20, Variante A „Frage als Moment“)
// Bisher ließ sich das Studio nur versteckt in den Einstellungen merken, deshalb kam die Studio-Mitteilung nie.
// Jetzt fragt Home selbst, aber nur wenn es wirklich nach Studio aussieht:
// - nicht zu Hause (mehr als 300 m weg) UND Apple Karten kennt ein Fitnessstudio in höchstens 80 m, oder ein Training läuft
// - höchstens einmal am Tag, nie zwischen 22 und 6 Uhr
// - „Nein“ an einem Ort: dort nie wieder (200 m). Zweimal unbeantwortet: 14 Tage Ruhe
// - bis zu 3 Studios (zweites Studio, Urlaub)
// Zuhause lernt celado selbst: wo die App spät abends und früh morgens (22 bis 7 Uhr) an mindestens 3 Tagen geöffnet wird, oder „Hier wohne ich“.
// Datenschutz: alle Orte nur in UserDefaults auf dem iPhone, nie in Supabase. Für den Studionamen fragt das iPhone
// Apple Karten nach Orten in der Nähe (ohne Konto), zu Hause wird nie gesucht.
// Erlaubnis gestaffelt: erst „Beim Verwenden“ nach einem Tipp, „Immer“ erst beim zweiten Besuch im gemerkten Studio.

struct SavedStudio: Codable, Identifiable, Equatable {
    var id: String
    var lat: Double
    var lon: Double
    var name: String
    var since: Double
    var visits: Int
    var lastVisit: String

    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

// Was Home gerade fragen möchte
enum PlaceAsk: Equatable {
    case permission          // Standort nie erlaubt: einmalige Bitte an einem Trainingstag
    case studio(String?)     // Name aus Apple Karten; nil = unbekannt (Training läuft gerade)
    case always(String)      // gemerktes Studio, zweiter Besuch: Mitteilung beim Ankommen anbieten
}

@MainActor
final class NowStudio: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = NowStudio()

    @Published private(set) var studios: [SavedStudio]
    @Published private(set) var inside: Bool
    @Published private(set) var insideName: String?
    @Published private(set) var auth: CLAuthorizationStatus = .notDetermined
    @Published private(set) var busy = false          // Ort wird gerade bestimmt
    @Published private(set) var ask: PlaceAsk?
    @Published private(set) var home: CLLocationCoordinate2D?
    @Published private(set) var homeBusy = false       // Zuhause wird gerade bestimmt (Animation in „Deine Orte“)
    @Published private(set) var homeFailed = false
    @Published private(set) var homeJustSaved = false  // kurz „Gemerkt“ auf der Karte
    var hasHome: Bool { home != nil }
    @Published var askOn: Bool { didSet { d.set(askOn, forKey: K.askOn); if !askOn { ask = nil } } }

    var saved: Bool { !studios.isEmpty }
    // Studio und Zuhause am selben Ort gemerkt (KI-Tester 2026-12-28)
    var atHome: SavedStudio? { homeLocation.flatMap { h in studios.first { $0.location.distance(from: h) <= Self.homeRadius } } }
    var canAddStudio: Bool { studios.count < Self.maxStudios }

    private enum Purpose { case none, check, saveStudio, saveHome }
    private enum K {
        static let studios = "glowrep.places.studios"
        static let legacy = "glowrep.now.studio"           // früher: ein Ort [Breite, Länge]
        static let inside = "glowrep.now.inStudio"         // Zeitpunkt des Betretens
        static let insideName = "glowrep.places.insideName"
        static let home = "glowrep.places.home"            // [Breite, Länge]
        static let votes = "glowrep.places.votes"          // Raster-Zelle -> Tage (nur bis Zuhause erkannt ist)
        static let no = "glowrep.places.no"                // Orte mit „Nein“: [[Breite, Länge]]
        static let answered = "glowrep.places.answered"    // Tag der letzten Antwort
        static let open = "glowrep.places.open"            // Tag, an dem die Frage offen blieb
        static let skips = "glowrep.places.skips"
        static let quiet = "glowrep.places.quiet"          // Ruhe bis (Zeitstempel)
        static let askOn = "glowrep.places.askOn"
        static let permDays = "glowrep.places.permDays"    // Tage, an denen die Standort-Bitte kam
        static let permDone = "glowrep.places.permDone"
        static let always = "glowrep.places.alwaysAsked"
    }
    private static let legacyRegion = "celado.studio"
    private static let regionPrefix = "celado.studio."
    private static let maxStudios = 3
    private static let studioRadius: Double = 150     // iOS meldet kleinere Kreise oft gar nicht
    private static let homeRadius: Double = 300
    private static let noRadius: Double = 200
    private static let gymReach: Double = 80

    private let d = UserDefaults.standard
    private let manager = CLLocationManager()
    private var purpose: Purpose = .none
    private var pendingName: String?
    private var pendingCoord: CLLocationCoordinate2D?
    private var lastLoc: CLLocation?
    private var lastCheck: Date?
    private var running = false
    private var candidate: CLLocationCoordinate2D?    // Studio aus Apple Karten, nach dem Home gerade fragt

    private override init() {
        let d = UserDefaults.standard
        studios = (d.data(forKey: K.studios)).flatMap { try? JSONDecoder().decode([SavedStudio].self, from: $0) } ?? []
        let ts = d.double(forKey: K.inside)
        let isInside = ts > 0 && Date().timeIntervalSince1970 - ts < 3 * 3600   // vor super.init nicht self lesen
        inside = isInside
        insideName = isInside ? d.string(forKey: K.insideName) : nil
        if let a = d.array(forKey: K.home) as? [Double], a.count == 2 {
            home = CLLocationCoordinate2D(latitude: a[0], longitude: a[1])
        }
        askOn = d.object(forKey: K.askOn) as? Bool ?? true
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        auth = manager.authorizationStatus
        // Früher gab es genau einen Ort ohne Namen
        if studios.isEmpty, let a = d.array(forKey: K.legacy) as? [Double], a.count == 2 {
            studios = [SavedStudio(id: UUID().uuidString, lat: a[0], lon: a[1], name: "Dein Studio",
                                   since: Date().timeIntervalSince1970, visits: 1, lastVisit: "")]
            store()
            d.removeObject(forKey: K.legacy)
        }
    }

    // MARK: Start und Prüfen

    // Früh beim App-Start (AppDelegate): iOS weckt die App beim Betreten eines Studios im Hintergrund
    func start() {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        syncRegions()
        for r in manager.monitoredRegions where r.identifier.hasPrefix(Self.regionPrefix) { manager.requestState(for: r) }
    }

    // Beim Öffnen von Home: einmal den Ort bestimmen (höchstens alle 10 Minuten)
    func check(planned: Bool, running: Bool, trained: Bool) {
        self.running = running
        // Erst trainieren, dann nach Orten fragen: am ersten Tag stand die Frage vor dem Training (Test neuer Nutzer 2026-12-26)
        guard trained || !studios.isEmpty else { ask = nil; return }
        auth = manager.authorizationStatus
        switch auth {
        case .notDetermined:
            ask = permissionAsk(planned: planned) ? .permission : nil
        case .authorizedWhenInUse, .authorizedAlways:
            if case .permission? = ask { ask = nil }
            guard purpose == .none else { return }
            if let t = lastCheck, Date().timeIntervalSince(t) < 600, !running { return }
            lastCheck = Date()
            purpose = .check
            manager.requestLocation()
        default:
            ask = nil
        }
    }

    // Die Standort-Bitte kommt nur an Trainingstagen tagsüber, höchstens an zwei Tagen, und nie wieder nach einer Antwort
    private func permissionAsk(planned: Bool) -> Bool {
        guard askOn, studios.isEmpty, planned, !d.bool(forKey: K.permDone) else { return false }
        let h = Calendar.current.component(.hour, from: Date())
        guard (6..<21).contains(h) else { return false }
        let today = GlowrepShared.day(Date())
        if d.string(forKey: K.answered) == today { return false }   // „Nicht jetzt“: heute nicht noch einmal
        var days = d.stringArray(forKey: K.permDays) ?? []
        if !days.contains(today) {
            if days.count >= 2 { d.set(true, forKey: K.permDone); return false }
            days.append(today)
            d.set(days, forKey: K.permDays)
        }
        return true
    }

    private func evaluate(_ loc: CLLocation) async {
        lastLoc = loc
        guard manager.accuracyAuthorization == .fullAccuracy, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy < 200 else {
            ask = nil; return
        }
        let h = Calendar.current.component(.hour, from: Date())
        // Im gemerkten Studio? (klappt auch ohne „Immer“, sobald die App offen ist)
        if let i = studios.firstIndex(where: { $0.location.distance(from: loc) <= Self.studioRadius }) {
            let today = GlowrepShared.day(Date())
            if studios[i].lastVisit != today {
                studios[i].visits += 1
                studios[i].lastVisit = today
                store()
            }
            if !inside { setInside(true, name: studios[i].name) }
            if studios[i].visits >= 2, auth != .authorizedAlways, !d.bool(forKey: K.always), askOn {
                ask = .always(studios[i].name)
            } else if case .always? = ask { } else { ask = nil }
            return
        }
        if inside, studios.allSatisfy({ $0.location.distance(from: loc) > Self.homeRadius }) { setInside(false) }
        if h >= 22 || h < 7 { learnHome(loc) }
        guard canAsk(at: loc, hour: h) else {
            if case .always? = ask { } else { ask = nil }
            return
        }
        if let gym = await Self.nearbyGym(loc) {
            candidate = gym.1
            show(.studio(gym.0))
        } else if running {
            candidate = nil
            show(.studio(nil))
        } else {
            ask = nil
        }
    }

    private func canAsk(at loc: CLLocation, hour: Int) -> Bool {
        guard askOn, canAddStudio, (6..<22).contains(hour) else { return false }
        let today = GlowrepShared.day(Date())
        if d.string(forKey: K.answered) == today { return false }
        if d.double(forKey: K.quiet) > Date().timeIntervalSince1970 { return false }
        if let home = homeLocation, home.distance(from: loc) <= Self.homeRadius { return false }
        if noPlaces.contains(where: { $0.distance(from: loc) <= Self.noRadius }) { return false }
        return true
    }

    // Zeigen zählt mit: bleibt die Frage an zwei Tagen hintereinander offen, ist 14 Tage Ruhe
    private func show(_ a: PlaceAsk) {
        let today = GlowrepShared.day(Date())
        if let open = d.string(forKey: K.open), open != today {
            let skips = d.integer(forKey: K.skips) + 1
            if skips >= 2 {
                d.set(Date().addingTimeInterval(14 * 86400).timeIntervalSince1970, forKey: K.quiet)
                d.set(0, forKey: K.skips)
                d.removeObject(forKey: K.open)
                ask = nil
                return
            }
            d.set(skips, forKey: K.skips)
        }
        d.set(today, forKey: K.open)
        ask = a
    }

    private func answered() {
        d.set(GlowrepShared.day(Date()), forKey: K.answered)
        d.removeObject(forKey: K.open)
        d.set(0, forKey: K.skips)
        withAnimation(GlowMotion.swap) { ask = nil }
    }

    // MARK: Antworten auf Home

    // „Ja, Studio merken“ / „Ja, Standort erlauben“ / „Ja, beim Ankommen melden“
    func answerYes() {
        switch ask {
        case .permission?:
            d.set(true, forKey: K.permDone)
            withAnimation(GlowMotion.swap) { ask = nil }
            manager.requestWhenInUseAuthorization()
        case .studio(let name)?:
            answered()
            if let c = candidate {
                save(c, name: name ?? "Dein Studio")
            } else if let l = lastLoc, Date().timeIntervalSince(l.timestamp) < 300 {
                save(l.coordinate, name: name)
            } else {
                remember()
            }
        case .always?:
            d.set(true, forKey: K.always)
            withAnimation(GlowMotion.swap) { ask = nil }
            enableArrival()
        case nil:
            remember()
        }
    }

    // „Nein“ / „Ich trainiere zu Hause“ / „Nur wenn ich die App öffne“
    func answerNo() {
        switch ask {
        case .permission?:
            d.set(true, forKey: K.permDone)
            askOn = false
        case .studio?:
            if let l = lastLoc {
                var list = d.array(forKey: K.no) as? [[Double]] ?? []
                list.append([l.coordinate.latitude, l.coordinate.longitude])
                d.set(Array(list.suffix(20)), forKey: K.no)
            }
            answered()
        case .always?:
            d.set(true, forKey: K.always)
        case nil:
            break
        }
        withAnimation(GlowMotion.swap) { ask = nil }
    }

    // „Nicht jetzt“ auf die Standort-Bitte: heute Ruhe, am nächsten Trainingstag höchstens noch einmal
    func later() {
        d.set(GlowrepShared.day(Date()), forKey: K.answered)
        withAnimation(GlowMotion.swap) { ask = nil }
    }

    // „Hier wohne ich“
    func answerHome() {
        if let l = lastLoc { setHome(l.coordinate) }
        answered()
    }

    // „Nicht im Studio“ auf dem Studio-Moment
    func leave() { setInside(false) }

    // MARK: Einstellungen

    // „Ich bin im Studio: Ort merken“ (Einstellungen oder laufendes Training)
    func remember() {
        locate(.saveStudio)
    }

    func rememberHome() {
        homeFailed = false
        homeJustSaved = false
        homeStarted = Date()
        withAnimation(GlowMotion.swap) { homeBusy = true }
        locate(.saveHome)
    }

    // Die Animation soll sichtbar sein, auch wenn der Ort sofort da ist (mindestens 1,6 s)
    private var homeStarted = Date()
    private func finishHome(_ c: CLLocationCoordinate2D?) {
        let wait = max(0, 1.6 - Date().timeIntervalSince(homeStarted))
        Task {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            withAnimation(GlowMotion.card) {
                if let c { self.setHome(c); self.homeJustSaved = true } else { self.homeFailed = true }
                self.homeBusy = false
            }
            guard c != nil else { return }
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation(GlowMotion.swap) { self.homeJustSaved = false }
        }
    }

    // Das Studio, dessen Geräte gerade zählen: wo du bist, sonst das zuletzt besuchte
    var activeID: String {
        if inside, let here = studios.first(where: { $0.name == insideName }) { return here.id }
        return studios.max { ($0.lastVisit, $0.since) < ($1.lastVisit, $1.since) }?.id ?? ""
    }

    func rename(_ s: SavedStudio, _ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !n.isEmpty, let i = studios.firstIndex(where: { $0.id == s.id }) else { return }
        let was: Bool = insideName == s.name
        studios[i].name = n
        store()
        if inside, was { insideName = n; d.set(n, forKey: K.insideName) }
    }

    func forget(_ s: SavedStudio) {
        for r in manager.monitoredRegions where r.identifier == Self.regionPrefix + s.id { manager.stopMonitoring(for: r) }
        studios.removeAll { $0.id == s.id }
        store()
        if insideName == s.name { setInside(false) }
    }

    func forgetHome() {
        d.removeObject(forKey: K.home)
        d.removeObject(forKey: K.votes)
        home = nil
        homeJustSaved = false
    }

    // „Alle Orte löschen“: Studios, Zuhause, abgelehnte Orte, Zähler
    func forgetAll() {
        for r in manager.monitoredRegions where r.identifier.hasPrefix(Self.regionPrefix) || r.identifier == Self.legacyRegion {
            manager.stopMonitoring(for: r)
        }
        studios = []
        store()
        forgetHome()
        for k in [K.no, K.answered, K.open, K.skips, K.quiet, K.insideName, K.legacy] { d.removeObject(forKey: k) }
        setInside(false)
        ask = nil
    }

    // Mitteilung beim Ankommen: braucht „Immer“. Wurde schon einmal gefragt, entscheidet nur noch die Einstellungen-App.
    func enableArrival() {
        d.set(true, forKey: K.always)
        if manager.authorizationStatus == .authorizedWhenInUse && !d.bool(forKey: "glowrep.places.alwaysRequested") {
            d.set(true, forKey: "glowrep.places.alwaysRequested")
            manager.requestAlwaysAuthorization()
        } else if manager.authorizationStatus != .authorizedAlways {
            openSettings()
        }
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
    }

    func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    var homeLocation: CLLocation? {
        guard let a = d.array(forKey: K.home) as? [Double], a.count == 2 else { return nil }
        return CLLocation(latitude: a[0], longitude: a[1])
    }

    // MARK: Intern

    private func locate(_ p: Purpose) {
        purpose = p; busy = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default:
            purpose = .none; busy = false
            if p == .saveHome { homeBusy = false }
            openSettings()
        }
    }

    private var noPlaces: [CLLocation] {
        (d.array(forKey: K.no) as? [[Double]] ?? []).compactMap { $0.count == 2 ? CLLocation(latitude: $0[0], longitude: $0[1]) : nil }
    }

    // Zuhause lernen: Raster von etwa 200 m, gezählt werden nur Tage. Ist Zuhause erkannt, wird die Zählung gelöscht.
    private func learnHome(_ loc: CLLocation) {
        guard !hasHome else { return }
        let step = 0.002
        let la = (loc.coordinate.latitude / step).rounded(), lo = (loc.coordinate.longitude / step).rounded()
        let cell = "\(Int(la)),\(Int(lo))"
        var votes = d.dictionary(forKey: K.votes) as? [String: [String]] ?? [:]
        let today = GlowrepShared.day(Date())
        var days = votes[cell] ?? []
        if !days.contains(today) { days = Array((days + [today]).suffix(14)) }
        votes[cell] = days
        if days.count >= 3 {
            setHome(CLLocationCoordinate2D(latitude: la * step, longitude: lo * step))
            return
        }
        if votes.count > 30, let drop = votes.min(by: { $0.value.count < $1.value.count })?.key { votes[drop] = nil }
        d.set(votes, forKey: K.votes)
    }

    private func setHome(_ c: CLLocationCoordinate2D) {
        d.set([c.latitude, c.longitude], forKey: K.home)
        d.removeObject(forKey: K.votes)
        home = c
    }

    private func setInside(_ on: Bool, name: String? = nil) {
        inside = on
        insideName = on ? name : nil
        if on {
            d.set(Date().timeIntervalSince1970, forKey: K.inside)
            if let name { d.set(name, forKey: K.insideName) }
            NowNotes.arrived()
        } else {
            d.removeObject(forKey: K.inside)
            d.removeObject(forKey: K.insideName)
        }
    }

    private func store() {
        if let data = try? JSONEncoder().encode(studios) { d.set(data, forKey: K.studios) }
    }

    private func save(_ c: CLLocationCoordinate2D, name: String?) {
        purpose = .none; busy = false
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        let today = GlowrepShared.day(Date())
        var s: SavedStudio
        if let i = studios.firstIndex(where: { $0.location.distance(from: here) <= Self.studioRadius }) {
            studios[i].lat = c.latitude; studios[i].lon = c.longitude
            if let name { studios[i].name = name }
            s = studios[i]
        } else {
            guard canAddStudio else { return }
            s = SavedStudio(id: UUID().uuidString, lat: c.latitude, lon: c.longitude, name: name ?? "Dein Studio",
                            since: Date().timeIntervalSince1970, visits: 1, lastVisit: today)
            studios.append(s)
        }
        store()
        syncRegions()
        setInside(true, name: s.name)
        // Ohne Namen: Apple Karten nach dem Studio an dieser Stelle fragen
        if name == nil {
            let id = s.id
            Task {
                guard let gym = await Self.nearbyGym(here) else { return }
                if let i = self.studios.firstIndex(where: { $0.id == id }) {
                    self.studios[i].name = gym.0
                    self.store()
                    if self.inside { self.insideName = gym.0; self.d.set(gym.0, forKey: K.insideName) }
                }
            }
        }
    }

    private func syncRegions() {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let want = Set(studios.map { Self.regionPrefix + $0.id })
        for r in manager.monitoredRegions where (r.identifier.hasPrefix(Self.regionPrefix) && !want.contains(r.identifier)) || r.identifier == Self.legacyRegion {
            manager.stopMonitoring(for: r)
        }
        let have = Set(manager.monitoredRegions.map(\.identifier))
        for s in studios where !have.contains(Self.regionPrefix + s.id) {
            let r = CLCircularRegion(center: CLLocationCoordinate2D(latitude: s.lat, longitude: s.lon),
                                     radius: Self.studioRadius, identifier: Self.regionPrefix + s.id)
            r.notifyOnEntry = true
            r.notifyOnExit = true
            manager.startMonitoring(for: r)
        }
    }

    // Apple Karten: nächstes Fitnessstudio in Reichweite (Name, Mitte des Gebäudes)
    private static func nearbyGym(_ loc: CLLocation) async -> (String, CLLocationCoordinate2D)? {
        let req = MKLocalPointsOfInterestRequest(center: loc.coordinate, radius: 200)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.fitnessCenter])
        guard let res = try? await MKLocalSearch(request: req).start() else { return nil }
        let reach = gymReach + min(max(loc.horizontalAccuracy, 0), 60)
        var best: (String, CLLocationCoordinate2D, Double)?
        for item in res.mapItems {
            let p = item.placemark.coordinate
            let dist = loc.distance(from: CLLocation(latitude: p.latitude, longitude: p.longitude))
            guard dist <= reach, let n = item.name, !n.isEmpty else { continue }
            if best == nil || dist < best!.2 { best = (n, p, dist) }
        }
        return best.map { ($0.0, $0.1) }
    }

    private func studio(for region: CLRegion) -> SavedStudio? {
        studios.first { Self.regionPrefix + $0.id == region.identifier }
    }

    private func entered(_ s: SavedStudio) {
        let was = inside
        setInside(true, name: s.name)
        guard !was, UIApplication.shared.applicationState != .active,
              let p = d.dictionary(forKey: NowState.planKey),
              p["day"] as? String == GlowrepShared.day(Date()), let title = p["title"] as? String,
              (p["started"] as? Bool) != true else { return }
        let c = UNMutableNotificationContent()
        c.title = "Du bist im Studio"
        c.body = "\(title) ist bereit. Tippe, um zu starten."
        c.userInfo = ["target": "studio"]
        QuietHours.soften(c, at: Date())
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "glowrep.studio", content: c, trigger: nil))
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let st = m.authorizationStatus
        Task { @MainActor in
            let first = self.auth == .notDetermined
            self.auth = st
            let ok = st == .authorizedWhenInUse || st == .authorizedAlways
            if ok, self.purpose != .none { self.manager.requestLocation() }
            else if st == .denied || st == .restricted { self.purpose = .none; self.busy = false; self.homeBusy = false; self.ask = nil }
            else if ok, first {
                // Gerade erlaubt: gleich einmal schauen (vielleicht ist man schon im Studio)
                if case .permission? = self.ask { self.ask = nil }
                self.purpose = .check
                self.lastCheck = Date()
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        Task { @MainActor in
            switch self.purpose {
            case .saveStudio: self.lastLoc = loc; self.save(loc.coordinate, name: nil)
            case .saveHome: self.lastLoc = loc; self.purpose = .none; self.busy = false; self.finishHome(loc.coordinate)
            case .check: self.purpose = .none; await self.evaluate(loc)
            case .none: break
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            let wasHome = self.purpose == .saveHome
            self.purpose = .none; self.busy = false
            if wasHome { self.finishHome(nil) }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in if let s = self.studio(for: region) { self.entered(s) } }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in if self.studio(for: region) != nil { self.setInside(false) } }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        Task { @MainActor in
            guard let s = self.studio(for: region) else { return }
            if state == .inside { if !self.inside { self.setInside(true, name: s.name) } }
            else if state == .outside, self.insideName == s.name { self.setInside(false) }
        }
    }
}

// MARK: - Seite „Deine Orte“

struct PlacesSettings: View {
    @ObservedObject private var studio = NowStudio.shared
    @State private var confirmAll = false
    @State private var renaming: SavedStudio?
    @State private var forgetting: SavedStudio?
    @State private var newName = ""

    private static let since: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.setLocalizedDateFormatFromTemplate("d. MMM")
        return f
    }()

    // Beim Bestimmen und kurz danach zeigt die Karte „Zuhause“ den Ablauf, sonst reicht eine Zeile
    private var homeKnown: Bool { studio.hasHome && !studio.homeBusy && !studio.homeJustSaved }
    private var locationOff: Bool { studio.auth == .denied || studio.auth == .restricted }

    private var fact: String {
        studio.studios.isEmpty ? "Noch kein Studio gemerkt." : "Im Studio startet celado mit dir."
    }
    private var meaning: String {
        if locationOff { return "Der Standort ist aus. Erlaube ihn, dann erkennt celado dein Studio." }
        return studio.studios.isEmpty ? "Bist du dort, fragt Home einmal, ob es deins ist." : "Zuhause fragt es dich nie danach."
    }

    var body: some View {
        SettingsPage {
            PageSay(fact: fact, meaning: meaning)
            if locationOff {
                Button("iPhone-Einstellungen öffnen") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .buttonStyle(NowPrimaryStyle()).padding(.bottom, 6)
            }
            if !studio.studios.isEmpty || homeKnown {
                PlacesMap(studios: studio.studios, home: homeKnown ? studio.home : nil)
            }
            if !studio.studios.isEmpty {
                RowCard(studio.studios) { s in
                    LineRow(title: s.name, sub: sub(s), symbol: "dumbbell") {
                        Menu {
                            Button("Umbenennen") { newName = s.name; renaming = s }
                            Button("Studio vergessen", role: .destructive) { forgetting = s }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(Glow.sub).frame(width: 44, height: 44).contentShape(Rectangle()).menuName("\(s.name) bearbeiten")
                        }
                    }
                }
                .alert("Wie heißt dein Studio?", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { s in
                    TextField("Name", text: $newName)
                    Button("Sichern") { studio.rename(s, newName) }
                    Button("Abbrechen", role: .cancel) {}
                }
                .confirmationDialog("Studio vergessen?", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), titleVisibility: .visible, presenting: forgetting) { s in
                    Button("\(s.name) vergessen", role: .destructive) { withAnimation(GlowMotion.swap) { studio.forget(s) } }
                    DialogCancel()
                }
            }
            if studio.canAddStudio, !locationOff {
                Button(studio.busy && !studio.homeBusy ? "Ort wird bestimmt" : "Ich bin gerade im Studio") { studio.remember() }
                    .buttonStyle(SoftButtonStyle()).disabled(studio.busy)
            }
            if homeKnown {
                LineCard {
                    LineRow(title: "Zuhause", sub: "Hier fragt celado nie nach dem Studio", symbol: "house") {
                        Menu {
                            Button("Hier neu merken") { studio.rememberHome() }
                            Button("Zuhause vergessen", role: .destructive) { withAnimation(GlowMotion.swap) { studio.forgetHome() } }
                        } label: {
                            Image(systemName: "ellipsis").foregroundStyle(Glow.sub).frame(width: 44, height: 44).contentShape(Rectangle()).menuName("Zuhause bearbeiten")
                        }
                    }
                }
            } else {
                HomeSectionTitle(text: "Zuhause").padding(.top, 8)
                HomePlaceCard(studio: studio)
            }
            if homeKnown, let s = studio.atHome {
                NoteTile(title: "\(s.name) liegt bei dir zuhause", text: "Trainierst du zuhause, passt das so. Sonst vergiss einen der beiden Orte, dann erkennt celado dein Studio wieder.")
            }
            LineCard {
                SwitchRow(title: "Fragen, wenn du ankommst", sub: "Home fragt im Studio, ob du trainierst", on: $studio.askOn)
                RowLine()
                if studio.studios.count < 2 {
                    PageRow(title: "Geräte in deinem Studio", sub: "Was es gibt und was fehlt", symbol: "dumbbell") { StudioGearPage(studio: studio.studios.first) }
                } else {
                    ForEach(studio.studios) { s in
                        if s.id != studio.studios.first?.id { RowLine() }
                        PageRow(title: "Geräte: \(s.name)", sub: "Was es gibt und was fehlt", symbol: "dumbbell") { StudioGearPage(studio: s) }
                    }
                }
                RowLine()
                if studio.auth == .authorizedAlways {
                    LineRow(title: "Beim Ankommen melden", sub: "Auch wenn celado geschlossen ist") { Text("An").foregroundStyle(Glow.sub) }
                } else {
                    OpenRow(title: "Beim Ankommen melden", sub: studio.studios.isEmpty ? "Erst ein Studio merken" : "Braucht den Standort „Immer“") { studio.enableArrival() }
                        .disabled(studio.studios.isEmpty)
                }
            }
            .padding(.top, 6)
            SmallPrint("Orte bleiben auf diesem iPhone. Für den Namen des Studios fragt es Apple Karten nach Orten in der Nähe.")
            if !studio.studios.isEmpty || studio.hasHome {
                Button("Alle Orte löschen") { confirmAll = true }.buttonStyle(DangerButtonStyle()).padding(.top, 10)
            }
        }
        .confirmationDialog("Alle Orte löschen?", isPresented: $confirmAll, titleVisibility: .visible) {
            Button("Alle Orte löschen", role: .destructive) { studio.forgetAll() }
            DialogCancel()
        } message: {
            Text("Studios und Zuhause werden von diesem iPhone entfernt.")
        }
    }

    private func sub(_ s: SavedStudio) -> String {
        let d = Self.since.string(from: Date(timeIntervalSince1970: s.since))
        return "Seit \(d), \(s.visits) \(s.visits == 1 ? "Besuch" : "Besuche")"
    }
}

// MARK: - Zuhause in „Deine Orte“ (Jonas 2026-12-20): Animation beim Bestimmen, Karte mit Haus, klare Knöpfe

struct HomePlaceCard: View {
    @ObservedObject var studio: NowStudio
    @State private var confirmForget = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if studio.homeBusy {
                    HomeLocating().transition(.opacity)
                } else if let c = studio.home {
                    HomeMap(coordinate: c, justSaved: studio.homeJustSaved)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    HomeEmpty(failed: studio.homeFailed).transition(.opacity)
                }
            }
            .frame(height: 170)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                        .contentTransition(.opacity)
                    Text(sub).font(.footnote).foregroundStyle(Glow.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { studio.rememberHome() } label: {
                    Text(studio.hasHome ? "Hier neu merken" : "Ich bin gerade zu Hause")
                }
                .buttonStyle(SoftButtonStyle())
                .disabled(studio.homeBusy || studio.busy)
                if studio.hasHome {
                    Button("Zuhause vergessen") { confirmForget = true }
                        .buttonStyle(PlainLinkStyle())
                        .disabled(studio.homeBusy)
                }
            }
            .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 10)
        }
        .modifier(TileBack(inset: 6))
        .animation(GlowMotion.card, value: studio.homeBusy)
        .animation(GlowMotion.card, value: studio.hasHome)
        .confirmationDialog("Zuhause vergessen?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Zuhause vergessen", role: .destructive) { withAnimation(GlowMotion.swap) { studio.forgetHome() } }
            DialogCancel()
        } message: {
            Text("celado lernt es danach wieder von selbst.")
        }
    }

    private var title: String {
        if studio.homeBusy { return "Standort wird bestimmt" }
        if studio.homeJustSaved { return "Zuhause gemerkt" }
        if studio.hasHome { return "Dein Zuhause" }
        return studio.homeFailed ? "Standort nicht gefunden" : "Noch nicht erkannt"
    }

    private var sub: String {
        if studio.homeBusy { return "Bleib kurz, wo du bist." }
        if studio.hasHome { return "Hier fragt celado nie nach dem Studio." }
        if studio.homeFailed { return "Versuch es am Fenster oder draußen noch einmal." }
        return "Bist du gerade zu Hause? Dann merk dir den Ort jetzt."
    }
}

// Karte mit Haus-Markierung, nicht verschiebbar
struct HomeMap: View {
    let coordinate: CLLocationCoordinate2D
    var justSaved = false
    @State private var pop = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 450, longitudinalMeters: 450)),
            interactionModes: []) {
            Annotation("Zuhause", coordinate: coordinate, anchor: .center) {
                ZStack {
                    Circle().fill(Glow.ink.opacity(0.18)).frame(width: 64, height: 64)
                        .scaleEffect(pop ? 1 : 0.4).opacity(pop ? 1 : 0)
                    Image(systemName: "house.fill").symbolA11y("house.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Glow.onInk)
                        .frame(width: 40, height: 40)
                        .background(Glow.ink, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2.5))
                        .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
                        .scaleEffect(pop ? 1 : 0.6)
                }
            }
            .annotationTitles(.hidden)   // MapContent-Modifier: gehört an die Markierung, nicht an die Karte
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .id("\(coordinate.latitude),\(coordinate.longitude)")
        .overlay(alignment: .topLeading) {
            if justSaved {
                Label("Gemerkt", systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(10)
                    .transition(still ? AnyTransition.opacity : AnyTransition.opacity.combined(with: .move(edge: .top)))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Karte mit deinem Zuhause")
        .onAppear {
            if still { pop = true } else { withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.15)) { pop = true } }
        }
    }
}

// Während der Standort bestimmt wird: Wellen um den Standort-Punkt
struct HomeLocating: View {
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            HomeTile.tray
            if still {
                Image(systemName: "location.fill").symbolA11y("location.fill")
                    .font(.system(size: 22, weight: .semibold)).foregroundStyle(Glow.onInk)
                    .frame(width: 48, height: 48).background(Glow.ink, in: Circle())
            } else {
                TimelineView(.animation) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    ZStack {
                        ForEach(0..<3, id: \.self) { i in
                            let ph = (t / 2.1 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                            Circle().stroke(Glow.ink.opacity(0.5 * (1 - ph)), lineWidth: 2)
                                .frame(width: 48 + 130 * ph, height: 48 + 130 * ph)
                        }
                        Image(systemName: "location.fill").symbolA11y("location.fill")
                            .font(.system(size: 22, weight: .semibold)).foregroundStyle(Glow.onInk)
                            .frame(width: 48, height: 48).background(Glow.ink, in: Circle())
                            .scaleEffect(1 + 0.05 * sin(t * 3))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Standort wird bestimmt")
    }
}

// Noch kein Zuhause: ruhiges Haus-Symbol
struct HomeEmpty: View {
    var failed = false
    var body: some View {
        ZStack {
            HomeTile.tray
            Image(systemName: failed ? "location.slash.fill" : "house")
                .symbolA11y(failed ? "location.slash.fill" : "house")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Glow.sub)
        }
        .accessibilityHidden(true)
    }
}
