import Foundation
import SwiftData

@Model
final class FocusSessionRecord {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var endedAt: Date
    var activeSeconds: Int
    var courseID: UUID?
    var courseName: String?
    var courseTintKey: String?
    var assignmentID: UUID?
    var assignmentTitle: String?
    var stepID: UUID?
    var stepTitle: String?
    var finishedStep: Bool
    var restartNote: String

    init(
        id: UUID,
        startedAt: Date,
        endedAt: Date,
        activeSeconds: Int,
        courseID: UUID? = nil,
        courseName: String? = nil,
        courseTintKey: String? = nil,
        assignmentID: UUID? = nil,
        assignmentTitle: String? = nil,
        stepID: UUID? = nil,
        stepTitle: String? = nil,
        finishedStep: Bool = false,
        restartNote: String = ""
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.activeSeconds = activeSeconds
        self.courseID = courseID
        self.courseName = courseName
        self.courseTintKey = courseTintKey
        self.assignmentID = assignmentID
        self.assignmentTitle = assignmentTitle
        self.stepID = stepID
        self.stepTitle = stepTitle
        self.finishedStep = finishedStep
        self.restartNote = restartNote
    }
}
