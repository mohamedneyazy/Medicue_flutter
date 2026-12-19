# MediCue app changelog

## medical-content-v3 (16 Dec 2026)

Fixes from the medical content review, on top of `app-polish-v2`. Checked with Flutter 3.38.10:
`flutter analyze` finds no issues and `flutter test` passes 64 tests (6 new, in
`test/medical_content_test.dart`). The backend's 776 tests pass on PostgreSQL 16.

- **Pills only.** Medicine Type offers Tablet and Capsule only (Syrup, Drops, Injection and Other
  are gone), with a note that the bottle holds tablets and capsules. Picking a catalog medicine
  sets Capsule or Tablet from its form. Catalog search hides anything that isn't a pill, and the
  two inhalers (Ventolin, Symbicort) are removed from `db/seed_catalog.json` (33 items now).
  The seed only adds rows, so a database that already has them keeps them until someone deletes
  them; the app hides them anyway.
- **Strength is picked, not typed.** "Dosage" became "Strength of one pill": an amount from a
  list (0.125 to 1000) and a unit (mg, mcg, g). A catalog medicine fills both in, including
  combination strengths such as 50/1000. Under Pills per Dose the app shows the total, e.g.
  "2 pills × 500 mg = 1000 mg per dose".
- **Catalog warnings are shown** under "Used for:" on Add Medicine, with a short "general
  information only, not medical advice" line.
- **Disclaimer in Settings.** A new About section repeats the disclaimer and the emergency line.
- **Missed-dose advice.** The missed-dose notification now says not to take a double dose and to
  check the leaflet or ask a pharmacist (backend text, plus an app fallback for older servers).
- **Wording.** The splash tagline no longer says "pocket pharmacist". The dose-window error says
  the dose "can no longer be recorded" instead of "can no longer be taken". The low-supply
  setting suggests keeping at least 3 days' worth of pills.

Backend files touched (text only, no API or schema change): `app/services/notification_service.py`,
`app/services/dose_service.py`, `db/seed_catalog.json`.

## app-polish-v2 (13 Dec 2026)

App-only work on top of `integrated-v1`. **No backend change**: every call uses an endpoint that is
already in `docs/openapi.json`. Checked with Flutter 3.38.10: `flutter analyze` finds no issues, and
`flutter test` passes 58 tests: the 41 that were there before and 17 new ones.

### New features

- **Medicine details and editing.** Tap any medicine to open it. You can edit its name, pills per
  dose and notes. You can pause, resume, edit or delete each reminder schedule, and add new
  reminders. The page also shows adherence for the last 30 days, the recent doses and a "Stop this
  medicine" button.
- **Course dates and repeats in Add Medicine.** You can set a start date and an end date, or leave
  the course ongoing. There are shortcuts for 7, 14, 30 and 90 days. You can repeat daily, every
  N days (from 2 to 30) or on chosen weekdays, at 1 to 4 times a day or at your own times. A
  "Remind me" switch replaces the old "As needed" choice.
- **Full Dose History.** You can pick 7, 30 or 90 days, or any range up to 92 days (the backend's
  limit). You can filter by status (taken, late, missed, skipped or pending) and see the counts.
  There is an adherence ring with the on-time %, a breakdown for each medicine (tap one to filter
  by it) and the doses grouped by day.
- **Caregivers can see a patient's history.** The patient page now has Today and History tabs. The
  History tab shows the same full history view.
- **Missed-dose alert switch** on every caregiver link. Patients find it under My Caregivers.
  Caregivers find it on the patient page and in their profile.
- **Settings screen.** Covers snooze, the missed-after time, the low-supply level, the buzzer, the
  LED colour (with a live preview) and quiet hours. The Save button slides up only when something
  has changed.
- **Delete account.** It is in both profiles. The app explains what gets removed, asks you to type
  DELETE, then returns to the login screen.
- **Caregiver profile.** It has an avatar with stats, name and phone editing, alert switches for
  each patient, "stop following" a patient, a copy-my-email button so patients can add you, log
  out and delete account.
- **Richer notifications.** You can switch between All and Unread, and notifications are grouped
  by day. Chips show the patient, medicine, slot and dose time. For `wrong_slot`, the app shows the
  slot that was opened and the slot that was due on a 4-slot map (from `details`). For
  `possible_double_dose`, it explains what to do.
- **Stopped medicines.** They appear in a separate, collapsible list. Their history is kept and
  they open read-only.
- **Personal information** now edits your phone number as well as your name.

### Look and feel

- One app theme (`lib/theme/app_theme.dart`) for buttons, inputs, dialogs, bottom sheets, chips,
  floating snackbars with icons, and a soft slide-and-fade page transition. iOS keeps its native
  back-swipe.
- Animations (`lib/widgets/animations.dart`):
  - lists fade in one item after another;
  - cards shrink slightly when pressed;
  - progress rings and numbers count up;
  - adherence bars grow in;
  - the medicine icon flies into the details page (hero);
  - tabs cross-fade;
  - a check mark pops with a burst and a haptic tap when a dose is marked as taken.

  Every animation runs once and stops, so tests can still use `pumpAndSettle`.
- Home has a 7-day strip of coloured dots, a 🔥 streak badge, an "in 1 h 20 min / due now"
  countdown on the next dose, and an all-done card.
- New empty states with an icon, a short message and an action. Shimmer placeholders while lists
  load. A friendlier error screen with a retry button.
- Profile pages have a header with initials and small stats.
- The splash screen now has "I already have an account · Log In", so returning users don't have
  to go through sign-up.
- Skipping a dose now asks first.

### Cleanup

- Removed the DoseIQ leftovers: `DoseIQApp` is now `MediCueApp`, `DoseLogo` is now
  `MediCueLogo`, and the unused `doseiq_logo.png` is gone.
- The app shows the name **MediCue** on Android, iOS, web and Windows (it showed "mediguard").
- Removed an unused-code warning in the splash screen (the login link now uses that code).

### Guesses to check (no answer in the code)

1. **LED colours.** The backend accepts any lower-case colour name. I offer blue, cyan, green,
   yellow, orange, red, pink, purple and white. Check which ones the bottle firmware supports.
2. **Package IDs are unchanged.** `com.example.mediguard` and the Dart package `mediguard` stay
   as they are. Renaming them would make the app install as a new app and would break the test
   imports. Only the name users see changed.
3. **Streak rule.** A day counts when at least one dose was taken and no dose was missed. Skipped
   doses don't break the streak. Today counts once all of today's doses are taken.
4. **New courses can't start in the past.** An existing schedule keeps its start date when edited.
5. **One repeat mode at a time** in the editor: Daily, Interval (every N days) or Some days. The
   backend can combine an interval with weekdays. An existing schedule that uses both opens as
   "Some days", and saving it from the app sets it back to every week on those days.
6. **"Delete" on a schedule** calls `DELETE /schedules/{id}`. The backend stops the schedule and
   keeps its past doses, so the schedule stays in the list as "Paused".

### Still needs the backend

Push notifications outside the app, and a caregiver invite-and-accept flow.
