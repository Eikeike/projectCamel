import 'package:flutter/foundation.dart';

/// Someone in a group. [isAdmin] is their role there; it has nothing to do
/// with AuthState.isAdmin.
@immutable
class GroupMember {
  final String userID;
  final bool isAdmin;

  const GroupMember({required this.userID, this.isAdmin = false});
}

/// A group the user is in. Every event and run belongs to exactly one, and
/// only its members get them. (`Group` is a reserved word in SQL, hence the
/// name.)
@immutable
class AppGroup {
  final String id;
  final String name;

  /// Whether the logged-in user is an admin of this group.
  final bool isAdmin;

  const AppGroup({required this.id, required this.name, this.isAdmin = false});

  factory AppGroup.fromDb(Map<String, dynamic> row) => AppGroup(
        id: row['groupID'] as String,
        name: row['name'] as String,
        isAdmin: row['role'] == adminRole,
      );

  static const adminRole = 'admin';
  static const memberRole = 'member';
}
