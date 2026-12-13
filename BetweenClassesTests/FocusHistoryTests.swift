import Foundation
import XCTest
@testable import BetweenClasses

final class FocusHistoryTests: XCTestCase {
    func testRecapUsesLocalWeekOfSessionEndAndDeduplicatesStudyDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.firstWeekday = 2

        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12)))
        let week = try XCTUnwrap(calendar.dateInterval(of: .weekOfYear, for: now))
        let monday = week.start
        let tuesday = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: monday))

        let records = [
            record(ending: monday.addingTimeInterval(-1), seconds: 900),
            record(ending: monday, seconds: 61),
            record(ending: monday.addingTimeInterval(3_600), seconds: 30),
            record(ending: tuesday, seconds: 10),
            record(ending: now.addingTimeInterval(1), seconds: 900),
            record(ending: week.end, seconds: 120),
        ]
        let completed = [monday, tuesday.addingTimeInterval(100), now]

        let recap = FocusWeekSummary(records: records, completedDates: completed, now: now, calendar: calendar)
        XCTAssertEqual(recap.seconds, 101)
        XCTAssertEqual(recap.focusDays, 2)
        XCTAssertEqual(recap.studyDays, 3)
        XCTAssertEqual(recap.dates.count, 7)
        XCTAssertEqual(recap.dates.first, monday)
        XCTAssertEqual(recap.loggedDays, Set([monday, tuesday]))

        let followingWeek = FocusWeekSummary(records: records, completedDates: completed, now: week.end, calendar: calendar)
        XCTAssertEqual(followingWeek.seconds, 120)
        XCTAssertEqual(followingWeek.focusDays, 1)
        XCTAssertEqual(followingWeek.studyDays, 1)
    }

    private func record(ending at: Date, seconds: Int) -> FocusSessionRecord {
        FocusSessionRecord(id: UUID(), startedAt: at.addingTimeInterval(-Double(seconds)), endedAt: at, activeSeconds: seconds)
    }
}
