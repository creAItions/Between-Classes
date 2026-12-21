import SwiftData
import SwiftUI

struct ImportRowEditor: View {
    @State var row: ScannedMeeting
    let previews: [UIImage]
    let confirm: (ScannedMeeting) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            Form {
                if let source = row.source {
                    Section("Original · Page \(source.pageNumber)") {
                        if let crop = excerpt(source) {
                            Image(uiImage: crop)
                                .resizable()
                                .scaledToFit()
                                .accessibilityHidden(true)
                        }
                        Text(source.text)
                            .plannerFont(.footnote)
                            .foregroundStyle(PlannerStyle.muted)
                            .textSelection(.enabled)
                        if let warning = row.warning {
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .plannerFont(.subheadline)
                                .foregroundStyle(PlannerStyle.urgency)
                        }
                    }
                    .listRowBackground(PlannerStyle.surface)
                }
                Section("Course") {
                    TextField("Course name", text: $row.courseName)
                    TextField("Section (optional)", text: $row.section)
                    LabeledContent("Meeting") {
                        TextField("Class or lab", text: $row.meetingName)
                            .multilineTextAlignment(.trailing)
                    }
                    TextField("Room or location (optional)", text: $row.location)
                }
                .listRowBackground(PlannerStyle.surface)
                Section {
                    weekdayButtons
                    timePicker("Starts", value: $row.startMinute, suggestion: 540)
                    timePicker("Ends", value: $row.endMinute, suggestion: min(1439, (row.startMinute ?? 540) + 50))
                } header: {
                    Text("Every week")
                } footer: {
                    if let missing = row.missingField { Text(missing).foregroundStyle(PlannerStyle.urgency) }
                }
                .listRowBackground(PlannerStyle.surface)
            }
            .scrollContentBackground(.hidden)
            .background(PlannerStyle.background)
            .navigationTitle(row.source == nil ? "Class meeting" : "Check meeting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Confirm") {
                        row.isReviewed = true
                        row.isIncluded = true
                        confirm(row)
                        dismiss()
                    }
                    .disabled(row.missingField != nil)
                }
            }
        }
    }

    private var weekdayButtons: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 76 : 44), spacing: 1)], spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let weekday = (calendar.firstWeekday - 1 + index) % 7
                let selected = row.weekdays.contains(weekday + 1)
                Button {
                    if selected { row.weekdays.remove(weekday + 1) }
                    else { row.weekdays.insert(weekday + 1) }
                } label: {
                    Text(calendar.shortWeekdaySymbols[weekday])
                        .plannerFont(.caption, weight: .semibold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selected ? PlannerStyle.accentText : PlannerStyle.ink)
                        .background(selected ? PlannerStyle.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[weekday])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6))
    }

    @ViewBuilder
    private func timePicker(_ label: String, value: Binding<Int?>, suggestion: Int) -> some View {
        if let minute = value.wrappedValue {
            DatePicker(label, selection: Binding(
                get: { meetingEditorTime(value.wrappedValue ?? minute) },
                set: { value.wrappedValue = meetingMinute($0) }
            ), displayedComponents: .hourAndMinute)
        } else {
            LabeledContent(label) {
                Button("Set time") { value.wrappedValue = suggestion }
            }
        }
    }

    private func excerpt(_ source: ImportTextLine) -> UIImage? {
        guard previews.indices.contains(source.pageNumber - 1),
              let pixels = previews[source.pageNumber - 1].cgImage else { return nil }
        let bounds = source.bounds
        let width = CGFloat(pixels.width), height = CGFloat(pixels.height)
        let rect = CGRect(x: bounds.minX * width, y: (1 - bounds.maxY) * height,
                          width: bounds.width * width, height: bounds.height * height)
            .insetBy(dx: -6, dy: -5).integral
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !rect.isEmpty, let crop = pixels.cropping(to: rect) else { return nil }
        return UIImage(cgImage: crop)
    }
}

struct ImportTermEditor: View {
    @State var term: ImportTerm
    let terms: [SchoolTerm]
    let confirm: (ImportTerm) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !terms.isEmpty {
                        Picker("Term", selection: $term.existingID) {
                            Text("New or ungrouped").tag(nil as UUID?)
                            ForEach(terms) { saved in
                                Text(saved.name).tag(Optional(saved.id))
                            }
                        }
                        .onChange(of: term.existingID) { _, id in
                            if let saved = terms.first(where: { $0.id == id }) {
                                term = ImportTerm(existingID: saved.id, name: saved.name, start: saved.startDate, end: saved.endDate)
                            } else {
                                term.name = ""
                            }
                        }
                    }
                    if term.existingID == nil {
                        TextField("New term name (optional)", text: $term.name)
                    }
                } footer: {
                    if term.existingID == nil {
                        Text("Leave the name blank to add courses without a term.")
                    }
                }
                .listRowBackground(PlannerStyle.surface)
                Section {
                    DatePicker("Starts", selection: $term.start, displayedComponents: .date)
                        .onChange(of: term.start) { _, start in
                            if let end = term.end, end < start { term.end = start }
                        }
                    Toggle("Set an end date", isOn: Binding(
                        get: { term.end != nil },
                        set: { term.end = $0 ? term.start : nil }
                    ))
                    if term.end != nil {
                        DatePicker("Ends", selection: Binding(
                            get: { term.end ?? term.start },
                            set: { term.end = $0 }
                        ), in: Calendar.current.startOfDay(for: term.start)..., displayedComponents: .date)
                    }
                } footer: {
                    Text("These dates apply to the imported weekly meetings. Existing term dates stay the same.")
                }
                .listRowBackground(PlannerStyle.surface)
            }
            .scrollContentBackground(.hidden)
            .background(PlannerStyle.background)
            .navigationTitle("Term and dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        term.name = term.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        confirm(term)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ImportOriginalPages: View {
    let pages: [UIImage]
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var zoom = 1.0

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: pages[page])
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width * zoom)
                        .frame(minHeight: geometry.size.height)
                        .accessibilityLabel("Original schedule, page \(page + 1)")
                }
                .id(page)
            }
            .safeAreaInset(edge: .bottom) {
                VStack {
                    if pages.count > 1 {
                        Stepper("Page \(page + 1) of \(pages.count)", value: $page, in: 0...(pages.count - 1))
                    }
                    Slider(value: $zoom, in: 1...4) {
                        Text("Zoom")
                    } minimumValueLabel: {
                        Image(systemName: "minus.magnifyingglass")
                    } maximumValueLabel: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                }
                .padding()
                .background(PlannerStyle.background)
            }
            .background(PlannerStyle.surface)
            .navigationTitle("Original schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
