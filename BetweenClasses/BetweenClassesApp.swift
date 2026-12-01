import SwiftData
import SwiftUI

@main
struct BetweenClassesApp: App {
    var body: some Scene {
        WindowGroup {
            PlannerScene()
        }
    }
}

private struct PlannerScene: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("liveFocusActivity") private var liveFocusActivity = true
    @StateObject private var focus = FocusController()
    @StateObject private var schoolConnections = SchoolConnections()
    @Environment(\.scenePhase) private var scenePhase
    @State private var container: ModelContainer?
    @State private var storageError: String?

    var body: some View {
        Group {
            if let container {
                PlannerRootView()
                    .modelContainer(container)
                    .environmentObject(focus)
                    .environmentObject(schoolConnections)
            } else if let storageError {
                ContentUnavailableView {
                    Label("Planner couldn’t open", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(storageError)
                } actions: {
                    Button("Try again", action: openPlanner)
                }
            } else {
                ProgressView("Opening planner")
                    .task { openPlanner() }
            }
        }
        .tint(PlannerStyle.accent)
        .preferredColorScheme(PlannerAppearance(rawValue: appearance)?.colorScheme)
        .onOpenURL { url in
            if GoogleClassroomConnection.handleOpenURL(url) { return }
            if url.scheme == "betweenclasses", url.host == "focus" { focus.showActive() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { focus.refreshActivity() }
        }
        .onChange(of: liveFocusActivity) { _, _ in focus.refreshActivity() }
    }

    private func openPlanner() {
        do {
            container = try ModelContainer(
                for: SchoolTerm.self, Course.self, ClassMeeting.self, MeetingException.self,
                Assignment.self, AssignmentStep.self, WorkSession.self
            )
            storageError = nil
        } catch {
            storageError = error.localizedDescription
        }
    }
}

private struct PlannerRootView: View {
    @EnvironmentObject private var focus: FocusController
    @State private var tab: Tab = .today

    private enum Tab: Hashable {
        case today, schedule, assignments, courses
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { TodayView(onOpenCourses: { tab = .courses }) }
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)

            NavigationStack { ScheduleView() }
                .tabItem { Label("Schedule", systemImage: "calendar") }
                .tag(Tab.schedule)

            NavigationStack { AssignmentsView() }
                .tabItem { Label("Assignments", systemImage: "checklist") }
                .tag(Tab.assignments)

            NavigationStack { CoursesView() }
                .tabItem { Label("Courses", systemImage: "books.vertical") }
                .tag(Tab.courses)
        }
        .fullScreenCover(isPresented: $focus.isPresented) {
            FocusView()
                .environmentObject(focus)
        }
    }
}
