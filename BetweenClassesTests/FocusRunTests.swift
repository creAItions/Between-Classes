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
