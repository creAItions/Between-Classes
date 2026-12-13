import Foundation

struct ClassOccurrence: Identifiable {
    let meeting: ClassMeeting
    let originalDate: Date
    let startsAt: Date
    let endsAt: Date
    let location: String

    var id: String { "\(meeting.id.uuidString):\(originalDate.timeIntervalSinceReferenceDate)" }
}

enum DeadlineStatus: String {
    case overdue = "Overdue"
    case dueToday = "Due today"
    case dueTomorrow = "Due tomorrow"
    case upcoming = "Upcoming"
    case undated = "No due date"
    case completed = "Completed"
}

enum PlannerCalendar {
    private struct MeetingDay: Hashable {
        let meetingID: UUID
        let day: Date
    }

    static func occurrences(
        on date: Date,
        meetings: [ClassMeeting],
        exceptions: [MeetingException],
        calendar: Calendar = .current
    ) -> [ClassOccurrence] {
        let day = calendar.startOfDay(for: date)
        let meetingsByID = Dictionary(meetings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var exceptionsByDay: [MeetingDay: MeetingException] = [:]

        for exception in exceptions {
            guard let meeting = meetingsByID[exception.meetingID] else { continue }
            let originalDay = calendar.startOfDay(for: exception.originalDate)
            guard repeats(meeting, on: originalDay, calendar: calendar) else { continue }
            exceptionsByDay[MeetingDay(meetingID: meeting.id, day: originalDay)] = exception
        }

        var occurrences = meetingsByID.values.compactMap { meeting -> ClassOccurrence? in
            let key = MeetingDay(meetingID: meeting.id, day: day)
            guard exceptionsByDay[key] == nil, repeats(meeting, on: day, calendar: calendar) else { return nil }
            return regularOccurrence(for: meeting, on: day, calendar: calendar)
        }

        for (key, exception) in exceptionsByDay {
            guard let meeting = meetingsByID[key.meetingID],
                let start = exception.replacementStart,
                let end = exception.replacementEnd,
                start < end,
                calendar.isDate(start, inSameDayAs: day)
            else { continue }

            occurrences.append(ClassOccurrence(
                meeting: meeting,
                originalDate: key.day,
                startsAt: start,
                endsAt: end,
                location: exception.replacementLocation ?? meeting.location
            ))
        }

        return occurrences.sorted { left, right in
            if left.startsAt != right.startsAt { return left.startsAt < right.startsAt }
            if left.endsAt != right.endsAt { return left.endsAt < right.endsAt }
            return left.id < right.id
        }
    }

    static func deadline(for assignment: Assignment, calendar: Calendar = .current) -> Date? {
        guard let dueDate = assignment.dueDate else { return nil }
        if assignment.dueHasTime { return dueDate }
        guard let nextDay = calendar.dateInterval(of: .day, for: dueDate)?.end else { return nil }
        return Date(timeIntervalSinceReferenceDate: nextDay.timeIntervalSinceReferenceDate.nextDown)
    }

    static func deadlineStatus(
        for assignment: Assignment,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> DeadlineStatus {
        if assignment.completedAt != nil { return .completed }
        guard let dueDate = assignment.dueDate, let deadline = deadline(for: assignment, calendar: calendar) else {
            return .undated
        }
        if now > deadline { return .overdue }
        if calendar.isDate(dueDate, inSameDayAs: now) { return .dueToday }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
            calendar.isDate(dueDate, inSameDayAs: tomorrow) {
            return .dueTomorrow
        }
        return .upcoming
    }

    private static func repeats(_ meeting: ClassMeeting, on day: Date, calendar: Calendar) -> Bool {
        guard (1...7).contains(meeting.weekday), calendar.component(.weekday, from: day) == meeting.weekday else {
            return false
        }
        let firstDay = calendar.startOfDay(for: meeting.firstDate)
        guard let elapsedDays = calendar.dateComponents([.day], from: firstDay, to: day).day, elapsedDays >= 0 else {
            return false
        }
        if let lastDate = meeting.lastDate, day > calendar.startOfDay(for: lastDate) { return false }
        return (elapsedDays / 7).isMultiple(of: max(1, meeting.intervalWeeks))
    }

    private static func regularOccurrence(
        for meeting: ClassMeeting,
        on day: Date,
        calendar: Calendar
    ) -> ClassOccurrence? {
        let startMinute = meeting.startMinute
        let endMinute = meeting.endMinute
        guard (0..<1440).contains(startMinute), (0...1440).contains(endMinute), startMinute != endMinute,
            let start = wallTime(startMinute, on: day, calendar: calendar)
        else { return nil }

        let endDay: Date
        if endMinute <= startMinute || endMinute == 1440 {
            guard let nextDay = calendar.dateInterval(of: .day, for: day)?.end else { return nil }
            endDay = nextDay
        } else {
            endDay = day
        }
        guard let resolvedEnd = wallTime(endMinute % 1440, on: endDay, calendar: calendar) else { return nil }

        // A spring-forward gap can shift the start onto the scheduled end. Preserve the planned length then.
        let plannedMinutes = endMinute > startMinute ? endMinute - startMinute : endMinute + 1440 - startMinute
        let end = resolvedEnd > start ? resolvedEnd : start.addingTimeInterval(TimeInterval(plannedMinutes * 60))

        return ClassOccurrence(
            meeting: meeting,
            originalDate: day,
            startsAt: start,
            endsAt: end,
            location: meeting.location
        )
    }

    private static func wallTime(_ minutes: Int, on day: Date, calendar: Calendar) -> Date? {
        if minutes == 0 { return day }
        guard let date = calendar.nextDate(
            after: day.addingTimeInterval(-1),
            matching: DateComponents(hour: minutes / 60, minute: minutes % 60, second: 0),
            matchingPolicy: .nextTimePreservingSmallerComponents,
            repeatedTimePolicy: .first,
            direction: .forward
        ), calendar.isDate(date, inSameDayAs: day) else { return nil }
        return date
    }
}

extension PlannerCalendar {
    static func nextClass(
        after now: Date, meetings: [ClassMeeting], exceptions: [MeetingException],
        calendar: Calendar = .current
    ) -> ClassOccurrence? {
        guard !meetings.isEmpty else { return nil }
        // Cover one complete fortnight, including an alternating class later today.
        for offset in 0...14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let classes = occurrences(on: day, meetings: meetings, exceptions: exceptions, calendar: calendar)
            if let upcoming = classes.first(where: { $0.startsAt > now }) { return upcoming }
        }
        return nil
    }
}

/// Reserve five minutes to get to class. Shorter gaps still allow manual timer setup.
func suggestedFocusMinutes(before nextStart: Date?, now: Date) -> Int? {
    guard let nextStart else { return 15 }
    let freeSeconds = nextStart.timeIntervalSince(now) - 5 * 60
    return [15, 10, 5].first { Double($0 * 60) <= freeSeconds }
}
