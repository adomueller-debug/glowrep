import ActivityKit
import SwiftUI
import WidgetKit

// Pausen-Timer im Sperrbildschirm und in der Dynamic Island.
// Der Countdown läuft vom System selbst weiter, auch wenn die App schläft.
struct RestActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlowrepRestAttributes.self) { context in
            RestLockView(state: context.state, day: context.attributes.day, over: context.isStale)
                .activitySystemActionForegroundColor(.blue)
        } dynamicIsland: { context in
            let s = context.state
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
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(.blue)
            } compactTrailing: {
                RestCountdown(state: s, over: context.isStale).frame(width: 44)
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
            Text("Los").monospacedDigit()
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
            ProgressView(value: 1).tint(.blue)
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
                    Text(over ? "Pause vorbei" : "Pause").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(state.exercise).font(.headline).lineLimit(1)
                    if let n = state.next, !n.isEmpty { Text(n).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                RestCountdown(state: state, over: over).font(.system(size: 40, weight: .bold, design: .rounded))
            }
            RestBar(state: state)
        }
        .padding(16)
    }
}
