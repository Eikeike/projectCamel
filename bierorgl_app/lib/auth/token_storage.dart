import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:project_camel/core/environment.dart';

abstract class TokenStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class MobileTokenStorage implements TokenStorage {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class WebTokenStorage implements TokenStorage {
  @override
  Future<String?> read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  @override
  Future<void> write(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  @override
  Future<void> delete(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

/// Prefixes every key, so each environment has its own login: a dev token is
/// never sent to prod and vice versa.
class NamespacedTokenStorage implements TokenStorage {
  NamespacedTokenStorage(this._inner, this._prefix);

  final TokenStorage _inner;
  final String _prefix;

  @visibleForTesting
  String keyFor(String key) => '$_prefix$key';

  @override
  Future<String?> read(String key) => _inner.read(keyFor(key));

  @override
  Future<void> write(String key, String value) =>
      _inner.write(keyFor(key), value);

  @override
  Future<void> delete(String key) => _inner.delete(keyFor(key));
}

TokenStorage createTokenStorage() {
  final TokenStorage storage =
      kIsWeb ? WebTokenStorage() : MobileTokenStorage();
  // Prod keeps the original key names, so existing installs stay logged in.
  if (AppEnvironment.isProd) return storage;
  return NamespacedTokenStorage(storage, '${AppEnvironment.current.name}.');
}
