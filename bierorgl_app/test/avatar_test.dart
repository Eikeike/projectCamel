import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/group_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/avatar_picker.dart';
import 'package:project_camel/services/avatar_store.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/sync_service.dart';
import 'package:project_camel/widgets/profile_avatar.dart';
import 'package:project_camel/widgets/user_avatar.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_service_test.dart'
    show FakeApi, allRuns, change, feedPage, httpError, localSession;

/// A 1x1 image.
final _image = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

const _url = '/api/users/u1/avatar/';

void main() {
  group('store and sync', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    late DatabaseHelper db;
    late StreamController<DbTopic> bus;
    late FakeApi api;
    late UserRepository users;
    late SessionRepository sessions;
    late SyncService sync;
    late Directory dir;
    late AvatarStore store;

    setUp(() async {
      db = DatabaseHelper.forTesting(inMemoryDatabasePath);
      bus = StreamController<DbTopic>.broadcast();
      api = FakeApi();
      users = UserRepository(db, bus);
      sessions = SessionRepository(db, bus);
      sync = SyncService(
          api: api,
          db: db,
          userRepo: users,
          eventRepo: EventRepository(db, bus),
          sessionRepo: sessions,
        groupRepo: GroupRepository(db, bus),
          bus: bus);
      dir = Directory(
          '${(await Directory.systemTemp.createTemp()).path}/avatars');
      store = AvatarStore(api: api, users: users, directory: () async => dir);
      await users.upsertFromServer({'id': 'u1', 'username': 'tim'});
    });

    tearDown(() async {
      await db.close();
      await bus.close();
      await dir.parent.delete(recursive: true);
    });

    Future<String?> version() async =>
        (await users.getUserById('u1'))!.avatarVersion;
    List<String> files() => [
          for (final f in dir.listSync()) f.uri.pathSegments.last,
        ]..sort();

    test('the sync feed sets and clears the picture, also in the lists',
        () async {
      await sessions.saveSessionForSync(localSession('a'));
      Future<List<AvatarKey?>> shown() async => [
            (await sessions.getLeaderboardSessions(allRuns)).single.userAvatar,
            (await sessions.getAggregated(LeaderboardMetric.count, allRuns))
                .single
                .userAvatar,
          ];
      Future<void> pull(int seq, Map<String, dynamic> user) {
        api.handler = (_, __, ___, ____) =>
            feedPage([change(seq, 'user', 'u1', 'upsert', user)], next: seq);
        return sync.pull();
      }

      await pull(1, {'id': 'u1', 'username': 'tim', 'avatar_version': 'v1'});
      const v1 = (userId: 'u1', version: 'v1');
      expect((await users.getUserById('u1'))!.avatar, v1);
      expect(await shown(), [v1, v1]);

      // No key: removed, or a server without profile pictures.
      await pull(2, {'id': 'u1', 'username': 'tim'});
      expect((await users.getUserById('u1'))!.avatar, isNull);
      expect(await shown(), [null, null]);
    });

    test('a picture is downloaded once, even if asked for at the same time',
        () async {
      api.handler = (_, __, ___, ____) => _image;
      const avatar = (userId: 'u1', version: 'v1');

      final both = await Future.wait([store.file(avatar), store.file(avatar)]);
      final again = await store.file(avatar);

      expect(api.calls, ['GET ${_url}v1/']);
      expect(both.first.path, again.path);
      expect(await again.readAsBytes(), _image);
      expect(files(), ['u1_v1.webp']);
    });

    test('a failed download can be tried again', () async {
      const avatar = (userId: 'u1', version: 'v1');
      api.handler = (_, path, ___, ____) => throw httpError(500, path);
      await expectLater(store.file(avatar), throwsA(isA<DioException>()));

      api.handler = (_, __, ___, ____) => _image;
      expect(await (await store.file(avatar)).exists(), isTrue);
    });

    test('an upload shows the new picture everywhere right away', () async {
      final topics = <DbTopic>[];
      bus.stream.listen(topics.add);
      api.handler = (method, _, __, ___) =>
          method == 'PUT' ? {'avatar_version': 'v2'} : _image;

      await store.upload('u1', _image);
      await pumpEventQueue();

      expect(api.calls, ['PUT $_url', 'GET ${_url}v2/']);
      expect(api.sent['PUT $_url'], _image);
      expect(await version(), 'v2');
      expect(topics, containsAll([DbTopic.users, DbTopic.sessions]));
    });

    test('an uploaded picture counts even if it cannot be loaded back',
        () async {
      api.handler = (method, path, _, __) => method == 'PUT'
          ? {'avatar_version': 'v2'}
          : throw httpError(500, path);
      await store.upload('u1', _image);
      expect(await version(), 'v2');
    });

    test('a refused upload or removal keeps the old picture', () async {
      await users.setAvatarVersion('u1', 'v1');
      api.handler = (_, path, ___, ____) => throw httpError(500, path);
      await expectLater(
          store.upload('u1', _image), throwsA(isA<DioException>()));
      await expectLater(store.remove('u1'), throwsA(isA<DioException>()));
      expect(await version(), 'v1');
    });

    test('prune deletes replaced and removed pictures and those of others gone',
        () async {
      await store.prune(); // no folder yet
      api.handler = (method, _, __, ___) => method == 'GET' ? _image : null;
      await users.upsertFromServer(
          {'id': 'u2', 'username': 'eva', 'avatar_version': 'x'});
      await users.setAvatarVersion('u1', 'v2');
      for (final (user, version) in [('u1', 'v1'), ('u1', 'v2'), ('u2', 'x')]) {
        await store.file((userId: user, version: version));
      }

      await store.prune();
      expect(files(), ['u1_v2.webp', 'u2_x.webp']);

      await users.deleteFromServer('u2');
      await store.remove('u1');
      await store.prune();
      expect(files(), isEmpty);
    });
  });

  group('profile', () {
    late _FakePicker picker;
    late _FakeStore store;

    setUp(() {
      picker = _FakePicker();
      store = _FakeStore();
    });

    Future<void> open(WidgetTester tester, {String? version}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          avatarPickerProvider.overrideWithValue(picker),
          avatarStoreProvider.overrideWithValue(store),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ProfileAvatar(
                user: User(id: 'u1', username: 'tim', avatarVersion: version),
                name: 'tim'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String entry) async {
      await tester.tap(find.byType(ProfileAvatar));
      await tester.pumpAndSettle();
      await tester.tap(find.text(entry));
      await tester.pumpAndSettle();
    }

    testWidgets('camera and gallery upload the chosen section', (tester) async {
      picker.result = _image;
      await open(tester);
      expect(find.text('T'), findsOneWidget);
      expect(find.bySemanticsLabel('Profilbild ändern'), findsOneWidget);

      await choose(tester, 'Foto aufnehmen');
      await choose(tester, 'Aus Galerie wählen');

      expect(picker.sources, [ImageSource.camera, ImageSource.gallery]);
      expect(store.calls, ['upload u1', 'upload u1']);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('cancelling changes nothing', (tester) async {
      await open(tester);
      await choose(tester, 'Aus Galerie wählen');
      expect(store.calls, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('removing asks first and is only offered with a picture',
        (tester) async {
      await open(tester);
      await tester.tap(find.byType(ProfileAvatar));
      await tester.pumpAndSettle();
      expect(find.text('Bild entfernen'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await open(tester, version: 'v1');
      await choose(tester, 'Bild entfernen');
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(store.calls, isEmpty);

      await choose(tester, 'Bild entfernen');
      await tester.tap(find.text('Entfernen'));
      await tester.pumpAndSettle();
      expect(store.calls, ['remove u1']);
    });

    testWidgets('says so when offline', (tester) async {
      picker.result = _image;
      store.error = DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionError);
      await open(tester);
      await choose(tester, 'Foto aufnehmen');
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('without camera access it points to the settings',
        (tester) async {
      picker.error = PlatformException(code: 'camera_access_denied');
      await open(tester);
      await choose(tester, 'Foto aufnehmen');
      expect(find.text('Kein Zugriff auf die Kamera'), findsOneWidget);
      expect(find.text('Einstellungen'), findsOneWidget);
    });

    testWidgets('a photo from before Android ended the app is uploaded',
        (tester) async {
      picker.lost = _image;
      await open(tester);
      expect(store.calls, ['upload u1']);
    });
  });

  testWidgets('shows the initial until the picture is there', (tester) async {
    final file = Completer<File>();
    await tester.pumpWidget(ProviderScope(
      overrides: [avatarFileProvider.overrideWith((ref, key) => file.future)],
      child: const MaterialApp(
        home: UserAvatar(
            avatar: (userId: 'u1', version: 'v1'), name: 'eva', radius: 20),
      ),
    ));
    CircleAvatar circle() => tester.widget(find.byType(CircleAvatar));
    expect(find.text('E'), findsOneWidget);
    expect(circle().foregroundImage, isNull);

    file.complete(File('missing.webp'));
    await tester.pumpAndSettle();
    expect(circle().foregroundImage, isNotNull);
    // The file can't be read: the initial stays, and nothing is thrown.
    expect(find.text('E'), findsOneWidget);
  });
}

class _FakePicker implements AvatarPicker {
  Uint8List? result;
  Uint8List? lost;
  Object? error;
  final sources = <ImageSource>[];

  @override
  Future<Uint8List?> pick(ImageSource source, ColorScheme colors) async {
    sources.add(source);
    if (error case final e?) throw e;
    return result;
  }

  @override
  Future<Uint8List?> recoverLost(ColorScheme colors) async => lost;
}

class _FakeStore implements AvatarStore {
  Object? error;
  final calls = <String>[];

  @override
  Future<void> upload(String userId, Uint8List jpeg) async {
    if (error case final e?) throw e;
    calls.add('upload $userId');
  }

  @override
  Future<void> remove(String userId) async => calls.add('remove $userId');

  @override
  Future<File> file(AvatarKey avatar) async => File('missing.webp');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
