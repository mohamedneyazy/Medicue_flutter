# Backup for the discussion: the app with a laptop server

Use this when the hosted server or the internet doesn't work on the day. The app then talks to the
backend on your laptop over your own Wi-Fi. It is an extra app build; the normal release build doesn't
change.

## Why a special build

A release of the app refuses a plain `http://` address: it only shows "This app can't be used"
(`AppConfig.isInsecureRelease` in `lib/config.dart`). A laptop has no certificate for `https://`. Don't
switch that protection off in the release. Use the **profile** build instead:

| Build | Plain HTTP | Use it for |
|---|---|---|
| `--release` | refused | the real app, with an `https://` server |
| `--profile` | allowed | **the laptop backup**: as fast as a release, named "MediCue Laptop" on the phone |
| `--debug` | allowed | development only, slow |

The check is in the app itself, because Android's own setting (`usesCleartextTraffic`) doesn't cover the
connections of a Flutter app.

## 1. The network (once)

University Wi-Fi often stops phones and laptops from seeing each other. Use the laptop's own hotspot:

1. Windows Settings > Network & Internet > **Mobile hotspot** > On. If Windows says it needs a
   connection to share, connect the laptop to any Wi-Fi first.
2. Connect the phone (and the bottle) to that hotspot. The ESP32 needs the **2.4 GHz** band.
3. Find the laptop's address: `ipconfig`, the IPv4 address of the hotspot. With the Windows hotspot it is
   normally `192.168.137.1` every time, so you can build the app at home.

## 2. The server on the laptop

In the backend repo, with its `.env` ready:

```bash
uvicorn app.main:app --host 0.0.0.0 --port 8000
python -m app.worker            # in a second terminal
```

`--host 0.0.0.0` lets the phone in. If Windows asks about the firewall, allow **private** networks only.
Without internet the database must be on the laptop too, not on Supabase.

Check it: open `http://192.168.137.1:8000/docs` in the **phone's browser**. If that page doesn't open, the
app won't work either: check the hotspot and the firewall first.

## 3. The app

In this repo, with your laptop's address:

```bash
flutter build apk --profile --target-platform android-arm64 --dart-define=API_BASE_URL=http://192.168.137.1:8000/api/v1
```

The file is `build/app/outputs/flutter-apk/app-profile.apk`. Copy it to the phone and open it, or use
`adb install -r build/app/outputs/flutter-apk/app-profile.apk`.

- The first build can take more than 10 minutes. Build it at home, not on the day.
- The address is fixed in the build. Another address needs another build.
- It has the same app id as the normal app, so it **replaces** it on that phone (and the other way round).
  Best use a second phone. Log in again after you switch, because the server is another one.
- If Android refuses to install it, the app on the phone was signed on another computer: uninstall that
  one first.

The bottle needs the same address: `SERVER` in its `settings.h`, for example
`http://192.168.137.1:8000`.

## Stay safe

- Plain HTTP isn't encrypted: anybody on the same Wi-Fi could read passwords and medicines. Use it only
  on your own hotspot, with a password, and only with **demo accounts**.
- Don't share this APK and don't put it in a store or a GitHub release. It is also "debuggable": a computer
  connected by USB can read the app's data on that phone.
- After the discussion, uninstall it and turn off the hotspot.

## Without internet

Works: login with email and password, medicines, doses, reminders on the phone, the bottle, the camera
test. Doesn't work: "Continue with Google", push notifications, password reset by email, and photos if
the server keeps them in Supabase.
