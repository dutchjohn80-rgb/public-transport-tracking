# Driver App

Flutter application used by drivers to:

- authenticate with backend
- start/end trips
- publish GPS locations (manual + auto mode)
- report incidents

## Prerequisites

- Flutter SDK (stable channel)
- Dart SDK compatible with the project (`sdk: ^3.11.1`)
- Android Studio/Xcode depending on target device

## Setup

1. Install packages:
   ```bash
   flutter pub get
   ```
2. Run static analysis:
   ```bash
   flutter analyze
   ```
3. Run tests:
   ```bash
   flutter test
   ```

## Run App

```bash
flutter run
```

Set backend URL in the app UI (`Backend API URL`) depending on target:

- Android emulator: `http://10.0.2.2:8000/api`
- iOS simulator: `http://127.0.0.1:8000/api`
- Physical device: `http://<your-lan-ip>:8000/api`

## Production Build

- Android APK:
  ```bash
  flutter build apk --release
  ```
- Android App Bundle:
  ```bash
  flutter build appbundle --release
  ```
- iOS:
  ```bash
  flutter build ios --release
  ```

## Production Hardening Checklist

- Move default credentials out of source and use secure onboarding/login flow only.
- Store auth tokens in secure storage (for example `flutter_secure_storage`) instead of plain preferences.
- Add retry/backoff policy for failed network calls and GPS uploads.
- Add crash reporting and analytics (for example Firebase Crashlytics).
- Add background execution validation for both Android and iOS policies.

## Refactor Roadmap (Recommended Before Scale)

Current implementation is intentionally compact in `lib/main.dart`. For production maintenance, split by feature:

- `lib/app/` for `MaterialApp`, theme, routing
- `lib/features/auth/` for login/logout
- `lib/features/trips/` for trip lifecycle
- `lib/features/location/` for GPS service + queueing
- `lib/features/incidents/` for incident reporting
- `lib/shared/` for API client, models, widgets, constants

Suggested first step: extract HTTP calls and JSON decoding into a dedicated API client service, then migrate one feature at a time.
