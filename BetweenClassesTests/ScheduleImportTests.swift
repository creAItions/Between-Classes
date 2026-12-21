import SwiftData
import XCTest
@testable import BetweenClasses

final class ScheduleImportTests: XCTestCase {
    static func example() async throws -> ScheduleImportDraft {
        let url = try XCTUnwrap(Bundle(for: ScheduleImportTests.self).url(forResource: "ExampleSchedule", withExtension: "pdf"))
        let scan = try await ScheduleReader.readPDF(url)
        return await ScheduleImportDraft.make(from: scan)
    }

    @MainActor
    func testExampleTableThroughConfirmationAndCalendar() async throws {
        let container = try ModelContainer(for: SchoolTerm.self, Course.self, ClassMeeting.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let draft = try await Self.example()
        XCTAssertEqual(draft.rows.map(\.courseName), ["BIO 101", "ENG 201", "MATH 150", "BIO 101"])
        XCTAssertEqual(draft.rows.last?.meetingName, "Lab")
        XCTAssertEqual(draft.rows.first?.location, "Science 204")
        XCTAssertNotNil(draft.term.end)
        let context = container.mainContext
        let preview = ScheduleImportPlan(rows: draft.rows, term: draft.term, courses: [], meetings: [])
        XCTAssertNil(preview.errorMessage)
        XCTAssertEqual(preview.newCourseCount, 3)
        XCTAssertEqual(preview.meetingCount, 9)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ClassMeeting>()), 0)
        _ = try ScheduleImportPlan.save(rows: draft.rows, term: draft.term, in: container)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Course>()), 3)
        let meetings = try context.fetch(FetchDescriptor<ClassMeeting>())
        XCTAssertEqual(meetings.count, 9)
        let wednesday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 2, to: draft.term.start))
        let classes = PlannerCalendar.occurrences(on: wednesday, meetings: meetings, exceptions: [])
        XCTAssertEqual(classes.map(\.location), ["Science 204", "West 110", "Lab 12"])
        XCTAssertEqual(classes.first?.meeting.courseID, classes.last?.meeting.courseID)
        let second = try ScheduleImportPlan.save(rows: draft.rows, term: draft.term, in: container)
        XCTAssertEqual(second.duplicateCount, 9)
        XCTAssertEqual(second.meetingCount, 0)
    }

    func testSuggestDatesOnlyWhenExplicitAndConsistent() throws {
        let dates = ImportTextLine(text: "Semester dates: 2027-01-11 to 2027-05-14", bounds: .zero)
        let other = ImportTextLine(text: "Term: June 1, 2027 – August 10, 2027", bounds: .zero)
        XCTAssertNotNil(ImportTerm.suggested(in: [dates]))
        XCTAssertNotNil(ImportTerm.suggested(in: [other]))
        XCTAssertNil(ImportTerm.suggested(in: [dates, other]))
        XCTAssertNil(ImportTerm.suggested(in: [ImportTextLine(text: "Term 03/04/2027 - 06/08/2027", bounds: .zero)]))
        var unclear = dates
        unclear.confidence = 0.3
        XCTAssertNil(ImportTerm.suggested(in: [unclear]))
    }
}
