import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// Pausen-Timer und laufendes Training im Sperrbildschirm und in der Dynamic Island.
// Der Countdown läuft vom System selbst weiter, auch wenn die App schläft.
// Farben wie in der App: Graphit + Tagesfarbe (GlowTone). Rot nur, wenn die Pause überzogen ist.
struct RestActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlowrepRestAttributes.self) { context in
            let tone = toneOf(context.state)
            Group {
                if context.state.resting == false {
                    WorkoutLockView(state: context.state, day: context.attributes.day)
                } else {
                    RestLockView(state: context.state, day: context.attributes.day, over: context.isStale)
                }
            }
            .activitySystemActionForegroundColor(tone.color)
        } dynamicIsland: { context in
            let s = context.state
            let tone = toneOf(s)
            if s.resting == false, let ws = s.workoutStart {
                return DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        Label(context.attributes.day.isEmpty ? "Training" : context.attributes.day, systemImage: "figure.strengthtraining.traditional")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(tone.color).lineLimit(1)
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        Text(ws, style: .timer).monospacedDigit().font(.title2.weight(.bold)).frame(maxWidth: 110, alignment: .trailing)
                    }
                    DynamicIslandExpandedRegion(.bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.exercise).font(.headline).lineLimit(1)
                            if let n = s.next, !n.isEmpty { Text(n).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                            if s.canTick == true { TickButton(tone: tone, label: s.tickLabel).padding(.top, 6) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } compactLeading: {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(tone.color)
                } compactTrailing: {
                    Text(ws, style: .timer).monospacedDigit().frame(width: 56)
                } minimal: {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(tone.color)
                }
                .keylineTint(tone.color)
            }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Pause", systemImage: "timer").font(.subheadline.weight(.semibold)).foregroundStyle(tone.color)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestCountdown(state: s, over: context.isStale).font(.title2.weight(.bold)).frame(maxWidth: 90, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(context.isStale ? "Los, nächster Satz" : s.exercise).font(.subheadline).lineLimit(1)
                        RestBar(state: s, tone: tone)
                        if s.workoutStart != nil { RestActions(over: context.isStale, tone: tone) }
                    }
                }
            } compactLeading: {
                RestMiniRing(state: s, tone: tone)
            } compactTrailing: {
                RestCountdown(state: s, over: context.isStale).frame(width: 54)
            } minimal: {
                RestMiniRing(state: s, tone: tone)
            }
            .keylineTint(tone.color)
        }
    }
}

private func toneOf(_ s: GlowrepRestAttributes.ContentState) -> GlowTone {
    GlowTone(rawValue: s.tone ?? 0) ?? .neutral
}

private struct RestCountdown: View {
    let state: GlowrepRestAttributes.ContentState
    let over: Bool
    var body: some View {
        if over || state.end <= Date() {
            // Pause vorbei: zählt rot ins Minus weiter
            HStack(spacing: 0) {
                Text("−")
                Text(state.end, style: .timer)
            }
            .monospacedDigit()
            .foregroundStyle(.red)
        } else {
            Text(timerInterval: Date()...max(Date(), state.end), countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}

private struct RestBar: View {
    let state: GlowrepRestAttributes.ContentState
    let tone: GlowTone
    var body: some View {
        // Spanne mindestens 1 s: eine leere Spanne (Start = Ende) ließ den Live-Aktivitäten-Renderer beim Pausenstart abstürzen (KI-Tester 2026-12-23)
        if state.end > Date(), state.end.timeIntervalSince(state.start) >= 1 {
            ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(tone.color)
        } else {
            ProgressView(value: 1).tint(.red)
        }
    }
}

// Kleiner Ring für die eingeklappte Dynamic Island: füllt sich während der Pause
private struct RestMiniRing: View {
    let state: GlowrepRestAttributes.ContentState
    let tone: GlowTone
    var body: some View {
        // Spanne mindestens 1 s: eine leere Spanne (Start = Ende) ließ den Live-Aktivitäten-Renderer beim Pausenstart abstürzen (KI-Tester 2026-12-23)
        if state.end > Date(), state.end.timeIntervalSince(state.start) >= 1 {
            ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.circular)
                .tint(tone.color)
                .frame(width: 20, height: 20)
        } else {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
        }
    }
}

// Sperrbildschirm neu (Jonas 2026-12-08): Übungsname über die volle Breite statt abgeschnitten neben der Zeit,
// keine unklare Kopfzeile „celado · Tag A“ mehr, die Gesamtzeit steht beschriftet oben rechts.
private struct TotalClock: View {
    let start: Date
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text("Gesamt").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(start, style: .timer).font(.caption.weight(.semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing).frame(maxWidth: 64, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Trainingszeit")
    }
}

private struct RestLockView: View {
    let state: GlowrepRestAttributes.ContentState
    let day: String
    let over: Bool
    var body: some View {
        let tone = toneOf(state)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.exercise).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                    if let n = state.next, !n.isEmpty {
                        Text(n).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                    }
                }
                Spacer(minLength: 4)
                if let ws = state.workoutStart { TotalClock(start: ws) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                RestCountdown(state: state, over: over)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(over ? Color.red : tone.color)
                    .fixedSize()
                Text(over ? "Pause vorbei" : "Pause").font(.subheadline.weight(.semibold))
                    .foregroundStyle(over ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                Spacer(minLength: 0)
            }
            if !over { RestBar(state: state, tone: tone) }
            if state.workoutStart != nil { RestActions(over: over, tone: tone) }
        }
        .padding(16)
    }
}

// Laufendes Training: Übung, nächster Satz mit Werten und ein großer Knopf "Satz fertig"
private struct WorkoutLockView: View {
    let state: GlowrepRestAttributes.ContentState
    let day: String
    var body: some View {
        let tone = toneOf(state)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.exercise).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.75)
                    if let n = state.next, !n.isEmpty { Text(n).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85) }
                }
                Spacer(minLength: 4)
                TotalClock(start: state.workoutStart ?? state.start)
            }
            if state.canTick == true { TickButton(tone: tone, label: state.tickLabel) }
        }
        .padding(16)
    }
}

// In der Pause: "+15 s" und "Nächster Satz" nebeneinander (rot, wenn die Pause überzogen ist)
private struct RestActions: View {
    let over: Bool
    let tone: GlowTone
    var body: some View {
        HStack(spacing: 8) {
            if !over {
                Button(intent: PlusRestIntent()) {
                    Text("+15 s").font(.subheadline.weight(.semibold)).monospacedDigit().frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)
                .frame(maxWidth: 110)
            }
            Button(intent: NextSetIntent()) {
                Label("Nächster Satz", systemImage: "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(over ? Color.white : tone.onColor)
            }
            .buttonStyle(.borderedProminent)
            .tint(over ? .red : tone.color)
        }
    }
}

// Hakt den angezeigten Satz mit den vorgeschlagenen Werten ab und startet die Pause
private struct TickButton: View {
    let tone: GlowTone
    var label: String? = nil
    var body: some View {
        Button(intent: TickSetIntent()) {
            Label(label ?? "Satz fertig", systemImage: "checkmark")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
                .foregroundStyle(tone.onColor)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(tone.color)
    }
}
