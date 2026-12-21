import SwiftData
import SwiftUI
import XCTest
@testable import BetweenClasses

/// Simulator review images are rendered with synthetic data in an isolated store.
final class PlannerRenderingTests: XCTestCase {
    @MainActor
    func testPlannerScreens() async throws {
        let schema = Schema([SchoolTerm.self, Course.self, ClassMeeting.self, MeetingException.self,
                             Assignment.self, AssignmentStep.self, WorkSession.self, FocusSessionRecord.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = container.mainContext
        let calendar = Calendar.current
        let now = Date.now
        let start = now.addingTimeInterval(34 * 60)
        let minute = calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
        let bio = Course(name: "Biology", tintKey: "mint", icon: "leaf")
        let lit = Course(name: "English Lit", tintKey: "lavender", icon: "book")
        let math = Course(name: "Calculus", tintKey: "orange", icon: "sum")
        for course in [bio, lit, math] { context.insert(course) }
        context.insert(ClassMeeting(
            courseID: bio.id, name: "Biology", weekday: calendar.component(.weekday, from: start),
            startMinute: minute, endMinute: (minute + 50) % 1440, location: "Science Hall · 204", firstDate: start
        ))
        // Keep a class on the current day even if the next one falls after midnight.
        if !calendar.isDate(start, inSameDayAs: now) {
            context.insert(ClassMeeting(
                courseID: math.id, name: "Calculus", weekday: calendar.component(.weekday, from: now),
                startMinute: 750, endMinute: 800, location: "West Hall · 310", firstDate: now
            ))
        }
        let essay = Assignment(title: "Essay outline", courseID: lit.id, dueDate: now.addingTimeInterval(3 * 3600), dueHasTime: true)
        essay.isHighPriority = true
        let thesis = AssignmentStep(assignmentID: essay.id, title: "Draft a thesis", position: 0)
        context.insert(essay)
        context.insert(thesis)
        context.insert(Assignment(title: "Lab report", courseID: bio.id, dueDate: now.addingTimeInterval(5 * 3600), dueHasTime: true))
        context.insert(Assignment(title: "Problem set 4", courseID: math.id, dueDate: calendar.date(byAdding: .day, value: 1, to: now)))
        let record = FocusSessionRecord(
            id: UUID(), startedAt: now.addingTimeInterval(-1500), endedAt: now,
            activeSeconds: 1500, courseID: bio.id, courseName: bio.name,
            assignmentTitle: "Cell diagrams", stepTitle: "Label the nucleus", finishedStep: true
        )
        context.insert(record)
        try context.save()
        let domain = "PlannerRenderingTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults.set(false, forKey: "liveFocusActivity")
        defer { defaults.removePersistentDomain(forName: domain) }
        let focus = FocusController(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }

        func capture<V: View>(_ content: V, name: String, dark: Bool = false) async throws {
            window.overrideUserInterfaceStyle = dark ? .dark : .light
            let screen = content.tint(PlannerStyle.accent).modelContainer(container).environmentObject(focus)
            window.rootViewController = UIHostingController(rootView: screen)
            window.makeKeyAndVisible()
            try await Task.sleep(nanoseconds: 350_000_000)
            window.layoutIfNeeded()
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            XCTAssertGreaterThan(image.size.width, 300)
            let attachment = XCTAttachment(image: image, quality: .original)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        try await capture(PlannerRootView(), name: "Today")
        try await capture(PlannerRootView(), name: "Today-Dark", dark: true)
        try await capture(PlannerRootView(initialTab: .schedule), name: "Schedule")
        try await capture(PlannerRootView(initialTab: .assignments), name: "Assignments")
        try await capture(PlannerRootView(initialTab: .courses), name: "Courses")
        try await capture(NavigationStack { AssignmentDetailView(assignment: essay) }, name: "Assignment-detail")
        try await capture(NavigationStack { CourseDetailView(course: bio) }, name: "Course-detail")
        try await capture(NavigationStack { FocusWeekDetail(completedDates: [], courses: [bio, lit, math]) }, name: "Recap")
        try await capture(NavigationStack { FocusHistoryView() }, name: "History")
        try await capture(NavigationStack { FocusSharePreview(record: record) }, name: "Share-card", dark: true)
        try await capture(PlannerRootView(initialTab: .assignments).dynamicTypeSize(.accessibility1), name: "Assignments-Large")
        try await capture(ScheduleImportView(), name: "Import")
        let example = try await ScheduleImportTests.example()
        let review = NavigationStack {
            ScheduleImportReview(draft: example, restart: {}, close: {})
        }
        try await capture(review, name: "Import-Review")
        try await capture(review, name: "Import-Dark", dark: true)
        if let row = example.rows.first {
            try await capture(ImportRowEditor(row: row, previews: example.previews, confirm: { _ in }), name: "Import-Edit")
        }
        focus.open(assignment: essay, step: thesis)
        focus.isPresented = false
        try await capture(FocusView(), name: "Focus")
        focus.start(minutes: 15)
        focus.togglePause()
        try await capture(FocusView(), name: "Timer", dark: true)
        focus.end()
    }
}
