import 'dart:async';

import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/repositories/synced_table.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite/sqflite.dart';

class EventRepository {
  EventRepository(this._db, this._bus, {this.onLocalChange});

  final DatabaseHelper _db;
  final StreamController<DbTopic> _bus;
  static const _table = SyncedTable('Event', 'eventID');

  /// Called after a local write that needs uploading.
  final void Function()? onLocalChange;

  // --- READ ---

  /// The events of a group. Null = of all groups.
  Future<List<Event>> getAllEvents({String? groupID}) async {
    final db = await _db.database;
    final rows = await db.query(
      'Event',
      where: [
        'localDeletedAt IS NULL',
        if (groupID != null) inGroupSql(),
      ].join(' AND '),
      whereArgs: [if (groupID != null) groupID],
      orderBy: 'dateFrom DESC',
    );
    return rows.map(Event.fromDb).toList();
  }

  Future<Event?> getEventById(String id) async {
    final db = await _db.database;
    final rows = await db.query(
      'Event',
      where: 'eventID = ? AND localDeletedAt IS NULL',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Event.fromDb(rows.first);
  }

  Future<List<EventStats>> getTopEventsByUser(
    String userId, {
    int limit = 3,
  }) async {
    final db = await _db.database;
    final res = await db.rawQuery('''
      SELECT
        e.eventID,
        e.name,
        COUNT(s.sessionID) as count,
        COALESCE(SUM(s.volumeML), 0) as totalVol
      FROM Session s
      JOIN Event e ON s.eventID = e.eventID
      WHERE s.userID = ? AND s.localDeletedAt IS NULL AND s.eventID IS NOT NULL
      GROUP BY s.eventID
      ORDER BY count DESC
      LIMIT ?
    ''', [userId, limit]);
    return res.map(EventStats.fromRow).toList();
  }

  // --- LOCAL WRITES (become pending, uploaded by SyncService) ---

  Future<void> saveEventForSync(Event event) async {
    await _table.saveLocal(await _db.database, event.toDb());
    _changed();
  }

  Future<void> markEventAsDeleted(String eventID) async {
    await _table.markDeletedLocal(await _db.database, eventID);
    _changed();
  }

  void _changed() {
    _bus.add(DbTopic.events);
    onLocalChange?.call();
  }

  // --- SYNC ---

  Future<List<Pending<Event>>> getPendingEvents() async {
    final rows = await _table.pendingRows(await _db.database);
    return [for (final r in rows) pendingFromRow(r, Event.fromDb(r))];
  }

  Future<void> markSynced(String eventID, int rev,
          {required bool deleted}) async =>
      _table.markSynced(await _db.database, eventID, rev, deleted: deleted);

  /// See [SyncedTable.applyFromServer].
  Future<void> upsertFromServer(Map<String, dynamic> data, {Batch? batch}) =>
      _db.write(batch,
          (b) => _table.applyFromServer(b, Event.fromServer(data).toDb()));

  /// Runs of the event keep their eventID and show without an event name.
  Future<void> deleteFromServer(String eventID, {Batch? batch}) =>
      _db.write(batch, (b) => _table.deleteFromServer(b, eventID));
}
