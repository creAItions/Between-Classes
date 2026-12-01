import Foundation
import SwiftData

struct SchoolCourseImport {
    let course: SchoolCourse
    let assignments: [SchoolAssignment]
}

@MainActor
enum SchoolImporter {
    static func save(
        _ imports: [SchoolCourseImport],
        from provider: SchoolProvider,
        accountID: String,
        into context: ModelContext
    ) throws {
        guard !accountID.isEmpty, Set(imports.map(\.course.id)).count == imports.count else {
            throw SchoolConnectionError.invalidResponse
        }

        let courses = try context.fetch(FetchDescriptor<Course>())
        let storedCourses = Dictionary(courses.compactMap { course in
            course.schoolSourceKey.map { ($0, course) }
        }, uniquingKeysWith: { first, _ in first })
        let assignments = try context.fetch(FetchDescriptor<Assignment>())
        let storedAssignments = Dictionary(assignments.compactMap { assignment in
            assignment.schoolSourceKey.map { ($0, assignment) }
        }, uniquingKeysWith: { first, _ in first })

        do {
            for item in imports {
                guard !item.course.id.isEmpty, !item.course.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    Set(item.assignments.map(\.id)).count == item.assignments.count else {
                    throw SchoolConnectionError.invalidResponse
                }
                let courseKey = sourceKey(provider, accountID, item.course.id)
                let course: Course
                if let storedCourse = storedCourses[courseKey] {
                    course = storedCourse
                } else {
                    course = Course(name: item.course.name, section: item.course.section)
                    course.schoolSourceKey = courseKey
                    context.insert(course)
                }

                for work in item.assignments {
                    guard !work.id.isEmpty, !work.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw SchoolConnectionError.invalidResponse
                    }
                    if case let .day(year, month, day) = work.deadline,
                        SchoolDay.date(year: year, month: month, day: day, in: .gmt) == nil {
                        throw SchoolConnectionError.invalidResponse
                    }

                    let key = courseKey + "." + encode(work.id)
                    let assignment: Assignment
                    if let existing = storedAssignments[key] {
                        assignment = existing
                    } else {
                        assignment = Assignment(title: work.title, courseID: course.id)
                        assignment.schoolSourceKey = key
                        context.insert(assignment)
                    }
                    try apply(work, to: assignment)
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func apply(_ work: SchoolAssignment, to assignment: Assignment) throws {
        let previous = try assignment.schoolImportSnapshot.map { try JSONDecoder().decode(SchoolAssignment.self, from: $0) }
        if previous == nil || assignment.title == previous?.title {
            assignment.title = work.title
        }
        if previous == nil || assignment.sourceURL == schoolLink(previous?.sourceURL) {
            assignment.sourceURL = schoolLink(work.sourceURL)
        }
        if previous == nil || matches(previous?.deadline, assignment: assignment) {
            switch work.deadline {
            case let .instant(instant):
                assignment.dueDate = instant
                assignment.dueHasTime = true
                assignment.schoolDueDay = nil
            case let .day(year, month, day):
                assignment.dueDate = nil
                assignment.dueHasTime = false
                assignment.schoolDueDay = SchoolDay.key(year: year, month: month, day: day)
            case nil:
                assignment.dueDate = nil
                assignment.dueHasTime = false
                assignment.schoolDueDay = nil
            }
        }
        assignment.schoolImportSnapshot = try JSONEncoder().encode(work)
    }

    private static func matches(_ deadline: SchoolDeadline?, assignment: Assignment) -> Bool {
        switch deadline {
        case let .instant(instant):
            assignment.dueDate == instant && assignment.dueHasTime && assignment.schoolDueDay == nil
        case let .day(year, month, day):
            assignment.schoolDueDay == SchoolDay.key(year: year, month: month, day: day)
        case nil:
            assignment.dueDate == nil && assignment.schoolDueDay == nil
        }
    }

    private static func sourceKey(_ provider: SchoolProvider, _ accountID: String, _ courseID: String) -> String {
        [provider.rawValue, encode(accountID), encode(courseID)].joined(separator: ".")
    }

    private static func encode(_ identifier: String) -> String {
        Data(identifier.utf8).base64EncodedString()
    }

    private static func schoolLink(_ url: URL?) -> String {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
            url.user == nil, url.password == nil else { return "" }
        return url.absoluteString
    }
}

enum SchoolDay {
    static func key(year: Int, month: Int, day: Int) -> Int {
        year * 10_000 + month * 100 + day
    }

    static func date(for key: Int, in timeZone: TimeZone) -> Date? {
        date(year: key / 10_000, month: (key / 100) % 100, day: key % 100, in: timeZone)
    }

    static func date(year: Int, month: Int, day: Int, in timeZone: TimeZone) -> Date? {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = timeZone
        // Noon keeps date-only work on its civil day even when a time zone shifts at midnight.
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let date = gregorian.date(from: components) else { return nil }
        let resolved = gregorian.dateComponents([.year, .month, .day], from: date)
        return resolved.year == year && resolved.month == month && resolved.day == day ? date : nil
    }
}
