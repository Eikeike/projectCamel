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

## Environments: dev, prod, local

Which backend a build talks to is fixed **at build time** with `APP_ENV`
(`lib/core/environment.dart`). There is no switch inside the app, so a store
build can't end up on dev.

| `APP_ENV` | Backend | Use for |
| --- | --- | --- |
| `prod` | `https://api.bierorgl.de` | store builds, real data |
| `dev` | `https://dev.api.bierorgl.de` | development, colleagues testing (copy of prod data, sends no mail) |
| `local` | `API_BASE_URL` (default `http://localhost:8000`) | a backend running on your machine |

**Without `APP_ENV`: `flutter run` (debug) uses dev, `flutter build … --release` uses prod.**
So forgetting the flag never touches real data while developing, and never ships dev to users.

Switching in VS Code: pick **bierorgl_app (dev)**, **(prod)** or **(local backend)** in the
Run and Debug dropdown (`.vscode/launch.json` in projectCamel, gitignored). Switching needs a
full restart (stop + run), not hot reload/restart. From the terminal:

```sh
flutter run --dart-define-from-file=config/secrets.json --dart-define=APP_ENV=prod
# an internal release build against dev, e.g. TestFlight for colleagues:
flutter build ipa --release --dart-define-from-file=config/secrets.json --dart-define=APP_ENV=dev
```

Each environment has its **own local database and login** on the device: dev and local
use `bierorglDB_dev.db` / `bierorglDB_local.db` and prefixed token keys; prod keeps the
original names, so existing installs are unaffected. Switching therefore means a separate
login per environment, and runs recorded against dev can never be uploaded to prod.

The app refuses to start on a misconfigured build: an unknown `APP_ENV`, or
`API_BASE_URL` together with `dev`/`prod` (those URLs are fixed). The startup log
prints `APP_ENV=… -> <url>`.

## Running against a local backend

Start the API (in trichter-api) so it listens on all interfaces:

```bash
DJANGO_SETTINGS_MODULE=trichter_api.settings.dev uv run python trichter_api/manage.py runserver 0.0.0.0:8000
```

Then use `APP_ENV=local` and point `API_BASE_URL` at it:

| Device | `--dart-define=API_BASE_URL=...` |
| --- | --- |
| iOS simulator | `http://localhost:8000` |
| Android emulator | `http://10.0.2.2:8000` |
| Phone on the same Wi-Fi | `http://<your Mac's IP>:8000` (`ipconfig getifaddr en0`) |

```bash
flutter run --dart-define-from-file=config/secrets.json --dart-define=APP_ENV=local --dart-define=API_BASE_URL=http://localhost:8000
```

Plain `http://` is allowed in Android debug builds only (`android/app/src/debug/AndroidManifest.xml`). iOS allows it for IP addresses and localhost.

The local database is separate from the live one, so use an account registered locally, or restore a copy of the live DB into your local Postgres.

## iOS release via Xcode

Xcode's Archive reads the keys and the version from `ios/Flutter/Generated.xcconfig`
(gitignored), not from `pubspec.yaml`. Regenerate it before every archive:

```sh
flutter build ios --config-only --release --dart-define-from-file=config/secrets.json
```

Without `APP_ENV` this archive talks to **prod**. `Generated.xcconfig` also stores
`APP_ENV`: after generating a dev build (`--dart-define=APP_ENV=dev`) for colleagues, run
the command above again before archiving for the store, or the store build points at dev.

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

## Guests

People without an account can take part as guests. A guest is a server-side
dummy user (`is_guest`, no login possible), created in-app via
`POST /api/guests/` and synced to all devices like any other user, so guest
sessions are visible to everyone.

Moving a guest's sessions to a real account is done **manually**: edit the
session and change "Getrichtert von" to the real user.

### TODO (future feature): claiming guest sessions

Let a guest who later registers take over their old sessions themselves,
instead of someone editing each session by hand. Idea:

- Creating a guest also generates a single-use claim code, shown once to the
  person who created the guest.
- After signup the guest enters the code ("Gast-Sessions übernehmen"); the
  server reassigns all of that guest's sessions to the claimer, sets
  `claimed_by` on the guest, and logs the changes so every device updates.
- Claimed guests stay as inactive records and are hidden from the user picker.
- The host/event owner must not be able to reassign sessions on their own;
  only the claimant decides.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
