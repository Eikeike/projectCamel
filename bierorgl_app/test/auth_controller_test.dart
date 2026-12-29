import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/auth_repository.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_refresh_test.dart' show FakeAdapter, MemoryStorage, json;

String jwt(Map<String, dynamic> claims) {
  String b(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${b({'alg': 'none'})}.${b(claims)}.sig';
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

void main() {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  late DatabaseHelper db;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    db = DatabaseHelper.forTesting(inMemoryDatabasePath);
    await db.database; // opening it the first time takes a moment
  });
  tearDown(() => db.close());

  test('startup with expired refresh token -> login + notice, tokens cleared',
      () async {
    final storage = MemoryStorage({
      'access_token': jwt({'user_id': 'u1', 'exp': now - 100}),
      'refresh_token': jwt({'exp': now - 10}),
    });
    final container = ProviderContainer(overrides: [
      databaseHelperProvider.overrideWithValue(db),
      authRepositoryProvider.overrideWithValue(AuthRepository(storage: storage)),
    ]);
    addTearDown(container.dispose);

    container.read(authControllerProvider);
    await settle();

    final s = container.read(authControllerProvider);
    expect(s.isLoading, isFalse);
    expect(s.isAuthenticated, isFalse);
    expect(s.notice, sessionExpiredMessage);
    expect(storage.data, isEmpty);

    container.read(authControllerProvider.notifier).consumeNotice();
    expect(container.read(authControllerProvider).notice, isNull);
  });

  test('rejected refresh on an API call -> state logged out with notice',
      () async {
    final storage = MemoryStorage({
      'access_token': jwt({'user_id': 'u1', 'exp': now + 3600}),
      'refresh_token': jwt({'exp': now + 3600}),
    });
    late ProviderContainer container;
    final dio = Dio(BaseOptions(baseUrl: 'http://test'))
      ..httpClientAdapter = FakeAdapter((o) async => json(401, {}));
    final authDio = Dio(BaseOptions(baseUrl: 'http://test'))
      ..httpClientAdapter = FakeAdapter((o) async => json(401, {}));
    final repo = AuthRepository(
      storage: storage,
      dio: dio,
      authDio: authDio,
      onSessionExpired: () =>
          container.read(authControllerProvider.notifier).handleSessionExpired(),
    );
    container = ProviderContainer(
        overrides: [
          databaseHelperProvider.overrideWithValue(db),
          authRepositoryProvider.overrideWithValue(repo),
        ]);
    addTearDown(container.dispose);

    container.read(authControllerProvider);
    await settle();
    expect(container.read(authControllerProvider).isAuthenticated, isTrue);

    await expectLater(repo.get('/api/anything/'), throwsA(isA<DioException>()));

    final s = container.read(authControllerProvider);
    expect(s.isAuthenticated, isFalse);
    expect(s.notice, sessionExpiredMessage);
  });

  test('manual logout sets no notice', () async {
    final storage = MemoryStorage({
      'access_token': jwt({'user_id': 'u1', 'exp': now + 3600}),
      'refresh_token': jwt({'exp': now + 3600}),
    });
    final container = ProviderContainer(overrides: [
      databaseHelperProvider.overrideWithValue(db),
      authRepositoryProvider.overrideWithValue(AuthRepository(storage: storage)),
    ]);
    addTearDown(container.dispose);
    container.read(authControllerProvider);
    await settle();

    await container.read(authControllerProvider.notifier).logout();

    final s = container.read(authControllerProvider);
    expect(s.isAuthenticated, isFalse);
    expect(s.notice, isNull);
  });
}
