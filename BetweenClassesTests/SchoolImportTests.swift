import Foundation
import SwiftData
import XCTest
@testable import BetweenClasses

final class SchoolImportTests: XCTestCase {
    @MainActor
    func testReimportUpdatesSchoolFieldsAndKeepsStudentWork() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        let courseSource = SchoolCourse(id: "biology", name: "Biology", section: "B")
        let originalDeadline = Date(timeIntervalSince1970: 2_000_000_000)
        let movedDeadline = originalDeadline.addingTimeInterval(86_400)
        let quizLink = try XCTUnwrap(URL(string: "https://classroom.google.com/c/biology/a/quiz/details"))

        try SchoolImporter.save(
            [SchoolCourseImport(course: courseSource, assignments: [
                SchoolAssignment(id: "lab", title: "Lab report", deadline: .instant(originalDeadline), sourceURL: nil),
                SchoolAssignment(id: "quiz", title: "Quiz", deadline: .instant(originalDeadline), sourceURL: nil),
                SchoolAssignment(id: "older", title: "Earlier homework", deadline: nil, sourceURL: nil),
            ])],
            from: .googleClassroom, accountID: "student", into: context
        )

        let course = try XCTUnwrap(context.fetch(FetchDescriptor<Course>()).first)
        let assignments = try context.fetch(FetchDescriptor<Assignment>())
        let lab = try XCTUnwrap(assignments.first { $0.title == "Lab report" })
        let quiz = try XCTUnwrap(assignments.first { $0.title == "Quiz" })
        let earlierHomework = try XCTUnwrap(assignments.first { $0.title == "Earlier homework" })
        let ids = Set(assignments.map(\.id))

        course.tintKey = "purple"
        course.icon = "leaf"
        course.notes = "Bring the workbook"
        lab.title = "My lab draft"
        lab.notes = "Use my photos"
        lab.isPinned = true
        quiz.completedAt = originalDeadline
        let step = AssignmentStep(assignmentID: lab.id, title: "Write up results", position: 0)
        let work = WorkSession(
            assignmentID: lab.id, stepID: step.id, scheduledAt: originalDeadline, durationMinutes: 20
        )
        lab.pinnedStepID = step.id
        context.insert(step)
        context.insert(work)
        try context.save()

        let changed = [SchoolCourseImport(course: courseSource, assignments: [
            SchoolAssignment(id: "lab", title: "Lab revision", deadline: .instant(movedDeadline), sourceURL: nil),
            SchoolAssignment(id: "quiz", title: "Quiz corrections", deadline: .instant(movedDeadline), sourceURL: quizLink),
        ])]
        try SchoolImporter.save(changed, from: .googleClassroom, accountID: "student", into: context)
        try SchoolImporter.save(changed, from: .googleClassroom, accountID: "student", into: context)

        let readContext = ModelContext(container)
        let savedCourses = try readContext.fetch(FetchDescriptor<Course>())
        let savedCourse = try XCTUnwrap(savedCourses.first)
        XCTAssertEqual(savedCourses.count, 1)
        XCTAssertEqual(savedCourse.id, course.id)
        XCTAssertEqual(savedCourse.tintKey, "purple")
        XCTAssertEqual(savedCourse.icon, "leaf")
        XCTAssertEqual(savedCourse.notes, "Bring the workbook")

        let saved = try readContext.fetch(FetchDescriptor<Assignment>())
        let savedLab = try XCTUnwrap(saved.first { $0.id == lab.id })
        let savedQuiz = try XCTUnwrap(saved.first { $0.id == quiz.id })
        XCTAssertEqual(saved.count, 3)
        XCTAssertEqual(Set(saved.map(\.id)), ids)
        XCTAssertTrue(saved.contains { $0.id == earlierHomework.id })
        XCTAssertEqual(savedLab.courseID, course.id)
        XCTAssertEqual(savedLab.title, "My lab draft")
        XCTAssertEqual(savedLab.dueDate(in: .current), movedDeadline)
        XCTAssertTrue(savedLab.dueHasTime)
        XCTAssertEqual(savedLab.notes, "Use my photos")
        XCTAssertTrue(savedLab.isPinned)
        XCTAssertEqual(savedLab.pinnedStepID, step.id)
        XCTAssertEqual(savedQuiz.title, "Quiz corrections")
        XCTAssertEqual(savedQuiz.dueDate(in: .current), movedDeadline)
        XCTAssertEqual(savedQuiz.sourceURL, quizLink.absoluteString)
        XCTAssertEqual(savedQuiz.completedAt, originalDeadline)

        let savedSteps = try readContext.fetch(FetchDescriptor<AssignmentStep>())
        XCTAssertEqual(savedSteps.map(\.id), [step.id])
        XCTAssertEqual(savedSteps.first?.assignmentID, lab.id)
        let savedWork = try readContext.fetch(FetchDescriptor<WorkSession>())
        XCTAssertEqual(savedWork.map(\.id), [work.id])
        XCTAssertEqual(savedWork.first?.stepID, step.id)
        XCTAssertEqual(savedWork.first?.scheduledAt, originalDeadline)
    }

    @MainActor
    func testDateOnlySchoolDeadlineKeepsItsDayAcrossTimeZones() async throws {
        let container = try makeContainer()
        let context = container.mainContext
        try SchoolImporter.save(
            [SchoolCourseImport(course: SchoolCourse(id: "history", name: "History", section: ""), assignments: [
                SchoolAssignment(id: "essay", title: "Essay", deadline: .day(year: 2026, month: 3, day: 8), sourceURL: nil),
            ])],
            from: .googleClassroom, accountID: "student", into: context
        )

        let assignment = try XCTUnwrap(context.fetch(FetchDescriptor<Assignment>()).first)
        XCTAssertFalse(assignment.dueHasTime)
        var losAngeles = Calendar(identifier: .gregorian)
        losAngeles.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let dates = try [losAngeles, tokyo].map { calendar in
            let date = try XCTUnwrap(assignment.dueDate(in: calendar))
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            XCTAssertEqual(parts.year, 2026)
            XCTAssertEqual(parts.month, 3)
            XCTAssertEqual(parts.day, 8)
            let nextMidnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9)))
            let deadline = try XCTUnwrap(PlannerCalendar.deadline(for: assignment, calendar: calendar))
            XCTAssertLessThan(deadline, nextMidnight)
            XCTAssertEqual(
                PlannerCalendar.deadlineStatus(for: assignment, now: nextMidnight, calendar: calendar),
                .overdue
            )
            return date
        }
        XCTAssertNotEqual(dates[0], dates[1])
    }

    @MainActor
    func testSameRemoteIDsKeepProviderAccountAndCourseSeparate() async throws {
        let container = try makeContainer()
        let context = container.mainContext

        func course(_ id: String, _ name: String) -> SchoolCourseImport {
            SchoolCourseImport(
                course: SchoolCourse(id: id, name: name, section: ""),
                assignments: [SchoolAssignment(id: "assignment-1", title: name + " homework", deadline: nil, sourceURL: nil)]
            )
        }

        let batches: [(SchoolProvider, String, [SchoolCourseImport])] = [
            (.googleClassroom, "student-a", [course("course-1", "Biology"), course("course-2", "Chemistry")]),
            (.googleClassroom, "student-b", [course("course-1", "History")]),
            (.jupiterEd, "student-a", [course("course-1", "Art")]),
        ]
        for (provider, account, imports) in batches {
            try SchoolImporter.save(imports, from: provider, accountID: account, into: context)
        }
        try SchoolImporter.save(
            [course("course-1", "Biology")], from: .googleClassroom, accountID: "student-a", into: context
        )

        let assignments = try context.fetch(FetchDescriptor<Assignment>())
        let courses = try context.fetch(FetchDescriptor<Course>())
        let courseByID = Dictionary(uniqueKeysWithValues: courses.map { ($0.id, $0.name) })
        XCTAssertEqual(courses.count, 4)
        XCTAssertEqual(assignments.count, 4)
        XCTAssertEqual(Set(assignments.compactMap(\.courseID)).count, courses.count)
        for assignment in assignments {
            let courseID = try XCTUnwrap(assignment.courseID)
            let name = try XCTUnwrap(courseByID[courseID])
            XCTAssertEqual(assignment.title, name + " homework")
        }
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema([
            SchoolTerm.self, Course.self, ClassMeeting.self, MeetingException.self,
            Assignment.self, AssignmentStep.self, WorkSession.self,
        ])
        return try ModelContainer(
            for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
    }
}
