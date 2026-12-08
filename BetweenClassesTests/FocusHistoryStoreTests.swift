import Foundation
import SwiftData
import XCTest
@testable import BetweenClasses

final class FocusHistoryStoreTests: XCTestCase {
    @MainActor
    func testExistingPlannerStoreKeepsItsDataWhenFocusHistoryIsAdded() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storeURL = directory.appendingPathComponent("Planner.store")
        let originalModels: [any PersistentModel.Type] = [
            SchoolTerm.self, Course.self, ClassMeeting.self, MeetingException.self,
            Assignment.self, AssignmentStep.self, WorkSession.self,
        ]
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

        let oldAssignmentID = try autoreleasepool {
            let originalSchema = Schema(originalModels)
            let container = try openStore(at: storeURL, schema: originalSchema)
            let context = container.mainContext
            let term = SchoolTerm(name: "Fall term", startDate: day)
            let course = Course(name: "Chemistry", termID: term.id, notes: "Bring lab notebook")
            let meeting = ClassMeeting(
                courseID: course.id, name: "Lab", weekday: 2,
                startMinute: 540, endMinute: 600, firstDate: day
            )
            let exception = MeetingException(meetingID: meeting.id, originalDate: day)
            let assignment = Assignment(title: "Lab report", courseID: course.id, dueDate: day)
            let step = AssignmentStep(assignmentID: assignment.id, title: "Outline results", position: 0)
            let work = WorkSession(
                assignmentID: assignment.id, stepID: step.id, scheduledAt: day, durationMinutes: 20
            )
            assignment.isPinned = true
            assignment.pinnedStepID = step.id
            context.insert(term)
            context.insert(course)
            context.insert(meeting)
            context.insert(exception)
            context.insert(assignment)
            context.insert(step)
            context.insert(work)
            try context.save()
            return assignment.id
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.path))

        let focusID = UUID()
        let currentSchema = Schema(originalModels + [FocusSessionRecord.self])
        try autoreleasepool {
            let container = try openStore(at: storeURL, schema: currentSchema)
            let context = container.mainContext
            let term = try XCTUnwrap(context.fetch(FetchDescriptor<SchoolTerm>()).first)
            let course = try XCTUnwrap(context.fetch(FetchDescriptor<Course>()).first)
            let meeting = try XCTUnwrap(context.fetch(FetchDescriptor<ClassMeeting>()).first)
            let exception = try XCTUnwrap(context.fetch(FetchDescriptor<MeetingException>()).first)
            let assignment = try XCTUnwrap(context.fetch(FetchDescriptor<Assignment>()).first)
            let step = try XCTUnwrap(context.fetch(FetchDescriptor<AssignmentStep>()).first)
            let work = try XCTUnwrap(context.fetch(FetchDescriptor<WorkSession>()).first)
            XCTAssertEqual(term.name, "Fall term")
            XCTAssertEqual(course.termID, term.id)
            XCTAssertEqual(course.notes, "Bring lab notebook")
            XCTAssertEqual(meeting.courseID, course.id)
            XCTAssertEqual(exception.meetingID, meeting.id)
            XCTAssertEqual(assignment.id, oldAssignmentID)
            XCTAssertEqual(assignment.courseID, course.id)
            XCTAssertEqual(assignment.dueDate, day)
            XCTAssertTrue(assignment.isPinned)
            XCTAssertEqual(assignment.pinnedStepID, step.id)
            XCTAssertEqual(step.assignmentID, assignment.id)
            XCTAssertEqual(work.assignmentID, assignment.id)
            XCTAssertEqual(work.stepID, step.id)
            XCTAssertEqual(work.durationMinutes, 20)
            XCTAssertTrue(try context.fetch(FetchDescriptor<FocusSessionRecord>()).isEmpty)

            context.insert(FocusSessionRecord(
                id: focusID, startedAt: day, endedAt: day.addingTimeInterval(1_200),
                activeSeconds: 1_050, courseID: course.id, courseName: course.name,
                courseTintKey: course.tintKey, assignmentID: assignment.id,
                assignmentTitle: assignment.title, stepID: step.id, stepTitle: step.title,
                finishedStep: true, restartNote: "Add units to the results table"
            ))
            try context.save()
        }

        let reopened = try openStore(at: storeURL, schema: currentSchema)
        let context = reopened.mainContext
        let records = try context.fetch(FetchDescriptor<FocusSessionRecord>())
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(record.id, focusID)
        XCTAssertEqual(record.assignmentID, oldAssignmentID)
        XCTAssertEqual(record.assignmentTitle, "Lab report")
        XCTAssertEqual(record.activeSeconds, 1_050)
        XCTAssertTrue(record.finishedStep)
        XCTAssertEqual(record.restartNote, "Add units to the results table")
        XCTAssertEqual(try context.fetch(FetchDescriptor<Assignment>()).map(\.id), [oldAssignmentID])
    }

    private func openStore(at url: URL, schema: Schema) throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
        )
    }
}
