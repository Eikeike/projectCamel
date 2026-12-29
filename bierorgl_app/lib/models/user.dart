import 'package:flutter/foundation.dart';

/// Shown for runs whose user account was deleted.
const deletedUserLabel = 'Gelöschter Nutzer';

/// Marks guests in [User.displayName].
const _guestMark = ' (Gast)';

/// A [User.displayName] without the mark of guests.
String withoutGuestMark(String displayName) => displayName.endsWith(_guestMark)
    ? displayName.substring(0, displayName.length - _guestMark.length)
    : displayName;

/// One version of a user's profile picture. A new picture has a new version.
typedef AvatarKey = ({String userId, String version});

/// Null if there is no user or no picture.
AvatarKey? avatarKey(String? userId, String? version) =>
    userId == null || version == null
        ? null
        : (userId: userId, version: version);

/// A real user (synced from the server) or a guest created in the app.
@immutable
class User {
  final String id;
  final String? username;
  final String? firstName;
  final String? lastName;
  final String? bio;
  final bool isGuest;

  /// Set by the server when the profile picture changes, null if there is
  /// none. The picture itself comes from AvatarStore.
  final String? avatarVersion;

  const User({
    required this.id,
    this.username,
    this.firstName,
    this.lastName,
    this.bio,
    this.isGuest = false,
    this.avatarVersion,
  });

  AvatarKey? get avatar => avatarKey(id, avatarVersion);

  /// How the user is shown in lists. Keep in sync with [userDisplayNameSql].
  /// - real users: their username
  /// - guests: first name + " (Gast)" (their server username is just
  ///   "gast-1a2b3c4d")
  String get displayName {
    if (isGuest) {
      final name = _nonEmpty(firstName) ?? username ?? 'Gast';
      return '$name$_guestMark';
    }
    return username ?? 'Unbekannt';
  }

  /// "First Last", or null if neither is set.
  String? get fullName {
    final parts = [firstName, lastName].whereType<String>().where((s) => s.isNotEmpty);
    return parts.isEmpty ? null : parts.join(' ');
  }

  static String? _nonEmpty(String? s) => (s == null || s.isEmpty) ? null : s;

  /// From a row of the local User table.
  factory User.fromDb(Map<String, dynamic> row) => User(
        id: row['userID'] as String,
        username: row['username'] as String?,
        firstName: row['firstname'] as String?,
        lastName: row['lastname'] as String?,
        bio: row['bio'] as String?,
        isGuest: row['isGuest'] == 1,
        avatarVersion: row['avatarVersion'] as String?,
      );

  /// From a sync-feed payload. The server omits empty values, so a missing
  /// key means "no name" or "no picture".
  factory User.fromServer(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        username: json['username'] as String?,
        firstName: json['first_name'] as String?,
        lastName: json['last_name'] as String?,
        bio: json['bio'] as String?,
        isGuest: json['is_guest'] == true,
        avatarVersion: json['avatar_version'] as String?,
      );

  /// Columns of the local User table (without sync bookkeeping). eMail is
  /// not included: the server never sends it, so it is never overwritten.
  Map<String, Object?> toDb() => {
        'userID': id,
        'username': username,
        'firstname': firstName,
        'lastname': lastName,
        'bio': bio,
        'isGuest': isGuest ? 1 : 0,
        'avatarVersion': avatarVersion,
      };
}

/// SQL producing the same text as [User.displayName], plus [deletedUserLabel]
/// for runs without a user. Requires the User table LEFT JOINed as `u`.
const userDisplayNameSql = '''
  CASE
    WHEN u.userID IS NULL THEN '$deletedUserLabel'
    WHEN u.isGuest = 1
      THEN COALESCE(NULLIF(u.firstname, ''), u.username, 'Gast') || '$_guestMark'
    ELSE COALESCE(u.username, 'Unbekannt')
  END''';
