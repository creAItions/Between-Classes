import SwiftUI
import UIKit

enum PlannerStyle {
    static let background = adaptive(0xFAF7EF, dark: 0x1D1D1B, highDark: 0x171715)
    static let surface = adaptive(0xEFEADF, dark: 0x302C25)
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
    ]

    static func tint(_ key: String) -> Color {
        courseColors.first { $0.id == key }?.tint ?? courseColors[0].tint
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
            return UIColor(
                red: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: 1
            )
        })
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

    var body: some View {
        List {
            Section {
                NavigationLink {
                    ConnectionsView()
                } label: {
                    Label("Connections", systemImage: "link")
                }
                .listRowBackground(PlannerStyle.surface)
            } footer: {
                Text("Import classes and work from a connected school account.")
            }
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
            }
            Section("Focus") {
                Toggle("Timer on Lock Screen", isOn: $liveFocusActivity)
                    .listRowBackground(PlannerStyle.surface)
            }
            Section {
                Picker("Weekly study goal", selection: $weeklyGoalDays) {
                    Text("Off").tag(0)
                    ForEach(1...7, id: \.self) { days in
                        Text(days == 1 ? "1 day" : "\(days) days").tag(days)
                    }
                }
                .listRowBackground(PlannerStyle.surface)
            } footer: {
                Text("A day counts when you finish an assignment, a step, or a planned session.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
