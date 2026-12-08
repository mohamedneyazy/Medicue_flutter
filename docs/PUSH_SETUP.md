# Push notifications (Firebase Cloud Messaging)

The backend sends missed doses and other alerts to the phone through Firebase
(backend `docs/PUSH.md`). This app registers the phone, shows the alerts and
opens the alert feed when one is tapped.

**Until Firebase is set up, the app builds and runs normally, just without
push.** The steps below turn it on.

## What the app does

| When | What happens | Code |
|---|---|---|
| App start | Firebase starts and the Android channel `medicue_alerts` ("MediCue alerts", high importance) is created. A push that launched the app is remembered. | `FirebasePushPlatform.init` |
| Login, sign-up, saved session | Asks for the notification permission (Android 13+, iOS), then sends the phone's token to `POST /users/me/push-tokens`. | `PushNotifications.onLoggedIn` |
| Firebase gives a new token | Sends it again. | `_onNewToken` |
| App back on screen | Registers again if the last time was 12+ hours ago (the server forgets phones it hasn't seen for a login's lifetime). | `onResumed` |
| App start with nobody logged in | Deletes the token at Firebase and clears shown notifications. Covers a logout that happened offline and a session that wasn't remembered. A push that launched the app still opens after login. | `onNoSession` |
| Push while the app is open | Android: shown with the MediCue channel. iOS: shown by the system. The dashboards and the alert feed reload. | `_onForeground` |
| Push tapped | Opens the alert feed (after login if nobody is logged in yet). Repeated taps don't stack pages. | `onOpen`, `openPending` |
| Log out | `DELETE /users/me/push-tokens/{token}`, then the token is deleted at Firebase and shown notifications are cleared, so the next person on this phone doesn't get this account's alerts. | `beforeLogout` |
| Session expired | The token is deleted at Firebase (the API can't be called any more). | `onSessionExpired` |
| Alerts page menu > "Send test notification" | `POST /users/me/push-test`. Shown only when push works in this build. | `NotificationsPage.sendTestPush` |

Push problems never block login or logout: they are logged and skipped.

## Turn it on

You need the same Firebase project as the backend's service account.

1. In the [Firebase console](https://console.firebase.google.com/), open the
   MediCue project (or create it), then **Add app > Android** with package name
   `com.example.mediguard` (`applicationId` in `android/app/build.gradle.kts`).
   Download `google-services.json` and put it in `android/app/`.
2. For iOS (on a Mac): **Add app > iOS** with the Runner bundle id, download
   `GoogleService-Info.plist` and add it to `ios/Runner` in Xcode. In Xcode >
   Runner > Signing & Capabilities add **Push Notifications** (Background Modes >
   Remote notifications is already in `Info.plist`). In the Firebase console >
   Project settings > Cloud Messaging, upload an APNs authentication key.
3. `flutter run`. The log no longer says "Push notifications are off". Log in,
   allow notifications, open the alerts page, then menu > **Send test notification**.

Both files are git-ignored: each developer adds their own copy (share them in the
team drive, not in git).

The backend needs `PUSH_PROVIDER=fcm` and the project's service-account file
(backend `docs/PUSH.md`, "Server setup"); with `PUSH_PROVIDER=log` the test
notification is only written to the worker log.

## Tests

`test/push_notifications_test.dart` drives `PushNotifications` with a fake
Firebase: registration, new tokens, permission refused, taps before and after
login, logout (also offline), session expiry, app start without a session,
slow Firebase start and re-registration on resume.
