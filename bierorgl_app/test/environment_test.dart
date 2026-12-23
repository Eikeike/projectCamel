import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/token_storage.dart';
import 'package:project_camel/core/environment.dart';

class _MemoryStorage implements TokenStorage {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

void main() {
  // `flutter test` runs as a debug build without APP_ENV.
  test('debug builds default to dev, never prod', () {
    expect(AppEnvironment.current, AppEnvironment.dev);
    expect(AppEnvironment.isProd, isFalse);
    expect(AppEnvironment.baseUrl, 'https://dev.api.bierorgl.de');
    expect(AppEnvironment.storageSuffix, '_dev');
    expect(AppEnvironment.validate, returnsNormally);
  });

  test('non-prod tokens live under their own keys', () async {
    final inner = _MemoryStorage();
    final dev = NamespacedTokenStorage(inner, 'dev.');
    await dev.write('access_token', 'dev-token');

    expect(inner.values, {'dev.access_token': 'dev-token'});
    expect(await inner.read('access_token'), isNull); // prod's key untouched
    expect(await dev.read('access_token'), 'dev-token');
    await dev.delete('access_token');
    expect(inner.values, isEmpty);
  });

  test('createTokenStorage namespaces outside prod', () {
    expect(createTokenStorage(), isA<NamespacedTokenStorage>());
  });
}
