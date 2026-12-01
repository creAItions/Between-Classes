import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

@MainActor
final class JupiterEdConnection: SchoolConnectionProvider {
    let kind: SchoolProvider = .jupiterEd

    private let configuration = JupiterGatewayConfiguration.load()
    private let browser = JupiterBrowserSignIn()
    private let gateway = JupiterGatewayHTTP()
    private let credentials = JupiterCredentialStore()
    private var connectionAttempt: UUID?
    private var credentialGeneration = UUID()

    var unavailableReason: String? {
        configuration == nil ? "This build has no approved Jupiter Ed school connection." : nil
    }

    func connect() async throws -> SchoolAccount {
        let configuration = try configuredGateway()
        guard connectionAttempt == nil else { throw SchoolConnectionError.requestFailed }

        let attempt = UUID()
        connectionAttempt = attempt
        defer {
            if connectionAttempt == attempt { connectionAttempt = nil }
        }

        let state = try JupiterOAuth.randomValue()
        let verifier = try JupiterOAuth.randomValue()
        let authorizationURL = try configuration.authorizeURL(state: state, verifier: verifier)
        let callback = try await browser.authorize(authorizationURL)
        try checkAttempt(attempt)
        let code = try JupiterOAuth.authorizationCode(from: callback, state: state)
        let tokenData = try await gateway.exchange(code: code, verifier: verifier, configuration: configuration)
        try checkAttempt(attempt)
        let token = try JupiterGatewayPayload.token(from: tokenData, configurationID: configuration.id)
        let account = try await account(in: configuration, using: token)
        try checkAttempt(attempt)
        try credentials.save(token)
        credentialGeneration = UUID()
        return account
    }

    func restore() async throws -> SchoolAccount? {
        guard let configuration, let token = try credentials.read(for: configuration.id) else { return nil }
        let generation = credentialGeneration
        let account = try await account(in: configuration, using: token)
        try checkGeneration(generation)
        return account
    }

    func courses() async throws -> [SchoolCourse] {
        let data = try await request(path: ["v1", "me", "courses"])
        return try JupiterGatewayPayload.courses(from: data)
    }

    func assignments(for courseID: String) async throws -> [SchoolAssignment] {
        guard JupiterGatewayPayload.validIdentifier(courseID) else { throw SchoolConnectionError.invalidResponse }
        let data = try await request(
            path: ["v1", "me", "assignments"],
            query: [("course_id", courseID)]
        )
        return try JupiterGatewayPayload.assignments(from: data)
    }

    func disconnect() {
        connectionAttempt = nil
        credentialGeneration = UUID()
        browser.cancel()
        credentials.clear()
    }

    private func configuredGateway() throws -> JupiterGatewayConfiguration {
        guard let configuration else { throw SchoolConnectionError.unavailable }
        return configuration
    }

    private func account(in configuration: JupiterGatewayConfiguration, using token: JupiterGatewayToken) async throws -> SchoolAccount {
        let url = try configuration.apiURL(path: ["v1", "me"])
        let data = try await gateway.get(url, token: token)
        let account = try JupiterGatewayPayload.account(from: data)
        return SchoolAccount(id: account.id, displayName: account.displayName ?? configuration.displayName)
    }

    private func request(path: [String], query: [(String, String)] = []) async throws -> Data {
        let configuration = try configuredGateway()
        guard let token = try credentials.read(for: configuration.id) else { throw SchoolConnectionError.signInRequired }
        let generation = credentialGeneration
        let data = try await gateway.get(configuration.apiURL(path: path, query: query), token: token)
        try checkGeneration(generation)
        return data
    }

    private func checkAttempt(_ attempt: UUID) throws {
        if Task.isCancelled || connectionAttempt != attempt { throw SchoolConnectionError.cancelled }
    }

    private func checkGeneration(_ generation: UUID) throws {
        if Task.isCancelled || credentialGeneration != generation { throw SchoolConnectionError.cancelled }
    }
}

struct JupiterGatewayConfiguration {
    let displayName: String
    let authorizationEndpoint: URL
    let tokenEndpoint: URL
    let apiBaseURL: URL
    let clientID: String

    static func load(bundle: Bundle = .main) -> Self? {
        guard let values = bundle.object(forInfoDictionaryKey: "JupiterEdGateway") as? [String: Any] else { return nil }
        return Self(values: values)
    }

    init?(values: [String: Any]) {
        guard let displayName = values["DisplayName"] as? String,
              JupiterGatewayPayload.validText(displayName, limit: 200),
              let authorization = values["AuthorizationURL"] as? String,
              let authorizationEndpoint = JupiterOAuth.httpsURL(authorization),
              let token = values["TokenURL"] as? String,
              let tokenEndpoint = JupiterOAuth.httpsURL(token),
              let base = values["APIBaseURL"] as? String,
              let apiBaseURL = JupiterOAuth.httpsURL(base),
              let clientID = values["ClientID"] as? String,
              JupiterGatewayPayload.validIdentifier(clientID)
        else { return nil }

        self.displayName = displayName
        self.authorizationEndpoint = authorizationEndpoint
        self.tokenEndpoint = tokenEndpoint
        self.apiBaseURL = apiBaseURL
        self.clientID = clientID
    }

    var id: String {
        let parts = [authorizationEndpoint.absoluteString, tokenEndpoint.absoluteString, apiBaseURL.absoluteString, clientID]
        let hash = SHA256.hash(data: Data(parts.joined(separator: "\n").utf8))
        return JupiterOAuth.base64URL(Data(hash))
    }

    func authorizeURL(state: String, verifier: String) throws -> URL {
        var components = URLComponents(url: authorizationEndpoint, resolvingAgainstBaseURL: false)
        components?.percentEncodedQuery = try JupiterOAuth.parameters([
            ("response_type", "code"),
            ("client_id", clientID),
            ("redirect_uri", JupiterOAuth.callbackURI),
            ("scope", "assignments.read"),
            ("state", state),
            ("code_challenge", JupiterOAuth.challenge(for: verifier)),
            ("code_challenge_method", "S256"),
        ])
        guard let url = components?.url else { throw SchoolConnectionError.unavailable }
        return url
    }

    func apiURL(path: [String], query: [(String, String)] = []) throws -> URL {
        let address = path.reduce(apiBaseURL) { $0.appendingPathComponent($1) }
        var components = URLComponents(url: address, resolvingAgainstBaseURL: false)
        if !query.isEmpty { components?.percentEncodedQuery = try JupiterOAuth.parameters(query) }
        guard let url = components?.url else { throw SchoolConnectionError.unavailable }
        return url
    }
}

enum JupiterOAuth {
    static let callbackScheme = "betweenclasses"
    static let callbackHost = "jupiter-oauth"
    static let callbackURI = "\(callbackScheme)://\(callbackHost)"

    static func httpsURL(_ value: String, allowsQuery: Bool = false) -> URL? {
        guard value == value.trimmingCharacters(in: .whitespacesAndNewlines),
              let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil, components.fragment == nil,
              allowsQuery || components.percentEncodedQuery == nil
        else { return nil }
        return components.url
    }

    static func randomValue() throws -> String {
        var data = Data(count: 32)
        let status = data.withUnsafeMutableBytes { bytes in
            guard let address = bytes.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, bytes.count, address)
        }
        guard status == errSecSuccess else { throw SchoolConnectionError.requestFailed }
        return base64URL(data)
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func authorizationCode(from url: URL, state: String) throws -> String {
        guard let callback = URLComponents(url: url, resolvingAgainstBaseURL: false),
              callback.scheme == callbackScheme, callback.host == callbackHost,
              callback.path.isEmpty, callback.user == nil, callback.password == nil,
              callback.port == nil, callback.fragment == nil,
              let items = callback.queryItems
        else { throw SchoolConnectionError.invalidResponse }

        let states = items.filter { $0.name == "state" }
        let errors = items.filter { $0.name == "error" }
        let codes = items.filter { $0.name == "code" }
        guard states.count == 1, states[0].value == state, errors.count <= 1, codes.count <= 1 else {
            throw SchoolConnectionError.invalidResponse
        }
        if let error = errors.first {
            guard codes.isEmpty, let value = error.value else { throw SchoolConnectionError.invalidResponse }
            if value == "access_denied" { throw SchoolConnectionError.accessDenied }
            throw SchoolConnectionError.requestFailed
        }
        guard let code = codes.first?.value, JupiterGatewayPayload.validText(code, limit: 4_096) else {
            throw SchoolConnectionError.invalidResponse
        }
        return code
    }

    static func parameters(_ values: [(String, String)]) throws -> String {
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let parts = try values.map { key, value in
            guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved) else {
                throw SchoolConnectionError.invalidResponse
            }
            return "\(key)=\(encoded)"
        }
        return parts.joined(separator: "&")
    }
}

@MainActor
private final class JupiterBrowserSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private struct Attempt {
        let id: UUID
        let session: ASWebAuthenticationSession
        let result: CheckedContinuation<URL, Error>
    }

    private var active: Attempt?

    func authorize(_ url: URL) async throws -> URL {
        guard active == nil else { throw SchoolConnectionError.requestFailed }
        let id = UUID()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { result in
                guard !Task.isCancelled else {
                    result.resume(throwing: SchoolConnectionError.cancelled)
                    return
                }
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: JupiterOAuth.callbackScheme) { [weak self] callback, error in
                    Task { @MainActor in self?.finish(id, callback: callback, error: error) }
                }
                session.presentationContextProvider = self
                active = Attempt(id: id, session: session, result: result)
                if !session.start() { finish(id, callback: nil, error: nil) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel(id: id) }
        }
    }

    func cancel(id: UUID? = nil) {
        guard let attempt = active, id == nil || id == attempt.id else { return }
        active = nil
        attempt.session.cancel()
        attempt.result.resume(throwing: SchoolConnectionError.cancelled)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    private func finish(_ id: UUID, callback: URL?, error: Error?) {
        guard let attempt = active, attempt.id == id else { return }
        active = nil
        if let callback, error == nil {
            attempt.result.resume(returning: callback)
        } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
            attempt.result.resume(throwing: SchoolConnectionError.cancelled)
        } else {
            attempt.result.resume(throwing: SchoolConnectionError.requestFailed)
        }
    }
}

private final class JupiterNoRedirects: NSObject, URLSessionTaskDelegate {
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

private final class JupiterGatewayHTTP {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration, delegate: JupiterNoRedirects(), delegateQueue: nil)
    }

    func get(_ url: URL, token: JupiterGatewayToken) async throws -> Data {
        guard token.expiresAt > .now else { throw SchoolConnectionError.signInRequired }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        return try await send(request)
    }

    func exchange(code: String, verifier: String, configuration: JupiterGatewayConfiguration) async throws -> Data {
        var request = URLRequest(url: configuration.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = try JupiterOAuth.parameters([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("client_id", configuration.clientID),
            ("redirect_uri", JupiterOAuth.callbackURI),
            ("code_verifier", verifier),
        ])
        request.httpBody = Data(body.utf8)
        return try await send(request, tokenExchange: true)
    }

    private func send(_ input: URLRequest, tokenExchange: Bool = false) async throws -> Data {
        var request = input
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw SchoolConnectionError.cancelled }
            throw SchoolConnectionError.requestFailed
        }

        guard let http = response as? HTTPURLResponse else { throw SchoolConnectionError.invalidResponse }
        switch http.statusCode {
        case 200...299:
            guard data.count <= 2_000_000 else { throw SchoolConnectionError.invalidResponse }
            return data
        case 400 where tokenExchange, 401:
            throw SchoolConnectionError.signInRequired
        case 403:
            throw SchoolConnectionError.accessDenied
        default:
            throw SchoolConnectionError.requestFailed
        }
    }
}

struct JupiterGatewayToken: Codable {
    let configurationID: String
    let accessToken: String
    let expiresAt: Date
}

private final class JupiterCredentialStore {
    private let service = "com.betweenclasses.jupiter-ed"
    private let account = "student-bearer"
    private let disconnectedKey = "jupiterEdCredentialsDisconnected"

    private var item: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    func read(for configurationID: String) throws -> JupiterGatewayToken? {
        if UserDefaults.standard.bool(forKey: disconnectedKey) { return nil }
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SchoolConnectionError.requestFailed }
        guard let data = result as? Data,
              let token = try? JSONDecoder().decode(JupiterGatewayToken.self, from: data),
              token.configurationID == configurationID,
              JupiterGatewayPayload.validBearer(token.accessToken), token.expiresAt > .now
        else { throw SchoolConnectionError.signInRequired }
        return token
    }

    func save(_ token: JupiterGatewayToken) throws {
        guard let data = try? JSONEncoder().encode(token) else { throw SchoolConnectionError.requestFailed }
        let attributes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(item as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addition = item
            addition[kSecValueData as String] = data
            addition[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(addition as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SchoolConnectionError.requestFailed }
        UserDefaults.standard.removeObject(forKey: disconnectedKey)
    }

    func clear() {
        UserDefaults.standard.set(true, forKey: disconnectedKey)
        SecItemDelete(item as CFDictionary)
    }
}

enum JupiterGatewayPayload {
    private struct Token: Decodable {
        let access_token: String
        let token_type: String
        let expires_in: Int
    }

    private struct Account: Decodable {
        let id: String
        let displayName: String?
    }

    private struct Courses: Decodable {
        struct Course: Decodable {
            let id: String
            let name: String
            let section: String?
        }
        let courses: [Course]
    }

    private struct Assignments: Decodable {
        struct Assignment: Decodable {
            struct Deadline: Decodable {
                let kind: String
                let value: String
            }
            let id: String
            let title: String
            let deadline: Deadline?
            let sourceURL: String?
        }
        let assignments: [Assignment]
    }

    static func token(from data: Data, configurationID: String, now: Date = .now) throws -> JupiterGatewayToken {
        let response = try decode(Token.self, from: data)
        guard response.token_type.caseInsensitiveCompare("Bearer") == .orderedSame,
              validBearer(response.access_token), (1...86_400).contains(response.expires_in)
        else { throw SchoolConnectionError.invalidResponse }
        return JupiterGatewayToken(
            configurationID: configurationID,
            accessToken: response.access_token,
            expiresAt: now.addingTimeInterval(TimeInterval(response.expires_in))
        )
    }

    static func account(from data: Data) throws -> SchoolAccount {
        let response = try decode(Account.self, from: data)
        guard validIdentifier(response.id) else { throw SchoolConnectionError.invalidResponse }
        let name = response.displayName.flatMap { validText($0, limit: 200) ? $0 : nil }
        return SchoolAccount(id: response.id, displayName: name)
    }

    static func courses(from data: Data) throws -> [SchoolCourse] {
        let response = try decode(Courses.self, from: data)
        guard response.courses.count <= 512, Set(response.courses.map(\.id)).count == response.courses.count else {
            throw SchoolConnectionError.invalidResponse
        }
        return try response.courses.map { item in
            guard validIdentifier(item.id), validText(item.name, limit: 512) else {
                throw SchoolConnectionError.invalidResponse
            }
            let section = item.section.flatMap { validText($0, limit: 128) ? $0 : nil } ?? ""
            return SchoolCourse(id: item.id, name: item.name, section: section)
        }
    }

    static func assignments(from data: Data) throws -> [SchoolAssignment] {
        let response = try decode(Assignments.self, from: data)
        guard response.assignments.count <= 2_000, Set(response.assignments.map(\.id)).count == response.assignments.count else {
            throw SchoolConnectionError.invalidResponse
        }
        return try response.assignments.map { item in
            guard validIdentifier(item.id), validText(item.title, limit: 512) else {
                throw SchoolConnectionError.invalidResponse
            }
            return SchoolAssignment(
                id: item.id,
                title: item.title,
                deadline: try item.deadline.map { try deadline(kind: $0.kind, value: $0.value) },
                sourceURL: item.sourceURL.flatMap { JupiterOAuth.httpsURL($0, allowsQuery: true) }
            )
        }
    }

    static func validIdentifier(_ value: String) -> Bool { validText(value, limit: 256) }

    static func validText(_ value: String, limit: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= limit
            && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
            && value.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func validBearer(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 8_192 else { return false }
        let characters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~+/=")
        return value.rangeOfCharacter(from: characters.inverted) == nil
    }

    private static func deadline(kind: String, value: String) throws -> SchoolDeadline {
        if kind == "instant" {
            let clock = ISO8601DateFormatter()
            clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = clock.date(from: value) { return .instant(date) }
            clock.formatOptions = [.withInternetDateTime]
            if let date = clock.date(from: value) { return .instant(date) }
        } else if kind == "day" {
            let parts = value.split(separator: "-", omittingEmptySubsequences: false)
            if parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
               let year = Int(parts[0]),
               let month = Int(parts[1]), let day = Int(parts[2]),
               SchoolDay.date(year: year, month: month, day: day, in: .gmt) != nil {
                return .day(year: year, month: month, day: day)
            }
        }
        throw SchoolConnectionError.invalidResponse
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: data) else { throw SchoolConnectionError.invalidResponse }
        return value
    }
}
