import SwiftData
import UIKit
import XCTest
@testable import BetweenClasses

final class DaybookTests: XCTestCase {
    func testFocusSuggestionLeavesTimeToGetToClass() {
        let now = Date.now
        XCTAssertEqual(suggestedFocusMinutes(before: nil, now: now), 15)
        XCTAssertEqual(suggestedFocusMinutes(before: now.addingTimeInterval(1200), now: now), 15)
        XCTAssertEqual(suggestedFocusMinutes(before: now.addingTimeInterval(1199), now: now), 10)
        XCTAssertEqual(suggestedFocusMinutes(before: now.addingTimeInterval(600), now: now), 5)
        XCTAssertNil(suggestedFocusMinutes(before: now.addingTimeInterval(599), now: now))
        XCTAssertNil(suggestedFocusMinutes(before: now, now: now))
    }

    func testTemporaryTaskChoiceDoesNotMovePinOrDuplicateTheAssignment() throws {
        let pinned = Assignment(title: "Draft")
        pinned.isPinned = true
        let other = Assignment(title: "Lab")
        other.isHighPriority = true
        let step = AssignmentStep(assignmentID: other.id, title: "Plot data", position: 0)
        let schedule = TodaySchedule(now: .now, assignments: [other, pinned], steps: [step], sessions: [])
        let target = FocusTarget.work(for: other, step: step)
        XCTAssertEqual(schedule.nextAction?.assignment.id, pinned.id)
        let choice = try XCTUnwrap(schedule.action(for: target))
        XCTAssertEqual(choice.step?.id, step.id)
        XCTAssertEqual(schedule.remainingWork(excluding: choice.assignment.id).map(\.id), [pinned.id])
        XCTAssertTrue(pinned.isPinned)
        XCTAssertTrue(other.isHighPriority)
        step.completedAt = .now
        XCTAssertNil(schedule.action(for: target))
        pinned.isPinned = false
        let ready = try XCTUnwrap(schedule.nextAction)
        XCTAssertTrue(schedule.isReadyToSubmit(ready))
        XCTAssertNil(other.completedAt)
        other.completedAt = .now
        XCTAssertEqual(schedule.nextAction?.assignment.id, pinned.id)
    }

    @MainActor
    func testCampusArtHasBothAppearances() async throws {
        let light = try XCTUnwrap(UIImage(named: "DaybookCampus", in: Bundle.main, compatibleWith: UITraitCollection(userInterfaceStyle: .light)))
        let dark = try XCTUnwrap(UIImage(named: "DaybookCampus", in: Bundle.main, compatibleWith: UITraitCollection(userInterfaceStyle: .dark)))
        XCTAssertEqual(light.size, dark.size)
        XCTAssertNotEqual(light.pngData(), dark.pngData())
    }

    @MainActor
    func testAddingPriorityPreservesPinnedAssignmentAndFocusLog() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Daybook.store")
        func open(_ model: any PersistentModel.Type) throws -> ModelContainer {
            let schema = Schema([SchoolTerm.self, Course.self, ClassMeeting.self, MeetingException.self,
                                 model, AssignmentStep.self, WorkSession.self, FocusSessionRecord.self])
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        }
        let id = try autoreleasepool {
            let store = try open(BeforeDaybook.Assignment.self)
            let task = BeforeDaybook.Assignment(title: "Lab", isPinned: true)
            store.mainContext.insert(task)
            store.mainContext.insert(FocusSessionRecord(
                id: UUID(), startedAt: .now.addingTimeInterval(-900), endedAt: .now,
                activeSeconds: 900, assignmentID: task.id
            ))
            try store.mainContext.save()
            return task.id
        }
        let store = try open(Assignment.self)
        let task = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<Assignment>()).first)
        XCTAssertEqual(task.id, id)
        XCTAssertEqual(task.title, "Lab")
        XCTAssertTrue(task.isPinned)
        XCTAssertFalse(task.isHighPriority)
        let log = try XCTUnwrap(store.mainContext.fetch(FetchDescriptor<FocusSessionRecord>()).first)
        XCTAssertEqual(log.assignmentID, id)
        XCTAssertEqual(log.activeSeconds, 900)
    }
}

// Preserve the actual pre-redesign entity shape so the migration test opens a previous store.
enum BeforeDaybook {
    @Model
    final class Assignment {
        var id: UUID = UUID()
        var title: String
        var courseID: UUID?
        var dueDate: Date?
        var dueHasTime: Bool
        var notes: String
        var sourceURL: String
        var createdAt: Date = Date.now
        var completedAt: Date? = nil
        var isPinned: Bool = false
        var pinnedStepID: UUID? = nil

        init(title: String, isPinned: Bool) {
            self.title = title
            self.isPinned = isPinned
            dueHasTime = false
            notes = ""
            sourceURL = ""
        }
    }
}
