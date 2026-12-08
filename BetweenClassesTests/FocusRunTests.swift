import Foundation
import XCTest
@testable import BetweenClasses

final class FocusRunTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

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
