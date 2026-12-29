import 'dart:async';

import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite/sqflite.dart';

/// The groups of the logged-in user and who is in them: a copy of
/// `GET /api/groups/`, replaced as a whole with every sync. In between,
/// GroupService applies what the user does in a group.
class GroupRepository {
  GroupRepository(this._db, this._bus);

  final DatabaseHelper _db;
  final StreamController<DbTopic> _bus;

  /// The group the user has been in the longest comes first.
  Future<List<AppGroup>> getGroups() async {
    final db = await _db.database;
    // rowid: in the order the server sent them.
    final rows = await db.rawQuery('''
      SELECT g.*, (SELECT COUNT(*) FROM GroupMember m
                   WHERE m.groupID = g.groupID) AS memberCount
      FROM AppGroup g ORDER BY g.rowid''');
    return rows.map(AppGroup.fromDb).toList();
  }

  /// Whether the user is in no group at all. False as long as we don't know.
  Future<bool> isInNoGroup() async =>
      await _db.areGroupsLoaded() && (await getGroups()).isEmpty;

  /// The current members; people with an account come first. Someone whose
  /// profile the sync hasn't brought yet is missing.
  Future<List<GroupMember>> getMembers(String groupID) async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT u.*, m.role FROM GroupMember m
      JOIN User u ON u.userID = m.userID
      WHERE m.groupID = ? AND u.localDeletedAt IS NULL
      ORDER BY u.isGuest, COALESCE(u.username, u.firstname) COLLATE NOCASE''',
        [groupID]);
    return [
      for (final row in rows)
        GroupMember(
            user: User.fromDb(row), isAdmin: row['role'] == AppGroup.adminRole),
    ];
  }

  /// How many runs and events of this group still have to be uploaded.
  Future<int> countPending(String groupID) async {
    final db = await _db.database;
    final rows = await db.rawQuery([
      for (final table in const ['Session', 'Event'])
        "SELECT COUNT(*) AS n FROM $table "
            "WHERE groupID = ? AND syncStatus LIKE 'PENDING%'",
    ].join(' UNION ALL '), [groupID, groupID]);
    return rows.fold<int>(0, (sum, row) => sum + (row['n'] as int));
  }

  /// Applies the server's answer, as it came. Throws if it is unusable,
  /// and then changes nothing.
  Future<void> replaceFromServer(List<dynamic> groups) =>
      _replace(groups.cast<Map<String, dynamic>>(), loaded: true);

  /// The server doesn't know groups: there is nothing to filter by.
  Future<void> clearUnsupported() => _replace(const [], loaded: false);

  Future<void> _replace(List<Map<String, dynamic>> groups,
      {required bool loaded}) async {
    await (await _db.database).transaction((txn) async {
      await txn.delete('AppGroup');
      await _clearMembers(txn);
      for (final group in groups) {
        await _write(txn, group);
      }
      await _db.setGroupsLoaded(loaded, executor: txn);
    });
    _bus.add(DbTopic.groups);
  }

  /// Applies one group as the server answered it. A new one goes to the end.
  Future<void> saveFromServer(Map<String, dynamic> group) async {
    await (await _db.database).transaction((txn) async {
      await _clearMembers(txn, groupID: group['id'] as String);
      await _write(txn, group);
    });
    _bus.add(DbTopic.groups);
  }

  /// Not the guests that weren't uploaded: the server doesn't know them yet.
  Future<void> _clearMembers(Transaction txn, {String? groupID}) =>
      txn.delete('GroupMember',
          where: 'userID NOT IN '
              '(SELECT userID FROM User WHERE isGuest = 1 AND syncStatus = ?)'
              '${groupID == null ? '' : ' AND groupID = ?'}',
          whereArgs: [
            SyncStatus.pendingCreate.value,
            if (groupID != null) groupID,
          ]);

  Future<void> _write(Transaction txn, Map<String, dynamic> group) async {
    final batch = txn.batch();
    upsertRow(batch, 'AppGroup', 'groupID', {
      'groupID': group['id'] as String,
      'name': group['name'] as String,
      'role': group['role'] as String,
    });
    for (final member in group['members'] as List<dynamic>) {
      batch.insert(
          'GroupMember',
          {
            'groupID': group['id'] as String,
            'userID': member['user'] as String,
            'role': member['role'] as String,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  /// The user has left the group. Its runs and events go with the next sync.
  Future<void> remove(String groupID) async {
    await (await _db.database).transaction((txn) async {
      for (final table in const ['AppGroup', 'GroupMember']) {
        await txn.delete(table, where: 'groupID = ?', whereArgs: [groupID]);
      }
    });
    _bus.add(DbTopic.groups);
  }

  /// Someone else was removed from the group.
  Future<void> removeMember(String groupID, String userID) async {
    await (await _db.database).delete('GroupMember',
        where: 'groupID = ? AND userID = ?', whereArgs: [groupID, userID]);
    _bus.add(DbTopic.groups);
  }
}
