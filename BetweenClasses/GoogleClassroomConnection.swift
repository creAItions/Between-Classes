import Foundation
import GoogleSignIn
import UIKit

@MainActor
final class GoogleClassroomConnection: SchoolConnectionProvider {
    let kind: SchoolProvider = .googleClassroom
    private let api = GoogleClassroomAPI()

    private static let scopes = [
        "https://www.googleapis.com/auth/classroom.courses.readonly",
        "https://www.googleapis.com/auth/classroom.coursework.me.readonly"
    ]

    var unavailableReason: String? {
        Self.configuredCallbackScheme == nil ? "Google Classroom sign-in isn’t configured for this build." : nil
    }

    func connect() async throws -> SchoolAccount {
        guard unavailableReason == nil, let presenter = Self.presentingViewController else {
            throw SchoolConnectionError.unavailable
        }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(
                withPresenting: presenter, hint: nil, additionalScopes: Self.scopes
            )
            do {
                return try account(for: result.user)
            } catch {
                disconnect()
                throw error
            }
        } catch {
            throw Self.safeSignInError(error)
        }
    }

    func restore() async throws -> SchoolAccount? {
        guard unavailableReason == nil, GIDSignIn.sharedInstance.hasPreviousSignIn() else { return nil }
        do {
            let user = try await GIDSignIn.sharedInstance.restorePreviousSignIn()
            return try account(for: user)
        } catch {
            let safeError = Self.safeSignInError(error)
            if case .signInRequired = safeError {
                disconnect()
                return nil
            }
            throw safeError
        }
    }

    func courses() async throws -> [SchoolCourse] {
        let token = try await accessToken()
        return try await api.courses(token: token)
    }

    func assignments(for courseID: String) async throws -> [SchoolAssignment] {
        let token = try await accessToken()
        return try await api.assignments(for: courseID, token: token)
    }

    func disconnect() {
        GIDSignIn.sharedInstance.signOut()
    }

    static func handleOpenURL(_ url: URL) -> Bool {
        guard let callback = configuredCallbackScheme, url.scheme?.lowercased() == callback else { return false }
        return GIDSignIn.sharedInstance.handle(url)
    }

    private func account(for user: GIDGoogleUser) throws -> SchoolAccount {
        let granted = Set(user.grantedScopes ?? [])
        guard Set(Self.scopes).isSubset(of: granted) else { throw SchoolConnectionError.accessDenied }
        guard let id = user.userID, !id.isEmpty else { throw SchoolConnectionError.invalidResponse }
        return SchoolAccount(id: id, displayName: user.profile?.name)
    }

    private func accessToken() async throws -> String {
        guard let user = GIDSignIn.sharedInstance.currentUser else { throw SchoolConnectionError.signInRequired }
        do {
            return try await user.refreshTokensIfNeeded().accessToken.tokenString
        } catch {
            throw Self.safeSignInError(error)
        }
    }

    private static var configuredCallbackScheme: String? {
        guard let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
            clientID.hasSuffix(".apps.googleusercontent.com"),
            clientID.count > ".apps.googleusercontent.com".count,
            let types = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        else { return nil }
        let callback = clientID.split(separator: ".").reversed().joined(separator: ".").lowercased()
        let configuredSchemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        return configuredSchemes.contains { $0.lowercased() == callback } ? callback : nil
    }

    private static var presentingViewController: UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .compactMap(\.keyWindow)
            .first
        var presenter = window?.rootViewController
        while let child = presenter?.presentedViewController, !child.isBeingDismissed { presenter = child }
        return presenter
    }

    private static func safeSignInError(_ error: Error) -> SchoolConnectionError {
        if let safeError = error as? SchoolConnectionError { return safeError }
        if error is CancellationError { return .cancelled }
        let sdkError = error as NSError
        if sdkError.domain == kGIDSignInErrorDomain {
            switch sdkError.code {
            case GIDSignInError.canceled.rawValue: return .cancelled
            case GIDSignInError.hasNoAuthInKeychain.rawValue,
                GIDSignInError.refreshTokenExpired.rawValue: return .signInRequired
            case GIDSignInError.EMM.rawValue: return .accessDenied
            default: break
            }
        }
        for failure in [sdkError, sdkError.userInfo[NSUnderlyingErrorKey] as? NSError].compactMap({ $0 }) {
            let response = failure.userInfo["OIDOAuthErrorResponseErrorKey"] as? [String: Any]
            switch response?["error"] as? String {
            case "admin_policy_enforced", "access_denied", "org_internal": return .accessDenied
            case "invalid_grant": return .signInRequired
            default: break
            }
        }
        return .requestFailed
    }
}
