import Foundation
import XCTest
@testable import BetweenClasses

final class JupiterGatewayTests: XCTestCase {
    func testGatewayRequiresApprovedHTTPSURLsWithoutUserInfoOrQuery() {
        XCTAssertNotNil(JupiterGatewayConfiguration(values: configurationValues()))
        for endpoint in [
            "http://gateway.example.test",
            "https://user@gateway.example.test",
            "https://gateway.example.test?redirect=other",
            "https://gateway.example.test#anchor",
            "https:///missing-host",
            "https:opaque-value",
        ] {
            var values = configurationValues()
            values["APIBaseURL"] = endpoint
            XCTAssertNil(JupiterGatewayConfiguration(values: values), endpoint)
        }
    }

    func testAuthorizationUsesPKCES256AndEncodesOpaqueValues() throws {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let challenge = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        let configuration = try XCTUnwrap(JupiterGatewayConfiguration(values: configurationValues()))
        let authorizeURL = try configuration.authorizeURL(state: "test-state", verifier: verifier)
        let components = try XCTUnwrap(URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false))
        let parameters = try XCTUnwrap(components.queryItems)
        XCTAssertEqual(parameters.first { $0.name == "state" }?.value, "test-state")
        XCTAssertEqual(parameters.first { $0.name == "scope" }?.value, "assignments.read")
        XCTAssertEqual(parameters.first { $0.name == "code_challenge" }?.value, challenge)
        XCTAssertEqual(parameters.first { $0.name == "code_challenge_method" }?.value, "S256")
        XCTAssertEqual(parameters.first { $0.name == "redirect_uri" }?.value, "betweenclasses://jupiter-oauth")
        XCTAssertFalse(parameters.contains { $0.name == "code_verifier" || $0.name == "client_secret" })
        XCTAssertTrue(authorizeURL.absoluteString.contains("client_id=public%2Bclient"))

        let requestURL = try configuration.apiURL(path: ["v1", "me", "assignments"], query: [("course_id", "A+B / x")])
        XCTAssertEqual(requestURL.path, "/planner/v1/me/assignments")
        XCTAssertTrue(requestURL.absoluteString.hasSuffix("?course_id=A%2BB%20%2F%20x"))
    }

    func testCallbackRequiresExactDestinationStateAndSingleCode() throws {
        let accepted = try XCTUnwrap(URL(string: "betweenclasses://jupiter-oauth?state=attempt&code=signed-code"))
        XCTAssertEqual(try JupiterOAuth.authorizationCode(from: accepted, state: "attempt"), "signed-code")

        for invalid in [
            "betweenclasses://focus?state=attempt&code=signed-code",
            "betweenclasses://jupiter-oauth/wrong?state=attempt&code=signed-code",
            "betweenclasses://jupiter-oauth?state=wrong&code=signed-code",
            "betweenclasses://jupiter-oauth?state=attempt&state=attempt&code=signed-code",
            "betweenclasses://jupiter-oauth?state=attempt&code=first&code=second",
            "betweenclasses://jupiter-oauth?state=attempt&code=signed-code&error=access_denied",
        ] {
            let callback = try XCTUnwrap(URL(string: invalid))
            XCTAssertThrowsError(try JupiterOAuth.authorizationCode(from: callback, state: "attempt")) { error in
                guard case SchoolConnectionError.invalidResponse = error else { return XCTFail("Unexpected error: \(error)") }
            }
        }

        let denied = try XCTUnwrap(URL(string: "betweenclasses://jupiter-oauth?state=attempt&error=access_denied"))
        XCTAssertThrowsError(try JupiterOAuth.authorizationCode(from: denied, state: "attempt")) { error in
            guard case SchoolConnectionError.accessDenied = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testDecodingPreservesDateOnlyDeadlinesAndAbsoluteTimes() throws {
        let payload = Data(#"""
        {"assignments":[
          {"id":"a","title":"Diagram","deadline":{"kind":"day","value":"2028-02-29"}},
          {"id":"b","title":"Lab notes","deadline":{"kind":"instant","value":"2027-03-15T16:00:00-04:00"},"sourceURL":"http://portal.example.test/assignment/b"},
          {"id":"c","title":"Reading","sourceURL":"https://portal.example.test/assignment/c"}
        ]}
        """#.utf8)
        let assignments = try JupiterGatewayPayload.assignments(from: payload)
        XCTAssertEqual(assignments.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(assignments[0].deadline, .day(year: 2028, month: 2, day: 29))
        let deadline = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-03-15T20:00:00Z"))
        XCTAssertEqual(assignments[1].deadline, .instant(deadline))
        XCTAssertNil(assignments[1].sourceURL)
        XCTAssertNil(assignments[2].deadline)
        XCTAssertEqual(assignments[2].sourceURL?.host, "portal.example.test")
    }

    func testInvalidDeadlinesAndDuplicateIDsRejectTheSnapshot() {
        let invalid = [
            #"{"assignments":[{"id":"a","title":"Diagram","deadline":{"kind":"day","value":"2027-02-29"}}]}"#,
            #"{"assignments":[{"id":"a","title":"Diagram"},{"id":"a","title":"Reading"}]}"#,
            #"{"assignments":[{"id":"a","title":"Diagram","deadline":{"kind":"instant","value":"2027-03-15"}}]}"#,
        ]
        for payload in invalid {
            XCTAssertThrowsError(try JupiterGatewayPayload.assignments(from: Data(payload.utf8)))
        }
    }

    func testTokenResponseRequiresExpiringBearerWithSafeHeaderValue() throws {
        let granted = Data(#"{"access_token":"bearer-token","token_type":"Bearer","expires_in":300}"#.utf8)
        let now = Date(timeIntervalSinceReferenceDate: 100)
        let token = try JupiterGatewayPayload.token(from: granted, configurationID: "scope", now: now)
        XCTAssertEqual(token.accessToken, "bearer-token")
        XCTAssertEqual(token.expiresAt, now.addingTimeInterval(300))

        let invalid = Data(#"{"access_token":"unsafe\r\nvalue","token_type":"Bearer","expires_in":300}"#.utf8)
        XCTAssertThrowsError(try JupiterGatewayPayload.token(from: invalid, configurationID: "scope", now: now))
    }

    private func configurationValues() -> [String: String] {
        [
            "DisplayName": "Test school",
            "AuthorizationURL": "https://iam.example.test/authorize",
            "TokenURL": "https://iam.example.test/token",
            "APIBaseURL": "https://gateway.example.test/planner",
            "ClientID": "public+client",
        ]
    }
}
