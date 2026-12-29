import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/core/error_text.dart';
import 'package:project_camel/main.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/auth_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/screens/login_screen.dart';
import 'package:project_camel/screens/register_screen.dart';
import 'package:project_camel/services/account_service.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/invite_link.dart';
import 'package:project_camel/theme/theme_provider.dart';
import 'package:project_camel/widgets/username_button.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_refresh_test.dart' show FakeAdapter, MemoryStorage, json, timeout;
import 'sync_service_test.dart' show FakeApi, httpError, localSession;

class _NoSync implements AutoSyncController {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Accepts every name but "vergeben".
class _Account implements AccountService {
  final names = <String>[];
  Object? error;

  @override
  Future<void> changeUsername(String userId, String name) async {
    if (error != null) throw error!;
    if (name == 'vergeben') throw httpError(400, '/api/auth/user/');
    names.add(name);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('login screen', () {
    late Future<ResponseBody> Function(RequestOptions o) server;

    /// The real app, logged out.
    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final authDio = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = FakeAdapter((o) => server(o));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          autoSyncControllerProvider.overrideWithValue(_NoSync()),
          appLinksProvider.overrideWithValue(const Stream.empty()),
          authRepositoryProvider.overrideWithValue(
              AuthRepository(storage: MemoryStorage(), authDio: authDio)),
        ],
        child: const MyApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
    }

    Future<void> login(WidgetTester tester) async {
      await tester.enterText(
          find.widgetWithText(TextField, 'E-Mail'), 'tim@example.com');
      await tester.enterText(
          find.widgetWithText(TextField, 'Passwort'), 'falsch');
      await tester.tap(find.text('Login'));
    }

    testWidgets('says that the password is wrong and keeps the input',
        (tester) async {
      final answer = Completer<ResponseBody>();
      server = (_) => answer.future;
      await open(tester);
      await login(tester);
      await tester.pump();
      // Still the same screen while the server is thinking.
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      answer.complete(json(400, {
        'non_field_errors': ['Unable to log in with provided credentials.']
      }));
      await tester.pumpAndSettle();
      expect(find.text('E-Mail oder Passwort ist falsch.'), findsOneWidget);
      expect(find.text('tim@example.com'), findsOneWidget);

      // The second time as well.
      ScaffoldMessenger.of(tester.element(find.byType(LoginScreen)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(find.text('E-Mail oder Passwort ist falsch.'), findsNothing);
      server = (_) async => json(400, {});
      await tester.tap(find.text('Login'));
      await tester.pumpAndSettle();
      expect(find.text('E-Mail oder Passwort ist falsch.'), findsOneWidget);
    });

    testWidgets('does not blame the password if there is no connection',
        (tester) async {
      server = (o) => throw timeout(o);
      await open(tester);
      await login(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
    });

    testWidgets('leaves errors of the registration to that screen',
        (tester) async {
      server = (_) async => json(400, {
            'username': ['A user with that username already exists.']
          });
      await open(tester);
      await tester.tap(find.byWidgetPredicate((w) =>
          w is RichText && w.text.toPlainText().contains('KONTO ERSTELLEN')));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
          tester.element(find.byType(RegisterScreen)));
      // Not awaited: the test's clock only moves with the pump below.
      unawaited(container.read(authControllerProvider.notifier).register(
          email: 'a@example.com',
          username: 'tim',
          password: 'x',
          confirmPassword: 'x'));
      await tester.pumpAndSettle();
      expect(find.textContaining('schon vergeben'), findsOneWidget);

      // Not once more behind it.
      ScaffoldMessenger.of(tester.element(find.byType(RegisterScreen)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  test('error texts', () {
    DioException http(int status) => httpError(status, '/');
    expect(errorText(http(400), rejected: 'Nein'), 'Nein');
    expect(errorText(http(401), rejected: 'Nein'), 'Nein');
    expect(errorText(http(400)), contains('nicht geklappt'));
    expect(errorText(http(500), rejected: 'Nein'), contains('nicht geklappt'));
    expect(errorText(http(429), rejected: 'Nein'), contains('Zu viele'));
    expect(errorText(StateError('x')), contains('nicht geklappt'));
    expect(rejectedFields(StateError('x')), isEmpty);
  });

  group('username', () {
    test('the rules are those of the server', () {
      for (final name in ['tim', 'Tim_2', 'ümläut.1', 'a@b+c-d', 'x' * 150]) {
        expect(AccountService.isValidUsername(name), isTrue, reason: name);
      }
      for (final name in ['', 'mit leer', 'tim!', '🍺', 'x' * 151]) {
        expect(AccountService.isValidUsername(name), isFalse, reason: name);
      }
    });

    test('a change is sent to the server and shows in the lists', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final db = DatabaseHelper.forTesting(inMemoryDatabasePath);
      final bus = StreamController<DbTopic>.broadcast();
      addTearDown(() async {
        await db.close();
        await bus.close();
      });
      final users = UserRepository(db, bus);
      final sessions = SessionRepository(db, bus);
      final api = FakeApi();
      final account = AccountService(api: api, users: users);
      await users.upsertFromServer(
          {'id': 'u1', 'username': 'tim', 'first_name': 'Tim'});
      await sessions.saveSessionForSync(localSession('a'));
      final topics = <DbTopic>[];
      bus.stream.listen(topics.add);

      Object? sent;
      api.handler = (_, __, data, ____) {
        sent = data;
        return {'pk': 'u1', 'username': 'neu'};
      };
      await account.changeUsername('u1', 'neu');
      expect(api.calls, ['PATCH /api/auth/user/']);
      expect(sent, {'username': 'neu'});
      final user = (await users.getUserById('u1'))!;
      expect((user.username, user.firstName), ('neu', 'Tim'));
      expect((await sessions.getSessionById('a'))!.userDisplayName, 'neu');
      await Future<void>.delayed(Duration.zero);
      expect(topics, containsAll([DbTopic.users, DbTopic.sessions]));

      api.handler = (_, path, ___, ____) => throw httpError(400, path);
      await expectLater(
          account.changeUsername('u1', 'bob'), throwsA(isA<DioException>()));
      expect((await users.getUserById('u1'))!.username, 'neu');
    });

    testWidgets('dialog', (tester) async {
      final account = _Account();
      await tester.pumpWidget(ProviderScope(
        overrides: [accountServiceProvider.overrideWithValue(account)],
        child: const MaterialApp(
          home: Scaffold(
            body: UsernameButton(user: User(id: 'u1', username: 'tim')),
          ),
        ),
      ));
      final save = find.widgetWithText(TextButton, 'Speichern');
      bool canSave() => tester.widget<TextButton>(save).onPressed != null;
      Future<void> submit(String name) async {
        await tester.enterText(find.byType(TextField), name);
        await tester.pump();
        await tester.tap(save);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('@tim'));
      await tester.pumpAndSettle();
      expect(canSave(), isFalse); // nothing changed yet
      await tester.enterText(find.byType(TextField), '  ');
      await tester.pump();
      expect(canSave(), isFalse);

      await submit('mit leer');
      expect(find.textContaining('ohne Leerzeichen'), findsOneWidget);
      await submit('TIM');
      expect(find.textContaining('Groß- und Kleinschreibung'), findsOneWidget);
      await submit('vergeben');
      expect(find.text('Dieser Name ist schon vergeben'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'vergeben2');
      await tester.pump();
      expect(find.text('Dieser Name ist schon vergeben'), findsNothing);
      account.error = timeout(RequestOptions(path: '/'));
      await submit('neu');
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      expect(account.names, isEmpty);

      account.error = null;
      await submit(' neu ');
      expect(account.names, ['neu']);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Du heißt jetzt neu'), findsOneWidget);
    });
  });
}
