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

    struct History: Codable, Equatable {
        let id: UUID
        let startedAt: Date
        var activeBeforePhase: TimeInterval = 0
        let workDuration: TimeInterval?
    }

    let target: FocusTarget
    var phase: Phase
    var duration: TimeInterval?
    var runningSince: Date?
    var elapsedBeforeRunning: TimeInterval = 0
    var history: History? = nil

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

    mutating func initializeHistory(at now: Date) {
        guard history == nil else { return }
        // Older saved timers retained the current phase and its elapsed time.
        let knownStart = (runningSince ?? now).addingTimeInterval(-elapsedBeforeRunning)
        let plannedWork = phase == .work ? duration : TimeInterval(max(1, min(180, target.suggestedMinutes)) * 60)
        history = History(id: UUID(), startedAt: min(knownStart, now), workDuration: plannedWork)
    }

    func activeSeconds(at now: Date) -> Int {
        Int(max(0, trackedWork(at: now)))
    }

    mutating func beginPhase(_ phase: Phase, duration: TimeInterval?, at now: Date) {
        initializeHistory(at: now)
        let previousWork = trackedWork(at: now)
        history?.activeBeforePhase = previousWork
        self.phase = phase
        self.duration = duration
        runningSince = now
        elapsedBeforeRunning = 0
    }

    private func trackedWork(at now: Date) -> TimeInterval {
        let previousWork = history?.activeBeforePhase ?? 0
        guard phase == .work else { return previousWork }
        let currentWork = elapsed(at: now)
        return previousWork + (duration.map { min($0, currentWork) } ?? currentWork)
    }
}

struct FocusRecapDraft: Identifiable {
    let id: UUID
    let target: FocusTarget
    let stoppedAt: Date
    let activeSeconds: Int
    let wasRunning: Bool
    let finishing: Bool
    let nextTarget: FocusTarget?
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
           var saved = try? JSONDecoder().decode(FocusRun.self, from: data) {
            if saved.history == nil {
                saved.initializeHistory(at: .now)
                persist(saved)
            }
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
            replacement = sameWork ? nil : requested
        } else {
            target = requested
            replacement = nil
        }
        isPresented = true
    }

    func showActive() {
        if run != nil { isPresented = true }
    }

    func dismissReplacement() {
        replacement = nil
    }

    func start(minutes: Int?) {
        guard let target, run == nil else { return }
        let duration = minutes.map { TimeInterval(max(1, min(180, $0)) * 60) }
        let now = Date.now
        var run = FocusRun(target: target, phase: .work, duration: duration, runningSince: now)
        run.initializeHistory(at: now)
        save(run)
    }

    func returnToWork() {
        guard var run, run.phase == .breakTime else { return }
        let now = Date.now
        run.initializeHistory(at: now)
        run.beginPhase(.work, duration: run.history?.workDuration, at: now)
        save(run)
    }

    func takeBreak() {
        guard var run, run.phase == .work else { return }
        run.beginPhase(.breakTime, duration: 5 * 60, at: .now)
        save(run)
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

    func freezeForRecap(
        finishing: Bool,
        nextTarget: FocusTarget? = nil,
        at now: Date = .now
    ) -> FocusRecapDraft? {
        guard var run else { return nil }
        run.initializeHistory(at: now)
        guard let history = run.history else { return nil }
        let wasRunning = run.runningSince != nil && !run.hasEnded(at: now)
        run.pause(at: now)
        save(run)
        return FocusRecapDraft(
            id: history.id,
            target: run.target,
            stoppedAt: now,
            activeSeconds: run.activeSeconds(at: now),
            wasRunning: wasRunning,
            finishing: finishing,
            nextTarget: nextTarget
        )
    }

    func resumeAfterRecap(_ draft: FocusRecapDraft, at now: Date = .now) {
        guard draft.wasRunning, var run, run.history?.id == draft.id,
              run.runningSince == nil, !run.hasEnded(at: now) else { return }
        run.runningSince = now
        save(run)
    }

    func closeReviewedRun(_ draft: FocusRecapDraft) {
        guard run?.history?.id == draft.id else { return }
        save(nil)
        target = nil
        replacement = nil
    }

    func advanceAfterRecap(to next: FocusTarget?) {
        guard run == nil else { return }
        target = next
        replacement = nil
        isPresented = next != nil
    }

    func stageHistory(
        in context: ModelContext,
        finishedStep: Bool = false,
        restartNote: String = "",
        at now: Date = .now
    ) throws -> FocusSessionRecord? {
        guard let run, let history = run.history else { return nil }
        if let existing = try loggedRun(history.id, in: context) { return existing }

        let seconds = run.activeSeconds(at: now)
        guard seconds > 0 else { return nil }

        let assignmentID = run.target.assignmentID
        var assignmentRequest = FetchDescriptor<Assignment>(predicate: #Predicate { $0.id == assignmentID })
        assignmentRequest.fetchLimit = 1
        let assignment = try context.fetch(assignmentRequest).first
        var course: Course?
        if let courseID = assignment?.courseID {
            var courseRequest = FetchDescriptor<Course>(predicate: #Predicate { $0.id == courseID })
            courseRequest.fetchLimit = 1
            course = try context.fetch(courseRequest).first
        }

        let record = FocusSessionRecord(
            id: history.id,
            startedAt: min(history.startedAt, now),
            endedAt: now,
            activeSeconds: seconds,
            courseID: assignment?.courseID,
            courseName: course?.name,
            courseTintKey: course?.tintKey,
            assignmentID: assignmentID,
            assignmentTitle: assignment?.title ?? run.target.assignmentTitle,
            stepID: run.target.stepID,
            stepTitle: run.target.stepID == nil ? nil : run.target.title,
            finishedStep: finishedStep,
            restartNote: restartNote.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        context.insert(record)
        return record
    }

    func discardAlreadyLoggedRun(in context: ModelContext) {
        guard let id = run?.history?.id, (try? loggedRun(id, in: context)) != nil else { return }
        end()
    }

    private func loggedRun(_ id: UUID, in context: ModelContext) throws -> FocusSessionRecord? {
        var request = FetchDescriptor<FocusSessionRecord>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private func save(_ newRun: FocusRun?) {
        run = newRun
        if let newRun {
            persist(newRun)
        } else {
            defaults.removeObject(forKey: storageKey)
        }
        updateActivity()
    }

    private func persist(_ run: FocusRun) {
        if let data = try? JSONEncoder().encode(run) {
            defaults.set(data, forKey: storageKey)
        }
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
    private enum RecapDismissal {
        case resume(FocusRecapDraft)
        case advance(FocusTarget?)
    }

    @EnvironmentObject private var focus: FocusController
    @State private var minutes = 10
    @State private var untimed = false
    @State private var recap: FocusRecapDraft?
    @State private var recapDismissal: RecapDismissal?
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
                        Button("End session") { presentRecap(finishing: false) }
                    }
                }
            }
            .onChange(of: focus.target, initial: true) { _, target in
                if let target, focus.run == nil {
                    minutes = max(1, min(180, target.suggestedMinutes))
                    untimed = false
                }
            }
            .sheet(item: $recap, onDismiss: dismissRecap) { draft in
                FocusHistoryRecap(draft: draft) {
                    recapDismissal = .advance(draft.nextTarget)
                    focus.closeReviewedRun(draft)
                }
            }
            .alert("A focus session is already open", isPresented: Binding(
                get: { focus.replacement != nil },
                set: { if !$0 { focus.dismissReplacement() } }
            ), presenting: focus.replacement) { next in
                Button("Keep current session", role: .cancel) { focus.dismissReplacement() }
                Button("Review before switching") {
                    focus.dismissReplacement()
                    presentRecap(finishing: false, nextTarget: next)
                }
            } message: { _ in
                Text("You can log the time you worked before opening the new task.")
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
                Button("Back to focus") { focus.returnToWork() }
                    .buttonStyle(.bordered)
            } else if ended {
                Button("Continue for 5 minutes") { focus.extendWork() }
                    .buttonStyle(.bordered)
                Button("Take a 5-minute break") { focus.takeBreak() }
            }

            Button(run.target.stepID == nil ? "Finish session" : "Finish step") {
                presentRecap(finishing: true)
            }
            .buttonStyle(.bordered)
        }
        .onChange(of: ended, initial: true) { _, isEnded in
            if isEnded && run.runningSince != nil { focus.refreshActivity() }
        }
    }

    private func presentRecap(finishing: Bool, nextTarget: FocusTarget? = nil) {
        guard recapDismissal == nil,
              let draft = focus.freezeForRecap(finishing: finishing, nextTarget: nextTarget) else { return }
        recapDismissal = .resume(draft)
        recap = draft
    }

    private func dismissRecap() {
        let action = recapDismissal
        recapDismissal = nil
        switch action {
        case .resume(let draft): focus.resumeAfterRecap(draft)
        case .advance(let next): focus.advanceAfterRecap(to: next)
        case nil: break
        }
    }

    private func clock(_ seconds: Int) -> String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
