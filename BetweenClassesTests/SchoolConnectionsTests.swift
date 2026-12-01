import Foundation
import SwiftData
import XCTest
@testable import BetweenClasses

final class SchoolConnectionsTests: XCTestCase {
    @MainActor
    func testASecondCourseFailureLeavesTheExistingImportIntactAndCanBeRetried() async throws {
        let schema = Schema([Course.self, Assignment.self])
        let container = try ModelContainer(
            for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
        )
        let context = container.mainContext
        let suiteName = "SchoolConnectionsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let provider = TestSchoolProvider()
        let controller = SchoolConnections(providers: [provider], defaults: defaults)
        await controller.connect(provider.kind)
        await controller.loadCourses(provider.kind)
        await controller.importCourses(provider.kind, selected: ["biology"], into: context)
        let originalImport = try XCTUnwrap(controller.state(for: provider.kind).lastImport)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Assignment>()).map(\.title), ["Lab report"])

        provider.labTitle = "Revised lab report"
        provider.failsChemistryRequest = true
        provider.assignmentRequests = []
        await controller.importCourses(provider.kind, selected: ["biology", "chemistry"], into: context)

        let failure = controller.state(for: provider.kind)
        XCTAssertEqual(provider.assignmentRequests, ["biology", "chemistry"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Biology"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<Assignment>()).map(\.title), ["Lab report"])
        XCTAssertEqual(failure.lastImport, originalImport)
        XCTAssertEqual(failure.selectedCourseIDs, ["biology"])
        XCTAssertEqual(failure.error, SchoolConnectionError.requestFailed.localizedDescription)
        XCTAssertFalse(failure.requiresReconnect)
        XCTAssertEqual(provider.connectRequests, 1)

        provider.failsChemistryRequest = false
        await controller.importCourses(provider.kind, selected: ["biology", "chemistry"], into: context)

        let success = controller.state(for: provider.kind)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name).sorted(), ["Biology", "Chemistry"])
        XCTAssertEqual(
            try context.fetch(FetchDescriptor<Assignment>()).map(\.title).sorted(),
            ["Problem set", "Revised lab report"]
        )
        XCTAssertEqual(success.selectedCourseIDs, ["biology", "chemistry"])
        XCTAssertEqual(success.importedCount, 2)
        XCTAssertNotNil(success.lastImport)
        XCTAssertNil(success.error)
        XCTAssertEqual(provider.connectRequests, 1)
        XCTAssertEqual(provider.restoreRequests, 0)
    }
}

@MainActor
private final class TestSchoolProvider: SchoolConnectionProvider {
    let kind: SchoolProvider = .googleClassroom
    let unavailableReason: String? = nil
    private let account = SchoolAccount(id: "student", displayName: "Student")
    private(set) var connectRequests = 0
    private(set) var restoreRequests = 0
    var assignmentRequests: [String] = []
    var labTitle = "Lab report"
    var failsChemistryRequest = false

    func connect() async throws -> SchoolAccount {
        connectRequests += 1
        return account
    }

    func restore() async throws -> SchoolAccount? {
        restoreRequests += 1
        return account
    }

    func courses() async throws -> [SchoolCourse] {
        [
            SchoolCourse(id: "biology", name: "Biology", section: ""),
            SchoolCourse(id: "chemistry", name: "Chemistry", section: ""),
        ]
    }

    func assignments(for courseID: String) async throws -> [SchoolAssignment] {
        assignmentRequests.append(courseID)
        switch courseID {
        case "biology":
            return [SchoolAssignment(id: "lab", title: labTitle, deadline: nil, sourceURL: nil)]
        case "chemistry":
            if failsChemistryRequest { throw SchoolConnectionError.requestFailed }
            return [SchoolAssignment(id: "problems", title: "Problem set", deadline: nil, sourceURL: nil)]
        default:
            throw SchoolConnectionError.invalidResponse
        }
    }

    func disconnect() {}
}
