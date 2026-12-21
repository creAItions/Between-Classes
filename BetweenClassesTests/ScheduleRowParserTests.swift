import Foundation
import XCTest
@testable import BetweenClasses

final class ScheduleRowParserTests: XCTestCase {
    private func parse(_ text: String) throws -> ScannedMeeting {
        try XCTUnwrap(ScheduleRowParser.parse([ImportTextLine(text: text, bounds: .zero)]).first)
    }

    func testRegistrationTableGroupsLabWithLectureAndReadsNineMeetings() {
        let rows = [
            "Course | Days | Time | Location",
            "BIO 101 | MWF | 9:00–9:50 AM | Science 204",
            "ENG 201 | T/Th | 10:00–11:15 AM | Hall 302",
            "MATH 150 | MWF | 12:00–12:50 PM | West 110",
            "BIO 101 Lab | W | 2:00–4:00 PM | Lab 12"
        ]
        let meetings = ScheduleRowParser.parse(rows.enumerated().map { index, text in
            ImportTextLine(text: text, bounds: CGRect(x: 0, y: 0.9 - Double(index) * 0.1, width: 1, height: 0.05))
        })
        XCTAssertEqual(meetings.map(\.courseName), ["BIO 101", "ENG 201", "MATH 150", "BIO 101"])
        XCTAssertEqual(meetings.map(\.meetingName), ["Class", "Class", "Class", "Lab"])
        XCTAssertEqual(meetings.map(\.weekdays), [[2, 4, 6], [3, 5], [2, 4, 6], [4]])
        XCTAssertEqual(meetings.map(\.startMinute), [540, 600, 720, 840])
        XCTAssertEqual(meetings.map(\.endMinute), [590, 675, 770, 960])
        XCTAssertEqual(meetings.map(\.location), ["Science 204", "Hall 302", "West 110", "Lab 12"])
        XCTAssertTrue(meetings.allSatisfy(\.isReady))
    }

    func testSeparateColumnsInReadingOrderAndReviewUncertainText() throws {
        let cells = [
            ImportTextLine(text: "Geometry T 8:00–9:00 AM", bounds: CGRect(x: 0, y: 0.8, width: 1, height: 0.04), pageNumber: 2),
            ImportTextLine(text: "9:50 AM", bounds: CGRect(x: 0.63, y: 0.81, width: 0.16, height: 0.04)),
            ImportTextLine(text: "9:00 AM", bounds: CGRect(x: 0.44, y: 0.79, width: 0.16, height: 0.04)),
            ImportTextLine(text: "Science 204", bounds: CGRect(x: 0.8, y: 0.8, width: 0.2, height: 0.04), confidence: 0.45),
            ImportTextLine(text: "BIO 101", bounds: CGRect(x: 0, y: 0.8, width: 0.2, height: 0.04)),
            ImportTextLine(text: "MWF", bounds: CGRect(x: 0.24, y: 0.8, width: 0.12, height: 0.04))
        ]
        let meetings = ScheduleRowParser.parse(cells)
        XCTAssertEqual(meetings.map(\.courseName), ["BIO 101", "Geometry"])
        var bio = try XCTUnwrap(meetings.first)
        let source = try XCTUnwrap(bio.source)
        XCTAssertEqual(source.text, "BIO 101 MWF 9:00 AM 9:50 AM Science 204")
        XCTAssertEqual(source.bounds.width, 1, accuracy: 0.001)
        XCTAssertEqual(source.confidence, 0.45)
        XCTAssertEqual(bio.endMinute, 590)
        XCTAssertNotNil(bio.warning)
        XCTAssertFalse(bio.isReady)
        bio.isReviewed = true
        XCTAssertTrue(bio.isReady)
    }

    func testWeekdaysAnd24HourTimes() throws {
        for days in ["TR", "TuTh", "T/Th", "Tuesday & Thursday"] {
            let row = try parse("PHYS 211 Sec. 02 \(days) 13:15 14:30 Room 17")
            XCTAssertEqual(row.courseName, "PHYS 211")
            XCTAssertEqual(row.section, "02")
            XCTAssertEqual(row.weekdays, [3, 5])
            XCTAssertEqual(row.startMinute, 795)
            XCTAssertEqual(row.endMinute, 870)
            XCTAssertTrue(row.isReady)
        }
        XCTAssertEqual(try parse("Math 09:30–10:45 AM Mon/Wed/Fri West Hall").weekdays, [2, 4, 6])
        XCTAssertEqual(try parse("Media Sa/Su 2pm-4pm").weekdays, [7, 1])
        XCTAssertEqual(try parse("Network Security MTWRF 9:00–9:50 AM").courseName, "Network Security")
        XCTAssertEqual(try parse("Chem R 11:30–1:00 PM").startMinute, 690)
        XCTAssertEqual(try parse("Chem T 11:30–1:00 PM").weekdays, [3])
        let school = try parse("Period 1 English Mon-Fri 8:15 AM - 9:05 AM 203")
        XCTAssertEqual(school.courseName, "English")
        XCTAssertEqual(school.meetingName, "Period 1")
        XCTAssertEqual(school.weekdays, [2, 3, 4, 5, 6])
        XCTAssertEqual(school.location, "203")
    }

    func testAmbiguityAndInvalidTimesRequireCorrection() throws {
        let ambiguous = try parse("Physics MW 1:10-2:20 Room 402")
        XCTAssertEqual(ambiguous.startMinute, 790)
        XCTAssertNotNil(ambiguous.warning)
        XCTAssertFalse(ambiguous.isReady)
        let undated = try parse("Period 1 AP US History 9:00–9:50 AM Room S 21")
        XCTAssertTrue(undated.weekdays.isEmpty)
        XCTAssertFalse(undated.isReady)
        for invalid in ["11:95-12:00 PM", "10:00 AM-10:00 AM", "11:00 PM–1:00 AM", "TBA"] {
            var row = try parse("History MWF \(invalid)")
            row.isReviewed = true
            XCTAssertFalse(row.isReady)
        }
    }

    func testWrittenWeekdayRangesAndShortClocks() throws {
        for days in ["Monday through Friday", "Mon thru Fri", "M to F"] {
            let row = try parse("US History \(days) 9a–10a Room 3")
            XCTAssertEqual(row.courseName, "US History")
            XCTAssertEqual(row.weekdays, [2, 3, 4, 5, 6])
            XCTAssertEqual(row.startMinute, 540)
            XCTAssertEqual(row.endMinute, 600)
        }
        XCTAssertFalse(try parse("Biology Week A Wed 2p–3p").isReady)
    }

    func testIgnoresHeadersStudentDetailsAndSectionNumbers() {
        let nonCourses = ["Name | Days | Room", "Student ID 1234567", "Fall 2026-2027",
                          "BIO 111-02", "Advisor office hours MW 12:30-2:00 PM", "example@school.edu"]
        XCTAssertTrue(ScheduleRowParser.parse(nonCourses.map { ImportTextLine(text: $0, bounds: .zero) }).isEmpty)
    }
}
