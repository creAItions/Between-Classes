import SwiftUI
import UIKit

enum PlannerStyle {
    private static let lightSurfaceRGB: UInt32 = 0xEFEADF
    private static let darkSurfaceRGB: UInt32 = 0x302C25

    static let background = adaptive(0xFAF7EF, dark: 0x1D1D1B, highDark: 0x171715)
    static let surface = adaptive(lightSurfaceRGB, dark: darkSurfaceRGB)
    static let ink = adaptive(0x211F1A, dark: 0xF4EEE1, highLight: 0x14120E, highDark: 0xFFF9ED)
    static let muted = adaptive(0x625B50, dark: 0xBFB6A5, highLight: 0x4B453B, highDark: 0xDFD5C3)
    static let rule = adaptive(0xDCD4C4, dark: 0x514B41, highLight: 0x948675, highDark: 0x827868)
    static let strongRule = adaptive(0x9D907A, dark: 0x847967, highLight: 0x685D4C, highDark: 0xBDB19E)
    static let accent = adaptive(0x233D72, dark: 0xB5C9FF, highLight: 0x172E5E, highDark: 0xCDDBFF)
    static let accentText = adaptive(0xFFFDF7, dark: 0x161E31)
    static let urgency = adaptive(0x963D30, dark: 0xF0AB98, highLight: 0x7E2B22, highDark: 0xFFC7B8)

    struct CourseColor: Identifiable {
        let id: String
        let name: String
        let tint: Color
    }

    static let courseColors: [CourseColor] = [
        .init(id: "teal", name: "Teal", tint: adaptive(0x36665C, dark: 0x9FCDBD, highLight: 0x214D41, highDark: 0xBDEBDD)),
        .init(id: "blue", name: "Blue", tint: adaptive(0x385E99, dark: 0xA7C7FA, highLight: 0x294A80, highDark: 0xC9DCFF)),
        .init(id: "purple", name: "Purple", tint: adaptive(0x755177, dark: 0xD0ABCE, highLight: 0x633B68, highDark: 0xEEC9EC)),
        .init(id: "rose", name: "Rose", tint: adaptive(0x964B66, dark: 0xF2AEC5, highLight: 0x7E3650, highDark: 0xFFC5D7)),
        .init(id: "orange", name: "Terracotta", tint: adaptive(0x8B4134, dark: 0xF0AB98, highLight: 0x743124, highDark: 0xFFC7B6)),
        .init(id: "gold", name: "Gold", tint: adaptive(0x705821, dark: 0xE5C78D, highLight: 0x5B4415, highDark: 0xFFDFA7)),
        .init(id: "green", name: "Green", tint: adaptive(0x4B6333, dark: 0xBED399, highLight: 0x354B20, highDark: 0xD5E8AD)),
        .init(id: "slate", name: "Slate", tint: adaptive(0x535D68, dark: 0xBCC8D7, highLight: 0x39434F, highDark: 0xD8E1ED)),
        .init(id: "navy", name: "Navy", tint: adaptive(0x223B65, dark: 0x8CAADD, highLight: 0x193050, highDark: 0xBACCF5)),
        .init(id: "sky", name: "Sky", tint: adaptive(0x226780, dark: 0x8DD6EA, highLight: 0x164E65, highDark: 0xB7ECFA)),
        .init(id: "indigo", name: "Indigo", tint: adaptive(0x4A509F, dark: 0xADB1F7, highLight: 0x373C87, highDark: 0xCFD0FF)),
        .init(id: "lavender", name: "Lavender", tint: adaptive(0x75569D, dark: 0xD0BDF5, highLight: 0x593A84, highDark: 0xE6DAFF)),
        .init(id: "plum", name: "Plum", tint: adaptive(0x68365E, dark: 0xD89DD0, highLight: 0x542449, highDark: 0xF1C2E7)),
        .init(id: "berry", name: "Berry", tint: adaptive(0x983557, dark: 0xF59ABC, highLight: 0x7F2443, highDark: 0xFFC7DC)),
        .init(id: "coral", name: "Coral", tint: adaptive(0xA14643, dark: 0xFFAFA9, highLight: 0x82312F, highDark: 0xFFCCC8)),
        .init(id: "amber", name: "Amber", tint: adaptive(0x8A501A, dark: 0xF1B473, highLight: 0x713D10, highDark: 0xFFD394)),
        .init(id: "lime", name: "Lime", tint: adaptive(0x52601B, dark: 0xCBDD85, highLight: 0x39450F, highDark: 0xE1ECA9)),
        .init(id: "mint", name: "Mint", tint: adaptive(0x14694F, dark: 0x91DAB5, highLight: 0x07513A, highDark: 0xB2F3CE)),
    ]

    static func tint(_ key: String) -> Color {
        if let preset = courseColors.first(where: { $0.id == key }) { return preset.tint }
        guard let rgb = customRGB(key) else { return courseColors[0].tint }
        return Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            // Use the more demanding of the two planner backgrounds for course marks.
            let value = CourseTint.readableRGB(
                rgb, against: dark ? darkSurfaceRGB : lightSurfaceRGB,
                lighten: dark, highContrast: traits.accessibilityContrast == .high
            )
            return uiColor(value)
        })
    }

    static func customTintKey(_ rgb: UInt32) -> String {
        CourseTint.key(for: rgb)
    }

    static func customRGB(_ key: String) -> UInt32? {
        CourseTint.rgb(for: key)
    }

    private static func adaptive(
        _ light: UInt32,
        dark: UInt32,
        highLight: UInt32? = nil,
        highDark: UInt32? = nil
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let hasHighContrast = traits.accessibilityContrast == .high
            let value = if traits.userInterfaceStyle == .dark {
                (hasHighContrast ? highDark : nil) ?? dark
            } else {
                (hasHighContrast ? highLight : nil) ?? light
            }
            return uiColor(value)
        })
    }

    private static func uiColor(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum PlannerAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: String { rawValue.capitalized }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = PlannerAppearance.system.rawValue
    @AppStorage("liveFocusActivity") private var liveFocusActivity = true
    @AppStorage("weeklyGoalDays") private var weeklyGoalDays = 0
    @AppStorage("weeklyGoalMinutes") private var weeklyGoalMinutes = 0
    @AppStorage(PlannerTypeface.storageKey) private var typeface = PlannerTypeface.original.rawValue

    var body: some View {
        List {
            Section("Appearance") {
                ForEach(PlannerAppearance.allCases) { choice in
                    let isSelected = choice.rawValue == appearance
                    Button {
                        appearance = choice.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(choice.title)
                                    .foregroundStyle(PlannerStyle.ink)
                                if choice == .system {
                                    Text("Follows your iPhone’s appearance")
                                        .font(.footnote)
                                        .foregroundStyle(PlannerStyle.muted)
                                }
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(PlannerStyle.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .listRowBackground(PlannerStyle.surface)
                }
                NavigationLink {
                    PlannerTypographyPicker(selection: $typeface)
                } label: {
                    LabeledContent("Typeface", value: PlannerTypeface(storedValue: typeface).title)
                        .foregroundStyle(PlannerStyle.ink)
                }
                .listRowBackground(PlannerStyle.surface)
            }
            Section("Focus") {
                Toggle("Timer on Lock Screen", isOn: $liveFocusActivity)
                    .listRowBackground(PlannerStyle.surface)
            }
            Section {
                Picker("Weekly study days", selection: $weeklyGoalDays) {
                    Text("Off").tag(0)
                    ForEach(1...7, id: \.self) { days in
                        Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                    }
                }
                .listRowBackground(PlannerStyle.surface)
                Picker("Weekly focus time", selection: $weeklyGoalMinutes) {
                    Text("Off").tag(0)
                    ForEach([15, 30, 60, 90, 120, 180, 300, 450, 600], id: \.self) { minutes in
                        Text(focusDurationLabel(minutes * 60)).tag(minutes)
                    }
                }
                .listRowBackground(PlannerStyle.surface)
            } footer: {
                Text("A study day counts when you log focus time or finish an assignment, step, or planned session. Only logged time counts toward the time goal.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
