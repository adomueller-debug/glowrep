import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// Pausen-Timer im Sperrbildschirm und in der Dynamic Island.
// Der Countdown läuft vom System selbst weiter, auch wenn die App schläft.
struct RestActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlowrepRestAttributes.self) { context in
            Group {
                if context.state.resting == false {
                    WorkoutLockView(state: context.state, day: context.attributes.day)
                } else {
                    RestLockView(state: context.state, day: context.attributes.day, over: context.isStale)
                }
            }
            .activitySystemActionForegroundColor(.blue)
        } dynamicIsland: { context in
            let s = context.state
            if s.resting == false, let ws = s.workoutStart {
                return DynamicIsland {
                    DynamicIslandExpandedRegion(.leading) {
                        Label("Training", systemImage: "figure.strengthtraining.traditional").font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    }
                    DynamicIslandExpandedRegion(.trailing) {
                        Text(ws, style: .timer).monospacedDigit().font(.title2.weight(.bold)).foregroundStyle(.orange).frame(maxWidth: 110, alignment: .trailing)
                    }
                    DynamicIslandExpandedRegion(.bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.exercise).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if let n = s.next, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                            if s.canTick == true { TickButton().padding(.top, 4) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } compactLeading: {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(.green)
                } compactTrailing: {
                    Text(ws, style: .timer).monospacedDigit().foregroundStyle(.orange).frame(width: 56)
                } minimal: {
                    Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(.green)
                }
                .keylineTint(.green)
            }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Pause", systemImage: "timer").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RestCountdown(state: s, over: context.isStale).font(.title2.weight(.bold)).frame(maxWidth: 90, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.isStale ? "Los, nächster Satz" : s.exercise).font(.subheadline).lineLimit(1)
                        RestBar(state: s)
                        if s.workoutStart != nil { NextSetButton(over: context.isStale) }
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.blue)
            } compactTrailing: {
                RestCountdown(state: s, over: context.isStale).frame(width: 54)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(.blue)
            }
            .keylineTint(.blue)
        }
    }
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
            Text(timerInterval: Date()...state.end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}

private struct RestBar: View {
    let state: GlowrepRestAttributes.ContentState
    var body: some View {
        if state.end > Date() {
            ProgressView(timerInterval: state.start...state.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(.blue)
        } else {
            ProgressView(value: 1).tint(.red)
        }
    }
}

private struct RestLockView: View {
    let state: GlowrepRestAttributes.ContentState
    let day: String
    let over: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(over ? "Pause vorbei" : "Pause").font(.caption.weight(.semibold)).foregroundStyle(over ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    Text(state.exercise).font(.headline).lineLimit(1)
                    if let n = state.next, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                RestCountdown(state: state, over: over).font(.system(size: 40, weight: .bold, design: .rounded))
            }
            RestBar(state: state)
            if state.workoutStart != nil { NextSetButton(over: over) }
        }
        .padding(16)
    }
}

// Laufendes Training: Übung, nächster Satz und die Zeit seit dem Start
private struct WorkoutLockView: View {
    let state: GlowrepRestAttributes.ContentState
    let day: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.title2)
                    .foregroundStyle(.green)
                    .frame(width: 40, height: 40)
                    .background(Color.green.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.isEmpty ? "Training läuft" : "\(day) · läuft").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(state.exercise).font(.headline).lineLimit(1)
                    if let n = state.next, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Text(state.workoutStart ?? state.start, style: .timer)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: 130, alignment: .trailing)
            }
            if state.canTick == true { TickButton() }
        }
        .padding(16)
    }
}

// Beendet die Pause (auch in der Minus-Zeit); danach zeigt die Activity den Satz mit "Satz erledigt"
private struct NextSetButton: View {
    let over: Bool
    var body: some View {
        Button(intent: NextSetIntent()) {
            Label("Nächster Satz", systemImage: "play.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(over ? .red : .blue)
    }
}

// Hakt den angezeigten Satz mit den vorgeschlagenen Werten ab und startet die Pause
private struct TickButton: View {
    var body: some View {
        Button(intent: TickSetIntent()) {
            Label("Satz erledigt", systemImage: "checkmark")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.green)
    }
}
