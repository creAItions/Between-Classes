import SwiftData
import SwiftUI

struct ScheduleView: View {
    var courseID: UUID? = nil
    @Environment(\.calendar) private var calendar
    @Query private var courses: [Course]
    @Query private var meetings: [ClassMeeting]
    @Query private var exceptions: [MeetingException]
    @Query private var assignments: [Assignment]
    @Query private var steps: [AssignmentStep]
    @Query private var sessions: [WorkSession]
    @State private var selectedDay = Date.now
    @State private var range: AgendaRange = .day
    @State private var choosingDate = false

    private enum AgendaRange: String, CaseIterable {
        case day = "Day"
        case week = "Week"
    }

    private var weekDays: [Date] {
        let first = calendar.dateInterval(of: .weekOfYear, for: selectedDay)?.start ?? calendar.startOfDay(for: selectedDay)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    private var title: String {
        courses.first { $0.id == courseID }?.name ?? "Schedule"
    }

    var body: some View {
        VStack(spacing: 0) {
            weekControls
            Divider().overlay(PlannerStyle.rule)
            List {
                ForEach(range == .day ? [selectedDay] : weekDays, id: \.self) { day in
                    let items = agenda(on: day)
                    Section {
                        if items.isEmpty {
                            Text("Nothing scheduled")
                                .font(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                                .listRowBackground(PlannerStyle.background)
                        }
                        ForEach(items) { item in
                            row(for: item)
                                .listRowBackground(PlannerStyle.background)
                        }
                    } header: {
                        Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PlannerStyle.ink)
                            .textCase(nil)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .background(PlannerStyle.background)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { choosingDate = true } label: {
                    Label("Jump to date", systemImage: "calendar")
                }
                .popover(isPresented: $choosingDate) {
                    VStack(alignment: .trailing) {
                        Button("Done") { choosingDate = false }
                        DatePicker("Jump to date", selection: $selectedDay, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                    .padding()
                    .frame(idealWidth: 340)
                    .presentationCompactAdaptation(.popover)
                }
            }
        }
    }

    private var weekControls: some View {
        VStack(spacing: 12) {
            HStack {
                Button { moveWeek(by: -1) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous week")

                Text(selectedDay, format: .dateTime.month(.wide).year())
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                Button { moveWeek(by: 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next week")

                Spacer(minLength: 4)
                Button("Today") { selectedDay = .now }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }

            ViewThatFits(in: .horizontal) {
                dayStrip
                ScrollView(.horizontal) { dayStrip }
            }

            Picker("Schedule range", selection: $range) {
                ForEach(AgendaRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }

    private var dayStrip: some View {
        HStack(spacing: 2) {
            ForEach(weekDays, id: \.self) { day in
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let isToday = calendar.isDateInToday(day)
                Button {
                    selectedDay = day
                    range = .day
                } label: {
                    VStack(spacing: 4) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.caption2)
                        Text(day, format: .dateTime.day())
                            .font(.subheadline.weight(isSelected ? .bold : .medium))
                            .monospacedDigit()
                    }
                    .foregroundStyle(isSelected || isToday ? PlannerStyle.accent : PlannerStyle.ink)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 42, minHeight: 46)
                    .frame(maxWidth: .infinity)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 8).fill(PlannerStyle.accent.opacity(0.12))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month().day()))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func moveWeek(by offset: Int) {
        if let date = calendar.date(byAdding: .day, value: offset * 7, to: selectedDay) {
            selectedDay = date
        }
    }

    private func agenda(on day: Date) -> [ScheduleItem] {
        let visibleMeetings = meetings.filter { courseID == nil || $0.courseID == courseID }
        let classItems = PlannerCalendar.occurrences(on: day, meetings: visibleMeetings, exceptions: exceptions, calendar: calendar)
            .map(ScheduleItem.meeting)

        let visibleAssignments = assignments.filter { courseID == nil || $0.courseID == courseID }
        let assignmentLookup = Dictionary(visibleAssignments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let stepLookup = Dictionary(steps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let deadlineItems = visibleAssignments.compactMap { assignment -> ScheduleItem? in
            guard let due = assignment.dueDate, calendar.isDate(due, inSameDayAs: day),
                let deadline = PlannerCalendar.deadline(for: assignment, calendar: calendar)
            else { return nil }
            return .deadline(assignment, deadline)
        }
        let studyItems = sessions.compactMap { session -> ScheduleItem? in
            guard calendar.isDate(session.scheduledAt, inSameDayAs: day),
                let assignment = assignmentLookup[session.assignmentID]
            else { return nil }
            let step = session.stepID.flatMap { stepLookup[$0] }
            guard session.completedAt != nil || session.isPending(for: assignment, step: step) else { return nil }
            return .study(session, assignment, step)
        }

        return (classItems + deadlineItems + studyItems).sorted { first, second in
            first.startsAt == second.startsAt ? first.id < second.id : first.startsAt < second.startsAt
        }
    }

    @ViewBuilder
    private func row(for item: ScheduleItem) -> some View {
        let course = courses.first { $0.id == item.courseID }
        switch item {
        case let .meeting(occurrence):
            NavigationLink {
                MeetingDetailView(occurrence: occurrence)
            } label: {
                ScheduleRow(
                    time: occurrence.startsAt.formatted(date: .omitted, time: .shortened),
                    title: occurrence.meeting.name,
                    detail: [courseLabel(course), occurrence.location].filter { !$0.isEmpty }.joined(separator: " · "),
                    tintKey: course?.tintKey,
                    icon: occurrence.meeting.iconOverride ?? course?.icon ?? "calendar"
                )
            }
        case let .deadline(assignment, deadline):
            NavigationLink {
                AssignmentDetailView(assignment: assignment)
            } label: {
                ScheduleRow(
                    time: assignment.dueHasTime ? deadline.formatted(date: .omitted, time: .shortened) : "Anytime",
                    title: assignment.title,
                    detail: [assignment.completedAt == nil ? "Deadline" : "Completed", courseLabel(course)]
                        .filter { !$0.isEmpty }.joined(separator: " · "),
                    tintKey: course?.tintKey,
                    icon: course?.icon ?? "checklist"
                )
            }
        case let .study(session, assignment, step):
            NavigationLink {
                StudySessionView(session: session, assignment: assignment, step: step)
            } label: {
                ScheduleRow(
                    time: session.scheduledAt.formatted(date: .omitted, time: .shortened),
                    title: step?.title ?? assignment.title,
                    detail: [session.completedAt == nil ? "Study session" : "Session completed", courseLabel(course)]
                        .filter { !$0.isEmpty }.joined(separator: " · "),
                    tintKey: course?.tintKey,
                    icon: course?.icon ?? "timer"
                )
            }
        }
    }

    private func courseLabel(_ course: Course?) -> String {
        guard let course else { return "" }
        return course.section.isEmpty ? course.name : "\(course.name) · \(course.section)"
    }
}

private enum ScheduleItem: Identifiable {
    case meeting(ClassOccurrence)
    case deadline(Assignment, Date)
    case study(WorkSession, Assignment, AssignmentStep?)

    var id: String {
        switch self {
        case let .meeting(occurrence): "meeting:\(occurrence.id)"
        case let .deadline(assignment, _): "deadline:\(assignment.id)"
        case let .study(session, _, _): "study:\(session.id)"
        }
    }

    var startsAt: Date {
        switch self {
        case let .meeting(occurrence): occurrence.startsAt
        case let .deadline(_, deadline): deadline
        case let .study(session, _, _): session.scheduledAt
        }
    }

    var courseID: UUID? {
        switch self {
        case let .meeting(occurrence): occurrence.meeting.courseID
        case let .deadline(assignment, _), let .study(_, assignment, _): assignment.courseID
        }
    }
}

private struct ScheduleRow: View {
    let time: String
    let title: String
    let detail: String
    let tintKey: String?
    let icon: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var timeWidth: CGFloat = 72

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                timeLabel
                description
            }
            .padding(.vertical, 5)
        } else {
            HStack(alignment: .top, spacing: 12) {
                timeLabel.frame(width: timeWidth, alignment: .leading)
                description
            }
            .padding(.vertical, 5)
        }
    }

    private var timeLabel: some View {
        Text(time).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(PlannerStyle.muted)
    }

    private var description: some View {
        HStack(alignment: .top, spacing: 9) {
            CourseMark(tintKey: tintKey ?? "slate", icon: icon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(PlannerStyle.ink)
                if !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(PlannerStyle.muted)
                }
            }
        }
    }
}

private struct StudySessionView: View {
    let session: WorkSession
    let assignment: Assignment
    let step: AssignmentStep?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var focus: FocusController
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var exporting = false
    @State private var saveFailed = false

    private var isOpen: Bool {
        session.isPending(for: assignment, step: step)
    }

    var body: some View {
        List {
            Section {
                if let step { Text(step.title).font(.headline) }
                NavigationLink { AssignmentDetailView(assignment: assignment) } label: { Text(assignment.title) }
                LabeledContent("Planned start", value: session.scheduledAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Duration", value: "\(session.durationMinutes) min")
                if session.completedAt != nil {
                    Label("Session completed", systemImage: "checkmark.circle")
                }
            }
            if isOpen {
                Section {
                    Button("Start focus", systemImage: "timer") {
                        focus.open(assignment: assignment, step: step, session: session)
                    }
                    Button("Move study session", systemImage: "calendar") { editing = true }
                    Button("Add to Calendar", systemImage: "calendar.badge.plus") { exporting = true }
                }
            }
            Section {
                Button("Remove study session", role: .destructive) { confirmingDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle("Study session")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editing) {
            WorkPlanSheet(assignment: assignment, step: step, session: session)
        }
        .sheet(isPresented: $exporting) {
            CalendarExportSheet(
                title: step?.title ?? assignment.title,
                startsAt: session.scheduledAt,
                endsAt: session.endsAt,
                notes: assignment.title
            )
        }
        .confirmationDialog("Remove this study session?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Remove study session", role: .destructive) {
                modelContext.delete(session)
                do {
                    try modelContext.save()
                    dismiss()
                } catch {
                    modelContext.rollback()
                    saveFailed = true
                }
            }
        } message: {
            Text("The assignment and its deadline will still be available.")
        }
        .alert("Couldn’t remove the session", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        }
    }
}
