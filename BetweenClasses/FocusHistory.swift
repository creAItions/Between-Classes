import SwiftData
import SwiftUI

func focusDurationLabel(_ seconds: Int) -> String {
    Duration.seconds(max(0, seconds)).formatted(
        .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)
    )
}

struct FocusWeekRecap: View {
    let now: Date
    let completedDates: [Date]
    let courses: [Course]

    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \FocusSessionRecord.endedAt, order: .reverse) private var history: [FocusSessionRecord]

    var body: some View {
        let week = FocusWeekSummary(records: history, completedDates: completedDates, now: max(now, .now), calendar: calendar)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))

        VStack(spacing: 0) {
            Divider().overlay(PlannerStyle.rule)
            NavigationLink {
                FocusWeekDetail(completedDates: completedDates, courses: courses)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chart.bar.xaxis")
                        .foregroundStyle(PlannerStyle.accent)
                        .accessibilityHidden(true)
                    layout {
                        Text("This week")
                            .plannerFont(.subheadline, weight: .semibold)
                            .foregroundStyle(PlannerStyle.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(week.records.isEmpty ? "No focus logged" : "\(focusDurationLabel(week.seconds)) focused")
                            .plannerFont(.subheadline)
                            .foregroundStyle(PlannerStyle.muted)
                            .monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 52)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("See your weekly recap and focus history.")
        }
    }
}

private struct FocusWeekDetail: View {
    let completedDates: [Date]
    let courses: [Course]

    // Observe deletions from the history screen even while Today is offscreen.
    @Query(sort: \FocusSessionRecord.endedAt, order: .reverse) private var history: [FocusSessionRecord]
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("weeklyGoalDays") private var weeklyGoalDays = 0
    @AppStorage("weeklyGoalMinutes") private var weeklyGoalMinutes = 0

    var body: some View {
        let week = FocusWeekSummary(records: history, completedDates: completedDates, now: .now, calendar: calendar)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("This week")
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                overview(week)
                if weeklyGoalDays > 0 || weeklyGoalMinutes > 0 {
                    goals(week)
                }
                if !week.records.isEmpty {
                    Divider().overlay(PlannerStyle.rule)
                    Text("By course")
                        .plannerHeading(.title, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(courseTimes(week.records)) { course in
                            FocusTimeRow(
                                title: course.name, tintKey: course.tintKey,
                                icon: course.icon, seconds: course.seconds
                            )
                        }
                    }
                }
                NavigationLink {
                    FocusHistoryView()
                } label: {
                    HStack(spacing: 8) {
                        Text("Focus history")
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                    .plannerFont(.body, weight: .semibold)
                    .foregroundStyle(PlannerStyle.accent)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(PlannerStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(PlannerStyle.ink)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { DaybookAppearanceButton() }
        }
    }

    private func overview(_ week: FocusWeekSummary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let start = week.dates.first, let end = week.dates.last {
                Text((start..<end).formatted(.interval.month(.wide).day()))
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            }
            if week.records.isEmpty {
                Text("No focus time logged this week.")
                    .plannerFont(.headline)
            } else {
                Text(focusDurationLabel(week.seconds))
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .monospacedDigit()
                Text(week.focusDays == 1 ? "Focused on 1 day" : "Focused across \(week.focusDays) days")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .accessibilityHint("Each session counts on the day it ends.")
            }

            if typeSize.isAccessibilitySize {
                ForEach(week.dates.filter { week.loggedDays.contains($0) }, id: \.self) { date in
                    Label(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), systemImage: "checkmark.circle.fill")
                        .plannerFont(.subheadline)
                        .foregroundStyle(PlannerStyle.accent)
                }
            } else {
                HStack(spacing: 3) {
                    ForEach(week.dates, id: \.self) { date in
                        dayMark(date, logged: week.loggedDays.contains(date))
                    }
                }
                .padding(.top, 12)
            }
        }
    }

    private func dayMark(_ date: Date, logged: Bool) -> some View {
        VStack(spacing: 8) {
            Text(date, format: .dateTime.weekday(.abbreviated))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            ZStack {
                Circle().fill(logged ? PlannerStyle.accent : PlannerStyle.surface)
                if logged {
                    Image(systemName: "checkmark")
                        .fontWeight(.bold)
                        .foregroundStyle(PlannerStyle.accentText)
                } else {
                    Text(date, format: .dateTime.day())
                }
            }
            .frame(width: 32, height: 32)
        }
        .frame(maxWidth: .infinity)
        .plannerFont(.footnote, weight: .medium)
        .foregroundStyle(PlannerStyle.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month().day()))
        .accessibilityValue(logged ? "Focus logged" : "No focus logged")
    }

    private func goals(_ week: FocusWeekSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(PlannerStyle.rule)
            if weeklyGoalDays > 0 {
                ProgressView(value: Double(min(week.studyDays, weeklyGoalDays)), total: Double(weeklyGoalDays)) {
                    Text("\(week.studyDays) of \(weeklyGoalDays) study days")
                        .plannerFont(.subheadline)
                }
                Text("Study days include logged focus and completed work.")
                    .plannerFont(.footnote)
                    .foregroundStyle(PlannerStyle.muted)
            }
            if weeklyGoalMinutes > 0 {
                let goalSeconds = weeklyGoalMinutes * 60
                ProgressView(value: Double(min(week.seconds, goalSeconds)), total: Double(goalSeconds)) {
                    Text("Time goal · \(focusDurationLabel(week.seconds)) of \(focusDurationLabel(goalSeconds))")
                        .plannerFont(.subheadline)
                }
            }
        }
    }

    private func courseTimes(_ records: [FocusSessionRecord]) -> [FocusCourseTime] {
        let courseByID = Dictionary(courses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let buckets = Dictionary(grouping: records) { record in
            if let id = record.courseID { return FocusCourseTime.ID.course(id) }
            if let name = record.courseName, !name.isEmpty { return .named(name) }
            return .uncategorized
        }

        return buckets.compactMap { id, entries -> FocusCourseTime? in
            guard let first = entries.first else { return nil }
            let course = first.courseID.flatMap { courseByID[$0] }
            let label: String
            if let course {
                label = course.section.isEmpty ? course.name : "\(course.name) · \(course.section)"
            } else {
                label = first.courseName ?? "No course"
            }
            return FocusCourseTime(
                id: id,
                name: label,
                tintKey: course?.tintKey ?? first.courseTintKey ?? "slate",
                icon: course?.icon ?? (id == .uncategorized ? "timer" : "book"),
                seconds: entries.reduce(0) { $0 + $1.activeSeconds }
            )
        }
        .sorted { first, second in
            if first.seconds != second.seconds { return first.seconds > second.seconds }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
    }
}

private struct FocusCourseTime: Identifiable {
    enum ID: Hashable {
        case course(UUID)
        case named(String)
        case uncategorized
    }

    let id: ID
    let name: String
    let tintKey: String
    let icon: String
    let seconds: Int
}

struct FocusWeekSummary {
    let records: [FocusSessionRecord]
    let seconds: Int
    let dates: [Date]
    let loggedDays: Set<Date>
    var focusDays: Int { loggedDays.count }
    let studyDays: Int

    init(records: [FocusSessionRecord], completedDates: [Date], now: Date, calendar: Calendar) {
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        func isThisWeek(_ date: Date) -> Bool {
            guard let week else { return false }
            return date >= week.start && date < week.end && date <= now
        }

        self.records = records.filter { $0.activeSeconds > 0 && isThisWeek($0.endedAt) }
        seconds = self.records.reduce(0) { $0 + $1.activeSeconds }
        // A saved record belongs to the local day it ended. Its elapsed time can span pauses.
        loggedDays = Set(self.records.map { calendar.startOfDay(for: $0.endedAt) })
        if let week {
            dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
        } else {
            dates = []
        }
        studyDays = loggedDays.union(completedDates.filter(isThisWeek).map { calendar.startOfDay(for: $0) }).count
    }
}

struct FocusHistoryView: View {
    @Environment(\.calendar) private var calendar
    @Query(sort: \FocusSessionRecord.endedAt, order: .reverse) private var records: [FocusSessionRecord]
    @Query private var courses: [Course]

    var body: some View {
        let byDay = Dictionary(grouping: records) { calendar.startOfDay(for: $0.endedAt) }
        let byID = Dictionary(courses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        List {
            Text("Focus history")
                .plannerHeading(.largeTitle, weight: .semibold)
                .foregroundStyle(PlannerStyle.ink)
                .accessibilityAddTraits(.isHeader)
                .listRowSeparator(.hidden)
                .listRowBackground(PlannerStyle.background)

            if records.isEmpty {
                ContentUnavailableView(
                    "No focus sessions yet",
                    systemImage: "timer",
                    description: Text("Start a timer from an assignment to log your first session.")
                )
                .listRowSeparator(.hidden)
                .listRowBackground(PlannerStyle.background)
            }
            ForEach(byDay.keys.sorted(by: >), id: \.self) { day in
                Section {
                    ForEach(byDay[day, default: []]) { record in
                        let course = record.courseID.flatMap { byID[$0] }
                        NavigationLink {
                            FocusHistoryDetail(record: record)
                        } label: {
                            FocusTimeRow(
                                title: record.stepTitle ?? record.assignmentTitle ?? "Focus session",
                                subtitle: [record.courseName, record.endedAt.formatted(date: .omitted, time: .shortened)]
                                    .compactMap { $0 }.joined(separator: " · "),
                                tintKey: course?.tintKey ?? record.courseTintKey ?? "slate",
                                icon: course?.icon ?? (record.courseName == nil ? "timer" : "book"),
                                seconds: record.activeSeconds
                            )
                        }
                        .listRowSeparatorTint(PlannerStyle.rule)
                        .listRowBackground(PlannerStyle.background)
                    }
                } header: {
                    Text(dayLabel(day))
                        .plannerFont(.footnote, weight: .semibold)
                        .foregroundStyle(PlannerStyle.muted)
                        .textCase(.uppercase)
                        .tracking(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                        .listRowBackground(PlannerStyle.background)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { DaybookAppearanceButton() }
        }
    }

    private func dayLabel(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }
}

private struct FocusTimeRow: View {
    let title: String
    var subtitle: String? = nil
    let tintKey: String
    let icon: String
    let seconds: Int

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        HStack(alignment: .center, spacing: 12) {
            CourseMark(tintKey: tintKey, icon: icon, size: 21)
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .plannerFont(.body, weight: .semibold)
                        .foregroundStyle(PlannerStyle.ink)
                    if let subtitle {
                        Text(subtitle)
                            .plannerFont(.footnote)
                            .foregroundStyle(PlannerStyle.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(focusDurationLabel(seconds))
                    .plannerFont(.subheadline, weight: .medium)
                    .foregroundStyle(PlannerStyle.muted)
                    .monospacedDigit()
                    .layoutPriority(1)
            }
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
    }
}

struct FocusRecordSummary: View {
    let record: FocusSessionRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(record.endedAt, format: .dateTime.weekday(.wide).month(.wide).day())
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                Text(focusDurationLabel(record.activeSeconds))
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .monospacedDigit()
                Text("Time logged")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Divider().overlay(PlannerStyle.rule)
            Text(record.stepTitle ?? record.assignmentTitle ?? "Focus session")
                .plannerHeading(.title, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            if let title = record.assignmentTitle, record.stepTitle != nil {
                LabeledContent("Assignment", value: title)
            }
            if let course = record.courseName {
                LabeledContent("Course", value: course)
            }
            LabeledContent("Started", value: record.startedAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("Ended", value: record.endedAt.formatted(date: .abbreviated, time: .shortened))
            if record.finishedStep {
                Label("Step completed", systemImage: "checkmark.circle")
                    .foregroundStyle(PlannerStyle.accent)
            }
            if !record.restartNote.isEmpty {
                Divider().overlay(PlannerStyle.rule)
                Text("Restart note")
                    .plannerFont(.subheadline, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Text(record.restartNote)
                    .textSelection(.enabled)
            }
        }
    }
}

private struct FocusHistoryDetail: View {
    let record: FocusSessionRecord

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var assignments: [Assignment]
    @State private var confirmingDeletion = false
    @State private var deletionFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FocusRecordSummary(record: record)
                if let assignment = assignments.first(where: { $0.id == record.assignmentID }) {
                    NavigationLink {
                        AssignmentDetailView(assignment: assignment)
                    } label: {
                        Label("Open assignment", systemImage: "checklist")
                            .frame(minHeight: 44)
                            .foregroundStyle(PlannerStyle.accent)
                    }
                }
                FocusShareButton(record: record)
                Button("Delete focus session", systemImage: "trash", role: .destructive) {
                    confirmingDeletion = true
                }
                .foregroundStyle(PlannerStyle.urgency)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(PlannerStyle.ink)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Focus session")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete this focus session?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
            Button("Delete focus session", role: .destructive, action: deleteSession)
        } message: {
            Text("Its logged time will be removed from your history and recap.")
        }
        .alert("Couldn’t delete this session", isPresented: $deletionFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again.")
        }
    }

    private func deleteSession() {
        context.delete(record)
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            deletionFailed = true
        }
    }
}
