import SwiftData
import SwiftUI

struct CoursesView: View {
    @Query(sort: \SchoolTerm.startDate, order: .reverse) private var terms: [SchoolTerm]
    @Query(sort: \Course.name) private var courses: [Course]
    @State private var addingCourse = false
    @State private var addingTerm = false
    @State private var importingSchedule = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text("Courses")
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 12)

                if courses.isEmpty && terms.isEmpty {
                    ContentUnavailableView {
                        Label("No courses yet", systemImage: "books.vertical")
                    } description: {
                        Text("Add a course to organize its classes and assignments.")
                    } actions: {
                        Button("Import schedule", systemImage: "doc.viewfinder") { importingSchedule = true }
                            .buttonStyle(.bordered)
                        Button("Add course") { addingCourse = true }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(PlannerStyle.accentText)
                    }
                }

                ForEach(terms) { term in
                    HStack {
                        courseCaption(term.name)
                        Spacer()
                        NavigationLink {
                            TermDetailView(term: term)
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Term settings for \(term.name)")
                    }
                    .padding(.top, 8)
                    ForEach(courses.filter { $0.termID == term.id }) { course in
                        courseLink(course)
                    }
                }

                let termIDs = Set(terms.map(\.id))
                let otherCourses = courses.filter { !($0.termID.map(termIDs.contains) ?? false) }
                if !otherCourses.isEmpty {
                    if !terms.isEmpty {
                        courseCaption("No term").padding(.vertical, 14)
                    }
                    ForEach(otherCourses) { course in
                        courseLink(course)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .foregroundStyle(PlannerStyle.ink)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            DaybookActionBar {
                Text(courses.count == 1 ? "1 course" : "\(courses.count) courses")
                    .plannerFont(.subheadline, weight: .medium)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                DaybookAppearanceButton()
                Menu {
                    Button("Add course", systemImage: "book.badge.plus") { addingCourse = true }
                    Button("Add term", systemImage: "calendar.badge.plus") { addingTerm = true }
                    Button("Import schedule", systemImage: "doc.viewfinder") { importingSchedule = true }
                } label: {
                    DaybookAddLabel()
                }
                .accessibilityLabel("Add course, add term or import schedule")
            }
        }
        .sheet(isPresented: $importingSchedule) { ScheduleImportView() }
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
            HStack(spacing: 14) {
                CourseMark(tintKey: course.tintKey, icon: course.icon, size: 21)
                VStack(alignment: .leading, spacing: 3) {
                    Text(course.name).plannerFont(.headline)
                    if !course.section.isEmpty {
                        Text(course.section).plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                    }
                }
                Spacer(minLength: 0)
                courseChevron
            }
            .padding(.vertical, 10)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { courseRule }
    }
}

@MainActor private var courseRule: some View {
    Divider().overlay(PlannerStyle.rule)
}

@MainActor private var courseChevron: some View {
    Image(systemName: "chevron.right")
        .font(.footnote.weight(.medium))
        .foregroundStyle(PlannerStyle.muted)
        .accessibilityHidden(true)
}

@MainActor private func courseCaption(_ title: String) -> some View {
    Text(title)
        .tracking(1)
        .plannerFont(.caption, weight: .semibold)
        .textCase(.uppercase)
        .foregroundStyle(PlannerStyle.muted)
        .accessibilityAddTraits(.isHeader)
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

    private var courseTerm: SchoolTerm? { terms.first { $0.id == course.termID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                courseHeading
                courseRule
                scheduleLink
                if !course.notes.isEmpty {
                    Text(course.notes)
                        .plannerFont(.subheadline)
                        .foregroundStyle(PlannerStyle.muted)
                        .textSelection(.enabled)
                        .padding(.bottom, 8)
                }

                CourseQuickAppearance(course: course)
                coursework
                meetingsSection

                courseRule.padding(.top, 16)
                Button("Delete course", role: .destructive) { confirmingDelete = true }
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.urgency)
                    .frame(minHeight: 48)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .foregroundStyle(PlannerStyle.ink)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(PlannerStyle.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editingCourse = true } } }
        .sheet(isPresented: $editingCourse) {
            NavigationStack { CourseEditor(course: course) }
        }
        .sheet(isPresented: $addingMeeting) {
            NavigationStack {
                MeetingSeriesEditor(course: course, firstDate: courseTerm?.startDate, lastDate: courseTerm?.endDate)
            }
        }
        .confirmationDialog("Delete this course?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete course", role: .destructive, action: deleteCourse)
        } message: {
            Text("Its class meetings will be removed. Assignments will move to No course.")
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private var courseHeading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                let subtitle = [course.section, courseTerm?.name ?? ""].filter { !$0.isEmpty }
                if !subtitle.isEmpty {
                    Text(subtitle.joined(separator: " · "))
                        .plannerFont(.subheadline, weight: .medium)
                        .foregroundStyle(PlannerStyle.muted)
                }
                Text(course.name)
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            CourseMark(tintKey: course.tintKey, icon: course.icon, size: 24)
        }
        .padding(.bottom, 14)
    }

    private var scheduleTitle: String {
        let calendar = Calendar.current
        let weekdays = Set(courseMeetings.map(\.weekday))
        let names = (0..<7).compactMap { offset -> String? in
            let index = (calendar.firstWeekday - 1 + offset) % 7
            return weekdays.contains(index + 1) ? calendar.shortWeekdaySymbols[index] : nil
        }
        return names.isEmpty ? "Course schedule" : names.joined(separator: " · ")
    }

    private var scheduleLink: some View {
        NavigationLink {
            ScheduleView(courseID: course.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(scheduleTitle).plannerFont(.headline)
                    TimelineView(.periodic(from: .now, by: 60)) { timeline in
                        if let next = PlannerCalendar.nextClass(
                            after: timeline.date, meetings: courseMeetings, exceptions: exceptions
                        ) {
                            let day = next.startsAt.formatted(.dateTime.month(.abbreviated).day())
                            let time = next.startsAt.formatted(date: .omitted, time: .shortened)
                            Text(["Next on \(day) at \(time)", next.location].filter { !$0.isEmpty }.joined(separator: " · "))
                                .plannerFont(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                        }
                    }
                }
                Spacer()
                courseChevron
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the course schedule")
    }

    private var coursework: some View {
        let open = orderedCoursework(for: course, in: assignments).filter { $0.completedAt == nil }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Coursework")
                    .plannerHeading(.title2, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink {
                    CourseAssignmentsView(course: course)
                } label: {
                    HStack(spacing: 4) {
                        Text("View all")
                        courseChevron
                    }
                        .plannerFont(.subheadline, weight: .medium)
                        .foregroundStyle(PlannerStyle.accent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("View all course assignments")
            }
            if open.isEmpty {
                Text("No open assignments")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
            } else {
                CourseWorkRows(course: course, assignments: Array(open.prefix(3)))
            }
        }
        .padding(.top, 16)
    }

    private var meetingsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Class meetings")
                .plannerHeading(.title2, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)
            ForEach(courseMeetings) { meeting in
                courseRule
                NavigationLink {
                    MeetingSeriesView(meeting: meeting, course: course)
                } label: {
                    HStack(spacing: 12) {
                        CourseMark(tintKey: course.tintKey, icon: meeting.iconOverride ?? course.icon)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(meeting.name).plannerFont(.headline)
                            Text(meetingTimeLabel(meeting))
                                .plannerFont(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                            if !meeting.location.isEmpty {
                                Text(meeting.location).plannerFont(.subheadline).foregroundStyle(PlannerStyle.muted)
                            }
                        }
                        Spacer(minLength: 0)
                        courseChevron
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button("Add class meeting", systemImage: "plus") { addingMeeting = true }
                .plannerFont(.subheadline, weight: .medium)
                .foregroundStyle(PlannerStyle.accent)
                .frame(minHeight: 44)
        }
        .padding(.top, 20)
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

private func orderedCoursework(for course: Course, in assignments: [Assignment]) -> [Assignment] {
    assignments.filter { $0.courseID == course.id }.sorted {
        if ($0.completedAt == nil) != ($1.completedAt == nil) { return $0.completedAt == nil }
        let first = PlannerCalendar.deadline(for: $0) ?? .distantFuture
        let second = PlannerCalendar.deadline(for: $1) ?? .distantFuture
        return first == second ? $0.createdAt < $1.createdAt : first < second
    }
}

private struct CourseWorkRows: View {
    let course: Course
    let assignments: [Assignment]
    @Query private var steps: [AssignmentStep]

    var body: some View {
        let groupedSteps = Dictionary(grouping: steps, by: \.assignmentID)
        ForEach(assignments) { assignment in
            courseRule
            NavigationLink {
                AssignmentDetailView(assignment: assignment)
            } label: {
                AssignmentListRow(
                    assignment: assignment, course: course, steps: groupedSteps[assignment.id] ?? [],
                    now: .now, showsRelativeDeadline: true
                )
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct CourseAssignmentsView: View {
    let course: Course
    @Query private var assignments: [Assignment]

    var body: some View {
        let ordered = orderedCoursework(for: course, in: assignments)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(course.name)
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 16)
                if ordered.isEmpty {
                    ContentUnavailableView("No assignments", systemImage: "checklist")
                } else {
                    CourseWorkRows(course: course, assignments: ordered)
                }
            }
            .padding(20)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .foregroundStyle(PlannerStyle.ink)
        .navigationTitle("Course assignments")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CourseQuickAppearance: View {
    private enum PickerSheet: String, Identifiable {
        case color, icon
        var id: Self { self }
    }

    let course: Course
    @Environment(\.modelContext) private var modelContext
    @AppStorage(CourseColorLibrary.storageKey) private var savedColors = Data()
    @State private var picker: PickerSheet?
    @State private var saveFailed = false

    private let columns = Array(repeating: GridItem(.flexible(minimum: 44), spacing: 0), count: 6)

    private var colors: [String] {
        var keys = ["lavender", "mint", "orange", "sky", "berry", "gold"]
        if !keys.contains(course.tintKey) { keys[keys.count - 1] = course.tintKey }
        return keys
    }

    private var symbols: [String] {
        let available = Set(CourseIconLibrary.available.flatMap(\.entries).map(\.id))
        let choices = ["book", "leaf", "sum", "atom", "flask", "pencil",
                       "globe", "microscope", "function", "paintpalette", "music.note",
                       "bubble.left.and.bubble.right", "books.vertical", "backpack"]
        var symbols = Array(choices.filter(available.contains).prefix(12))
        if !course.icon.isEmpty, available.contains(course.icon), !symbols.contains(course.icon) {
            symbols = Array(symbols.prefix(11)) + [course.icon]
        }
        return symbols
    }

    var body: some View {
        VStack(spacing: 0) {
            pickerHeader("Course color", sheet: .color)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(colors, id: \.self) { key in
                    colorButton(key)
                }
            }
            pickerHeader("Course icon", sheet: .icon)
                .padding(.top, 8)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(symbols, id: \.self) { symbol in
                    iconButton(symbol)
                }
            }
        }
        .sheet(item: $picker) { sheet in
            NavigationStack {
                switch sheet {
                case .color: CourseColorPicker(selection: selection(\.tintKey), icon: course.icon)
                case .icon: IconPicker(selection: selection(\.icon))
                }
            }
        }
        .plannerSaveAlert(isPresented: $saveFailed)
    }

    private func pickerHeader(_ title: String, sheet: PickerSheet) -> some View {
        HStack {
            courseCaption(title)
            Spacer()
            Button {
                picker = sheet
            } label: {
                HStack(spacing: 5) {
                    Text("All").plannerFont(.subheadline, weight: .medium)
                    courseChevron
                }
                .foregroundStyle(PlannerStyle.accent)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(sheet == .color ? "All colors and custom color wheel" : "All icons")
            .accessibilityValue(sheet == .color
                ? CourseColorLibrary.name(for: course.tintKey, saved: savedColors)
                : CourseIconLibrary.title(for: course.icon))
        }
    }

    private func colorButton(_ key: String) -> some View {
        let selected = course.tintKey == key
        return Button {
            selection(\.tintKey).wrappedValue = key
        } label: {
            Circle()
                .fill(PlannerStyle.tint(key))
                .frame(width: 30, height: 30)
                .overlay {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(PlannerStyle.accentText)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CourseColorLibrary.name(for: key, saved: savedColors))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func iconButton(_ symbol: String) -> some View {
        let selected = course.icon == symbol
        return Button {
            selection(\.icon).wrappedValue = symbol
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? PlannerStyle.accent : PlannerStyle.ink)
                .frame(width: 36, height: 36)
                .background(selected ? PlannerStyle.surface : Color.clear, in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(PlannerStyle.accent)
                            .background(PlannerStyle.background, in: Circle())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CourseIconLibrary.title(for: symbol))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selection(_ key: ReferenceWritableKeyPath<Course, String>) -> Binding<String> {
        Binding(
            get: { course[keyPath: key] },
            set: { value in
                guard course[keyPath: key] != value else { return }
                course[keyPath: key] = value
                saveFailed = !savePlannerChanges(modelContext)
            }
        )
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
            .listRowBackground(PlannerStyle.surface)
            CourseAppearanceFields(tintKey: $tintKey, icon: $icon)
                .listRowBackground(PlannerStyle.surface)
            Section("Notes") {
                TextField("Room, syllabus, or other details", text: $notes, axis: .vertical)
            }
            .listRowBackground(PlannerStyle.surface)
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
            .listRowBackground(PlannerStyle.surface)
            Section {
                Button("Delete term", role: .destructive) { confirmingDelete = true }
            }
            .listRowBackground(PlannerStyle.surface)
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
            Section {
                TextField("Term name", text: $name)
                DatePicker("Start date", selection: $start, displayedComponents: .date)
                Toggle("Set an end date", isOn: $hasEnd)
                if hasEnd {
                    DatePicker("End date", selection: $end, in: Calendar.current.startOfDay(for: start)..., displayedComponents: .date)
                }
            }
            .listRowBackground(PlannerStyle.surface)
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
