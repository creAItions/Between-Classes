import SwiftData
import SwiftUI

struct WorkPlanSheet: View {
    let assignment: Assignment
    let step: AssignmentStep?
    let session: WorkSession?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var meetings: [ClassMeeting]
    @Query private var exceptions: [MeetingException]
    @Query private var courses: [Course]
    @Query private var assignments: [Assignment]
    @Query private var steps: [AssignmentStep]
    @Query private var workSessions: [WorkSession]
    @State private var startsAt: Date
    @State private var duration: Int
    @State private var confirmsRemoval = false
    @State private var saveFailed = false

    init(assignment: Assignment, step: AssignmentStep? = nil, session: WorkSession? = nil) {
        self.assignment = assignment
        self.step = step
        self.session = session
        let nextStart = Self.roundUp(.now)
        _startsAt = State(initialValue: session.flatMap { $0.scheduledAt > .now ? $0.scheduledAt : nil } ?? nextStart)
        _duration = State(initialValue: min(240, max(5, session?.durationMinutes ?? step?.estimatedMinutes ?? 25)))
    }

    var body: some View {
        let availableTimes = suggestions

        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step?.title ?? assignment.title)
                            .plannerFont(.headline)
                        if step != nil {
                            Text(assignment.title)
                                .plannerFont(.subheadline)
                        }
                        Text(assignmentDeadlineText(assignment))
                            .plannerFont(.footnote)
                    }
                    .foregroundStyle(PlannerStyle.ink)
                    .padding(.vertical, 5)
                }
                .listRowBackground(PlannerStyle.surface)

                Section("Work session") {
                    DatePicker("Start", selection: $startsAt)
                    Stepper("\(duration) min", value: $duration, in: 5...240, step: 5)
                        .accessibilityLabel("Work session length")
                        .accessibilityValue("\(duration) minutes")
                    if startsInPast {
                        Label("Choose a future time", systemImage: "clock")
                            .foregroundStyle(PlannerStyle.urgency)
                    } else {
                        if let collision {
                            Label("Overlaps \(collision.label)", systemImage: "calendar.badge.exclamationmark")
                                .foregroundStyle(PlannerStyle.urgency)
                        }
                        if let deadline = PlannerCalendar.deadline(for: assignment), endsAt > deadline {
                            Label("Ends after the deadline", systemImage: "clock.badge.exclamationmark")
                                .foregroundStyle(PlannerStyle.urgency)
                        }
                    }
                }
                .listRowBackground(PlannerStyle.surface)

                if !availableTimes.isEmpty {
                    Section("Time around classes") {
                        ForEach(availableTimes, id: \.self) { date in
                            Button {
                                startsAt = date
                            } label: {
                                HStack(spacing: 12) {
                                    Text(date.formatted(.dateTime.weekday(.wide).hour().minute()))
                                    Spacer()
                                    if Calendar.current.isDate(startsAt, equalTo: date, toGranularity: .minute) {
                                        Image(systemName: "checkmark")
                                            .accessibilityLabel("Selected")
                                    }
                                }
                                .frame(minHeight: 36)
                                .contentShape(Rectangle())
                            }
                        }
                    }
                    .listRowBackground(PlannerStyle.surface)
                }

                if session != nil {
                    Section {
                        Button("Remove work session", role: .destructive) {
                            confirmsRemoval = true
                        }
                    }
                    .listRowBackground(PlannerStyle.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(PlannerStyle.background)
            .navigationTitle(session == nil ? "Plan a time" : "Move session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .bold()
                        .disabled(startsInPast || assignment.completedAt != nil || step?.completedAt != nil)
                }
            }
            .confirmationDialog(
                "Remove this work session?",
                isPresented: $confirmsRemoval,
                titleVisibility: .visible
            ) {
                Button("Remove work session", role: .destructive) {
                    if let session {
                        context.delete(session)
                        commit()
                    }
                }
            } message: {
                Text("The assignment and its deadline stay on your list.")
            }
            .alert("Couldn’t save the work session", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your changes are still in this form. Try again.")
            }
        }
    }

    private struct OccupiedTime {
        let start: Date
        let end: Date
        let label: String

        func overlaps(_ otherStart: Date, _ otherEnd: Date) -> Bool {
            start < otherEnd && end > otherStart
        }
    }

    private var startsInPast: Bool {
        let thisMinute = Calendar.current.dateInterval(of: .minute, for: .now)?.start ?? .now
        return startsAt < thisMinute
    }

    private var endsAt: Date {
        startsAt.addingTimeInterval(TimeInterval(duration * 60))
    }

    private var collision: OccupiedTime? {
        let calendar = Calendar.current
        let sameDay = calendar.isDate(startsAt, inSameDayAs: endsAt)
        let times = occupiedTimes(on: startsAt) + (sameDay ? [] : occupiedTimes(on: endsAt))
        return times.first { $0.overlaps(startsAt, endsAt) }
    }

    private var suggestions: [Date] {
        let calendar = Calendar.current
        let now = Date.now
        let today = calendar.startOfDay(for: now)

        return (0...2).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day),
                let evening = calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day)
            else { return nil }

            let limit = min(evening, PlannerCalendar.deadline(for: assignment) ?? evening)
            let length = TimeInterval(duration * 60)
            let occupied = occupiedTimes(on: day)
            var candidate = Self.roundUp(max(now, morning))
            while candidate.addingTimeInterval(length) <= limit {
                guard let overlap = occupied.first(where: {
                    $0.overlaps(candidate, candidate.addingTimeInterval(length))
                }) else { return candidate }
                candidate = Self.roundUp(overlap.end)
            }
            return nil
        }
    }

    private func occupiedTimes(on date: Date) -> [OccupiedTime] {
        let calendar = Calendar.current
        let days = [calendar.date(byAdding: .day, value: -1, to: date), date].compactMap { $0 }
        let classTimes = days.flatMap { day in
            PlannerCalendar.occurrences(on: day, meetings: meetings, exceptions: exceptions).map { occurrence in
                let name = courses.first { $0.id == occurrence.meeting.courseID }?.name
                let label = name ?? occurrence.meeting.name
                return OccupiedTime(
                    start: occurrence.startsAt,
                    end: occurrence.endsAt,
                    label: label.isEmpty ? "a class" : label
                )
            }
        }
        let activeAssignments = Dictionary(
            assignments.filter { $0.completedAt == nil }.map { ($0.id, $0.title) },
            uniquingKeysWith: { first, _ in first }
        )
        let openStepIDs = Set(steps.filter { $0.completedAt == nil }.map(\.id))
        let plannedTimes = workSessions.compactMap { work -> OccupiedTime? in
            guard work.id != session?.id, work.completedAt == nil,
                let title = activeAssignments[work.assignmentID],
                work.stepID.map(openStepIDs.contains) ?? true
            else { return nil }

            return OccupiedTime(
                start: work.scheduledAt,
                end: work.scheduledAt.addingTimeInterval(TimeInterval(work.durationMinutes * 60)),
                label: title
            )
        }
        return (classTimes + plannedTimes).sorted { $0.start < $1.start }
    }

    private static func roundUp(_ date: Date) -> Date {
        let quarterHour: TimeInterval = 15 * 60
        let seconds = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: ceil(seconds / quarterHour) * quarterHour)
    }

    private func save() {
        guard !startsInPast, assignment.completedAt == nil, step?.completedAt == nil else { return }
        if let session {
            session.scheduledAt = startsAt
            session.durationMinutes = duration
        } else {
            context.insert(WorkSession(
                assignmentID: assignment.id,
                stepID: step?.id,
                scheduledAt: startsAt,
                durationMinutes: duration
            ))
        }
        commit()
    }

    private func commit() {
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }
}
