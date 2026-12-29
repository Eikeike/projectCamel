import 'dart:async';

import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite/sqflite.dart';

/// The groups of the logged-in user and who is in them: a copy of
/// `GET /api/groups/`, replaced as a whole with every sync.
class GroupRepository {
  GroupRepository(this._db, this._bus);

  final DatabaseHelper _db;
  final StreamController<DbTopic> _bus;

  /// The group the user has been in the longest comes first.
  Future<List<AppGroup>> getGroups() async {
    final db = await _db.database;
    // rowid: in the order the server sent them.
    final rows = await db.query('AppGroup', orderBy: 'rowid');
    return rows.map(AppGroup.fromDb).toList();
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
      // The server doesn't know guests yet that weren't uploaded.
      await txn.delete('GroupMember',
          where: 'userID NOT IN '
              '(SELECT userID FROM User WHERE isGuest = 1 AND syncStatus = ?)',
          whereArgs: [SyncStatus.pendingCreate.value]);
      for (final group in groups) {
        await txn.insert('AppGroup', {
          'groupID': group['id'] as String,
          'name': group['name'] as String,
          'role': group['role'] as String,
        });
        for (final member in group['members'] as List<dynamic>) {
          await txn.insert(
              'GroupMember',
              {
                'groupID': group['id'] as String,
                'userID': member['user'] as String,
                'role': member['role'] as String,
              },
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await _db.setGroupsLoaded(loaded, executor: txn);
    });
    _bus.add(DbTopic.groups);
  }
}
