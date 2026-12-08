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
        }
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
            VStack(spacing: 20) {
                preview

                VStack(alignment: .leading, spacing: 12) {
                    Text("Include on card")
                        .plannerFont(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Toggle("Session date", isOn: $includeDate)
                    if courseName != nil {
                        Toggle("Course name", isOn: $includeCourse)
                    }
                    if record.finishedStep {
                        Toggle("Step completed", isOn: $includeProgress)
                    }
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
        .navigationTitle("Focus card")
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

    private var preview: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / FocusExportCard.width
            FocusExportCard(contents: contents)
                .fixedSize()
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .aspectRatio(FocusExportCard.width / FocusExportCard.height, contentMode: .fit)
        .frame(maxWidth: FocusExportCard.width)
        .overlay { Rectangle().strokeBorder(PlannerStyle.strongRule) }
        .accessibilityElement(children: .combine)
    }

    @MainActor
    private func prepareImage() {
        let renderer = ImageRenderer(content: FocusExportCard(contents: contents))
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

    private let paper = Color(red: 250 / 255, green: 247 / 255, blue: 239 / 255)
    private let ink = Color(red: 33 / 255, green: 31 / 255, blue: 26 / 255)
    private let muted = Color(red: 98 / 255, green: 91 / 255, blue: 80 / 255)
    private let accent = Color(red: 35 / 255, green: 61 / 255, blue: 114 / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Between Classes")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ink)

            Rectangle()
                .fill(accent.opacity(0.34))
                .frame(height: 1)
                .accessibilityHidden(true)

            Spacer(minLength: 0)

            Text("Focus session")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(muted)

            Text(focusDurationLabel(contents.activeSeconds))
                .font(.system(size: 62, design: .serif))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.45)

            if let courseName = contents.courseName {
                Text(courseName)
                    .font(.system(size: 21))
                    .foregroundStyle(ink)
                    .lineLimit(2)
            }

            if contents.finishedStep {
                Label("Step completed", systemImage: "checkmark.circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(accent)
            }

            Spacer(minLength: 0)

            if let date = contents.date {
                Text(date.formatted(date: .abbreviated, time: .omitted))
                    .font(.system(size: 16))
                    .foregroundStyle(muted)
            }
        }
        .padding(30)
        .frame(width: Self.width, height: Self.height, alignment: .topLeading)
        .background(paper)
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
