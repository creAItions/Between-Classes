import SwiftUI
import UIKit

struct FocusShareButton: View {
    let record: FocusSessionRecord
    @State private var showingPreview = false

    var body: some View {
        Button {
            showingPreview = true
        } label: {
            Label("Share a focus card", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity, minHeight: 26)
        }
        .plannerFont(.body, weight: .semibold)
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .foregroundStyle(PlannerStyle.accentText)
        .sheet(isPresented: $showingPreview) {
            NavigationStack {
                FocusSharePreview(record: record)
            }
        }
    }
}

private struct FocusSharePreview: View {
    let record: FocusSessionRecord

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.plannerTypeface) private var typeface
    @AppStorage("showCampusIllustration") private var showCampusIllustration = true
    @State private var includeDate = true
    @State private var includeCourse = false
    @State private var includeProgress = false
    @State private var exportedImage: ExportedImage?
    @State private var shareFailed = false
    @State private var showFailureAfterDismiss = false

    private var courseName: String? {
        guard let name = record.courseName else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var contents: FocusCardContents {
        FocusCardContents(
            activeSeconds: record.activeSeconds,
            date: includeDate ? record.endedAt : nil,
            courseName: includeCourse ? courseName : nil,
            finishedStep: includeProgress && record.finishedStep
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("Share a focus card")
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                preview

                VStack(alignment: .leading, spacing: 0) {
                    Divider().overlay(PlannerStyle.rule)
                    Toggle("Show date", isOn: $includeDate)
                        .frame(minHeight: 50)
                    if courseName != nil {
                        Divider().overlay(PlannerStyle.rule)
                        Toggle("Show course", isOn: $includeCourse)
                            .frame(minHeight: 50)
                    }
                    if record.finishedStep {
                        Divider().overlay(PlannerStyle.rule)
                        Toggle("Show step completed", isOn: $includeProgress)
                            .frame(minHeight: 50)
                    }
                    Text("Assignment titles, step names and notes stay private.")
                        .plannerFont(.footnote)
                        .foregroundStyle(PlannerStyle.muted)
                        .padding(.top, 8)
                }

                Button {
                    prepareImage()
                } label: {
                    Label("Share image", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .foregroundStyle(PlannerStyle.accentText)
            }
            .frame(maxWidth: 440)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .plannerFont()
        .foregroundStyle(PlannerStyle.ink)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }
            }
        }
        .sheet(item: $exportedImage, onDismiss: {
            if showFailureAfterDismiss {
                showFailureAfterDismiss = false
                shareFailed = true
            }
        }) { payload in
            FocusImageShareSheet(image: payload.image) { failed in
                if failed {
                    if exportedImage == nil {
                        shareFailed = true
                    } else {
                        showFailureAfterDismiss = true
                    }
                }
                exportedImage = nil
            }
        }
        .alert("Couldn’t share the image", isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try opening the share sheet again.")
        }
    }

    // Both rendering paths use the same appearance and opt-in fields.
    private var artwork: some View {
        FocusExportCard(contents: contents, showCampus: showCampusIllustration)
            .environment(\.colorScheme, colorScheme)
            .environment(\.plannerTypeface, typeface)
            .dynamicTypeSize(.large)
    }

    private var preview: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / FocusExportCard.width
            artwork
                .fixedSize()
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .aspectRatio(FocusExportCard.width / FocusExportCard.height, contentMode: .fit)
        .frame(maxWidth: 290)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    @MainActor
    private func prepareImage() {
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage else {
            shareFailed = true
            return
        }
        exportedImage = ExportedImage(image: image)
    }
}

private struct FocusCardContents {
    let activeSeconds: Int
    let date: Date?
    let courseName: String?
    let finishedStep: Bool
}

private struct FocusExportCard: View {
    static let width: CGFloat = 360
    static let height: CGFloat = 400

    let contents: FocusCardContents
    let showCampus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Between Classes")
                .textCase(.uppercase)
                .tracking(1.2)
                .plannerFont(.subheadline, weight: .semibold)
                .foregroundStyle(PlannerStyle.muted)

            Spacer(minLength: 12)

            Text(focusDurationLabel(contents.activeSeconds))
                .plannerHeading(.largeTitle, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            Text(contents.courseName ?? "Focused time")
                .plannerFont(.title2, weight: .semibold)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            if let date = contents.date {
                Text(date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .plannerFont(.body)
                    .foregroundStyle(PlannerStyle.muted)
            }
            if contents.finishedStep {
                Label("Step completed", systemImage: "checkmark.circle")
                    .plannerFont(.subheadline, weight: .medium)
                    .foregroundStyle(PlannerStyle.accent)
            }

            Spacer(minLength: 10)
            VStack(spacing: 0) {
                if showCampus {
                    DaybookCampus()
                        .frame(maxWidth: 240, maxHeight: 126)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Rectangle().fill(PlannerStyle.accent).frame(height: 1)
            }
        }
        .padding(24)
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .background(PlannerStyle.surface)
        .foregroundStyle(PlannerStyle.ink)
        .accessibilityElement(children: .combine)
    }
}

private struct ExportedImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct FocusImageShareSheet: UIViewControllerRepresentable {
    let image: UIImage
    let onCompletion: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let provider = NSItemProvider(object: image)
        provider.suggestedName = "Focus Card"
        let configuration = UIActivityItemsConfiguration(itemProviders: [provider])
        let controller = UIActivityViewController(activityItemsConfiguration: configuration)
        controller.completionWithItemsHandler = { _, _, _, error in
            let failed = error != nil
            Task { @MainActor in onCompletion(failed) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
