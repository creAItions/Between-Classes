import SwiftData
import SwiftUI

struct ScheduleView: View {
    var courseID: UUID? = nil
    @Environment(\.calendar) private var calendar
    @EnvironmentObject private var focus: FocusController
    @Query private var courses: [Course]
    @Query private var meetings: [ClassMeeting]
    @Query private var exceptions: [MeetingException]
    @Query private var assignments: [Assignment]
    @Query private var steps: [AssignmentStep]
    @Query private var sessions: [WorkSession]
    @State private var selectedDay = Date.now
    @State private var range: AgendaRange = .day
    @State private var choosingDate = false
    @State private var addingAssignment = false
    @State private var suggestedAssignment: Assignment?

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
        TimelineView(.everyMinute) { timeline in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    weekControls
                    Divider().overlay(PlannerStyle.rule)
                    ForEach(range == .day ? [selectedDay] : weekDays, id: \.self) { day in
                        dayAgenda(on: day, now: timeline.date)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: calendar.startOfDay(for: timeline.date)) { previous, current in
                if calendar.isDate(selectedDay, inSameDayAs: previous) { selectedDay = current }
            }
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .foregroundStyle(PlannerStyle.ink)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PlannerStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(courseID == nil ? .hidden : .visible, for: .navigationBar)
        .toolbar {
            if courseID != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    todayButton
                    rangeMenu
                    addButton
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if courseID == nil {
                DaybookActionBar {
                    todayButton
                    Spacer(minLength: 4)
                    rangeMenu
                    DaybookAppearanceButton()
                    addButton
                }
            }
        }
        .sheet(isPresented: $addingAssignment) {
            AssignmentEditorView(initialCourseID: courseID)
        }
        // The suggestion can disappear while the assignment is open, for example when class starts.
        .navigationDestination(item: $suggestedAssignment) { assignment in
            AssignmentDetailView(assignment: assignment)
        }
    }

    private var todayButton: some View {
        Button {
            selectedDay = .now
            range = .day
        } label: {
            Text("Today")
                .plannerFont(.subheadline, weight: .semibold)
                .foregroundStyle(PlannerStyle.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private var rangeMenu: some View {
        Menu {
            Picker("Schedule range", selection: $range) {
                ForEach(AgendaRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(range.rawValue).plannerFont(.subheadline, weight: .medium)
                Image(systemName: "chevron.down").font(.caption)
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("Schedule range")
        .accessibilityValue(range.rawValue)
    }

    private var addButton: some View {
        Button { addingAssignment = true } label: { DaybookAddLabel() }
            .accessibilityLabel("Add assignment")
    }

    @ViewBuilder
    private func dayAgenda(on day: Date, now: Date) -> some View {
        let items = timelineItems(on: day, now: now)
        if range == .week {
            Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                .plannerHeading(.title2, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 16)
        }
        if items.isEmpty {
            Text("Nothing scheduled")
                .plannerFont(.subheadline)
                .foregroundStyle(PlannerStyle.muted)
                .padding(.vertical, 16)
        }
        ForEach(items) { item in
            row(for: item, first: item.id == items.first?.id, last: item.id == items.last?.id)
        }
    }

    private var weekControls: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .plannerHeading(.largeTitle, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                Button { choosingDate = true } label: {
                    HStack(spacing: 5) {
                        Text(selectedDay, format: .dateTime.weekday(.wide).month(.abbreviated).day().year())
                            .plannerFont(.subheadline)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .foregroundStyle(PlannerStyle.muted)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("Jump to date")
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
                Spacer(minLength: 4)
                Button { moveWeek(by: -1) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous week")
                Button { moveWeek(by: 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next week")
            }
            ViewThatFits(in: .horizontal) {
                dayStrip
                ScrollViewReader { reader in
                    ScrollView(.horizontal) { dayStrip }
                        .onChange(of: selectedDay, initial: true) { _, day in
                            reader.scrollTo(calendar.startOfDay(for: day), anchor: .center)
                        }
                }
            }
        }
        .padding(.bottom, 12)
    }

    private var dayStrip: some View {
        HStack(spacing: 0) {
            ForEach(weekDays, id: \.self) { day in
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
                let isToday = calendar.isDateInToday(day)
                Button {
                    selectedDay = day
                    range = .day
                } label: {
                    VStack(spacing: 4) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .plannerFont(.caption, weight: .medium)
                            .foregroundStyle(isSelected || isToday ? PlannerStyle.accent : PlannerStyle.muted)
                        Text(day, format: .dateTime.day())
                            .plannerFont(.subheadline, weight: isSelected || isToday ? .bold : .medium)
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? PlannerStyle.accentText : isToday ? PlannerStyle.accent : PlannerStyle.ink)
                            .padding(4)
                            .frame(minWidth: 32, minHeight: 32)
                            .background(isSelected ? PlannerStyle.accent : Color.clear, in: Capsule())
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month().day()))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .id(day)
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

    private func timelineItems(on day: Date, now: Date) -> [ScheduleItem] {
        var items = agenda(on: day)
        guard courseID == nil, range == .day, focus.run == nil,
              calendar.isDate(day, inSameDayAs: now),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: day)
        else { return items }

        // Include overnight classes and study sessions without duplicating them on the agenda.
        let conflicts = items + agenda(on: yesterday)
        guard let end = ScheduleItem.gapEnd(at: now, among: conflicts),
              let minutes = suggestedFocusMinutes(before: end, now: now)
        else { return items }
        let schedule = TodaySchedule(now: now, assignments: assignments, steps: steps, sessions: sessions)
        guard let next = schedule.nextAction else { return items }
        // The gap is separate from planned work, even if the suggested step has a later session.
        let action = TodayAction(assignment: next.assignment, step: next.step, session: nil)
        guard !schedule.isReadyToSubmit(action) else { return items }
        let insertion = items.firstIndex { $0.startsAt > now } ?? items.endIndex
        items.insert(.gap(now, end, minutes, action), at: insertion)
        return items
    }

    @ViewBuilder
    private func row(for item: ScheduleItem, first: Bool, last: Bool) -> some View {
        let course = courses.first { $0.id == item.courseID }
        let tint = course.map { PlannerStyle.tint($0.tintKey) } ?? PlannerStyle.muted
        let courseName = [course?.name, course?.section].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let rail = AgendaRail(item: item, tint: tint, first: first, last: last)
        switch item {
        case let .meeting(occurrence):
            let meeting = occurrence.meeting
            let name = course?.name ?? meeting.name
            let type = meeting.name == "Class" || meeting.name == name ? "" : meeting.name
            let end = occurrence.endsAt.formatted(date: .omitted, time: .shortened)
            NavigationLink {
                MeetingDetailView(occurrence: occurrence)
            } label: {
                ScheduleRow(
                    title: name,
                    details: [course?.section ?? "", type, occurrence.location, "Ends \(end)"],
                    tintKey: course?.tintKey,
                    icon: meeting.iconOverride ?? course?.icon ?? "calendar"
                )
                .modifier(rail)
            }
            .buttonStyle(.plain)
        case let .deadline(assignment, _):
            let pending = assignment.completedAt == nil
            NavigationLink {
                AssignmentDetailView(assignment: assignment)
            } label: {
                ScheduleRow(
                    title: assignment.title,
                    details: [courseName, pending ? "Due" : "Submitted", pending && assignment.isHighPriority ? "High priority" : ""],
                    tintKey: course?.tintKey,
                    icon: pending ? "flag" : "checkmark.circle",
                    urgent: pending
                )
                .modifier(rail)
            }
            .buttonStyle(.plain)
        case let .study(session, assignment, step):
            NavigationLink {
                StudySessionView(session: session, assignment: assignment, step: step)
            } label: {
                ScheduleRow(
                    title: step?.title ?? assignment.title,
                    details: [courseName, session.completedAt == nil ? "Study · \(session.durationMinutes) min" : "Session completed"],
                    tintKey: course?.tintKey,
                    icon: "timer"
                )
                .modifier(rail)
            }
            .buttonStyle(.plain)
        case let .gap(now, end, minutes, action):
            let freeMinutes = Int(ceil(end.timeIntervalSince(now) / 60))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(focusDurationLabel(freeMinutes * 60)) free")
                    .plannerHeading(.title, weight: .semibold)
                    .foregroundStyle(PlannerStyle.accent)
                Button {
                    suggestedAssignment = action.assignment
                } label: {
                    HStack(spacing: 6) {
                        Text(action.step?.title ?? action.assignment.title)
                            .plannerFont(.body, weight: .medium)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(PlannerStyle.muted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    focus.open(assignment: action.assignment, step: action.step)
                    if let safeMinutes = suggestedFocusMinutes(before: end, now: .now) {
                        focus.start(minutes: min(minutes, safeMinutes))
                    }
                } label: {
                    Label("Focus for \(minutes) min", systemImage: "play.fill")
                        .plannerFont(.subheadline, weight: .semibold)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(PlannerStyle.accent, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(PlannerStyle.accentText)
                }
                .buttonStyle(.plain)
            }
            .modifier(rail)
        }
    }
}

enum ScheduleItem: Identifiable {
    case meeting(ClassOccurrence)
    case deadline(Assignment, Date)
    case study(WorkSession, Assignment, AssignmentStep?)
    case gap(Date, Date, Int, TodayAction)

    var id: String {
        switch self {
        case let .meeting(occurrence): "meeting:\(occurrence.id)"
        case let .deadline(assignment, _): "deadline:\(assignment.id)"
        case let .study(session, _, _): "study:\(session.id)"
        case let .gap(_, _, _, action): "gap:\(action.id)"
        }
    }

    var startsAt: Date {
        switch self {
        case let .meeting(occurrence): occurrence.startsAt
        case let .deadline(_, deadline): deadline
        case let .study(session, _, _): session.scheduledAt
        case let .gap(start, _, _, _): start
        }
    }

    var courseID: UUID? {
        switch self {
        case let .meeting(occurrence): occurrence.meeting.courseID
        case let .deadline(assignment, _), let .study(_, assignment, _): assignment.courseID
        case .gap: nil
        }
    }

    // A gap before class stops at an earlier commitment. A date-only deadline doesn't block work.
    static func gapEnd(at now: Date, among items: [Self]) -> Date? {
        var hasClassAhead = false
        var boundary = Date.distantFuture
        for item in items {
            switch item {
            case let .meeting(occurrence):
                guard occurrence.endsAt > now else { continue }
                guard occurrence.startsAt > now else { return nil }
                hasClassAhead = true
            case let .study(session, assignment, step):
                guard session.isPending(for: assignment, step: step), session.endsAt > now else { continue }
                guard session.scheduledAt > now else { return nil }
            case let .deadline(assignment, deadline):
                guard assignment.completedAt == nil, assignment.dueHasTime, deadline > now else { continue }
            case .gap:
                continue
            }
            boundary = min(boundary, item.startsAt)
        }
        return hasClassAhead ? boundary : nil
    }
}

private struct AgendaRail: ViewModifier {
    let item: ScheduleItem
    let tint: Color
    let first: Bool
    let last: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 56

    private var marker: Color {
        if case .gap = item { return PlannerStyle.accent }
        return tint
    }

    private var time: String {
        if case let .deadline(assignment, _) = item, !assignment.dueHasTime { return "Anytime" }
        return item.startsAt.formatted(date: .omitted, time: .shortened)
    }

    func body(content: Content) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    if !first { Divider().overlay(PlannerStyle.rule) }
                    Text(time).plannerFont(.headline).foregroundStyle(PlannerStyle.accent)
                    content
                }
                .padding(.vertical, 10)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    clock
                        .frame(width: timeWidth, alignment: .trailing)
                        .padding(.top, 13)
                    VStack(spacing: 4) {
                        Rectangle().fill(first ? Color.clear : PlannerStyle.rule)
                            .frame(width: 1, height: 13)
                        if case .deadline = item {
                            Circle().strokeBorder(marker, lineWidth: 2).frame(width: 10, height: 10)
                        } else {
                            Circle().fill(marker).frame(width: 10, height: 10)
                        }
                        Rectangle().fill(last ? Color.clear : PlannerStyle.rule).frame(width: 1)
                    }
                    .accessibilityHidden(true)
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var clock: some View {
        let pieces = time.split(whereSeparator: \.isWhitespace)
        let stacked = pieces.count == 2 && pieces[0].first?.isNumber == true
        return VStack(alignment: .trailing, spacing: 2) {
            Text(stacked ? String(pieces[0]) : time)
                .plannerFont(.subheadline, weight: .semibold)
                .monospacedDigit()
                .minimumScaleFactor(0.82)
            if stacked {
                Text(String(pieces[1]))
                    .plannerFont(.caption)
                    .foregroundStyle(PlannerStyle.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(time)
    }
}

private struct ScheduleRow: View {
    let title: String
    let details: [String]
    let tintKey: String?
    let icon: String
    var urgent = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .plannerFont(.body, weight: .semibold)
                    .foregroundStyle(PlannerStyle.ink)
                Text(details.filter { !$0.isEmpty }.joined(separator: " · "))
                    .plannerFont(.footnote)
                    .foregroundStyle(urgent ? PlannerStyle.urgency : PlannerStyle.muted)
            }
            Spacer(minLength: 0)
            if urgent {
                Image(systemName: icon)
                    .foregroundStyle(PlannerStyle.urgency)
                    .accessibilityHidden(true)
            } else {
                CourseMark(tintKey: tintKey ?? "slate", icon: icon)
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
                if let step { Text(step.title).plannerFont(.headline) }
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
