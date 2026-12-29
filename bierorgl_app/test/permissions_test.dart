import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/repositories/auth_repository.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/group_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_refresh_test.dart' show MemoryStorage;
import 'sync_service_test.dart'
    show FakeApi, httpError, localSession, serverSession;

String jwt(Map<String, dynamic> claims) {
  String b(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${b({'alg': 'none'})}.${b(claims)}.sig';
}

Session run(String userID) => localSession('r', userID: userID);
const event = Event(id: 'e', name: 'Kirmes', createdBy: 'alice');
const legacyEvent = Event(id: 'e', name: 'Altes Fest');

void main() {
  group('AuthState rules (mirror the server)', () {
    const bob = AuthState(userId: 'bob');
    const admin = AuthState(userId: 'admin', isAdmin: true);

    test('a run can be changed by the user it is assigned to', () {
      expect(bob.canModifySession(run('bob')), isTrue);
      expect(bob.canModifySession(run('alice')), isFalse);
    });

    test('guest runs and runs of deleted users: admins only', () {
      expect(bob.canModifySession(localSession('r', userID: null)), isFalse);
      expect(admin.canModifySession(localSession('r', userID: null)), isTrue);
      expect(admin.canModifySession(run('alice')), isTrue);
    });

    test('an event can be changed by its creator; legacy ones by admins', () {
      expect(const AuthState(userId: 'alice').canModifyEvent(event), isTrue);
      expect(bob.canModifyEvent(event), isFalse);
      expect(bob.canModifyEvent(legacyEvent), isFalse);
      expect(admin.canModifyEvent(legacyEvent), isTrue);
    });

    test('logged out: nothing, and logging out drops admin', () {
      expect(
          const AuthState().canModifySession(localSession('r', userID: null)),
          isFalse);
      expect(const AuthState().canModifyEvent(legacyEvent), isFalse);
      final loggedOut = admin.copyWith(userId: null);
      expect(loggedOut.isAdmin, isFalse);
      expect(admin.copyWith(isLoading: true).isAdmin, isTrue);
    });
  });

  test('is_admin comes from the stored token', () async {
    Future<bool> isAdmin(Map<String, dynamic> claims) =>
        AuthRepository(storage: MemoryStorage({'access_token': jwt(claims)}))
            .getStoredIsAdmin();
    expect(await isAdmin({'user_id': 'u1', 'is_admin': true}), isTrue);
    expect(await isAdmin({'user_id': 'u1', 'is_admin': false}), isFalse);
    expect(await isAdmin({'user_id': 'u1'}), isFalse); // older server
    expect(await AuthRepository(storage: MemoryStorage({})).getStoredIsAdmin(),
        isFalse);
  });

  group('sync', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    late DatabaseHelper db;
    late StreamController<DbTopic> bus;
    late FakeApi api;
    late EventRepository events;
    late SessionRepository sessions;
    late SyncService sync;

    setUp(() async {
      db = DatabaseHelper.forTesting(inMemoryDatabasePath);
      bus = StreamController<DbTopic>.broadcast();
      api = FakeApi();
      final users = UserRepository(db, bus);
      events = EventRepository(db, bus);
      sessions = SessionRepository(db, bus);
      sync = SyncService(
          api: api,
          db: db,
          userRepo: users,
          eventRepo: events,
          sessionRepo: sessions,
        groupRepo: GroupRepository(db, bus),
          bus: bus);
      await users.upsertFromServer({'id': 'u1', 'username': 'tim'});
    });

    tearDown(() async {
      await db.close();
      await bus.close();
    });

    Future<Map<String, dynamic>?> row(String id) async {
      final rows = await (await db.database)
          .query('Session', where: 'sessionID = ?', whereArgs: [id]);
      return rows.isEmpty ? null : rows.first;
    }

    Future<void> syncedRun(String id) async {
      await sessions.saveSessionForSync(localSession(id));
      await sessions.markSynced(id, 1, deleted: false);
    }

    test('a refused edit (403) restores the server version', () async {
      await syncedRun('a');
      await sessions.saveSessionForSync(localSession('a', name: 'hacked'));
      api.handler = (method, path, data, query) {
        if (method == 'PUT') throw httpError(403, path);
        return {...serverSession('a'), 'name': 'original'};
      };

      await sync.push();

      expect(api.calls, ['PUT /api/sessions/a/', 'GET /api/sessions/a/']);
      final r = (await row('a'))!;
      expect(r['name'], 'original');
      expect(r['syncStatus'], SyncStatus.synced.value);
    });

    test('a refused delete (403) brings the run back', () async {
      await syncedRun('a');
      await sessions.markSessionAsDeleted('a');
      expect(await sessions.getSessionById('a'), isNull);
      api.handler = (method, path, data, query) {
        if (method == 'DELETE') throw httpError(403, path);
        return serverSession('a');
      };

      await sync.push();

      expect(await sessions.getSessionById('a'), isNotNull);
      expect((await row('a'))!['syncStatus'], SyncStatus.synced.value);
    });

    test('a refused change stays pending if the server is unreachable',
        () async {
      await syncedRun('a');
      await sessions.saveSessionForSync(localSession('a', name: 'edit'));
      api.handler = (method, path, data, query) =>
          throw httpError(method == 'PUT' ? 403 : 500, path);

      await sync.push();

      expect((await row('a'))!['syncStatus'], SyncStatus.pendingUpdate.value);
    });

    test('a create answered with a different stored row adopts it', () async {
      // Retried create of a row we may not change: server keeps its version.
      await sessions.saveSessionForSync(localSession('a', name: 'mine'));
      api.handler = (method, path, data, query) =>
          {...serverSession('a'), 'name': 'theirs'};

      await sync.push();

      final r = (await row('a'))!;
      expect(r['name'], 'theirs');
      expect(r['syncStatus'], SyncStatus.synced.value);
    });

    test('a create answered with a deleted row removes it locally', () async {
      await events.saveEventForSync(event);
      api.handler = (method, path, data, query) => {
            'id': 'e',
            'name': 'Kirmes',
            'deleted_at': '2026-12-22T21:00:00Z',
          };

      await sync.push();

      expect(await events.getEventById('e'), isNull);
    });

    test('created_by from the server is kept locally', () async {
      await events.upsertFromServer(
          {'id': 'e', 'name': 'Kirmes', 'created_by': 'alice'});
      expect((await events.getEventById('e'))!.createdBy, 'alice');
      // A local edit keeps it.
      await events.saveEventForSync(
          const Event(id: 'e', name: 'Kirmes 2', createdBy: 'alice'));
      expect((await events.getEventById('e'))!.createdBy, 'alice');
    });
  });
}
