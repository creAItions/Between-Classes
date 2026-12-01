import Foundation
import SwiftData

@Model
final class SchoolTerm {
    var id: UUID = UUID()
    var name: String
    var startDate: Date
    var endDate: Date?

    init(name: String, startDate: Date = .now, endDate: Date? = nil) {
        self.name = name
        self.startDate = startDate
        self.endDate = endDate
    }
}

@Model
final class Course {
    var id: UUID = UUID()
    var name: String
    var termID: UUID?
    var section: String
    var tintKey: String
    var icon: String
    var notes: String
    var schoolSourceKey: String?

    init(
        name: String,
        termID: UUID? = nil,
        section: String = "",
        tintKey: String = "teal",
        icon: String = "book",
        notes: String = ""
    ) {
        self.name = name
        self.termID = termID
        self.section = section
        self.tintKey = tintKey
        self.icon = icon
        self.notes = notes
    }
}

@Model
final class ClassMeeting {
    var id: UUID = UUID()
    var courseID: UUID
    var name: String
    var weekday: Int
    var startMinute: Int
    var endMinute: Int
    var location: String
    var firstDate: Date
    var lastDate: Date?
    var intervalWeeks: Int
    var iconOverride: String?

    init(
        courseID: UUID,
        name: String,
        weekday: Int,
        startMinute: Int,
        endMinute: Int,
        location: String = "",
        firstDate: Date,
        lastDate: Date? = nil,
        intervalWeeks: Int = 1,
        iconOverride: String? = nil
    ) {
        self.courseID = courseID
        self.name = name
        self.weekday = weekday
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.location = location
        self.firstDate = firstDate
        self.lastDate = lastDate
        self.intervalWeeks = intervalWeeks
        self.iconOverride = iconOverride
    }
}

@Model
final class MeetingException {
    var id: UUID = UUID()
    var meetingID: UUID
    var originalDate: Date
    var replacementStart: Date?
    var replacementEnd: Date?
    var replacementLocation: String?

    init(
        meetingID: UUID,
        originalDate: Date,
        replacementStart: Date? = nil,
        replacementEnd: Date? = nil,
        replacementLocation: String? = nil
    ) {
        self.meetingID = meetingID
        self.originalDate = originalDate
        self.replacementStart = replacementStart
        self.replacementEnd = replacementEnd
        self.replacementLocation = replacementLocation
    }
}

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
    var schoolSourceKey: String?
    var schoolImportSnapshot: Data?
    var schoolDueDay: Int?

    init(
        title: String,
        courseID: UUID? = nil,
        dueDate: Date? = nil,
        dueHasTime: Bool = false,
        notes: String = "",
        sourceURL: String = ""
    ) {
        self.title = title
        self.courseID = courseID
        self.dueDate = dueDate
        self.dueHasTime = dueHasTime
        self.notes = notes
        self.sourceURL = sourceURL
    }

    func dueDate(in calendar: Calendar = .current) -> Date? {
        if let schoolDueDay { return SchoolDay.date(for: schoolDueDay, in: calendar.timeZone) }
        return dueDate
    }

    var schoolProvider: SchoolProvider? {
        guard let prefix = schoolSourceKey?.split(separator: ".", maxSplits: 1).first else { return nil }
        return SchoolProvider(rawValue: String(prefix))
    }
}

@Model
final class AssignmentStep {
    var id: UUID = UUID()
    var assignmentID: UUID
    var title: String
    var position: Int
    var estimatedMinutes: Int
    var completedAt: Date? = nil

    init(assignmentID: UUID, title: String, position: Int, estimatedMinutes: Int = 10) {
        self.assignmentID = assignmentID
        self.title = title
        self.position = position
        self.estimatedMinutes = estimatedMinutes
    }
}

@Model
final class WorkSession {
    var id: UUID = UUID()
    var assignmentID: UUID
    var stepID: UUID?
    var scheduledAt: Date
    var durationMinutes: Int
    var completedAt: Date? = nil

    init(assignmentID: UUID, stepID: UUID? = nil, scheduledAt: Date, durationMinutes: Int) {
        self.assignmentID = assignmentID
        self.stepID = stepID
        self.scheduledAt = scheduledAt
        self.durationMinutes = durationMinutes
    }
}

extension WorkSession {
    var endsAt: Date { scheduledAt.addingTimeInterval(TimeInterval(durationMinutes) * 60) }

    func isPending(for assignment: Assignment, step: AssignmentStep?) -> Bool {
        guard completedAt == nil, assignment.id == assignmentID, assignment.completedAt == nil else {
            return false
        }
        if let stepID {
            return step?.id == stepID && step?.assignmentID == assignmentID && step?.completedAt == nil
        }
        return true
    }
}
