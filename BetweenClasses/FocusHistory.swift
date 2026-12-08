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
    @AppStorage("weeklyGoalDays") private var weeklyGoalDays = 0
    @AppStorage("weeklyGoalMinutes") private var weeklyGoalMinutes = 0
    @Query(sort: \FocusSessionRecord.endedAt, order: .reverse) private var history: [FocusSessionRecord]
    @State private var showsCourseTime = false

    var body: some View {
        let week = FocusWeekSummary(records: history, completedDates: completedDates, now: max(now, .now), calendar: calendar)
        let metricsLayout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 24))

        VStack(alignment: .leading, spacing: 12) {
            Divider().overlay(PlannerStyle.rule)

            Text("This week")
                .plannerFont(.headline)
                .accessibilityAddTraits(.isHeader)

            if week.records.isEmpty {
                Text("No focus time logged this week.")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            } else {
                metricsLayout {
                    metric(focusDurationLabel(week.seconds), label: "Time logged")
                    metric(week.focusDays.formatted(), label: "Days with focus logs")
                        .accessibilityHint("Each session counts on the day it ends.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                DisclosureGroup(isExpanded: $showsCourseTime) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(courseTimes(week.records)) { course in
                            HStack(alignment: .top, spacing: 8) {
                                CourseMark(tintKey: course.tintKey, icon: course.icon)
                                let labelLayout = typeSize.isAccessibilitySize
                                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                                labelLayout {
                                    Text(course.name)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(focusDurationLabel(course.seconds))
                                        .foregroundStyle(PlannerStyle.muted)
                                        .monospacedDigit()
                                }
                            }
                            .plannerFont(.subheadline)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 10)
                } label: {
                    Text("Time by course").plannerFont(.subheadline, weight: .medium)
                }
            }

            if weeklyGoalDays > 0 {
                ProgressView(value: Double(min(week.studyDays, weeklyGoalDays)), total: Double(weeklyGoalDays)) {
                    Text("\(week.studyDays) of \(weeklyGoalDays) study days")
                        .plannerFont(.subheadline)
                }
            }

            if weeklyGoalMinutes > 0 {
                let goalSeconds = weeklyGoalMinutes * 60
                ProgressView(value: Double(min(week.seconds, goalSeconds)), total: Double(goalSeconds)) {
                    Text("Time goal · \(focusDurationLabel(week.seconds)) of \(focusDurationLabel(goalSeconds))")
                        .plannerFont(.subheadline)
                }
            }

            NavigationLink {
                FocusHistoryView()
            } label: {
                HStack(spacing: 8) {
                    Label("Focus history", systemImage: "clock.arrow.circlepath")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote)
                        .accessibilityHidden(true)
                }
                .plannerFont(.subheadline, weight: .medium)
                .foregroundStyle(PlannerStyle.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
        }
    }

    private func metric(_ value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .plannerFont(.title3, weight: .semibold)
                .monospacedDigit()
            Text(label)
                .plannerFont(.footnote)
                .foregroundStyle(PlannerStyle.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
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
    let focusDays: Int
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
        let loggedDays = Set(self.records.map { calendar.startOfDay(for: $0.endedAt) })
        focusDays = loggedDays.count
        studyDays = loggedDays.union(completedDates.filter(isThisWeek).map { calendar.startOfDay(for: $0) }).count
    }
}

struct FocusHistoryView: View {
    @Environment(\.calendar) private var calendar
    @Query(sort: \FocusSessionRecord.endedAt, order: .reverse) private var records: [FocusSessionRecord]

    var body: some View {
        let byDay = Dictionary(grouping: records) { calendar.startOfDay(for: $0.endedAt) }

        List {
            ForEach(byDay.keys.sorted(by: >), id: \.self) { day in
                Section {
                    ForEach(byDay[day, default: []]) { record in
                        NavigationLink {
                            FocusHistoryDetail(record: record)
                        } label: {
                            FocusHistoryRow(record: record)
                        }
                        .listRowBackground(PlannerStyle.surface)
                    }
                } header: {
                    Text(day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
                        .textCase(nil)
                        .plannerFont(.subheadline, weight: .semibold)
                        .foregroundStyle(PlannerStyle.ink)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .overlay {
            if records.isEmpty {
                ContentUnavailableView(
                    "No focus sessions yet",
                    systemImage: "timer",
                    description: Text("Start a timer from an assignment to log your first session.")
                )
            }
        }
        .navigationTitle("Focus history")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FocusHistoryRow: View {
    let record: FocusSessionRecord

    var body: some View {
        TimelineRow(time: record.endedAt.formatted(date: .omitted, time: .shortened)) {
            HStack(alignment: .top, spacing: 8) {
                CourseMark(tintKey: record.courseTintKey ?? "slate", icon: record.courseName == nil ? "timer" : "book")
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.stepTitle ?? record.assignmentTitle ?? "Focus session")
                        .plannerFont(.body, weight: .medium)
                        .foregroundStyle(PlannerStyle.ink)
                    Text([record.courseName, focusDurationLabel(record.activeSeconds)].compactMap { $0 }.joined(separator: " · "))
                        .plannerFont(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                }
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
        List {
            Section {
                Text(record.stepTitle ?? record.assignmentTitle ?? "Focus session")
                    .plannerHeading(.title2, weight: .semibold)
                if let title = record.assignmentTitle, record.stepTitle != nil {
                    LabeledContent("Assignment", value: title)
                }
                if let course = record.courseName {
                    LabeledContent("Course", value: course)
                }
                LabeledContent("Time logged", value: focusDurationLabel(record.activeSeconds))
                LabeledContent("Started", value: record.startedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Ended", value: record.endedAt.formatted(date: .abbreviated, time: .shortened))
                if record.finishedStep {
                    Label("Step completed", systemImage: "checkmark.circle")
                }
            }
            .listRowBackground(PlannerStyle.surface)

            if !record.restartNote.isEmpty {
                Section("Restart note") {
                    Text(record.restartNote)
                        .textSelection(.enabled)
                }
                .listRowBackground(PlannerStyle.surface)
            }

            Section {
                if let assignment = assignments.first(where: { $0.id == record.assignmentID }) {
                    NavigationLink {
                        AssignmentDetailView(assignment: assignment)
                    } label: {
                        Label("Open assignment", systemImage: "checklist")
                    }
                }
                FocusShareButton(record: record)
                Button("Delete focus session", systemImage: "trash", role: .destructive) {
                    confirmingDeletion = true
                }
            }
            .listRowBackground(PlannerStyle.surface)
        }
        .foregroundStyle(PlannerStyle.ink)
        .scrollContentBackground(.hidden)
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
