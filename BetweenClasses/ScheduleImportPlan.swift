import Foundation
import SwiftData

/// A preview contains only draft values. SwiftData objects are created once, at confirmation.
struct ScheduleImportPlan {
    struct InvalidInput: LocalizedError {
        let errorDescription: String?
    }

    private struct CourseKey: Hashable {
        let name: String
        let section: String

        init(_ name: String, _ section: String) {
            self.name = name.filter { !$0.isWhitespace }.lowercased()
            self.section = section.filter { !$0.isWhitespace }.lowercased()
        }
    }

    private struct Addition {
        let row: ScannedMeeting
        let course: CourseKey
        let existingID: UUID?
        let weekday: Int
        let start: Int
        let end: Int
    }

    private var termID: UUID?
    private var additions: [Addition] = []
    private(set) var duplicateCount = 0
    private(set) var conflicts: Set<UUID> = []
    private(set) var errorMessage: String?

    var newCourseCount: Int { Set(additions.filter { $0.existingID == nil }.map(\.course)).count }
    var meetingCount: Int { additions.count }

    init(rows: [ScannedMeeting], term: ImportTerm, courses: [Course], meetings: [ClassMeeting],
         terms: [SchoolTerm]? = nil, calendar: Calendar = .current) {
        let first = calendar.startOfDay(for: term.start)
        let last = term.end.map { calendar.startOfDay(for: $0) }
        if let last, last < first {
            errorMessage = "Choose an end date on or after the start date."
            return
        }
        let selected = rows.filter(\.isIncluded)
        guard !selected.isEmpty else {
            errorMessage = "Select at least one meeting."
            return
        }
        guard selected.allSatisfy(\.isReady) else {
            errorMessage = "Review the flagged meetings or leave them out."
            return
        }

        termID = term.existingID
        let name = term.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let terms {
            let matches = terms.filter { saved in
                if let id = term.existingID { return saved.id == id }
                return !name.isEmpty && saved.name.caseInsensitiveCompare(name) == .orderedSame
                    && calendar.startOfDay(for: saved.startDate) == first
                    && saved.endDate.map { calendar.startOfDay(for: $0) } == last
            }
            guard matches.count <= 1, term.existingID == nil || !matches.isEmpty else {
                errorMessage = "Choose the term again before importing."
                return
            }
            termID = matches.first?.id
        }

        let existing = Dictionary(grouping: courses.filter { $0.termID == termID }) {
            CourseKey($0.name, $0.section)
        }
        for row in selected {
            guard let start = row.startMinute, let end = row.endMinute else { continue }
            let key = CourseKey(row.courseName, row.section)
            let matches = existing[key] ?? []
            guard matches.count <= 1 else {
                errorMessage = "Several courses match \(row.courseName). Give each a distinct section."
                return
            }
            let id = matches.first?.id
            for day in row.weekdays.sorted() {
                if let last, Self.nextDay(day, from: first, calendar: calendar) > last {
                    errorMessage = "The selected dates miss a meeting day for \(row.courseName). Check the dates or days."
                    return
                }
                let overlaps = meetings.filter {
                    Self.overlaps($0, day: day, start: start, end: end, first: first, last: last, calendar: calendar)
                }
                let pending = additions.filter { $0.weekday == day && $0.start < end && start < $0.end }
                // Keep a student's existing room, meeting label and exceptions when they scan again.
                let matching = overlaps.filter {
                    $0.courseID == id && $0.weekday == day && $0.intervalWeeks == 1
                        && $0.startMinute == start && $0.endMinute == end
                }
                if matching.contains(where: { Self.covers($0, first: first, last: last, calendar: calendar) })
                    || pending.contains(where: { $0.course == key && $0.start == start && $0.end == end }) {
                    duplicateCount += 1
                    continue
                }
                if !matching.isEmpty {
                    conflicts.insert(row.id)
                    errorMessage = "Part of this date range is already saved for \(row.courseName). Edit the dates or leave this row out."
                    return
                }
                if !overlaps.isEmpty || !pending.isEmpty {
                    conflicts.insert(row.id)
                    conflicts.formUnion(pending.map { $0.row.id })
                }
                additions.append(Addition(row: row, course: key, existingID: id, weekday: day, start: start, end: end))
            }
        }
    }

    private static func nextDay(_ weekday: Int, from day: Date, calendar: Calendar) -> Date {
        let offset = (weekday - calendar.component(.weekday, from: day) + 7) % 7
        return calendar.date(byAdding: .day, value: offset, to: day) ?? .distantFuture
    }

    private static func covers(_ meeting: ClassMeeting, first: Date, last: Date?, calendar: Calendar) -> Bool {
        let day = meeting.weekday
        guard calendar.startOfDay(for: meeting.firstDate) <= nextDay(day, from: first, calendar: calendar) else {
            return false
        }
        guard let until = meeting.lastDate else { return true }
        guard let last else { return false }
        let offset = (calendar.component(.weekday, from: last) - day + 7) % 7
        guard let finalMeeting = calendar.date(byAdding: .day, value: -offset, to: last) else { return false }
        return calendar.startOfDay(for: until) >= finalMeeting
    }

    private static func overlaps(_ meeting: ClassMeeting, day: Int, start: Int, end: Int,
                                 first: Date, last: Date?, calendar: Calendar) -> Bool {
        let overnight = meeting.endMinute < meeting.startMinute
        let carry = overnight && meeting.weekday % 7 + 1 == day && start < meeting.endMinute
        let sameDay = meeting.weekday == day && meeting.startMinute < end && (overnight || start < meeting.endMinute)
        guard sameDay || carry else { return false }

        // Find the first common weekday arithmetically, including alternating weeks and overnight spillover.
        let origin = calendar.startOfDay(for: meeting.firstDate)
        let from = carry ? calendar.date(byAdding: .day, value: -1, to: first) ?? first : first
        var date = nextDay(meeting.weekday, from: max(origin, from), calendar: calendar)
        if meeting.intervalWeeks > 1 {
            let weeks = (calendar.dateComponents([.day], from: origin, to: date).day ?? 0) / 7
            let remainder = weeks % meeting.intervalWeeks
            if remainder > 0 {
                guard let next = calendar.date(byAdding: .weekOfYear, value: meeting.intervalWeeks - remainder, to: date)
                else { return false }
                date = next
            }
        }
        if let until = meeting.lastDate, date > calendar.startOfDay(for: until) { return false }
        if let last { return carry ? date < last : date <= last }
        return true
    }

    @MainActor
    static func save(rows: [ScannedMeeting], term: ImportTerm, in container: ModelContainer) throws -> Self {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let calendar = Calendar.current
        let plan = try Self(rows: rows, term: term, courses: context.fetch(FetchDescriptor<Course>()),
                            meetings: context.fetch(FetchDescriptor<ClassMeeting>()),
                            terms: context.fetch(FetchDescriptor<SchoolTerm>()), calendar: calendar)
        if let message = plan.errorMessage { throw InvalidInput(errorDescription: message) }
        guard plan.meetingCount > 0 else { return plan }

        let first = calendar.startOfDay(for: term.start)
        let last = term.end.map { calendar.startOfDay(for: $0) }
        var termID = plan.termID
        let name = term.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if termID == nil && !name.isEmpty {
            let newTerm = SchoolTerm(name: name, startDate: first, endDate: last)
            context.insert(newTerm)
            termID = newTerm.id
        }
        var created: [CourseKey: UUID] = [:]
        for item in plan.additions {
            let row = item.row
            let courseID: UUID
            if let id = item.existingID ?? created[item.course] {
                courseID = id
            } else {
                let style = appearance(for: item.course.name)
                let course = Course(name: row.courseName.trimmingCharacters(in: .whitespacesAndNewlines),
                                    termID: termID, section: row.section.trimmingCharacters(in: .whitespacesAndNewlines),
                                    tintKey: style.tint, icon: style.icon)
                context.insert(course)
                courseID = course.id
                created[item.course] = courseID
            }
            let label = row.meetingName.trimmingCharacters(in: .whitespacesAndNewlines)
            context.insert(ClassMeeting(courseID: courseID, name: label.isEmpty ? "Class" : label,
                                        weekday: item.weekday, startMinute: item.start, endMinute: item.end,
                                        location: row.location.trimmingCharacters(in: .whitespacesAndNewlines),
                                        firstDate: first, lastDate: last))
        }
        try context.save()
        return plan
    }

    private static func appearance(for name: String) -> (tint: String, icon: String) {
        switch name.prefix(while: { $0.isLetter }) {
        case "bio", "biol", "biology": return ("mint", "leaf")
        case "math", "mat", "calc", "calculus", "algebra": return ("orange", "sum")
        case "eng", "engl", "english", "literature": return ("lavender", "book")
        case "chem", "chemistry": return ("blue", "flask")
        case "phys", "physics": return ("navy", "atom")
        case "cs", "csc", "computerscience": return ("indigo", "terminal")
        case "hist", "history": return ("gold", "map")
        default: return ("teal", "book")
        }
    }
}
