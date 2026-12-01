import Foundation
import XCTest
@testable import BetweenClasses

final class GoogleClassroomAPITests: XCTestCase {
    func testCoursesKeepOpaqueIDsAndAllowMissingSection() throws {
        let page = try GoogleClassroomAPI.decodeCoursePage(Data("""
            {"courses":[{"id":"9007199254740993","name":"Biology"},{"id":"2","name":"Art","section":"B"}],"nextPageToken":"more"}
            """.utf8))

        XCTAssertEqual(page.items.map(\.id), ["9007199254740993", "2"])
        XCTAssertEqual(page.items.map(\.name), ["Biology", "Art"])
        XCTAssertEqual(page.items.map(\.section), ["", "B"])
        XCTAssertEqual(page.nextPageToken, "more")
        XCTAssertTrue(try GoogleClassroomAPI.decodeCoursePage(Data("{}".utf8)).items.isEmpty)
    }

    func testAssignmentDeadlineCombinesUTCDateAndTime() throws {
        let page = try GoogleClassroomAPI.decodeAssignmentPage(Data("""
            {"courseWork":[{"id":"1","title":"Essay","dueDate":{"year":2026,"month":9,"day":15},"dueTime":{"hours":2,"minutes":30},"alternateLink":"https://classroom.google.com/c/course/a/essay/details"}]}
            """.utf8))

        let essay = try XCTUnwrap(page.items.first)
        let expected = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-09-15T02:30:00Z"))
        XCTAssertEqual(essay.deadline, .instant(expected))
        XCTAssertEqual(essay.sourceURL?.host, "classroom.google.com")
    }

    func testMissingDeadlineAndMissingTimeHaveDifferentMeanings() throws {
        let page = try GoogleClassroomAPI.decodeAssignmentPage(Data("""
            {"courseWork":[{"id":"1","title":"Open-ended"},{"id":"2","title":"Worksheet","dueDate":{"year":2026,"month":9,"day":15}},{"id":"3","title":"Midnight","dueDate":{"year":2026,"month":9,"day":15},"dueTime":{}}]}
            """.utf8))

        let parser = ISO8601DateFormatter()
        let defaultDeadline = try XCTUnwrap(parser.date(from: "2026-09-15T23:59:00Z"))
        let midnight = try XCTUnwrap(parser.date(from: "2026-09-15T00:00:00Z"))
        XCTAssertNil(page.items[0].deadline)
        XCTAssertEqual(page.items[1].deadline, .instant(defaultDeadline))
        XCTAssertEqual(page.items[2].deadline, .instant(midnight))
    }

    func testInvalidDayDoesNotBecomeAnotherDate() {
        XCTAssertThrowsError(try GoogleClassroomAPI.decodeAssignmentPage(Data("""
            {"courseWork":[{"id":"1","title":"Worksheet","dueDate":{"year":2026,"month":2,"day":30}}]}
            """.utf8)))
    }

    func testCourseIdentifierCannotChangeRequestPath() async {
        do {
            _ = try await GoogleClassroomAPI().assignments(for: "../other", token: "fixture-token")
            XCTFail("Expected the malformed course identifier to be rejected")
        } catch SchoolConnectionError.invalidResponse {
            return
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
