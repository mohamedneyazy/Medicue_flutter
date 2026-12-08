# MediCue app ↔ backend integration (`integrated-v1`)

The app now talks to the MediCue FastAPI backend (`medicue_backend`, branch `backend-v1`).
Every screen shows real data. Nothing is hard-coded any more.

## Run it

1. Start the backend (in the backend repo):

   ```bash
   alembic upgrade head
   python -m scripts.seed          # prints test bottles with their pairing codes
   uvicorn app.main:app --host 0.0.0.0 --port 8000
   python -m app.worker            # second terminal: creates doses, marks missed ones
   ```

2. Run the app:

   | Where the app runs | Command |
   |---|---|
   | Android emulator | `flutter run` (uses `http://10.0.2.2:8000/api/v1`) |
   | Chrome / Windows / iOS simulator | `flutter run` (uses `http://127.0.0.1:8000/api/v1`) |
   | Real phone on the same Wi-Fi | `flutter run --dart-define=API_BASE_URL=http://<laptop-ip>:8000/api/v1` |

   Debug Android builds allow plain HTTP. Release builds need the backend on HTTPS.

## Where things are

| File | What it does |
|---|---|
| `lib/config.dart` | Backend address (`API_BASE_URL`). |
| `lib/api/api_client.dart` | HTTP client: adds the token, refreshes it on 401, turns error bodies into `ApiException`. |
| `lib/api/token_store.dart` | Keeps the refresh token in secure storage ("Remember me"). |
| `lib/api/medicue_api.dart` | One typed method per backend endpoint. |
| `lib/models/models.dart` | Dart classes for the backend's JSON. |
| `lib/services/app_session.dart` | Signed-in user, login/register/logout, auto-login on start. |
| `lib/pages/home_router.dart` | Patient → `PatientDashboard`, caregiver → `CaregiverDashboard`. |
| `lib/services/push_notifications.dart` | Phone push: register the phone after login, remove it before logout, open the feed on tap. |
| `lib/services/firebase_push_platform.dart` | Firebase Cloud Messaging and the Android `medicue_alerts` channel. Setup: `docs/PUSH_SETUP.md`. |

## Rules worth knowing

- **Reminders need a bottle.** A schedule belongs to a bottle slot, so "Add Medicine" puts
  the medicine in a free slot and then creates the schedule. With no bottle paired, the medicine
  is saved without reminders.
- **Times:** the backend stores UTC. The app shows `toLocal()` and sends reminder times as
  `"HH:MM"` in the patient's timezone, which is taken from the phone at sign-up.
- **Errors:** the backend's `detail` text is written for users. The app shows it as is.
- **Forgot password** (`lib/pages/password_pages.dart`): the email page calls
  `POST /auth/forgot-password`, which always answers 202 (it never says whether the email has an
  account) and emails a 6-digit code through Brevo. The reset page takes the code and the new
  password (same rules as sign-up: 8+ characters, at most 72 bytes) and calls
  `POST /auth/reset-password`. On success the backend logs the account out everywhere and the app
  returns to login with the email filled in. A wrong or expired code (`INVALID_RESET_CODE`) is shown
  under the form; `RATE_LIMITED` asks the user to wait. "Resend code" is disabled for 30 seconds
  after each code (the backend sends at most 3 codes per account per hour).
  Without `BREVO_API_KEY` in the backend's `.env` no email is sent: the code is in the API log.
- **Not wired up in the app yet:** Google sign-in. That button says so.
- **Push notifications** work once Firebase is set up (`docs/PUSH_SETUP.md`); until then the
  app runs without them.

## Tests

`flutter test` runs `test/api_client_test.dart`: login, token refresh (including a single shared
refresh), session expiry, error mapping and request shapes; and `test/push_notifications_test.dart`:
phone registration, taps, logout and session expiry with a fake Firebase; and
`test/password_reset_test.dart`: the forgot/reset API calls and the two pages (validation, wrong
code, resend cooldown, rate limiting).
