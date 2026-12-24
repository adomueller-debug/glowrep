import SwiftUI

// MARK: - Schlaf ohne Uhr von Hand schätzen (Jonas 2026-12-20, Variante A)
// War die Apple Watch nachts nicht am Arm, fehlen Schlaf und Erholung. Home fragt dann morgens
// drei kurze Fragen (Zeiten, wie war die Nacht, Befinden) und celado schätzt daraus grob beide Werte.
// Regeln:
//  - Nur wenn Health für die Nacht keinen Schlaf hat und die Uhr in der Nacht keinen Puls gemessen hat
//    (sonst ist es nur ein Sync-Verzug oder das Schlaf-Tracking ist aus).
//  - Als große Frage nur von 5 bis 12 Uhr. Danach oder nach „Später“ bleibt bis Mitternacht eine ruhige Zeile
//    auf Home, und auf der Detailseite lässt sich jede Nacht der letzten 7 Tage nachtragen (Jonas 2026-12-23).
//  - „Heute ohne Werte“ (im Blatt) lässt „–“ stehen und fragt auf Home nicht mehr.
//  - Echte Daten ersetzen die Schätzung von selbst (CoachManual.merge nimmt nur Nächte ohne Messung).
//  - Die Antworten bleiben auf dem iPhone (UserDefaults), nichts wird in Apple Health geschrieben.
//  - Geschätzte Nächte zählen für Schlafmangel, Regelmäßigkeit und Trends, nie für HRV/Ruhepuls-Normalbereiche
//    (die werden aus HealthKit-Messungen gebildet, bevor die Schätzung dazukommt).
// Rechnung: CoachMath.sleep / CoachMath.recovery (Zweige für `night.manual`), Entwurf celado/schlaf-schaetzen/.

struct CoachManualNight: Codable, Equatable {
    var bed: Date
    var wake: Date
    var quality: Int   // 1 mies … 5 super
    var wakes: Int     // 0 nie, 1 ein- bis zweimal, 2 öfter
}

enum CoachManual {
    static let key = "glowrep.sleep.manual"          // [Tag: JSON]
    static let skipKey = "glowrep.sleep.manual.skip" // Tage mit „Heute ohne Werte“
    static let laterKey = "glowrep.sleep.manual.later" // Tage mit „Später“: große Frage weg, Zeile bleibt
    static let latency = 15.0                        // Minuten bis zum Einschlafen (Ohayon et al. 2017: ≤ 30 min normal)
    static let qualityWords = ["Mies", "Schlecht", "Okay", "Gut", "Super"]
    static let wakeWords = ["Nie", "1–2-mal", "Öfter"]
    static func wakeMinutes(_ w: Int) -> Double { [0, 15, 40][max(0, min(2, w))] }

    static func all() -> [String: CoachManualNight] {
        guard let d = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] else { return [:] }
        var out: [String: CoachManualNight] = [:]
        for (k, v) in d { if let n = try? JSONDecoder().decode(CoachManualNight.self, from: v) { out[k] = n } }
        return out
    }

    static func get(_ day: String) -> CoachManualNight? { all()[day] }
    static var any: Bool { !all().isEmpty }

    static func set(_ day: String, _ n: CoachManualNight?) {
        var d = UserDefaults.standard.dictionary(forKey: key) as? [String: Data] ?? [:]
        d[day] = n.flatMap { try? JSONEncoder().encode($0) }
        let keep = CoachMath.addDays(day, -100)
        UserDefaults.standard.set(d.filter { $0.key >= keep }, forKey: key)
        stampBump()
    }

    static func skip(_ day: String) { mark(day, skipKey); stampBump() }
    static func skipped(_ day: String) -> Bool { marked(day, skipKey) }
    static func later(_ day: String) { mark(day, laterKey) }
    static func isLater(_ day: String) -> Bool { marked(day, laterKey) }

    private static func mark(_ day: String, _ key: String) {
        var s = UserDefaults.standard.stringArray(forKey: key) ?? []
        if !s.contains(day) { s.append(day) }
        UserDefaults.standard.set(Array(s.suffix(30)), forKey: key)
    }
    private static func marked(_ day: String, _ key: String) -> Bool { (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(day) }

    // Für Zwischenspeicher (CoachHistory): ändert sich bei jeder Eingabe
    static var stamp: Int { UserDefaults.standard.integer(forKey: key + ".v") }
    private static func stampBump() { UserDefaults.standard.set(stamp + 1, forKey: key + ".v") }

    // Geschätzte Nacht im Format der gemessenen
    static func night(day: String, _ m: CoachManualNight) -> CoachNight {
        var n = CoachNight(day: day)
        n.bed = m.bed
        n.wake = m.wake
        let span = max(0, m.wake.timeIntervalSince(m.bed) / 60)
        n.awake = wakeMinutes(m.wakes)
        n.asleep = max(0, span - latency - n.awake)
        n.wakeups = [0, 2, 4][max(0, min(2, m.wakes))]
        n.manual = true
        n.quality = m.quality
        n.wakeAnswer = m.wakes
        return n
    }

    // Gemessene Nächte haben immer Vorrang
    static func merge(_ raw: CoachRaw) -> CoachRaw {
        var r = raw
        for (d, m) in all() where r.nights[d] == nil { r.nights[d] = night(day: d, m) }
        return r
    }

    // Fehlt diese Nacht und lässt sie sich nachtragen? `base` = Health-Daten ohne Schätzungen.
    // `skippedToo`: auch nach „Heute ohne Werte“ (Detailseite), damit ein Fehltipp nicht endgültig ist
    // `anyone`: auch ohne frühere Uhr-Nächte (Detailseite: jeder kann seine Nacht schätzen, KI-Tester 2026-12-24)
    static func missing(base: CoachRaw, day: String, now: Date = Date(), skippedToo: Bool = false, anyone: Bool = false) -> Bool {
        let today = GlowrepShared.day(now)
        guard day <= today, day >= CoachMath.addDays(today, -7),
              day != today || Calendar.current.component(.hour, from: now) >= 5,
              base.nights[day] == nil, get(day) == nil, skippedToo || !skipped(day),
              let start = GlowrepShared.date(day) else { return false }
        // Hat die Uhr nachts Puls gemessen, war sie am Arm: dann fehlt nur der Abgleich (oder das Schlaf-Tracking ist aus)
        let nightMinutes = (base.hrMinutes[day] ?? []).filter { $0.0 < start.addingTimeInterval(6 * 3600) }.count
        guard nightMinutes < 30 else { return false }
        // Home fragt nur alle, die sonst mit Uhr schlafen: mindestens 3 gemessene Nächte in den letzten 30
        if anyone { return true }
        return (1...30).filter { base.nights[CoachMath.addDays(day, -$0)] != nil }.count >= 3
    }

    // Soll Home die große Morgenfrage stellen?
    static func shouldAsk(base: CoachRaw, now: Date = Date()) -> Bool {
        let day = GlowrepShared.day(now)
        return Calendar.current.component(.hour, from: now) < 12 && !isLater(day) && missing(base: base, day: day, now: now)
    }

    // Vorschlag für die Zeiten: Schlafenszeit des iPhones („Im Bett“ in Health), sonst die üblichen Zeiten
    static func suggestion(base: CoachRaw?, day: String, need: Double, now: Date = Date()) -> (bed: Date, wake: Date, source: String) {
        if let m = get(day) { return (m.bed, m.wake, "Deine letzte Angabe") }
        let noon = GlowrepShared.date(day, time: "12:00") ?? now
        if let ib = base?.inBed[day], ib.1.timeIntervalSince(ib.0) >= 2 * 3600 {
            return (ib.0, min(ib.1, now), "Aus deiner Schlafenszeit auf dem iPhone")
        }
        // Übliche Zeiten der letzten 14 gemessenen Nächte (Median, Minuten ab 18 Uhr des Vorabends)
        let nights = (1...14).compactMap { base?.nights[CoachMath.addDays(day, -$0)] }.filter { !$0.manual }
        func rel(_ d: Date, _ key: String) -> Double {
            guard let ref = GlowrepShared.date(CoachMath.addDays(key, -1), time: "18:00") else { return 0 }
            return d.timeIntervalSince(ref) / 60
        }
        let ref = GlowrepShared.date(CoachMath.addDays(day, -1), time: "18:00") ?? noon.addingTimeInterval(-18 * 3600)
        if nights.count >= 3 {
            func median(_ a: [Double]) -> Double { let s = a.sorted(); return s[s.count / 2] }
            let b = ref.addingTimeInterval(median(nights.map { rel($0.bed, $0.day) }) * 60)
            let w = ref.addingTimeInterval(median(nights.map { rel($0.wake, $0.day) }) * 60)
            return (round5(b), min(round5(w), now), "Aus deinen üblichen Schlafzeiten")
        }
        // Sonst der Schlafplan (Aufwachzeit) und dein Schlafbedarf
        let wakeMin = UserDefaults.standard.object(forKey: SleepPlan.wakeKey) as? Int ?? 420
        let w = GlowrepShared.date(day, time: String(format: "%02d:%02d", wakeMin / 60, wakeMin % 60)) ?? noon
        return (round5(w.addingTimeInterval(-(need + latency) * 60)), min(w, now), "Aus deinem Schlafplan")
    }

    static func round5(_ d: Date) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 300).rounded() * 300) }

    // Uhrzeiten aus dem Picker auf die richtige Nacht legen: Einschlafen ab 12 Uhr = Vorabend
    static func resolve(day: String, bed: Date, wake: Date) -> (Date, Date) {
        let cal = Calendar.current
        let base = GlowrepShared.date(day) ?? Date()
        func at(_ t: Date, dayOffset: Int) -> Date {
            let c = cal.dateComponents([.hour, .minute], from: t)
            let d = cal.date(byAdding: .day, value: dayOffset, to: base) ?? base
            return cal.date(bySettingHour: c.hour ?? 0, minute: c.minute ?? 0, second: 0, of: d) ?? d
        }
        let bh = cal.component(.hour, from: bed)
        return (at(bed, dayOffset: bh >= 12 ? -1 : 0), at(wake, dayOffset: 0))
    }
}

// MARK: - Drei Fragen (auf Home an Stelle des Moments, in „Ändern“ als Blatt)

struct NightAskFlow: View {
    let day: String
    var onDone: () -> Void = {}
    @ObservedObject private var coach = GlowrepCoach.shared
    @ObservedObject private var theme = GlowTheme.shared
    @State private var step = 0
    @State private var bed = Date()
    @State private var wake = Date()
    @State private var source = ""
    @State private var quality = 3
    @State private var wakes = 1
    @State private var feel: CoachFeel?
    @State private var touched = false
    @State private var ready = false

    private var times: (Date, Date) { CoachManual.resolve(day: day, bed: bed, wake: wake) }
    private var span: Double { times.1.timeIntervalSince(times.0) / 60 }
    private var valid: Bool { span >= 120 && span <= 16 * 60 }
    private var asleep: Double { max(0, span - CoachManual.latency - CoachManual.wakeMinutes(wakes)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(step + 1) VON 3").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                .accessibilityLabel("Frage \(step + 1) von 3")
            Group {
                switch step {
                case 0: timesStep
                case 1: qualityStep
                default: feelStep
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            HStack(spacing: 6) {
                ForEach(0..<3) { i in
                    Capsule().fill(i == step ? theme.day : Color(uiColor: .tertiarySystemFill))
                        .frame(width: i == step ? 20 : 7, height: 7)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 18)
            .accessibilityHidden(true)
            if step > 0 {
                Button("Zurück") { withAnimation(.snappy) { step -= 1 } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .animation(.snappy, value: step)
        .sensoryFeedback(.selection, trigger: quality)
        .sensoryFeedback(.selection, trigger: wakes)
        .onAppear(perform: prefill)
    }

    private func prefill() {
        guard !ready else { return }
        let s = CoachManual.suggestion(base: coach.base, day: day, need: coach.sleepNeed)
        bed = s.bed; wake = s.wake; source = s.source
        if let m = CoachManual.get(day) { quality = m.quality; wakes = m.wakes }
        feel = CoachFeel.get(day)
        ready = true
    }

    private var timesStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Wann hast du geschlafen?").font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            HStack(spacing: 10) {
                timeCard("Eingeschlafen", $bed)
                timeCard("Aufgewacht", $wake)
            }
            .padding(.top, 18)
            if !touched {
                Label(source, systemImage: "iphone").font(.footnote.weight(.semibold)).foregroundStyle(Glow.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
            Group {
                if valid {
                    Text("Das sind ") + Text(CoachMath.hm(span)).bold() + Text(" im Bett. Bedarf: \(CoachMath.hm(coach.today?.sleepNeed ?? coach.sleepNeed)).")
                } else {
                    Text("Die Zeiten passen nicht zusammen. Zwischen Einschlafen und Aufwachen sollten 2 bis 16 Stunden liegen.")
                }
            }
            .font(.subheadline).foregroundStyle(valid ? Color.primary : Color.red)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 12)
            Button(touched ? "Weiter" : "Stimmt so") { withAnimation(.snappy) { step = 1 } }
                .buttonStyle(NowPrimaryStyle())
                .disabled(!valid)
                .opacity(valid ? 1 : 0.4)
                .padding(.top, 22)
        }
    }

    private func timeCard(_ title: String, _ value: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).fixedSize()
            DatePicker(title, selection: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; touched = true }),
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var qualityStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Wie hast du geschlafen?").font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { q in
                    choice(CoachManual.qualityWords[q - 1], on: quality == q) { quality = q }
                }
            }
            .padding(.top, 18)
            Text("Wie oft warst du wach?").font(.headline).padding(.top, 24)
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { w in
                    choice(CoachManual.wakeWords[w], on: wakes == w) { wakes = w }
                }
            }
            .padding(.top, 12)
            Button("Weiter") { withAnimation(.snappy) { step = 2 } }
                .buttonStyle(NowPrimaryStyle())
                .padding(.top, 22)
        }
    }

    private var feelStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(day == HealthDay.today ? "Und wie fühlst du dich jetzt?" : "Wie hast du dich an dem Tag gefühlt?").font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            Text("Ohne Uhr fehlen Puls und HRV der Nacht. Dein Gefühl ersetzt sie zum Teil.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            VStack(spacing: 8) {
                ForEach(CoachFeel.allCases) { f in
                    Button { feel = f } label: {
                        Text(f.title).font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .padding(.horizontal, 14)
                            .foregroundStyle(feel == f ? Glow.onInk : Color.primary)
                            .background(feel == f ? Glow.ink : Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(feel == f ? .isSelected : [])
                }
            }
            .padding(.top, 16)
            .sensoryFeedback(.selection, trigger: feel?.rawValue)
            Button("Fertig", action: save)
                .buttonStyle(NowPrimaryStyle())
                .disabled(feel == nil || !valid)
                .opacity(feel == nil || !valid ? 0.4 : 1)
                .padding(.top, 22)
        }
    }

    private func choice(_ text: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(text).font(.subheadline.weight(.semibold))
                .lineLimit(1).fixedSize()
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(on ? Glow.onInk : Color.primary)
                .background(on ? Glow.ink : Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save() {
        let t = times
        CoachManual.set(day, CoachManualNight(bed: t.0, wake: t.1, quality: quality, wakes: wakes))
        if let f = feel { CoachFeel.set(day, f) }
        withAnimation(.smooth) { coach.recompute() }
        onDone()
    }
}

// Blatt für „Ändern“ und „Eintragen“ (Detailseite Schlaf/Erholung und Zeilen auf Home)
struct NightAskSheet: View {
    let day: String
    @Environment(\.dismiss) private var dismiss
    private var isToday: Bool { day == HealthDay.today }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 8) {
                    NightAskFlow(day: day) { dismiss() }
                    // Nur solange nichts eingetragen ist: diese Nacht bewusst leer lassen
                    if CoachManual.get(day) == nil {
                        Button {
                            CoachManual.skip(day)
                            withAnimation(.smooth) { GlowrepCoach.shared.recompute() }
                            dismiss()
                        } label: {
                            Text(isToday ? "Heute ohne Werte" : "Ohne Werte lassen")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
            }
            .background(Glow.bg.ignoresSafeArea())
            .navigationTitle(isToday ? "Letzte Nacht" : HealthDay.label(day)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

// Ruhige Zeile auf Home, solange heute ein geschätzter Wert gilt
struct NightEstimatedRow: View {
    let day: String
    var body: some View {
        NightRow(day: day, title: "Geschätzt aus deinen Antworten",
                 text: "Kommen noch Daten der Uhr, ersetzen sie die Schätzung.", action: "Ändern")
    }
}

// Ruhige Zeile auf Home, solange die Nacht fehlt (nach „Später“ oder nach 12 Uhr, Jonas 2026-12-23)
struct NightMissingRow: View {
    let day: String
    var body: some View {
        NightRow(day: day, title: "Schlaf von heute Nacht fehlt",
                 text: "Drei kurze Fragen, dann schätzt celado Schlaf und Erholung.", action: "Eintragen")
    }
}

private struct NightRow: View {
    let day: String
    let title: String
    let text: String
    let action: String
    @State private var edit = false
    var body: some View {
        HomeCard {
            HStack(spacing: 12) {
                Image(systemName: "moon").symbolA11y("moon").foregroundStyle(Glow.onSoft)
                    .frame(width: 32, height: 32)
                    .background(Glow.soft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(text).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button { edit = true } label: {
                    Text(action).font(.subheadline.weight(.semibold)).foregroundStyle(Glow.ink)
                        .fixedSize()
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $edit) { NightAskSheet(day: day) }
    }
}
