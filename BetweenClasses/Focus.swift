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

    static func work(for assignment: Assignment, step: AssignmentStep? = nil, session: WorkSession? = nil) -> Self {
        Self(
            assignmentID: assignment.id,
            stepID: step?.id,
            workSessionID: session?.id,
            title: step?.title ?? assignment.title,
            assignmentTitle: assignment.title,
            suggestedMinutes: session?.durationMinutes ?? step?.estimatedMinutes ?? 10
        )
    }

    // Picking another task for focus should leave the student's pinned work and calendar intact.
    static func choices(for assignment: Assignment, steps: [AssignmentStep]) -> [Self] {
        guard assignment.completedAt == nil else { return [] }
        let open = steps.filter { $0.assignmentID == assignment.id && $0.completedAt == nil }
            .sorted { lhs, rhs in
                let leftPinned = lhs.id == assignment.pinnedStepID
                let rightPinned = rhs.id == assignment.pinnedStepID
                if leftPinned != rightPinned { return leftPinned }
                return lhs.position < rhs.position
            }
        return open.map { work(for: assignment, step: $0) } + [work(for: assignment)]
    }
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

    func progress(at now: Date) -> Double? {
        guard let duration, duration > 0 else { return nil }
        return min(1, max(0, elapsed(at: now) / duration))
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
        open(.work(for: assignment, step: step, session: session))
    }

    func open(_ requested: FocusTarget) {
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

struct FocusTargetPicker: View {
    let onSelect: (FocusTarget) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(filter: #Predicate<Assignment> { $0.completedAt == nil }) private var assignments: [Assignment]
    @Query(filter: #Predicate<AssignmentStep> { $0.completedAt == nil }) private var steps: [AssignmentStep]
    @Query private var courses: [Course]

    var body: some View {
        let stepsByAssignment = Dictionary(grouping: steps, by: \.assignmentID)
        NavigationStack {
            List {
                ForEach(orderedAssignments) { assignment in
                    let choices = FocusTarget.choices(for: assignment, steps: stepsByAssignment[assignment.id] ?? [])
                    if let next = choices.first {
                        HStack(spacing: 6) {
                            Button { select(next) } label: {
                                row(for: assignment, target: next)
                            }
                            .buttonStyle(.plain)
                            if choices.count > 1 {
                                Menu {
                                    ForEach(choices.dropFirst(), id: \.stepID) { choice in
                                        Button(choice.stepID == nil ? "Whole assignment" : choice.title) {
                                            select(choice)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Other options for \(assignment.title)")
                            }
                        }
                        .listRowBackground(PlannerStyle.background)
                        .listRowSeparatorTint(PlannerStyle.rule)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay {
                if assignments.isEmpty {
                    ContentUnavailableView("No open assignments", systemImage: "checklist")
                }
            }
            .background(PlannerStyle.background.ignoresSafeArea())
            .navigationTitle("Choose a task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .plannerFont()
    }

    private var orderedAssignments: [Assignment] {
        assignments.sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            let lhs = PlannerCalendar.deadline(for: $0) ?? .distantFuture
            let rhs = PlannerCalendar.deadline(for: $1) ?? .distantFuture
            if lhs != rhs { return lhs < rhs }
            if $0.isHighPriority != $1.isHighPriority { return $0.isHighPriority }
            return $0.createdAt < $1.createdAt
        }
    }

    private func row(for assignment: Assignment, target: FocusTarget) -> some View {
        let course = courses.first { $0.id == assignment.courseID }
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if let course {
                CourseMark(tintKey: course.tintKey, icon: course.icon, size: 20)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(target.title)
                        .plannerFont(.headline)
                        .foregroundStyle(PlannerStyle.ink)
                    if assignment.isHighPriority {
                        Image(systemName: "flag.fill")
                            .font(.caption)
                            .foregroundStyle(PlannerStyle.urgency)
                            .accessibilityLabel("High priority")
                    }
                }
                if target.stepID != nil {
                    Text(target.assignmentTitle).plannerFont(.subheadline)
                }
                if let course { Text(course.name).plannerFont(.footnote) }
            }
            .foregroundStyle(PlannerStyle.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let due = assignment.dueDate {
                let status = PlannerCalendar.deadlineStatus(for: assignment)
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                    if assignment.dueHasTime { Text(due, style: .time) }
                    if status == .overdue {
                        Text("Overdue")
                    } else {
                        Text(due, format: .dateTime.month(.abbreviated).day())
                    }
                }
                .plannerFont(.footnote, weight: .medium)
                .foregroundStyle(status == .overdue || status == .dueToday ? PlannerStyle.urgency : PlannerStyle.muted)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func select(_ choice: FocusTarget) {
        onSelect(choice)
        dismiss()
    }
}

struct FocusView: View {
    private enum RecapDismissal {
        case resume(FocusRecapDraft)
        case advance(FocusTarget?)
    }

    @EnvironmentObject private var focus: FocusController
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("showCampusIllustration") private var showCampusIllustration = true
    @Query private var assignments: [Assignment]
    @Query private var courses: [Course]
    @Query private var meetings: [ClassMeeting]
    @Query private var exceptions: [MeetingException]
    @State private var minutes = 10
    @State private var untimed = false
    @State private var showingTargets = false
    @State private var pickedTarget: FocusTarget?
    @State private var recap: FocusRecapDraft?
    @State private var recapDismissal: RecapDismissal?
    @ScaledMetric(relativeTo: .largeTitle) private var countdownSize: CGFloat = 50

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 22) {
                        if let target = focus.target {
                            header(target)
                            if let run = focus.run {
                                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                                    timerFace(run, now: timeline.date)
                                }
                                nextClass
                                Spacer(minLength: 0)
                                controls(run)
                            } else {
                                sessionSetup
                            }
                        }
                    }
                    .frame(maxWidth: 400, minHeight: max(0, geometry.size.height - 48))
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 22)
                    .padding(.top, 28)
                    .padding(.bottom, 20)
                }
            }
            .background(PlannerStyle.background.ignoresSafeArea())
            .foregroundStyle(PlannerStyle.ink)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        focus.isPresented = false
                    } label: {
                        Label(focus.run == nil ? "Close" : "Minimize", systemImage: focus.run == nil ? "xmark" : "chevron.down")
                            .labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Switch", systemImage: "arrow.left.arrow.right") { showingTargets = true }
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("Switch task")
                }
            }
            .sheet(isPresented: $showingTargets, onDismiss: {
                if let pickedTarget {
                    self.pickedTarget = nil
                    focus.open(pickedTarget)
                }
            }) {
                FocusTargetPicker { selected in
                    pickedTarget = selected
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
            } message: { next in
                Text("You can log the time you worked before switching to \(next.title).")
            }
        }
    }

    private func header(_ target: FocusTarget) -> some View {
        let courseID = assignments.first { $0.id == target.assignmentID }?.courseID
        let course = courses.first { $0.id == courseID }
        return VStack(spacing: 10) {
            if focus.run == nil && showCampusIllustration && !typeSize.isAccessibilitySize {
                StudioMotif()
                    .padding(.bottom, 8)
            }
            if let course {
                HStack(spacing: 6) {
                    CourseMark(tintKey: course.tintKey, icon: course.icon, size: 17)
                    Text(course.name).plannerFont(.subheadline)
                }
            }
            if target.stepID != nil {
                Text(target.assignmentTitle)
                    .tracking(1)
                    .textCase(.uppercase)
                    .plannerFont(.footnote, weight: .semibold)
                    .foregroundStyle(PlannerStyle.muted)
            }
            Text(target.title)
                .plannerHeading(.largeTitle, weight: .semibold, originalDesign: .serif)
                .accessibilityAddTraits(.isHeader)
        }
        .multilineTextAlignment(.center)
    }

    private var nextClass: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            if let next = PlannerCalendar.nextClass(after: timeline.date, meetings: meetings, exceptions: exceptions) {
                let course = courses.first { $0.id == next.meeting.courseID }
                let today = Calendar.current.isDate(next.startsAt, inSameDayAs: timeline.date)
                let time = next.startsAt.formatted(date: today ? .omitted : .abbreviated, time: .shortened)
                Text("Next class · \(course?.name ?? next.meeting.name) · \(time)")
                    .plannerFont(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(PlannerStyle.muted)
            }
        }
    }

    private var sessionSetup: some View {
        VStack(spacing: 18) {
            Divider().overlay(PlannerStyle.rule)
            Toggle("Work without a timer", isOn: $untimed)
            if !untimed {
                Stepper("\(minutes) minutes", value: $minutes, in: 1...180)
                ViewThatFits(in: .horizontal) {
                    HStack { minuteChoices }
                    VStack { minuteChoices }
                }
            }
            nextClass
            Spacer(minLength: 0)
            primaryButton(untimed ? "Start focus" : "Focus for \(minutes) min", icon: "play.fill") {
                focus.start(minutes: untimed ? nil : minutes)
            }
        }
    }

    private var minuteChoices: some View {
        ForEach([10, 15, 25], id: \.self) { value in
            Button {
                minutes = value
            } label: {
                Text("\(value) min")
                    .plannerFont(.subheadline, weight: .semibold)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(minutes == value ? PlannerStyle.accentText : PlannerStyle.accent)
                    .background(minutes == value ? PlannerStyle.accent : PlannerStyle.surface, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(minutes == value ? .isSelected : [])
        }
    }

    private func timerFace(_ run: FocusRun, now: Date) -> some View {
        let seconds = run.seconds(at: now)
        let ended = run.hasEnded(at: now)
        let onBreak = run.phase == .breakTime
        let paused = run.runningSince == nil
        let status = ended ? (onBreak ? "Break finished" : "Time’s up")
            : paused ? (onBreak ? "Break paused" : "Paused")
            : onBreak ? "Break" : run.duration == nil ? "Time worked" : "Focusing"
        let timeLabel = run.duration == nil ? "Time worked" : "Time remaining"
        let digits = VStack(spacing: 4) {
            Text(clock(seconds))
                .font(.system(size: countdownSize, weight: .medium).monospacedDigit())
                .minimumScaleFactor(0.42)
                .lineLimit(1)
            Text(status)
                .plannerFont(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
        }
        return VStack(spacing: 12) {
            if typeSize.isAccessibilitySize {
                digits
                if let progress = run.progress(at: now) {
                    ProgressView(value: progress)
                }
            } else {
                Circle()
                    .strokeBorder(PlannerStyle.rule.opacity(0.62), lineWidth: 6)
                    .overlay {
                        if let progress = run.progress(at: now), progress > 0 {
                            Circle()
                                .trim(from: 0, to: CGFloat(progress))
                                .stroke(PlannerStyle.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .padding(3)
                                .rotationEffect(.degrees(-90))
                        }
                    }
                    .overlay { digits.padding(.horizontal, 18) }
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 230)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status == timeLabel ? status : "\(status), \(timeLabel)")
        .accessibilityValue("\(seconds / 60) minutes, \(seconds % 60) seconds")
        .accessibilityAddTraits(.updatesFrequently)
        .onChange(of: ended, initial: true) { _, isEnded in
            if isEnded && run.runningSince != nil { focus.refreshActivity() }
        }
    }

    private func controls(_ run: FocusRun) -> some View {
        let ended = run.hasEnded(at: .now)
        let paused = run.runningSince == nil
        return VStack(spacing: 6) {
            if !ended {
                primaryButton(paused ? "Resume" : "Pause", icon: paused ? "play.fill" : "pause.fill") {
                    focus.togglePause()
                }
            }
            if run.phase == .breakTime {
                secondaryButton("Back to focus") { focus.returnToWork() }
            } else if ended {
                primaryButton("Continue for 5 minutes", icon: "plus") { focus.extendWork() }
                secondaryButton("Take a 5-minute break") { focus.takeBreak() }
            }
            if run.target.stepID != nil || run.target.workSessionID != nil {
                secondaryButton(run.target.stepID == nil ? "Finish planned block" : "Finish step") {
                    presentRecap(finishing: true)
                }
            }
            secondaryButton("End session") { presentRecap(finishing: false) }
                .accessibilityHint("Review and log focus time without marking the task done")
        }
        .plannerFont(.body, weight: .semibold)
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(PlannerStyle.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func primaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .plannerFont(.body, weight: .semibold)
                .foregroundStyle(PlannerStyle.accentText)
                .multilineTextAlignment(.center)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(PlannerStyle.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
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

private struct StudioMotif: View {
    var body: some View {
        ZStack(alignment: .top) {
            Circle()
                .fill(Color(red: 1, green: 0.47, blue: 0.31))
                .frame(width: 54, height: 54)
            UnevenRoundedRectangle(bottomLeadingRadius: 30, bottomTrailingRadius: 30)
                .fill(Color(red: 0.34, green: 0.23, blue: 0.69))
                .frame(width: 70, height: 28)
                .overlay(alignment: .leading) {
                    UnevenRoundedRectangle(bottomLeadingRadius: 30)
                        .fill(Color(red: 1, green: 0.78, blue: 0.21))
                        .frame(width: 35)
                }
                .overlay(alignment: .trailing) {
                    Circle().fill(PlannerStyle.background)
                        .frame(width: 21, height: 21)
                        .padding(.trailing, 11)
                }
                .offset(y: 27)
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { _ in
                    Rectangle().fill(PlannerStyle.ink)
                }
            }
            .frame(width: 63, height: 25)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 25, topTrailingRadius: 25))
            .offset(y: 55)
        }
        .frame(width: 70, height: 80, alignment: .top)
        .rotationEffect(.degrees(8))
        .accessibilityHidden(true)
    }
}
