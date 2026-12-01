# Google Classroom setup

1. Enable the Google Classroom API in a Google Cloud project. Configure the OAuth consent screen and create an **iOS** OAuth client for the planner’s bundle identifier. The default bundle identifier is `com.creaitions.betweenclasses`.
2. Add `classroom.courses.readonly` and `classroom.coursework.me.readonly` in **Google Auth Platform → Data Access**. For a test build, add authorized testers in **Audience** before they connect their accounts.
3. Create `Configuration/SchoolConnections.local.xcconfig` with the iOS client ID and its reversed callback scheme. The values below are examples. You can also supply these build settings to `xcodebuild` or through your build environment.

   ```xcconfig
   GOOGLE_CLASSROOM_CLIENT_ID = 1234567890-example.apps.googleusercontent.com
   GOOGLE_CLASSROOM_CALLBACK_SCHEME = com.googleusercontent.apps.1234567890-example
   ```

4. Rebuild the app and open **Today → Settings → Connections → Google Classroom**. Connect a student account, select courses, and tap **Import selected classes**. The app imports published coursework titles, deadlines, and Classroom links. Google’s consent screen describes access to coursework and grades together under one scope. The iOS OAuth flow uses the public client ID and callback scheme, and Google Sign-In stores its authorization state in Keychain.

For a public release, set up Google’s OAuth verification. On Google Workspace for Education, a school administrator can restrict third-party app access. Accounts designated under 18 require the app to be configured by their institution. Google also has a separate policy for apps directed primarily at children.

- [Google Sign-In iOS client setup](https://developers.google.com/identity/sign-in/ios/start-integrating)
- [Google Classroom scopes](https://developers.google.com/workspace/classroom/guides/auth)
- [Google for Education third-party app access controls](https://developers.google.com/workspace/classroom/best-practices/access-control-enhancements)
- [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy)
