import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct GoogleClassroomAPI {
    struct Page<Item> {
        let items: [Item]
        let nextPageToken: String?
    }

    private let session: URLSession
    private let baseURL = URL(string: "https://classroom.googleapis.com/v1")!
    private let redirectPolicy = RedirectPolicy()
    private static let courseIDCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    func courses(token: String) async throws -> [SchoolCourse] {
        try await fetchAll(
            at: baseURL.appending(component: "courses"),
            query: [
                URLQueryItem(name: "studentId", value: "me"),
                URLQueryItem(name: "courseStates", value: "ACTIVE"),
                URLQueryItem(name: "fields", value: "courses(id,name,section),nextPageToken")
            ],
            token: token,
            decode: Self.decodeCoursePage
        )
    }

    func assignments(for courseID: String, token: String) async throws -> [SchoolAssignment] {
        guard !courseID.isEmpty, courseID != ".", courseID != "..",
            courseID.unicodeScalars.allSatisfy(Self.courseIDCharacters.contains)
        else { throw SchoolConnectionError.invalidResponse }
        let endpoint = baseURL.appending(component: "courses")
            .appending(component: courseID)
            .appending(component: "courseWork")
        return try await fetchAll(
            at: endpoint,
            query: [URLQueryItem(
                name: "fields", value: "courseWork(id,title,dueDate,dueTime,alternateLink),nextPageToken"
            )],
            token: token,
            decode: Self.decodeAssignmentPage
        )
    }

    private func fetchAll<Item>(
        at endpoint: URL,
        query: [URLQueryItem],
        token: String,
        decode: (Data) throws -> Page<Item>
    ) async throws -> [Item] {
        var results: [Item] = []
        var nextPageToken: String?
        var visitedTokens = Set<String>()
        for _ in 0..<100 {
            var parameters = query + [URLQueryItem(name: "pageSize", value: "100")]
            if let nextPageToken { parameters.append(URLQueryItem(name: "pageToken", value: nextPageToken)) }
            guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
                throw SchoolConnectionError.invalidResponse
            }
            components.queryItems = parameters
            guard let url = components.url else { throw SchoolConnectionError.invalidResponse }

            let data = try await responseData(from: url, token: token)
            let page: Page<Item>
            do {
                page = try decode(data)
            } catch {
                throw SchoolConnectionError.invalidResponse
            }
            results.append(contentsOf: page.items)
            guard let token = page.nextPageToken, !token.isEmpty else { return results }
            guard visitedTokens.insert(token).inserted else {
                throw SchoolConnectionError.invalidResponse
            }
            nextPageToken = token
        }
        throw SchoolConnectionError.invalidResponse
    }

    private func responseData(from url: URL, token: String) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let response: (Data, URLResponse)
        do {
            response = try await session.data(for: request, delegate: redirectPolicy)
        } catch is CancellationError {
            throw SchoolConnectionError.cancelled
        } catch let error as URLError where error.code == .cancelled {
            throw SchoolConnectionError.cancelled
        } catch {
            throw SchoolConnectionError.requestFailed
        }
        guard let status = (response.1 as? HTTPURLResponse)?.statusCode else {
            throw SchoolConnectionError.invalidResponse
        }
        switch status {
        case 200...299: return response.0
        case 401: throw SchoolConnectionError.signInRequired
        case 403: throw SchoolConnectionError.accessDenied
        default: throw SchoolConnectionError.requestFailed
        }
    }

    static func decodeCoursePage(_ data: Data) throws -> Page<SchoolCourse> {
        let raw = try JSONDecoder().decode(CourseListResponse.self, from: data)
        let items = (raw.courses ?? []).map { SchoolCourse(id: $0.id, name: $0.name, section: $0.section ?? "") }
        return Page(items: items, nextPageToken: raw.nextPageToken)
    }

    static func decodeAssignmentPage(_ data: Data) throws -> Page<SchoolAssignment> {
        let raw = try JSONDecoder().decode(AssignmentListResponse.self, from: data)
        let items = try (raw.courseWork ?? []).map { item in
            SchoolAssignment(
                id: item.id,
                title: item.title,
                deadline: try item.deadline(),
                sourceURL: item.sourceURL
            )
        }
        return Page(items: items, nextPageToken: raw.nextPageToken)
    }

    private struct CourseListResponse: Decodable {
        struct Course: Decodable {
            let id: String
            let name: String
            let section: String?
        }

        let courses: [Course]?
        let nextPageToken: String?
    }

    private struct AssignmentListResponse: Decodable {
        let courseWork: [CourseWork]?
        let nextPageToken: String?
    }

    private final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private struct CourseWork: Decodable {
        struct CalendarDay: Decodable {
            let year: Int
            let month: Int
            let day: Int
        }

        struct Time: Decodable {
            let hours: Int?
            let minutes: Int?
            let seconds: Int?
            let nanos: Int?
        }

        let id: String
        let title: String
        let dueDate: CalendarDay?
        let dueTime: Time?
        let alternateLink: String?

        var sourceURL: URL? {
            guard let alternateLink, let url = URL(string: alternateLink),
                url.scheme == "https", url.host == "classroom.google.com"
            else { return nil }
            return url
        }

        func deadline() throws -> SchoolDeadline? {
            guard let dueDate else {
                if dueTime != nil { throw SchoolConnectionError.invalidResponse }
                return nil
            }

            // Google sends both components in UTC and defaults a missing time to 23:59 UTC.
            let time = dueTime ?? Time(hours: 23, minutes: 59, seconds: nil, nanos: nil)
            let hour = time.hours ?? 0
            let minute = time.minutes ?? 0
            let second = time.seconds ?? 0
            let nanosecond = time.nanos ?? 0
            guard (1...9999).contains(dueDate.year), (1...12).contains(dueDate.month), (1...31).contains(dueDate.day),
                (0..<24).contains(hour), (0..<60).contains(minute), (0..<60).contains(second),
                (0..<1_000_000_000).contains(nanosecond)
            else { throw SchoolConnectionError.invalidResponse }

            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            let components = DateComponents(
                year: dueDate.year, month: dueDate.month, day: dueDate.day, hour: hour, minute: minute, second: second
            )
            guard let instant = calendar.date(from: components), calendar.component(.day, from: instant) == dueDate.day else {
                throw SchoolConnectionError.invalidResponse
            }
            return .instant(instant.addingTimeInterval(Double(nanosecond) / 1_000_000_000))
        }
    }
}
