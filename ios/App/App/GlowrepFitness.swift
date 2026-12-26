import SwiftUI

// MARK: - Fitness: Kopf des gewählten Tags (Jonas 2026-12-25, Entwürfe C1–C3)
// Ein Satz (schwarz = was ist, grau = was es heißt), zwei Kacheln, ein Hauptknopf, darunter leise Wege.
// Zahlen kommen aus GW_FIT (index.html, Test tests/fitness-kopf.test.js), Knöpfe aus den Bausteinen der Seite.

struct FitActions {
    var start: String?          // „Training starten“
    var resume: String?         // „Training öffnen“, solange es läuft
    var summary: String?        // „Trainingsdetails ansehen“
    var links: [UINode] = []    // weitere Wege: label, act, sheet
    var note = ""               // „Nur heute, statt Push“, „Urlaub bis Sonntag“, „Push ist jetzt am Samstag.“
    var left = ""               // „noch etwa 20 min“ im laufenden Training
}

struct FitHead: View {
    let day: String
    let acts: FitActions
    @EnvironmentObject private var engine: GlowrepEngine
    @ObservedObject private var sport = SportStore.shared
    @State private var fit: UINode?
    @State private var showAlt = false

    var body: some View {
        VStack(alignment: .leading, spacing: HomeTile.gap) {
            if let f = fit, !f.bool("setup") {
                let s = say(f)
                PageSay(fact: s.0, meaning: s.1)
                if f.bool("before"), !f.has("vol") { EmptyView() } else if f.has("key") { training(f) } else { free(f) }
                after(f)
                buttons(f)
            }
        }
        .padding(.top, 4)
        .animation(GlowMotion.swap, value: day)
        .task(id: "\(engine.ready)|\(engine.dataRev)|\(day)|\(acts.start ?? "")|\(acts.resume ?? "")|\(acts.summary ?? "")") {
            guard engine.ready, let o = await engine.json("GW_FIT(\(jsString(day)))") as? [String: Any], !Task.isCancelled else { return }
            fit = UINode(o)
        }
        .sheet(isPresented: $showAlt) { TodayAltSheet().presentationDetents([.large]) }
    }

    // Gemachter Sport an diesem Tag, aufgezeichnet oder von Hand abgehakt
    private func did(_ f: UINode) -> String? {
        var names: [String] = []
        for s in sport.day(day) where s.minutes >= 10 && !names.contains(s.name) { names.append(s.name) }
        for n in f.strings("did") where !names.contains(n) { names.append(n) }
        guard let last = names.last else { return nil }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " und " + last
    }

    // MARK: Satz

    private func say(_ f: UINode) -> (String, String) {
        let title: String = f.str("title") ?? "Training"
        let today: Bool = f.bool("today"), past: Bool = f.bool("past")
        if f.has("key") {
            let n: Int = Int(f.num("n") ?? 0), sets: Int = groups(f).reduce(0) { $0 + $1.total }
            if f.bool("live") { return ("\(title) läuft.", acts.left.isEmpty ? "Weiter geht es im Training." : acts.left.prefix(1).uppercased() + String(acts.left.dropFirst()) + ".") }
            if f.has("vol"), f.bool("fin") || past { return ("\(title) ist geschafft.", result(f)) }
            if !acts.note.isEmpty { return (when(f, title), Self.sentence(acts.note)) }
            if f.bool("before") { return before(f) }
            if n == 0 { return (when(f, title), f.bool("free") ? "Nimm dazu, worauf du Lust hast." : "") }
            if past { return ("\(title) stand am \(weekday(day)) im Plan.", did(f).map { "Dafür hast du \($0) gemacht." } ?? "Trainiert hast du nicht.") }
            let what: String = "\(n == 1 ? "Eine Übung" : CountWord.of(n, start: true) + " Übungen"), \(sets == 1 ? "ein Satz" : "\(sets) Sätze")"
            if today, let t = f.str("time"), let end = Self.end(t, Int(f.num("min") ?? 0)), !Self.over(t) { return ("Heute \(title).", "\(what), gegen \(end)\u{00A0}Uhr bist du fertig.") }
            return (when(f, title), "\(what), etwa \(HomeDuration.text(Int(f.num("min") ?? 0))).")
        }
        let list: [UINode] = f.list("acts")
        if f.bool("yoga") || !list.isEmpty {
            let name: String = list.first?.str("n") ?? "Yoga"
            let done: Bool = !list.isEmpty && list.allSatisfy { $0.bool("done") }
            let more: Int = list.count - 1
            var text: String = "Eine Stunde für Beweglichkeit und Rücken."
            if let a = list.first {
                let long: String = HomeDuration.text(Int(a.num("min") ?? 60))
                text = a.str("t").map { "\($0)\u{00A0}Uhr, \(long)" } ?? "\(long) geplant"
                if more > 0 { text += ", dazu " + (list[1].str("n") ?? "noch etwas") }
                text += "."
            }
            if done, list.count == 1, let p = played(f) { return p }
            if done { return ("\(name) ist geschafft.", "Das zählt für deine Woche.") }
            return (past ? "\(name) stand am \(weekday(day)) im Plan." : when(f, name), past ? "" : text)
        }
        if today || past, let s = did(f) {
            if !s.contains(" und "), let p = played(f) { return p }
            return ("\(s) \(s.contains(" und ") ? "sind" : "ist") geschafft.", "Das zählt für deine Woche.")
        }
        if f.bool("before") { return before(f) }
        let fact: String = today ? "Heute ist Ruhetag." : past ? "\(weekday(day)) war Ruhetag." : "\(weekday(day)) ist Ruhetag."
        if !acts.note.isEmpty { return (fact, Self.sentence(acts.note)) }
        if let p = f.node("prev"), let t = p.str("title"), let d = p.str("date") {
            return (fact, "Dein Körper erholt sich \(past ? "" : "noch ")von \(t) am \(weekday(d)).")
        }
        return (fact, "Spaziergang, Rad oder Schwimmen, ganz nach Lust.")
    }

    // Tage vor dem Planstart sind nicht verpasst
    private func before(_ f: UINode) -> (String, String) {
        ("Am \(weekday(day)) gab es deinen Plan noch nicht.", did(f).map { "\($0) hast du trotzdem gemacht." } ?? "")
    }

    private func result(_ f: UINode) -> String {
        if let b = f.str("best") {
            let more: Int = Int(f.num("bests") ?? 1) - 1
            return more > 0 ? "Bestleistung bei \(b) und \(more == 1 ? "einer weiteren Übung" : "\(more) weiteren Übungen")." : "Bei \(b) warst du so stark wie nie."
        }
        if let d = Self.diff(f) { return d.prefix(1).uppercased() + d.dropFirst() + "." }
        return "\(HomeDuration.text(Int(f.num("took") ?? 0))), \(Int(f.num("sets") ?? 0))\u{00A0}\(f.num("sets") == 1 ? "Satz" : "Sätze")."
    }

    // „0,4 t mehr als zuletzt“
    static func diff(_ f: UINode) -> String? {
        guard let v = f.num("vol"), let l = f.num("last"), v > 0, l > 0 else { return nil }
        let d: Double = v - l
        if abs(d) < max(20, l * 0.01) { return "so viel bewegt wie zuletzt" }
        let a = VolumeText.parts(abs(d))
        return "\(a.0)\u{00A0}\(a.1) \(d > 0 ? "mehr" : "weniger") als zuletzt"
    }

    private func when(_ f: UINode, _ title: String) -> String {
        if f.bool("today") { return "Heute \(title)." }
        if day == CoachMath.addDays(GlowrepShared.day(Date()), 1) { return "Morgen \(title)." }
        return f.bool("past") ? "\(title) am \(weekday(day))." : "Am \(weekday(day)) \(title)."
    }

    private func weekday(_ d: String) -> String { TrendFmt.date(d, "EEEE") }
    private static func sentence(_ s: String) -> String { s.hasSuffix(".") ? s : s + "." }
    private static func over(_ t: String) -> Bool { (GlowrepShared.date(GlowrepShared.day(Date()), time: t) ?? .distantFuture) < Date() }
    private static func end(_ t: String, _ min: Int) -> String? {
        guard min > 0, let d = GlowrepShared.date(GlowrepShared.day(Date()), time: t) else { return nil }
        // auf fünf Minuten gerundet, mehr weiß die Schätzung nicht
        let raw: Double = d.timeIntervalSinceReferenceDate + Double(min) * 60
        let e = Date(timeIntervalSinceReferenceDate: (raw / 300).rounded() * 300)
        let c = Calendar.current.dateComponents([.hour, .minute], from: e)
        return String(format: "%d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // Nach dem Sport: was das heißt, und ein Knopf, der das nächste Training anpasst (Jonas 2026-12-26)
    @ViewBuilder private func after(_ f: UINode) -> some View {
        if let a = f.node("after"), let note = a.str("note"), !f.bool("live") {
            NoteTile(title: "Was das heißt", text: note)
            if let d = a.str("fix"), let b = a.str("btn") {
                Button(b) { engine.js("GW_ENDUR.fix(\(jsString(d)))") }.buttonStyle(NowPrimaryStyle())
            }
        }
    }

    // „Padel gespielt.“ und was gearbeitet hat, wenn an dem Tag nur Sport war
    private func played(_ f: UINode) -> (String, String)? {
        guard let a = f.node("after"), let s = a.str("say"), !s.isEmpty, let r = a.str("rest"), !r.isEmpty else { return nil }
        return (s, r)
    }

    // MARK: Kacheln

    private func groups(_ f: UINode) -> [(done: Int, total: Int)] {
        f.list("groups").map { (done: Int($0.num("d") ?? 0), total: max(1, Int($0.num("n") ?? 1))) }
    }

    static func picture(_ n: UINode) -> HomeTodayInfo.Picture {
        let raw: [String: Double] = (n.raw["mus"] as? [String: NSNumber] ?? [:]).mapValues(\.doubleValue)
        var by: [String: Double] = [:]
        for (id, _, keys) in MuscleRecoveryData.order {
            let v: Double = keys.compactMap { raw[$0] }.max() ?? 0
            if v > 0 { by[id] = v }
        }
        return HomeSculpture.pick(by).training(gear: n.bool("gear"))
    }

    @ViewBuilder private func training(_ f: UINode) -> some View {
        let done: Bool = f.has("vol") && !f.bool("live")
        TileGrid {
            PictureTile(title: f.str("title") ?? "Training", sub: trainingLine(f, done), height: 120) {
                HomeTray(picture: Self.picture(f)).id(day)
            }
            if done {
                let v = VolumeText.parts(f.num("vol") ?? 0)
                let hist: [Double] = (f.raw["hist"] as? [NSNumber] ?? []).map(\.doubleValue)
                if (f.num("vol") ?? 0) > 0 {
                    ValueTile(value: v.0, unit: v.1, label: Self.diff(f) ?? "bewegt") {
                        DayBars(bars: hist.enumerated().map { DayBars.Bar(id: "\($0.offset)", label: "", value: $0.element) }, on: "\(hist.count - 1)", height: 60)
                    }
                } else {
                    ValueTile(value: "\(Int(f.num("sets") ?? 0))", unit: f.num("sets") == 1 ? "Satz" : "Sätze", label: "geschafft") { SetTicks(groups: groups(f)) }
                }
            } else {
                let g = groups(f)
                let all: Int = g.reduce(0) { $0 + $1.total }, ticked: Int = g.reduce(0) { $0 + $1.done }
                ValueTile(value: ticked > 0 ? "\(ticked)" : "\(all)", unit: ticked > 0 ? "von \(all) Sätzen" : all == 1 ? "Satz" : "Sätze", label: lastLine(f)) { SetTicks(groups: g) }
            }
        }
    }

    private func trainingLine(_ f: UINode, _ done: Bool) -> String {
        if done {
            let t: String = f.bool("today") ? "Heute" : weekday(day)
            return "\(t), \(HomeDuration.short(Int(f.num("took") ?? 0)))"
        }
        let time: String? = f.str("time").map { "\($0)\u{00A0}Uhr" }
        return [time, HomeDuration.short(Int(f.num("min") ?? 0))].compactMap { $0 }.joined(separator: ", ")
    }

    private func lastLine(_ f: UINode) -> String {
        guard let l = f.num("last"), l > 0 else { return "Dein erstes Mal" }
        let p = VolumeText.parts(l)
        return "Zuletzt \(p.0)\u{00A0}\(p.1) bewegt"
    }

    // Ruhetag oder Sport: links heute, rechts das nächste Training
    @ViewBuilder private func free(_ f: UINode) -> some View {
        let list: [UINode] = f.list("acts")
        TileGrid {
            if let a = list.first {
                let info: String = a.bool("done") ? "Erledigt" : HomeDuration.text(Int(a.num("min") ?? 60))
                PictureTile(title: a.str("n") ?? "Sport", sub: info, height: 120) { HomeTray(picture: .object(HomeTodayInfo.image(a.str("sp") ?? ""))).id(day) }
            } else if f.bool("yoga") {
                PictureTile(title: "Yoga", sub: "60\u{00A0}Minuten", height: 120) { HomeTray(picture: .object(HomeTodayInfo.image("yoga"))).id(day) }
            } else {
                PictureTile(title: "Ruhetag", sub: "Zeit zum Wachsen", height: 120) { HomeTray(picture: Self.rest(f)).id(day) }
            }
            if let n = f.node("next"), let d = n.str("date") {
                Button { engine.js("window.GW_SELECT&&GW_SELECT(\(jsString(d)))") } label: {
                    PictureTile(title: n.str("title") ?? "Training", sub: nextLine(n, d), height: 120) { HomeTray(picture: Self.picture(n)).id(d) }
                }
                .buttonStyle(TilePress())
                .accessibilityHint("Öffnet diesen Tag")
            }
        }
    }

    private static func rest(_ f: UINode) -> HomeTodayInfo.Picture {
        guard let p = f.node("prev") else { return .sculpture(.ganz) }
        return picture(p.with(["gear": false]))
    }

    private func nextLine(_ n: UINode, _ d: String) -> String {
        let tomorrow: Bool = d == CoachMath.addDays(GlowrepShared.day(Date()), 1)
        let when: String = d == GlowrepShared.day(Date()) ? "Heute" : tomorrow ? "Morgen" : weekday(d)
        return [when, n.str("time").map { "\($0)\u{00A0}Uhr" }].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Knöpfe

    @ViewBuilder private func buttons(_ f: UINode) -> some View {
        let main: (String, String)? = acts.resume.map { ("Training öffnen", $0) } ?? acts.start.map { ("Training starten", $0) }
        VStack(spacing: 0) {
            if let m = main {
                Button(m.0) { engine.tap(m.1) }.buttonStyle(NowPrimaryStyle())
            } else if let s = acts.summary {
                Button("Zusammenfassung") { engine.tap(s) }.buttonStyle(SoftButtonStyle())
            }
            ForEach(Array(acts.links.enumerated()), id: \.offset) { i, a in
                if i == 0 && main == nil && acts.summary == nil {
                    Button(a.str("label") ?? "") { run(a) }.buttonStyle(SoftButtonStyle())
                } else {
                    Button(a.str("label") ?? "") { run(a) }.buttonStyle(PlainLinkStyle())
                }
            }
        }
        .padding(.top, 2)
    }

    private func run(_ a: UINode) {
        if a.str("sheet") == "todayAlt" { showAlt = true } else { engine.tap(a.str("act")) }
    }
}

// Leise Zeilen am Ende der Seite: Sportart eintragen, Training verschieben, Training entfernen
struct FitRows: View {
    let node: UINode
    @EnvironmentObject private var engine: GlowrepEngine
    var body: some View {
        RowCard(data: node.list("items"), id: \.uid) { it in
            Button { engine.tap(it.str("act")) } label: {
                LineRow(title: it.str("label") ?? "", symbol: it.str("sf") ?? "")
            }
            .buttonStyle(.plain)
        }
    }
}

extension UINode {
    var uid: String { str("act") ?? str("label") ?? str("ex") ?? "" }
}

// Aufwärmen und Reha: Bild, Name, Bereiche und Dauer. Vor dem Start mit Schalter, sonst mit Stand. Tippen klappt die Übungen auf.
struct PhaseHead: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ex = ""

    private var sw: Bool? { node.raw["sw"] as? Bool }
    private var open: Bool { node.bool("open") }

    // „Leiste und Adduktoren, Sprunggelenk · ca. 14 min“
    private var line: String {
        if sw == false { return node.strings("sub").first ?? "Heute ohne Aufwärmen" }
        let bits: [String] = (node.strings("sub").first ?? "").components(separatedBy: " · ")
        let time: String? = bits.count > 1 ? bits.last?.replacingOccurrences(of: "ca. ", with: "") : nil
        let state: String? = node.str("badge").map { "\($0) erledigt" }
        return [state ?? bits.first, time].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        let done: Double = node.num("prog") ?? 0
        Group {
            // Sehr große Schrift: Bild und Schalter oben, der Text darunter über die ganze Breite
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        fold { ExercisePicture(ex: ex); Spacer(minLength: 6) }.accessibilityHidden(true)
                        toggle
                    }
                    fold { texts; marks(done) }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            } else {
                HStack(spacing: 12) {
                    fold { ExercisePicture(ex: ex); texts; marks(done) }
                    toggle
                }
            }
        }
        .padding(.vertical, 4)
        .sensoryFeedback(.selection, trigger: open)
        .task(id: "\(engine.ready)|\(engine.dataRev)|\(node.str("title") ?? "")") {
            let key: String = (node.str("title") ?? "").hasPrefix("Reha") ? "reha" : "warm"
            if let e = await engine.json("(GW_FIT(curDate())||{}).\(key)||''") as? String { ex = e }
        }
    }

    private func fold<L: View>(@ViewBuilder _ label: () -> L) -> some View {
        Button { if sw != false { withAnimation(GlowMotion.swap) { engine.tap(node.str("act")) } } } label: {
            HStack(spacing: 12) { label() }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(sw == false ? "" : open ? "Übungen ausblenden" : "Übungen zeigen")
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(node.str("title") ?? "").font(.body.weight(.semibold)).foregroundStyle(.primary)
            Text(line).font(.footnote).foregroundStyle(Glow.sub)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func marks(_ done: Double) -> some View {
        if done >= 1 { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Glow.ink).accessibilityLabel("Erledigt") }
        if sw != false {
            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(open ? 180 : 0)).accessibilityHidden(true)
        }
    }

    @ViewBuilder private var toggle: some View {
        if let on = sw {
            Toggle("Aufwärmen", isOn: Binding(get: { on }, set: { v in withAnimation(GlowMotion.swap) { engine.js("GW.warmOn(\(v))") } }))
                .labelsHidden().tint(Glow.toggle)
                .accessibilityLabel("Aufwärmen heute")
        }
    }
}
