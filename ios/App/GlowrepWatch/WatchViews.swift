import SwiftUI
import WatchKit

// Ansichten der Watch-App im celado-Stil: schwarz, Systemschrift, iOS-Farben,
// große Tippflächen, Zahlen gerundet und gleich breit.

struct WatchRootView: View {
    @Environment(WatchModel.self) private var model
    @Environment(WatchWorkout.self) private var workout

    var body: some View {
        Group {
            if let s = workout.summary {
                SummaryView(summary: s)
            } else if workout.running || (model.plan?.live == 1 && model.endedSid == nil) {
                WorkoutPager()
            } else {
                StartView()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: workout.running)
    }
}

// MARK: - Start

struct StartView: View {
    @Environment(WatchModel.self) private var model
    @Environment(WatchWorkout.self) private var workout

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let tf = model.plan?.tf, let stage = TagesformView.stages.firstIndex(where: { $0.key == tf }) {
                    TagesformView(stage: stage, next: model.hasPlan ? nil : model.plan?.tfNext)
                        .padding(.top, 2)
                } else {
                    Image(systemName: "bolt.heart.fill")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [.glowOrange, .glowHeart], startPoint: .top, endPoint: .bottom))
                        .padding(.top, 4)
                }
                if let p = model.plan, model.hasPlan {
                    VStack(spacing: 2) {
                        Text([p.day, p.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.headline)
                            .multilineTextAlignment(.center)
                        Text("\(model.items.count) Übungen · \(model.totalSets) Sätze")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        // Empfehlung von heute aus Erholung und Befinden (iPhone)
                        if let l = p.lvl, l != 1 {
                            Text(l >= 2 ? "Heute gut erholt: +5 % möglich" : l == 0 ? "Heute leichter: −10 %, ein Satz weniger" : "Heute lieber Pause")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(l >= 2 ? Color.glowGreen : Color.glowOrange)
                                .multilineTextAlignment(.center)
                        }
                    }
                } else {
                    Text(model.plan == nil ? "Öffne celado auf dem iPhone, dann erscheint hier dein Plan." : "Heute ist kein Training geplant.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                Button {
                    Task { await model.startWorkout(tellPhone: true) }
                } label: {
                    Group {
                        if workout.starting {
                            ProgressView()
                        } else {
                            Label("Training starten", systemImage: "play.fill")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.glowGreen)
                .disabled(workout.starting)
                if let problem = workout.problem {
                    Text(problem).font(.footnote).foregroundStyle(.glowOrange).multilineTextAlignment(.center)
                }
                // Bewegungsdaten, die noch nicht auf dem iPhone sind
                if model.waitingRecordings > 0 {
                    Text(model.waitingRecordings == 1 ? "1 Aufzeichnung wartet aufs iPhone" : "\(model.waitingRecordings) Aufzeichnungen warten aufs iPhone")
                        .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Jetzt senden") { model.sendRecordings() }.font(.footnote)
                }
            }
            .padding(.horizontal, 4)
        }
        .onAppear { model.refreshWaiting() }
        .navigationTitle("celado")
    }
}

/// Tagesform als Wort mit vier Segmenten, nur das aktive farbig (Health-Ideen Punkt 6, Jonas 2026-12-19)
struct TagesformView: View {
    static let stages: [(key: String, word: String, color: Color)] = [
        ("schonen", "Schonen", .glowOrange),
        ("locker", "Locker", Color(red: 1, green: 0.84, blue: 0.04)),
        ("bereit", "Bereit", .glowGreen),
        ("vollekraft", "Volle Kraft", Color(red: 0.39, green: 0.82, blue: 1)),
    ]
    let stage: Int
    var next: String?

    var body: some View {
        let s = Self.stages[stage]
        VStack(spacing: 4) {
            Text("Tagesform").font(.caption2).foregroundStyle(.secondary)
            Text(s.word)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(s.color)
            HStack(spacing: 3) {
                ForEach(0..<Self.stages.count, id: \.self) { i in
                    Capsule().fill(i == stage ? s.color : Color.white.opacity(0.15)).frame(height: 4)
                }
            }
            .padding(.horizontal, 18)
            if let next, !next.isEmpty {
                Text("Nächstes: \(next)").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Tagesform: \(s.word)")
    }
}

// MARK: - Während des Trainings: Steuerung | Satz | Plan

struct WorkoutPager: View {
    @Environment(WatchModel.self) private var model
    @State private var page = 1

    var body: some View {
        TabView(selection: $page) {
            ControlsView().tag(0)
            SetPage().tag(1)
            PlanListView(onPick: { page = 1 }).tag(2)
        }
        .tabViewStyle(.page)
        .overlay(alignment: .top) { HRWarnBanner() }
        // „Satz erkannt“ holt immer die Satz-Seite nach vorn (man soll nicht erst wischen müssen)
        .onChange(of: model.pending?.ref) { _, ref in
            if ref != nil, page != 1 { withAnimation(.snappy) { page = 1 } }
        }
    }
}

/// Puls lange sehr hoch: verschwindet nach 20 Sekunden von selbst (WatchModel), Tippen blendet aus
struct HRWarnBanner: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        if let text = model.hrWarn {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "heart.fill").foregroundStyle(Color.glowHeart)
                Text(text).font(.caption2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 4)
            .onTapGesture { model.dismissHRWarn() }
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

struct SetPage: View {
    @Environment(WatchModel.self) private var model

    /// Welche Ansicht gerade dran ist (für den weichen Übergang)
    private var stage: String {
        if let p = model.pending { return "det-" + p.ref }
        if model.resting { return "rest" }
        if let cur = model.current { return "set-" + cur.id }
        return model.hasPlan ? "done" : "none"
    }

    var body: some View {
        ZStack {
            content
                .id(stage)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
        .animation(.snappy(duration: 0.3), value: stage)
    }

    @ViewBuilder private var content: some View {
        if let p = model.pending {
            DetectView(pending: p)
        } else if model.resting {
            RestView()
        } else if let cur = model.current {
            SetEntryView(item: cur)
        } else if model.hasPlan {
            AllDoneView()
        } else {
            NoPlanView()
        }
    }
}

struct HeartBadge: View {
    @Environment(WatchWorkout.self) private var workout
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart.fill").foregroundStyle(Color.glowHeart)
            Text(workout.heartRate > 0 ? "\(Int(workout.heartRate))" : "–")
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .font(.footnote.weight(.semibold))
        .animation(.snappy, value: Int(workout.heartRate))
    }
}

// MARK: Satz eintragen

struct SetEntryView: View {
    @Environment(WatchModel.self) private var model
    let item: WatchItem
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Satz \(min(model.done(item) + 1, item.sets))/\(item.sets)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.glowAccent)
                    .contentTransition(.numericText())
                Spacer()
                MovingBadge()
                HeartBadge()
            }
            RecognizedBanner()
            if item.g != nil {
                Label("Supersatz", systemImage: "link")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.glowAccent)
            }
            Text(item.n)
                .font(.headline)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !item.target.isEmpty {
                Text("Ziel \(item.target)\(item.unitWord.isEmpty ? "" : " " + item.unitWord)\(item.side == 1 ? " / Seite" : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            LiveOrFields(item: item, focused: $focused)
            Spacer(minLength: 0)
            Button {
                model.logSet()
            } label: {
                Label("Satz fertig", systemImage: "checkmark")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.glowGreen)
        }
        .padding(.horizontal, 2)
        .onAppear {
            model.refreshValues()
            if focused == nil { focused = item.fields.first?.key }
        }
    }
}

/// Während des Satzes die gezählten Wiederholungen groß, sonst die Werte (eigene Ansicht: nur sie zeichnet bei jeder Wiederholung neu)
struct LiveOrFields: View {
    @Environment(WatchModel.self) private var model
    let item: WatchItem
    var focused: FocusState<String?>.Binding

    var body: some View {
        if model.moving && model.autoDetect && model.liveReps > 0 {
            LiveRepsView(reps: model.liveReps)
                .transition(.opacity)
        } else {
            HStack(spacing: 6) {
                ForEach(item.fields) { f in
                    CrownPill(field: f, focused: focused)
                }
            }
            .transition(.opacity)
        }
    }
}

/// Ein Wert, den man antippt und mit der Krone dreht (Gewicht in 2,5-kg-Schritten)
struct CrownPill: View {
    @Environment(WatchModel.self) private var model
    let field: WatchField
    var focused: FocusState<String?>.Binding
    /// Wird nach jeder Änderung gerufen (Meldung „Satz erkannt“: Timer anhalten)
    var onChange: (() -> Void)? = nil

    var body: some View {
        ValuePill(field: field, value: binding, selected: focused.wrappedValue == field.key)
            .focusable(true)
            .focused(focused, equals: field.key)
            .digitalCrownRotation(binding, from: 0, through: field.max, by: field.step,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onTapGesture { focused.wrappedValue = field.key }
    }

    private var binding: Binding<Double> {
        Binding(
            get: { model.values[field.key] ?? 0 },
            set: { new in
                let v = max(0, (new / field.step).rounded() * field.step)
                guard v != model.values[field.key] else { return }
                model.values[field.key] = v
                onChange?()
            }
        )
    }
}

/// Wellenform, solange sich die Uhr rhythmisch bewegt und noch keine Wiederholung gezählt ist
struct MovingBadge: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        if model.moving && model.autoDetect && model.detectable && model.liveReps == 0 {
            Image(systemName: "waveform")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.glowAccent)
                .symbolEffect(.variableColor.iterative, options: .repeating)
                .accessibilityLabel("Bewegung erkannt")
        }
    }
}

struct ValuePill: View {
    let field: WatchField
    @Binding var value: Double
    let selected: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(Self.format(value, step: field.step))
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
                .animation(.snappy(duration: 0.2), value: value)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(field.label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(selected ? 0.16 : 0.09)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(selected ? Color.glowAccent : .clear, lineWidth: 2))
        .animation(.snappy(duration: 0.2), value: selected)
        .accessibilityLabel("\(Self.format(value, step: field.step)) \(field.label)")
        .accessibilityHint("Mit der Krone ändern")
    }

    static func format(_ v: Double, step: Double) -> String {
        if v == v.rounded() { return String(Int(v)) }
        var t = String(format: "%.2f", v)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t.replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: Live zählen und erkannte Übung (Phase 3/4)

/// Große Zahl während des Satzes; jede Wiederholung tippt kurz ans Handgelenk
struct LiveRepsView: View {
    let reps: Int
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(reps)")
                .font(.system(size: 48, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(reps)))
                .animation(.snappy, value: reps)
            Text("Wdh").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("\(reps) Wiederholungen")
    }
}

/// „Erkannt: Bizeps-Curl“ / „Neu: Goblet Squat“, verschwindet nach 15 Sekunden von selbst (WatchModel)
struct RecognizedBanner: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        if let r = model.recognized {
            HStack(spacing: 4) {
                Image(systemName: r.addedID == nil ? "sparkles" : "plus.circle.fill").foregroundStyle(Color.glowAccent)
                Text(r.text).font(.caption2.weight(.semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 2)
                Button("Falsch") { model.undoRecognized() }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.glowAccent)
            }
            .transition(.opacity)
        }
    }
}

// MARK: Satz erkannt (Jonas 2026-12-19): Meldung mit Timer, „Stimmt“ trägt sofort ein, sonst nach Ablauf

struct DetectView: View {
    @Environment(WatchModel.self) private var model
    let pending: WatchModel.PendingSet
    @FocusState private var focused: String?
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "waveform.badge.checkmark")
                Text("Satz erkannt")
                Spacer()
                HeartBadge()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color.glowGreen)
            // Falsche Übung? Antippen und aus dem Training wählen
            Button { choosing = true } label: {
                HStack(spacing: 4) {
                    Text(pending.name)
                        .font(.headline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.glowAccent)
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Andere Übung wählen")
            if let item = model.items.first(where: { $0.ex == pending.ex }) {
                HStack(spacing: 6) {
                    ForEach(item.fields) { f in
                        CrownPill(field: f, focused: $focused, onChange: { model.pendingEdited() })
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button {
                    model.rejectPending()
                } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .tint(Color.white.opacity(0.4))
                .accessibilityLabel("Kein Satz")
                Button {
                    model.confirmPending()
                } label: {
                    Label("Stimmt", systemImage: "checkmark")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.glowGreen)
                .overlay(alignment: .bottom) { CountdownLine(until: pending.until, total: WatchModel.confirmSeconds) }
                .layoutPriority(1)
            }
            Text(pending.until == nil ? "Wartet auf dich" : "Wird gleich eingetragen")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 2)
        .onAppear { focused = "reps" }
        .sheet(isPresented: $choosing) {
            List {
                ForEach(model.items.filter { model.done($0) < $0.sets || $0.ex == pending.ex }) { item in
                    Button {
                        model.changePendingExercise(item)
                        choosing = false
                    } label: {
                        HStack {
                            Text(item.n).font(.footnote.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            if item.ex == pending.ex { Image(systemName: "checkmark").foregroundStyle(Color.glowGreen) }
                        }
                    }
                }
            }
            .navigationTitle("Welche Übung?")
        }
    }
}

/// Schmaler Strich unter „Stimmt“, der bis zum Eintragen abläuft. Nur er zeichnet laufend neu.
struct CountdownLine: View {
    let until: Date?
    let total: Double

    var body: some View {
        if let until {
            TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
                let left = max(0, until.timeIntervalSince(ctx.date)) / max(total, 1)
                GeometryReader { g in
                    Capsule().fill(Color.white.opacity(0.85))
                        .frame(width: g.size.width * left, height: 3)
                }
                .frame(height: 3)
                .padding(.horizontal, 12)
                .padding(.bottom, 3)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: Pause

struct RestView: View {
    @Environment(WatchModel.self) private var model
    @State private var editing = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                // Letzter Satz: nachträglich ändern (falsch erkannt oder falsch eingestellt)
                if let last = model.lastSet {
                    LastSetRow(last: last) { editing = true }
                }
                RestRing()
                    .frame(height: 96)
                if let n = model.next {
                    Text("Weiter: \(n.n) · Satz \(min(model.done(n) + 1, n.sets))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Button("+30 s") { model.addRest(30) }
                    Button("Los") { model.restOver(haptic: false) }.tint(.glowAccent)
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .sheet(isPresented: $editing) { EditLastSetView() }
    }
}

/// „✓ Satz 2 · 8 × 60 kg“ mit „Ändern“
struct LastSetRow: View {
    let last: WatchModel.LoggedSet
    let edit: () -> Void

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 6) {
                Image(systemName: last.auto ? "waveform.badge.checkmark" : "checkmark.circle.fill")
                    .foregroundStyle(Color.glowGreen)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Satz \(last.number) · \(last.name)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(Self.values(last))
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                }
                Spacer(minLength: 2)
                Image(systemName: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(Color.glowAccent)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.09)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Letzter Satz \(Self.values(last)), ändern")
    }

    static func values(_ l: WatchModel.LoggedSet) -> String {
        var parts: [String] = []
        if let r = l.reps { parts.append("\(Int(r)) \(l.type == "carry" ? "m" : "Wdh")") }
        if let kg = l.kg, kg > 0 { parts.append(ValuePill.format(kg, step: 2.5) + " kg") }
        if let s = l.sec { parts.append("\(Int(s)) Sek") }
        if let m = l.min { parts.append("\(Int(m)) Min") }
        return parts.isEmpty ? "eingetragen" : parts.joined(separator: " · ")
    }
}

/// Ring und Uhrzeit der Pause: nur diese Ansicht zeichnet jede Sekunde neu, mit weicher Bewegung dazwischen
struct RestRing: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let end = model.restEnd ?? ctx.date
            let diff = end.timeIntervalSince(ctx.date)
            let over = diff < 0
            // eine Sekunde vorausrechnen und linear dorthin laufen: der Ring gleitet statt zu springen
            let ahead = max(0, diff - 1) / max(model.restTotal, 1)
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 7)
                Circle()
                    .trim(from: 0, to: over ? 1 : CGFloat(ahead))
                    .stroke(over ? Color.red : Color.glowAccent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: ahead)
                VStack(spacing: 0) {
                    Text(over ? "Los geht’s" : "Pause").font(.caption2).foregroundStyle(over ? Color.red : .secondary)
                    Text(Self.clock(diff))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: !over))
                        .foregroundStyle(over ? Color.red : .primary)
                }
            }
        }
    }

    // „1:05“ oder nach Ablauf „−0:12“
    static func clock(_ t: TimeInterval) -> String {
        let s = t >= 0 ? Int(t.rounded(.up)) : Int((-t).rounded(.down))
        return (t < 0 && s > 0 ? "−" : "") + String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Letzten Satz ändern: Werte mit der Krone, „Satz löschen“ wenn es keiner war
struct EditLastSetView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: String?

    var body: some View {
        ScrollView {
            if let last = model.lastSet {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Satz \(last.number) · \(last.name)")
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        ForEach(fields(last)) { f in
                            ValuePill(field: f, value: binding(f, last), selected: focused == f.key)
                                .focusable(true)
                                .focused($focused, equals: f.key)
                                .digitalCrownRotation(binding(f, last), from: 0, through: f.max, by: f.step,
                                                      sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                                .onTapGesture { focused = f.key }
                        }
                    }
                    Button("Fertig") { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(.glowAccent)
                    Button(role: .destructive) {
                        model.undoLast()
                        dismiss()
                    } label: {
                        Label("Satz löschen", systemImage: "trash").frame(maxWidth: .infinity)
                    }
                }
                .onAppear { focused = fields(last).first?.key }
            }
        }
    }

    private func fields(_ l: WatchModel.LoggedSet) -> [WatchField] {
        WatchItem(i: 0, ex: l.ex, n: l.name, t: l.type, sets: 1, done: 0, target: "", rest: 0).fields
    }

    private func value(_ key: String, _ l: WatchModel.LoggedSet) -> Double {
        switch key {
        case "kg": return l.kg ?? 0
        case "reps": return l.reps ?? 0
        case "sec": return l.sec ?? 0
        default: return l.min ?? 0
        }
    }

    // Jede Änderung geht sofort ans iPhone (upd); die Krone liefert Zwischenwerte, daher nur echte Schritte senden
    private func binding(_ f: WatchField, _ l: WatchModel.LoggedSet) -> Binding<Double> {
        Binding(
            get: { value(f.key, model.lastSet ?? l) },
            set: { new in
                let v = max(0, (new / f.step).rounded() * f.step)
                if v != value(f.key, model.lastSet ?? l) { model.editLast(f.key, v) }
            }
        )
    }
}

struct AllDoneView: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(Color.glowGreen)
            Text("Alle Übungen erledigt").font(.headline).multilineTextAlignment(.center)
            Text("Wisch nach links, um das Workout zu beenden.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

struct NoPlanView: View {
    @Environment(WatchWorkout.self) private var workout
    @Environment(WatchModel.self) private var model
    var body: some View {
        VStack(spacing: 8) {
            if workout.running && model.recognizeExercise && model.autoDetect {
                if model.moving && model.liveReps > 0 {
                    LiveRepsView(reps: model.liveReps)
                    Text("Übung wird erkannt …").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Image(systemName: "figure.strengthtraining.traditional").font(.system(size: 34)).foregroundStyle(Color.glowAccent)
                    Text("Leg einfach los. Die Uhr erkennt die Übung und fügt sie hinzu.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                HeartBadge()
            } else {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill").foregroundStyle(Color.glowHeart)
                Text(workout.heartRate > 0 ? "\(Int(workout.heartRate))" : "–")
                    .font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            Text("Öffne celado auf dem iPhone, dann erscheint hier dein Plan.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }
}

// MARK: Steuerung (links)

struct ControlsView: View {
    @Environment(WatchModel.self) private var model
    @Environment(WatchWorkout.self) private var workout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let start = workout.startDate {
                    Text(start, style: .timer)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(workout.paused ? Color.glowOrange : Color.glowGreen)
                }
                HStack(spacing: 12) {
                    Label(workout.heartRate > 0 ? "\(Int(workout.heartRate))" : "–", systemImage: "heart.fill")
                        .foregroundStyle(Color.glowHeart)
                    Label("\(Int(workout.energy)) kcal", systemImage: "flame.fill")
                        .foregroundStyle(Color.glowOrange)
                }
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                if let problem = workout.problem {
                    Text(problem).font(.caption2).foregroundStyle(Color.glowOrange)
                }
                if model.hasPlan {
                    Text("\(model.doneSets) von \(model.totalSets) Sätzen")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Group {
                    Toggle("Sätze erkennen", isOn: Bindable(model).autoDetect)
                    if model.autoDetect {
                        Toggle("Nach 10 s eintragen", isOn: Bindable(model).autoLog)
                        Toggle("Übung erkennen", isOn: Bindable(model).recognizeExercise)
                    }
                    Toggle("Bewegung aufzeichnen", isOn: Bindable(model).recordMotion)
                }
                .font(.footnote)
                .tint(.glowAccent)
                if model.waitingRecordings > 0 {
                    Text(model.waitingRecordings == 1 ? "1 Aufzeichnung wartet aufs iPhone" : "\(model.waitingRecordings) Aufzeichnungen warten aufs iPhone")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("Jetzt senden") { model.sendRecordings() }
                        .font(.footnote)
                }
                if workout.running {
                    HStack(spacing: 6) {
                        Button {
                            workout.togglePause()
                        } label: {
                            IconSwap(workout.paused) { off in Image(systemName: off ? "play.fill" : "pause.fill") }.frame(maxWidth: .infinity)
                        }
                        .tint(.glowOrange)
                        .accessibilityLabel(workout.paused ? "Fortsetzen" : "Pausieren")
                        Button {
                            Task { await model.finishWorkout(tellPhone: true) }
                        } label: {
                            Image(systemName: "xmark").frame(maxWidth: .infinity)
                        }
                        .tint(.red)
                        .accessibilityLabel("Workout beenden")
                    }
                    Text("Pausieren · Beenden").font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                } else {
                    Button {
                        Task { await model.startWorkout(tellPhone: true) }
                    } label: {
                        if workout.starting {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Label("Workout starten", systemImage: "heart.fill").frame(maxWidth: .infinity)
                        }
                    }
                    .tint(.glowHeart)
                    .disabled(workout.starting)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

// MARK: Plan (rechts)

struct PlanListView: View {
    @Environment(WatchModel.self) private var model
    var onPick: () -> Void

    var body: some View {
        List {
            if !model.hasPlan {
                Text("Noch kein Plan vom iPhone.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(model.items) { item in
                let d = min(model.done(item), item.sets)
                Button {
                    model.pick(item)
                    onPick()
                } label: {
                    HStack(spacing: 8) {
                        // 2 = alle Sätze fertig, 1 = gerade dran, 0 = offen
                        IconSwap(d >= item.sets ? 2 : item.id == model.current?.id ? 1 : 0) { k in
                            Image(systemName: k == 2 ? "checkmark.circle.fill" : k == 1 ? "circle.inset.filled" : "circle")
                                .foregroundStyle(k == 2 ? Color.glowGreen : k == 1 ? Color.glowAccent : Color.secondary)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.n).font(.footnote.weight(.semibold)).lineLimit(2)
                            Text("\(d)/\(item.sets) Sätze").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .disabled(d >= item.sets)
            }
        }
        .navigationTitle(model.plan?.day ?? "Plan")
    }
}

// MARK: - Zusammenfassung

struct SummaryView: View {
    @Environment(WatchWorkout.self) private var workout
    let summary: WatchWorkout.WorkoutSummary

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Label("Gut gemacht", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.glowGreen)
                row("Dauer", Self.duration(summary.duration))
                if summary.sets > 0 { row("Sätze", "\(summary.sets)") }
                if summary.averageHeartRate > 0 { row("Ø Puls", "\(Int(summary.averageHeartRate))") }
                if summary.energy > 0 { row("Kalorien", "\(Int(summary.energy)) kcal") }
                Text("In Apple Health gespeichert.").font(.caption2).foregroundStyle(.secondary)
                Button("Fertig") { workout.clearSummary() }
                    .buttonStyle(.borderedProminent)
                    .tint(.glowAccent)
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).fontWeight(.semibold).monospacedDigit()
        }
        .font(.footnote)
    }

    static func duration(_ t: TimeInterval) -> String {
        let m = Int(t / 60)
        return m >= 60 ? String(format: "%d:%02d h", m / 60, m % 60) : "\(m) min"
    }
}
