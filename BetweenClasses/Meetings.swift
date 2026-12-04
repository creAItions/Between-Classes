import SwiftData
import SwiftUI

func meetingTimeLabel(_ meeting: ClassMeeting) -> String {
    let calendar = Calendar.current
    let weekday = calendar.weekdaySymbols.indices.contains(meeting.weekday - 1)
        ? calendar.weekdaySymbols[meeting.weekday - 1] : "Class meeting"
    let start = meetingEditorTime(meeting.startMinute).formatted(date: .omitted, time: .shortened)
    let end = meetingEditorTime(meeting.endMinute).formatted(date: .omitted, time: .shortened)
    let repeatLabel = meeting.intervalWeeks == 2 ? " · Every other week" : ""
    return "\(weekday) · \(start)–\(end)\(repeatLabel)"
}

private func meetingEditorTime(_ minute: Int) -> Date {
    let calendar = Calendar.current
    let normalized = min(max(0, minute), 1440) % 1440
    let reference = Date(timeIntervalSinceReferenceDate: 0)
    return calendar.date(bySettingHour: normalized / 60, minute: normalized % 60, second: 0, of: reference) ?? reference
}

private func meetingMinute(_ date: Date) -> Int {
    let values = Calendar.current.dateComponents([.hour, .minute], from: date)
    return (values.hour ?? 0) * 60 + (values.minute ?? 0)
}

struct MeetingSeriesEditor: View {
    let course: Course
    let meeting: ClassMeeting?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var name: String
    @State private var weekday: Int
    @State private var startsAt: Date
    @State private var endsAt: Date
    @State private var location: String
    @State private var firstDate: Date
    @State private var hasEndDate: Bool
    @State private var lastDate: Date
    @State private var intervalWeeks: Int
    @State private var usesCourseIcon: Bool
    @State private var chosenIcon: String
    @State private var saveFailed = false

    init(course: Course, meeting: ClassMeeting? = nil, firstDate: Date? = nil, lastDate: Date? = nil) {
        self.course = course
        self.meeting = meeting
        let first = meeting?.firstDate ?? firstDate ?? .now
        let last = meeting == nil ? lastDate : meeting?.lastDate
        _name = State(initialValue: meeting?.name ?? "Class")
        _weekday = State(initialValue: meeting?.weekday ?? Calendar.current.component(.weekday, from: first))
        _startsAt = State(initialValue: meetingEditorTime(meeting?.startMinute ?? 540))
        _endsAt = State(initialValue: meetingEditorTime(meeting?.endMinute ?? 600))
        _location = State(initialValue: meeting?.location ?? "")
        _firstDate = State(initialValue: first)
        _hasEndDate = State(initialValue: last != nil)
        _lastDate = State(initialValue: max(last ?? first, first))
        _intervalWeeks = State(initialValue: meeting?.intervalWeeks ?? 1)
        _usesCourseIcon = State(initialValue: meeting?.iconOverride == nil)
        _chosenIcon = State(initialValue: meeting?.iconOverride ?? course.icon)
    }

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && meetingMinute(startsAt) != meetingMinute(endsAt)
    }

    var body: some View {
        Form {
            Section("Class meeting") {
                TextField("Meeting name", text: $name)
                TextField("Location (optional)", text: $location)
            }

            Section("Schedule") {
                Picker("Day", selection: $weekday) {
                    ForEach(0..<7) { offset in
                        let day = (Calendar.current.firstWeekday - 1 + offset) % 7
                        Text(Calendar.current.weekdaySymbols[day]).tag(day + 1)
                    }
                }
                DatePicker("Starts", selection: $startsAt, displayedComponents: .hourAndMinute)
                DatePicker("Ends", selection: $endsAt, displayedComponents: .hourAndMinute)
                if meetingMinute(endsAt) < meetingMinute(startsAt) {
                    Text("Ends the next day").plannerFont(.footnote).foregroundStyle(.secondary)
                }
                if meetingMinute(endsAt) == meetingMinute(startsAt) {
                    Text("Choose two different times").plannerFont(.footnote).foregroundStyle(.secondary)
                }
                Picker("Repeats", selection: $intervalWeeks) {
                    Text("Every week").tag(1)
                    Text("Every other week").tag(2)
                }
                DatePicker("Starts on or after", selection: $firstDate, displayedComponents: .date)
                Toggle("Set an end date", isOn: $hasEndDate)
                if hasEndDate {
                    DatePicker("End date", selection: $lastDate, in: Calendar.current.startOfDay(for: firstDate)..., displayedComponents: .date)
                }
            }

            Section("Meeting icon") {
                Picker("Icon", selection: $usesCourseIcon) {
                    Text("Use course icon").tag(true)
                    Text("Use a different icon").tag(false)
                }
                if !usesCourseIcon {
                    NavigationLink {
                        IconPicker(selection: $chosenIcon, allowsNone: false)
                    } label: {
                        Label {
                            Text("Choose icon")
                        } icon: {
                            CourseMark(tintKey: course.tintKey, icon: chosenIcon)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle(meeting == nil ? "New meeting" : "Edit meeting")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: firstDate) { _, date in if lastDate < date { lastDate = date } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!valid) }
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func save() {
        let calendar = Calendar.current
        let start = meetingMinute(startsAt)
        let end = meetingMinute(endsAt)
        let firstDay = calendar.startOfDay(for: firstDate)
        let edited = meeting ?? ClassMeeting(
            courseID: course.id,
            name: name,
            weekday: weekday,
            startMinute: start,
            endMinute: end,
            firstDate: firstDay
        )
        edited.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.weekday = weekday
        edited.startMinute = start
        edited.endMinute = end
        edited.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.firstDate = firstDay
        edited.lastDate = hasEndDate ? calendar.startOfDay(for: lastDate) : nil
        edited.intervalWeeks = intervalWeeks
        edited.iconOverride = usesCourseIcon ? nil : chosenIcon
        if meeting == nil { modelContext.insert(edited) }
        if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
    }
}

struct MeetingSeriesView: View {
    let meeting: ClassMeeting
    let course: Course
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MeetingException.originalDate, order: .reverse) private var exceptions: [MeetingException]
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var saveFailed = false

    private var meetingChanges: [MeetingException] {
        exceptions.filter { $0.meetingID == meeting.id }
    }

    var body: some View {
        List {
            Section {
                Label {
                    Text(course.name)
                } icon: {
                    CourseMark(tintKey: course.tintKey, icon: meeting.iconOverride ?? course.icon)
                }
                Text(meetingTimeLabel(meeting))
                if !meeting.location.isEmpty { LabeledContent("Location", value: meeting.location) }
                LabeledContent("Starts", value: meeting.firstDate.formatted(date: .abbreviated, time: .omitted))
                if let lastDate = meeting.lastDate {
                    LabeledContent("Ends", value: lastDate.formatted(date: .abbreviated, time: .omitted))
                }
            }
            if !meetingChanges.isEmpty {
                Section("Changes to individual meetings") {
                    ForEach(meetingChanges) { change in
                        let occurrences = PlannerCalendar.occurrences(on: change.originalDate, meetings: [meeting], exceptions: [])
                        if let occurrence = occurrences.first {
                            NavigationLink {
                                MeetingDetailView(occurrence: occurrence)
                            } label: {
                                LabeledContent {
                                    Text(change.replacementStart == nil ? "Canceled" : "Moved")
                                } label: {
                                    Text(change.originalDate, format: .dateTime.month().day().year())
                                }
                            }
                        } else {
                            Button("Remove change for \(change.originalDate.formatted(date: .abbreviated, time: .omitted))", role: .destructive) {
                                modelContext.delete(change)
                                saveFailed = !savePlannerChanges(modelContext)
                            }
                        }
                    }
                }
            }
            Section {
                Button("Delete meeting series", role: .destructive) { confirmingDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle(meeting.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) {
            NavigationStack { MeetingSeriesEditor(course: course, meeting: meeting) }
        }
        .confirmationDialog("Delete all meetings in this series?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete meeting series", role: .destructive) {
                for change in meetingChanges { modelContext.delete(change) }
                modelContext.delete(meeting)
                if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
            }
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }
}

struct MeetingDetailView: View {
    let occurrence: ClassOccurrence
    @Environment(\.modelContext) private var modelContext
    @Query private var courses: [Course]
    @Query private var exceptions: [MeetingException]
    @State private var moving = false
    @State private var exporting = false
    @State private var confirmingCancel = false
    @State private var saveFailed = false

    private var course: Course? { courses.first { $0.id == occurrence.meeting.courseID } }
    private var change: MeetingException? {
        exceptions.first {
            $0.meetingID == occurrence.meeting.id && Calendar.current.isDate($0.originalDate, inSameDayAs: occurrence.originalDate)
        }
    }
    private var isCanceled: Bool { change != nil && change?.replacementStart == nil }
    private var original: ClassOccurrence {
        PlannerCalendar.occurrences(on: occurrence.originalDate, meetings: [occurrence.meeting], exceptions: []).first ?? occurrence
    }
    private var start: Date { change?.replacementStart ?? original.startsAt }
    private var end: Date { change?.replacementEnd ?? original.endsAt }
    private var location: String { change?.replacementLocation ?? original.location }

    var body: some View {
        List {
            Section {
                if let course {
                    NavigationLink {
                        CourseDetailView(course: course)
                    } label: {
                        Label {
                            Text(course.name)
                        } icon: {
                            CourseMark(tintKey: course.tintKey, icon: occurrence.meeting.iconOverride ?? course.icon)
                        }
                    }
                }
                if isCanceled {
                    Label("Canceled", systemImage: "calendar.badge.minus")
                } else if change != nil {
                    LabeledContent("Originally", value: original.startsAt.formatted(date: .abbreviated, time: .shortened))
                }
                LabeledContent("Starts", value: start.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Ends", value: end.formatted(date: .abbreviated, time: .shortened))
                if !location.isEmpty { LabeledContent("Location", value: location) }
            }
            Section("This meeting") {
                if !isCanceled {
                    Button("Move this meeting", systemImage: "calendar") { moving = true }
                    Button("Add to Calendar", systemImage: "calendar.badge.plus") { exporting = true }
                    Button("Cancel this meeting", role: .destructive) { confirmingCancel = true }
                }
                if let change {
                    Button("Restore original meeting", systemImage: "arrow.uturn.backward") {
                        modelContext.delete(change)
                        saveFailed = !savePlannerChanges(modelContext)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle(occurrence.meeting.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $moving) {
            NavigationStack {
                MeetingOccurrenceEditor(occurrence: occurrence, change: change, start: start, end: end, location: location)
            }
        }
        .sheet(isPresented: $exporting) {
            CalendarExportSheet(title: [course?.name, occurrence.meeting.name].compactMap { $0 }.joined(separator: " · "), startsAt: start, endsAt: end, location: location)
        }
        .confirmationDialog("Cancel this meeting?", isPresented: $confirmingCancel, titleVisibility: .visible) {
            Button("Cancel this meeting", role: .destructive, action: cancel)
        } message: {
            Text("Other meetings in the series will stay on the schedule.")
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func cancel() {
        let edited = change ?? MeetingException(meetingID: occurrence.meeting.id, originalDate: occurrence.originalDate)
        edited.replacementStart = nil
        edited.replacementEnd = nil
        edited.replacementLocation = nil
        if change == nil { modelContext.insert(edited) }
        saveFailed = !savePlannerChanges(modelContext)
    }
}

private struct MeetingOccurrenceEditor: View {
    let occurrence: ClassOccurrence
    let change: MeetingException?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var start: Date
    @State private var end: Date
    @State private var location: String
    @State private var saveFailed = false

    init(occurrence: ClassOccurrence, change: MeetingException?, start: Date, end: Date, location: String) {
        self.occurrence = occurrence
        self.change = change
        _start = State(initialValue: start)
        _end = State(initialValue: end)
        _location = State(initialValue: location)
    }

    var body: some View {
        Form {
            DatePicker("Starts", selection: $start)
            DatePicker("Ends", selection: $end)
            if end <= start {
                Text("Choose an end time after the start").plannerFont(.footnote).foregroundStyle(.secondary)
            }
            TextField("Location (optional)", text: $location)
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle("Move meeting")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: start) { previous, current in
            end = end.addingTimeInterval(current.timeIntervalSince(previous))
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(end <= start) }
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func save() {
        let edited = change ?? MeetingException(meetingID: occurrence.meeting.id, originalDate: occurrence.originalDate)
        edited.replacementStart = start
        edited.replacementEnd = end
        edited.replacementLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if change == nil { modelContext.insert(edited) }
        if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
    }
}
