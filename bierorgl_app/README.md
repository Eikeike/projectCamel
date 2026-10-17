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

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
