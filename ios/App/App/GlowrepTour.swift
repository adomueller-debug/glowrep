import SwiftUI

// MARK: - Kraftplan passt sich an Touren an (Jonas 2026-12-24)
// Touren, Läufe usw. aus Apple Health zählen in die Muskel-Erholung. Passt das heutige Training nicht dazu, schlägt Home
// einen Tausch oder ein leichteres Training vor. „Plan anpassen lassen“ fragt nach dem Grund und ordnet dann 7 Tage.
// Rechnen und Entscheiden: window.GW_ENDUR in index.html. Spec: docs/superpowers/specs/2026-12-24-touren-kraftplan-design.md

struct TourHint: Equatable {
    var swap = false
    var lead = "", rest = "", button = "", ease = "", until = ""
    var ids: [String] = []
    var hand: [HandUnit] = []       // von Hand abgehakt, ohne Eintrag in Apple Health

    var altTitle = "", altSub = ""      // „Oberkörper statt Beine“ am Tag vor dem Spiel

    struct HandUnit: Equatable { var name = "", sub = "" }

    init?(_ o: [String: Any]?) {
        guard let o, let l = o["lead"] as? String else { return nil }
        swap = o["mode"] as? String == "swap"
        lead = l
        rest = o["rest"] as? String ?? ""
        button = o["btn"] as? String ?? ""
        ease = o["ease"] as? String ?? "Leichter"
        until = o["until"] as? String ?? ""
        ids = o["ids"] as? [String] ?? []
        if let a = o["alt"] as? [String: Any] { altTitle = a["t"] as? String ?? ""; altSub = a["sub"] as? String ?? "" }
        for h in o["hand"] as? [[String: Any]] ?? [] {
            hand.append(HandUnit(name: h["n"] as? String ?? "", sub: h["sub"] as? String ?? ""))
        }
    }
}

// „War locker“: diese Einheiten zählen nur halb. Nur die Kennung, nur auf dem iPhone.
enum TourEasy {
    private static let key = "celado.tour.easy"
    static var ids: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    static func set(_ id: String, _ on: Bool) {
        var l = ids.filter { $0 != id }
        if on { l.append(id) }
        UserDefaults.standard.set(Array(l.suffix(50)), forKey: key)
    }
}

@MainActor
enum TourBridge {
    // Übergibt die Einheiten der letzten 4 Tage an die Rechnung (dort nur im Speicher, nie im Profil)
    static func push(_ engine: GlowrepEngine) async {
        let times = await engine.json("window.GW_SPORT?GW_SPORT.own():[]") as? [[Any]] ?? []
        SportStore.shared.setOwn(times.compactMap { t in
            guard t.count == 2, let a = (t[0] as? NSNumber)?.doubleValue, let b = (t[1] as? NSNumber)?.doubleValue, b > a else { return nil }
            return DateInterval(start: Date(timeIntervalSince1970: a / 1000), end: Date(timeIntervalSince1970: b / 1000))
        })
        let raw = GlowrepCoach.shared.raw, easy = Set(TourEasy.ids)
        let list: [[String: Any]] = SportStore.shared.recent.filter { $0.end > Date().addingTimeInterval(-4 * 86400) }.map { s in
            var o: [String: Any] = ["id": s.id.uuidString, "sp": s.name == "Langlauf" ? "langlauf" : s.sport,
                                    "end": s.end.timeIntervalSince1970 * 1000, "min": s.minutes, "easy": easy.contains(s.id.uuidString)]
            if let raw, let l = CoachMath.sessionLoad(raw: raw, start: s.start, end: s.end) { o["load"] = l }
            return o
        }
        guard let d = try? JSONSerialization.data(withJSONObject: list), let json = String(data: d, encoding: .utf8) else { return }
        _ = await engine.json("GW_ENDUR.set(\(json))")
        _ = await engine.json("GW_ENDUR.sore(\(SoreStore.json))")
        await check(engine)
    }

    // Geplante Sportarten der letzten 7 Tage abhaken (GW_SPORT merkt sich nur den Haken, auf diesem iPhone)
    private static func check(_ engine: GlowrepEngine) async {
        let list: [[String: Any]] = SportStore.shared.recent.filter { $0.end > Date().addingTimeInterval(-7 * 86400) && $0.minutes >= 10 && $0.sport != "andere" }
            .map { ["id": $0.id.uuidString, "d": $0.day, "sp": $0.sport, "min": $0.minutes] }
        guard !list.isEmpty, let d = try? JSONSerialization.data(withJSONObject: list), let json = String(data: d, encoding: .utf8) else { return }
        _ = await engine.json("window.GW_SPORT?GW_SPORT.sync(\(json)):0")
    }
}

extension CoachMath {
    // Trainingsimpuls einer Einheit aus dem Minutenpuls. nil, wenn der Puls weniger als die Hälfte der Zeit abdeckt.
    static func sessionLoad(raw: CoachRaw, start: Date, end: Date) -> Double? {
        let minutes = end.timeIntervalSince(start) / 60
        guard minutes > 0 else { return nil }
        let days = Set([GlowrepShared.day(start), GlowrepShared.day(end)])
        let measured = days.reduce(0) { n, d in n + (raw.hrMinutes[d] ?? []).filter { $0.0 >= start && $0.0 < end }.count }
        guard Double(measured) >= minutes / 2 else { return nil }
        return days.reduce(0.0) { sum, d in
            sum + loadBits(raw: raw, day: d).filter { $0.zone <= 2 && $0.t >= start && $0.t < end }.reduce(0.0) { $0 + $1.trimp }
        }
    }
}

// MARK: - Knöpfe unter dem Vorschlag auf Home

struct TourActions: View {
    let hint: TourHint
    let run: (String) -> Void       // JS-Aufruf, danach lädt Home neu
    let plan: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(hint.swap ? hint.button : hint.ease) { run(hint.swap ? "GW_ENDUR.swap()" : "GW_ENDUR.ease()") }
                .buttonStyle(NowPrimaryStyle())
            if hint.swap {
                // Bei großer Schrift untereinander statt abgeschnitten
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { ease; keep }
                    VStack(spacing: 10) { ease; keep }
                }
            } else if hint.ids.isEmpty {
                Button("Wie geplant trainieren") { run("GW_ENDUR.skip()") }.buttonStyle(SoftButtonStyle())
            } else { keep }
            // Ohne Einheit als Grund gibt es für 7 Tage nichts zu ordnen, dafür ein anderes Training für heute
            if hint.ids.isEmpty { other } else { week }
        }
    }

    @ViewBuilder private var other: some View {
        if !hint.altTitle.isEmpty {
            Button { run("GW_ENDUR.other()") } label: {
                HStack(spacing: 13) {
                    Image(decorative: "geraet_bank").resizable().scaledToFit().padding(6)
                        .frame(width: 54, height: 54)
                        .background(HomeTile.tray, in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                        .accessibilityHidden(true)
                    LineRow(title: hint.altTitle, sub: hint.altSub, chevron: true)
                }
                .modifier(TileBack())
            }
            .buttonStyle(TilePress())
        }
    }

    private var week: some View {
        Button(action: plan) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(Glow.ink)
                    .frame(width: 34, height: 34).background(HomeTile.button, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan anpassen lassen").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                    Text("celado ordnet die nächsten 7 Tage").font(.footnote).foregroundStyle(Glow.sub)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }

    private var ease: some View { side(hint.ease) { run("GW_ENDUR.ease()") } }
    private var keep: some View { side("Wie geplant") { run("GW_ENDUR.skip()") } }

    private func side(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).fixedSize()
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - „Plan anpassen lassen“: Grund bestätigen, dann das Ergebnis

struct TourSheetHost: ViewModifier {
    @Binding var hint: TourHint?
    let reload: () async -> Void
    @EnvironmentObject var engine: GlowrepEngine

    func body(content: Content) -> some View {
        content.background {
            Color.clear.sheet(isPresented: Binding(get: { hint != nil }, set: { if !$0 { hint = nil } })) {
                if let h = hint { TourPlanSheet(hint: h, reload: reload).environmentObject(engine) }
            }
        }
    }
}

struct TourPlanSheet: View {
    let hint: TourHint
    let reload: () async -> Void
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var off: Set<String> = []      // abgewählt = war locker
    @State private var days: [Day]?
    @State private var changed = 0
    @State private var canUndo = false
    @State private var busy = false

    struct Day: Identifiable { let id: String; let wd: String; let title: String; let kind: String; let from: String }

    private var units: [SportSession] {
        hint.ids.compactMap { id in SportStore.shared.recent.first { $0.id.uuidString == id } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let days { result(days) } else { reason }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(days == nil ? "Ist das der Grund?" : changed > 0 ? "Plan angepasst" : "Plan bleibt")
            .inlineBar()
            .toolbar {
                ToolbarItem(placement: days == nil ? .cancellationAction : .confirmationAction) {
                    Button(days == nil ? "Abbrechen" : "Fertig") { dismiss() }
                }
            }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56).animation(GlowMotion.swap, value: engine.toast) }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var reason: some View {
        VStack(spacing: 10) {
            ForEach(units) { s in
                if units.count > 1 {
                    Button { if off.contains(s.id.uuidString) { off.remove(s.id.uuidString) } else { off.insert(s.id.uuidString) } } label: {
                        unit(s, on: !off.contains(s.id.uuidString))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(off.contains(s.id.uuidString) ? [] : .isSelected)
                } else { unit(s, on: nil) }
            }
            ForEach(hint.hand.indices, id: \.self) { i in handRow(hint.hand[i]) }
        }
        Text(units.count > 1 ? hint.until + " Was locker war, kannst du abwählen." : hint.until)
            .font(.subheadline).foregroundStyle(Glow.sub)
            .fixedSize(horizontal: false, vertical: true)
        Button("Stimmt, Plan anpassen") { adjust() }
            .buttonStyle(NowPrimaryStyle())
            .disabled(busy || (hint.hand.isEmpty && !units.isEmpty && off.count == units.count))
            .padding(.top, 4)
        Button("War locker, Plan so lassen") { easy() }
            .font(.body.weight(.semibold)).foregroundStyle(Glow.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(busy)
    }

    private func handRow(_ h: TourHint.HandUnit) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 18, weight: .semibold)).foregroundStyle(Glow.ink)
                .frame(width: 42, height: 42).background(HomeTile.button, in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(h.name).font(.body.weight(.semibold))
                Text(h.sub).font(.footnote).foregroundStyle(Glow.sub)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func unit(_ s: SportSession, on: Bool?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: s.symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Glow.ink)
                .frame(width: 42, height: 42).background(HomeTile.button, in: RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(s.name), \(Self.when(s.start))").font(.body.weight(.semibold))
                Text(Self.facts(s)).font(.footnote).foregroundStyle(Glow.sub).monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let on {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(on ? Glow.ink : Glow.sub).accessibilityHidden(true)
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func result(_ days: [Day]) -> some View {
        Text(changed > 0 ? "Deine müden Muskeln bekommen mehr Ruhe. Das gilt nur für diese Tage, dein fester Plan bleibt."
                         : "Es gibt gerade nichts zu ändern. Kein anderer Tag passt besser, oder deine Muskeln sind bis dahin erholt.")
            .font(.subheadline).foregroundStyle(Glow.sub)
            .fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { i, d in
                HStack(spacing: 12) {
                    Text(d.wd).font(.subheadline.weight(.bold)).foregroundStyle(Glow.sub).fixedSize().frame(minWidth: 28, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.title).font(.body.weight(.semibold))
                        Text(d.kind == "swap" ? "statt \(d.from)" : d.kind == "ease" ? "müde Muskeln mit weniger Gewicht" : "wie geplant")
                            .font(.footnote).foregroundStyle(Glow.sub)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if !d.kind.isEmpty {
                        Text(d.kind == "swap" ? "getauscht" : "leichter").font(.caption.weight(.bold)).foregroundStyle(Glow.ink)
                            .fixedSize().padding(.horizontal, 9).padding(.vertical, 5).background(HomeTile.button, in: Capsule())
                    }
                }
                .padding(.vertical, 12).padding(.horizontal, 14)
                .overlay(alignment: .top) { if i > 0 { Divider().padding(.leading, 14) } }
                .accessibilityElement(children: .combine)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: HomeTile.inner, style: .continuous))
        if canUndo {
            Button("Rückgängig") {
                Task {
                    _ = await engine.json("GW_ENDUR.undo()")
                    await reload()
                    dismiss()
                }
            }
            .font(.body.weight(.semibold)).foregroundStyle(Glow.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private func adjust() {
        busy = true
        Task {
            for s in units { TourEasy.set(s.id.uuidString, off.contains(s.id.uuidString)) }
            await TourBridge.push(engine)
            let o = await engine.json("GW_ENDUR.adjust()") as? [String: Any]
            changed = (o?["n"] as? NSNumber)?.intValue ?? 0
            canUndo = await engine.json("GW_ENDUR.canUndo()") as? Bool ?? false
            await reload()
            busy = false
            withAnimation(GlowMotion.swap) {
                days = (o?["days"] as? [[String: Any]] ?? []).map {
                    Day(id: $0["d"] as? String ?? UUID().uuidString, wd: $0["wd"] as? String ?? "", title: $0["title"] as? String ?? "",
                        kind: $0["kind"] as? String ?? "", from: $0["from"] as? String ?? "")
                }
            }
        }
    }

    private func easy() {
        busy = true
        Task {
            for s in units { TourEasy.set(s.id.uuidString, true) }
            _ = await engine.json("GW_ENDUR.light([\(hint.ids.map(jsString).joined(separator: ","))])")
            _ = await engine.json("GW_ENDUR.skip()")
            await reload()
            dismiss()
        }
    }

    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "heute" }
        if cal.isDateInYesterday(d) { return "gestern" }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEE"
        return f.string(from: d)
    }

    static func facts(_ s: SportSession) -> String {
        var p = [CoachMath.hm(s.minutes)]
        if let m = s.meters, m >= 100 {
            p.append((m / 1000).formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(m >= 20000 ? 0 : 1))) + " km")
        }
        if let h = s.avgHR { p.append("Puls Ø \(Int(h.rounded()))") }
        return p.joined(separator: ", ")
    }
}

// MARK: - Abschnitt für die Detailseite einer Einheit: was die Muskeln noch spüren

struct SportMuscleEffect: View {
    let session: SportSession
    @EnvironmentObject var engine: GlowrepEngine
    @State private var rows: [Row] = []
    @State private var easy = false

    struct Row: Identifiable { let id: String; let load: Double; let hours: Int }

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            if !rows.isEmpty {
                HomeSectionTitle(text: "Für dein Training")
                RowCard(rows) { r in
                    HStack(spacing: 12) {
                        Text(r.id).font(.body.weight(.semibold)).fixedSize()
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !Glow.largeText { TickBar(share: 1 - r.load, count: 14, height: 16).frame(width: 84) }
                        Text(r.hours == 0 ? "bereit" : "noch " + MuscleGroupRecovery.duration(r.hours, dative: false))
                            .font(.subheadline).foregroundStyle(Glow.sub).fixedSize()
                    }
                    .frame(minHeight: 52)
                    .accessibilityElement(children: .combine)
                }
                SmallPrint("So lange zählen diese Muskeln in deinem Plan noch als müde.")
                Button(easy ? "Doch voll zählen" : "War locker, weniger zählen") {
                    TourEasy.set(session.id.uuidString, !easy)
                    Task { await load() }
                }
                .buttonStyle(PlainLinkStyle())
            }
        }
        .task { await load() }
    }

    private func load() async {
        easy = TourEasy.ids.contains(session.id.uuidString)
        await TourBridge.push(engine)
        let l = await engine.json("GW_ENDUR.effect(\(jsString(session.id.uuidString)))") as? [[String: Any]] ?? []
        rows = l.map { Row(id: $0["n"] as? String ?? "", load: ($0["f"] as? NSNumber)?.doubleValue ?? 0, hours: ($0["hrs"] as? NSNumber)?.intValue ?? 0) }
    }
}

// MARK: - Einstellungen > Deine Apps und Uhren
// Einziger Ort mit fremden App-Namen (Jonas 2026-12-24): nur Text, keine Logos.

// Oben, was wirklich liefert. Darunter die Anleitungen für alles, was noch fehlt.
struct ConnectAppsPage: View {
    private struct Guide: Identifiable { let id: String; let steps: [String]; var note: String? = nil }
    private static let noHRV = "Ein Messwert fehlt dann: die Herzfrequenzvariabilität. Sie zeigt, wie gut du dich nachts erholst. celado rechnet deine Erholung deshalb vorläufig, aus Ruhepuls und Schlaf."
    @State private var sources: [HealthSource] = []
    @State private var loaded = false
    @State private var open: String?      // Anbieter mit offener Anleitung
    private var missing: [Guide] {
        guides.filter { g in !sources.contains { ($0.name + " " + $0.id).lowercased().contains(g.id.lowercased()) } }
    }
    private let guides = [
        Guide(id: "Apple Watch", steps: ["In der Health-App celado alle Werte erlauben", "In der Uhr den Schlaf-Fokus einrichten und sie nachts tragen", "Sport in der Trainings-App der Uhr starten, celado übernimmt ihn"]),
        Guide(id: "Strava", steps: ["Im Reiter „Du“ oben auf das Zahnrad tippen", "„Apps und Geräte verwalten“, dann „Gesundheit“ öffnen", "Verbinden und „An Health senden“ einschalten"],
              note: "Zeichnest du mit einer Uhr oder einem Radcomputer auf, verbinde auch dessen App. Von dort kommen meist mehr Daten."),
        Guide(id: "Whoop", steps: ["In den App-Einstellungen „Integrationen“ öffnen", "„Apple Health“ wählen und verbinden", "Alle Kategorien erlauben"], note: noHRV),
        Guide(id: "Garmin", steps: ["In Garmin Connect „Mehr“, dann „Einstellungen“ öffnen", "„Verbundene Apps“, dann „Apple Health“ wählen", "Alle Kategorien erlauben"], note: noHRV),
        Guide(id: "Coros", steps: ["Im Profil die Einstellungen öffnen", "„Drittanbieter-Apps“, dann „Apple Health“ wählen", "Alle Kategorien erlauben"], note: noHRV),
        Guide(id: "Oura", steps: ["Oben links das Menü, dann „Einstellungen“ öffnen", "Unter „Datenfreigabe“ „Apple Health“ wählen", "Verbindung einschalten"], note: noHRV),
        Guide(id: "Polar", steps: ["In Polar Flow „Mehr“, dann die allgemeinen Einstellungen öffnen", "„Apple Health“ einschalten", "Alle Kategorien erlauben"], note: noHRV),
        Guide(id: "Fitbit", steps: ["In der App Google Health „Verbindungen“ öffnen", "„Apps und Dienste“, dann „Apple Health“ wählen", "Alle Kategorien erlauben"])
    ]

    private var fact: String {
        sources.isEmpty ? "Noch keine Quelle." : sources.count == 1 ? "Eine Quelle ist verbunden." : "\(CountWord.of(sources.count, start: true)) Quellen sind verbunden."
    }

    var body: some View {
        SettingsPage {
            if loaded { PageSay(fact: fact, meaning: "Alles läuft über Apple Health, ohne neues Konto.") }
            if !sources.isEmpty { RowCard(sources) { s in LineRow(title: s.name, sub: s.sub, symbol: Self.symbol(s)) } }
            if !missing.isEmpty {
                HomeSectionTitle(text: "Hinzufügen").padding(.top, 8)
                RowCard(missing) { g in guide(g) }
            }
            NoteTile(title: "Doppelte Trainings?", text: "Erkennt celado dieselbe Einheit zweimal, zählt sie nur einmal.")
            SmallPrint("Die Menüs können je nach Version etwas anders heißen.")
        }
        .task { sources = await HealthSource.load(); loaded = true }
    }

    private static func symbol(_ s: HealthSource) -> String {
        let n: String = s.name.lowercased()
        return n.contains("watch") ? "applewatch" : n.contains("iphone") ? "iphone" : "link"
    }

    private func guide(_ g: Guide) -> some View {
        let on: Bool = open == g.id
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(GlowMotion.swap) { open = on ? nil : g.id } } label: {
                LineRow(title: g.id, symbol: "link") {
                    Text(on ? "Schließen" : "Anleitung").font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink).fixedSize()
                }
            }
            .buttonStyle(TilePress())
            .accessibilityValue(on ? "Anleitung offen" : "")
            if on {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(g.steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1).").foregroundStyle(Glow.sub).monospacedDigit()
                            Text(s).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let n = g.note { Text(n).font(.footnote).foregroundStyle(Glow.sub).fixedSize(horizontal: false, vertical: true) }
                }
                .font(.subheadline)
                .padding(.leading, 37).padding(.bottom, 16)
            }
        }
    }
}
