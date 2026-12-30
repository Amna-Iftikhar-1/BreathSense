# BreathSense Flutter App

Android app for the BreathSense breath screening system. See the main [README](../../README.md) for the full project.

## Screens
- **Register / Login**: Firebase e-mail and password accounts
- **Home**: START TEST and RESET, live test status, sensor readings, result card, data collection mode
- **History**: the user's previous tests, newest first
- **Profile**: account details, sensor information and medical disclaimer

## Run
```bash
flutter pub get
flutter run
flutter build apk --release   # output: build/app/outputs/flutter-apk/app-release.apk
```

The app connects to Firebase through `lib/firebase_options.dart` and `android/app/google-services.json`.
