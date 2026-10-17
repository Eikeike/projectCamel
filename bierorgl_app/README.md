# project_camel

An App for excessive funnel-drinking

## Secrets / API keys

API keys are not in the repo. Copy the example and fill in the real values:

```sh
cp config/secrets.example.json config/secrets.json
```

Then pass the file to every `flutter run` / `flutter build` (Android and iOS):

```sh
flutter run --dart-define-from-file=config/secrets.json
flutter build apk --release --dart-define-from-file=config/secrets.json
flutter build ipa --release --dart-define-from-file=config/secrets.json
```

Without it the map shows CARTO's "API KEY REQUIRED" tiles.

## iOS release via Xcode

Xcode's Archive reads the keys and the version from `ios/Flutter/Generated.xcconfig`
(gitignored), not from `pubspec.yaml`. Regenerate it before every archive:

```sh
flutter build ios --config-only --release --dart-define-from-file=config/secrets.json
```

This can also auto-migrate `ios/Runner/AppDelegate.swift`, `Info.plist` and
`AppFrameworkInfo.plist` (UIScene lifecycle). To keep the current setup, undo that:

```sh
git checkout -- ios/Runner/AppDelegate.swift ios/Runner/Info.plist ios/Flutter/AppFrameworkInfo.plist
```

Then in Xcode: open `ios/Runner.xcworkspace` → Product → Archive → Distribute App →
App Store Connect (needed for external/public-link TestFlight testers).

Any later `flutter run` / `flutter build ios` / `flutter pub get` without the flag
rewrites `Generated.xcconfig` without the keys, so rerun the command above.

An existing archive can be uploaded again without rebuilding: Window → Organizer →
Archives → select it → Distribute App. Bump the build number (`version: x.y.z+N` in
`pubspec.yaml`) for each new upload; App Store Connect rejects duplicates.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
