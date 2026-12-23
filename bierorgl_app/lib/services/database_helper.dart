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

  static const schemaVersion = 4;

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
      onUpgrade: _onUpgrade,
    );
  }

  // --- SCHEMA ---
  //
  // To change the schema: bump [schemaVersion], add the change to _onCreate
  // (fresh installs) AND add an `if (oldVersion < N)` step to _onUpgrade
  // (existing installs). Never edit an existing upgrade step.

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // v2: guest users (created in-app, uploaded via /api/guests/)
      await db.execute(
          'ALTER TABLE User ADD COLUMN isGuest INTEGER NOT NULL DEFAULT 0');
    }
    if (oldVersion < 3) {
      // v3: localRev lets the sync tell whether a row was edited while its
      // upload was in flight (see SYNC.md).
      await db.execute(
          'ALTER TABLE Event ADD COLUMN localRev INTEGER NOT NULL DEFAULT 0');
      await db.execute(
          'ALTER TABLE Session ADD COLUMN localRev INTEGER NOT NULL DEFAULT 0');
      await _createIndexes(db);
      // Picking "Kein Event" used to store this text as the event id. The
      // server rejects it, so those runs never uploaded. Repair them.
      await db.execute(
          "UPDATE Session SET eventID = NULL WHERE eventID = 'Kein Event ausgewählt'");
    }
    if (oldVersion < 4) {
      // v4: sync epoch and full resync (see SYNC.md, "Full resync").
      await db.execute('ALTER TABLE Metadata ADD COLUMN syncEpoch TEXT');
      await db.execute('ALTER TABLE Metadata ADD COLUMN resyncPending '
          'INTEGER NOT NULL DEFAULT 0');
      await _createResyncSeen(db);
    }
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
        localDeletedAt TEXT,
        syncStatus TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE Event (
        eventID TEXT PRIMARY KEY,
        name TEXT,
        description TEXT,
        dateFrom TEXT,
        dateTo TEXT,
        latitude REAL,
        longitude REAL,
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
        resyncPending INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.insert('Metadata', {'dbSequence': 0, 'loggedInUserID': null});
    await _createResyncSeen(db);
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

  Future<void> updateLoggedInUser(String? userID) async {
    final db = await database;
    await db.update('Metadata', {'loggedInUserID': userID});
  }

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
  Future<void> markSeenInResync(DatabaseExecutor txn, String type, String id) =>
      txn.insert('ResyncSeen', {'type': type, 'id': id},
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

/// Insert [row], or update the existing row with the same [idColumn].
///
/// Use this instead of `ConflictAlgorithm.replace`: REPLACE deletes the old
/// row first, which resets columns missing from [row] (like localRev) and
/// would fire ON DELETE CASCADE if foreign keys were ever enabled.
Future<void> upsertRow(
  DatabaseExecutor db,
  String table,
  String idColumn,
  Map<String, Object?> row,
) async {
  final updated = await db.update(table, row,
      where: '$idColumn = ?', whereArgs: [row[idColumn]]);
  if (updated == 0) await db.insert(table, row);
}

// --- CHANGE BUS ---
//
// Repositories add a topic after every write; StreamProviders re-run their
// query when their topic fires.

enum DbTopic { events, sessions, users, metadata, all }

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

/// Emits [query]'s result now and after every change to one of [topics].
/// A failing query emits an error but keeps watching, so the screen
/// recovers on the next change instead of staying broken.
Stream<T> watchQueryMulti<T>({
  required Stream<DbTopic> bus,
  required Set<DbTopic> topics,
  required Future<T> Function() query,
}) async* {
  yield* Stream.fromFuture(query());
  await for (final t in bus) {
    if (t == DbTopic.all || topics.contains(t)) {
      yield* Stream.fromFuture(query());
    }
  }
}
