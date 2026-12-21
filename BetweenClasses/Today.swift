import SwiftData
import SwiftUI

struct TodayView: View {
    var onOpenCourses: () -> Void = {}
    var onOpenAssignments: () -> Void = {}

    @EnvironmentObject private var focus: FocusController
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("showCampusIllustration") private var showIllustration = true
    @Query private var assignments: [Assignment]
    @Query private var steps: [AssignmentStep]
    @Query private var sessions: [WorkSession]
    @Query private var courses: [Course]
    @Query private var meetings: [ClassMeeting]
    @Query private var exceptions: [MeetingException]
    @State private var showingAdd = false
    @State private var importingSchedule = false
    @State private var showingSettings = false
    @State private var showingTargets = false
    @State private var selectedTarget: FocusTarget?
    @State private var planning: TodayAction?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            agenda(at: timeline.date)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .foregroundStyle(PlannerStyle.ink)
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $importingSchedule) { ScheduleImportView() }
        .sheet(isPresented: $showingAdd) { AssignmentEditorView() }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingSettings = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showingTargets) {
            FocusTargetPicker { selectedTarget = $0 }
        }
        .sheet(item: $planning) { action in
            WorkPlanSheet(assignment: action.assignment, step: action.step, session: action.session)
        }
    }

    private func agenda(at now: Date) -> some View {
        let schedule = TodaySchedule(now: now, assignments: assignments, steps: steps, sessions: sessions)
        let next = PlannerCalendar.nextClass(after: now, meetings: meetings, exceptions: exceptions)
        let action = selectedTarget.flatMap { schedule.action(for: $0) } ?? schedule.nextAction
        let missed = schedule.missedAction
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                masthead
                if let next { nextClassRow(next, now: now) }
                if let action {
                    coursework(action, schedule: schedule, next: next)
                } else if assignments.isEmpty && meetings.isEmpty {
                    emptyDay
                } else {
                    Text("No open assignments")
                        .plannerHeading(.title2)
                        .padding(.vertical, 24)
                }
                if let missed, missed.session?.id != action?.session?.id {
                    recoveryRow(missed)
                }
                FocusWeekRecap(now: now, completedDates: completedDates, courses: courses)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            DaybookActionBar {
                ViewThatFits(in: .horizontal) {
                    Text(now, format: .dateTime.weekday(.wide).month(.wide).day())
                        .fixedSize(horizontal: true, vertical: false)
                    Text(now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                }
                .plannerFont(.subheadline, weight: .medium)
                Spacer(minLength: 4)
                Button {
                    showingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Settings")
                DaybookAppearanceButton()
                Button { showingAdd = true } label: { DaybookAddLabel() }
                    .accessibilityLabel("Add assignment")
            }
        }
    }

    private var masthead: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Today")
                    .modifier(DaybookTitle())
                    .accessibilityAddTraits(.isHeader)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if showIllustration && !typeSize.isAccessibilitySize {
                    DaybookCampus()
                        .frame(maxWidth: 180, maxHeight: 94, alignment: .bottomTrailing)
                }
            }
            .frame(minHeight: showIllustration && !typeSize.isAccessibilitySize ? 94 : 68)
            Divider().overlay(PlannerStyle.ink)
        }
    }

    private func nextClassRow(_ occurrence: ClassOccurrence, now: Date) -> some View {
        let info = course(for: occurrence.meeting.courseID)
        let date = occurrence.startsAt
        let sameDay = Calendar.current.isDate(date, inSameDayAs: now)
        let minutes = max(1, Int(ceil(date.timeIntervalSince(now) / 60)))
        let title = info?.name ?? occurrence.meeting.name
        let caption = [info?.section ?? "", occurrence.meeting.name, occurrence.location]
            .filter { !$0.isEmpty && $0 != title && $0 != "Class" }.joined(separator: " · ")
        return VStack(spacing: 0) {
            NavigationLink {
                MeetingDetailView(occurrence: occurrence)
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(sameDay && minutes < 60 ? "Next class · In \(minutes) min" : "Next class")
                            .textCase(.uppercase)
                            .tracking(1)
                            .plannerFont(.caption, weight: .semibold)
                            .foregroundStyle(PlannerStyle.accent)
                        Spacer()
                        chevron
                    }
                    rowLayout {
                        HStack(spacing: 12) {
                            if let info {
                                CourseMark(tintKey: info.tintKey, icon: occurrence.meeting.iconOverride ?? info.icon, size: 21)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(title).plannerFont(.headline)
                                if !caption.isEmpty {
                                    Text(caption).plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                            if !sameDay { Text(date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
                            Text(date, style: .time).monospacedDigit()
                        }
                        .plannerFont(.subheadline, weight: .medium)
                        .foregroundStyle(PlannerStyle.muted)
                        .layoutPriority(1)
                    }
                }
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Divider().overlay(PlannerStyle.rule)
        }
    }

    private func coursework(_ action: TodayAction, schedule: TodaySchedule, next: ClassOccurrence?) -> some View {
        let remaining = schedule.remainingWork(excluding: action.assignment.id)
        let ready = schedule.isReadyToSubmit(action)
        let minutes = suggestedFocusMinutes(before: next?.startsAt, now: schedule.now)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Coursework")
                    .plannerHeading(.title, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onOpenAssignments) {
                    HStack(spacing: 4) {
                        Text("View all")
                        chevron
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityLabel("View all assignments")
                .plannerFont(.subheadline, weight: .medium)
                .foregroundStyle(PlannerStyle.accent)
            }
            .padding(.top, 12)
            assignmentRow(action.assignment, now: schedule.now)
            if let session = action.session {
                planStatus(session, now: schedule.now)
            }
            rowLayout {
                if ready {
                    NavigationLink("Ready to submit · Review") {
                        AssignmentDetailView(assignment: action.assignment)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .plannerFont(.subheadline, weight: .semibold)
                    .foregroundStyle(PlannerStyle.accent)
                    Menu {
                        switchOptions
                    } label: {
                        Label("Switch", systemImage: "arrow.left.arrow.right")
                            .plannerFont(.subheadline, weight: .medium)
                            .frame(minHeight: 44)
                    }
                } else {
                    nextStep(action)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    focusButton(action, minutes: minutes, before: next?.startsAt)
                }
            }
            .padding(.bottom, 10)
            ForEach(remaining.prefix(2), id: \.id) { assignment in
                Divider().overlay(PlannerStyle.rule)
                assignmentRow(assignment, now: schedule.now)
            }
            let otherUrgent = remaining.dropFirst(2).filter {
                let status = PlannerCalendar.deadlineStatus(for: $0, now: schedule.now)
                return status == .overdue || status == .dueToday
            }
            if !otherUrgent.isEmpty {
                Button(action: onOpenAssignments) {
                    Text("\(otherUrgent.count) more due today or overdue")
                        .plannerFont(.subheadline, weight: .medium)
                        .frame(minHeight: 44)
                }
                .foregroundStyle(PlannerStyle.urgency)
            }
        }
    }

    @ViewBuilder private var switchOptions: some View {
        Button("Switch task", systemImage: "arrow.left.arrow.right") { showingTargets = true }
        if selectedTarget != nil {
            Button("Use suggested task", systemImage: "arrow.uturn.backward") { selectedTarget = nil }
        }
    }

    private func nextStep(_ action: TodayAction) -> some View {
        Menu {
            switchOptions
            Button(action.session == nil ? "Plan a time" : "Move session", systemImage: "calendar") {
                planning = action
            }
            Button("Focus options", systemImage: "timer") {
                focus.open(assignment: action.assignment, step: action.step, session: action.session)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: action.step == nil ? "arrow.left.arrow.right" : "arrow.turn.down.right")
                    .foregroundStyle(PlannerStyle.muted)
                Text(action.step?.title ?? "Task options")
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundStyle(PlannerStyle.muted)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Switch tasks, plan a time, or choose a timer.")
        .plannerFont(.subheadline, weight: .medium)
        .foregroundStyle(PlannerStyle.ink)
    }

    private func focusButton(_ action: TodayAction, minutes: Int?, before nextClass: Date?) -> some View {
        let isActive = focus.run?.target.assignmentID == action.assignment.id
            && focus.run?.target.stepID == action.step?.id
        let label = isActive ? "View timer" : minutes.map { "Focus · \($0)m" } ?? "Focus"
        return Button {
            if isActive {
                focus.showActive()
            } else {
                focus.open(assignment: action.assignment, step: action.step, session: action.session)
                if focus.run == nil, let minutes, let available = suggestedFocusMinutes(before: nextClass, now: .now) {
                    focus.start(minutes: min(available, minutes))
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isActive ? "timer" : "play.fill").font(.caption)
                Text(label)
            }
            .plannerFont(.subheadline, weight: .semibold)
            .padding(.horizontal, 15)
            .frame(minHeight: 44)
            .foregroundStyle(PlannerStyle.accentText)
            .background(PlannerStyle.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        .accessibilityLabel(isActive ? "View timer" : minutes.map { "Focus for \($0) minutes" } ?? "Focus options")
    }

    private func assignmentRow(_ assignment: Assignment, now: Date) -> some View {
        let info = course(for: assignment.courseID)
        return NavigationLink {
            AssignmentDetailView(assignment: assignment)
        } label: {
            rowLayout {
                HStack(spacing: 12) {
                    if let info {
                        CourseMark(tintKey: info.tintKey, icon: info.icon, size: 21)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(assignment.title).plannerFont(.headline)
                            if assignment.isPinned {
                                Image(systemName: "pin.fill").font(.caption).accessibilityLabel("Pinned")
                            }
                            if assignment.isHighPriority {
                                Image(systemName: "flag.fill").font(.caption)
                                    .foregroundStyle(PlannerStyle.urgency).accessibilityLabel("High priority")
                            }
                        }
                        if let info {
                            Text(info.name).plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                deadline(assignment, now: now)
            }
            .frame(minHeight: 44)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func deadline(_ assignment: Assignment, now: Date) -> some View {
        let status = PlannerCalendar.deadlineStatus(for: assignment, now: now)
        return VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
            if let due = assignment.dueDate {
                if assignment.dueHasTime { Text(due, style: .time).monospacedDigit() }
                switch status {
                case .dueToday: Text("Today")
                case .dueTomorrow: Text("Tomorrow")
                case .overdue:
                    Text("Overdue")
                    Text(due, format: .dateTime.month(.abbreviated).day())
                default: Text(due, format: .dateTime.month(.abbreviated).day())
                }
            } else {
                Text("No due date")
            }
        }
        .plannerFont(.footnote, weight: .medium)
        .foregroundStyle(status == .overdue || assignment.isHighPriority ? PlannerStyle.urgency : PlannerStyle.muted)
        .layoutPriority(1)
    }

    private func planStatus(_ session: WorkSession, now: Date) -> some View {
        HStack {
            Text(session.endsAt <= now ? "Planned earlier" : "Planned")
            Text(session.scheduledAt, format: .dateTime.weekday(.abbreviated).hour().minute())
        }
        .plannerFont(.footnote)
        .foregroundStyle(PlannerStyle.muted)
    }

    private func recoveryRow(_ missed: TodayAction) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider().overlay(PlannerStyle.rule)
            Text("Planned earlier").plannerHeading(.title2)
            Text(missed.step?.title ?? missed.assignment.title).plannerFont(.headline)
            HStack(spacing: 20) {
                Button("Start now") {
                    focus.open(assignment: missed.assignment, step: missed.step, session: missed.session)
                }
                Button("Move") { planning = missed }
            }
            .plannerFont(.subheadline, weight: .semibold)
            .buttonStyle(.borderless)
            .frame(minHeight: 44)
        }
        .padding(.top, 8)
    }

    private var emptyDay: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Plan your day").plannerHeading(.title, weight: .semibold)
            Text("Add an assignment or set up a course to see your school day here.")
                .foregroundStyle(PlannerStyle.muted)
            Button("Add an assignment", systemImage: "plus") { showingAdd = true }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(PlannerStyle.accentText)
            Button("Import schedule", systemImage: "doc.viewfinder") { importingSchedule = true }
                .buttonStyle(.bordered)
            Button("Set up courses", action: onOpenCourses)
                .buttonStyle(.borderless)
                .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 22)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.footnote)
            .foregroundStyle(PlannerStyle.muted)
            .accessibilityHidden(true)
    }

    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    private var completedDates: [Date] {
        (assignments.compactMap(\.completedAt) + steps.compactMap(\.completedAt))
            + sessions.compactMap(\.completedAt)
    }

    private func course(for id: UUID?) -> Course? {
        courses.first { $0.id == id }
    }
}

private struct DaybookTitle: ViewModifier {
    @Environment(\.plannerTypeface) private var typeface

    func body(content: Content) -> some View {
        if typeface == .original {
            content.font(.custom("EBGaramond-SemiBold", size: 53, relativeTo: .largeTitle))
        } else {
            content.plannerHeading(.largeTitle, weight: .semibold, originalDesign: .serif)
        }
    }
}

struct TodayAction: Identifiable {
    let assignment: Assignment
    let step: AssignmentStep?
    let session: WorkSession?

    var id: UUID { session?.id ?? step?.id ?? assignment.id }
}

struct TodaySchedule {
    let now: Date
    let assignments: [Assignment]
    let steps: [AssignmentStep]
    let sessions: [WorkSession]

    private var active: [Assignment] { assignments.filter { $0.completedAt == nil } }
    var dueToday: [Assignment] { deadlines(with: .dueToday) }
    var overdue: [Assignment] { deadlines(with: .overdue) }

    func remainingWork(excluding id: UUID) -> [Assignment] {
        active.filter { $0.id != id }.sorted(by: ordered)
    }

    // Resolve transient selections against the live store. Editing, deleting or
    // completing a step must never leave Today pointing at stale model objects.
    func action(for target: FocusTarget) -> TodayAction? {
        guard let assignment = active.first(where: { $0.id == target.assignmentID }) else { return nil }
        let step = steps.first {
            $0.id == target.stepID && $0.assignmentID == assignment.id && $0.completedAt == nil
        }
        guard target.stepID == nil || step != nil else { return nil }
        return preferredPlan(for: assignment, step: step, among: availableActions)
            ?? TodayAction(assignment: assignment, step: step, session: nil)
    }

    func isReadyToSubmit(_ action: TodayAction) -> Bool {
        guard action.session == nil, action.step == nil else { return false }
        let matching = steps.filter { $0.assignmentID == action.assignment.id }
        return !matching.isEmpty && matching.allSatisfy { $0.completedAt != nil }
    }

    var nextAction: TodayAction? {
        let actions = availableActions
        if let pinned = active.first(where: \.isPinned) {
            let step = nextStep(for: pinned)
            return preferredPlan(for: pinned, step: step, among: actions)
                ?? TodayAction(assignment: pinned, step: step, session: nil)
        }
        if let upcoming = actions.first(where: { action in
            guard let session = action.session, session.endsAt > now else { return false }
            return session.scheduledAt < now || Calendar.current.isDate(session.scheduledAt, inSameDayAs: now)
        }) {
            return upcoming
        }
        if let missedAction { return missedAction }
        if let assignment = dueToday.first ?? overdue.first ?? active.filter(\.isHighPriority).min(by: ordered) ?? active.min(by: ordered) {
            let step = nextStep(for: assignment)
            return preferredPlan(for: assignment, step: step, among: actions)
                ?? TodayAction(assignment: assignment, step: step, session: nil)
        }
        return nil
    }

    var missedAction: TodayAction? {
        availableActions.last { $0.session.map { $0.endsAt <= now } ?? false }
    }

    private var availableActions: [TodayAction] {
        sessions.filter { $0.completedAt == nil }
        .sorted { $0.scheduledAt < $1.scheduledAt }
        .compactMap { session in
            guard let assignment = active.first(where: { $0.id == session.assignmentID }) else { return nil }
            let step = steps.first { $0.id == session.stepID && $0.assignmentID == assignment.id }
            guard session.isPending(for: assignment, step: step) else { return nil }
            return TodayAction(assignment: assignment, step: step, session: session)
        }
    }

    private func preferredPlan(for assignment: Assignment, step: AssignmentStep?, among actions: [TodayAction]) -> TodayAction? {
        let related = actions.filter { $0.assignment.id == assignment.id && $0.step?.id == step?.id }
        return related.first { $0.session.map { $0.endsAt > now } ?? false } ?? related.last
    }

    private func deadlines(with status: DeadlineStatus) -> [Assignment] {
        active.filter { PlannerCalendar.deadlineStatus(for: $0, now: now) == status }.sorted(by: ordered)
    }

    private func nextStep(for assignment: Assignment) -> AssignmentStep? {
        let openSteps = steps.filter { $0.assignmentID == assignment.id && $0.completedAt == nil }
        return openSteps.first { $0.id == assignment.pinnedStepID }
            ?? openSteps.min { $0.position < $1.position }
    }

    private func ordered(_ left: Assignment, _ right: Assignment) -> Bool {
        let leftDate = PlannerCalendar.deadline(for: left) ?? .distantFuture
        let rightDate = PlannerCalendar.deadline(for: right) ?? .distantFuture
        if leftDate != rightDate { return leftDate < rightDate }
        if left.isHighPriority != right.isHighPriority { return left.isHighPriority }
        return left.createdAt > right.createdAt
    }
}
