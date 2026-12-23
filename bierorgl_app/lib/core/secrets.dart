import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// API keys from the gitignored `config/secrets.json` (see README).
///
/// The file is bundled as an asset, so every build that has it locally gets
/// the keys, whether started with `flutter run`, from Xcode or Android
/// Studio. A value passed with `--dart-define`/`--dart-define-from-file`
/// takes precedence (e.g. CI without the file).
class Secrets {
  Secrets._();

  static const assetPath = 'config/secrets.json';
  static const _cartoFromDefine = String.fromEnvironment('CARTO_API_KEY');

  static String _cartoApiKey = _cartoFromDefine;

  /// CARTO basemap key; empty if none was provided.
  static String get cartoApiKey => _cartoApiKey;

  /// Call once in main() after `WidgetsFlutterBinding.ensureInitialized()`.
  static Future<void> load({AssetBundle? bundle}) async {
    if (_cartoFromDefine.isNotEmpty) {
      _cartoApiKey = _cartoFromDefine;
      return;
    }
    try {
      final json = await (bundle ?? rootBundle).loadString(assetPath);
      final key = (jsonDecode(json) as Map<String, dynamic>)['CARTO_API_KEY'];
      _cartoApiKey = key is String ? key : '';
    } catch (_) {
      _cartoApiKey = ''; // file missing or invalid
    }
    if (_cartoApiKey.isEmpty) {
      debugPrint('WARNING: no CARTO_API_KEY, maps will not load. '
          'Create $assetPath (see README).');
    }
  }
}
