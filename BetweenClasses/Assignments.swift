import SwiftData
import SwiftUI

private struct AssignmentOptions<Option: Hashable & RawRepresentable>: View where Option.RawValue == String {
    let label: String
    let options: [Option]
    @Binding var selection: Option

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                ForEach(options, id: \.self) { option in
                    let selected = selection == option
                    Button {
                        selection = option
                    } label: {
                        Text(option.rawValue)
                            .plannerFont(.subheadline, weight: .medium)
                            .foregroundStyle(selected ? PlannerStyle.accentText : PlannerStyle.ink)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selected ? PlannerStyle.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(PlannerStyle.surface, in: RoundedRectangle(cornerRadius: 12))

            Picker(label, selection: $selection) {
                ForEach(options, id: \.self) { option in Text(option.rawValue).tag(option) }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
    }
}

struct AssignmentsView: View {
    private enum Grouping: String, CaseIterable {
        case dueDate = "By due date"
        case course = "By course"
    }

    private enum Filter: String, CaseIterable {
        case open = "Open"
        case priority = "High priority"
        case submitted = "Submitted"

        func includes(_ assignment: Assignment) -> Bool {
            switch self {
            case .open: assignment.completedAt == nil
            case .priority: assignment.completedAt == nil && assignment.isHighPriority
            case .submitted: assignment.completedAt != nil
            }
        }
    }

    private struct AssignmentGroup: Identifiable {
        let id: String
        let title: String
        let assignments: [Assignment]
    }

    @Query private var assignments: [Assignment]
    @Query(sort: \Course.name) private var courses: [Course]
    @Query private var steps: [AssignmentStep]
    @State private var grouping = Grouping.dueDate
    @State private var filter = Filter.open
    @State private var isAddingAssignment = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Assignments")
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .foregroundStyle(PlannerStyle.ink)
                    .accessibilityAddTraits(.isHeader)

                if assignments.isEmpty {
                    ContentUnavailableView {
                        Label("No assignments yet", systemImage: "checklist")
                    } description: {
                        Text("Save a title now and fill in the details when you have them.")
                    } actions: {
                        Button("Add assignment") { isAddingAssignment = true }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(PlannerStyle.accentText)
                    }
                } else {
                    AssignmentOptions(label: "Show assignments", options: Filter.allCases, selection: $filter)
                    TimelineView(.periodic(from: .now, by: 60)) { timeline in
                        assignmentList(now: timeline.date)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PlannerStyle.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Text("\(assignments.filter { $0.completedAt == nil }.count) open")
                    .plannerFont(.subheadline, weight: .medium)
                    .foregroundStyle(PlannerStyle.ink)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Group assignments", selection: $grouping) {
                        ForEach(Grouping.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Group assignments")
                .accessibilityValue(grouping.rawValue)
            }
            ToolbarItem(placement: .topBarTrailing) {
                DaybookAppearanceButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAddingAssignment = true
                } label: {
                    DaybookAddLabel()
                }
                .accessibilityLabel("Add assignment")
            }
        }
        .sheet(isPresented: $isAddingAssignment) {
            AssignmentEditorView()
        }
    }

    @ViewBuilder
    private func assignmentList(now: Date) -> some View {
        let groups = assignmentGroups(now: now)
        if groups.isEmpty {
            switch filter {
            case .open:
                ContentUnavailableView("All caught up", systemImage: "checkmark.circle")
            case .priority:
                ContentUnavailableView {
                    Label("No high priority work", systemImage: "flag")
                } description: {
                    Text("Open an assignment and choose Mark high priority from its actions menu.")
                }
            case .submitted:
                ContentUnavailableView("Nothing submitted yet", systemImage: "checkmark.circle")
            }
        } else {
            let stepsByAssignment = Dictionary(grouping: steps, by: \.assignmentID)
            let coursesByID = Dictionary(courses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { group in
                    Text(group.title)
                        .plannerFont(.caption, weight: .semibold)
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(PlannerStyle.muted)
                        .padding(.top, 16)
                        .padding(.bottom, 10)
                        .accessibilityAddTraits(.isHeader)
                    Divider().overlay(PlannerStyle.rule)
                    ForEach(group.assignments, id: \.id) { assignment in
                        NavigationLink {
                            AssignmentDetailView(assignment: assignment)
                        } label: {
                            AssignmentListRow(
                                assignment: assignment,
                                course: assignment.courseID.flatMap { coursesByID[$0] },
                                steps: stepsByAssignment[assignment.id] ?? [],
                                now: now,
                                showsRelativeDeadline: grouping == .course
                            )
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(PlannerStyle.rule)
                    }
                }
            }
        }
    }

    private func assignmentGroups(now: Date) -> [AssignmentGroup] {
        let ordered = assignments.filter(filter.includes).sorted { first, second in
            if let a = first.completedAt, let b = second.completedAt { return a > b }
            let firstDeadline = PlannerCalendar.deadline(for: first) ?? .distantFuture
            let secondDeadline = PlannerCalendar.deadline(for: second) ?? .distantFuture
            if firstDeadline == secondDeadline {
                if first.isHighPriority != second.isHighPriority { return first.isHighPriority }
                return first.createdAt < second.createdAt
            }
            return firstDeadline < secondDeadline
        }

        switch grouping {
        case .dueDate:
            let statuses: [DeadlineStatus] = [.overdue, .dueToday, .dueTomorrow, .upcoming, .undated, .completed]
            let byStatus = Dictionary(grouping: ordered) {
                PlannerCalendar.deadlineStatus(for: $0, now: now)
            }
            var result: [AssignmentGroup] = []
            for status in statuses {
                guard let matching = byStatus[status] else { continue }
                if status == .upcoming {
                    let days = Dictionary(grouping: matching) {
                        Calendar.current.startOfDay(for: $0.dueDate ?? now)
                    }
                    for day in days.keys.sorted() {
                        result.append(AssignmentGroup(
                            id: "due-\(day.timeIntervalSinceReferenceDate)",
                            title: day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                            assignments: days[day] ?? []
                        ))
                    }
                } else {
                    let title: String = switch status {
                    case .dueToday: "Today"
                    case .dueTomorrow: "Tomorrow"
                    case .completed: "Submitted"
                    default: status.rawValue
                    }
                    result.append(AssignmentGroup(id: status.rawValue, title: title, assignments: matching))
                }
            }
            return result
        case .course:
            var grouped = courses.compactMap { course -> AssignmentGroup? in
                let matching = ordered.filter { $0.courseID == course.id }
                guard !matching.isEmpty else { return nil }
                return AssignmentGroup(
                    id: course.id.uuidString,
                    title: course.section.isEmpty ? course.name : "\(course.name) · \(course.section)",
                    assignments: matching
                )
            }
            let courseIDs = Set(courses.map(\.id))
            let remaining = ordered.filter { assignment in
                guard let courseID = assignment.courseID else { return true }
                return !courseIDs.contains(courseID)
            }
            if !remaining.isEmpty {
                grouped.append(AssignmentGroup(id: "no-course", title: "No course", assignments: remaining))
            }
            return grouped
        }
    }
}

struct AssignmentListRow: View {
    let assignment: Assignment
    let course: Course?
    let steps: [AssignmentStep]
    let now: Date
    let showsRelativeDeadline: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let status = PlannerCalendar.deadlineStatus(for: assignment, now: now)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 12))
        let hasFlag = assignment.isHighPriority && assignment.completedAt == nil
        let deadline = dateLabel(status)
        HStack(spacing: 14) {
            CourseMark(tintKey: course?.tintKey ?? "slate", icon: course?.icon ?? "doc.text", size: 20)
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(assignment.title)
                            .plannerFont(.headline)
                            .foregroundStyle(PlannerStyle.ink)
                        if assignment.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption)
                                .foregroundStyle(PlannerStyle.accent)
                                .accessibilityLabel("Pinned to Today")
                        }
                    }
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .plannerFont(.footnote)
                            .foregroundStyle(PlannerStyle.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if hasFlag || deadline != nil {
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                        if hasFlag {
                            Image(systemName: "flag.fill").accessibilityLabel("High priority")
                        }
                        if let deadline { Text(deadline) }
                    }
                    .plannerFont(.footnote, weight: .medium)
                    .monospacedDigit()
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                    .foregroundStyle(hasFlag || status == .overdue ? PlannerStyle.urgency : PlannerStyle.muted)
                    .layoutPriority(1)
                }
            }
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var labels: [String] = []
        if !showsRelativeDeadline, let course { labels.append(course.name) }
        if !steps.isEmpty && assignment.completedAt == nil {
            labels.append("\(steps.filter { $0.completedAt != nil }.count) of \(steps.count) steps")
        }
        return labels.joined(separator: " · ")
    }

    private func dateLabel(_ status: DeadlineStatus) -> String? {
        if let submitted = assignment.completedAt {
            let date = submitted.formatted(.dateTime.month(.abbreviated).day())
            return showsRelativeDeadline ? "Submitted\n\(date)" : date
        }
        guard let due = assignment.dueDate else { return showsRelativeDeadline ? "No due date" : nil }
        var parts: [String] = []
        if status == .overdue || (showsRelativeDeadline && status == .upcoming) {
            if showsRelativeDeadline && status == .overdue { parts.append("Overdue") }
            parts.append(due.formatted(.dateTime.month(.abbreviated).day()))
        } else if showsRelativeDeadline {
            parts.append(status.rawValue)
        }
        if assignment.dueHasTime { parts.append(due.formatted(date: .omitted, time: .shortened)) }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
}

struct AssignmentDetailView: View {
    private enum DurationChoice: String, CaseIterable {
        case fifteen = "15 min"
        case twentyFive = "25 min"
        case untimed = "Untimed"

        var minutes: Int? {
            switch self {
            case .fifteen: 15
            case .twentyFive: 25
            case .untimed: nil
            }
        }
    }

    private enum Modal: Identifiable {
        case edit
        case step(AssignmentStep?)
        case plan(AssignmentStep?, WorkSession?)

        var id: String {
            switch self {
            case .edit:
                return "edit"
            case .step(let step):
                return "step-\(step?.id.uuidString ?? "new")"
            case .plan(let step, let session):
                return "plan-\(session?.id.uuidString ?? step?.id.uuidString ?? "assignment")"
            }
        }
    }

    let assignment: Assignment

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var focus: FocusController
    @Query private var courses: [Course]
    @Query private var assignments: [Assignment]
    @Query private var allSteps: [AssignmentStep]
    @Query private var allWorkSessions: [WorkSession]
    @Query private var focusHistory: [FocusSessionRecord]
    @State private var modal: Modal?
    @State private var duration = DurationChoice.fifteen
    @State private var confirmsDeleteAssignment = false
    @State private var confirmsSubmission = false
    @State private var stepToDelete: AssignmentStep?
    @State private var confirmsDeleteStep = false
    @State private var saveFailed = false

    init(assignment: Assignment) {
        self.assignment = assignment
        let assignmentID = Optional(assignment.id)
        _focusHistory = Query(
            filter: #Predicate<FocusSessionRecord> { $0.assignmentID == assignmentID },
            sort: \FocusSessionRecord.endedAt,
            order: .reverse
        )
    }

    private var steps: [AssignmentStep] {
        allSteps
            .filter { $0.assignmentID == assignment.id }
            .sorted { $0.position < $1.position }
    }

    private var workSessions: [WorkSession] {
        allWorkSessions
            .filter { $0.assignmentID == assignment.id }
            .sorted { $0.scheduledAt < $1.scheduledAt }
    }

    private var isSubmitted: Bool { assignment.completedAt != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heading
                if !assignment.notes.isEmpty || webAddress(assignment.sourceURL) != nil {
                    notesAndLink
                }
                if !isSubmitted, let note = focusHistory.first?.restartNote, !note.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Next time")
                            .plannerFont(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text(note)
                            .textSelection(.enabled)
                    }
                    .foregroundStyle(PlannerStyle.ink)
                }
                if !steps.isEmpty || !isSubmitted { stepsSection }
                if !isSubmitted {
                    focusAndPlan
                }
                submissionButton
            }
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .background(PlannerStyle.background)
        .navigationTitle("")
        .toolbarBackground(PlannerStyle.background, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { DaybookAppearanceButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit assignment", systemImage: "pencil") { modal = .edit }
                    if !isSubmitted {
                        Button(
                            assignment.isHighPriority ? "Remove high priority" : "Mark high priority",
                            systemImage: assignment.isHighPriority ? "flag.slash" : "flag"
                        ) {
                            update { assignment.isHighPriority.toggle() }
                        }
                        Button(
                            assignment.isPinned ? "Unpin from Today" : "Pin to Today",
                            systemImage: assignment.isPinned ? "pin.slash" : "pin"
                        ) {
                            togglePin(step: nil)
                        }
                    }
                    Button("Delete assignment", systemImage: "trash", role: .destructive) {
                        confirmsDeleteAssignment = true
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Assignment actions")
            }
        }
        .sheet(item: $modal) { modal in
            switch modal {
            case .edit:
                AssignmentEditorView(assignment: assignment)
            case .step(let step):
                AssignmentStepEditor(assignment: assignment, step: step, steps: steps)
            case .plan(let step, let session):
                WorkPlanSheet(assignment: assignment, step: step, session: session)
            }
        }
        .confirmationDialog(
            "Delete this assignment?",
            isPresented: $confirmsDeleteAssignment,
            titleVisibility: .visible
        ) {
            Button("Delete assignment", role: .destructive, action: deleteAssignment)
        } message: {
            Text(focus.target?.assignmentID == assignment.id
                 ? "This removes its steps and work sessions and ends its current timer."
                 : "This removes its steps and work sessions.")
        }
        .confirmationDialog(
            "Mark this assignment submitted?",
            isPresented: $confirmsSubmission,
            titleVisibility: .visible
        ) {
            Button("Mark submitted", action: markSubmitted)
        } message: {
            Text("You still have unfinished steps. Mark it submitted if you already turned it in.")
        }
        .confirmationDialog(
            "Delete this step?",
            isPresented: $confirmsDeleteStep,
            titleVisibility: .visible
        ) {
            Button("Delete step", role: .destructive) {
                if let step = stepToDelete {
                    deleteStep(step)
                }
                stepToDelete = nil
            }
        } message: {
            Text(stepToDelete != nil && focus.target?.stepID == stepToDelete?.id
                 ? "This removes the step and its upcoming work sessions and ends its current timer."
                 : "This removes the step and its upcoming work sessions.")
        }
        .alert("Couldn’t save your changes", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your previous changes are still saved. Try again.")
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let course = courses.first(where: { $0.id == assignment.courseID }) {
                NavigationLink {
                    CourseDetailView(course: course)
                } label: {
                    HStack(spacing: 10) {
                        CourseMark(tintKey: course.tintKey, icon: course.icon, size: 21)
                        Text(course.name)
                            .plannerFont(.headline)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(PlannerStyle.muted)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            Text(assignment.title)
                .plannerHeading(.largeTitle, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            Divider().overlay(PlannerStyle.rule)
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { deadlineDetails(now: timeline.date) }
                    VStack(alignment: .leading, spacing: 6) { deadlineDetails(now: timeline.date) }
                }
                .plannerFont(.subheadline)
            }
            if assignment.isPinned && !isSubmitted {
                Label("Pinned to Today", systemImage: "pin.fill")
                    .plannerFont(.footnote)
                    .foregroundStyle(PlannerStyle.accent)
            }
        }
        .foregroundStyle(PlannerStyle.ink)
    }

    @ViewBuilder
    private func deadlineDetails(now: Date) -> some View {
        let status = PlannerCalendar.deadlineStatus(for: assignment, now: now)
        let dateText = assignmentDeadlineText(assignment)
        if status == .dueToday || status == .dueTomorrow, let due = assignment.dueDate {
            let day = status == .dueToday ? "Due today" : "Due tomorrow"
            let time = due.formatted(date: .omitted, time: .shortened)
            Text(assignment.dueHasTime ? "\(day) at \(time)" : day)
                .accessibilityLabel(dateText)
        } else {
            Text(status == .overdue ? "Overdue · \(dateText)" : dateText)
                .foregroundStyle(status == .overdue ? PlannerStyle.urgency : PlannerStyle.ink)
        }

        if isSubmitted || assignment.isHighPriority {
            Spacer(minLength: 0)
            if isSubmitted {
                Label("Submitted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(PlannerStyle.accent)
            } else {
                Text("High priority")
                    .foregroundStyle(PlannerStyle.urgency)
            }
        }
    }

    private var notesAndLink: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !assignment.notes.isEmpty {
                Text("Notes")
                    .plannerFont(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(assignment.notes)
                    .textSelection(.enabled)
                    .foregroundStyle(PlannerStyle.ink)
            }
            if let url = webAddress(assignment.sourceURL) {
                Link(destination: url) {
                    Label("Open assignment link", systemImage: "arrow.up.right.square")
                        .frame(minHeight: 44)
                }
            }
        }
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Steps")
                    .plannerHeading(.title2, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if !steps.isEmpty {
                    Text("\(steps.filter { $0.completedAt != nil }.count) of \(steps.count) done")
                        .plannerFont(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                }
                if !isSubmitted {
                    Button {
                        modal = .step(nil)
                    } label: {
                        Image(systemName: "plus")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Add a step")
                }
            }
            .frame(minHeight: 44)
            Divider().overlay(PlannerStyle.rule)

            if steps.isEmpty, !isSubmitted {
                Text("Break the assignment into smaller steps if it helps.")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .padding(.vertical, 10)
            }
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                stepRow(step, index: index)
                Divider().overlay(PlannerStyle.rule)
            }
        }
        .foregroundStyle(PlannerStyle.ink)
    }

    private func pendingSession(for step: AssignmentStep?) -> WorkSession? {
        let pending = workSessions.filter { $0.stepID == step?.id && $0.completedAt == nil }
        return pending.first { $0.endsAt > .now } ?? pending.last
    }

    private func stepCompletionButton(_ step: AssignmentStep) -> some View {
        let completed = step.completedAt != nil
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 8))
        return Button {
            toggleCompletion(for: step)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: completed ? "checkmark.circle" : "circle")
                    .font(.title3)
                    .foregroundStyle(PlannerStyle.accent)
                    .accessibilityHidden(true)
                layout {
                    Text(step.title)
                        .strikethrough(completed)
                        .plannerFont(.body)
                        .foregroundStyle(completed ? PlannerStyle.muted : PlannerStyle.ink)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !completed {
                        Text("\(step.estimatedMinutes) min")
                            .plannerFont(.footnote)
                            .foregroundStyle(PlannerStyle.muted)
                            .layoutPriority(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSubmitted)
        .accessibilityLabel(step.title)
        .accessibilityValue(completed ? "Done" : "\(step.estimatedMinutes) minutes")
        .accessibilityHint(isSubmitted ? "" : (completed ? "Reopen step" : "Mark step done"))
    }

    private func stepRow(_ step: AssignmentStep, index: Int) -> some View {
        let session = pendingSession(for: step)
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                stepCompletionButton(step)
                if let session, step.completedAt == nil, !isSubmitted {
                    Button {
                        modal = .plan(step, session)
                    } label: {
                        Text("Planned \(session.scheduledAt.formatted(.dateTime.weekday(.abbreviated).hour().minute()))")
                            .plannerFont(.footnote)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PlannerStyle.accent)
                }
                if assignment.pinnedStepID == step.id && assignment.isPinned {
                    Label("Pinned to Today", systemImage: "pin.fill")
                        .plannerFont(.footnote)
                        .foregroundStyle(PlannerStyle.accent)
                }
            }
            .padding(.vertical, 2)
            Spacer(minLength: 6)

            if !isSubmitted {
                Menu {
                    if step.completedAt == nil {
                        Button("Start step", systemImage: "play.fill") {
                            focus.open(assignment: assignment, step: step, session: session)
                        }
                        Button(
                            session == nil ? "Plan a time" : "Move session",
                            systemImage: "calendar"
                        ) {
                            modal = .plan(step, session)
                        }
                        Button(
                            assignment.pinnedStepID == step.id && assignment.isPinned
                                ? "Unpin from Today" : "Pin step to Today",
                            systemImage: "pin"
                        ) {
                            togglePin(step: step)
                        }
                    }
                    Button("Edit step", systemImage: "pencil") { modal = .step(step) }
                    if index > 0 {
                        Button("Move earlier", systemImage: "arrow.up") { moveStep(at: index, to: index - 1) }
                    }
                    if index + 1 < steps.count {
                        Button("Move later", systemImage: "arrow.down") { moveStep(at: index, to: index + 1) }
                    }
                    Button("Delete step", systemImage: "trash", role: .destructive) {
                        stepToDelete = step
                        confirmsDeleteStep = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(minWidth: 44, minHeight: 56)
                }
                .accessibilityLabel("Actions for \(step.title)")
            }
        }
    }

    private var focusAndPlan: some View {
        let open = steps.filter { $0.completedAt == nil }
        let step = open.first { $0.id == assignment.pinnedStepID } ?? open.first
        let session = pendingSession(for: step)

        return VStack(alignment: .leading, spacing: 10) {
            if let session, step == nil {
                Label(
                    "Planned \(session.scheduledAt.formatted(.dateTime.weekday(.abbreviated).hour().minute()))",
                    systemImage: "calendar"
                )
                .plannerFont(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
            }
            if focus.run == nil {
                AssignmentOptions(label: "Focus length", options: DurationChoice.allCases, selection: $duration)
            }
            Button {
                focus.open(assignment: assignment, step: step, session: session)
                if focus.run == nil { focus.start(minutes: duration.minutes) }
            } label: {
                Label(focusButtonTitle(step: step), systemImage: "play.fill")
                    .plannerFont(.headline)
                    .foregroundStyle(PlannerStyle.accentText)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(PlannerStyle.accent, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityHint(step?.title ?? assignment.title)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { planningButtons(step: step, session: session) }
                VStack(spacing: 0) { planningButtons(step: step, session: session) }
            }
            .plannerFont(.subheadline)
            .frame(maxWidth: .infinity)
        }
    }

    private func focusButtonTitle(step: AssignmentStep?) -> String {
        if let run = focus.run {
            if run.target.assignmentID == assignment.id && run.target.stepID == step?.id {
                return "Return to focus"
            }
            return "Switch focus"
        }
        return duration.minutes.map { "Focus for \($0) min" } ?? "Start untimed focus"
    }

    @ViewBuilder
    private func planningButtons(step: AssignmentStep?, session: WorkSession?) -> some View {
        Button {
            modal = .plan(step, session)
        } label: {
            Label(session == nil ? "Plan a time" : "Move session", systemImage: "calendar")
                .frame(minHeight: 44)
        }

        if focus.run == nil {
            Button {
                focus.open(assignment: assignment, step: step, session: session)
            } label: {
                Label("Timer options", systemImage: "timer")
                    .frame(minHeight: 44)
            }
        }
    }

    private var submissionButton: some View {
        Button {
            if isSubmitted {
                update { assignment.completedAt = nil }
            } else if steps.contains(where: { $0.completedAt == nil }) {
                confirmsSubmission = true
            } else {
                markSubmitted()
            }
        } label: {
            Text(isSubmitted ? "Reopen assignment" : "Mark as submitted")
                .plannerFont(.body, weight: .medium)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func toggleCompletion(for step: AssignmentStep) {
        guard step.completedAt == nil else {
            update { step.completedAt = nil }
            return
        }

        let target = focus.run?.target
        let isFocusedStep = target?.assignmentID == assignment.id && target?.stepID == step.id
        let completedAt = Date.now
        if update({
            step.completedAt = completedAt
            if assignment.pinnedStepID == step.id {
                assignment.pinnedStepID = nil
            }
            if isFocusedStep,
                let session = workSessions.first(where: { $0.id == target?.workSessionID && $0.stepID == step.id }),
                session.completedAt == nil {
                session.completedAt = completedAt
            }
            if isFocusedStep {
                _ = try focus.stageHistory(in: context, finishedStep: true, at: completedAt)
            }
        }), isFocusedStep {
            focus.end()
        }
    }

    private func togglePin(step: AssignmentStep?) {
        let removingPin = assignment.isPinned && (step == nil || assignment.pinnedStepID == step?.id)
        update {
            for item in assignments where item.isPinned && item.id != assignment.id {
                item.isPinned = false
                item.pinnedStepID = nil
            }
            assignment.isPinned = !removingPin
            assignment.pinnedStepID = removingPin ? nil : step?.id
        }
    }

    private func moveStep(at index: Int, to destination: Int) {
        var ordered = steps
        ordered.swapAt(index, destination)
        update {
            for (index, step) in ordered.enumerated() {
                step.position = index
            }
        }
    }

    private func markSubmitted() {
        let stopFocus = focus.target?.assignmentID == assignment.id
        let submittedAt = Date.now
        if update({
            assignment.completedAt = submittedAt
            assignment.isPinned = false
            assignment.pinnedStepID = nil
            if stopFocus { _ = try focus.stageHistory(in: context, at: submittedAt) }
        }), stopFocus {
            focus.end()
        }
    }

    private func deleteStep(_ step: AssignmentStep) {
        let stopFocus = focus.target?.stepID == step.id
        if update({
            if assignment.pinnedStepID == step.id {
                assignment.pinnedStepID = nil
            }
            for session in workSessions where session.stepID == step.id {
                if session.completedAt == nil {
                    context.delete(session)
                } else {
                    session.stepID = nil
                }
            }
            context.delete(step)
        }), stopFocus {
            focus.end()
        }
    }

    private func deleteAssignment() {
        let stopFocus = focus.target?.assignmentID == assignment.id
        if update({
            workSessions.forEach { context.delete($0) }
            steps.forEach { context.delete($0) }
            context.delete(assignment)
        }) {
            if stopFocus { focus.end() }
            dismiss()
        }
    }

    @discardableResult
    private func update(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            try context.save()
            return true
        } catch {
            context.rollback()
            saveFailed = true
            return false
        }
    }
}

func assignmentDeadlineText(_ assignment: Assignment) -> String {
    guard let date = assignment.dueDate else { return "No due date" }
    let day = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    guard assignment.dueHasTime else { return "Due \(day)" }
    return "Due \(day) at \(date.formatted(date: .omitted, time: .shortened))"
}
