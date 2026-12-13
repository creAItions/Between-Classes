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
    @AppStorage(PlannerTypeface.storageKey) private var typeface = PlannerTypeface.original.rawValue
    @StateObject private var focus = FocusController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var container: ModelContainer?
    @State private var storageError: String?

    var body: some View {
        Group {
            if let container {
                PlannerRootView()
                    .modelContainer(container)
                    .environmentObject(focus)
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
        .environment(\.plannerTypeface, PlannerTypeface(storedValue: typeface))
        .preferredColorScheme(PlannerAppearance(rawValue: appearance)?.colorScheme)
        .onOpenURL { url in
            if url.scheme == "betweenclasses", url.host == "focus" { focus.showActive() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { focus.refreshActivity() }
        }
        .onChange(of: liveFocusActivity) { _, _ in focus.refreshActivity() }
    }

    private func openPlanner() {
        do {
            let planner = try ModelContainer(
                for: SchoolTerm.self, Course.self, ClassMeeting.self, MeetingException.self,
                Assignment.self, AssignmentStep.self, WorkSession.self, FocusSessionRecord.self
            )
            focus.discardAlreadyLoggedRun(in: planner.mainContext)
            container = planner
            storageError = nil
        } catch {
            storageError = error.localizedDescription
        }
    }
}

struct PlannerRootView: View {
    @EnvironmentObject private var focus: FocusController
    @State private var tab: Tab
    @State private var assignmentListID = UUID()

    init(initialTab: Tab = .today) {
        _tab = State(initialValue: initialTab)
    }

    enum Tab: Hashable {
        case today, schedule, assignments, courses
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                TodayView(onOpenCourses: { tab = .courses }, onOpenAssignments: {
                    // "View all" should not land inside a previous filter or detail.
                    assignmentListID = UUID()
                    tab = .assignments
                })
            }
                .plannerTab()
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)

            NavigationStack { ScheduleView() }
                .plannerTab()
                .tabItem { Label("Schedule", systemImage: "calendar") }
                .tag(Tab.schedule)

            NavigationStack { AssignmentsView() }
                .id(assignmentListID)
                .plannerTab()
                .tabItem { Label("Assignments", systemImage: "checklist") }
                .tag(Tab.assignments)

            NavigationStack { CoursesView() }
                .plannerTab()
                .tabItem { Label("Courses", systemImage: "books.vertical") }
                .tag(Tab.courses)
        }
        .fullScreenCover(isPresented: $focus.isPresented) {
            FocusView()
                .plannerFont()
                .environmentObject(focus)
        }
    }
}

private extension View {
    func plannerTab() -> some View {
        plannerFont()
            .safeAreaInset(edge: .bottom, spacing: 0) { MinimizedFocusBar() }
            .toolbarBackground(PlannerStyle.background, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
    }
}

private struct MinimizedFocusBar: View {
    @EnvironmentObject private var focus: FocusController

    var body: some View {
        if let run = focus.run {
            Button(action: focus.showActive) {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let seconds = run.seconds(at: timeline.date)
                    HStack(spacing: 10) {
                        Image(systemName: "timer")
                        Text(state(run, at: timeline.date))
                            .plannerFont(.subheadline, weight: .semibold)
                        Text(verbatim: String(format: "%d:%02d", seconds / 60, seconds % 60))
                            .monospacedDigit()
                            .fixedSize()
                            .accessibilityLabel(Text(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))))
                        Image(systemName: "chevron.up")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(PlannerStyle.accent)
                    .background(PlannerStyle.surface)
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Return to your focus session")
            .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private func state(_ run: FocusRun, at date: Date) -> String {
        if run.hasEnded(at: date) { return run.phase == .breakTime ? "Break over" : "Time’s up" }
        if run.runningSince == nil { return "Paused" }
        return run.phase == .breakTime ? "Break" : "Focusing"
    }
}
