import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_icon.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/models/volume_filter.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/group_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/api_client.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/session_state_provider.dart';
import 'package:project_camel/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Scriptable stand-in for the Trichter API.
class FakeApi implements ApiClient {
  final calls = <String>[];
  final sent = <String, dynamic>{};

  /// Answers a call; return a value for 200 or throw [httpError].
  FutureOr<dynamic> Function(String method, String path, dynamic data,
      Map<String, dynamic>? query) handler = (_, __, ___, ____) => null;

  Future<Response> _call(String method, String path,
      {dynamic data, Map<String, dynamic>? query}) async {
    calls.add('$method $path');
    sent['$method $path'] = data;
    final body = await handler(method, path, data, query);
    return Response(
        requestOptions: RequestOptions(path: path), statusCode: 200, data: body);
  }

  @override
  Future<Response> get(String path, {Map<String, dynamic>? queryParameters}) =>
      _call('GET', path, query: queryParameters);
  @override
  Future<Response> post(String path, {dynamic data}) =>
      _call('POST', path, data: data);
  @override
  Future<Response> put(String path, {dynamic data}) =>
      _call('PUT', path, data: data);
  @override
  Future<Response> patch(String path, {dynamic data}) =>
      _call('PATCH', path, data: data);
  @override
  Future<Response> delete(String path, {dynamic data}) =>
      _call('DELETE', path, data: data);
  @override
  Future<Uint8List> getBytes(String path) async =>
      (await _call('GET', path)).data as Uint8List;
  @override
  Future<Response> putBytes(String path, Uint8List bytes,
          {required String contentType}) =>
      _call('PUT', path, data: bytes);
}

DioException httpError(int status, String path) => DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.badResponse,
      response:
          Response(requestOptions: RequestOptions(path: path), statusCode: status),
    );

Map<String, dynamic> feedPage(List<Map<String, dynamic>> changes,
        {required int next, bool more = false, String? epoch}) =>
    {
      if (epoch != null) 'epoch': epoch,
      'next_cursor': next,
      'has_more': more,
      'changes': changes,
    };

Map<String, dynamic> resetPage(String epoch) => {
      'reset': true,
      'epoch': epoch,
      'next_cursor': 0,
      'has_more': true,
      'changes': <dynamic>[],
    };

Map<String, dynamic> change(int seq, String type, String id, String op,
        [Map<String, dynamic>? data]) =>
    {'seq': seq, 'type': type, 'id': id, 'op': op, 'data': data};

Map<String, dynamic> serverSession(String id,
        {String? user = 'u1', String? event, Object? startedAt = _now}) =>
    {
      'id': id,
      'user': user,
      'event': event,
      'volume': 500,
      'duration_ms': 4000,
      'started_at': startedAt,
      'values': [1, 2, 3],
    };
const _now = '2026-12-22T20:00:00Z';
const allRuns = LeaderboardFilters(volume: VolumeFilter.all);

Session localSession(String id, {String? userID = 'u1', String? name}) =>
    Session(
      id: id,
      volumeML: 500,
      name: name,
      startedAt: DateTime.utc(2026, 12, 22, 20),
      userID: userID,
      durationMS: 4000,
      valuesJSON: '[1,2,3]',
    );

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late DatabaseHelper db;
  late StreamController<DbTopic> bus;
  late FakeApi api;
  late UserRepository users;
  late EventRepository events;
  late SessionRepository sessions;
  late SyncService sync;

  setUp(() async {
    db = DatabaseHelper.forTesting(inMemoryDatabasePath);
    bus = StreamController<DbTopic>.broadcast();
    api = FakeApi();
    users = UserRepository(db, bus);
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

  group('pull', () {
    test('adopts the server epoch without resetting', () async {
      final queries = <Map<String, dynamic>>[];
      api.handler = (_, __, ___, query) {
        queries.add(query!);
        return feedPage([], next: 0, epoch: 'e1');
      };

      await sync.pull();

      expect(queries.single['epoch'], '');
      expect(await db.getSyncEpoch(), 'e1');
      expect(await db.isResyncPending(), isFalse);
    });

    test('follows has_more until the feed is exhausted', () async {
      api.handler = (method, path, data, query) => switch (query!['since']) {
            0 => feedPage([change(1, 'session', 'a', 'upsert', serverSession('a'))],
                next: 1, more: true),
            1 => feedPage([change(2, 'session', 'b', 'upsert', serverSession('b'))],
                next: 2),
            _ => fail('unexpected page ${query['since']}'),
          };

      await sync.pull();

      expect(api.calls, ['GET /api/sync/', 'GET /api/sync/']);
      expect(await db.getCurrentDbSequence(), 2);
      expect((await sessions.getAllSessions()).map((s) => s.id), {'a', 'b'});
    });

    test('skips an unusable change instead of getting stuck on it', () async {
      api.handler = (_, __, ___, ____) => feedPage([
            change(1, 'session', 'bad', 'upsert',
                serverSession('bad', startedAt: null)),
            change(2, 'session', 'good', 'upsert', serverSession('good')),
          ], next: 2);

      await sync.pull();

      expect(await db.getCurrentDbSequence(), 2);
      expect((await sessions.getAllSessions()).map((s) => s.id), ['good']);
    });

    test('does not overwrite local changes that are not uploaded yet', () async {
      await sessions.saveSessionForSync(localSession('a', name: 'mine'));
      api.handler = (_, __, ___, ____) => feedPage([
            change(1, 'session', 'a', 'upsert',
                {...serverSession('a'), 'name': 'theirs'}),
          ], next: 1);

      await sync.pull();

      final r = await row('a');
      expect(r!['name'], 'mine');
      expect(r['syncStatus'], SyncStatus.pendingCreate.value);
    });

    test('a new calibration factor leaves the rest of the run', () async {
      await sessions.saveSessionForSync(localSession('a', name: 'mine'));
      final before = await row('a');
      await sessions.markSynced('a', 1, deleted: false);
      await sessions.setCalibrationFactor('a', 123);

      final after = await row('a');
      expect(after!['syncStatus'], SyncStatus.pendingUpdate.value);
      expect(after, {
        ...before!,
        'calibrationFactor': 123,
        'syncStatus': after['syncStatus'],
        'localRev': after['localRev'],
      });

      await sessions.markSessionAsDeleted('a');
      await sessions.setCalibrationFactor('a', 200);
      expect((await row('a'))!['calibrationFactor'], 123);
    });

    test('applies changes to the same run in feed order', () async {
      // Unsent local change: ignored by the upsert, dropped by the delete.
      await sessions.saveSessionForSync(localSession('a', name: 'mine'));
      api.handler = (_, __, ___, ____) => feedPage([
            change(1, 'session', 'a', 'upsert', serverSession('a')),
            change(2, 'session', 'a', 'delete'),
            change(3, 'session', 'a', 'upsert',
                {...serverSession('a'), 'name': 'recreated'}),
            change(4, 'session', 'b', 'upsert', serverSession('b')),
            change(5, 'session', 'b', 'delete'),
          ], next: 5);

      await sync.pull();

      final r = await row('a');
      expect(r!['name'], 'recreated');
      expect(r['syncStatus'], SyncStatus.synced.value);
      expect(await row('b'), isNull);
    });

    test('a deleted user\'s runs stay, shown as deleted user', () async {
      await sessions.saveSessionForSync(localSession('a'));
      await sessions.markSynced('a', 1, deleted: false);
      api.handler = (_, __, ___, ____) =>
          feedPage([change(1, 'user', 'u1', 'delete')], next: 1);

      await sync.pull();

      final [run] = await sessions.getLeaderboardSessions(allRuns);
      expect(run.userID, isNull);
      expect(run.userDisplayName, deletedUserLabel);
      // ...but not ranked as a person in the aggregated leaderboards.
      expect(await sessions.getAggregated(LeaderboardMetric.count, allRuns), isEmpty);
    });

    test('accepts values as list (new server) or string (old rows)', () async {
      api.handler = (_, __, ___, ____) => feedPage([
            change(1, 'session', 'a', 'upsert', serverSession('a')),
            change(2, 'session', 'b', 'upsert',
                {...serverSession('b'), 'values': '[4, 5]'}),
          ], next: 2);

      await sync.pull();

      expect((await row('a'))!['valuesJSON'], '[1,2,3]');
      expect((await row('b'))!['valuesJSON'], '[4, 5]');
    });
  });

  group('full resync', () {
    Future<Set<String>> sessionIds() async =>
        (await sessions.getAllSessions()).map((s) => s.id).toSet();

    setUp(() async {
      // A copy synced from feed "old": one run the server still has, one it
      // lost, and one local run that was never uploaded.
      await sessions.upsertFromServer(serverSession('kept'));
      await sessions.upsertFromServer(serverSession('gone'));
      await sessions.saveSessionForSync(localSession('mine'));
      await db.setDbSequence(50);
      await db.setSyncEpoch('old');
    });

    test('pulls everything again and drops only rows the server lost',
        () async {
      api.handler = (_, __, ___, query) => switch (query!['epoch']) {
            'old' => resetPage('new'),
            'new' when query['since'] == 0 => feedPage([
                change(1, 'user', 'u1', 'upsert', {'id': 'u1', 'username': 'tim'}),
                change(2, 'session', 'kept', 'upsert', serverSession('kept')),
              ], next: 2, epoch: 'new'),
            _ => fail('unexpected request $query'),
          };

      await sync.pull();

      expect(await sessionIds(), {'kept', 'mine'});
      expect(await db.getSyncEpoch(), 'new');
      expect(await db.getCurrentDbSequence(), 2);
      expect(await db.isResyncPending(), isFalse);
      expect(await users.getUserById('u1'), isNotNull);
    });

    test('an interrupted resync keeps the data and finishes next time',
        () async {
      var failSecondPage = true;
      api.handler = (_, path, __, query) {
        if (query!['epoch'] == 'old') return resetPage('new');
        return switch (query['since']) {
          0 => feedPage([
              change(1, 'session', 'kept', 'upsert', serverSession('kept')),
            ], next: 1, more: true, epoch: 'new'),
          1 when failSecondPage => throw httpError(500, path),
          1 => feedPage([
              change(2, 'user', 'u1', 'upsert', {'id': 'u1', 'username': 'tim'}),
            ], next: 2, epoch: 'new'),
          _ => fail('unexpected request $query'),
        };
      };

      await expectLater(sync.pull(), throwsA(isA<DioException>()));
      // Nothing dropped yet: the server hasn't sent everything.
      expect(await sessionIds(), {'kept', 'gone', 'mine'});
      expect(await db.isResyncPending(), isTrue);

      failSecondPage = false;
      await sync.pull();

      expect(await sessionIds(), {'kept', 'mine'});
      expect(await db.isResyncPending(), isFalse);
    });

    test('a second reset in one pull stops instead of looping', () async {
      api.handler = (_, __, ___, ____) => resetPage('new');

      await expectLater(sync.pull(), throwsStateError);
      expect(api.calls.length, 2);
      expect(await sessionIds(), {'kept', 'gone', 'mine'});
    });
  });

  group('push', () {
    test('uploads values as a JSON list and "no event" as null', () async {
      await sessions.saveSessionForSync(localSession('a'));

      await sync.push();

      final body = api.sent['POST /api/sessions/'] as Map<String, dynamic>;
      expect(body['values'], [1, 2, 3]);
      expect(body['event'], isNull);
      expect(body['started_at'], '2026-12-22T20:00:00.000Z');
      expect((await row('a'))!['syncStatus'], SyncStatus.synced.value);
    });

    test('an edit made during the upload stays pending', () async {
      await sessions.saveSessionForSync(localSession('a'));
      api.handler = (method, path, data, query) async {
        await sessions.saveSessionForSync(localSession('a', name: 'edited'));
      };

      await sync.push();

      final r = await row('a');
      expect(r!['syncStatus'], isNot(SyncStatus.synced.value));
      expect(r['name'], 'edited');
    });

    test('deleting a run the server never got (404) completes', () async {
      await sessions.saveSessionForSync(localSession('a'));
      await sessions.markSessionAsDeleted('a');
      api.handler = (method, path, data, query) =>
          throw httpError(404, path);

      await sync.push();

      expect(api.calls, ['DELETE /api/sessions/a/']);
      expect(await row('a'), isNull);
    });

    test('updating a run deleted on the server (404) drops it', () async {
      await sessions.saveSessionForSync(localSession('a'));
      await sessions.markSynced('a', 1, deleted: false);
      await sessions.saveSessionForSync(localSession('a', name: 'edit'));
      api.handler = (method, path, data, query) =>
          throw httpError(404, path);

      await sync.push();

      expect(api.calls, ['PUT /api/sessions/a/']);
      expect(await row('a'), isNull);
    });

    test('a server error keeps the run pending for the next sync', () async {
      await sessions.saveSessionForSync(localSession('a'));
      api.handler = (method, path, data, query) =>
          throw httpError(500, path);

      await sync.push();

      expect((await row('a'))!['syncStatus'], SyncStatus.pendingCreate.value);
    });

    test('runs of a guest wait until the guest is uploaded', () async {
      final guest = await users.insertGuest('Anna');
      await sessions.saveSessionForSync(localSession('a', userID: guest));
      api.handler = (method, path, data, query) {
        if (path == '/api/guests/') throw httpError(500, path);
      };

      await sync.push();

      expect(api.calls, ['POST /api/guests/']);
      expect((await row('a'))!['syncStatus'], SyncStatus.pendingCreate.value);
    });
  });

  test('the icon of an event is synced by its name', () async {
    Future<EventIcon> received(Map<String, dynamic> data) async {
      await events.upsertFromServer({'id': 'e', 'name': 'Fest', ...data});
      return (await events.getEventById('e'))!.icon;
    }

    expect(await received({'icon': 'camping'}), EventIcon.camping);
    expect(await received({'icon': 'submarine'}), EventIcon.bar);
    expect(await received({'icon': null}), EventIcon.bar);
    expect(await received({}), EventIcon.bar); // from before there were icons

    // The names are on the server and in other people's apps.
    expect(EventIcon.values.map((icon) => icon.name), [
      'bar', 'birthday', 'party', 'music', 'bbq', 'vacation', 'cabin',
      'camping', //
    ]);
    const event = Event(id: 'e', name: 'Fest', icon: EventIcon.bbq);
    expect(event.toServer()['icon'], 'bbq');
    await events.saveEventForSync(event);
    expect((await (await db.database).query('Event')).single['icon'], 'bbq');
  });

  test('lists leave out the measurement, editing such a run keeps it',
      () async {
    await sessions.saveSessionForSync(localSession('a'));
    await sessions.markSynced('a', 1, deleted: false);

    final [listed] = await sessions.getSessionsByUserID('u1');
    expect(listed.valuesJSON, isNull);
    expect((await sessions.getSessionById('a'))!.valuesJSON, '[1,2,3]');

    await sessions.saveSessionForSync(listed);
    expect((await row('a'))!['valuesJSON'], '[1,2,3]');

    // The upload has the measurement too.
    await sync.push();
    final body = api.sent['PUT /api/sessions/a/'] as Map<String, dynamic>;
    expect(body['values'], [1, 2, 3]);
  });

  test('guests are shown by first name', () async {
    final guest = await users.insertGuest('Anna');
    await sessions.saveSessionForSync(localSession('a', userID: guest));
    // The server's username for a guest is just an id.
    await users.upsertFromServer(
        {'id': guest, 'username': 'gast-1a2b3c4d', 'first_name': 'Anna', 'is_guest': true});

    final [run] = await sessions.getLeaderboardSessions(allRuns);
    expect(run.userDisplayName, 'Anna (Gast)');
    expect((await users.getUserById(guest))!.displayName, 'Anna (Gast)');
  });

  test('"Ohne Gäste" leaves out guests, keeps deleted accounts', () async {
    final guest = await users.insertGuest('Anna');
    await sessions.saveSessionForSync(localSession('real')); // u1 = tim
    await sessions.saveSessionForSync(localSession('guest', userID: guest));
    await sessions.saveSessionForSync(localSession('deleted', userID: null));

    Future<Set<String>> runIDs(LeaderboardFilters f) async =>
        {for (final s in await sessions.getLeaderboardSessions(f)) s.id};
    Future<Set<String>> rankedUserIDs(LeaderboardFilters f) async => {
          for (final e
              in await sessions.getAggregated(LeaderboardMetric.count, f))
            e.userId
        };

    final registeredOnly = allRuns.copyWith(registeredOnly: true);
    expect(await runIDs(allRuns), {'real', 'guest', 'deleted'});
    expect(await runIDs(registeredOnly), {'real', 'deleted'});
    expect(await rankedUserIDs(allRuns), {'u1', guest});
    expect(await rankedUserIDs(registeredOnly), {'u1'});
    // Default shows everyone; switching it on counts as an active filter.
    expect(const LeaderboardFilters().registeredOnly, isFalse);
    expect(const LeaderboardFilters(registeredOnly: true).hasActive, isTrue);
  });

  test('leaderboard filters compare by value (they are provider keys)', () {
    expect(const LeaderboardFilters(userIDs: {'a', 'b'}),
        LeaderboardFilters(userIDs: {'b', 'a'}));
    expect(const LeaderboardFilters(eventID: 'e').copyWith(eventID: null),
        const LeaderboardFilters());
  });

  test('form state can clear the event selection', () {
    const state = SessionState(selectedEventID: 'e1', selectedUserID: 'u1');
    final cleared = state.copyWith(selectedEventID: null);
    expect(cleared.selectedEventID, isNull);
    expect(cleared.selectedUserID, 'u1');
  });

  test('upgrading an old schema starts over with an empty current one',
      () async {
    final dir = await Directory.systemTemp.createTemp('bierorgl_db');
    final path = p.join(dir.path, 'v2.db');
    final v2 = await openDatabase(path, version: 2, onCreate: (d, _) async {
      await d.execute('CREATE TABLE User (userID TEXT PRIMARY KEY, firstname TEXT, '
          'lastname TEXT, username TEXT, eMail TEXT, bio TEXT, '
          'isGuest INTEGER NOT NULL DEFAULT 0, localDeletedAt TEXT, syncStatus TEXT)');
      await d.execute('CREATE TABLE Event (eventID TEXT PRIMARY KEY, name TEXT, '
          'description TEXT, dateFrom TEXT, dateTo TEXT, latitude REAL, '
          'longitude REAL, localDeletedAt TEXT, syncStatus TEXT)');
      await d.execute('CREATE TABLE Session (sessionID TEXT PRIMARY KEY, '
          'volumeML INTEGER, name TEXT, description TEXT, latitude REAL, '
          'longitude REAL, startedAt TEXT, userID TEXT, eventID TEXT, '
          'durationMS INTEGER, valuesJSON TEXT, calibrationFactor INTEGER, '
          'localDeletedAt TEXT, syncStatus TEXT)');
      await d.execute('CREATE TABLE Metadata (dbSequence INTEGER DEFAULT 0, '
          'loggedInUserID TEXT)');
      await d.insert('Session', {'sessionID': 'old', 'startedAt': _now});
      await d.insert('Metadata', {'dbSequence': 42});
    });
    await v2.close();

    final upgraded = DatabaseHelper.forTesting(path);
    final database = await upgraded.database;
    expect(await database.getVersion(), DatabaseHelper.schemaVersion);
    expect(await database.query('Session'), isEmpty);
    // Cursor back to 0: the next sync pulls everything again.
    expect(await upgraded.getCurrentDbSequence(), 0);
    expect(await upgraded.getSyncEpoch(), isNull);
    // Current schema: new columns exist.
    await database.insert('Event', {'eventID': 'e', 'createdBy': 'u1'});
    await upgraded.close();
    await dir.delete(recursive: true);
  });
}
