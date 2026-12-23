import 'package:flutter/foundation.dart';

/// Which backend this build talks to.
///
/// Fixed at build time, there is no switch inside the app, so a store build
/// can never be pointed at dev. Pick it with `--dart-define=APP_ENV=...`:
///
/// | APP_ENV | backend                         |
/// |---------|---------------------------------|
/// | `prod`  | https://api.bierorgl.de         |
/// | `dev`   | https://dev.api.bierorgl.de     |
/// | `local` | `API_BASE_URL`, default http://localhost:8000 |
///
/// Without APP_ENV: release builds use prod, debug/profile builds use dev,
/// so forgetting the flag never touches real data during development and
/// never ships dev to users. Passing only `API_BASE_URL` means `local`.
///
/// Each non-prod environment keeps its own local database and login, so data
/// recorded against dev can never be uploaded to prod (see [storageSuffix]).
enum AppEnvironment {
  prod,
  dev,
  local;

  static const _requested = String.fromEnvironment('APP_ENV');
  static const _baseUrlOverride = String.fromEnvironment('API_BASE_URL');

  static const String _resolved = _requested != ''
      ? _requested
      : _baseUrlOverride != ''
          ? 'local'
          : kReleaseMode
              ? 'prod'
              : 'dev';

  /// The environment of this build. An invalid APP_ENV maps to dev here
  /// (the harmless side), and [validate] stops the app at startup.
  static const AppEnvironment current = _resolved == 'prod'
      ? prod
      : _resolved == 'local'
          ? local
          : dev;

  static const String baseUrl = _resolved == 'prod'
      ? 'https://api.bierorgl.de'
      : _resolved == 'local'
          ? (_baseUrlOverride != '' ? _baseUrlOverride : 'http://localhost:8000')
          : 'https://dev.api.bierorgl.de';

  static const bool isProd = _resolved == 'prod';

  /// Appended to local storage names (database file, token keys). Empty for
  /// prod, so existing installs keep their data and login.
  static const String storageSuffix = isProd ? '' : '_$_resolved';

  /// Fails fast on a misconfigured build instead of silently using the
  /// wrong backend. Call once at the very start of main().
  static void validate() {
    const valid = {'prod', 'dev', 'local'};
    if (!valid.contains(_resolved)) {
      throw StateError(
          'APP_ENV="$_requested" is invalid; use one of ${valid.join(', ')}.');
    }
    if (_baseUrlOverride != '' && _resolved != 'local') {
      throw StateError('API_BASE_URL is only allowed with APP_ENV=local '
          '(got APP_ENV=$_resolved). Dev and prod URLs are fixed.');
    }
  }
}
