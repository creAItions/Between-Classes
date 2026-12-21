import SwiftData
import XCTest
@testable import BetweenClasses

final class ScheduleImportPlanTests: XCTestCase {
    private let monday = Calendar.current.nextDate(
        after: .now, matching: DateComponents(hour: 0, weekday: 2), matchingPolicy: .nextTime
    )!

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: monday)!
    }

    private func row(_ name: String, _ days: Set<Int> = [2], _ start: Int = 540, _ end: Int = 590) -> ScannedMeeting {
        ScannedMeeting(courseName: name, weekdays: days, startMinute: start, endMinute: end)
    }

    private func store() throws -> ModelContainer {
        try ModelContainer(for: SchoolTerm.self, Course.self, ClassMeeting.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @MainActor
    func testLectureLabAndDuplicateReimport() async throws {
        let container = try store()
        let term = ImportTerm(name: " Spring ", start: monday, end: day(90))
        var lab = row("bio101", [4], 840, 960)
        lab.meetingName = "Lab"
        lab.location = " Lab 12 "
        let rows = [row("BIO 101", [2, 4, 6]), lab, row("Bio  101", [2])]
        let plan = try ScheduleImportPlan.save(rows: rows, term: term, in: container)
        XCTAssertEqual(plan.newCourseCount, 1)
        XCTAssertEqual(plan.meetingCount, 4)
        XCTAssertEqual(plan.duplicateCount, 1)
        XCTAssertTrue(plan.conflicts.isEmpty)
        let again = try ScheduleImportPlan.save(rows: rows, term: term, in: container)
        XCTAssertEqual(again.duplicateCount, 5)
        XCTAssertEqual(again.meetingCount, 0)

        let context = ModelContext(container)
        let terms = try context.fetch(FetchDescriptor<SchoolTerm>())
        let courses = try context.fetch(FetchDescriptor<Course>())
        let meetings = try context.fetch(FetchDescriptor<ClassMeeting>())
        XCTAssertEqual(terms.map(\.name), ["Spring"])
        XCTAssertEqual(courses.map(\.name), ["BIO 101"])
        XCTAssertEqual(courses.first?.termID, terms.first?.id)
        XCTAssertEqual(courses.first?.icon, "leaf")
        XCTAssertEqual(meetings.map(\.weekday).sorted(), [2, 4, 4, 6])
        XCTAssertEqual(meetings.first { $0.name == "Lab" }?.location, "Lab 12")
        XCTAssertTrue(meetings.allSatisfy {
            $0.courseID == courses.first?.id && $0.intervalWeeks == 1 && $0.firstDate == monday && $0.lastDate == day(90)
        })
    }

    @MainActor
    func testNoPartialImportForInvalidRowsOrDeletedTerm() async throws {
        let container = try store()
        let term = ImportTerm(name: "Spring", start: monday)
        var uncertain = row("CS 1")
        uncertain.warning = "Check time"
        let valid = row("BIO 101")
        XCTAssertThrowsError(try ScheduleImportPlan.save(rows: [valid, uncertain], term: term, in: container))
        XCTAssertThrowsError(try ScheduleImportPlan.save(rows: [valid], term: ImportTerm(existingID: UUID()), in: container))
        let context = ModelContext(container)
        XCTAssertTrue(try context.fetch(FetchDescriptor<SchoolTerm>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Course>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<ClassMeeting>()).isEmpty)
        uncertain.isIncluded = false
        let plan = try ScheduleImportPlan.save(rows: [valid, uncertain], term: term, in: container)
        XCTAssertEqual(plan.meetingCount, 1)
    }

    @MainActor
    func testReusesExistingSectionAndKeepsCustomization() async throws {
        let container = try store()
        let context = ModelContext(container)
        let term = SchoolTerm(name: "Fall", startDate: monday)
        let custom = Course(name: "Math 150", termID: term.id, section: "A", tintKey: "rose", icon: "star")
        context.insert(term)
        context.insert(custom)
        context.insert(Course(name: "Math 150", section: "B"))
        try context.save()
        var first = row("MATH 150")
        first.section = " a "
        var second = row("MATH 150", [3])
        second.section = "B"
        let plan = try ScheduleImportPlan.save(rows: [first, second], term: ImportTerm(existingID: term.id, start: monday),
                                               in: container)
        XCTAssertEqual(plan.newCourseCount, 1)
        let read = ModelContext(container)
        let courses = try read.fetch(FetchDescriptor<Course>())
        XCTAssertEqual(courses.count, 3)
        XCTAssertEqual(courses.first { $0.id == custom.id }?.tintKey, "rose")
        XCTAssertEqual(courses.first { $0.id == custom.id }?.icon, "star")
        let meetings = try read.fetch(FetchDescriptor<ClassMeeting>())
        XCTAssertEqual(meetings.first { $0.weekday == 2 }?.courseID, custom.id)
    }

    func testConflictWarningsRespectWeekRotationBoundariesAndOvernightMeetings() {
        let earlier = ClassMeeting(courseID: UUID(), name: "Late", weekday: 1, startMinute: 1320, endMinute: 30,
                                   firstDate: day(-1), lastDate: day(-1))
        let alternating = ClassMeeting(courseID: UUID(), name: "Studio", weekday: 2, startMinute: 600, endMinute: 645,
                                       firstDate: day(-7), intervalWeeks: 2)
        let early = row("Early", [2], 15, 60)
        let later = row("Later", [2], 600, 640)
        let a = row("Art", [2], 500, 580)
        let b = row("Bio", [2], 540, 600)
        let plan = ScheduleImportPlan(rows: [early, later, a, b], term: ImportTerm(start: monday, end: day(6)),
                                      courses: [], meetings: [earlier, alternating])
        XCTAssertEqual(plan.conflicts, [early.id, a.id, b.id])
        let following = ScheduleImportPlan(rows: [early, later], term: ImportTerm(start: day(7), end: day(7)),
                                           courses: [], meetings: [earlier, alternating])
        XCTAssertEqual(following.conflicts, [later.id])
    }

    func testPartiallyCoveredDatesAreNotSilentlyDropped() {
        let course = Course(name: "Biology")
        let existing = ClassMeeting(courseID: course.id, name: "Class", weekday: 2, startMinute: 540,
                                    endMinute: 590, firstDate: monday, lastDate: day(7))
        let bio = row("Biology")
        let covered = ScheduleImportPlan(rows: [bio], term: ImportTerm(start: monday, end: day(13)),
                                         courses: [course], meetings: [existing])
        XCTAssertEqual(covered.duplicateCount, 1)
        let longer = ScheduleImportPlan(rows: [bio], term: ImportTerm(start: monday, end: day(14)),
                                        courses: [course], meetings: [existing])
        XCTAssertEqual(longer.duplicateCount, 0)
        XCTAssertEqual(longer.conflicts, [bio.id])
        XCTAssertNotNil(longer.errorMessage)
    }

    func testInvalidRangesAreBlocked() {
        for term in [ImportTerm(start: monday, end: day(-1)), ImportTerm(start: monday, end: day(1))] {
            let plan = ScheduleImportPlan(rows: [row("Lab", [4])], term: term, courses: [], meetings: [])
            XCTAssertNotNil(plan.errorMessage)
            XCTAssertEqual(plan.meetingCount, 0)
        }
    }
}
