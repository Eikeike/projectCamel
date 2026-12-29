import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_icon.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/providers/leaderboard_filters_provider.dart';
import 'package:project_camel/repositories/auth_repository.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/group_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/group_service.dart';
import 'package:project_camel/services/session_state_provider.dart';
import 'package:project_camel/services/sync_service.dart';
import 'package:project_camel/theme/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'auth_controller_test.dart' show jwt;
import 'auth_refresh_test.dart' show FakeAdapter, MemoryStorage, json;
import 'sync_service_test.dart'
    show FakeApi, allRuns, change, feedPage, httpError, resetPage, serverSession;

class _NoSync implements AutoSyncController {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A group as `GET /api/groups/` sends it.
Map<String, dynamic> serverGroup(String id, List<String> members,
        {String role = 'member'}) =>
    {
      'id': id,
      'name': 'Gruppe $id',
      'role': role,
      'members': [
        for (final user in members) {'user': user, 'role': 'member'},
      ],
    };

Session run(String id,
        {String? group,
        String? user = 'tim',
        String? event,
        int durationMS = 4000,
        int day = 22}) =>
    Session(
      id: id,
      groupID: group,
      volumeML: 500,
      startedAt: DateTime.utc(2026, 12, day, 20),
      userID: user,
      eventID: event,
      durationMS: durationMS,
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
  late GroupRepository groups;
  late SyncService sync;

  /// What the fake server answers.
  late FutureOr<dynamic> Function() onGroups;
  late dynamic Function(Map<String, dynamic> query) onFeed;

  void connect(DatabaseHelper helper) {
    db = helper;
    users = UserRepository(db, bus);
    events = EventRepository(db, bus);
    sessions = SessionRepository(db, bus);
    groups = GroupRepository(db, bus);
    sync = SyncService(
        api: api,
        db: db,
        userRepo: users,
        eventRepo: events,
        sessionRepo: sessions,
        groupRepo: groups,
        bus: bus);
  }

  setUp(() {
    bus = StreamController<DbTopic>.broadcast();
    api = FakeApi();
    onGroups = () => [];
    onFeed = (query) => feedPage([], next: query['since'] as int, epoch: 'e');
    api.handler = (method, path, data, query) => switch (path) {
          '/api/groups/' => onGroups(),
          '/api/sync/' => onFeed(query!),
          _ => null,
        };
    connect(DatabaseHelper.forTesting(inMemoryDatabasePath));
  });

  tearDown(() async {
    await db.close();
    await bus.close();
  });

  Future<List<Map<String, Object?>>> rows(String table) async =>
      (await db.database).query(table);
  Future<Map<String, Object?>> groupOfRuns() async => {
        for (final row in await rows('Session'))
          row['sessionID'] as String: row['groupID'],
      };
  Future<Set<String>> names() async =>
      {for (final group in await groups.getGroups()) group.name};

  test('an upgrade from schema 7 keeps everything and learns the icons',
      () async {
    await db.close();
    final dir = await Directory.systemTemp.createTemp('bierorgl_db');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'v7.db');
    // Schema 7 is today's without the icon.
    final fresh = DatabaseHelper.forTesting(path);
    final v7 = await fresh.database;
    await v7.execute('ALTER TABLE Event DROP COLUMN icon');
    await v7.insert('Event', {
      'eventID': 'camp',
      'groupID': 'a',
      'name': 'Zelten',
      'syncStatus': 'SYNCED',
    });
    await v7.insert('Session', {
      'sessionID': 'new',
      'groupID': 'a',
      'startedAt': '2026-12-22T20:00:00Z',
      'userID': 'tim',
      'syncStatus': 'PENDING_CREATE',
      'localRev': 1,
    });
    await v7.update('Metadata',
        {'dbSequence': 42, 'syncEpoch': 'old', 'groupsLoaded': 1});
    await v7.setVersion(7);
    await fresh.close();
    connect(DatabaseHelper.forTesting(path));

    expect((await events.getEventById('camp'))!.icon, EventIcon.bar);
    expect(await groupOfRuns(), {'new': 'a'});
    expect(await db.countPending(), 1);
    expect(await db.areGroupsLoaded(), isTrue);

    // The entry with the icon was read before the update, when the app didn't
    // know icons. So the feed has to come from the start again.
    onGroups = () => [serverGroup('a', ['tim'])];
    onFeed = (query) {
      expect((query['since'], query['epoch']), (0, ''));
      return feedPage([
        change(1, 'event', 'camp', 'upsert',
            {'id': 'camp', 'group': 'a', 'name': 'Zelten', 'icon': 'camping'}),
        change(2, 'session', 'new', 'upsert',
            {...serverSession('new', user: 'tim'), 'group': 'a'}),
      ], next: 2, epoch: 'new');
    };
    await sync.sync();
    expect((await events.getEventById('camp'))!.icon, EventIcon.camping);
    expect(await groupOfRuns(), {'new': 'a'});
    expect(await db.countPending(), 0);
  });

  group('upgrade from schema 6', () {
    late Directory dir;

    setUp(() async {
      await db.close();
      dir = await Directory.systemTemp.createTemp('bierorgl_db');
      final path = p.join(dir.path, 'v6.db');
      // The tables as build 8 and 10 create them.
      final v6 = await openDatabase(path, version: 6, onCreate: (d, _) async {
        await d.execute('CREATE TABLE User (userID TEXT PRIMARY KEY, '
            'firstname TEXT, lastname TEXT, username TEXT, eMail TEXT, '
            'bio TEXT, isGuest INTEGER NOT NULL DEFAULT 0, '
            'avatarVersion TEXT, localDeletedAt TEXT, syncStatus TEXT)');
        await d.execute('CREATE TABLE Event (eventID TEXT PRIMARY KEY, '
            'name TEXT, description TEXT, dateFrom TEXT, dateTo TEXT, '
            'latitude REAL, longitude REAL, createdBy TEXT, '
            'localDeletedAt TEXT, syncStatus TEXT, '
            'localRev INTEGER NOT NULL DEFAULT 0)');
        await d.execute('CREATE TABLE Session (sessionID TEXT PRIMARY KEY, '
            'volumeML INTEGER, name TEXT, description TEXT, latitude REAL, '
            'longitude REAL, startedAt TEXT, userID TEXT, eventID TEXT, '
            'durationMS INTEGER, valuesJSON TEXT, calibrationFactor INTEGER, '
            'localDeletedAt TEXT, syncStatus TEXT, '
            'localRev INTEGER NOT NULL DEFAULT 0)');
        await d.execute('CREATE INDEX idx_session_user ON Session (userID)');
        await d.execute('CREATE INDEX idx_session_event ON Session (eventID)');
        await d.execute('CREATE TABLE Metadata (dbSequence INTEGER DEFAULT 0, '
            'loggedInUserID TEXT, syncEpoch TEXT, '
            'resyncPending INTEGER NOT NULL DEFAULT 0)');
        await d.execute('CREATE TABLE ResyncSeen (type TEXT NOT NULL, '
            'id TEXT NOT NULL, PRIMARY KEY (type, id))');
        await d.insert('Metadata',
            {'dbSequence': 42, 'loggedInUserID': 'tim', 'syncEpoch': 'old'});
        await d.insert('ResyncSeen', {'type': 'session', 'id': 'gone'});
        await d.insert(
            'User', {'userID': 'tim', 'username': 'tim', 'syncStatus': 'SYNCED'});
        await d.insert('User', {
          'userID': 'guest',
          'firstname': 'Anna',
          'isGuest': 1,
          'syncStatus': 'PENDING_CREATE'
        });
        await d.insert('Event',
            {'eventID': 'event', 'name': 'Kirmes', 'syncStatus': 'SYNCED'});
        for (final (id, status) in [
          ('synced', 'SYNCED'),
          ('gone', 'SYNCED'),
          ('new', 'PENDING_CREATE'),
          ('edited', 'PENDING_UPDATE'),
        ]) {
          await d.insert('Session', {
            'sessionID': id,
            'startedAt': '2026-12-22T20:00:00Z',
            'userID': id == 'new' ? 'guest' : 'tim',
            'valuesJSON': '[1,2,3]',
            'syncStatus': status,
            'localRev': 1,
          });
        }
      });
      await v6.close();
      connect(DatabaseHelper.forTesting(path));
    });
    tearDown(() => dir.delete(recursive: true));

    test('keeps everything, also offline', () async {
      expect(await groupOfRuns(),
          {'synced': null, 'gone': null, 'new': null, 'edited': null});
      expect(await rows('User'), hasLength(2));
      expect(await db.getOwner(), 'tim');
      expect(await db.countPending(), 3);
      expect(await db.areGroupsLoaded(), isFalse);
      // Same tables as a new install.
      final fresh = DatabaseHelper.forTesting(inMemoryDatabasePath);
      for (final table in ['Event', 'Session', 'Metadata', 'GroupMember']) {
        Future<Set<Object?>> columns(DatabaseHelper helper) async => {
              for (final column in await (await helper.database)
                  .rawQuery('PRAGMA table_info($table)'))
                column['name'],
            };
        expect(await columns(db), await columns(fresh), reason: table);
      }
      await fresh.close();
    });

    test('the next sync uploads what was pending and learns the groups',
        () async {
      onGroups = () => [serverGroup('a', ['tim', 'guest'])];
      onFeed = (query) {
        expect((query['since'], query['epoch']), (0, ''));
        // Old entries don't name the group, only their scope does.
        Map<String, dynamic> entry(int seq, String type, String id,
                Map<String, dynamic> data) =>
            {...change(seq, type, id, 'upsert', data), 'scope': 'a'};
        return feedPage([
          entry(1, 'user', 'tim', {'id': 'tim', 'username': 'tim'}),
          entry(2, 'user', 'guest', {'id': 'guest', 'is_guest': true}),
          entry(3, 'event', 'event', {'id': 'event', 'name': 'Kirmes'}),
          for (final (i, id) in ['synced', 'new', 'edited'].indexed)
            entry(4 + i, 'session', id, serverSession(id, user: 'tim')),
        ], next: 6, epoch: 'new');
      };

      await sync.sync();

      expect(
          api.calls,
          containsAllInOrder([
            'POST /api/guests/',
            'POST /api/sessions/',
            'PUT /api/sessions/edited/',
            'GET /api/groups/',
            'GET /api/sync/',
          ]));
      // The server decides about the group of these.
      expect(api.sent['POST /api/sessions/'], isNot(contains('group')));
      expect(api.sent['POST /api/guests/'], isNot(contains('group')));
      expect(await groupOfRuns(), {'synced': 'a', 'new': 'a', 'edited': 'a'});
      expect((await events.getEventById('event'))!.groupID, 'a');
      expect(await db.countPending(), 0);
      expect(await db.isResyncPending(), isFalse);
      expect(await db.getSyncEpoch(), 'new');
    });
  });

  group('sync', () {
    test('fetches the groups after uploading and before the feed', () async {
      onGroups = () => [
            serverGroup('b', ['tim', 'anna'], role: 'admin'),
            serverGroup('a', ['tim']),
          ];
      await sessions.saveSessionForSync(run('r', group: 'a'));

      await sync.sync();

      expect(api.calls,
          ['POST /api/sessions/', 'GET /api/groups/', 'GET /api/sync/']);
      expect((api.sent['POST /api/sessions/'] as Map)['group'], 'a');
      final [first, second] = await groups.getGroups();
      expect((first.id, first.name, first.isAdmin), ('b', 'Gruppe b', true));
      expect((second.id, second.isAdmin), ('a', false));
      expect(await rows('GroupMember'), hasLength(3));
      expect(await db.areGroupsLoaded(), isTrue);

      onGroups = () => [serverGroup('a', ['anna'])];
      await sync.sync();
      expect(await names(), {'Gruppe a'});
      expect((await rows('GroupMember')).single['userID'], 'anna');
    });

    test('goes on with the known groups if the request fails', () async {
      onGroups = () => [serverGroup('a', ['tim'])];
      await sync.sync();

      for (final failure in <FutureOr<dynamic> Function()>[
        () => throw httpError(500, '/api/groups/'),
        () => '<html>Willkommen im WLAN</html>',
        () => [serverGroup('b', []), {'id': 'broken'}],
      ]) {
        onGroups = failure;
        onFeed = (query) => feedPage([
              change(1, 'session', 'r', 'upsert',
                  {...serverSession('r'), 'group': 'a'}),
            ], next: 1, epoch: 'e');
        await sync.sync();
        expect(await names(), {'Gruppe a'});
        expect(await db.areGroupsLoaded(), isTrue);
        expect(await groupOfRuns(), {'r': 'a'});
      }
    });

    test('a server without groups: 404, and nothing is filtered', () async {
      onGroups = () => [serverGroup('a', ['tim'])];
      await sync.sync();
      onGroups = () => throw httpError(404, '/api/groups/');

      await sync.sync();

      expect(await groups.getGroups(), isEmpty);
      expect(await db.areGroupsLoaded(), isFalse);
      expect(api.calls.last, 'GET /api/sync/');
    });

    test('a guest keeps their group until they are uploaded', () async {
      await users.upsertFromServer({'id': 'tim', 'username': 'tim'});
      final guest = await users.insertGuest('Anna', groupID: 'b');
      onGroups = () => [serverGroup('a', ['tim']), serverGroup('b', ['tim'])];
      final answer = api.handler;
      api.handler = (method, path, data, query) => path == '/api/guests/'
          ? throw httpError(500, path)
          : answer(method, path, data, query);
      await sync.sync();
      expect((await users.getGroupMembers('b')).map((u) => u.id),
          {'tim', guest});

      api.handler = answer;
      await sync.sync();
      expect(api.sent['POST /api/guests/'],
          {'id': guest, 'first_name': 'Anna', 'group': 'b'});
    });

    test('a reset after leaving a group removes its rows, and only those',
        () async {
      Map<String, dynamic> entry(int seq, String id, String group) => change(
          seq, 'session', id, 'upsert', {...serverSession(id), 'group': group});
      onGroups = () => [serverGroup('a', ['tim']), serverGroup('b', ['tim'])];
      onFeed = (_) =>
          feedPage([entry(1, 'ra', 'a'), entry(2, 'rb', 'b')], next: 2, epoch: 'ab');
      await sync.sync();
      expect(await groupOfRuns(), {'ra': 'a', 'rb': 'b'});
      await sessions.saveSessionForSync(run('mine', group: 'a'));
      final answer = api.handler;
      api.handler = (method, path, data, query) => method == 'POST'
          ? throw httpError(500, path)
          : answer(method, path, data, query);

      onGroups = () => [serverGroup('a', ['tim'])];
      onFeed = (query) => query['epoch'] == 'ab'
          ? resetPage('a')
          : feedPage([entry(1, 'ra', 'a')], next: 2, epoch: 'a');
      await sync.sync();

      expect(await groupOfRuns(), {'ra': 'a', 'mine': 'a'});
      expect(await names(), {'Gruppe a'});
    });
  });

  group('active group', () {
    late ProviderContainer container;
    late SharedPreferences prefs;

    Future<void> open({Map<String, Object> stored = const {}}) async {
      SharedPreferences.setMockInitialValues(stored);
      prefs = await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        databaseHelperProvider.overrideWithValue(db),
        dbChangeBusProvider.overrideWithValue(bus),
        autoSyncControllerProvider.overrideWithValue(_NoSync()),
        authRepositoryProvider
            .overrideWithValue(AuthRepository(storage: MemoryStorage())),
      ]);
      addTearDown(container.dispose);
    }

    /// The first result for the group that is active now.
    Future<T> read<T>(StreamProvider<T> provider) async {
      container
        ..listen(groupsProvider, (_, __) {})
        ..listen(provider, (_, __) {});
      await container.read(groupsProvider.future);
      return container.read(provider.future);
    }

    void switchTo(String group) =>
        container.read(activeGroupProvider.notifier).select(group);

    setUp(() async {
      // Tim is in both groups, Anna in a, Ben in b. Carl left b.
      for (final id in ['tim', 'anna', 'ben', 'carl']) {
        await users.upsertFromServer({'id': id, 'username': id});
      }
      await groups.replaceFromServer([
        serverGroup('a', ['tim', 'anna']),
        serverGroup('b', ['tim', 'ben']),
      ]);
      for (final group in ['a', 'b']) {
        await events.upsertFromServer(
            {'id': 'e$group', 'name': 'Fest $group', 'group': group});
      }
      for (final r in [
        run('a-anna', group: 'a', user: 'anna'),
        run('a-tim', group: 'a', event: 'ea'),
        run('b-ben', group: 'b', user: 'ben', event: 'eb'),
        run('b-tim', group: 'b'),
        run('b-carl', group: 'b', user: 'carl'),
      ]) {
        await sessions.saveSessionForSync(r);
      }
      await open();
    });

    test('decides what the events and the leaderboard show', () async {
      final key = (LeaderboardMetric.count, allRuns);
      Future<List<Set<String>>> shown() async => [
                {for (final e in await read(allEventsProvider)) e.id},
                {
                  for (final s
                      in await read(leaderboardSessionsProvider(allRuns)))
                    s.id
                },
                {
                  for (final e in await read(leaderboardAggregateProvider(key)))
                    '${e.userId} ${e.value}'
                },
                {for (final u in await read(leaderboardUsersProvider)) u.id},
              ];

      expect(await shown(), [
        {'ea'},
        {'a-anna', 'a-tim'},
        {'anna 1', 'tim 1'},
        {'tim', 'anna'},
      ]);
      switchTo('b');
      expect(await shown(), [
        {'eb'},
        {'b-ben', 'b-tim', 'b-carl'},
        {'ben 1', 'tim 1', 'carl 1'},
        {'tim', 'ben', 'carl'}, // Carl has left, but has a run
      ]);
    });

    test('is remembered, and falls back to the first group', () async {
      container.listen(activeGroupProvider, (_, __) {});
      await read(groupsProvider);
      expect(container.read(activeGroupProvider), 'a');
      switchTo('b');
      expect(prefs.getString(ActiveGroupNotifier.storageKey), 'b');

      await open(stored: {ActiveGroupNotifier.storageKey: 'b'});
      container.listen(activeGroupProvider, (_, __) {});
      // Right from the start, while the groups are still loading.
      expect(container.read(activeGroupProvider), 'b');
      await read(groupsProvider);
      expect(container.read(activeGroupProvider), 'b');

      await groups.replaceFromServer([serverGroup('a', ['tim'])]);
      await pumpEventQueue();
      expect(container.read(activeGroupProvider), 'a');
    });

    test('without groups everything is shown', () async {
      await groups.clearUnsupported();
      expect(await read(allEventsProvider), hasLength(2));
      expect(await read(leaderboardSessionsProvider(allRuns)), hasLength(5));
      expect(await read(leaderboardUsersProvider), hasLength(4));
      expect(container.read(activeGroupProvider), isNull);
    });

    test('a row that does not know its group is not lost', () async {
      await sessions.saveSessionForSync(run('old'));
      await events.saveEventForSync(const Event(id: 'old', name: 'Alt'));
      for (final group in ['a', 'b']) {
        switchTo(group);
        expect([for (final e in await read(allEventsProvider)) e.id],
            contains('old'));
        expect([
          for (final s in await read(leaderboardSessionsProvider(allRuns))) s.id
        ], contains('old'));
      }
    });

    test('switching clears the people and the event of the filter', () async {
      container.listen(leaderboardFiltersProvider, (_, __) {});
      await read(groupsProvider);
      container.read(leaderboardFiltersProvider.notifier)
        ..toggleUser('anna')
        ..setEvent('ea')
        ..setSort(LeaderboardSort.newest);
      switchTo('b');
      await pumpEventQueue();
      final filters = container.read(leaderboardFiltersProvider);
      expect(filters.userIDs, isEmpty);
      expect(filters.eventID, isNull);
      expect(filters.sort, LeaderboardSort.newest);
    });

    test('the own profile counts the runs of all groups', () async {
      expect(await read(sessionsByUserIDProvider('tim')), hasLength(2));
    });

    test('a recap only compares with earlier runs in the same group', () async {
      for (final r in [
        run('slow', group: 'a', durationMS: 5000, day: 1),
        run('fast', group: 'b', durationMS: 1000, day: 1),
      ]) {
        await sessions.saveSessionForSync(r);
      }
      Future<Set<String>> earlier(String? group) async => {
            for (final s in await sessions.getRunsBefore(
                DateTime.utc(2026, 12, 10),
                userIDs: {'tim'},
                groupID: group))
              s.id
          };
      expect(await earlier('a'), {'slow'});
      expect(await earlier('b'), {'fast'});
      expect(await earlier(null), {'slow', 'fast'});
    });

    group('save form', () {
      late SessionStateNotifier form;
      SessionState state() => container.read(sessionStateProvider);
      Set<String> people() => {for (final u in state().users) u.id};
      Set<String> eventIDs() => {for (final e in state().events) e.id};

      setUp(() {
        container.listen(sessionStateProvider, (_, __) {});
        form = container.read(sessionStateProvider.notifier);
      });

      test('offers the people and events of its group', () async {
        await form.init(volumeML: 500, groupID: 'a');
        expect([people(), eventIDs()], [{'tim', 'anna'}, {'ea'}]);
        await form.init(volumeML: 500);
        expect((people().length, eventIDs().length), (4, 2));
      });

      test('another group: keeps the person if they are in it', () async {
        await form.init(volumeML: 330, groupID: 'a');
        form
          ..selectUser('tim')
          ..selectEvent('ea');
        await form.selectGroup('b');
        expect([people(), eventIDs()], [{'tim', 'ben'}, {'eb'}]);
        expect((state().groupID, state().selectedVolumeML), ('b', 330));
        expect((state().selectedUserID, state().selectedEventID), ('tim', null));

        form.selectUser('ben');
        await form.selectGroup('a');
        expect(state().selectedUserID, isNull);
      });

      test('switching quickly ends up in the last group', () async {
        await form.init(volumeML: 500, groupID: 'a');
        await Future.wait([form.selectGroup('b'), form.selectGroup('a')]);
        expect(state().groupID, 'a');
        expect(eventIDs(), {'ea'});
      });

      test('a new guest belongs to the group', () async {
        await form.init(volumeML: 500, groupID: 'b');
        await form.addGuest('Gustl');
        final guest = state().selectedUserID!;
        expect(people(), {'tim', 'ben', guest});
        expect(await users.getGroupOfGuest(guest), 'b');
        await form.selectGroup('a');
        expect(people(), {'tim', 'anna'});
      });

      test('a run of someone who left still shows them', () async {
        await form.init(volumeML: 500, groupID: 'b', userID: 'carl');
        expect(people(), {'tim', 'ben', 'carl'});
        expect(state().selectedUserID, 'carl');
      });
    });
  });

  group('what the user does with groups', () {
    late GroupService service;
    late List<String> activated;
    late int syncs;

    setUp(() async {
      activated = [];
      syncs = 0;
      service = GroupService(
          api: api,
          groups: groups,
          activate: activated.add,
          syncNow: () => syncs++);
      onGroups = () => [
            serverGroup('a', ['tim', 'anna']),
            serverGroup('b', ['tim']),
          ];
      onFeed = (query) => feedPage([
            for (final (i, id) in ['tim', 'anna', 'ben'].indexed)
              change(i + 1, 'user', id, 'upsert', {'id': id, 'username': id}),
          ], next: 3, epoch: 'e');
      await sync.sync();
      api.calls.clear();
    });

    /// Answers one more path, the others as before.
    void answer(String method, String path, dynamic Function() body) {
      final before = api.handler;
      api.handler = (m, p, data, query) =>
          m == method && p == path ? body() : before(m, p, data, query);
    }

    Future<List<String>> members(String groupID) async => [
          for (final m in await groups.getMembers(groupID))
            '${m.user.displayName}${m.isAdmin ? '*' : ''}',
        ];
    Future<Map<String, int>> counts() async =>
        {for (final g in await groups.getGroups()) g.id: g.memberCount};

    test('joining adds the group at the end and makes it active', () async {
      answer('POST', '/api/groups/join/',
          () => serverGroup('0', ['ben', 'tim', 'unknown']));
      await service.join('ABCDEFGH');
      expect(await counts(), {'a': 2, 'b': 1, '0': 3});
      expect((await groups.getGroups()).last.id, '0');
      // The profile of the third one comes with the sync.
      expect(await members('0'), ['ben', 'tim']);
      expect(activated, ['0']);
      expect(syncs, 1);
    });

    test('an invalid code changes nothing', () async {
      answer('POST', '/api/groups/join/', () => throw httpError(404, '/'));
      await expectLater(service.join('ABCDEFGH'), throwsA(isA<DioException>()));
      expect(await counts(), {'a': 2, 'b': 1});
      expect(activated, isEmpty);
      expect(syncs, 0);
    });

    test('renaming keeps the order, and who left meanwhile is gone', () async {
      answer('PATCH', '/api/groups/a/',
          () => serverGroup('a', ['tim'], role: 'admin')..['name'] = 'Neu');
      await service.rename('a', 'Neu');
      final [first, second] = await groups.getGroups();
      expect((first.name, first.isAdmin, first.memberCount), ('Neu', true, 1));
      expect((second.name, second.memberCount), ('Gruppe b', 1));
    });

    test('a guest that was not uploaded yet stays a member', () async {
      await users.insertGuest('Opa', groupID: 'a');
      expect(await members('a'), ['anna', 'tim', 'Opa (Gast)']);
      answer('PATCH', '/api/groups/a/', () => serverGroup('a', ['tim']));
      await service.rename('a', 'Neu');
      expect(await members('a'), ['tim', 'Opa (Gast)']);
    });

    test('removing someone and leaving', () async {
      await service.removeMember('a', 'anna');
      expect(await members('a'), ['tim']);
      expect(await groups.isInNoGroup(), isFalse);

      await service.leave('a', 'tim');
      expect(await counts(), {'b': 1});
      await service.leave('b', 'tim');
      expect(await rows('GroupMember'), isEmpty);
      expect(await groups.isInNoGroup(), isTrue);
      expect(api.calls, [
        'DELETE /api/groups/a/members/anna/',
        'DELETE /api/groups/a/members/tim/',
        'DELETE /api/groups/b/members/tim/',
      ]);
      expect(syncs, 3);
    });

    test('"in no group" is only said if the server said so', () async {
      onGroups = () => throw httpError(404, '/api/groups/');
      await sync.sync();
      expect(await names(), isEmpty);
      expect(await groups.isInNoGroup(), isFalse);
      onGroups = () => [];
      await sync.sync();
      expect(await groups.isInNoGroup(), isTrue);
    });

    test('counts what still has to be uploaded in a group', () async {
      await sessions.saveSessionForSync(run('r1', group: 'a'));
      await sessions.saveSessionForSync(run('r2', group: 'b'));
      await events.saveEventForSync(
          const Event(id: 'e1', name: 'Kirmes', groupID: 'a'));
      expect(await groups.countPending('a'), 2);
      expect(await groups.countPending('b'), 1);
      await sessions.markSynced('r1', 1, deleted: false);
      expect(await groups.countPending('a'), 1);
    });
  });

  group('someone else signs in on the same phone', () {
    late ProviderContainer container;
    late MemoryStorage storage;

    /// Starts the app, logged in as whoever is in [storage].
    Future<void> start() async {
      final authDio = Dio(BaseOptions(baseUrl: 'http://test'))
        ..httpClientAdapter = FakeAdapter((o) async {
          final user = ((o.data as Map)['email'] as String).split('@').first;
          return json(
              200, {'access': jwt({'user_id': user}), 'refresh': jwt({})});
        });
      container = ProviderContainer(overrides: [
        databaseHelperProvider.overrideWithValue(db),
        dbChangeBusProvider.overrideWithValue(bus),
        autoSyncControllerProvider.overrideWithValue(_NoSync()),
        authRepositoryProvider.overrideWithValue(
            AuthRepository(storage: storage, authDio: authDio)),
      ]);
      addTearDown(container.dispose);
      while (container.read(authControllerProvider).isLoading) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    Future<void> login(String user) async {
      await container
          .read(authControllerProvider.notifier)
          .login('$user@example.com', 'x');
      expect(container.read(authControllerProvider).userId, user);
    }

    Future<void> logout() =>
        container.read(authControllerProvider.notifier).logout();

    /// Data of Tim: synced and still to be uploaded.
    Future<void> fill() async {
      await users.upsertFromServer({'id': 'tim', 'username': 'tim'});
      await groups.replaceFromServer([serverGroup('a', ['tim'])]);
      await events.upsertFromServer({'id': 'e', 'name': 'Fest', 'group': 'a'});
      await sessions.upsertFromServer({...serverSession('r'), 'group': 'a'});
      await sessions.saveSessionForSync(run('pending', group: 'a'));
      await users.insertGuest('Anna', groupID: 'a');
      await db.setDbSequence(42);
      await db.setSyncEpoch('tims');
    }

    Future<void> expectNothingOfTim() async {
      for (final table in [
        'Session', 'Event', 'User', 'AppGroup', 'GroupMember', 'ResyncSeen',
      ]) {
        expect(await rows(table), isEmpty, reason: table);
      }
      expect(await db.getCurrentDbSequence(), 0);
      expect(await db.getSyncEpoch(), isNull);
      expect(await db.areGroupsLoaded(), isFalse);
      expect(await db.countPending(), 0);
    }

    setUp(() => storage = MemoryStorage());

    test('they see nothing of the previous one and upload nothing', () async {
      await start();
      await login('tim');
      await fill();
      expect(await db.countPending(), 2);
      await logout();

      await login('berta');

      await expectNothingOfTim();
      await sync.sync();
      expect(api.calls, ['GET /api/groups/', 'GET /api/sync/']);
    });

    test('the same user finds everything again', () async {
      await start();
      await login('tim');
      await fill();
      await logout();
      await login('tim');
      expect(await db.countPending(), 2);
      expect(await db.getCurrentDbSequence(), 42);
    });

    test('also if the app never noted whose data it is', () async {
      // Updates from older versions emptied that field while logged in.
      storage = MemoryStorage({
        'access_token': jwt({'user_id': 'tim'}),
        'refresh_token': jwt({}),
      });
      await fill();
      expect(await db.getOwner(), isNull);
      await start();
      expect(await db.getOwner(), 'tim');
      expect(await db.countPending(), 2);
      await logout();
      await login('berta');
      await expectNothingOfTim();
    });

    test('a sync that is still running stops', () async {
      await db.claimFor('tim');
      await fill();
      // Berta logs in while the server takes its time to answer.
      onFeed = (_) => db.claimFor('berta').then((_) => feedPage([
            change(43, 'session', 'late', 'upsert', serverSession('late')),
          ], next: 43, epoch: 'tims'));
      await expectLater(sync.pull(), throwsStateError);
      await expectNothingOfTim();

      await db.claimFor('tim');
      await sessions.saveSessionForSync(run('one'));
      await sessions.saveSessionForSync(run('two'));
      api.calls.clear();
      api.handler = (_, __, ___, ____) => db.claimFor('berta');
      await expectLater(sync.push(), throwsStateError);
      expect(api.calls, hasLength(1));
      await expectNothingOfTim();
    });
  });
}
