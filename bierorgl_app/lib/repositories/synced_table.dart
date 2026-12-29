import 'package:project_camel/core/constants.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite/sqflite.dart';

/// SQL for "belongs to this group", with the group's id as argument.
///
/// A row that doesn't know its group shows in every group rather than in
/// none. That is only the case until it is uploaded: it was saved while the
/// user was in no group, or before the app had groups.
String inGroupSql([String alias = '']) =>
    '(${alias}groupID = ? OR ${alias}groupID IS NULL)';

/// Sync bookkeeping shared by the tables that are edited locally and
/// uploaded (Event, Session): the `syncStatus`, `localRev` and
/// `localDeletedAt` columns. The rules are described in SYNC.md.
class SyncedTable {
  const SyncedTable(this.table, this.idColumn);

  final String table;
  final String idColumn;

  String get _byId => '$idColumn = ?';

  // --- local writes ---

  /// Creates or updates a row. A row that was never uploaded stays
  /// PENDING_CREATE; otherwise it becomes PENDING_UPDATE.
  Future<void> saveLocal(Database db, Map<String, Object?> row) {
    final id = row[idColumn];
    return db.transaction((txn) async {
      final existing = await txn.query(table,
          columns: ['syncStatus', 'localRev'],
          where: _byId,
          whereArgs: [id],
          limit: 1);
      final values = {...row, 'localDeletedAt': null};
      if (existing.isEmpty) {
        await txn.insert(table, {
          ...values,
          'syncStatus': SyncStatus.pendingCreate.value,
          'localRev': 1,
        });
        return;
      }
      final current = pendingFromRow(existing.first, null);
      await txn.update(
        table,
        {
          ...values,
          'syncStatus': current.status == SyncStatus.pendingCreate
              ? SyncStatus.pendingCreate.value
              : SyncStatus.pendingUpdate.value,
          'localRev': current.rev + 1,
        },
        where: _byId,
        whereArgs: [id],
      );
    });
  }

  /// Hides the row and queues the delete for upload.
  Future<void> markDeletedLocal(Database db, String id) => db.rawUpdate('''
        UPDATE $table
        SET localDeletedAt = ?, syncStatus = ?, localRev = localRev + 1
        WHERE $_byId
      ''', [
        DateTime.now().toUtc().toIso8601String(),
        SyncStatus.pendingDelete.value,
        id,
      ]);

  // --- sync ---

  Future<List<Map<String, dynamic>>> pendingRows(Database db) => db.query(
        table,
        where: 'syncStatus IN (?, ?, ?)',
        whereArgs: [
          SyncStatus.pendingCreate.value,
          SyncStatus.pendingUpdate.value,
          SyncStatus.pendingDelete.value,
        ],
      );

  /// Records a successful upload of revision [rev]. If the row was edited
  /// meanwhile (localRev moved on) it stays pending and goes up next time.
  /// An uploaded delete removes the local tombstone.
  Future<void> markSynced(Database db, String id, int rev,
      {required bool deleted}) async {
    final where = '$_byId AND localRev = ?';
    if (deleted) {
      await db.delete(table, where: where, whereArgs: [id, rev]);
    } else {
      await db.update(table, {'syncStatus': SyncStatus.synced.value},
          where: where, whereArgs: [id, rev]);
    }
  }

  /// Applies a row from the sync feed. Changes nothing if the local copy has
  /// changes that haven't been uploaded yet: those win, and are uploaded on
  /// the next push.
  void applyFromServer(Batch batch, Map<String, Object?> row) => upsertRow(
        batch,
        table,
        idColumn,
        {
          'localDeletedAt': null,
          ...row,
          'syncStatus': SyncStatus.synced.value,
        },
        onlyIf: "syncStatus IS NULL OR syncStatus NOT LIKE 'PENDING%'",
      );

  /// Applies a deletion from the sync feed (or a 404 from the server).
  /// Deletes win over unsent local edits.
  void deleteFromServer(Batch batch, String id) =>
      batch.delete(table, where: _byId, whereArgs: [id]);
}
