# Passenger App

Flutter application for passengers to:

- browse routes and available buses
- track a selected bus on a map
- view ETA and next stop
- enable stop alerts

## Prerequisites

- Flutter SDK (stable channel)
- Dart SDK compatible with the project (`sdk: ^3.11.1`)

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

- Replace polling-only updates with optional push/realtime stream for better battery/network usage.
- Add offline-safe state handling for route/bus snapshots.
- Add error telemetry and crash reporting.
- Add localization strategy for all user-facing copy.
- Add explicit API timeout/retry strategy and user-friendly connectivity states.

## Refactor Roadmap (Recommended Before Scale)

Current implementation is centralized in `lib/main.dart`. For production maintainability, split by feature:

- `lib/app/` for app bootstrap and themes
- `lib/features/routes/` for route listing/search
- `lib/features/buses/` for bus selection and status
- `lib/features/eta/` for ETA and alert logic
- `lib/features/map/` for map and marker rendering
- `lib/shared/` for API client, DTOs/models, reusable UI components

Suggested first step: extract API communication to a typed service layer and decouple UI widgets from raw JSON maps.
