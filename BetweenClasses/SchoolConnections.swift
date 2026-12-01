import Combine
import Foundation
import SwiftData

enum SchoolProvider: String, CaseIterable, Identifiable {
    case googleClassroom, jupiterEd

    var id: String { rawValue }

    var title: String {
        switch self {
        case .googleClassroom: "Google Classroom"
        case .jupiterEd: "Jupiter Ed"
        }
    }
}

struct SchoolAccount {
    let id: String
    let displayName: String?
}

struct SchoolCourse: Identifiable {
    let id: String
    let name: String
    let section: String
}

struct SchoolAssignment: Codable {
    let id: String
    let title: String
    let deadline: SchoolDeadline?
    let sourceURL: URL?
}

enum SchoolDeadline: Codable, Equatable {
    case instant(Date)
    case day(year: Int, month: Int, day: Int)
}

enum SchoolConnectionError: LocalizedError {
    case cancelled, signInRequired, accessDenied, unavailable, invalidResponse, requestFailed

    var errorDescription: String? {
        switch self {
        case .cancelled: "Sign-in was canceled."
        case .signInRequired: "Sign in again to refresh this connection."
        case .accessDenied: "This school account doesn’t allow the requested access. Check with your school."
        case .unavailable: "This connection hasn’t been set up for this build."
        case .invalidResponse: "The school service returned data this app couldn’t read. Try again later."
        case .requestFailed: "The school service couldn’t be reached. Try again in a moment."
        }
    }
}

@MainActor
protocol SchoolConnectionProvider {
    var kind: SchoolProvider { get }
    var unavailableReason: String? { get }
    func connect() async throws -> SchoolAccount
    func restore() async throws -> SchoolAccount?
    func courses() async throws -> [SchoolCourse]
    func assignments(for courseID: String) async throws -> [SchoolAssignment]
    func disconnect()
}

struct SchoolConnectionState {
    var unavailableReason: String?
    var account: SchoolAccount?
    var courses: [SchoolCourse] = []
    var hasLoadedCourses = false
    var selectedCourseIDs: Set<String> = []
    var lastImport: Date?
    var importedCount: Int?
    var isBusy = false
    var error: String?
    var requiresReconnect = false
}

@MainActor
final class SchoolConnections: ObservableObject {
    private struct Preferences: Codable {
        let accountID: String
        let selectedCourseIDs: Set<String>
        let lastImport: Date
    }

    @Published private(set) var states: [SchoolProvider: SchoolConnectionState] = [:]
    private let providers: [SchoolProvider: any SchoolConnectionProvider]
    private let defaults: UserDefaults
    private var restoredProviders: Set<SchoolProvider> = []

    convenience init() {
        self.init(providers: [GoogleClassroomConnection(), JupiterEdConnection()])
    }

    init(providers: [any SchoolConnectionProvider], defaults: UserDefaults = .standard) {
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { ($0.kind, $0) })
        self.defaults = defaults
    }

    func state(for kind: SchoolProvider) -> SchoolConnectionState {
        states[kind] ?? SchoolConnectionState(unavailableReason: providers[kind]?.unavailableReason)
    }

    func restore(_ kind: SchoolProvider) async {
        guard !restoredProviders.contains(kind) else { return }
        await perform(kind) { provider in
            self.restoredProviders.insert(kind)
            if let account = try await provider.restore() {
                self.setAccount(account, for: kind)
            } else if self.preferences(for: kind) != nil {
                self.update(kind) { $0.requiresReconnect = true }
            }
        }
    }

    func connect(_ kind: SchoolProvider) async {
        await perform(kind) { provider in
            let account = try await provider.connect()
            self.restoredProviders.insert(kind)
            self.setAccount(account, for: kind)
        }
    }

    func loadCourses(_ kind: SchoolProvider) async {
        guard state(for: kind).account != nil, !state(for: kind).requiresReconnect else { return }
        await perform(kind) { provider in
            let courses = try await provider.courses()
            guard Set(courses.map(\.id)).count == courses.count else {
                throw SchoolConnectionError.invalidResponse
            }
            self.update(kind) {
                $0.courses = courses.sorted {
                    let first = $0.name.localizedStandardCompare($1.name)
                    return first == .orderedSame ? $0.section.localizedStandardCompare($1.section) == .orderedAscending
                        : first == .orderedAscending
                }
                $0.hasLoadedCourses = true
                $0.selectedCourseIDs.formIntersection(courses.map(\.id))
            }
        }
    }

    func importCourses(_ kind: SchoolProvider, selected: Set<String>, into context: ModelContext) async {
        let connection = state(for: kind)
        let courses = connection.courses.filter { selected.contains($0.id) }
        guard let account = connection.account, !connection.requiresReconnect, !courses.isEmpty else { return }

        await perform(kind) { provider in
            // Fetch the full selection before writing so a failed page or course leaves the planner intact.
            var imports: [SchoolCourseImport] = []
            for course in courses {
                let assignments = try await provider.assignments(for: course.id)
                imports.append(SchoolCourseImport(course: course, assignments: assignments))
            }
            try Task.checkCancellation()
            do {
                try SchoolImporter.save(imports, from: kind, accountID: account.id, into: context)
            } catch let error as SchoolConnectionError {
                throw error
            } catch {
                self.update(kind) { $0.error = "The planner couldn’t save these assignments. Try again." }
                return
            }

            let refreshedAt = Date.now
            let importedCourseIDs = Set(courses.map(\.id))
            let preferences = Preferences(accountID: account.id, selectedCourseIDs: importedCourseIDs, lastImport: refreshedAt)
            if let data = try? JSONEncoder().encode(preferences) {
                self.defaults.set(data, forKey: self.preferencesKey(for: kind))
            }
            self.update(kind) {
                $0.selectedCourseIDs = importedCourseIDs
                $0.lastImport = refreshedAt
                $0.importedCount = imports.reduce(0) { $0 + $1.assignments.count }
            }
        }
    }

    func disconnect(_ kind: SchoolProvider) {
        guard !state(for: kind).isBusy, let provider = providers[kind] else { return }
        provider.disconnect()
        defaults.removeObject(forKey: preferencesKey(for: kind))
        states[kind] = SchoolConnectionState(unavailableReason: provider.unavailableReason)
        restoredProviders.insert(kind)
    }

    private func perform(
        _ kind: SchoolProvider,
        _ operation: (any SchoolConnectionProvider) async throws -> Void
    ) async {
        guard let provider = providers[kind], provider.unavailableReason == nil, !state(for: kind).isBusy else { return }
        update(kind) {
            $0.isBusy = true
            $0.error = nil
            $0.importedCount = nil
        }
        defer { update(kind) { $0.isBusy = false } }
        do {
            try await operation(provider)
        } catch is CancellationError {
            // Leaving the screen can cancel view tasks. The student can try again after returning.
            restoredProviders.remove(kind)
        } catch let error as SchoolConnectionError {
            if case .cancelled = error {
                if Task.isCancelled { restoredProviders.remove(kind) }
                return
            }
            update(kind) {
                $0.error = error.localizedDescription
                if case .signInRequired = error { $0.requiresReconnect = true }
            }
        } catch {
            update(kind) { $0.error = SchoolConnectionError.requestFailed.localizedDescription }
        }
    }

    private func setAccount(_ account: SchoolAccount, for kind: SchoolProvider) {
        let current = state(for: kind)
        let saved = preferences(for: kind)
        var connection = SchoolConnectionState(unavailableReason: current.unavailableReason)
        connection.account = account
        connection.isBusy = current.isBusy
        if saved?.accountID == account.id {
            connection.selectedCourseIDs = saved?.selectedCourseIDs ?? []
            connection.lastImport = saved?.lastImport
        } else {
            defaults.removeObject(forKey: preferencesKey(for: kind))
        }
        states[kind] = connection
    }

    private func preferencesKey(for kind: SchoolProvider) -> String {
        "schoolConnection.\(kind.rawValue)"
    }

    private func preferences(for kind: SchoolProvider) -> Preferences? {
        guard let data = defaults.data(forKey: preferencesKey(for: kind)) else { return nil }
        return try? JSONDecoder().decode(Preferences.self, from: data)
    }

    private func update(_ kind: SchoolProvider, _ change: (inout SchoolConnectionState) -> Void) {
        var connection = state(for: kind)
        change(&connection)
        states[kind] = connection
    }
}
