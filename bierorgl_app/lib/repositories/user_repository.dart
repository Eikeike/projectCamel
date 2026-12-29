import 'dart:async';

import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// The local User table: real users (synced from the server) and guests
/// (created in-app, uploaded via /api/guests/).
class UserRepository {
  UserRepository(this._db, this._bus, {this.onLocalChange});

  final DatabaseHelper _db;
  final StreamController<DbTopic> _bus;

  /// Called after a local write that needs uploading.
  final void Function()? onLocalChange;

  /// Everyone we know, in any group.
  Future<List<User>> getUsers() => _query('1');

  /// Who a run in this group can be saved for: the current members, and
  /// [including], the person the run already belongs to. They may have left.
  Future<List<User>> getGroupMembers(String groupID, {String? including}) =>
      _query(
          'userID IN (SELECT userID FROM GroupMember WHERE groupID = ?) '
          'OR userID = ?',
          [groupID, including ?? '']);

  /// Who can appear in the leaderboard of this group: its members, and
  /// everyone who left but has runs there.
  Future<List<User>> getGroupMembersAndRunners(String groupID) => _query(
      'userID IN (SELECT userID FROM GroupMember WHERE groupID = ? '
      'UNION SELECT userID FROM Session '
      'WHERE groupID = ? AND localDeletedAt IS NULL)',
      [groupID, groupID]);

  Future<List<User>> _query(String where, [List<Object?>? args]) async {
    final db = await _db.database;
    final rows = await db.query(
      'User',
      where: 'localDeletedAt IS NULL AND ($where)',
      whereArgs: args,
      orderBy: 'isGuest, COALESCE(username, firstname) COLLATE NOCASE',
    );
    return rows.map(User.fromDb).toList();
  }

  Future<User?> getUserById(String userID) async {
    final db = await _db.database;
    final rows = await db.query('User',
        where: 'userID = ?', whereArgs: [userID], limit: 1);
    return rows.isEmpty ? null : User.fromDb(rows.first);
  }

  /// Creates a guest in a group (null if the user has none) locally; it is
  /// uploaded on the next sync.
  Future<String> insertGuest(String firstName, {String? groupID}) async {
    final db = await _db.database;
    final guest = User(
      id: const Uuid().v4(),
      firstName: firstName,
      // Placeholder until the server's username arrives via sync. Guests are
      // displayed by first name, so this is never shown.
      username: 'gast_${firstName.toLowerCase().replaceAll(' ', '_')}',
      isGuest: true,
    );
    await db.transaction((txn) async {
      await txn.insert('User', {
        ...guest.toDb(),
        'syncStatus': SyncStatus.pendingCreate.value,
      });
      if (groupID != null) {
        await txn.insert('GroupMember', {
          'groupID': groupID,
          'userID': guest.id,
          'role': AppGroup.memberRole,
        });
      }
    });
    _bus.add(DbTopic.users);
    if (groupID != null) _bus.add(DbTopic.groups);
    onLocalChange?.call();
    return guest.id;
  }

  Future<List<User>> getPendingGuests() async {
    final db = await _db.database;
    final rows = await db.query('User',
        where: 'isGuest = 1 AND syncStatus = ?',
        whereArgs: [SyncStatus.pendingCreate.value]);
    return rows.map(User.fromDb).toList();
  }

  /// The group a guest was created in, null if that isn't known.
  Future<String?> getGroupOfGuest(String userID) async {
    final db = await _db.database;
    final rows = await db.query('GroupMember',
        columns: ['groupID'], where: 'userID = ?', whereArgs: [userID]);
    return rows.firstOrNull?['groupID'] as String?;
  }

  Future<void> markSynced(String userID) async {
    final db = await _db.database;
    await db.update('User', {'syncStatus': SyncStatus.synced.value},
        where: 'userID = ?', whereArgs: [userID]);
  }

  /// Records a profile picture change the server has already accepted, so it
  /// shows right away instead of after the next sync.
  Future<void> setAvatarVersion(String userID, String? version) async {
    final db = await _db.database;
    await db.update('User', {'avatarVersion': version},
        where: 'userID = ?', whereArgs: [userID]);
    // Run lists show the picture too.
    _bus
      ..add(DbTopic.users)
      ..add(DbTopic.sessions);
  }

  /// Records a name the server has already accepted, see [setAvatarVersion].
  Future<void> setUsername(String userID, String username) async {
    final db = await _db.database;
    await db.update('User', {'username': username},
        where: 'userID = ?', whereArgs: [userID]);
    _bus
      ..add(DbTopic.users)
      ..add(DbTopic.sessions);
  }

  /// Applies a user from the sync feed.
  Future<void> upsertFromServer(Map<String, dynamic> data, {Batch? batch}) =>
      _db.write(
          batch,
          (b) => upsertRow(b, 'User', 'userID', {
                ...User.fromServer(data).toDb(),
                'localDeletedAt': null,
                'syncStatus': SyncStatus.synced.value,
              }));

  /// Applies a user deletion from the sync feed. Their runs stay, shown as
  /// "Gelöschter Nutzer". The server sends those run updates itself; this
  /// also covers runs it hard-deleted before it started doing that.
  Future<void> deleteFromServer(String userID, {Batch? batch}) =>
      _db.write(batch, (b) {
        b.update('Session', {'userID': null},
            where: 'userID = ?', whereArgs: [userID]);
        b.delete('User', where: 'userID = ?', whereArgs: [userID]);
      });
}
