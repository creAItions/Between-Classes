import Foundation
import SwiftData
import SwiftUI

struct FocusTarget: Codable, Equatable {
    let assignmentID: UUID
    let stepID: UUID?
    let workSessionID: UUID?
    let title: String
    let assignmentTitle: String
    let suggestedMinutes: Int
}

struct FocusRun: Codable, Equatable {
    enum Phase: String, Codable {
        case work, breakTime
    }

    let target: FocusTarget
    var phase: Phase
    var duration: TimeInterval?
    var runningSince: Date?
    var elapsedBeforeRunning: TimeInterval = 0

    func elapsed(at now: Date) -> TimeInterval {
        elapsedBeforeRunning + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    func seconds(at now: Date) -> Int {
        let elapsed = elapsed(at: now)
        if let duration { return Int(ceil(max(0, duration - elapsed))) }
        return Int(elapsed)
    }

    var endsAt: Date? {
        guard let duration, let runningSince else { return nil }
        return runningSince.addingTimeInterval(duration - elapsedBeforeRunning)
    }

    func hasEnded(at now: Date) -> Bool {
        duration.map { elapsed(at: now) >= $0 } ?? false
    }

    mutating func pause(at now: Date) {
        let elapsed = elapsed(at: now)
        elapsedBeforeRunning = duration.map { min(elapsed, $0) } ?? elapsed
        runningSince = nil
    }
}

@MainActor
final class FocusController: ObservableObject {
    @Published var isPresented = false
    @Published private(set) var target: FocusTarget?
    @Published private(set) var run: FocusRun?
    @Published private(set) var replacement: FocusTarget?

    private let defaults: UserDefaults
    private let storageKey = "activeFocusSession"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(FocusRun.self, from: data) {
            run = saved
            target = saved.target
        }
    }

    func open(assignment: Assignment, step: AssignmentStep? = nil, session: WorkSession? = nil) {
        let requested = FocusTarget(
            assignmentID: assignment.id,
            stepID: step?.id,
            workSessionID: session?.id,
            title: step?.title ?? assignment.title,
            assignmentTitle: assignment.title,
            suggestedMinutes: session?.durationMinutes ?? step?.estimatedMinutes ?? 10
        )

        if let run {
            let sameWork = run.target.assignmentID == requested.assignmentID
                && run.target.stepID == requested.stepID
                && (requested.workSessionID == nil || run.target.workSessionID == requested.workSessionID)
            if !sameWork { replacement = requested }
        } else {
            target = requested
        }
        isPresented = true
    }

    func showActive() {
        if run != nil { isPresented = true }
    }

    func dismissReplacement() {
        replacement = nil
    }

    func replaceActive() {
        guard let replacement else { return }
        self.replacement = nil
        target = replacement
        save(nil)
    }

    func start(minutes: Int?) {
        guard let target else { return }
        let duration = minutes.map { TimeInterval(max(1, $0) * 60) }
        save(FocusRun(target: target, phase: .work, duration: duration, runningSince: .now))
    }

    func takeBreak() {
        guard let target else { return }
        save(FocusRun(target: target, phase: .breakTime, duration: 5 * 60, runningSince: .now))
    }

    func togglePause() {
        guard var run, !run.hasEnded(at: .now) else { return }
        if run.runningSince == nil { run.runningSince = .now } else { run.pause(at: .now) }
        save(run)
    }

    func extendWork() {
        guard var run, run.phase == .work, let duration = run.duration else { return }
        run.pause(at: .now)
        run.duration = duration + 5 * 60
        run.runningSince = .now
        save(run)
    }

    func refreshActivity() {
        if var run, run.runningSince != nil, run.hasEnded(at: .now) {
            run.pause(at: .now)
            save(run)
        } else {
            updateActivity()
        }
    }

    func end() {
        save(nil)
        target = nil
        replacement = nil
        isPresented = false
    }

    private func save(_ newRun: FocusRun?) {
        run = newRun
        if let newRun, let data = try? JSONEncoder().encode(newRun) {
            defaults.set(data, forKey: storageKey)
        } else {
            defaults.removeObject(forKey: storageKey)
        }
        updateActivity()
    }

    private func updateActivity() {
        guard defaults.object(forKey: "liveFocusActivity") as? Bool ?? true,
              let run, run.duration != nil, !run.hasEnded(at: .now) else {
            FocusLiveActivity.end()
            return
        }
        FocusLiveActivity.update(
            endsAt: run.endsAt,
            pausedSeconds: run.runningSince == nil ? run.seconds(at: .now) : nil,
            running: run.runningSince != nil
        )
    }
}

struct FocusView: View {
    @EnvironmentObject private var focus: FocusController
    @Environment(\.modelContext) private var modelContext
    @Query private var steps: [AssignmentStep]
    @Query private var workSessions: [WorkSession]
    @State private var minutes = 10
    @State private var untimed = false
    @State private var showingEndConfirmation = false
    @State private var saveError: String?
    @ScaledMetric(relativeTo: .largeTitle) private var countdownSize: CGFloat = 66

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let target = focus.target {
                        header(target)
                        if let run = focus.run {
                            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                                timer(run, now: timeline.date)
                            }
                        } else {
                            sessionSetup
                        }
                    }
                }
                .frame(maxWidth: 400)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.vertical, 36)
            }
            .background(PlannerStyle.background.ignoresSafeArea())
            .foregroundStyle(PlannerStyle.ink)
            .navigationTitle("Focus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { focus.isPresented = false }
                        .labelStyle(.iconOnly)
                }
                if focus.run != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("End session") { showingEndConfirmation = true }
                    }
                }
            }
            .onChange(of: focus.target, initial: true) { _, target in
                if let target, focus.run == nil {
                    minutes = max(1, min(180, target.suggestedMinutes))
                    untimed = false
                }
            }
            .confirmationDialog("End this focus session?", isPresented: $showingEndConfirmation, titleVisibility: .visible) {
                Button("End session", role: .destructive) { focus.end() }
                Button("Keep working", role: .cancel) {}
            } message: {
                Text("Your assignment and scheduled work will still be available.")
            }
            .alert("A focus session is already open", isPresented: Binding(
                get: { focus.replacement != nil },
                set: { if !$0 { focus.dismissReplacement() } }
            )) {
                Button("Keep current session", role: .cancel) { focus.dismissReplacement() }
                Button("Switch to new task", role: .destructive) { focus.replaceActive() }
            } message: {
                Text("Switching ends your current timer.")
            }
            .alert("Couldn’t save progress", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK") { saveError = nil }
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func header(_ target: FocusTarget) -> some View {
        VStack(spacing: 6) {
            Text(target.title)
                .plannerHeading(.largeTitle, originalDesign: .serif)
                .accessibilityAddTraits(.isHeader)
            if target.stepID != nil {
                Text(target.assignmentTitle).foregroundStyle(PlannerStyle.muted)
            }
        }
        .multilineTextAlignment(.center)
    }

    private var sessionSetup: some View {
        VStack(spacing: 16) {
            Toggle("Work without a timer", isOn: $untimed)
            if !untimed {
                Stepper("\(minutes) minutes", value: $minutes, in: 1...180)
                HStack {
                    Button("10 minutes") { minutes = 10 }
                    Button("25 minutes") { minutes = 25 }
                }
                .buttonStyle(.bordered)
            }
            Button("Start focus") { focus.start(minutes: untimed ? nil : minutes) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .foregroundStyle(PlannerStyle.accentText)
        }
    }

    private func timer(_ run: FocusRun, now: Date) -> some View {
        let seconds = run.seconds(at: now)
        let ended = run.hasEnded(at: now)
        let label = run.phase == .breakTime ? "Break" : run.duration == nil ? "Time worked" : "Time remaining"
        return VStack(spacing: 16) {
            Text(ended ? (run.phase == .breakTime ? "Break finished" : "Time’s up") : label)
                .foregroundStyle(PlannerStyle.muted)
            Text(clock(seconds))
                .font(.system(size: countdownSize, weight: .regular, design: .monospaced))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .accessibilityLabel("\(seconds / 60) minutes, \(seconds % 60) seconds")
                .accessibilityAddTraits(.updatesFrequently)

            if !ended {
                Button(run.runningSince == nil ? "Resume" : "Pause") { focus.togglePause() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .foregroundStyle(PlannerStyle.accentText)
            }

            if run.phase == .breakTime {
                Button("Back to focus") { focus.start(minutes: minutes) }
                    .buttonStyle(.bordered)
            } else if ended {
                Button("Continue for 5 minutes") { focus.extendWork() }
                    .buttonStyle(.bordered)
                Button("Take a 5-minute break") { focus.takeBreak() }
            }

            Button(run.target.stepID == nil ? "Finish session" : "Finish step") { finish(run.target) }
                .buttonStyle(.bordered)
        }
        .onChange(of: ended, initial: true) { _, isEnded in
            if isEnded && run.runningSince != nil { focus.refreshActivity() }
        }
    }

    private func finish(_ target: FocusTarget) {
        if let step = steps.first(where: { $0.id == target.stepID && $0.assignmentID == target.assignmentID }),
           step.completedAt == nil {
            step.completedAt = .now
        }
        if let session = workSessions.first(where: { $0.id == target.workSessionID && $0.assignmentID == target.assignmentID }),
           session.completedAt == nil {
            session.completedAt = .now
        }
        do {
            try modelContext.save()
            focus.end()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
        }
    }

    private func clock(_ seconds: Int) -> String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
