import 'package:flutter/foundation.dart';
import 'package:project_camel/models/user.dart';

/// Someone in a group. [isAdmin] is their role there; it has nothing to do
/// with AuthState.isAdmin.
@immutable
class GroupMember {
  final User user;
  final bool isAdmin;

  const GroupMember({required this.user, this.isAdmin = false});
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

  /// The current members, guests included.
  final int memberCount;

  const AppGroup({
    required this.id,
    required this.name,
    this.isAdmin = false,
    this.memberCount = 0,
  });

  factory AppGroup.fromDb(Map<String, dynamic> row) => AppGroup(
        id: row['groupID'] as String,
        name: row['name'] as String,
        isAdmin: row['role'] == adminRole,
        memberCount: row['memberCount'] as int,
      );

  static const adminRole = 'admin';
  static const memberRole = 'member';
}

/// What an invite code leads to, shown before joining.
typedef GroupPreview = ({String name, int memberCount});

/// An invite to a group. [url] is the link in the QR code.
typedef GroupInvite = ({String code, String url, DateTime expiresAt});

/// "1 Person", "12 Personen"
String formatPeople(int count) => count == 1 ? '1 Person' : '$count Personen';
