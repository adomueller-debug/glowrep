import SwiftUI
import UIKit

// Laufendes Training (Jonas 2026-12-03, Vorschlag 1–6):
// Nach „Start“ zeigt der Fitness-Tab alle Übungen des Tages in drei Teilen (Aufwärmen, Training, Reha).
// Jede Übung ist eine Karte mit Bild; die aktuelle ist aufgeklappt und zeigt die Sätze direkt zum Eintragen.
// Ein Tipp aufs Bild öffnet die Übungsseite mit Animation. Rechts überall derselbe Kreis zum Abhaken.
// Daten und Speichern laufen über window.GW in der Web-App (index.html).

struct LWRow {
    let lab: String
    let done: Bool
    let warm: Bool
    let values: [String]
}

struct LWItem: Identifiable {
    let id: String
    let kind: String      // "warm" oder "ex"
    let index: Int
    let ex: String
    let name: String
    let sub: String
    let fields: [String]
    let rows: [LWRow]
    let sets: Int
    let doneSets: Int
    let done: Bool
    var group: String? = nil       // Supersatz: gleiche Kennung = im Wechsel
    var groupName: String? = nil   // „Supersatz“, „Dreisatz“, „Zirkel“
}

struct LWBlock: Identifiable {
    let id: String        // w, t, r
    let title: String
    let items: [LWItem]
    let ended: Bool
    let from: Date?
    let to: Date?
}

struct LWModel {
    var title = ""
    var start: Date?
    var phase: String?
    var cur: String?
    var left = 0.0
    var total = 0.0
    var dur: [Double] = [0, 0, 0]
    var blocks: [LWBlock] = []
    var any = false
    var skipped = 0   // für heute entfernte Übungen (lassen sich wiederherstellen)
}

@MainActor
final class LiveWorkoutData: ObservableObject {
    @Published var model: LWModel?
    @Published var thumbs: [String: UIImage] = [:]
    private var pending: Task<Void, Never>?

    func schedule(_ engine: GlowrepEngine, delay: UInt64 = 150_000_000) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            await self?.load(engine)
        }
    }

    func load(_ engine: GlowrepEngine) async {
        guard let o = await engine.json("GW.model()") as? [String: Any] else { model = nil; return }
        func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        func date(_ v: Any?) -> Date? { let n = num(v); return n > 0 ? Date(timeIntervalSince1970: n / 1000) : nil }
        var m = LWModel()
        m.title = o["title"] as? String ?? ""
        m.start = date(o["start"])
        m.phase = o["phase"] as? String
        m.cur = o["cur"] as? String
        m.left = num(o["left"]); m.total = num(o["total"])
        m.dur = (o["dur"] as? [Any] ?? []).map { num($0) }
        m.any = o["any"] as? Bool ?? false
        m.skipped = Int(num(o["skipped"]))
        m.blocks = (o["blocks"] as? [[String: Any]] ?? []).map { b in
            let items: [LWItem] = (b["items"] as? [[String: Any]] ?? []).map { x in
                let kind = x["kind"] as? String ?? "ex"
                let i = Int(num(x["i"]))
                let rows: [LWRow] = (x["rows"] as? [[String: Any]] ?? []).map { r in
                    LWRow(lab: r["lab"] as? String ?? "", done: r["d"] as? Bool ?? false, warm: r["w"] as? Bool ?? false,
                          values: (r["v"] as? [Any] ?? []).map { "\($0)" })
                }
                let sets = max(1, Int(num(x["sets"])))
                let doneSets = kind == "warm" ? ((x["done"] as? Bool ?? false) ? 1 : 0) : Int(num(x["done"]))
                return LWItem(id: "\(kind):\(i)", kind: kind, index: i, ex: x["ex"] as? String ?? "", name: x["name"] as? String ?? "",
                              sub: x["sub"] as? String ?? "", fields: x["fields"] as? [String] ?? [], rows: rows,
                              sets: sets, doneSets: doneSets, done: doneSets >= sets,
                              group: x["g"] as? String, groupName: x["gt"] as? String)
            }
            return LWBlock(id: b["g"] as? String ?? "", title: b["t"] as? String ?? "", items: items,
                           ended: b["ended"] as? Bool ?? false, from: date(b["a"]), to: date(b["b"]))
        }
        model = m
        await loadThumbs(engine, m)
    }

    private func loadThumbs(_ engine: GlowrepEngine, _ m: LWModel) async {
        let missing = Array(Set(m.blocks.flatMap { $0.items.map(\.ex) }.filter { !$0.isEmpty && thumbs[$0] == nil }))
        guard !missing.isEmpty else { return }
        let list = missing.map { "\"\($0)\"" }.joined(separator: ",")
        guard let o = await engine.json("GW.thumbs([\(list)])") as? [String: Any] else { return }
        var t = thumbs
        for (k, v) in o { if let s = v as? String, let img = GlowrepEngine.image(fromDataURL: s) { t[k] = img } }
        thumbs = t
    }
}

struct LiveWorkout: View {
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared
    @Environment(\.glowZoom) private var zoom
    @StateObject private var data = LiveWorkoutData()
    @State private var opened: Set<String> = []
    @State private var closed: Set<String> = []
    @State private var ticks = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let m = data.model {
                    LiveClockCard(model: m)
                    ForEach(m.blocks) { b in block(b, m) }
                    if m.any {
                        Button { engine.js("openFinish()") } label: {
                            Label("Training abschließen", systemImage: "flag.checkered").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .glowStyle(prominent: true)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .padding(.top, 4)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 140)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .task { await data.load(engine) }
        .onReceive(engine.$app) { _ in data.schedule(engine) }
        .sensoryFeedback(.success, trigger: ticks)
    }

    // Ein Teil: Kopf mit Zeit, darunter die Übungen als Karten
    @ViewBuilder private func block(_ b: LWBlock, _ m: LWModel) -> some View {
        // Alle Teile in der Tagesfarbe (Graphit + Tagesfarbe), erledigt bleibt grün
        let color: Color = theme.day
        let doneCount = b.items.filter(\.done).count
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(b.title).font(.title3.weight(.bold))
                Text("\(doneCount)/\(b.items.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                blockTime(b, m, color)
            }
            .padding(.horizontal, 4)
            ForEach(Self.chunks(b.items), id: \.first!.id) { part in
                if part.count > 1 {
                    superset(part, m, color)
                } else {
                    card(part[0], m, color)
                }
            }
            if b.id == "w", m.phase == "w", !b.ended {
                Button { act("GW.endWarm()") } label: {
                    Label("Aufwärmen erledigt", systemImage: "checkmark").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false)
                .buttonBorderShape(.capsule)
            }
            if b.id == "t" { trainingTools(m) }
        }
    }

    // Auch während des Trainings: Übung hinzufügen und entfernte zurückholen (Jonas 2026-12-05)
    @ViewBuilder private func trainingTools(_ m: LWModel) -> some View {
        Button { act("GW.addEx()") } label: {
            Label("Übung hinzufügen", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
        }
        .glowStyle(prominent: false)
        .buttonBorderShape(.capsule)
        if m.skipped > 0 {
            Button { act("GW.unskip()") } label: {
                Text(m.skipped == 1 ? "1 entfernte Übung wiederherstellen" : "\(m.skipped) entfernte Übungen wiederherstellen")
                    .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
    }

    // benachbarte Übungen mit gleicher Supersatz-Kennung zusammenfassen
    static func chunks(_ items: [LWItem]) -> [[LWItem]] {
        var out: [[LWItem]] = []
        for it in items {
            if let g = it.group, let last = out.last?.last, last.group == g { out[out.count - 1].append(it) } else { out.append([it]) }
        }
        return out
    }

    // Supersatz: Karten in einer gemeinsamen Klammer, oben „Supersatz · im Wechsel“ und welche Runde läuft
    @ViewBuilder private func superset(_ part: [LWItem], _ m: LWModel, _ color: Color) -> some View {
        let round = min(part.map(\.doneSets).min() ?? 0, part.map(\.sets).max() ?? 1) + 1
        let total = part.map(\.sets).max() ?? 1
        let allDone = part.allSatisfy(\.done)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "link").font(.caption.weight(.bold)).foregroundStyle(color)
                Text(part[0].groupName ?? "Supersatz").font(.subheadline.weight(.semibold))
                Text("· im Wechsel").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if !allDone {
                    Text("Runde \(min(round, total)) von \(total)").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 6)
            ForEach(part) { it in card(it, m, color) }
        }
        .padding(6)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .leading) {
            Capsule().fill(color.opacity(0.85)).frame(width: 3).padding(.vertical, 40).offset(x: -1)
        }
    }

    @ViewBuilder private func blockTime(_ b: LWBlock, _ m: LWModel, _ color: Color) -> some View {
        if b.ended, let a = b.from, let e = b.to, e > a {
            Label("Erledigt · \(Self.minutes(e.timeIntervalSince(a)))", systemImage: "checkmark.circle.fill")
                .font(.footnote.weight(.semibold)).foregroundStyle(.green)
        } else if let a = b.from, b.to == nil, m.phase == b.id {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(a, style: .timer).monospacedDigit()
            }
            .font(.footnote.weight(.semibold)).foregroundStyle(color)
        } else if b.ended {
            Label("Erledigt", systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(.green)
        } else {
            let i = b.id == "w" ? 0 : b.id == "t" ? 1 : 2
            Text("ca. \(Self.minutes(m.dur.indices.contains(i) ? m.dur[i] : 0))").font(.footnote).foregroundStyle(.secondary)
        }
    }

    static func minutes(_ sec: Double) -> String {
        let m = max(1, Int((sec / 60).rounded()))
        return m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min"
    }

    private func isOpen(_ it: LWItem, _ m: LWModel) -> Bool {
        guard it.kind == "ex" else { return false }
        if opened.contains(it.id) { return true }
        return it.id == m.cur && !closed.contains(it.id)
    }

    private func toggle(_ it: LWItem, _ m: LWModel) {
        withAnimation(.snappy) {
            if isOpen(it, m) { opened.remove(it.id); closed.insert(it.id) } else { closed.remove(it.id); opened.insert(it.id) }
        }
    }

    // Eine Übung: Bild (öffnet die Übungsseite), Name, Ziel, rechts der Kreis
    @ViewBuilder private func card(_ it: LWItem, _ m: LWModel, _ color: Color) -> some View {
        let open = isOpen(it, m)
        let current = it.id == m.cur
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    GlowZoom.pending = "\(it.kind)-\(it.index)"
                    act("GW.open('\(it.kind)',\(it.index))")
                } label: {
                    ZStack {
                        if let img = data.thumbs[it.ex] {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 56, height: 56)
                    .background(Color(uiColor: .tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .zoomSource("\(it.kind)-\(it.index)", in: zoom)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(it.name) ansehen")
                Button { if it.kind == "ex" { toggle(it, m) } else { act("GW.open('warm',\(it.index))") } } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.name).font(.headline).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                            Text(it.kind == "ex" && it.doneSets > 0 ? "\(it.sub) · \(it.doneSets) von \(it.sets)" : it.sub)
                                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 4)
                        if it.kind == "ex" {
                            Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(open ? 180 : 0))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ProgressCheck(done: it.doneSets, total: it.sets, color: color) {
                    if it.kind == "warm" { act("GW.warm(\(it.index))") } else { act("GW.quick(\(it.index))") }
                    if !it.done { ticks += 1 }
                }
            }
            .contextMenu {
                if it.kind == "ex" {
                    Button { act("GW.swap(\(it.index))") } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") }
                }
                Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
            }
            if open { sets(it) }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            if current && !it.done {
                RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(color.opacity(0.55), lineWidth: 1.5)
            }
        }
    }

    // Sätze direkt in der Karte: Nummer, Werte, Haken
    @ViewBuilder private func sets(_ it: LWItem) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Satz").frame(width: 38)
                ForEach(Array(it.fields.enumerated()), id: \.offset) { _, f in Text(f).frame(maxWidth: .infinity) }
                Image(systemName: "checkmark").frame(width: 40)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(it.rows.enumerated()), id: \.offset) { j, r in
                HStack(spacing: 8) {
                    Button { act("GW.kind(\(it.index),\(j))") } label: {
                        Text(r.lab).font(.subheadline.weight(.bold)).monospacedDigit()
                            .frame(width: 38, height: 38)
                            .foregroundStyle(r.warm ? Color.orange : r.done ? Color.green : Color.secondary)
                            .background((r.warm ? Color.orange : r.done ? Color.green : Color.gray).opacity(0.14),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Satz-Art ändern")
                    ForEach(Array(r.values.enumerated()), id: \.offset) { k, v in
                        SetCell(value: v, done: r.done) { text in
                            engine.js("GW.val(\(it.index),\(j),\(k),\(jsString(text)))")
                        }
                    }
                    Button {
                        act("GW.tick(\(it.index),\(j))")
                        if !r.done { ticks += 1 }
                    } label: {
                        Image(systemName: "checkmark").font(.headline)
                            .frame(width: 40, height: 38)
                            .foregroundStyle(r.done ? Color.white : Color.secondary)
                            .background(r.done ? AnyShapeStyle(Color.green) : AnyShapeStyle(Color(uiColor: .tertiarySystemFill)),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.done ? "Haken entfernen" : "Satz abhaken")
                }
                .contextMenu {
                    Button { act("GW.kind(\(it.index),\(j))") } label: { Label("Satz-Art ändern", systemImage: "flame") }
                    Button(role: .destructive) { act("GW.del(\(it.index),\(j))") } label: { Label("Satz löschen", systemImage: "trash") }
                }
            }
            HStack(spacing: 10) {
                Button { act("GW.add(\(it.index))") } label: {
                    Label("Satz", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false)
                Button {
                    GlowZoom.pending = "ex-\(it.index)"
                    act("GW.open('ex',\(it.index))")
                } label: {
                    Label("Details", systemImage: "play.circle").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .glowStyle(prominent: false)
                Menu {
                    Button { act("GW.swap(\(it.index))") } label: { Label("Übung tauschen", systemImage: "arrow.triangle.2.circlepath") }
                    Button(role: .destructive) { remove(it) } label: { Label("Für heute entfernen", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(.subheadline.weight(.semibold)).frame(width: 28)
                }
                .glowStyle(prominent: false)
                .accessibilityLabel("Weitere Aktionen")
            }
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .padding(.top, 2)
        }
    }

    private func remove(_ it: LWItem) {
        withAnimation(.snappy) { opened.remove(it.id); closed.remove(it.id) }
        act("GW.rm('\(it.kind)',\(it.index))")
    }

    private func act(_ js: String) {
        engine.js("(function(){try{\(js);}catch(e){}})()")
        data.schedule(engine, delay: 60_000_000)
    }
}

// Derselbe Kreis für alles: einfache Übung = ein Tipp, Übung mit Sätzen = Ring (1 von 3 …)
struct ProgressCheck: View {
    let done: Int
    let total: Int
    var color: Color = .green
    let action: () -> Void

    var body: some View {
        let full = done >= total && total > 0
        Button(action: action) {
            ZStack {
                Circle().stroke(Color(uiColor: .tertiaryLabel), lineWidth: 2)
                if total > 1 && !full {
                    Circle().trim(from: 0, to: CGFloat(done) / CGFloat(max(1, total)))
                        .stroke(Color.green, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if done > 0 { Text("\(done)").font(.caption2.weight(.bold)).foregroundStyle(.green).monospacedDigit() }
                }
                if full {
                    Circle().fill(Color.green)
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(.white)
                }
            }
            .frame(width: 30, height: 30)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(full ? "Erledigt" : total > 1 ? "\(done) von \(total) Sätzen, nächsten Satz abhaken" : "Abhaken")
        .animation(.snappy, value: done)
    }
}

// Ein Wert im Satz (kg, Wdh, Sek …), direkt eintippen
struct SetCell: View {
    let value: String
    let done: Bool
    let onChange: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .foregroundStyle(done ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .focused($focused)
            .onAppear { text = value }
            .onChange(of: value) { _, v in if !focused { text = v } }
            .onChange(of: text) { _, v in if focused, v != value { onChange(v) } }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    if focused {
                        Spacer()
                        Button("Fertig") { focused = false }.fontWeight(.semibold)
                    }
                }
            }
    }
}

// Zeit-Karte: laufende Zeit groß, darunter Restzeit und der Balken je Teil (füllt sich mit)
struct LiveClockCard: View {
    let model: LWModel
    @EnvironmentObject var engine: GlowrepEngine
    @ObservedObject private var theme = GlowTheme.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
                    if let s = model.start {
                        Text(s, style: .timer)
                            .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
                Spacer()
                if let live = engine.live { LiveStopButton(node: live, side: 36) }
            }
            GeometryReader { g in
                let sum = max(1, model.blocks.reduce(0.0) { $0 + weight($1) })
                let avail = max(0, g.size.width - CGFloat(max(0, model.blocks.count - 1)) * 3)
                HStack(spacing: 3) {
                    ForEach(model.blocks) { b in
                        let c: Color = theme.day
                        let w = avail * CGFloat(weight(b) / sum)
                        ZStack(alignment: .leading) {
                            Capsule().fill(c.opacity(0.22))
                            Capsule().fill(c).frame(width: max(0, w * CGFloat(progress(b))))
                        }
                        .frame(width: w)
                    }
                }
            }
            .frame(height: 8)
            HStack {
                Text("Noch ca. \(LiveWorkout.minutes(model.left))").font(.subheadline.weight(.semibold))
                Spacer()
                Text("von ca. \(LiveWorkout.minutes(model.total))").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func weight(_ b: LWBlock) -> Double {
        let i = b.id == "w" ? 0 : b.id == "t" ? 1 : 2
        return max(60, model.dur.indices.contains(i) ? model.dur[i] : 60)
    }

    private func progress(_ b: LWBlock) -> Double {
        let total = b.items.reduce(0) { $0 + $1.sets }
        guard total > 0 else { return 0 }
        return min(1, Double(b.items.reduce(0) { $0 + min($1.doneSets, $1.sets) }) / Double(total))
    }
}

// MARK: - Schmerz-Abfrage am Ende (statt Schieberegler, der in der App fehlte)

struct PainCheck: View {
    let node: UINode
    @EnvironmentObject var engine: GlowrepEngine
    @State private var value = 1

    private var light: (String, Color, String) {
        value <= 2 ? ("Grün", .green, "Normal weitertrainieren. Gewicht steigern ist erlaubt.")
        : value <= 4 ? ("Gelb", .orange, "Gewicht halten, nicht steigern. Morgen früh muss es wieder wie vorher sein, sonst gilt Rot.")
        : ("Rot", .red, "Nächstes Mal 20–30 % leichter oder eine Variante wählen und die Physios informieren.")
    }

    var body: some View {
        let l = light
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Image(systemName: "cross.case.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 56, height: 56).background(Color.red.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(node.str("q") ?? "Wie hat es sich angefühlt?").font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Text("Höchster Schmerz während oder direkt nach dem Training").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.top, 8)
            VStack(spacing: 4) {
                Text("\(value)").font(.system(size: 76, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(l.1).contentTransition(.numericText(value: Double(value)))
                Text("Ampel \(l.0)").font(.headline).foregroundStyle(l.1)
            }
            HStack(spacing: 4) {
                ForEach(0...10, id: \.self) { i in
                    let c: Color = i <= 2 ? .green : i <= 4 ? .orange : .red
                    Button { withAnimation(.snappy) { value = i } } label: {
                        Text("\(i)").font(.subheadline.weight(.bold)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(value == i ? Color.white : c)
                            .background(value == i ? c : c.opacity(0.13), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(l.2).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(14)
                .background(l.1.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Button {
                engine.js("(function(){var r=document.getElementById('painR');if(r){r.value=\(value);painUI(\(value));}var b=document.getElementById('painSave');if(b)b.click();})()")
            } label: {
                Text("Speichern und Zusammenfassung ansehen").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .glowStyle(prominent: true)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .padding(.horizontal, 4)
        .sensoryFeedback(.selection, trigger: value)
        .onAppear { value = Int(node.num("v") ?? 1) }
    }
}

// MARK: - Zusammenfassung nach dem Training: Kopf, Kennzahlen, Rekorde

struct SummaryHead: View {
    let node: UINode

    var body: some View {
        let fresh = node.bool("fresh")
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: fresh ? "checkmark" : "figure.strengthtraining.traditional")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(fresh ? Color.white : Glow.onInk)
                    .frame(width: 56, height: 56)
                    .background(fresh ? Color.green : Glow.ink, in: Circle())
                    .symbolEffect(.bounce, value: fresh)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fresh ? "\(node.str("day") ?? "Training") geschafft" : (node.str("day") ?? "Training"))
                        .font(.title.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                    Text([node.str("focus"), node.str("when")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            // Bestwerte zuerst: das ist die Belohnung
            let recs = node.list("recs")
            if !recs.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label(recs.count == 1 ? "Neuer Rekord" : "\(recs.count) neue Rekorde", systemImage: "trophy.fill")
                        .font(.headline).foregroundStyle(.green)
                    ForEach(Array(recs.enumerated()), id: \.offset) { _, r in
                        HStack {
                            Text(r.str("n") ?? "").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(r.str("v") ?? "").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.green)
                        }
                    }
                }
                .padding(14)
                .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            // Ruhige Kennzahlen: alle in Graphit, Kalorien nur, wenn der Wert aussagekräftig ist
            let kcal = Int(node.num("kcal") ?? 0)
            HStack(spacing: 8) {
                stat("clock", Self.hm(node.num("min") ?? 0), "Dauer")
                stat("square.stack.3d.up", "\(Int(node.num("sets") ?? 0))", "Sätze")
                stat("scalemass", Self.kg(node.num("vol") ?? 0), "Volumen")
                if kcal >= 20 { stat("flame", "\(kcal)", node.bool("est") ? "kcal (ca.)" : "kcal") }
            }
            if !node.has("cmp"), let line = compare {
                Label(line.text, systemImage: line.up ? "arrow.up.right" : "arrow.down.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(line.up ? Color.green : Color.secondary)
            }
            if let p = node.num("pain") {
                let c: Color = p <= 2 ? .green : p <= 4 ? .orange : .red
                Label("Schmerz \(Int(p))/10", systemImage: "cross.case.fill").font(.subheadline.weight(.semibold)).foregroundStyle(c)
            }
            SummaryMuscles(node: node)
            SummaryCompare(node: node)
        }
        .padding(.top, 6)
    }

    // Volumen im Vergleich zum letzten gleichen Trainingstag (pvol aus der Web-App)
    private var compare: (text: String, up: Bool)? {
        guard let p = node.num("pvol"), p > 0, let v = node.num("vol"), v > 0 else { return nil }
        let d = Int(((v - p) / p * 100).rounded())
        guard abs(d) >= 1 else { return ("Volumen wie beim letzten \(node.str("day") ?? "Mal")", true) }
        return ("\(d > 0 ? "+" : "−")\(abs(d)) % Volumen zum letzten \(node.str("day") ?? "Mal")", d > 0)
    }

    private func stat(_ sf: String, _ v: String, _ l: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: sf).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
            Text(v).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(l).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    static func hm(_ m: Double) -> String {
        let n = Int(m.rounded())
        return n >= 60 ? "\(n / 60):\(String(format: "%02d", n % 60)) h" : "\(n) min"
    }

    static func kg(_ v: Double) -> String {
        v >= 1000 ? String(format: "%.1f t", v / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int(v)) kg"
    }
}


// MARK: - Zusammenfassung: trainierte Muskeln auf der Figur aus der Muskel-Erholung (Mann/Frau)
// Hauptmuskeln kräftig orange, mitarbeitende Muskeln hell orange, der Rest grau (Jonas 2026-12-08)

struct SummaryMuscles: View {
    let node: UINode
    @AppStorage(MuscleFigure.key) private var figure = "auto"

    static let map: [String: String] = [
        "chest": "chest", "delt": "delt", "rdelt": "delt", "bi": "bi", "tri": "tri", "abs": "abs", "oblique": "abs",
        "lat": "back", "upback": "back", "ltrap": "back", "erector": "erector", "glute": "glute",
        "quad": "quad", "adduct": "quad", "ham": "ham", "calf": "calf",
    ]
    static let names: [String: String] = [
        "chest": "Brust", "delt": "Schultern", "bi": "Bizeps", "tri": "Trizeps", "back": "Rücken", "erector": "Unterer Rücken",
        "abs": "Bauch", "glute": "Po", "quad": "Oberschenkel", "ham": "Beinbeuger", "calf": "Waden",
    ]
    static let order = ["chest", "delt", "back", "bi", "tri", "abs", "erector", "glute", "quad", "ham", "calf"]
    static let light = Color(red: 1, green: 0.72, blue: 0.52)

    var body: some View {
        let main = Set(node.strings("main").compactMap { Self.map[$0] })
        let help = Set(node.strings("help").compactMap { Self.map[$0] }).subtracting(main)
        let sex = MuscleFigure.resolve(figure)
        if !main.isEmpty || !help.isEmpty {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    Image("mr_\(sex)_body_base").resizable().scaledToFit()
                    ForEach(Self.order.filter { help.contains($0) }, id: \.self) { g in
                        Image("mr_\(sex)_body_\(g)_l").resizable().scaledToFit()
                    }
                    ForEach(Self.order.filter { main.contains($0) }, id: \.self) { g in
                        Image("mr_\(sex)_body_\(g)_o").resizable().scaledToFit()
                    }
                }
                .padding(6)
                .frame(width: 150, height: 196)
                .background(RadialGradient(colors: [Color(uiColor: .systemBackground), Color(uiColor: .tertiarySystemFill)], center: .center, startRadius: 20, endRadius: 140),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Trainierte Muskeln").font(.headline)
                    group("Hauptarbeit", .orange, main)
                    group("Haben mitgeholfen", Self.light, help)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    @ViewBuilder private func group(_ title: String, _ color: Color, _ ids: Set<String>) -> some View {
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(Self.order.filter { ids.contains($0) }.compactMap { Self.names[$0] }.joined(separator: ", "))
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Zusammenfassung: Vergleich zum letzten gleichen Trainingstag als Balken (heute gegen damals)

struct SummaryCompare: View {
    let node: UINode

    var body: some View {
        if let c = node.node("cmp") {
            let vol = node.num("vol") ?? 0, sets = node.num("sets") ?? 0, min = node.num("min") ?? 0
            let pVol = c.num("vol") ?? 0, pSets = c.num("sets") ?? 0, pMin = c.num("min") ?? 0
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Im Vergleich").font(.headline)
                    Spacer()
                    Text("zum \(c.str("date") ?? "letzten Mal")").font(.subheadline).foregroundStyle(.secondary)
                }
                row("Volumen", now: vol, then: pVol, text: SummaryHead.kg(vol), thenText: SummaryHead.kg(pVol),
                    delta: vol == pVol ? "gleich" : "\(vol > pVol ? "+" : "−")\(SummaryHead.kg(abs(vol - pVol)))", good: vol >= pVol)
                row("Sätze", now: sets, then: pSets, text: "\(Int(sets))", thenText: "\(Int(pSets))",
                    delta: sets == pSets ? "gleich" : "\(sets > pSets ? "+" : "−")\(Int(abs(sets - pSets)))", good: sets >= pSets)
                if abs(min - pMin) >= 2 {
                    // kürzer ist weder gut noch schlecht: neutral
                    row("Dauer", now: min, then: pMin, text: SummaryHead.hm(min), thenText: SummaryHead.hm(pMin),
                        delta: "\(Int(abs(min - pMin).rounded())) min \(min < pMin ? "kürzer" : "länger")", good: nil)
                }
                let ups = c.list("ups")
                if !ups.isEmpty {
                    Divider()
                    Label("Gesteigert", systemImage: "arrow.up.right").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    ForEach(Array(ups.prefix(4).enumerated()), id: \.offset) { _, u in
                        HStack {
                            Text(u.str("n") ?? "").font(.subheadline)
                            Spacer()
                            Text(u.str("v") ?? "").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(.green)
                        }
                    }
                    if ups.count > 4 { Text("und \(ups.count - 4) weitere").font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func row(_ title: String, now: Double, then: Double, text: String, thenText: String, delta: String, good: Bool?) -> some View {
        let top = max(now, then, 0.0001)
        let tint: Color = good == nil ? .secondary : (good! ? .green : .orange)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(delta).font(.caption.weight(.bold)).monospacedDigit().foregroundStyle(tint)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(tint.opacity(0.12), in: Capsule())
            }
            bar("Heute", text, now / top, Glow.ink)
            bar(nil, thenText, then / top, Color(uiColor: .systemGray3))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): heute \(text), damals \(thenText), \(delta)")
    }

    private func bar(_ label: String?, _ value: String, _ f: Double, _ color: Color) -> some View {
        HStack(spacing: 8) {
            GeometryReader { g in
                Capsule().fill(color).frame(width: max(6, g.size.width * f), height: 8)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 10)
            Text(value).font(.caption.weight(label == nil ? .regular : .semibold)).monospacedDigit()
                .foregroundStyle(label == nil ? Color.secondary : Color.primary)
                .frame(width: 64, alignment: .trailing)
        }
    }
}
