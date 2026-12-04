import Foundation
import SwiftUI
import UIKit

private struct SavedCourseColor: Codable, Identifiable {
    let rgb: UInt32
    let name: String

    var id: UInt32 { rgb }
    var key: String { PlannerStyle.customTintKey(rgb) }
}

enum CourseColorLibrary {
    static let storageKey = "savedCourseColors"

    fileprivate static func colors(in data: Data) -> [SavedCourseColor] {
        (try? JSONDecoder().decode([SavedCourseColor].self, from: data)) ?? []
    }

    static func name(for key: String, saved: Data) -> String {
        if let rgb = PlannerStyle.customRGB(key) {
            return colors(in: saved).first { $0.rgb == rgb }?.name ?? hex(rgb)
        }
        return PlannerStyle.courseColors.first { $0.id == key }?.name ?? "Teal"
    }

    fileprivate static func hex(_ rgb: UInt32) -> String {
        String(format: "#%06X", rgb)
    }

    fileprivate static func parseHex(_ input: String) -> UInt32? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = value.hasPrefix("#") ? value.dropFirst() : value[...]
        return PlannerStyle.customRGB("custom:" + digits)
    }
}

struct CourseColorSwatch: View {
    let tintKey: String
    var size: CGFloat = 24

    var body: some View {
        Circle()
            .fill(PlannerStyle.tint(tintKey))
            .overlay { Circle().strokeBorder(PlannerStyle.strongRule, lineWidth: 1) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct CourseColorPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    let icon: String

    @AppStorage(CourseColorLibrary.storageKey) private var savedData = Data()
    @State private var draftKey: String
    @State private var storageError = false

    init(selection: Binding<String>, icon: String) {
        _selection = selection
        self.icon = icon
        _draftKey = State(initialValue: selection.wrappedValue)
    }

    private var colors: [SavedCourseColor] { CourseColorLibrary.colors(in: savedData) }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    CourseMark(tintKey: draftKey, icon: icon, size: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(CourseColorLibrary.name(for: draftKey, saved: savedData))
                            .plannerFont()
                            .foregroundStyle(PlannerStyle.ink)
                        Text("Course preview")
                            .plannerFont(.footnote)
                            .foregroundStyle(PlannerStyle.muted)
                    }
                }
                .listRowBackground(PlannerStyle.surface)

                NavigationLink {
                    let rgb = seedRGB
                    CustomCourseColorForm(
                        color: rgb,
                        name: colors.first { $0.rgb == rgb }?.name ?? "",
                        icon: icon,
                        onSave: saveCustomColor
                    )
                } label: {
                    Label("Create custom color", systemImage: "plus.circle")
                        .plannerFont()
                }
                .listRowBackground(PlannerStyle.surface)
            }

            if !colors.isEmpty {
                Section {
                    ForEach(colors) { color in
                        choice(color.name, key: color.key, detail: CourseColorLibrary.hex(color.rgb))
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Remove", role: .destructive) {
                                    if !store(colors.filter { $0.id != color.id }) {
                                        storageError = true
                                    }
                                }
                            }
                    }
                } header: {
                    Text("Saved colors")
                } footer: {
                    Text("Swipe to remove a saved color. Courses keep their assigned colors.")
                }
            }

            if let rgb = PlannerStyle.customRGB(selection), !colors.contains(where: { $0.rgb == rgb }) {
                Section("Current course color") {
                    choice(CourseColorLibrary.hex(rgb), key: selection)
                }
            }

            Section("Preset colors") {
                ForEach(PlannerStyle.courseColors) { color in
                    choice(color.name, key: color.id)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Course color")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Use color") {
                    selection = draftKey
                    dismiss()
                }
            }
        }
        .alert("Couldn’t update saved colors", isPresented: $storageError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try again.")
        }
    }

    private func choice(_ name: String, key: String, detail: String? = nil) -> some View {
        let isSelected = key == draftKey
        return Button {
            draftKey = key
        } label: {
            HStack(spacing: 12) {
                CourseColorSwatch(tintKey: key)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .plannerFont()
                        .foregroundStyle(PlannerStyle.ink)
                    if let detail, detail != name {
                        Text(detail)
                            .font(.footnote.monospaced())
                            .foregroundStyle(PlannerStyle.muted)
                    }
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(PlannerStyle.accent)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .listRowBackground(PlannerStyle.surface)
    }

    private var seedRGB: UInt32 {
        if let rgb = PlannerStyle.customRGB(draftKey) { return rgb }
        let color = UIColor(PlannerStyle.tint(draftKey)).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: nil) else { return 0x36665C }
        return (UInt32((red * 255).rounded()) << 16) | (UInt32((green * 255).rounded()) << 8) | UInt32((blue * 255).rounded())
    }

    private func store(_ colors: [SavedCourseColor]) -> Bool {
        guard let data = try? JSONEncoder().encode(colors) else { return false }
        savedData = data
        return true
    }

    private func saveCustomColor(_ color: SavedCourseColor) -> Bool {
        var updated = colors
        if let index = updated.firstIndex(where: { $0.id == color.id }) {
            if !color.name.isEmpty { updated[index] = color }
        } else {
            let name = color.name.isEmpty ? CourseColorLibrary.hex(color.rgb) : color.name
            updated.append(SavedCourseColor(rgb: color.rgb, name: name))
        }
        guard store(updated) else { return false }
        selection = color.key
        dismiss()
        return true
    }
}

private struct CustomCourseColorForm: View {
    let icon: String
    let onSave: (SavedCourseColor) -> Bool

    @State private var color: UInt32
    @State private var name: String
    @State private var hexText: String
    @State private var saveFailed = false

    init(color: UInt32, name: String, icon: String, onSave: @escaping (SavedCourseColor) -> Bool) {
        _color = State(initialValue: color)
        _name = State(initialValue: name)
        _hexText = State(initialValue: CourseColorLibrary.hex(color))
        self.icon = icon
        self.onSave = onSave
    }

    private var wheelColor: Binding<UInt32> {
        Binding(
            get: { color },
            set: {
                color = $0
                hexText = CourseColorLibrary.hex($0)
            }
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    CourseMark(tintKey: PlannerStyle.customTintKey(color), icon: icon, size: 24)
                    Text("Course preview")
                        .plannerFont()
                        .foregroundStyle(PlannerStyle.ink)
                }

                CourseColorWheel(color: wheelColor)
                    .padding(.vertical, 8)
            }
            .listRowBackground(PlannerStyle.surface)

            Section {
                TextField("Name (optional)", text: $name)
                    .plannerFont()
                TextField("Hex color", text: $hexText)
                    .font(.body.monospaced())
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onChange(of: hexText) { _, value in
                        if let rgb = CourseColorLibrary.parseHex(value) { color = rgb }
                    }
                if CourseColorLibrary.parseHex(hexText) == nil {
                    Text("Use six hexadecimal digits, such as #496AC4.")
                        .plannerFont(.footnote)
                        .foregroundStyle(PlannerStyle.urgency)
                }
            } footer: {
                Text("Saved colors are available for other courses. Save the course to apply this color.")
            }
            .listRowBackground(PlannerStyle.surface)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Custom color")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save and use") { save() }
                    .bold()
                    .disabled(CourseColorLibrary.parseHex(hexText) == nil)
            }
        }
        .alert("Couldn’t save the color", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your color is still in this form. Try again.")
        }
    }

    private func save() {
        guard let rgb = CourseColorLibrary.parseHex(hexText) else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        saveFailed = !onSave(SavedCourseColor(rgb: rgb, name: title))
    }
}
