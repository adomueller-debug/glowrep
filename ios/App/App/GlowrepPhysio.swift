import SwiftUI
import UIKit

// Beschwerden auf einen Blick und Bericht für die Physio (Jonas 2026-12-25, Entwürfe D1 bis D4).
// Die Werte liefert index.html (GW_PHYSIO). Das PDF entsteht hier auf dem iPhone und geht nur dahin, wohin man es teilt.

struct PhysioData {
    struct Point { let day: Date; let value: Double }
    struct Reha: Identifiable { let id: String; let name: String; let dose: String; let done: Int }
    struct Load: Identifiable { let id: String; let before: String; let now: String }
    struct Note: Identifiable { let id: String; let text: String }
    let on: Bool
    let from: Date
    let to: Date
    let name: String
    let areas: [String]
    let pains: [Point]
    let reha: [Reha]
    let trainings: Int
    let load: [Load]
    let notes: [Note]
    let lead: String
    let gain: String

    init?(_ raw: Any?) {
        guard let o = raw as? [String: Any],
              let a = GlowrepShared.date(o["from"] as? String ?? "", time: "12:00"),
              let b = GlowrepShared.date(o["to"] as? String ?? "", time: "12:00") else { return nil }
        on = o["on"] as? Bool ?? false
        from = a
        to = b
        name = o["name"] as? String ?? ""
        areas = o["areas"] as? [String] ?? []
        pains = (o["pains"] as? [[String: Any]] ?? []).compactMap { p in
            guard let d = GlowrepShared.date(p["d"] as? String ?? "", time: "12:00"), let v = p["v"] as? NSNumber else { return nil }
            return Point(day: d, value: v.doubleValue)
        }
        reha = (o["reha"] as? [[String: Any]] ?? []).map { r in
            Reha(id: r["ex"] as? String ?? "", name: r["n"] as? String ?? "", dose: r["dose"] as? String ?? "", done: (r["done"] as? NSNumber)?.intValue ?? 0)
        }
        trainings = (o["of"] as? NSNumber)?.intValue ?? 0
        load = (o["load"] as? [[String: Any]] ?? []).map { l in
            Load(id: l["n"] as? String ?? "", before: l["a"] as? String ?? "", now: l["b"] as? String ?? "")
        }
        notes = (o["notes"] as? [[String: Any]] ?? []).map { n in Note(id: n["n"] as? String ?? "", text: n["t"] as? String ?? "") }
        lead = o["lead"] as? String ?? ""
        gain = o["gain"] as? String ?? ""
    }

    private static let long: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "d. MMMM yyyy"; return f
    }()
    private static let short: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "d. MMMM"; return f
    }()
    static func day(_ d: Date, year: Bool = true) -> String { (year ? long : short).string(from: d) }
    var range: String { "\(Self.day(from)) bis \(Self.day(to))" }
}

// MARK: - Kurve 0 bis 10, für Seite und PDF (reine Pfade, damit das PDF scharf bleibt)

private struct PainLine: Shape {
    let points: [CGPoint]          // 0...1, y von oben
    let dots: CGFloat              // Radius, 0 = Linie
    func path(in r: CGRect) -> Path {
        let ps: [CGPoint] = points.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) }
        var p = Path()
        if dots > 0 {
            for q in ps { p.addEllipse(in: CGRect(x: q.x - dots, y: q.y - dots, width: dots * 2, height: dots * 2)) }
            return p
        }
        for (i, q) in ps.enumerated() { if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
        return p
    }
}

struct PainCurve: View {
    let data: PhysioData
    let tint: Color
    let grid: Color
    var font: Font = .footnote
    var line: CGFloat = 2.5
    var height: CGFloat = 130

    private var points: [CGPoint] {
        guard let a = data.pains.first?.day, let b = data.pains.last?.day else { return [] }
        let span: Double = max(1, b.timeIntervalSince(a))
        return data.pains.map { p in
            CGPoint(x: p.day.timeIntervalSince(a) / span, y: 1 - min(10, max(0, p.value)) / 10)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading) {
                    Text("10"); Spacer(minLength: 0); Text("5"); Spacer(minLength: 0); Text("0")
                }
                .font(font).foregroundStyle(Glow.sub).fixedSize(horizontal: true, vertical: false)
                ZStack {
                    VStack(spacing: 0) {
                        grid.frame(height: 1); Spacer(minLength: 0); grid.frame(height: 1); Spacer(minLength: 0); grid.frame(height: 1)
                    }
                    Group {
                        PainLine(points: points, dots: 0).stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
                        PainLine(points: points, dots: line * 1.5).fill(tint)
                    }
                    .padding(.horizontal, line * 2)
                }
                .padding(.vertical, 7)
            }
            .frame(height: height)
            HStack {
                Text(data.pains.first.map { PhysioData.day($0.day, year: false) } ?? "").fixedSize()
                Spacer(minLength: 8)
                Text(data.pains.last.map { PhysioData.day($0.day, year: false) } ?? "").fixedSize()
            }
            .font(font).foregroundStyle(Glow.sub)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Schmerzverlauf, \(data.pains.count) Einträge. \(data.lead)")
    }
}

// MARK: - Beschwerden

struct PainPage: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var data: PhysioData?

    var body: some View {
        Group {
            if let d = data {
                if d.on { page(d) } else { RehaSettings() }
            } else {
                SettingsPage { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
            }
        }
        // Auch nach „Bearbeiten“ neu laden. Aus „aus“ wird erst beim nächsten Öffnen die Übersicht, sonst springt die Auswahl weg
        .onAppear { Task { await load() } }
    }

    private func load() async {
        let d = PhysioData(await engine.json("GW_PHYSIO.data(28)"))
        if data == nil || data?.on == true { data = d }
    }

    private func page(_ d: PhysioData) -> some View {
        SettingsPage {
            PageSay(fact: say(d).0, meaning: say(d).1)
            if d.pains.count >= 2 {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Schmerz, 0 bis 10").font(.body.weight(.semibold))
                    PainCurve(data: d, tint: Glow.ink, grid: HomeTile.track)
                }
                .modifier(TileBack())
            }
            if !d.reha.isEmpty {
                HomeSectionTitle(text: "Deine Reha-Übungen").padding(.top, 8)
                RowCard(d.reha) { r in
                    HStack(spacing: 12) {
                        ExercisePicture(ex: r.id)
                        LineRow(title: r.name, sub: r.dose)
                    }
                }
                SmallPrint("Sie kommen am Ende jedes Trainings dran.")
            }
            LineCard { PhysioRow() }.padding(.top, 4)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { NavigationLink("Bearbeiten") { RehaSettings() } }
        }
    }

    private func say(_ d: PhysioData) -> (String, String) {
        guard let a = d.pains.first?.value, let b = d.pains.last?.value else {
            return ("Noch keine Schmerzwerte.", "celado fragt dich nach jedem Training.")
        }
        if d.pains.count < 2 { return ("Schmerz zuletzt \(NowState.num(b)) von 10.", "Ab dem zweiten Wert siehst du hier den Verlauf.") }
        if b < a { return ("Es wird ruhiger.", "Schmerz von \(NowState.num(a)) auf \(NowState.num(b)) in vier Wochen.") }
        if b > a { return ("Der Schmerz nimmt zu.", "Von \(NowState.num(a)) auf \(NowState.num(b)) in vier Wochen. Nimm Gewicht heraus und sprich mit deiner Physio.") }
        return ("Der Schmerz bleibt gleich.", "\(NowState.num(b)) von 10 seit vier Wochen.")
    }
}

// Eigene Zeile mit eigenem Blatt, damit Plan und Beschwerden denselben Weg haben
struct PhysioRow: View {
    @EnvironmentObject var engine: GlowrepEngine
    @State private var open = false
    var body: some View {
        OpenRow(title: "Bericht für die Physio", sub: "Eine Seite zum Mitnehmen", symbol: "doc.text") { open = true }
            .sheet(isPresented: $open) { PhysioSheet().environmentObject(engine).presentationDragIndicator(.visible) }
    }
}

// MARK: - Bericht zusammenstellen

struct PhysioPick {
    var pain = true
    var reha = true
    var load = true
    var notes = false
    var name = true
    var question = ""
}

struct PhysioSheet: View {
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var span = 28
    @State private var data: PhysioData?
    @State private var pick = PhysioPick()
    @State private var show = false
    @FocusState private var typing: Bool

    private var empty: Bool {
        guard let d = data else { return true }
        let any: Bool = (pick.pain && !d.pains.isEmpty) || (pick.reha && !d.reha.isEmpty) || (pick.load && !d.load.isEmpty)
        return !any && !(pick.notes && !d.notes.isEmpty)
    }

    var body: some View {
        NavigationStack {
            SettingsPage {
                PageSay(fact: "Was soll in den Bericht?", meaning: "Er entsteht auf dem iPhone und geht nur dahin, wohin du ihn schickst.")
                Picker("Zeitraum", selection: $span) {
                    Text("2 Wochen").tag(14)
                    Text("4 Wochen").tag(28)
                    Text("3 Monate").tag(91)
                }
                .modifier(SegmentStyle())
                if let d = data { choices(d) }
                HomeSectionTitle(text: "Willst du etwas fragen?").padding(.top, 8)
                TextField("Zum Beispiel: Darf ich wieder tief in die Kniebeuge?", text: $pick.question, axis: .vertical)
                    .lineLimit(2...5).focused($typing)
                    .modifier(TileBack())
                    .onChange(of: pick.question) { _, q in if q.count > 200 { pick.question = String(q.prefix(200)) } }
                Button("Bericht ansehen") { typing = false; show = true }
                    .buttonStyle(NowPrimaryStyle()).padding(.top, 8)
                    .disabled(empty).opacity(empty ? 0.4 : 1)
                if empty, data != nil { SmallPrint("In dieser Zeit ist dafür noch nichts eingetragen. Wähle einen längeren Zeitraum oder schalte mehr ein.") }
            }
            .toolbar {
                SheetClose { dismiss() }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Fertig") { typing = false } }
            }
            .navigationDestination(isPresented: $show) { if let d = data { PhysioPreview(data: d, pick: pick) } }
        }
        .overlay(alignment: .top) { ToastView().padding(.top, 56) }
        .task(id: span) { data = PhysioData(await engine.json("GW_PHYSIO.data(\(span))")) }
    }

    private func choices(_ d: PhysioData) -> some View {
        LineCard {
            row("Schmerzverlauf", d.pains.isEmpty ? "" : d.pains.count == 1 ? "1 Eintrag" : "\(d.pains.count) Einträge", $pick.pain)
            RowLine()
            row("Reha-Übungen", d.reha.isEmpty ? "" : d.reha.count == 1 ? "1 Übung" : "\(d.reha.count) Übungen und wie oft gemacht", $pick.reha)
            RowLine()
            row("Training dieser Muskeln", d.load.isEmpty ? "" : "Übungen und Gewichte", $pick.load)
            RowLine()
            row("Deine Notizen", d.notes.isEmpty ? "" : d.notes.count == 1 ? "1 Notiz" : "\(d.notes.count) Notizen", $pick.notes)
            if !d.name.isEmpty {
                RowLine()
                SwitchRow(title: "Name auf dem Bericht", sub: d.name, on: $pick.name)
            }
        }
    }

    // Ohne Einträge ist der Schalter aus und sagt warum
    private func row(_ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
        let none: Bool = sub.isEmpty
        return SwitchRow(title: title, sub: none ? "Noch nichts eingetragen" : sub, on: none ? .constant(false) : on).disabled(none)
    }
}

// MARK: - Vorschau und Teilen

struct PhysioPreview: View {
    let data: PhysioData
    let pick: PhysioPick
    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State private var width: CGFloat = 340

    var body: some View {
        SettingsPage {
            PageSay(fact: "Fertig zum Mitnehmen.", meaning: "Eine Seite, schnell gelesen.")
            let scale: CGFloat = width / PhysioPaper.size.width
            PhysioPaper(data: data, pick: pick)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: width, height: PhysioPaper.size.height * scale, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: HomeTile.small, style: .continuous))
                .shadow(color: .black.opacity(0.1), radius: 14, y: 4)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            Button("Teilen oder drucken", action: share).buttonStyle(NowPrimaryStyle()).padding(.top, 8)
            Button("Noch etwas ändern") { dismiss() }.buttonStyle(PlainLinkStyle())
        }
        .onGeometryChange(for: CGFloat.self) { min(560, $0.size.width - 32) } action: { w in if w > 100 { width = w } }
        .onDisappear { try? FileManager.default.removeItem(at: Self.file) }
    }

    private static var file: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Bericht für die Physio.pdf") }

    private func share() {
        guard PhysioPaper.write(data, pick, to: Self.file), let top = GlowrepExtras.topController() else {
            engine.receive(["type": "toast", "text": "Der Bericht ließ sich gerade nicht erstellen"])
            return
        }
        let vc = UIActivityViewController(activityItems: [Self.file], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = top.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        top.present(vc, animated: true)
    }
}

// MARK: - Das Blatt, A4. Feste Größen und immer hell: es wird gedruckt.

struct PhysioPaper: View {
    static let size = CGSize(width: 595, height: 842)
    private static let ink = Color(red: 0.29, green: 0.42, blue: 0.56)
    private static let rule = Color(white: 0.86)
    let data: PhysioData
    let pick: PhysioPick

    @MainActor static func write(_ d: PhysioData, _ p: PhysioPick, to url: URL) -> Bool {
        var box = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return false }
        let r = ImageRenderer(content: PhysioPaper(data: d, pick: p))
        r.proposedSize = ProposedViewSize(size)
        r.render { _, draw in
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return FileManager.default.fileExists(atPath: url.path)
    }

    private var who: String {
        var parts: [String] = data.areas
        if pick.name, !data.name.isEmpty { parts.insert(data.name, at: 0) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Text(who)
                Spacer(minLength: 16)
                Text(data.range).fixedSize()
            }
            .font(.system(size: 10)).foregroundStyle(Glow.sub)
            headline
            if pick.pain, data.pains.count >= 2 {
                section("Schmerz, 0 bis 10") {
                    PainCurve(data: data, tint: Self.ink, grid: Self.rule, font: .system(size: 9), line: 1.6, height: 96)
                }
            }
            if pick.reha, !data.reha.isEmpty { reha }
            if pick.load, !data.load.isEmpty { load }
            if pick.notes, !data.notes.isEmpty { notes }
            if !question.isEmpty { ask }
            Spacer(minLength: 0)
            Text("Alle Werte selbst eingetragen, keine Diagnose. Erstellt mit celado am \(PhysioData.day(data.to)).")
                .font(.system(size: 9)).foregroundStyle(Glow.sub)
        }
        .padding(.horizontal, 44).padding(.vertical, 38)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color.white)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    private var question: String { pick.question.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var headline: some View {
        let lead: String = pick.pain && !data.lead.isEmpty ? data.lead : "Bericht aus dem Training."
        let gain: String = pick.load && !data.gain.isEmpty ? " " + data.gain : ""
        let a: Text = Text(lead).foregroundStyle(Color.black)
        let b: Text = Text(gain).foregroundStyle(Color.gray)
        return (a + b).font(.system(size: 20, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.black)
            content()
        }
    }

    // Zwei Listen teilen sich die Seite, eine allein darf länger sein. Passt nicht alles darauf, sagt die Überschrift das
    private var rows: Int { pick.reha && pick.load && !data.reha.isEmpty && !data.load.isEmpty ? 5 : 8 }
    private func title(_ t: String, _ n: Int) -> String { n > rows ? "\(t), \(rows) von \(n) Übungen" : t }

    private var reha: some View {
        section(title("Reha", data.reha.count)) {
            VStack(spacing: 0) {
                line("Übung", "Dosis", "Gemacht", head: true)
                ForEach(Array(data.reha.prefix(rows))) { r in
                    line(r.name, r.dose, data.trainings > 0 ? "in \(r.done) von \(data.trainings) \(data.trainings == 1 ? "Training" : "Trainings")" : "noch nicht")
                }
            }
        }
    }

    private var load: some View {
        section(title("Training dieser Muskeln", data.load.count)) {
            VStack(spacing: 0) {
                line("Übung", "Zu Beginn", "Zuletzt", head: true)
                ForEach(Array(data.load.prefix(rows))) { l in
                    line(l.id, l.before.isEmpty ? "nur einmal trainiert" : l.before, l.now)
                }
            }
        }
    }

    private var notes: some View {
        section(data.notes.count > 3 ? "Notizen, 3 von \(data.notes.count)" : "Notizen") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(data.notes.prefix(3))) { n in
                    Text("\(n.id): \(n.text)").font(.system(size: 10.5)).foregroundStyle(Color.black)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var ask: some View {
        HStack(spacing: 10) {
            Self.ink.frame(width: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text("Frage").font(.system(size: 10)).foregroundStyle(Glow.sub)
                Text(question).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.black)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ a: String, _ b: String, _ c: String, head: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                Text(a).frame(width: 205, alignment: .leading)
                Text(b).frame(width: 145, alignment: .leading)
                Text(c).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 10.5))
            .foregroundStyle(head ? Color.gray : Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 5)
            Self.rule.frame(height: 0.5)
        }
    }
}
