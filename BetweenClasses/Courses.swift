import SwiftData
import SwiftUI

struct CoursesView: View {
    @Query(sort: \SchoolTerm.startDate, order: .reverse) private var terms: [SchoolTerm]
    @Query(sort: \Course.name) private var courses: [Course]
    @State private var addingCourse = false
    @State private var addingTerm = false

    var body: some View {
        List {
            if courses.isEmpty && terms.isEmpty {
                ContentUnavailableView {
                    Label("No courses yet", systemImage: "books.vertical")
                } description: {
                    Text("Add a course to organize its classes and assignments.")
                } actions: {
                    Button("Add course") { addingCourse = true }
                }
                .listRowBackground(Color.clear)
            }

            ForEach(terms) { term in
                Section {
                    ForEach(courses.filter { $0.termID == term.id }) { course in
                        courseLink(course)
                    }
                    NavigationLink {
                        TermDetailView(term: term)
                    } label: {
                        Label("Term settings", systemImage: "calendar")
                    }
                } header: {
                    Text(term.name)
                }
            }

            let termIDs = Set(terms.map(\.id))
            let otherCourses = courses.filter { !($0.termID.map(termIDs.contains) ?? false) }
            if !otherCourses.isEmpty {
                Section(terms.isEmpty ? "All courses" : "No term") {
                    ForEach(otherCourses) { course in
                        courseLink(course)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle("Courses")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Add course", systemImage: "book.badge.plus") { addingCourse = true }
                    Button("Add term", systemImage: "calendar.badge.plus") { addingTerm = true }
                } label: {
                    Label("Add course or term", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $addingCourse) {
            NavigationStack { CourseEditor() }
        }
        .sheet(isPresented: $addingTerm) {
            NavigationStack { TermEditor() }
        }
    }

    private func courseLink(_ course: Course) -> some View {
        NavigationLink {
            CourseDetailView(course: course)
        } label: {
            HStack(spacing: 12) {
                CourseMark(tintKey: course.tintKey, icon: course.icon)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(course.name)
                    if !course.section.isEmpty {
                        Text(course.section).plannerFont(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct CourseDetailView: View {
    let course: Course
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var meetings: [ClassMeeting]
    @Query private var assignments: [Assignment]
    @Query private var exceptions: [MeetingException]
    @Query private var terms: [SchoolTerm]
    @State private var editingCourse = false
    @State private var addingMeeting = false
    @State private var confirmingDelete = false
    @State private var saveFailed = false

    private var courseMeetings: [ClassMeeting] {
        meetings.filter { $0.courseID == course.id }.sorted {
            if $0.weekday == $1.weekday { return $0.startMinute < $1.startMinute }
            return $0.weekday < $1.weekday
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    CourseMark(tintKey: course.tintKey, icon: course.icon, size: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(course.name).plannerFont(.headline)
                        if !course.section.isEmpty { Text(course.section).foregroundStyle(.secondary) }
                        if let term = terms.first(where: { $0.id == course.termID }) {
                            Text(term.name).plannerFont(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                if !course.notes.isEmpty { Text(course.notes) }
            }

            Section {
                NavigationLink {
                    ScheduleView(courseID: course.id)
                } label: {
                    Label("Course schedule", systemImage: "calendar")
                }
                NavigationLink {
                    CourseAssignmentsView(course: course)
                } label: {
                    Label("Course assignments", systemImage: "checklist")
                }
            }

            Section("Class meetings") {
                ForEach(courseMeetings) { meeting in
                    NavigationLink {
                        MeetingSeriesView(meeting: meeting, course: course)
                    } label: {
                        HStack(spacing: 12) {
                            CourseMark(tintKey: course.tintKey, icon: meeting.iconOverride ?? course.icon)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(meeting.name)
                                Text(meetingTimeLabel(meeting))
                                    .plannerFont(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button("Add class meeting", systemImage: "plus") { addingMeeting = true }
            }

            Section {
                Button("Delete course", role: .destructive) { confirmingDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle("Course")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editingCourse = true } } }
        .sheet(isPresented: $editingCourse) {
            NavigationStack { CourseEditor(course: course) }
        }
        .sheet(isPresented: $addingMeeting) {
            let term = terms.first { $0.id == course.termID }
            NavigationStack { MeetingSeriesEditor(course: course, firstDate: term?.startDate, lastDate: term?.endDate) }
        }
        .confirmationDialog("Delete this course?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete course", role: .destructive, action: deleteCourse)
        } message: {
            Text("Its class meetings will be removed. Assignments will move to No course.")
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func deleteCourse() {
        for assignment in assignments where assignment.courseID == course.id {
            assignment.courseID = nil
        }
        let meetingIDs = Set(courseMeetings.map(\.id))
        for exception in exceptions where meetingIDs.contains(exception.meetingID) {
            modelContext.delete(exception)
        }
        for meeting in courseMeetings { modelContext.delete(meeting) }
        modelContext.delete(course)
        if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
    }
}

private struct CourseAssignmentsView: View {
    let course: Course
    @Query private var assignments: [Assignment]

    private var courseAssignments: [Assignment] {
        assignments.filter { $0.courseID == course.id }.sorted {
            let first = PlannerCalendar.deadline(for: $0) ?? .distantFuture
            let second = PlannerCalendar.deadline(for: $1) ?? .distantFuture
            return first == second ? $0.createdAt < $1.createdAt : first < second
        }
    }

    var body: some View {
        List(courseAssignments) { assignment in
            NavigationLink {
                AssignmentDetailView(assignment: assignment)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(assignment.title)
                    Text(deadlineLabel(for: assignment))
                        .plannerFont(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .overlay {
            if courseAssignments.isEmpty {
                ContentUnavailableView("No assignments", systemImage: "checklist")
            }
        }
        .navigationTitle(course.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func deadlineLabel(for assignment: Assignment) -> String {
        if assignment.completedAt != nil { return "Done" }
        guard let day = assignment.dueDate else { return "No due date" }
        if assignment.dueHasTime {
            return "Due \(day.formatted(date: .abbreviated, time: .shortened))"
        }
        return "Due \(day.formatted(date: .abbreviated, time: .omitted))"
    }
}

private struct CourseEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SchoolTerm.startDate, order: .reverse) private var terms: [SchoolTerm]
    let course: Course?
    @State private var name: String
    @State private var section: String
    @State private var termID: UUID?
    @State private var tintKey: String
    @State private var icon: String
    @State private var notes: String
    @State private var saveFailed = false

    init(course: Course? = nil) {
        self.course = course
        _name = State(initialValue: course?.name ?? "")
        _section = State(initialValue: course?.section ?? "")
        _termID = State(initialValue: course?.termID)
        _tintKey = State(initialValue: course?.tintKey ?? "teal")
        _icon = State(initialValue: course?.icon ?? "book")
        _notes = State(initialValue: course?.notes ?? "")
    }

    var body: some View {
        Form {
            Section("Course details") {
                TextField("Course name", text: $name)
                TextField("Section (optional)", text: $section)
                Picker("Term", selection: $termID) {
                    Text("No term").tag(nil as UUID?)
                    ForEach(terms) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            CourseAppearanceFields(tintKey: $tintKey, icon: $icon)
            Section("Notes") {
                TextField("Room, syllabus, or other details", text: $notes, axis: .vertical)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle(course == nil ? "New course" : "Edit course")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func save() {
        let edited = course ?? Course(name: name)
        edited.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.termID = termID
        edited.section = section.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.tintKey = tintKey
        edited.icon = icon
        edited.notes = notes
        if course == nil { modelContext.insert(edited) }
        if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
    }
}

private struct TermDetailView: View {
    let term: SchoolTerm
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var courses: [Course]
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var saveFailed = false

    var body: some View {
        List {
            Section {
                LabeledContent("Start", value: term.startDate.formatted(date: .abbreviated, time: .omitted))
                if let date = term.endDate {
                    LabeledContent("End", value: date.formatted(date: .abbreviated, time: .omitted))
                }
            }
            Section {
                Button("Delete term", role: .destructive) { confirmingDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle(term.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) {
            NavigationStack { TermEditor(term: term) }
        }
        .confirmationDialog("Delete this term?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete term", role: .destructive) {
                for course in courses where course.termID == term.id { course.termID = nil }
                modelContext.delete(term)
                if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
            }
        } message: {
            Text("Its courses and assignments will still be available.")
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }
}

private struct TermEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let term: SchoolTerm?
    @State private var name: String
    @State private var start: Date
    @State private var hasEnd: Bool
    @State private var end: Date
    @State private var saveFailed = false

    init(term: SchoolTerm? = nil) {
        self.term = term
        _name = State(initialValue: term?.name ?? "")
        _start = State(initialValue: term?.startDate ?? .now)
        _hasEnd = State(initialValue: term?.endDate != nil)
        let startDate = term?.startDate ?? .now
        _end = State(initialValue: max(term?.endDate ?? startDate, startDate))
    }

    var body: some View {
        Form {
            TextField("Term name", text: $name)
            DatePicker("Start date", selection: $start, displayedComponents: .date)
            Toggle("Set an end date", isOn: $hasEnd)
            if hasEnd {
                DatePicker("End date", selection: $end, in: Calendar.current.startOfDay(for: start)..., displayedComponents: .date)
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background)
        .navigationTitle(term == nil ? "New term" : "Edit term")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: start) { _, date in if end < date { end = date } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func save() {
        let calendar = Calendar.current
        let edited = term ?? SchoolTerm(name: name)
        edited.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        edited.startDate = calendar.startOfDay(for: start)
        edited.endDate = hasEnd ? calendar.startOfDay(for: end) : nil
        if term == nil { modelContext.insert(edited) }
        if savePlannerChanges(modelContext) { dismiss() } else { saveFailed = true }
    }
}

func savePlannerChanges(_ context: ModelContext) -> Bool {
    do {
        try context.save()
        return true
    } catch {
        context.rollback()
        return false
    }
}

extension View {
    func plannerSaveAlert(isPresented: Binding<Bool>) -> some View {
        alert("Couldn’t save changes", isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Please try again.")
        }
    }
}
