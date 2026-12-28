import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/token_storage.dart';
import 'package:project_camel/repositories/auth_repository.dart';

class MemoryStorage implements TokenStorage {
  final Map<String, String> data;
  MemoryStorage([Map<String, String>? initial]) : data = {...?initial};

  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
}

/// Routes requests to a handler; throws DioException like a real adapter.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions o) handler;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? _,
      Future<void>? __) {
    calls++;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody json(int status, Map<String, dynamic> body) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

DioException timeout(RequestOptions o) =>
    DioException(requestOptions: o, type: DioExceptionType.connectionTimeout);

/// Builds a repo whose /api/data always 401s (access token "expired") and
/// whose refresh endpoint behaves as given.
({AuthRepository repo, MemoryStorage storage, List<int> expired}) build(
    Future<ResponseBody> Function(RequestOptions o) refreshHandler) {
  final storage =
      MemoryStorage({'access_token': 'old-access', 'refresh_token': 'old-refresh'});
  final expired = <int>[];

  final dio = Dio(BaseOptions(baseUrl: 'http://test'));
  dio.httpClientAdapter = FakeAdapter((o) async {
    if (o.headers['Authorization'] == 'Bearer new-access') {
      return json(200, {'ok': true});
    }
    return json(401, {'detail': 'token expired'});
  });
  final authDio = Dio(BaseOptions(baseUrl: 'http://test'));
  authDio.httpClientAdapter = FakeAdapter(refreshHandler);

  final repo = AuthRepository(
    storage: storage,
    dio: dio,
    authDio: authDio,
    onSessionExpired: () => expired.add(1),
  );
  return (repo: repo, storage: storage, expired: expired);
}

/// Records the request bodies; the first request gets a 401.
class _UploadAdapter implements HttpClientAdapter {
  final bodies = <List<int>>[];
  final contentTypes = <Object?>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body,
      Future<void>? _) async {
    bodies.add([await for (final chunk in body!) ...chunk]);
    contentTypes.add(options.headers[Headers.contentTypeHeader]);
    return options.headers['Authorization'] == 'Bearer new-access'
        ? json(200, {'avatar_version': 'v1'})
        : json(401, {'detail': 'token expired'});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('an upload is sent again in full after a token refresh', () async {
    final adapter = _UploadAdapter();
    final repo = AuthRepository(
      storage: MemoryStorage(
          {'access_token': 'old-access', 'refresh_token': 'old-refresh'}),
      dio: Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = adapter,
      authDio: Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = FakeAdapter((o) async =>
            json(200, {'access': 'new-access', 'refresh': 'new-refresh'})),
    );
    final image = Uint8List.fromList(List.generate(3000, (i) => i % 256));

    final response = await repo.putBytes('/api/users/u1/avatar/', image,
        contentType: 'image/jpeg');

    expect(response.data, {'avatar_version': 'v1'});
    expect(adapter.bodies, [image, image]);
    expect(adapter.contentTypes, ['image/jpeg', 'image/jpeg']);
  });

  test('(a) refresh answered 401 -> tokens cleared, session expired once',
      () async {
    final t = build((o) async => json(401, {'detail': 'blacklisted'}));

    await expectLater(
      t.repo.get('/api/sync/'),
      throwsA(isA<DioException>()
          .having((e) => e.response?.statusCode, 'status', 401)),
    );

    expect(t.storage.data, isEmpty);
    expect(t.expired, hasLength(1));
  });

  test('(a2) concurrent calls with rejected refresh expire session only once',
      () async {
    final t = build((o) async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return json(401, {});
    });

    await Future.wait([
      t.repo.get('/api/a').catchError((_) => Response(requestOptions: RequestOptions())),
      t.repo.get('/api/b').catchError((_) => Response(requestOptions: RequestOptions())),
    ]);

    expect(t.expired, hasLength(1));
  });

  test('(b) refresh times out -> tokens kept, no session expiry, network error',
      () async {
    final t = build((o) async => throw timeout(o));

    await expectLater(
      t.repo.get('/api/sync/'),
      throwsA(isA<DioException>()
          .having((e) => e.type, 'type', DioExceptionType.connectionError)
          .having((e) => e.response, 'response', isNull)),
    );

    expect(t.storage.data['access_token'], 'old-access');
    expect(t.storage.data['refresh_token'], 'old-refresh');
    expect(t.expired, isEmpty);
  });

  test('(b2) refresh answered 500 is transient -> tokens kept', () async {
    final t = build((o) async => json(500, {}));
    await expectLater(t.repo.get('/api/sync/'), throwsA(isA<DioException>()));
    expect(t.storage.data, isNotEmpty);
    expect(t.expired, isEmpty);
  });

  test('(c) any authenticated call (post, not sync) triggers same logout',
      () async {
    final t = build((o) async => json(400, {'detail': 'invalid'}));

    await expectLater(
        t.repo.post('/api/events/', data: {'name': 'x'}), throwsA(isA<DioException>()));

    expect(t.storage.data, isEmpty);
    expect(t.expired, hasLength(1));
  });

  test('successful refresh persists rotated refresh token and retries',
      () async {
    final t = build((o) async => json(
        200, {'access': 'new-access', 'refresh': 'new-refresh'}));

    final res = await t.repo.get('/api/sync/');

    expect(res.statusCode, 200);
    expect(t.storage.data['refresh_token'], 'new-refresh');
    expect(t.expired, isEmpty);
  });

  test('isStoredRefreshTokenExpired reads exp claim', () async {
    String jwt(int exp) {
      String b(Object o) =>
          base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      return '${b({'alg': 'none'})}.${b({'exp': exp})}.sig';
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    AuthRepository repoWith(String? token) => AuthRepository(
          storage: MemoryStorage({if (token != null) 'refresh_token': token}),
        );

    expect(await repoWith(jwt(now - 10)).isStoredRefreshTokenExpired(), isTrue);
    expect(await repoWith(jwt(now + 3600)).isStoredRefreshTokenExpired(), isFalse);
    expect(await repoWith('garbage').isStoredRefreshTokenExpired(), isFalse);
    expect(await repoWith(null).isStoredRefreshTokenExpired(), isFalse);
  });
}
