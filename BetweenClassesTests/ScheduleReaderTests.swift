import UIKit
import XCTest
@testable import BetweenClasses

final class ScheduleReaderTests: XCTestCase {
    @MainActor
    func testPDFKeepsRowsWithTheirSourcePageAndClockTimes() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        try renderer.writePDF(to: url) { context in
            for text in ["Biology MWF 9:00 AM - 9:50 AM Science 204", "History TR 2:00 PM - 3:15 PM Room 15"] {
                context.beginPage()
                (text as NSString).draw(at: CGPoint(x: 42, y: 80), withAttributes: [.font: UIFont.systemFont(ofSize: 18)])
            }
        }

        let scan = try await ScheduleReader.readPDF(url)
        XCTAssertEqual(scan.previews.count, 2)
        XCTAssertTrue(scan.previews.allSatisfy { $0.size.height <= 1200 && $0.imageOrientation == .up })
        let meetings = ScheduleRowParser.parse(scan.lines)
        XCTAssertEqual(meetings.count, 2)
        let first = try XCTUnwrap(meetings.first)
        XCTAssertEqual(first.courseName, "Biology")
        XCTAssertEqual(first.weekdays, [2, 4, 6])
        XCTAssertEqual(first.startMinute, 540)
        XCTAssertEqual(first.endMinute, 590)
        XCTAssertEqual(first.location, "Science 204")
        let source = try XCTUnwrap(first.source)
        XCTAssertEqual(source.pageNumber, 1)
        XCTAssertGreaterThan(source.bounds.midY, 0.75) // Near the top in Vision coordinates.
        XCTAssertEqual(meetings.last?.source?.pageNumber, 2)
        XCTAssertEqual(meetings.last?.startMinute, 840)
    }

    func testInvalidInputsAndPageLimit() async throws {
        do {
            _ = try await ScheduleReader.readPhoto(Data("broken".utf8))
            XCTFail("Unreadable photos should report an error")
        } catch ScheduleReader.ReadError.badImage {}

        let invalid = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        do {
            _ = try await ScheduleReader.readPDF(invalid)
            XCTFail("Missing PDFs should report an error")
        } catch ScheduleReader.ReadError.badPDF {}

        do {
            _ = try await ScheduleReader.readCamera(Array(repeating: UIImage(), count: ScheduleReader.maximumPages + 1))
            XCTFail("Do not silently drop pages")
        } catch ScheduleReader.ReadError.pageLimit {}
    }

    @MainActor
    func testPrintedPhotoThroughVision() async throws {
        let rect = CGRect(x: 0, y: 0, width: 1900, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(bounds: rect, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(rect)
            ("Biology   Monday   9:00 AM - 9:50 AM   Room 204" as NSString).draw(at: CGPoint(x: 60, y: 90), withAttributes: [
                .font: UIFont.systemFont(ofSize: 68), .foregroundColor: UIColor.black
            ])
        }
        do {
            let scan = try await ScheduleReader.readPhoto(photo)
            XCTAssertEqual(scan.previews.count, 1)
            let draft = await ScheduleImportDraft.make(from: scan)
            let row = try XCTUnwrap(draft.rows.first)
            XCTAssertEqual(row.courseName, "Biology")
            XCTAssertEqual(row.weekdays, [2])
            XCTAssertEqual(row.startMinute, 540)
            XCTAssertEqual(row.endMinute, 590)
            XCTAssertEqual(row.location, "Room 204")
        } catch ScheduleReader.ReadError.recognitionFailed {
            #if targetEnvironment(simulator)
            throw XCTSkip("Vision text recognition is unavailable on this simulator.")
            #else
            throw ScheduleReader.ReadError.recognitionFailed
            #endif
        }
    }
}
