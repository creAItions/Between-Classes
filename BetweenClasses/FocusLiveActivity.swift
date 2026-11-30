import ActivityKit
import Foundation
import OSLog

@MainActor
enum FocusLiveActivity {
    private static var pending: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.creaitions.betweenclasses", category: "FocusLiveActivity")

    static func update(endsAt: Date?, pausedSeconds: Int?, running: Bool) {
        let deadline = running ? endsAt : nil
        let paused = running ? nil : pausedSeconds

        enqueue {
            let activities = Activity<FocusActivityAttributes>.activities
            guard ActivityAuthorizationInfo().areActivitiesEnabled,
                  deadline.map({ $0 > .now }) ?? ((paused ?? 0) > 0) else {
                await dismiss(activities)
                return
            }

            let state = FocusActivityAttributes.ContentState(endsAt: deadline, pausedSeconds: paused)
            let content = ActivityContent(state: state, staleDate: deadline)

            if let activity = activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
                await activity.update(content)
                await dismiss(activities.filter { $0.id != activity.id })
            } else {
                do {
                    _ = try Activity.request(attributes: FocusActivityAttributes(), content: content, pushType: nil)
                } catch {
                    logger.debug("Unable to show the focus Live Activity: \(error.localizedDescription, privacy: .private)")
                }
            }
        }
    }

    static func end() {
        enqueue {
            await dismiss(Activity<FocusActivityAttributes>.activities)
        }
    }

    private static func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        // Preserve request order when pause, resume, or finish happen before ActivityKit returns.
        let previous = pending
        pending = Task { @MainActor in
            await previous?.value
            await operation()
        }
    }

    private static func dismiss(_ activities: [Activity<FocusActivityAttributes>]) async {
        for activity in activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
