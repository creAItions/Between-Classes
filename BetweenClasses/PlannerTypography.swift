import SwiftUI
import UIKit

enum PlannerTypeface: String, CaseIterable, Identifiable {
    case original, systemSans, rounded, atkinson, spectral
    case garamond, baskerville, caslon, georgia, bodoni, didot, playfair
    case futura, gillSans, helvetica

    static let storageKey = "plannerTypeface"
    static let plannerOptions: [Self] = [.original, .systemSans, .rounded, .atkinson, .spectral]
    static let serifOptions: [Self] = [.garamond, .baskerville, .caslon, .georgia, .bodoni, .didot, .playfair]
    static let sansSerifOptions: [Self] = [.futura, .gillSans, .helvetica]

    init(storedValue: String) {
        self = Self(rawValue: storedValue) ?? .original
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .original: "Original"
        case .systemSans: "System Sans"
        case .rounded: "Rounded"
        case .atkinson: "Atkinson Hyperlegible Next"
        case .spectral: "Spectral"
        case .garamond: "EB Garamond"
        case .baskerville: "Baskerville"
        case .caslon: "Libre Caslon Text"
        case .georgia: "Georgia"
        case .bodoni: "Bodoni 72 Oldstyle"
        case .didot: "Didot"
        case .playfair: "Playfair Display"
        case .futura: "Futura"
        case .gillSans: "Gill Sans"
        case .helvetica: "Helvetica"
        }
    }

    var displayOnly: Bool {
        switch self {
        case .bodoni, .didot, .playfair: true
        default: false
        }
    }

    @MainActor
    func font(
        _ style: Font.TextStyle,
        weight: Font.Weight? = nil,
        heading: Bool = false,
        originalDesign: Font.Design = .default
    ) -> Font {
        // Original pairs the Daybook headlines with the system body face.
        // A selected typeface still controls its own supported styles.
        if self == .original && heading {
            return Self.garamond.font(style, weight: weight ?? .semibold, heading: true, originalDesign: .serif)
        }
        if let faces, heading || !displayOnly {
            let desiredWeight = weight ?? (style == .headline ? .semibold : .regular)
            if let name = faces.availableName(for: desiredWeight) {
                let custom = Font.custom(name, size: Self.nominalSize(for: style), relativeTo: style)
                return name == faces.regular && desiredWeight != .regular ? custom.weight(desiredWeight) : custom
            }
        }

        let design: Font.Design
        switch self {
        case .rounded: design = .rounded
        case .systemSans: design = .default
        default: design = originalDesign
        }
        let system = Font.system(style, design: design)
        return weight.map { system.weight($0) } ?? system
    }

    private var faces: Faces? {
        switch self {
        case .original, .systemSans, .rounded: nil
        case .atkinson: Faces("AtkinsonHyperlegibleNext-Regular", semibold: "AtkinsonHyperlegibleNext-SemiBold", bold: "AtkinsonHyperlegibleNext-Bold")
        case .spectral: Faces("Spectral-Regular", semibold: "Spectral-SemiBold", bold: "Spectral-Bold")
        case .garamond: Faces("EBGaramond-Regular", semibold: "EBGaramond-SemiBold", bold: "EBGaramond-Bold")
        case .baskerville: Faces("Baskerville", semibold: "Baskerville-SemiBold", bold: "Baskerville-Bold")
        case .caslon: Faces("LibreCaslonText-Regular", semibold: "LibreCaslonText-SemiBold", bold: "LibreCaslonText-Bold")
        case .georgia: Faces("Georgia", bold: "Georgia-Bold")
        case .bodoni: Faces("BodoniSvtyTwoOSITCTT-Book", bold: "BodoniSvtyTwoOSITCTT-Bold")
        case .didot: Faces("Didot", bold: "Didot-Bold")
        case .playfair: Faces("PlayfairDisplay-Regular", bold: "PlayfairDisplay-Bold")
        case .futura: Faces("Futura-Medium", bold: "Futura-Bold")
        case .gillSans: Faces("GillSans", semibold: "GillSans-SemiBold", bold: "GillSans-Bold")
        case .helvetica: Faces("Helvetica", bold: "Helvetica-Bold")
        }
    }

    private static func nominalSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }

    private struct Faces {
        let regular: String
        let semibold: String?
        let bold: String?

        init(_ regular: String, semibold: String? = nil, bold: String? = nil) {
            self.regular = regular
            self.semibold = semibold
            self.bold = bold
        }

        @MainActor
        func availableName(for weight: Font.Weight) -> String? {
            let candidates: [String?] = switch weight {
            case .heavy, .black, .bold: [bold, semibold, regular]
            case .semibold: [semibold, bold, regular]
            default: [regular]
            }
            return candidates.compactMap { $0 }.first { UIFont(name: $0, size: 17) != nil }
        }
    }
}

private struct PlannerTypefaceKey: EnvironmentKey {
    static let defaultValue = PlannerTypeface.original
}

extension EnvironmentValues {
    var plannerTypeface: PlannerTypeface {
        get { self[PlannerTypefaceKey.self] }
        set { self[PlannerTypefaceKey.self] = newValue }
    }
}

private struct PlannerFontModifier: ViewModifier {
    @Environment(\.plannerTypeface) private var typeface
    let style: Font.TextStyle
    let weight: Font.Weight?
    var heading = false
    var originalDesign: Font.Design = .default

    func body(content: Content) -> some View {
        content.font(typeface.font(style, weight: weight, heading: heading, originalDesign: originalDesign))
    }
}

extension View {
    func plannerFont(_ style: Font.TextStyle = .body, weight: Font.Weight? = nil) -> some View {
        modifier(PlannerFontModifier(style: style, weight: weight))
    }

    func plannerHeading(
        _ style: Font.TextStyle,
        weight: Font.Weight? = nil,
        originalDesign: Font.Design = .default
    ) -> some View {
        modifier(PlannerFontModifier(style: style, weight: weight, heading: true, originalDesign: originalDesign))
    }
}

struct PlannerTypographyPicker: View {
    @Binding var selection: String
    @Environment(\.dynamicTypeSize) private var typeSize

    private var active: PlannerTypeface { PlannerTypeface(storedValue: selection) }

    var body: some View {
        VStack(spacing: 0) {
            if !typeSize.isAccessibilitySize {
                preview
                Divider()
                    .overlay(PlannerStyle.rule)
            }
            List {
                if typeSize.isAccessibilitySize {
                    preview
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(PlannerStyle.background)
                }
                options("Planner", PlannerTypeface.plannerOptions)
                options("Serif", PlannerTypeface.serifOptions)
                options("Sans serif", PlannerTypeface.sansSerifOptions)
            }
            .scrollContentBackground(.hidden)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Typeface")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Wednesday")
                .font(active.font(.largeTitle, heading: true, originalDesign: .serif))
                .foregroundStyle(PlannerStyle.ink)
            Text("Draft an outline")
                .font(active.font(.headline))
                .foregroundStyle(PlannerStyle.ink)
            Text("4:30 PM")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(PlannerStyle.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Typeface preview")
        .accessibilityValue(active.title)
    }

    private func options(_ title: String, _ choices: [PlannerTypeface]) -> some View {
        Section {
            ForEach(choices) { choice in
                let isSelected = active == choice
                Button {
                    selection = choice.rawValue
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(choice.title)
                                .font(choice.displayOnly ? .body : choice.font(.body))
                                .foregroundStyle(PlannerStyle.ink)
                            if choice.displayOnly {
                                Text("Headings only")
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
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .listRowBackground(PlannerStyle.surface)
            }
        } header: {
            Text(title)
        }
    }
}
