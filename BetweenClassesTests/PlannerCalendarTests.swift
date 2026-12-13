import Foundation
import XCTest
@testable import BetweenClasses

final class PlannerCalendarTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testAlternatingMeetingKeepsLocalClockAcrossDaylightSavingTime() throws {
        let meeting = ClassMeeting(
            courseID: UUID(), name: "Chemistry lab", weekday: 2,
            startMinute: 9 * 60, endMinute: 10 * 60, firstDate: date(2026, 3, 2, 18),
            lastDate: date(2026, 3, 16), intervalWeeks: 2
        )

        func occurrences(on day: Date) -> [ClassOccurrence] {
            PlannerCalendar.occurrences(on: day, meetings: [meeting], exceptions: [], calendar: calendar)
        }

        XCTAssertEqual(occurrences(on: date(2026, 3, 2)).first?.startsAt, date(2026, 3, 2, 9))
        XCTAssertTrue(occurrences(on: date(2026, 3, 9)).isEmpty)
        let afterClockChange = try XCTUnwrap(occurrences(on: date(2026, 3, 16, 21)).first)
        XCTAssertEqual(afterClockChange.startsAt, date(2026, 3, 16, 9))
        XCTAssertEqual(afterClockChange.endsAt, date(2026, 3, 16, 10))
        XCTAssertTrue(occurrences(on: date(2026, 3, 30)).isEmpty)
    }

    func testMovedOccurrenceKeepsIdentityAndAppearsOnlyOnReplacementDay() throws {
        let monday = date(2026, 3, 2)
        let tuesday = date(2026, 3, 3)
        let meeting = ClassMeeting(
            courseID: UUID(), name: "Lecture", weekday: 2,
            startMinute: 600, endMinute: 660, location: "Room 4", firstDate: monday
        )
        let regular = try XCTUnwrap(
            PlannerCalendar.occurrences(on: monday, meetings: [meeting], exceptions: [], calendar: calendar).first
        )
        let moved = MeetingException(
            meetingID: meeting.id, originalDate: date(2026, 3, 2, 10),
            replacementStart: date(2026, 3, 3, 14), replacementEnd: date(2026, 3, 3, 15),
            replacementLocation: "Room 9"
        )

        XCTAssertTrue(PlannerCalendar.occurrences(
            on: monday, meetings: [meeting], exceptions: [moved], calendar: calendar
        ).isEmpty)
        let replacements = PlannerCalendar.occurrences(on: tuesday, meetings: [meeting], exceptions: [moved], calendar: calendar)
        let replacement = try XCTUnwrap(replacements.first)
        XCTAssertEqual(replacements.count, 1)
        XCTAssertEqual(replacement.id, regular.id)
        XCTAssertEqual(replacement.originalDate, monday)
        XCTAssertEqual(replacement.startsAt, date(2026, 3, 3, 14))
        XCTAssertEqual(replacement.location, "Room 9")

        let cancelled = MeetingException(meetingID: meeting.id, originalDate: monday)
        XCTAssertTrue(PlannerCalendar.occurrences(
            on: monday, meetings: [meeting], exceptions: [cancelled], calendar: calendar
        ).isEmpty)
    }

    func testNonexistentSpringClockTimeShiftsWithoutZeroingMeetingLength() throws {
        let sunday = date(2026, 3, 8)
        let meeting = ClassMeeting(
            courseID: UUID(), name: "Seminar", weekday: 1,
            startMinute: 150, endMinute: 210, firstDate: sunday
        )

        let occurrence = try XCTUnwrap(PlannerCalendar.occurrences(
            on: sunday, meetings: [meeting], exceptions: [], calendar: calendar
        ).first)

        XCTAssertEqual(occurrence.startsAt, date(2026, 3, 8, 3, 30))
        XCTAssertEqual(occurrence.endsAt, date(2026, 3, 8, 4, 30))
    }

    func testDateOnlyDeadlineUsesEntireLocalDayAtDaylightSavingTransition() throws {
        let assignment = Assignment(title: "Essay", dueDate: date(2026, 3, 8))
        let dayBefore = date(2026, 3, 7, 22)
        let finalMinute = date(2026, 3, 8, 23, 59)
        let nextMidnight = date(2026, 3, 9)
        let deadline = try XCTUnwrap(PlannerCalendar.deadline(for: assignment, calendar: calendar))

        XCTAssertGreaterThan(deadline, finalMinute)
        XCTAssertLessThan(deadline, nextMidnight)
        XCTAssertEqual(PlannerCalendar.deadlineStatus(for: assignment, now: dayBefore, calendar: calendar), .dueTomorrow)
        XCTAssertEqual(PlannerCalendar.deadlineStatus(for: assignment, now: finalMinute, calendar: calendar), .dueToday)
        XCTAssertEqual(PlannerCalendar.deadlineStatus(for: assignment, now: nextMidnight, calendar: calendar), .overdue)
    }

    func testTimestampDeadlineTurnsOverdueOnTheSameDayAndCompletionTakesPriority() {
        let dueDate = date(2026, 3, 8, 11)
        let assignment = Assignment(title: "Practice", dueDate: dueDate, dueHasTime: true)
        let afterDeadline = date(2026, 3, 8, 11, 1)

        XCTAssertEqual(PlannerCalendar.deadline(for: assignment, calendar: calendar), dueDate)
        XCTAssertEqual(PlannerCalendar.deadlineStatus(for: assignment, now: afterDeadline, calendar: calendar), .overdue)
        assignment.completedAt = afterDeadline
        XCTAssertEqual(PlannerCalendar.deadlineStatus(for: assignment, now: afterDeadline, calendar: calendar), .completed)
        XCTAssertEqual(PlannerCalendar.deadlineStatus(for: Assignment(title: "Draft"), calendar: calendar), .undated)
    }

    func testScheduleGapRespectsWorkAndTimedDeadlinesBeforeClass() {
        let now = date(2026, 10, 14, 9, 41)
        let lecture = classItem(from: date(2026, 10, 14, 10, 15), until: date(2026, 10, 14, 11, 5))
        let due = date(2026, 10, 14, 10, 10)
        let assignment = Assignment(title: "Outline", dueDate: due, dueHasTime: true)
        let plan = WorkSession(assignmentID: assignment.id, scheduledAt: date(2026, 10, 14, 10), durationMinutes: 10)
        let work: [ScheduleItem] = [.deadline(assignment, due), .study(plan, assignment, nil)]

        XCTAssertNil(ScheduleItem.gapEnd(at: now, among: work))
        let agenda = [lecture] + work
        XCTAssertEqual(ScheduleItem.gapEnd(at: now, among: agenda), plan.scheduledAt)
        XCTAssertNil(ScheduleItem.gapEnd(at: plan.scheduledAt, among: agenda))
        plan.completedAt = now
        XCTAssertEqual(ScheduleItem.gapEnd(at: now, among: agenda), due)
        assignment.dueHasTime = false
        XCTAssertEqual(ScheduleItem.gapEnd(at: now, among: agenda), lecture.startsAt)
        assignment.dueHasTime = true
        assignment.completedAt = now
        XCTAssertEqual(ScheduleItem.gapEnd(at: now, among: agenda), lecture.startsAt)
    }

    func testScheduleGapStartsOnlyAfterAnOvernightClassOrStudySessionEnds() {
        let start = date(2026, 10, 13, 23, 30)
        let midnight = date(2026, 10, 14)
        let end = date(2026, 10, 14, 0, 30)
        let next = classItem(from: date(2026, 10, 14, 1), until: date(2026, 10, 14, 2))
        let assignment = Assignment(title: "Notes")
        let work = WorkSession(assignmentID: assignment.id, scheduledAt: start, durationMinutes: 60)
        let overnight: [ScheduleItem] = [classItem(from: start, until: end), .study(work, assignment, nil)]
        for previous in overnight {
            XCTAssertNil(ScheduleItem.gapEnd(at: midnight, among: [next, previous]))
            XCTAssertEqual(ScheduleItem.gapEnd(at: end, among: [previous, next]), next.startsAt)
            XCTAssertNil(ScheduleItem.gapEnd(at: next.startsAt, among: [next, previous]))
        }
    }

    private func classItem(from start: Date, until end: Date) -> ScheduleItem {
        let meeting = ClassMeeting(
            courseID: UUID(), name: "Biology", weekday: calendar.component(.weekday, from: start),
            startMinute: 0, endMinute: 60, firstDate: start
        )
        return .meeting(ClassOccurrence(meeting: meeting, originalDate: start, startsAt: start, endsAt: end, location: ""))
    }
}
