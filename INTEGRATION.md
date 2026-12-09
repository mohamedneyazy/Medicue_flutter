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
- **Continue with Google** (login and register pages) sends Google's ID token to `POST /auth/google`.
  Someone new gets `GOOGLE_SIGNUP_REQUIRED`, and a sheet asks for their role and consent. If a
  password account already uses the Google email, the server answers `GOOGLE_LINK_NEEDS_PASSWORD`;
  a dialog asks for that password once, with a "Forgot password?" link. After linking, the button
  signs them straight in. `BAD_CREDENTIALS` (wrong password) is shown in the dialog.
- **Push notifications** work once Firebase is set up (`docs/PUSH_SETUP.md`); until then the
  app runs without them.

## Camera (drawer bottle)

The drawer bottle (`hardware_version` `drawer-v1`: one drawer, 4 slots of blister strips, a camera on
top) uploads a photo after every drawer close; the server counts the pills left per slot and decides
the doses. The app shows the results. Shared pieces are in `lib/widgets/camera_widgets.dart`.

| Screen | How to get there | Endpoints |
|---|---|---|
| **Privacy & camera** (`lib/pages/privacy_camera_page.dart`): the photo-consent switch and a plain note (the camera only sees the closed drawer, photos kept 7 days, only the patient sees them, Law 151/2020). Turning it off asks first, because the server deletes every photo. | Patient: Profile tab → Privacy & camera. Also My Bottle → "Turn on photo consent". | `PATCH /users/me {"photo_consent": true\|false}`; `UserOut.photo_consent_at` |
| **My Bottle** (`devices_page.dart`): per bottle a Camera switch and a status line: "Turn on photo consent to use the camera" (with a button to the consent page), "Camera off for this bottle" or "Camera on". Refill shows the refill guide; after saving, a dialog lists every slot's count. | Home → Quick Access → My Bottle, or Profile → My Bottle. | `PATCH /devices/{id} {"camera_enabled": bool}`; `GET /devices/{id}/slots` (`pills_remaining` is the camera's count when the camera is on) |
| **Dose cards** (`patient_dashboard.dart`): badge "Verified by camera" (`verified_by` camera) or "Taken • by bottle" (device); "See photo" on those doses. Doses with `needs_confirmation` (today and the last 7 days) appear at the top of Home under "Please Confirm" as "Did you take your …?" with Yes / No. | Home tab; History tab for the badges. | `POST /doses/{id}/confirm {"taken": bool}` (409 `DOSE_CONFIRMATION_NOT_NEEDED` = already answered) |
| **Dose photo** (`dose_photos_page.dart`): the drawer photo(s) with what the camera saw per slot ("Slot 1 · 9 pills left · bubbles up" / "foil up" / "unreadable"); tap a photo to zoom; "No photo for this dose" when the list is empty. | "See photo" on a dose card, or on a "Please Confirm" card. | `GET /doses/{id}/photos` (patient only) |
| **Notifications** (`notifications_page.dart`): shows the server's `message` for every type (local text if it is missing), with distinct icons/colours for `dose_unconfirmed`, `wrong_slot`, `strip_unreadable`, `possible_double_dose`. Tapping `dose_unconfirmed` asks "Did you take your …?" for the dose in the notification id (`dose_unconfirmed:<dose_id>`); `strip_unreadable` explains "Turn the strip bubbles up, then close the drawer". | Bell icon on Home. | `GET /notifications` |
| **Add Medicine** (`add_medicine_page.dart`): the refill guide (one strip piece per slot, bubbles up, close the drawer fully) under the slot fields; after saving, the slot counts. | Medicines tab → Add New Medicine. | `PUT /devices/{id}/slots/{n}`, `GET /devices/{id}/slots` |
| **Caregiver: patient's day** (`caregiver_dashboard.dart`): the same badges and "Needs confirming" (read-only, "Waiting for the patient to confirm"). No photos: caregivers can't see them. | Caregiver home → a patient. | `GET /caregivers/patients/{id}/doses/today` |

Photo links expire after about 5 minutes. The viewer fetches a fresh list each time it opens and once
more if an image fails to load. With local storage the link is `/api/v1/snapshots/file?token=...` on
the API itself (no auth header needed); with Supabase it is a signed Supabase URL.

The camera status shown is what the app can know: photo consent, then the bottle's `camera_enabled`.
The server-wide `CAMERA_MODE` (off/shadow/on) is not exposed to the app.

## Tests

`flutter test` runs `test/api_client_test.dart`: login, token refresh (including a single shared
refresh), session expiry, error mapping and request shapes; and `test/push_notifications_test.dart`:
phone registration, taps, logout and session expiry with a fake Firebase; and
`test/password_reset_test.dart`: the forgot/reset API calls and the two pages (validation, wrong
code, resend cooldown, rate limiting).
`test/camera_test.dart` covers the camera calls (confirm, photos, photo consent, camera switch), parsing of
the new fields (also from an older server without them), and widget tests for the badges, the confirm
prompt on the dashboard, the photo viewer (empty list, one refetch on a failed image), the consent
switch, the bottle camera switch and the `dose_unconfirmed` notification.
