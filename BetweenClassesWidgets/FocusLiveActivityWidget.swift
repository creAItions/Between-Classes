import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

@main
struct BetweenClassesWidgets: WidgetBundle {
    var body: some Widget {
        FocusLiveActivityWidget()
    }
}

struct FocusLiveActivityWidget: Widget {
    private let focusURL = URL(string: "betweenclasses://focus")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.title2)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Focus session")
                        .font(.headline)
                    if context.state.pausedSeconds != nil {
                        Text("Paused")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 12)

                FocusCountdown(state: context.state)
                    .font(.title2.weight(.semibold))
            }
            .padding(16)
            .accessibilityElement(children: .combine)
            .widgetURL(focusURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "timer")
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.pausedSeconds == nil ? "Focus session" : "Focus session paused")
                        .font(.headline)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusCountdown(state: context.state)
                        .font(.headline)
                }
            } compactLeading: {
                Image(systemName: "timer")
                    .accessibilityLabel("Focus session")
            } compactTrailing: {
                FocusCountdown(state: context.state)
                    .font(.caption2)
                    .frame(maxWidth: 58)
            } minimal: {
                Image(systemName: "timer")
                    .accessibilityLabel("Focus session")
            }
            .widgetURL(focusURL)
        }
    }
}

private struct FocusCountdown: View {
    let state: FocusActivityAttributes.ContentState

    var body: some View {
        let now = Date.now
        Group {
            if let endsAt = state.endsAt, endsAt > now {
                Text(timerInterval: now...endsAt, countsDown: true, showsHours: false)
            } else {
                let seconds = max(0, state.pausedSeconds ?? 0)
                Text(verbatim: String(format: "%d:%02d", seconds / 60, seconds % 60))
                    .accessibilityLabel(Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))))
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .multilineTextAlignment(.trailing)
    }
}
