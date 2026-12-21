import SwiftData
import SwiftUI

struct ScheduleImportReview: View {
    @State var draft: ScheduleImportDraft
    let restart: () -> Void
    let close: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \SchoolTerm.startDate, order: .reverse) private var terms: [SchoolTerm]
    @Query private var courses: [Course]
    @Query private var meetings: [ClassMeeting]
    @State private var editing: ScannedMeeting?
    @State private var editingTerm = false
    @State private var viewingOriginal = false
    @State private var savedSummary: String?
    @State private var notice: Notice?
    @State private var failure = ""
    @State private var confirmingRestart = false

    private enum Notice: Identifiable {
        case discard, overlap, failed
        var id: Self { self }
    }

    var body: some View {
        if let savedSummary {
            ContentUnavailableView {
                Label("Schedule added", systemImage: "checkmark.circle")
                    .foregroundStyle(PlannerStyle.accent)
            } description: {
                Text(savedSummary)
            } actions: {
                Button("Done", action: close)
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(PlannerStyle.accentText)
            }
        } else {
            let plan = ScheduleImportPlan(rows: draft.rows, term: draft.term, courses: courses, meetings: meetings, terms: terms)
            review(plan)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { notice = .discard }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Original", systemImage: "doc.text.magnifyingglass") { viewingOriginal = true }
                            .labelStyle(.titleAndIcon)
                            .disabled(draft.previews.isEmpty)
                    }
                }
                .sheet(item: $editing) { row in
                    ImportRowEditor(row: row, previews: draft.previews) { edited in
                        if let index = draft.rows.firstIndex(where: { $0.id == edited.id }) {
                            draft.rows[index] = edited
                        } else {
                            draft.rows.append(edited)
                        }
                    }
                }
                .sheet(isPresented: $editingTerm) {
                    ImportTermEditor(term: draft.term, terms: terms) { draft.term = $0 }
                }
                .sheet(isPresented: $viewingOriginal) {
                    ImportOriginalPages(pages: draft.previews)
                }
                .alert(item: $notice) { alert in
                    switch alert {
                    case .discard:
                        Alert(title: Text("Discard this import?"), message: Text("Your saved schedule will stay as it is."),
                              primaryButton: .destructive(Text("Discard"), action: close), secondaryButton: .cancel(Text("Keep reviewing")))
                    case .overlap:
                        Alert(title: Text("Add overlapping classes?"), message: Text("Some meetings share the same time. You can keep both or go back to edit them."),
                              primaryButton: .default(Text("Keep both"), action: save), secondaryButton: .cancel(Text("Review")))
                    case .failed:
                        Alert(title: Text("Couldn’t add schedule"), message: Text(failure), dismissButton: .default(Text("OK")))
                    }
                }
        }
    }

    private func review(_ plan: ScheduleImportPlan) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Your schedule")
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Text("Compare with the original. Tap a row to edit it or use the checkmark to leave it out.")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                    .padding(.vertical, 8)
                termButton
                Divider()
                if draft.rows.isEmpty {
                    Text("No class rows found")
                        .plannerHeading(.title2, weight: .semibold)
                        .padding(.top, 20)
                    Text("Try a clearer list with days and times beside each class, or add a meeting here.")
                        .plannerFont(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                        .padding(.vertical, 8)
                }
                ForEach($draft.rows) { $row in
                    reviewRow($row, overlap: plan.conflicts.contains(row.id))
                    Divider()
                }
                Button("Add a missing class", systemImage: "plus") { editing = ScannedMeeting() }
                    .frame(minHeight: 48)
                    .padding(.top, 8)
                Button("Choose another schedule") {
                    if draft.rows.isEmpty { restart() } else { confirmingRestart = true }
                }
                .frame(minHeight: 44)
                .confirmationDialog("Discard this draft and choose another schedule?", isPresented: $confirmingRestart, titleVisibility: .visible) {
                    Button("Discard and start over", role: .destructive, action: restart)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 580, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(PlannerStyle.ink)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer(plan)
        }
    }

    private var termButton: some View {
        Button { editingTerm = true } label: {
            HStack {
                Image(systemName: "calendar")
                VStack(alignment: .leading, spacing: 3) {
                    Text(draft.term.name.isEmpty ? "Weekly schedule" : draft.term.name)
                        .plannerFont(.headline)
                    let start = draft.term.start.formatted(date: .abbreviated, time: .omitted)
                    let end = draft.term.end?.formatted(date: .abbreviated, time: .omitted) ?? "No end date"
                    Text("\(start) – \(end)").plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                }
                Spacer()
                Text("Edit").plannerFont(.subheadline, weight: .medium)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Choose a term and set the start and end dates.")
    }

    private func reviewRow(_ binding: Binding<ScannedMeeting>, overlap: Bool) -> some View {
        let row = binding.wrappedValue
        return HStack(alignment: .top, spacing: 4) {
            Button { binding.wrappedValue.isIncluded.toggle() } label: {
                Image(systemName: row.isIncluded ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(row.isIncluded ? PlannerStyle.accent : PlannerStyle.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Include \(row.courseName.isEmpty ? "class" : row.courseName)")
            .accessibilityValue(row.isIncluded ? "Yes" : "No")
            Button { editing = row } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.courseName.isEmpty ? "Unnamed course" : row.courseName).plannerFont(.headline)
                        Text(row.daysAndTimes).plannerFont(.subheadline).monospacedDigit()
                        let details = [row.section, row.meetingName == "Class" ? "" : row.meetingName, row.location]
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        if !details.isEmpty {
                            Text(details).plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                        }
                        if row.isIncluded {
                            if !row.isReady, let reason = row.missingField ?? row.warning {
                                warning(reason)
                            }
                            if overlap { warning("Overlapping meeting") }
                        }
                    }
                    .foregroundStyle(row.isIncluded ? PlannerStyle.ink : PlannerStyle.muted)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(PlannerStyle.muted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Edit this meeting")
        }
        .buttonStyle(.plain)
        .padding(.vertical, 12)
    }

    private func warning(_ reason: String) -> some View {
        Label(reason, systemImage: "exclamationmark.triangle")
            .foregroundStyle(PlannerStyle.urgency)
            .plannerFont(.footnote, weight: .medium)
    }

    private func footer(_ plan: ScheduleImportPlan) -> some View {
        VStack(spacing: 8) {
            Divider()
            if plan.duplicateCount > 0 {
                Text("Skipping \(plan.duplicateCount) duplicate \(plan.duplicateCount == 1 ? "meeting" : "meetings").")
                    .plannerFont(.footnote).foregroundStyle(PlannerStyle.muted)
            }
            if !draft.rows.isEmpty, let problem = plan.errorMessage {
                warning(problem)
            } else if plan.meetingCount > 0 {
                Text(summary(plan))
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            }
            Button {
                if plan.conflicts.isEmpty { save() } else { notice = .overlap }
            } label: {
                Text("Add to my schedule")
                    .plannerFont(.headline)
                    .frame(maxWidth: .infinity, minHeight: 30)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(PlannerStyle.accentText)
            .disabled(plan.errorMessage != nil || plan.meetingCount == 0)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .multilineTextAlignment(.center)
        .background(PlannerStyle.background)
    }

    private func summary(_ plan: ScheduleImportPlan) -> String {
        let courses = plan.newCourseCount == 1 ? "1 new course" : "\(plan.newCourseCount) new courses"
        let meetings = plan.meetingCount == 1 ? "1 weekly meeting" : "\(plan.meetingCount) weekly meetings"
        return "\(courses) · \(meetings)"
    }

    private func save() {
        do {
            let plan = try ScheduleImportPlan.save(rows: draft.rows, term: draft.term, in: context.container)
            guard plan.meetingCount > 0 else {
                failure = "Those meetings are already on your schedule."
                notice = .failed
                return
            }
            savedSummary = summary(plan)
        } catch let error as ScheduleImportPlan.InvalidInput {
            failure = error.localizedDescription
            notice = .failed
        } catch {
            failure = "Your draft is still here. Check the details and try saving again."
            notice = .failed
        }
    }
}

private extension ScannedMeeting {
    var daysAndTimes: String {
        let calendar = Calendar.current
        let days = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 }
            .filter { weekdays.contains($0 + 1) }.map { calendar.shortWeekdaySymbols[$0] }
        let names = days.isEmpty ? "Days missing" : days.joined(separator: ", ")
        func time(_ minutes: Int?) -> String {
            guard let minutes else { return "?" }
            return meetingEditorTime(minutes).formatted(date: .omitted, time: .shortened)
        }
        return "\(names) · \(time(startMinute))–\(time(endMinute))"
    }
}
