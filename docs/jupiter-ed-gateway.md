# Jupiter Ed school gateway

Between Classes can read published Jupiter Ed assignments through a gateway operated or approved by a partner school. The gateway is a separate service that the school supplies. The iPhone app uses school sign-in and reads the assignments that the service authorizes for the signed-in student.

## Configure an approved build

The app distributor can add a `JupiterEdGateway` dictionary to the app’s `Info.plist`. App builds without a valid dictionary show Jupiter Ed as unavailable. The current setup supports one school gateway per build.

| Key | Value |
| --- | --- |
| `DisplayName` | School or district name displayed when the gateway omits a student display name |
| `AuthorizationURL` | Approved HTTPS OAuth authorization endpoint |
| `TokenURL` | Approved HTTPS OAuth token endpoint |
| `APIBaseURL` | Approved HTTPS base URL for the gateway routes below, optionally with a path prefix |
| `ClientID` | Public OAuth client identifier registered for this app |

The endpoint values are build configuration. Each URL must have a host and omit user information, a query, and a fragment. The mobile app uses a public client registration without a client secret. Keep district identity provider credentials, Jupiter accounts, SFTP credentials, and the raw source files in the school environment.

## School sign-in

Register `betweenclasses://jupiter-oauth` as the exact redirect URI. The app opens the authorization endpoint using the iPhone’s system browser authentication session. It requests `response_type=code` and `scope=assignments.read`, supplies a random `state`, and sends an S256 PKCE challenge. The gateway can delegate sign-in to its approved school identity provider.

The authorization server must verify the registered client and exact redirect URI, preserve `state` through the login, and require the original PKCE verifier when exchanging the short-lived, single-use code. The app passes `grant_type=authorization_code`, `client_id`, `code`, `redirect_uri`, and `code_verifier` to the token endpoint as a form-encoded POST. The token endpoint responds with JSON containing `access_token`, `token_type` set to `Bearer`, and `expires_in` as an integer in seconds. The app accepts lifetimes of 1–86,400 seconds. Use short lifetimes for school data.

The gateway validates the token’s issuer, audience, signature or opaque-token validity, expiration, and scope. It maps the verified sign-in subject to the school’s student record and checks enrollment on each API request. A course parameter identifies which course to look up. It grants no access without the student’s verified enrollment and the school’s publication rules.

The app stores the bearer and its expiration in device-only Keychain storage available while the phone is unlocked. When the credential expires or the gateway returns `401`, the student reconnects. Disconnecting removes the credential from the app. The school controls its browser sign-in session and token revocation. The app rejects redirects for token and API requests.

## Read-only API

Return `200` with JSON and `Cache-Control: no-store` for successful requests. Require an `Authorization: Bearer` header. Return `401` for absent, expired, or invalid credentials, and `403` when a signed-in account lacks access. Keep error bodies free of personal data. The app displays its own error messages.

| Request | Response |
| --- | --- |
| `GET /v1/me` | `{"id":"student-demo","displayName":"Demo Student"}` |
| `GET /v1/me/courses` | `{"courses":[{"id":"section-demo","name":"Biology","section":"Period 2"}]}` |
| `GET /v1/me/assignments?course_id=section-demo` | The assignment list below |

```json
{
  "assignments": [
    {
      "id": "assignment-demo-1",
      "title": "Cell diagram",
      "deadline": { "kind": "day", "value": "2027-03-12" }
    },
    {
      "id": "assignment-demo-2",
      "title": "Lab reflection",
      "deadline": { "kind": "instant", "value": "2027-03-15T16:00:00-04:00" }
    }
  ]
}
```

Use a stable, opaque account ID that is globally unique across school deployments. It can include an opaque school namespace, but must not expose the student’s SIS ID. Course IDs must be stable within the school gateway. Assignment IDs must remain stable when titles or due dates change, and be unique across assignments in a course. `displayName`, `section`, `deadline`, and `sourceURL` can be omitted or null. Use `day` with a Gregorian `YYYY-MM-DD` when the source has no time. Use `instant` only when the source provides a time with an offset or `Z`. If supplying `sourceURL`, return a school-approved HTTPS link that a student can open through normal sign-in. Leave credentials or private tokens out of links.

Each response is a bounded snapshot of the current school scope. The app accepts up to 512 courses, 2,000 assignments per course, and 2 MB per response. Use an empty array for an authorized course with no published assignments. Keep grades, rosters, feedback, submission files, and unpublished data out of these responses. The app retains previously imported assignments on the phone for offline planning, so the school’s approval should cover that on-device copy.

## Prepare and verify school data

Jupiter documents a school-side assignment export with title, course and section numbers, term, and due date. It can omit grades and student fields. It also documents roster-only exports and scheduled SFTP delivery. The assignment export can include rows unrelated to selected students and its documented schema does not include a stable assignment ID or student visibility fields. A roster match by itself cannot determine which individual or hidden assignments a student should see. [Assignment export](https://ops.jupitered.com/help/?impexpassign=) · [Roster export](https://ops.jupitered.com/help/?exportgrades=) · [Automatic exports](https://ops.jupitered.com/help/?impexpauto=) · [Assignment visibility](https://ops.jupitered.com/help/?assshow=)

For a first deployment, use a school-curated feed of published section-wide assignments and maintain stable IDs at the gateway. Include individual assignments only after the school can supply and enforce their audience. Before enabling the connection, test synthetic cases for two students in different sections, an enrollment change, a hidden assignment, an Independent Study assignment, and a title or deadline change. Check the same cases using an expired or wrong-scope credential. Keep the export, onboarding, and access review under school control.
