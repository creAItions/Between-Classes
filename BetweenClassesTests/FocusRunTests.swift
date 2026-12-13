import Foundation
import XCTest
@testable import BetweenClasses

final class FocusRunTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    func testTimerRingTracksCurrentPhaseWithNoProgressForUntimedWork() {
        var run = makeRun(duration: 120)
        XCTAssertEqual(run.progress(at: start), 0)
        run.pause(at: start.addingTimeInterval(30))
        XCTAssertEqual(run.progress(at: start.addingTimeInterval(300)), 0.25)
        run.beginPhase(.breakTime, duration: 60, at: start.addingTimeInterval(310))
        XCTAssertEqual(run.progress(at: start.addingTimeInterval(310)), 0)
        XCTAssertEqual(run.progress(at: start.addingTimeInterval(390)), 1)
        run.beginPhase(.work, duration: nil, at: start.addingTimeInterval(400))
        XCTAssertNil(run.progress(at: start.addingTimeInterval(401)))
    }

    func testChooserOffersOnlyOpenWorkWithoutRepinningTheSelection() {
        let assignment = Assignment(title: "Essay")
        let first = AssignmentStep(assignmentID: assignment.id, title: "Topic", position: 0)
        let second = AssignmentStep(assignmentID: assignment.id, title: "Sources", position: 1, estimatedMinutes: 15)
        let done = AssignmentStep(assignmentID: assignment.id, title: "Read", position: 2)
        done.completedAt = start
        let unrelated = AssignmentStep(assignmentID: UUID(), title: "Other work", position: 0)
        assignment.isPinned = true
        assignment.isHighPriority = true
        assignment.pinnedStepID = second.id
        let choices = FocusTarget.choices(for: assignment, steps: [done, first, second, unrelated])
        XCTAssertEqual(choices.map(\.title), ["Sources", "Topic", "Essay"])
        XCTAssertEqual(choices.first?.suggestedMinutes, 15)
        XCTAssertNil(choices.last?.stepID)
        XCTAssertTrue(assignment.isPinned)
        XCTAssertTrue(assignment.isHighPriority)
        XCTAssertEqual(assignment.pinnedStepID, second.id)
        assignment.completedAt = start
        XCTAssertTrue(FocusTarget.choices(for: assignment, steps: [second]).isEmpty)
    }

    @MainActor
    func testSwitchingTasksKeepsTheActiveRunUntilReview() async throws {
        let domain = "FocusSwitchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(false, forKey: "liveFocusActivity")
        var original = makeRun(duration: 600)
        original.initializeHistory(at: start)
        try defaults.set(JSONEncoder().encode(original), forKey: "activeFocusSession")
        let controller = FocusController(defaults: defaults)
        let other = FocusTarget.work(for: Assignment(title: "New topic"))
        controller.open(other)
        XCTAssertEqual(controller.replacement, other)
        XCTAssertEqual(controller.run, original)
        controller.dismissReplacement()
        XCTAssertEqual(controller.run, original)
        let review = try XCTUnwrap(controller.freezeForRecap(
            finishing: false, nextTarget: other, at: start.addingTimeInterval(120)
        ))
        XCTAssertEqual(review.activeSeconds, 120)
        controller.closeReviewedRun(review)
        controller.advanceAfterRecap(to: review.nextTarget)
        XCTAssertNil(controller.run)
        XCTAssertEqual(controller.target, other)
        XCTAssertNil(controller.replacement)
        XCTAssertTrue(controller.isPresented)
        XCTAssertNil(defaults.data(forKey: "activeFocusSession"))
    }

    func testPausedCountdownRestoresFromDiskAndResumesAtSameRemainingTime() throws {
        var run = makeRun(duration: 600)
        run.pause(at: start.addingTimeInterval(120))
        let saved = try JSONEncoder().encode(run)
        var restored = try JSONDecoder().decode(FocusRun.self, from: saved)
        let reopened = start.addingTimeInterval(900)

        XCTAssertEqual(restored.seconds(at: reopened), 480)
        XCTAssertNil(restored.endsAt)
        restored.runningSince = reopened
        XCTAssertEqual(restored.endsAt, reopened.addingTimeInterval(480))
        XCTAssertEqual(restored.seconds(at: reopened.addingTimeInterval(481)), 0)
        XCTAssertTrue(restored.hasEnded(at: reopened.addingTimeInterval(481)))
    }

    func testUntimedRunKeepsElapsedTimeAcrossPause() {
        var run = makeRun(duration: nil)
        run.pause(at: start.addingTimeInterval(25))
        run.runningSince = start.addingTimeInterval(100)

        XCTAssertEqual(run.seconds(at: start.addingTimeInterval(110)), 35)
        XCTAssertFalse(run.hasEnded(at: start.addingTimeInterval(110)))
        XCTAssertNil(run.endsAt)
    }

    func testHistoryAccumulatesOnlyWorkAcrossPhasesAndRestore() throws {
        var run = makeRun(duration: 120)
        run.initializeHistory(at: start)
        let sessionID = try XCTUnwrap(run.history?.id)

        run.pause(at: start.addingTimeInterval(45))
        run.runningSince = start.addingTimeInterval(180)
        run.beginPhase(.breakTime, duration: 60, at: start.addingTimeInterval(310))
        XCTAssertEqual(run.activeSeconds(at: start.addingTimeInterval(335)), 120)

        run.beginPhase(.work, duration: nil, at: start.addingTimeInterval(370))
        run.pause(at: start.addingTimeInterval(385))
        let data = try JSONEncoder().encode(run)
        var restored = try JSONDecoder().decode(FocusRun.self, from: data)
        XCTAssertEqual(restored.history?.id, sessionID)
        XCTAssertEqual(restored.history?.startedAt, start)
        XCTAssertEqual(restored.activeSeconds(at: start.addingTimeInterval(500)), 135)

        restored.runningSince = start.addingTimeInterval(500)
        XCTAssertEqual(restored.activeSeconds(at: start.addingTimeInterval(512)), 147)
    }

    func testLegacyTimerCanStartHistoryWithItsSavedElapsedTime() throws {
        var legacy = makeRun(duration: nil)
        legacy.pause(at: start.addingTimeInterval(25))
        let data = try JSONEncoder().encode(legacy)
        var restored = try JSONDecoder().decode(FocusRun.self, from: data)
        XCTAssertNil(restored.history)

        let now = start.addingTimeInterval(480)
        restored.initializeHistory(at: now)
        let sessionID = try XCTUnwrap(restored.history?.id)
        restored.initializeHistory(at: now.addingTimeInterval(5))
        XCTAssertEqual(restored.history?.id, sessionID)
        XCTAssertEqual(restored.activeSeconds(at: now), 25)
    }

    private func makeRun(duration: TimeInterval?) -> FocusRun {
        FocusRun(
            target: FocusTarget(
                assignmentID: UUID(), stepID: nil, workSessionID: nil,
                title: "Lab questions", assignmentTitle: "Lab questions", suggestedMinutes: 10
            ),
            phase: .work, duration: duration, runningSince: start
        )
    }
}
