import SwiftUI
import WatchKit

// Ansichten der Watch-App im celado-Stil: schwarz, Systemschrift, iOS-Farben,
// große Tippflächen, Zahlen gerundet und gleich breit.

struct WatchRootView: View {
    @EnvironmentObject var model: WatchModel
    @EnvironmentObject var workout: WatchWorkout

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
    @EnvironmentObject var model: WatchModel
    @EnvironmentObject var workout: WatchWorkout

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "bolt.heart.fill")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [.glowOrange, .glowHeart], startPoint: .top, endPoint: .bottom))
                    .padding(.top, 4)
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

// MARK: - Während des Trainings: Steuerung | Satz | Plan

struct WorkoutPager: View {
    @EnvironmentObject var model: WatchModel
    @State private var page = 1

    var body: some View {
        TabView(selection: $page) {
            ControlsView().tag(0)
            SetPage().tag(1)
            PlanListView(onPick: { page = 1 }).tag(2)
        }
        .tabViewStyle(.page)
        .overlay(alignment: .top) { HRWarnBanner() }
    }
}

/// Puls lange sehr hoch: 20 Sekunden eingeblendet, Tippen blendet aus
struct HRWarnBanner: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            if let w = model.hrWarn, ctx.date.timeIntervalSince(w.at) < 20 {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "heart.fill").foregroundStyle(Color.glowHeart)
                    Text(w.text).font(.caption2.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 4)
                .onTapGesture { model.dismissHRWarn() }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }
}

struct SetPage: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        if let found = model.suggestion {
            SuggestionView(found: found)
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
    @EnvironmentObject var workout: WatchWorkout
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart.fill").foregroundStyle(Color.glowHeart)
            Text(workout.heartRate > 0 ? "\(Int(workout.heartRate))" : "–").monospacedDigit()
        }
        .font(.footnote.weight(.semibold))
    }
}

// MARK: Satz eintragen

struct SetEntryView: View {
    @EnvironmentObject var model: WatchModel
    let item: WatchItem
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Satz \(min(model.done(item) + 1, item.sets))/\(item.sets)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.glowAccent)
                Spacer()
                if model.moving && model.autoDetect && model.detectable && model.liveReps == 0 {
                    Image(systemName: "waveform")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.glowAccent)
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                        .accessibilityLabel("Bewegung erkannt")
                }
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
                .minimumScaleFactor(0.75)
            if !item.target.isEmpty {
                Text("Ziel \(item.target)\(item.unitWord.isEmpty ? "" : " " + item.unitWord)\(item.side == 1 ? " / Seite" : "")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if model.moving && model.autoDetect && model.liveReps > 0 {
                LiveRepsView(reps: model.liveReps)
            } else {
            HStack(spacing: 6) {
                ForEach(item.fields) { f in
                    ValuePill(field: f, value: binding(f), selected: focused == f.key)
                        .focusable(true)
                        .focused($focused, equals: f.key)
                        .digitalCrownRotation(binding(f), from: 0, through: f.max, by: f.step,
                                              sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
                        .onTapGesture { focused = f.key }
                }
            }
            }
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
            if focused == nil { focused = item.fields.last?.key }
        }
    }

    private func binding(_ f: WatchField) -> Binding<Double> {
        Binding(
            get: { model.values[f.key] ?? 0 },
            set: { model.values[f.key] = max(0, ($0 / f.step).rounded() * f.step) }
        )
    }
}

struct ValuePill: View {
    let field: WatchField
    @Binding var value: Double
    let selected: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(Self.format(value, step: field.step))
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(field.label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(selected ? Color.glowAccent : .clear, lineWidth: 2))
        .accessibilityLabel("\(Self.format(value, step: field.step)) \(field.label)")
        .accessibilityHint("Mit der Krone ändern")
    }

    static func format(_ v: Double, step: Double) -> String {
        if v == v.rounded() { return String(Int(v)) }
        let s = step < 0.5 ? String(format: "%.2f", v) : String(format: "%.1f", v)
        var t = s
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
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: reps)
            Text("Wdh").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("\(reps) Wiederholungen")
    }
}

/// „Erkannt: Bizeps-Curl“ / „Neu: Goblet Squat“ für 15 Sekunden, mit „Falsch“
struct RecognizedBanner: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            if let r = model.recognized, ctx.date.timeIntervalSince(r.at) < 15 {
                HStack(spacing: 4) {
                    Image(systemName: r.addedID == nil ? "sparkles" : "plus.circle.fill").foregroundStyle(Color.glowAccent)
                    Text(r.text).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    Button("Falsch") { model.undoRecognized() }
                        .font(.caption2.weight(.semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.glowAccent)
                }
            }
        }
    }
}

// MARK: Erkannter Satz (Phase 2)

struct SuggestionView: View {
    @EnvironmentObject var model: WatchModel
    let found: DetectedSet

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: "waveform.badge.checkmark")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.glowAccent)
                Text("Satz erkannt").font(.headline)
                if let cur = model.current {
                    Text(cur.n).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    Text(valuesText(cur))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                Text("Erkannt: ca. \(found.reps) Wdh · \(Int(found.duration.rounded())) s")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Button("Nein") { model.dismissSuggestion() }
                    Button {
                        model.confirmSuggestion()
                    } label: {
                        Label("Speichern", systemImage: "checkmark").labelStyle(.titleOnly)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.glowGreen)
                }
                .font(.footnote.weight(.semibold))
            }
        }
    }

    private func valuesText(_ cur: WatchItem) -> String {
        cur.fields.compactMap { f in
            model.values[f.key].map { ValuePill.format($0, step: f.step) + " " + f.label }
        }.joined(separator: " × ")
    }
}

// MARK: Pause

struct RestView: View {
    @EnvironmentObject var model: WatchModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let end = model.restEnd ?? ctx.date
            let diff = end.timeIntervalSince(ctx.date)
            let left = max(0, diff)
            let over = diff < 0
            ScrollView {
                VStack(spacing: 6) {
                    // Satz wurde automatisch eingetragen: kurz zeigen, mit Rückgängig
                    if let a = model.lastAuto, ctx.date.timeIntervalSince(a.at) < 90 {
                        HStack(spacing: 4) {
                            Image(systemName: "waveform.badge.checkmark").foregroundStyle(Color.glowGreen)
                            Text(a.name).font(.caption2.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 2)
                            Button("Rückgängig") { model.undoAuto() }
                                .font(.caption2.weight(.semibold))
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.glowAccent)
                        }
                        // Gezählte Wiederholungen korrigieren
                        HStack(spacing: 6) {
                            Button { model.adjustAuto(by: -1) } label: { Image(systemName: "minus") }.frame(width: 34)
                            Text("\(a.reps) Wdh").font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
                            Button { model.adjustAuto(by: 1) } label: { Image(systemName: "plus") }.frame(width: 34)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Erkannte Wiederholungen korrigieren")
                    }
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.12), lineWidth: 7)
                        Circle()
                            .trim(from: 0, to: over ? 1 : CGFloat(left / max(model.restTotal, 1)))
                            .stroke(over ? Color.red : Color.glowAccent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.5), value: left)
                        VStack(spacing: 0) {
                            Text(over ? "Los geht’s" : "Pause").font(.caption2).foregroundStyle(over ? Color.red : .secondary)
                            Text(Self.clock(diff))
                                .font(.system(size: 30, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(over ? Color.red : .primary)
                        }
                    }
                    .frame(height: 92)
                    // Gewicht für den nächsten Satz schon in der Pause einstellen
                    if let cur = model.current, cur.fields.contains(where: { $0.key == "kg" }) {
                        let step = cur.fields.first { $0.key == "kg" }?.step ?? 1.25
                        HStack(spacing: 6) {
                            Button { model.values["kg"] = max(0, (model.values["kg"] ?? 0) - step) } label: { Image(systemName: "minus") }
                                .frame(width: 34)
                            Text("\(ValuePill.format(model.values["kg"] ?? 0, step: step)) kg")
                                .font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
                            Button { model.values["kg"] = (model.values["kg"] ?? 0) + step } label: { Image(systemName: "plus") }
                                .frame(width: 34)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Gewicht für den nächsten Satz")
                    }
                    if let n = model.next {
                        Text("Weiter: \(n.n) · Satz \(min(model.done(n) + 1, n.sets))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    HStack(spacing: 6) {
                        Button("+30 s") { model.addRest(30) }
                        Button("Los") { model.restOver(haptic: false) }.tint(.glowAccent)
                    }
                    .font(.footnote.weight(.semibold))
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

struct AllDoneView: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 40)).foregroundStyle(Color.glowGreen)
            Text("Alle Übungen erledigt").font(.headline).multilineTextAlignment(.center)
            Text("Wisch nach links, um das Workout zu beenden.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

struct NoPlanView: View {
    @EnvironmentObject var workout: WatchWorkout
    @EnvironmentObject var model: WatchModel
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
    @EnvironmentObject var model: WatchModel
    @EnvironmentObject var workout: WatchWorkout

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
                    Toggle("Sätze erkennen", isOn: $model.autoDetect)
                    if model.autoDetect {
                        Toggle("Direkt eintragen", isOn: $model.autoLog)
                        Toggle("Übung erkennen", isOn: $model.recognizeExercise)
                    }
                    Toggle("Bewegung aufzeichnen", isOn: $model.recordMotion)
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
                            Image(systemName: workout.paused ? "play.fill" : "pause.fill").frame(maxWidth: .infinity)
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
    @EnvironmentObject var model: WatchModel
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
                        Image(systemName: d >= item.sets ? "checkmark.circle.fill" : (item.id == model.current?.id ? "circle.inset.filled" : "circle"))
                            .foregroundStyle(d >= item.sets ? Color.glowGreen : (item.id == model.current?.id ? Color.glowAccent : .secondary))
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
    @EnvironmentObject var workout: WatchWorkout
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
