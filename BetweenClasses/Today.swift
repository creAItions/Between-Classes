import SwiftData
import SwiftUI

struct TodayView: View {
    var onOpenCourses: () -> Void = {}

    @EnvironmentObject private var focus: FocusController
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("weeklyGoalDays") private var weeklyGoalDays = 0
    @Query private var assignments: [Assignment]
    @Query private var steps: [AssignmentStep]
    @Query private var sessions: [WorkSession]
    @Query private var courses: [Course]
    @Query private var meetings: [ClassMeeting]
    @Query private var exceptions: [MeetingException]
    @State private var showingAdd = false
    @State private var showingSettings = false
    @State private var planning: TodayAction?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let schedule = TodaySchedule(
                now: timeline.date, assignments: assignments, steps: steps, sessions: sessions
            )
            let nextAction = schedule.nextAction
            let upcomingClass = nextClass(after: timeline.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    dateHeading(timeline.date)

                    if let active = focus.run {
                        Button {
                            focus.showActive()
                        } label: {
                            Label("Return to focus · \(active.target.title)", systemImage: "timer")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }

                    if let action = nextAction {
                        actionSection(action, now: timeline.date)
                    }

                    if let missed = schedule.missedAction, missed.session?.id != nextAction?.session?.id {
                        actionSection(missed, now: timeline.date)
                    }

                    if let next = upcomingClass {
                        nextClassSection(next, now: timeline.date)
                    }

                    if !schedule.dueToday.isEmpty {
                        deadlineSection("Due today", assignments: schedule.dueToday)
                    }

                    if !schedule.overdue.isEmpty {
                        deadlineSection("Overdue", assignments: schedule.overdue)
                    }

                    if assignments.isEmpty && meetings.isEmpty {
                        emptyDay
                    } else if nextAction == nil && upcomingClass == nil {
                        Text("There’s nothing else planned today.")
                            .foregroundStyle(PlannerStyle.muted)
                    }

                    if weeklyGoalDays > 0 { weeklyProgress(at: timeline.date) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
            }
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .foregroundStyle(PlannerStyle.ink)
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PlannerStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { showingSettings = true }
                    .labelStyle(.iconOnly)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add assignment", systemImage: "plus") { showingAdd = true }
                    .labelStyle(.iconOnly)
            }
        }
        .sheet(isPresented: $showingAdd) {
            AssignmentEditorView()
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                SettingsView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingSettings = false } } }
            }
        }
        .sheet(item: $planning) { action in
            WorkPlanSheet(assignment: action.assignment, step: action.step, session: action.session)
        }
    }

    private func dateHeading(_ date: Date) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        return layout {
            Text(date, format: .dateTime.weekday(.wide))
                .plannerHeading(.largeTitle, originalDesign: .serif)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(date, format: .dateTime.month(.abbreviated).day())
                .foregroundStyle(PlannerStyle.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func actionSection(_ action: TodayAction, now: Date) -> some View {
        let missed = action.session.map { $0.endsAt <= now } ?? false
        let assignmentSteps = steps.filter { $0.assignmentID == action.assignment.id }
        let readyToSubmit = action.session == nil && action.step == nil && !assignmentSteps.isEmpty
            && assignmentSteps.allSatisfy { $0.completedAt != nil }
        let planLabel = action.session.map { session in
            let time = session.scheduledAt.formatted(date: .omitted, time: .shortened)
            return Calendar.current.isDate(session.scheduledAt, inSameDayAs: now)
                ? time : "\(session.scheduledAt.formatted(.dateTime.weekday(.abbreviated))) \(time)"
        }
        let heading = readyToSubmit ? "Ready to submit" : missed ? "Planned earlier" : "Start next"
        return VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(PlannerStyle.strongRule)
            sectionHeading(heading)
            TimelineRow(time: planLabel ?? "Next", accent: true) {
                VStack(alignment: .leading, spacing: 7) {
                    NavigationLink {
                        AssignmentDetailView(assignment: action.assignment)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(action.step?.title ?? action.assignment.title)
                                .plannerFont(.headline)
                                .foregroundStyle(PlannerStyle.ink)
                            Text(actionContext(action))
                                .plannerFont(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if readyToSubmit {
                        NavigationLink("Review assignment") {
                            AssignmentDetailView(assignment: action.assignment)
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(PlannerStyle.accentText)
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 13) { actionButtons(action, missed: missed) }
                            VStack(alignment: .leading, spacing: 8) { actionButtons(action, missed: missed) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func actionButtons(_ action: TodayAction, missed: Bool) -> some View {
        Button(missed ? "Start now" : "Start", systemImage: "play.fill") {
            focus.open(assignment: action.assignment, step: action.step, session: action.session)
        }
        .plannerFont(.subheadline, weight: .semibold)
        .buttonStyle(.borderedProminent)
        .foregroundStyle(PlannerStyle.accentText)
        .accessibilityHint("Opens the focus options")

        Button(action.session == nil ? "Plan a time" : "Move") { planning = action }
            .plannerFont(.subheadline, weight: .semibold)
            .buttonStyle(.borderless)
    }

    private func actionContext(_ action: TodayAction) -> String {
        var context: [String] = []
        if action.step != nil {
            context.append(action.assignment.title)
        } else if let course = course(for: action.assignment.courseID) {
            context.append(course.name)
        }
        if let dueDate = action.assignment.dueDate {
            context.append("Due \(dueDate.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
        }
        if context.isEmpty { context.append("No due date") }
        return context.joined(separator: " · ")
    }

    private func nextClassSection(_ occurrence: ClassOccurrence, now: Date) -> some View {
        let course = course(for: occurrence.meeting.courseID)
        let date = occurrence.startsAt
        let time = date.formatted(date: .omitted, time: .shortened)
        let timeLabel = Calendar.current.isDate(date, inSameDayAs: now)
            ? time : "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)"

        return VStack(alignment: .leading, spacing: 10) {
            sectionHeading("Next class")
            NavigationLink {
                MeetingDetailView(occurrence: occurrence)
            } label: {
                TimelineRow(time: timeLabel) {
                    HStack(alignment: .top, spacing: 8) {
                        if let course {
                            CourseMark(tintKey: course.tintKey, icon: occurrence.meeting.iconOverride ?? course.icon)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(course?.name ?? occurrence.meeting.name).plannerFont(.headline)
                            Text([course?.section ?? "", occurrence.meeting.name, occurrence.location]
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                                .plannerFont(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                        }
                        Spacer(minLength: 6)
                        disclosure
                    }
                    .foregroundStyle(PlannerStyle.ink)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func deadlineSection(_ title: String, assignments: [Assignment]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeading(title)
                Spacer()
                if assignments.count > 3 {
                    NavigationLink("See all") {
                        List(assignments, id: \.id) { assignment in
                            deadlineRow(assignment)
                        }
                        .navigationTitle(title)
                    }
                    .plannerFont(.subheadline)
                }
            }
            ForEach(Array(assignments.prefix(3)), id: \.id) { assignment in
                deadlineRow(assignment)
                if assignment.id != assignments.prefix(3).last?.id {
                    Divider().overlay(PlannerStyle.rule)
                }
            }
        }
    }

    private func deadlineRow(_ assignment: Assignment) -> some View {
        let time = assignment.dueDate.map {
            assignment.dueHasTime ? $0.formatted(date: .omitted, time: .shortened) : $0.formatted(.dateTime.month(.abbreviated).day())
        } ?? "No due date"
        let course = course(for: assignment.courseID)
        return NavigationLink {
            AssignmentDetailView(assignment: assignment)
        } label: {
            TimelineRow(time: time) {
                HStack(alignment: .top, spacing: 8) {
                    if let course {
                        CourseMark(tintKey: course.tintKey, icon: course.icon)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(assignment.title).plannerFont(.headline)
                        if let course {
                            Text(course.name).plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                        }
                    }
                    Spacer(minLength: 6)
                    disclosure
                }
                .foregroundStyle(PlannerStyle.ink)
            }
        }
        .buttonStyle(.plain)
    }

    private var emptyDay: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Plan your day").plannerHeading(.title2, weight: .semibold)
            Text("Add an assignment or set up a course to see your school day here.")
                .foregroundStyle(PlannerStyle.muted)
            Button("Add an assignment", systemImage: "plus") { showingAdd = true }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(PlannerStyle.accentText)
            Button("Set up courses", action: onOpenCourses)
                .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private var disclosure: some View {
        Image(systemName: "chevron.right")
            .font(.footnote)
            .foregroundStyle(PlannerStyle.muted)
            .padding(.top, 5)
            .accessibilityHidden(true)
    }

    private func sectionHeading(_ text: String) -> some View {
        Text(text).plannerFont(.headline).accessibilityAddTraits(.isHeader)
    }

    private func weeklyProgress(at now: Date) -> some View {
        let calendar = Calendar.current
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        let completionDates = (assignments.compactMap(\.completedAt) + steps.compactMap(\.completedAt))
            + sessions.compactMap(\.completedAt)
        let days = Set(completionDates.filter { week?.contains($0) == true && $0 <= now }
            .map { calendar.startOfDay(for: $0) }).count
        return VStack(alignment: .leading, spacing: 8) {
            Divider().overlay(PlannerStyle.rule)
            sectionHeading("This week")
            ProgressView(value: Double(min(days, weeklyGoalDays)), total: Double(weeklyGoalDays)) {
                Text("\(days) of \(weeklyGoalDays) study days")
                    .plannerFont(.subheadline)
            }
        }
    }

    private func course(for id: UUID?) -> Course? {
        courses.first { $0.id == id }
    }

    private func nextClass(after now: Date) -> ClassOccurrence? {
        let calendar = Calendar.current
        for offset in 0...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            if let occurrence = PlannerCalendar.occurrences(on: day, meetings: meetings, exceptions: exceptions)
                .first(where: { $0.startsAt >= now }) {
                return occurrence
            }
        }
        return nil
    }
}

struct TimelineRow<Content: View>: View {
    let time: String
    var accent = false
    @ViewBuilder let content: Content

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 65

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        layout {
            Text(time)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(PlannerStyle.muted)
                .frame(width: typeSize.isAccessibilitySize ? nil : timeWidth, alignment: .leading)
                .padding(.trailing, 7)

            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, typeSize.isAccessibilitySize ? 0 : 10)
                .background(alignment: .leading) {
                    if !typeSize.isAccessibilitySize {
                        Rectangle()
                            .fill(accent ? PlannerStyle.accent : PlannerStyle.rule)
                            .frame(width: accent ? 2 : 1)
                    }
                }
        }
        .padding(.vertical, 5)
        .frame(minHeight: 44, alignment: .topLeading)
    }
}

private struct TodayAction: Identifiable {
    let assignment: Assignment
    let step: AssignmentStep?
    let session: WorkSession?

    var id: UUID { session?.id ?? step?.id ?? assignment.id }
}

private struct TodaySchedule {
    let now: Date
    let assignments: [Assignment]
    let steps: [AssignmentStep]
    let sessions: [WorkSession]

    private var active: [Assignment] { assignments.filter { $0.completedAt == nil } }
    var dueToday: [Assignment] { deadlines(with: .dueToday) }
    var overdue: [Assignment] { deadlines(with: .overdue) }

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
        if let assignment = dueToday.first ?? overdue.first ?? active.min(by: ordered) {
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
        return leftDate != rightDate ? leftDate < rightDate : left.createdAt > right.createdAt
    }
}
