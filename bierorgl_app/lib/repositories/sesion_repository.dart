import 'dart:async';

import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/repositories/synced_table.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite/sqflite.dart';

/// Everything except valuesJSON: the measurement is by far the largest
/// column, and lists don't show it.
const _listColumns = '''
  s.sessionID, s.groupID, s.volumeML, s.name, s.description, s.latitude, s.longitude,
  s.startedAt, s.userID, s.eventID, s.durationMS, s.calibrationFactor,
  e.name AS eventName, $userDisplayNameSql AS userDisplayName,
  u.avatarVersion AS userAvatarVersion''';

const _sessionJoins = '''
  FROM Session s
  LEFT JOIN Event e ON e.eventID = s.eventID
  LEFT JOIN User u ON u.userID = s.userID
''';

class SessionRepository {
  SessionRepository(this._db, this._bus, {this.onLocalChange});

  final DatabaseHelper _db;
  final StreamController<DbTopic> _bus;
  static const _table = SyncedTable('Session', 'sessionID');

  /// Called after a local write that needs uploading.
  final void Function()? onLocalChange;

  // --- READ ---

  // Lists come without [Session.valuesJSON], use [getSessionById] for it.

  /// Non-deleted sessions, newest first, with their measurements.
  Future<List<Session>> getAllSessions() => _query(
        where: 's.localDeletedAt IS NULL',
        orderBy: 's.startedAt DESC',
        withValues: true,
      );

  /// The complete run, with its measurement.
  Future<Session?> getSessionById(String id) async {
    final rows = await _query(
        where: 's.sessionID = ? AND s.localDeletedAt IS NULL',
        args: [id],
        withValues: true);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Session>> getSessionsByUserID(String userID) => _query(
        where: 's.userID = ? AND s.localDeletedAt IS NULL',
        args: [userID],
        orderBy: 's.startedAt DESC',
      );

  Future<List<Session>> getSessionsByEventID(String eventID) => _query(
        where: 's.eventID = ? AND s.localDeletedAt IS NULL',
        args: [eventID],
        orderBy: 's.startedAt DESC',
      );

  /// The event's runs with their measurements, for its recap.
  Future<List<Session>> getEventRunsWithValues(String eventID) => _query(
        where: 's.eventID = ? AND s.localDeletedAt IS NULL',
        args: [eventID],
        orderBy: 's.startedAt ASC',
        withValues: true,
      );

  /// All runs of [userIDs] before [time] in a group (null = in any), at any
  /// event or none.
  Future<List<Session>> getRunsBefore(DateTime time,
          {required Set<String> userIDs, String? groupID}) =>
      _query(
        where: [
          's.startedAt < ? AND s.localDeletedAt IS NULL',
          's.userID IN (${List.filled(userIDs.length, '?').join(',')})',
          if (groupID != null) inGroupSql('s.'),
        ].join(' AND '),
        args: [
          time.toUtc().toIso8601String(),
          ...userIDs,
          if (groupID != null) groupID,
        ],
      );

  /// When the last run of each event was, by event id.
  Future<Map<String, DateTime>> getLastRunPerEvent() async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT eventID, MAX(startedAt) AS lastRun
      FROM Session
      WHERE eventID IS NOT NULL AND startedAt IS NOT NULL
        AND localDeletedAt IS NULL
      GROUP BY eventID
    ''');
    return {
      for (final row in rows)
        row['eventID'] as String: DateTime.parse(row['lastRun'] as String),
    };
  }

  Future<List<Session>> _query({
    required String where,
    List<Object?> args = const [],
    String? orderBy,
    bool withValues = false,
  }) async {
    final db = await _db.database;
    final sql = StringBuffer('SELECT $_listColumns')
      ..writeln(withValues ? ', s.valuesJSON' : '')
      ..write(_sessionJoins)
      ..writeln('WHERE $where');
    if (orderBy != null) sql.writeln('ORDER BY $orderBy');
    final rows = await db.rawQuery(sql.toString(), args);
    return rows.map(Session.fromDb).toList(growable: false);
  }

  // --- LOCAL WRITES (become pending, uploaded by SyncService) ---

  /// A run without [Session.valuesJSON] keeps the stored measurement: it
  /// was probably loaded by a list query, and must not erase it.
  Future<void> saveSessionForSync(Session session) async {
    final row = session.toDb();
    if (session.valuesJSON == null) row.remove('valuesJSON');
    await _table.saveLocal(await _db.database, row);
    _changed();
  }

  /// Leaves the rest of the run as it is. Does nothing if it was deleted.
  Future<void> setCalibrationFactor(String sessionID, int factor) async {
    if (await getSessionById(sessionID) == null) return;
    await _table.saveLocal(await _db.database,
        {'sessionID': sessionID, 'calibrationFactor': factor});
    _changed();
  }

  Future<void> markSessionAsDeleted(String sessionID) async {
    await _table.markDeletedLocal(await _db.database, sessionID);
    _changed();
  }

  void _changed() {
    _bus.add(DbTopic.sessions);
    onLocalChange?.call();
  }

  // --- SYNC ---

  Future<List<Pending<Session>>> getPendingSessions() async {
    final rows = await _table.pendingRows(await _db.database);
    return [for (final r in rows) pendingFromRow(r, Session.fromDb(r))];
  }

  Future<void> markSynced(String sessionID, int rev,
          {required bool deleted}) async =>
      _table.markSynced(await _db.database, sessionID, rev, deleted: deleted);

  /// See [SyncedTable.applyFromServer].
  Future<void> upsertFromServer(Map<String, dynamic> data, {Batch? batch}) =>
      _db.write(
          batch,
          (b) => _table.applyFromServer(b, {
                ...Session.fromServer(data).toDb(),
                'localDeletedAt': data['deleted_at'] as String?,
              }));

  Future<void> deleteFromServer(String sessionID, {Batch? batch}) =>
      _db.write(batch, (b) => _table.deleteFromServer(b, sessionID));

  // --- LEADERBOARD ---
  // Of one group; null = of all.

  /// Runs list. Includes runs of deleted users ("Gelöschter Nutzer").
  Future<List<Session>> getLeaderboardSessions(LeaderboardFilters filters,
      {String? groupID}) {
    final (:where, :args) = _whereFor(filters, groupID);
    return _query(where: where, args: args, orderBy: _orderBy(filters.sort));
  }

  /// Per-user ranking for [metric]. Runs of deleted users are left out
  /// (INNER JOIN): one "Gelöschter Nutzer" entry would be misleading.
  Future<List<AggregatedLeaderboardEntry>> getAggregated(
      LeaderboardMetric metric, LeaderboardFilters filters,
      {String? groupID}) async {
    final (value, order) = switch (metric) {
      LeaderboardMetric.avgTime => (
          // milliseconds per liter, fastest first
          'AVG(CAST(s.durationMS AS FLOAT) / (CAST(s.volumeML AS FLOAT) / 1000.0))',
          'ASC'
        ),
      LeaderboardMetric.count => ('COUNT(s.sessionID)', 'DESC'),
      LeaderboardMetric.volume => ('SUM(s.volumeML)', 'DESC'),
    };
    final (:where, :args) = _whereFor(filters, groupID);
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT s.userID, $userDisplayNameSql AS userDisplayName,
        u.avatarVersion AS userAvatarVersion, $value AS value
      FROM Session s
      JOIN User u ON u.userID = s.userID
      WHERE $where
      GROUP BY s.userID
      ORDER BY value $order
    ''', args);
    return [
      for (final (i, row) in rows.indexed)
        AggregatedLeaderboardEntry.fromDb(row, rank: i + 1),
    ];
  }

  static String _orderBy(LeaderboardSort sort) => switch (sort) {
        LeaderboardSort.fastest => 's.durationMS ASC',
        LeaderboardSort.slowest => 's.durationMS DESC',
        LeaderboardSort.newest => 's.startedAt DESC',
        LeaderboardSort.oldest => 's.startedAt ASC',
      };

  /// WHERE clause for the leaderboard filters on Session aliased `s`, with
  /// the User table joined as `u` (LEFT JOIN for runs, JOIN for rankings).
  static ({String where, List<Object?> args}) _whereFor(
      LeaderboardFilters f, String? groupID) {
    final clauses = ['s.localDeletedAt IS NULL'];
    final args = <Object?>[];
    if (groupID != null) {
      clauses.add(inGroupSql('s.'));
      args.add(groupID);
    }
    if (f.registeredOnly) {
      // NULL = deleted account: a real user, so it stays.
      clauses.add('COALESCE(u.isGuest, 0) = 0');
    }
    if (f.userIDs.isNotEmpty) {
      clauses.add('s.userID IN (${List.filled(f.userIDs.length, '?').join(',')})');
      args.addAll(f.userIDs);
    }
    if (f.eventID != null) {
      clauses.add('s.eventID = ?');
      args.add(f.eventID);
    }
    if (f.volume.ml != null) {
      clauses.add('s.volumeML = ?');
      args.add(f.volume.ml);
    }
    return (where: clauses.join(' AND '), args: args);
  }
}
