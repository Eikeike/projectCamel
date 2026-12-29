import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart';
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/core/environment.dart';
import 'package:sqflite/sqflite.dart';

/// Opens the local SQLite database and owns its schema and the Metadata
/// table. Reading and writing User/Event/Session lives in the repositories
/// (lib/repositories/). See SYNC.md for the rules those writes follow.
class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._(null);

  factory DatabaseHelper() => _instance;

  DatabaseHelper._(this._path);

  /// A separate database, e.g. `inMemoryDatabasePath` with sqflite_common_ffi.
  @visibleForTesting
  DatabaseHelper.forTesting(String path) : this._(path);

  static const schemaVersion = 8;

  final String? _path;
  Database? _database;
  Future<Database>? _opening;

  Future<Database> get database async {
    if (_database != null) return _database!;
    // Concurrent first callers share one open() instead of racing.
    return _opening ??= _open().then((db) => _database = db);
  }

  Future<void> close() async {
    final db = await _opening;
    await db?.close();
    _database = null;
    _opening = null;
  }

  Future<Database> _open() async {
    // One database per environment: rows recorded against dev must never be
    // uploaded to prod. Prod keeps the original name (existing installs).
    final path = _path ??
        join(await getDatabasesPath(),
            'bierorglDB${AppEnvironment.storageSuffix}.db');
    return openDatabase(
      path,
      version: schemaVersion,
      onCreate: _onCreate,
      onUpgrade: _upgrade,
      // An older build on the same install (dev): same as an upgrade.
      onDowngrade: _rebuild,
    );
  }

  /// Queues writes on [batch], or runs them right away in a batch of their
  /// own if it is null. Lets the sync apply a whole page in one go.
  Future<void> write(Batch? batch, void Function(Batch batch) queue) async {
    if (batch != null) return queue(batch);
    final own = (await database).batch();
    queue(own);
    await own.commit(noResult: true);
  }

  // --- SCHEMA ---
  //
  // The local database is a copy of the server. To change the schema: edit
  // _onCreate and bump [schemaVersion]. Existing installs then drop all
  // tables and pull everything again (cursor 0). Rows that were never
  // uploaded are lost; that is accepted. The steps from 6 (groups) and 7
  // (event icons) are the exception, they keep them.

  Future<void> _upgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 6) return _rebuild(db, oldVersion, newVersion);
    if (oldVersion < 7) {
      await db.execute('ALTER TABLE Event ADD COLUMN groupID TEXT');
      await db.execute('ALTER TABLE Session ADD COLUMN groupID TEXT');
      await db.execute('ALTER TABLE Metadata '
          'ADD COLUMN groupsLoaded INTEGER NOT NULL DEFAULT 0');
      await _createGroups(db);
    }
    await db.execute('ALTER TABLE Event ADD COLUMN icon TEXT');
    // Pull everything again to learn the groups and icons of the rows we have.
    // Nothing disappears meanwhile, see "Full resync" below.
    await db.delete('ResyncSeen');
    await _setMetadata({'dbSequence': 0, 'syncEpoch': null, 'resyncPending': 1},
        executor: db);
  }

  Future<void> _rebuild(Database db, int oldVersion, int newVersion) async {
    final tables = await db.rawQuery("SELECT name FROM sqlite_master "
        "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
        "AND name NOT LIKE 'android_%'");
    for (final t in tables) {
      await db.execute('DROP TABLE IF EXISTS "${t['name']}"');
    }
    await _onCreate(db, newVersion);
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE User (
        userID TEXT PRIMARY KEY,
        firstname TEXT,
        lastname TEXT,
        username TEXT,
        eMail TEXT,
        bio TEXT,
        isGuest INTEGER NOT NULL DEFAULT 0,
        avatarVersion TEXT,
        localDeletedAt TEXT,
        syncStatus TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE Event (
        eventID TEXT PRIMARY KEY,
        groupID TEXT,
        name TEXT,
        description TEXT,
        icon TEXT,
        dateFrom TEXT,
        dateTo TEXT,
        latitude REAL,
        longitude REAL,
        createdBy TEXT,
        localDeletedAt TEXT,
        syncStatus TEXT,
        localRev INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // No FOREIGN KEY constraints on purpose: the server is the source of
    // truth, and sync can briefly deliver a run before its user/event (or
    // after their deletion). Queries LEFT JOIN instead.
    await db.execute('''
      CREATE TABLE Session (
        sessionID TEXT PRIMARY KEY,
        groupID TEXT,
        volumeML INTEGER,
        name TEXT,
        description TEXT,
        latitude REAL,
        longitude REAL,
        startedAt TEXT,
        userID TEXT,
        eventID TEXT,
        durationMS INTEGER,
        valuesJSON TEXT,
        calibrationFactor INTEGER,
        localDeletedAt TEXT,
        syncStatus TEXT,
        localRev INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await _createIndexes(db);

    await db.execute('''
      CREATE TABLE Metadata (
        dbSequence INTEGER DEFAULT 0,
        loggedInUserID TEXT,
        syncEpoch TEXT,
        resyncPending INTEGER NOT NULL DEFAULT 0,
        groupsLoaded INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.insert('Metadata', {'dbSequence': 0, 'loggedInUserID': null});
    await _createResyncSeen(db);
    await _createGroups(db);
  }

  /// The user's groups and their current members, see GroupRepository.
  Future<void> _createGroups(Database db) async {
    await db.execute('''
      CREATE TABLE AppGroup (
        groupID TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        role TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE GroupMember (
        groupID TEXT NOT NULL,
        userID TEXT NOT NULL,
        role TEXT NOT NULL,
        PRIMARY KEY (groupID, userID)
      )
    ''');
  }

  /// Ids the running full resync has received (see [finishResync]).
  Future<void> _createResyncSeen(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ResyncSeen (
        type TEXT NOT NULL,
        id TEXT NOT NULL,
        PRIMARY KEY (type, id)
      )
    ''');
  }

  Future<void> _createIndexes(Database db) async {
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_session_user ON Session (userID)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_session_event ON Session (eventID)');
  }

  // --- METADATA ---

  /// The account this database belongs to. It stays after a logout, so the
  /// same user finds their data (and what wasn't uploaded yet) again.
  Future<String?> getOwner({DatabaseExecutor? executor}) async {
    final rows = await (executor ?? await database)
        .query('Metadata', columns: ['loggedInUserID'], limit: 1);
    return rows.isEmpty ? null : rows.first['loggedInUserID'] as String?;
  }

  /// Makes this the database of [userID]. If it belonged to someone else,
  /// everything in it is deleted first: [userID] must not see it, and must
  /// not upload what the other one hadn't uploaded yet.
  Future<void> claimFor(String userID) async {
    await (await database).transaction((txn) async {
      final owner = await getOwner(executor: txn);
      if (owner == userID) return;
      if (owner != null) {
        for (final table in const [
          'Session',
          'Event',
          'User',
          'AppGroup',
          'GroupMember',
          'ResyncSeen',
        ]) {
          await txn.delete(table);
        }
        await _setMetadata({
          'dbSequence': 0,
          'syncEpoch': null,
          'resyncPending': 0,
          'groupsLoaded': 0,
        }, executor: txn);
      }
      await _setMetadata({'loggedInUserID': userID}, executor: txn);
    });
  }

  /// How many runs, events and guests still have to be uploaded.
  Future<int> countPending() async {
    final db = await database;
    final rows = await db.rawQuery([
      for (final table in const ['Session', 'Event', 'User'])
        "SELECT COUNT(*) AS n FROM $table WHERE syncStatus LIKE 'PENDING%'",
    ].join(' UNION ALL '));
    return rows.fold<int>(0, (sum, row) => sum + (row['n'] as int));
  }

  /// Whether the server has told us the user's groups. Then "no groups"
  /// means that they are in none; otherwise we just don't know.
  Future<bool> areGroupsLoaded() async {
    final rows = await (await database)
        .query('Metadata', columns: ['groupsLoaded'], limit: 1);
    return rows.isNotEmpty && rows.first['groupsLoaded'] == 1;
  }

  Future<void> setGroupsLoaded(bool value, {DatabaseExecutor? executor}) =>
      _setMetadata({'groupsLoaded': value ? 1 : 0}, executor: executor);

  /// The sync cursor: the highest ChangeLog seq applied locally.
  Future<int> getCurrentDbSequence({DatabaseExecutor? executor}) async {
    final db = executor ?? await database;
    final rows = await db.query('Metadata', columns: ['dbSequence'], limit: 1);
    if (rows.isEmpty) {
      await db.insert('Metadata', {'dbSequence': 0});
      return 0;
    }
    return (rows.first['dbSequence'] as num?)?.toInt() ?? 0;
  }

  Future<void> setDbSequence(int newValue, {DatabaseExecutor? executor}) =>
      _setMetadata({'dbSequence': newValue}, executor: executor);

  Future<void> _setMetadata(Map<String, Object?> values,
      {DatabaseExecutor? executor}) async {
    final db = executor ?? await database;
    final updated = await db.update('Metadata', values);
    if (updated == 0) await db.insert('Metadata', values);
  }

  // --- FULL RESYNC ---
  //
  // When the server answers a pull with `reset`, the local copy can't be
  // continued (other database, cleaned-up feed). We then pull everything
  // from cursor 0 and afterwards drop synced rows the server didn't send.
  // Nothing is deleted up front, so screens keep their data meanwhile and an
  // interrupted resync simply continues on the next sync.

  /// The epoch of the feed our cursor belongs to; null until the server
  /// first sends one.
  Future<String?> getSyncEpoch() async {
    final rows = await (await database)
        .query('Metadata', columns: ['syncEpoch'], limit: 1);
    return rows.isEmpty ? null : rows.first['syncEpoch'] as String?;
  }

  Future<void> setSyncEpoch(String epoch, {DatabaseExecutor? executor}) =>
      _setMetadata({'syncEpoch': epoch}, executor: executor);

  Future<bool> isResyncPending() async {
    final rows = await (await database)
        .query('Metadata', columns: ['resyncPending'], limit: 1);
    return rows.isNotEmpty && rows.first['resyncPending'] == 1;
  }

  /// Starts a full resync against the feed [epoch]: cursor back to 0.
  Future<void> startResync(String epoch) async {
    await (await database).transaction((txn) async {
      await txn.delete('ResyncSeen');
      await _setMetadata(
          {'dbSequence': 0, 'syncEpoch': epoch, 'resyncPending': 1},
          executor: txn);
    });
  }

  /// Records that the running resync received [type]/[id] from the server.
  void markSeenInResync(Batch batch, String type, String id) =>
      batch.insert('ResyncSeen', {'type': type, 'id': id},
          conflictAlgorithm: ConflictAlgorithm.ignore);

  /// Ends a full resync: deletes synced rows the server didn't send, i.e.
  /// rows that no longer exist there. Rows with unsent local changes stay.
  /// Returns the number of deleted rows.
  Future<int> finishResync() async {
    var deleted = 0;
    await (await database).transaction((txn) async {
      for (final (table, idColumn, type) in const [
        ('Session', 'sessionID', 'session'),
        ('Event', 'eventID', 'event'),
        ('User', 'userID', 'user'),
      ]) {
        deleted += await txn.delete(table,
            where: 'syncStatus = ? AND $idColumn NOT IN '
                '(SELECT id FROM ResyncSeen WHERE type = ?)',
            whereArgs: [SyncStatus.synced.value, type]);
      }
      await txn.delete('ResyncSeen');
      await _setMetadata({'resyncPending': 0}, executor: txn);
    });
    return deleted;
  }
}

/// Insert [row], or update the existing row with the same [idColumn]. With
/// [onlyIf] (an SQL condition), an existing row that doesn't match it is left
/// alone.
///
/// Use this instead of `ConflictAlgorithm.replace`: REPLACE deletes the old
/// row first, which resets columns missing from [row] (like localRev) and
/// would fire ON DELETE CASCADE if foreign keys were ever enabled.
void upsertRow(
  Batch batch,
  String table,
  String idColumn,
  Map<String, Object?> row, {
  String? onlyIf,
}) {
  batch.update(table, row,
      where: '$idColumn = ?${onlyIf == null ? '' : ' AND ($onlyIf)'}',
      whereArgs: [row[idColumn]]);
  // Does nothing if the row exists.
  batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.ignore);
}

// --- CHANGE BUS ---
//
// Repositories add a topic after every write; StreamProviders re-run their
// query when their topic fires.

enum DbTopic { events, sessions, users, groups, metadata, all }

final dbChangeBusProvider = Provider<StreamController<DbTopic>>((ref) {
  final controller = StreamController<DbTopic>.broadcast();
  ref.onDispose(controller.close);
  return controller;
});

Stream<T> watchQuery<T>({
  required Stream<DbTopic> bus,
  required DbTopic topic,
  required Future<T> Function() query,
}) =>
    watchQueryMulti(bus: bus, topics: {topic}, query: query);

/// Emits [query]'s result now and after changes to one of [topics].
///
/// Changes that arrive while a query runs, or while nobody is watching
/// (Riverpod pauses providers of hidden screens), are combined into a single
/// new query. A failing query emits an error but keeps watching, so the
/// screen recovers on the next change instead of staying broken.
Stream<T> watchQueryMulti<T>({
  required Stream<DbTopic> bus,
  required Set<DbTopic> topics,
  required Future<T> Function() query,
}) {
  late final StreamController<T> out;
  StreamSubscription<DbTopic>? changes;
  var outdated = true;
  var running = false;

  Future<void> refresh() async {
    if (running) return; // the loop below picks up the change
    running = true;
    while (outdated && out.hasListener && !out.isPaused) {
      outdated = false;
      try {
        final result = await query();
        if (!out.isClosed) out.add(result);
      } catch (e, s) {
        if (!out.isClosed) out.addError(e, s);
      }
    }
    running = false;
  }

  out = StreamController<T>(
    onListen: () {
      // Listen before the first query, so no change in between is missed.
      changes = bus.listen((t) {
        if (t == DbTopic.all || topics.contains(t)) {
          outdated = true;
          refresh();
        }
      }, onDone: out.close);
      refresh();
    },
    onResume: refresh,
    onCancel: () => changes?.cancel(),
  );
  return out.stream;
}
