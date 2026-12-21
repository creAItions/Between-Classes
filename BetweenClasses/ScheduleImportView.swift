import AVFoundation
import PhotosUI
import SwiftUI
import VisionKit

struct ScheduleImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?
    @State private var choosingPDF = false
    @State private var scanning = false
    @State private var cameraDenied = false
    @State private var failure: String?
    @State private var processing: Task<Void, Never>?
    @State private var draft: ScheduleImportDraft?

    var body: some View {
        NavigationStack {
            Group {
                if let draft {
                    ScheduleImportReview(draft: draft, restart: { self.draft = nil }, close: { dismiss() })
                } else if processing != nil {
                    VStack(spacing: 20) {
                        ProgressView("Reading your schedule…")
                        Button("Stop", action: stop)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    sources
                }
            }
            .background(PlannerStyle.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if draft == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { stop(); dismiss() }
                    }
                }
            }
        }
        .tint(PlannerStyle.accent)
        .interactiveDismissDisabled(draft != nil)
        .onDisappear { stop() }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            read {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw ImportFailure.unreadablePhoto
                }
                return try await ScheduleReader.readPhoto(data)
            }
        }
        .fileImporter(isPresented: $choosingPDF, allowedContentTypes: [.pdf]) { result in
            switch result {
            case .success(let url): read { try await ScheduleReader.readPDF(url) }
            case .failure: failure = "Couldn’t open the file. Choose a PDF saved in Files."
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            ScheduleDocumentCamera { result in
                scanning = false
                guard let result else { return }
                switch result {
                case .success(let images): read { try await ScheduleReader.readCamera(images) }
                case .failure(let error): failure = error.localizedDescription
                }
            }
            .ignoresSafeArea()
        }
        .alert("Camera access is off", isPresented: $cameraDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow camera access in Settings to scan paper, or choose a photo or PDF.")
        }
    }

    private var sources: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Import schedule")
                    .plannerHeading(.largeTitle, weight: .semibold)
                    .accessibilityAddTraits(.isHeader)
                Text("Choose a list or table with a class, days and times on each line. You’ll review the results before saving.")
                    .foregroundStyle(PlannerStyle.muted)
                VStack(spacing: 0) {
                    Divider()
                    if VNDocumentCameraViewController.isSupported {
                        Button(action: openCamera) {
                            option("Scan a paper schedule", icon: "doc.viewfinder")
                        }
                        Divider()
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        option("Choose a photo or screenshot", icon: "photo")
                    }
                    Divider()
                    Button { choosingPDF = true } label: {
                        option("Choose a PDF", icon: "doc.text")
                    }
                    Divider()
                }
                .buttonStyle(.plain)
                if let failure {
                    Label(failure, systemImage: "exclamationmark.circle")
                        .foregroundStyle(PlannerStyle.urgency)
                }
                Text("For best results, include the whole row. A weekly grid with times along the side may miss classes.")
                    .plannerFont(.subheadline)
                    .foregroundStyle(PlannerStyle.muted)
                Label("Recognition runs on this iPhone. Between Classes discards the original when you finish or cancel.", systemImage: "lock")
                    .plannerFont(.footnote)
                    .foregroundStyle(PlannerStyle.muted)
            }
            .foregroundStyle(PlannerStyle.ink)
            .padding(20)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
    }

    private func option(_ title: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundStyle(PlannerStyle.accent)
            Text(title).plannerFont(.body, weight: .medium).multilineTextAlignment(.leading)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(PlannerStyle.muted)
        }
        .padding(.vertical, 16)
        .contentShape(Rectangle())
    }

    private func openCamera() {
        Task { @MainActor in
            if await AVCaptureDevice.requestAccess(for: .video) {
                scanning = true
            } else {
                cameraDenied = true
            }
        }
    }

    private func read(_ operation: @escaping () async throws -> ScheduleScan) {
        stop()
        failure = nil
        processing = Task { @MainActor in
            do {
                let scan = try await operation()
                try Task.checkCancellation()
                let result = await ScheduleImportDraft.make(from: scan)
                try Task.checkCancellation()
                draft = result
            } catch {
                guard !Task.isCancelled else { return }
                failure = (error as? LocalizedError)?.errorDescription
                    ?? "Couldn’t read that schedule. Try a clearer photo or another file."
            }
            processing = nil
        }
    }

    private func stop() {
        processing?.cancel()
        processing = nil
    }
}

private enum ImportFailure: LocalizedError {
    case unreadablePhoto, camera, tooManyPages

    var errorDescription: String? {
        switch self {
        case .unreadablePhoto: "Couldn’t open the photo. Try a screenshot or a different image."
        case .camera: "Couldn’t finish the scan. Try again or choose a photo."
        case .tooManyPages: "Scan up to \(ScheduleReader.maximumPages) pages at a time."
        }
    }
}

private struct ScheduleDocumentCamera: UIViewControllerRepresentable {
    let finish: (Result<[UIImage], ImportFailure>?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let finish: (Result<[UIImage], ImportFailure>?) -> Void
        init(finish: @escaping (Result<[UIImage], ImportFailure>?) -> Void) { self.finish = finish }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            finish(nil)
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            finish(.failure(.camera))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount <= ScheduleReader.maximumPages else { return finish(.failure(.tooManyPages)) }
            finish(.success((0..<scan.pageCount).map { scan.imageOfPage(at: $0) }))
        }
    }
}
