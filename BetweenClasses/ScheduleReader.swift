import ImageIO
import PDFKit
import UIKit
import Vision

/// The nonisolated async entry points run on Swift's generic executor. No page
/// or recognized text is written to disk, and only the small previews survive.
enum ScheduleReader {
    static let maximumPages = 8
    private static let recognitionSize: CGFloat = 2600
    private static let previewSize: CGFloat = 1200

    enum ReadError: LocalizedError {
        case badImage, badPDF, lockedPDF, pageLimit, noText, recognitionFailed

        var errorDescription: String? {
            switch self {
            case .badImage: "Couldn’t read that image. Try a screenshot or a different photo."
            case .badPDF: "Couldn’t open this PDF. Try saving another copy or taking a screenshot."
            case .lockedPDF: "This PDF is locked. Choose an unlocked copy."
            case .pageLimit: "Choose up to \(ScheduleReader.maximumPages) pages at a time."
            case .noText: "No readable text found. Try a clearer photo with the full schedule in view."
            case .recognitionFailed: "Text recognition failed. Try a different image or a PDF."
            }
        }
    }

    static func readPhoto(_ data: Data) async throws -> ScheduleScan {
        try readPages(count: 1) { _ in
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true, // Apply EXIF rotation and mirroring.
                kCGImageSourceThumbnailMaxPixelSize: Int(recognitionSize),
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { throw ReadError.badImage }
            return (UIImage(cgImage: pixels), [])
        }
    }

    static func readCamera(_ images: [UIImage]) async throws -> ScheduleScan {
        try readPages(count: images.count) { index in
            (try resize(images[index], limit: recognitionSize), [])
        }
    }

    static func readPDF(_ url: URL) async throws -> ScheduleScan {
        try Task.checkCancellation()
        guard url.isFileURL else { throw ReadError.badPDF }
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url) else { throw ReadError.badPDF }
        guard !document.isLocked else { throw ReadError.lockedPDF }

        return try readPages(count: document.pageCount) { index in
            guard let page = document.page(at: index) else { throw ReadError.badPDF }
            return try pdfPage(page, number: index + 1)
        }
    }

    private static func readPages(
        count: Int,
        load: (Int) throws -> (UIImage, [ImportTextLine])
    ) throws -> ScheduleScan {
        try Task.checkCancellation()
        guard count > 0 else { throw ReadError.noText }
        guard count <= maximumPages else { throw ReadError.pageLimit }
        var lines: [ImportTextLine] = []
        var previews: [UIImage] = []
        for index in 0..<count {
            try Task.checkCancellation()
            try autoreleasepool {
                let (image, text) = try load(index)
                try Task.checkCancellation()
                let pageLines = text.isEmpty ? try recognize(image, pageNumber: index + 1) : text
                try Task.checkCancellation()
                lines.append(contentsOf: pageLines)
                previews.append(try resize(image, limit: previewSize))
            }
        }
        guard !lines.isEmpty else { throw ReadError.noText }
        return ScheduleScan(lines: lines, previews: previews)
    }

    private static func recognize(_ image: UIImage, pageNumber: Int) throws -> [ImportTextLine] {
        guard let pixels = image.cgImage else { throw ReadError.badImage }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false // Preserve codes like MWF, TR, and BIO 101.
        do {
            try VNImageRequestHandler(cgImage: pixels, options: [:]).perform([request])
        } catch {
            try Task.checkCancellation()
            throw ReadError.recognitionFailed
        }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return ImportTextLine(text: text, bounds: observation.boundingBox,
                                  confidence: candidate.confidence, pageNumber: pageNumber)
        }
    }

    private static func pdfPage(_ page: PDFPage, number: Int) throws -> (UIImage, [ImportTextLine]) {
        guard let ref = page.pageRef else { throw ReadError.badPDF }
        let crop = ref.getBoxRect(.cropBox).intersection(ref.getBoxRect(.mediaBox))
        guard !crop.isEmpty, !crop.isInfinite else { throw ReadError.badPDF }
        let size = ref.rotationAngle.isMultiple(of: 180) ? crop.size : CGSize(width: crop.height, height: crop.width)
        let scale = recognitionSize / max(size.width, size.height)
        guard scale.isFinite, scale > 0 else { throw ReadError.badPDF }
        let rect = CGRect(x: 0, y: 0, width: ceil(size.width * scale), height: ceil(size.height * scale))
        // Some PDF producers omit the print-scaling option. Core Graphics can
        // then center the original page without enlarging it. Normalize the crop
        // and rotation at page size, then scale both the pixels and the text.
        let normalizedPage = ref.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size),
                                                    rotate: 0, preserveAspectRatio: true)
        let transform = normalizedPage.concatenating(CGAffineTransform(
            scaleX: rect.width / size.width, y: rect.height / size.height
        ))

        // A scanned table may have a selectable header or footer. Prefer PDFKit
        // only if the text layer itself contains plausible schedule times.
        var lines: [ImportTextLine] = []
        let count = page.numberOfCharacters
        if (1...50_000).contains(count), let selection = page.selection(for: NSRange(location: 0, length: count)) {
            for line in selection.selectionsByLine() {
                guard let text = line.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { continue }
                let box = line.bounds(for: page).applying(transform).intersection(rect)
                guard !box.isEmpty else { continue }
                let normalized = box.applying(CGAffineTransform(scaleX: 1 / rect.width, y: 1 / rect.height))
                lines.append(ImportTextLine(text: text, bounds: normalized, pageNumber: number))
            }
            if ScheduleRowParser.parse(lines).isEmpty { lines.removeAll() }
        }

        // Apply the same crop and rotation to the text boxes and rendered page.
        let image = render(rect) { context in
            context.translateBy(x: 0, y: rect.height)
            context.scaleBy(x: 1, y: -1)
            context.concatenate(transform)
            context.drawPDFPage(ref)
        }
        return (image, lines)
    }

    private static func resize(_ image: UIImage, limit: CGFloat) throws -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { throw ReadError.badImage }
        let scale = min(image.scale, limit / max(size.width, size.height))
        let rect = CGRect(x: 0, y: 0, width: ceil(size.width * scale), height: ceil(size.height * scale))
        return render(rect) { _ in image.draw(in: rect) } // UIImage applies its orientation while drawing.
    }

    private static func render(_ rect: CGRect, draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(bounds: rect, format: format).image { renderer in
            renderer.cgContext.setFillColor(gray: 1, alpha: 1)
            renderer.fill(rect)
            draw(renderer.cgContext)
        }
    }
}
