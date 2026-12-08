import SwiftData
import SwiftUI

struct AssignmentsView: View {
    private enum Grouping: String, CaseIterable {
        case dueDate = "By due date"
        case course = "By course"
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
    @State private var isAddingAssignment = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Group assignments", selection: $grouping) {
                ForEach(Grouping.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            if assignments.isEmpty {
                ContentUnavailableView {
                    Label("No assignments yet", systemImage: "checklist")
                } description: {
                    Text("Save a title now and fill in the details when you have them.")
                } actions: {
                    Button("Add assignment") { isAddingAssignment = true }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 60)) { timeline in
                    assignmentList(now: timeline.date)
                }
            }
        }
        .background(PlannerStyle.background)
        .navigationTitle("Assignments")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAddingAssignment = true
                } label: {
                    Image(systemName: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Add assignment")
            }
        }
        .sheet(isPresented: $isAddingAssignment) {
            AssignmentEditorView()
        }
    }

    private func assignmentList(now: Date) -> some View {
        let stepsByAssignment = Dictionary(grouping: steps, by: \.assignmentID)

        return List {
            ForEach(groups(now: now)) { group in
                Section(group.title) {
                    ForEach(group.assignments, id: \.id) { assignment in
                        let course = courses.first { $0.id == assignment.courseID }
                        let assignmentSteps = stepsByAssignment[assignment.id] ?? []
                        NavigationLink {
                            AssignmentDetailView(assignment: assignment)
                        } label: {
                            AssignmentListRow(
                                assignment: assignment,
                                course: course,
                                steps: assignmentSteps,
                                now: now,
                                showsRelativeDeadline: grouping == .course
                            )
                        }
                        .listRowBackground(PlannerStyle.background)
                        .listRowSeparatorTint(PlannerStyle.rule)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func groups(now: Date) -> [AssignmentGroup] {
        let ordered = assignments.sorted { first, second in
            if (first.completedAt == nil) != (second.completedAt == nil) {
                return first.completedAt == nil
            }
            let firstDeadline = PlannerCalendar.deadline(for: first) ?? .distantFuture
            let secondDeadline = PlannerCalendar.deadline(for: second) ?? .distantFuture
            if firstDeadline == secondDeadline {
                return first.createdAt < second.createdAt
            }
            return firstDeadline < secondDeadline
        }

        switch grouping {
        case .dueDate:
            let statuses: [DeadlineStatus] = [.overdue, .dueToday, .dueTomorrow, .upcoming, .undated, .completed]
            let assignmentsByStatus = Dictionary(grouping: ordered) {
                PlannerCalendar.deadlineStatus(for: $0, now: now)
            }
            return statuses.compactMap { status in
                guard let matching = assignmentsByStatus[status] else { return nil }
                return AssignmentGroup(
                    id: status.rawValue,
                    title: status.rawValue,
                    assignments: matching
                )
            }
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

private struct AssignmentListRow: View {
    let assignment: Assignment
    let course: Course?
    let steps: [AssignmentStep]
    let now: Date
    let showsRelativeDeadline: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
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

            if let course {
                HStack(spacing: 6) {
                    CourseMark(tintKey: course.tintKey, icon: course.icon, size: 15)
                        .accessibilityHidden(true)
                    Text(course.name)
                }
                .plannerFont(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { metadata }
                VStack(alignment: .leading, spacing: 5) { metadata }
            }
            .plannerFont(.footnote)
            .foregroundStyle(PlannerStyle.muted)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var metadata: some View {
        let status = PlannerCalendar.deadlineStatus(for: assignment, now: now)
        let isUrgent = status == .overdue || status == .dueToday

        if assignment.completedAt != nil {
            Text("Submitted")
        } else {
            if showsRelativeDeadline && (isUrgent || status == .dueTomorrow) {
                Text(status.rawValue)
                    .foregroundStyle(isUrgent ? PlannerStyle.urgency : PlannerStyle.muted)
            }
            Text(assignmentDeadlineText(assignment))
                .foregroundStyle(isUrgent ? PlannerStyle.urgency : PlannerStyle.muted)
        }
        if !steps.isEmpty && assignment.completedAt == nil {
            Text("\(steps.filter { $0.completedAt != nil }.count) of \(steps.count) steps done")
        }
    }
}

struct AssignmentDetailView: View {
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
    @EnvironmentObject private var focus: FocusController
    @Query private var courses: [Course]
    @Query private var assignments: [Assignment]
    @Query private var allSteps: [AssignmentStep]
    @Query private var allWorkSessions: [WorkSession]
    @Query private var focusHistory: [FocusSessionRecord]
    @State private var modal: Modal?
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
            VStack(alignment: .leading, spacing: 24) {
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
                stepsSection
                if !isSubmitted {
                    focusAndPlan
                }
                submissionButton
            }
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(20)
        }
        .background(PlannerStyle.background)
        .navigationTitle("Assignment")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit assignment", systemImage: "pencil") { modal = .edit }
                    if !isSubmitted {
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
        VStack(alignment: .leading, spacing: 8) {
            if let course = courses.first(where: { $0.id == assignment.courseID }) {
                HStack(spacing: 8) {
                    CourseMark(tintKey: course.tintKey, icon: course.icon)
                        .accessibilityHidden(true)
                    Text(course.name)
                        .plannerFont(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                }
            }
            Text(assignment.title)
                .plannerHeading(.largeTitle, weight: .bold)
                .foregroundStyle(PlannerStyle.ink)
                .accessibilityAddTraits(.isHeader)
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let status = PlannerCalendar.deadlineStatus(for: assignment, now: timeline.date)
                VStack(alignment: .leading, spacing: 5) {
                    if status == .overdue || status == .dueToday || status == .dueTomorrow {
                        Text(status.rawValue)
                            .plannerFont(.subheadline, weight: .medium)
                            .foregroundStyle(status == .dueTomorrow ? PlannerStyle.muted : PlannerStyle.urgency)
                    }
                    Label(assignmentDeadlineText(assignment), systemImage: "calendar")
                }
            }
            if isSubmitted {
                Label("Submitted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(PlannerStyle.accent)
            } else if assignment.isPinned {
                Label("Pinned to Today", systemImage: "pin.fill")
                    .foregroundStyle(PlannerStyle.accent)
            }
        }
        .foregroundStyle(PlannerStyle.muted)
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Steps")
                    .plannerFont(.title3, weight: .bold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !steps.isEmpty {
                    Text("\(steps.filter { $0.completedAt != nil }.count) of \(steps.count) done")
                        .plannerFont(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                }
            }

            if steps.isEmpty {
                Text("Break the assignment into smaller steps if it helps.")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            }
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                stepRow(step, index: index)
                Divider().overlay(PlannerStyle.rule)
            }
            if !isSubmitted {
                Button("Add a step", systemImage: "plus") { modal = .step(nil) }
                    .frame(minHeight: 44)
            }
        }
    }

    private func stepRow(_ step: AssignmentStep, index: Int) -> some View {
        let session = workSessions.last { $0.stepID == step.id && $0.completedAt == nil }

        return HStack(alignment: .top, spacing: 0) {
            Button {
                toggleCompletion(for: step)
            } label: {
                Image(systemName: step.completedAt == nil ? "circle" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(step.completedAt == nil ? PlannerStyle.muted : PlannerStyle.accent)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(isSubmitted)
            .accessibilityLabel(step.completedAt == nil ? "Mark \(step.title) done" : "Reopen \(step.title)")

            VStack(alignment: .leading, spacing: 4) {
                Text(step.title)
                    .strikethrough(step.completedAt != nil)
                    .plannerFont(.body, weight: .medium)
                    .foregroundStyle(PlannerStyle.ink)
                Text("\(step.estimatedMinutes) min")
                    .plannerFont(.footnote)
                    .foregroundStyle(PlannerStyle.muted)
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
            .padding(.vertical, 10)
            Spacer(minLength: 8)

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
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Actions for \(step.title)")
            }
        }
    }

    @ViewBuilder
    private var focusAndPlan: some View {
        let step = steps.first { $0.completedAt == nil }
        let session = workSessions.last { $0.stepID == step?.id && $0.completedAt == nil }

        if step != nil || steps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if let session, step == nil {
                    Label(
                        "Planned \(session.scheduledAt.formatted(.dateTime.weekday(.abbreviated).hour().minute()))",
                        systemImage: "calendar"
                    )
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { workButtons(step: step, session: session) }
                    VStack(alignment: .leading, spacing: 10) { workButtons(step: step, session: session) }
                }
            }
        }
    }

    @ViewBuilder
    private func workButtons(step: AssignmentStep?, session: WorkSession?) -> some View {
        Button(step == nil ? "Start work" : "Start next step") {
            focus.open(assignment: assignment, step: step, session: session)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)

        Button(session == nil ? "Plan a time" : "Move session") {
            modal = .plan(step, session)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

    private var submissionButton: some View {
        Button(isSubmitted ? "Reopen assignment" : "Mark submitted") {
            if isSubmitted {
                update { assignment.completedAt = nil }
            } else if steps.contains(where: { $0.completedAt == nil }) {
                confirmsSubmission = true
            } else {
                markSubmitted()
            }
        }
        .frame(minHeight: 44)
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
