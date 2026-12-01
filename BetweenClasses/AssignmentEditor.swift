import SwiftData
import SwiftUI

struct AssignmentEditorView: View {
    let assignment: Assignment?

    private struct SourceFields {
        let title: String
        let dueDate: Date?
        let dueHasTime: Bool
        let sourceURL: String
    }

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Course.name) private var courses: [Course]
    @State private var original: SourceFields
    @State private var title: String
    @State private var courseID: UUID?
    @State private var hasDueDate: Bool
    @State private var dueDate: Date
    @State private var dueHasTime: Bool
    @State private var notes: String
    @State private var sourceURL: String
    @State private var saveFailed = false
    @FocusState private var titleFocused: Bool

    init(
        assignment: Assignment? = nil,
        initialTitle: String = "",
        initialURL: String = "",
        initialCourseID: UUID? = nil
    ) {
        self.assignment = assignment
        let original = SourceFields(
            title: assignment?.title ?? initialTitle,
            dueDate: assignment?.dueDate(),
            dueHasTime: assignment?.dueHasTime ?? false,
            sourceURL: assignment?.sourceURL ?? initialURL
        )
        _original = State(initialValue: original)
        _title = State(initialValue: original.title)
        _courseID = State(initialValue: assignment?.courseID ?? initialCourseID)
        _hasDueDate = State(initialValue: original.dueDate != nil)
        _dueDate = State(initialValue: original.dueDate ?? Date.now)
        _dueHasTime = State(initialValue: original.dueHasTime)
        _notes = State(initialValue: assignment?.notes ?? "")
        _sourceURL = State(initialValue: original.sourceURL)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Assignment title", text: $title)
                        .focused($titleFocused)
                    Picker("Course", selection: $courseID) {
                        Text("No course").tag(Optional<UUID>.none)
                        ForEach(courses, id: \.id) { course in
                            Text(courseTitle(course)).tag(Optional(course.id))
                        }
                    }
                }
                .listRowBackground(PlannerStyle.surface)

                Section("Deadline") {
                    Toggle("Add a due date", isOn: $hasDueDate)
                    if hasDueDate {
                        DatePicker("Due date", selection: $dueDate, displayedComponents: .date)
                        Toggle("Include due time", isOn: $dueHasTime)
                        if dueHasTime {
                            DatePicker("Due time", selection: $dueDate, displayedComponents: .hourAndMinute)
                        }
                    }
                }
                .listRowBackground(PlannerStyle.surface)

                Section("Notes and link") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...8)
                    TextField("Assignment link", text: $sourceURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !linkIsValid {
                        Text("Use a web address such as https://example.com.")
                            .font(.footnote)
                            .foregroundStyle(PlannerStyle.urgency)
                    }
                }
                .listRowBackground(PlannerStyle.surface)
            }
            .scrollContentBackground(.hidden)
            .background(PlannerStyle.background)
            .navigationTitle(assignment == nil ? "Add assignment" : "Edit assignment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .bold()
                        .disabled(trimmedTitle.isEmpty || !linkIsValid)
                }
            }
            .onAppear {
                if assignment == nil && title.isEmpty { titleFocused = true }
                if let courseID, !courses.contains(where: { $0.id == courseID }) {
                    self.courseID = nil
                }
            }
            .alert("Couldn’t save the assignment", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your changes are still in this form. Try again.")
            }
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var linkIsValid: Bool {
        sourceURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || webAddress(sourceURL) != nil
    }

    private func courseTitle(_ course: Course) -> String {
        course.section.isEmpty ? course.name : "\(course.name) · \(course.section)"
    }

    private func save() {
        guard !trimmedTitle.isEmpty, linkIsValid else { return }
        let link = webAddress(sourceURL)?.absoluteString ?? ""
        if let assignment {
            if title != original.title { assignment.title = trimmedTitle }
            assignment.courseID = courseID
            let editedDueDate = hasDueDate ? dueDate : nil
            let editedHasTime = hasDueDate && dueHasTime
            if editedDueDate != original.dueDate || editedHasTime != original.dueHasTime {
                assignment.schoolDueDay = nil
                assignment.dueDate = editedDueDate
                assignment.dueHasTime = editedHasTime
            }
            assignment.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if sourceURL != original.sourceURL { assignment.sourceURL = link }
        } else {
            context.insert(Assignment(
                title: trimmedTitle,
                courseID: courseID,
                dueDate: hasDueDate ? dueDate : nil,
                dueHasTime: hasDueDate && dueHasTime,
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                sourceURL: link
            ))
        }
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }
}

struct AssignmentStepEditor: View {
    let assignment: Assignment
    let step: AssignmentStep?
    let steps: [AssignmentStep]

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var estimatedMinutes: Int
    @State private var saveFailed = false
    @FocusState private var titleFocused: Bool

    init(assignment: Assignment, step: AssignmentStep?, steps: [AssignmentStep]) {
        self.assignment = assignment
        self.step = step
        self.steps = steps
        _title = State(initialValue: step?.title ?? "")
        _estimatedMinutes = State(initialValue: step?.estimatedMinutes ?? 10)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What’s one thing you can do?", text: $title)
                        .focused($titleFocused)
                    Stepper("About \(estimatedMinutes) min", value: $estimatedMinutes, in: 5...180, step: 5)
                        .accessibilityLabel("Estimated time")
                        .accessibilityValue("\(estimatedMinutes) minutes")
                }
                .listRowBackground(PlannerStyle.surface)
            }
            .scrollContentBackground(.hidden)
            .background(PlannerStyle.background)
            .navigationTitle(step == nil ? "Add step" : "Edit step")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .bold()
                        .disabled(trimmedTitle.isEmpty)
                }
            }
            .onAppear {
                if step == nil { titleFocused = true }
            }
            .alert("Couldn’t save the step", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your changes are still in this form. Try again.")
            }
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !trimmedTitle.isEmpty else { return }
        if let step {
            step.title = trimmedTitle
            step.estimatedMinutes = estimatedMinutes
        } else {
            context.insert(AssignmentStep(
                assignmentID: assignment.id,
                title: trimmedTitle,
                position: (steps.map(\.position).max() ?? -1) + 1,
                estimatedMinutes: estimatedMinutes
            ))
        }
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            saveFailed = true
        }
    }
}

func webAddress(_ value: String) -> URL? {
    let address = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !address.isEmpty, !address.contains(where: \.isWhitespace) else { return nil }
    let candidate = address.contains("://") ? address : "https://\(address)"
    guard let components = URLComponents(string: candidate),
        let scheme = components.scheme?.lowercased(),
        scheme == "https" || scheme == "http",
        let host = components.host, !host.isEmpty,
        components.user == nil, components.password == nil
    else { return nil }
    return components.url
}
