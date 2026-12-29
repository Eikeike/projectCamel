import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:project_camel/models/user.dart';

@immutable
class Session {
  final String id;

  /// The group that sees this run, see Event.groupID.
  final String? groupID;
  final int volumeML;
  final String? name;
  final String? description;
  final double? latitude;
  final double? longitude;
  final DateTime startedAt;

  /// Null when the user's account was deleted (the run is kept, anonymized).
  final String? userID;
  final String? eventID;
  final int durationMS;

  /// The measurement values as a JSON-encoded list of ints. Null in runs from
  /// list queries, see SessionRepository.
  final String? valuesJSON;
  final int? calibrationFactor;

  // Only filled by queries that join the User/Event tables.
  /// How to show the user, see User.displayName.
  final String? userDisplayName;
  final String? userAvatarVersion;
  final String? eventName;

  const Session({
    required this.id,
    this.groupID,
    required this.volumeML,
    this.name,
    this.description,
    this.latitude,
    this.longitude,
    required this.startedAt,
    required this.userID,
    this.eventID,
    required this.durationMS,
    this.valuesJSON,
    this.calibrationFactor,
    this.userDisplayName,
    this.userAvatarVersion,
    this.eventName,
  });

  /// The profile picture of the user, if they have one.
  AvatarKey? get userAvatar => avatarKey(userID, userAvatarVersion);

  double get volumeLiters => volumeML / 1000.0;

  String get displayName => name?.isNotEmpty == true
      ? name!
      : eventName?.isNotEmpty == true
          ? eventName!
          : 'Session';

  static DateTime _parseRequiredDateTime(Object? value, String fieldName) {
    if (value is! String) {
      throw ArgumentError('$fieldName is missing or not a string: $value');
    }
    try {
      return DateTime.parse(value);
    } catch (_) {
      throw ArgumentError('Invalid $fieldName format: $value');
    }
  }

  /// From a local Session row. Join columns (`userDisplayName`,
  /// `userAvatarVersion`, `eventName`) are read when the query selected them.
  factory Session.fromDb(Map<String, dynamic> row) {
    return Session(
      id: row['sessionID'] as String,
      groupID: row['groupID'] as String?,
      volumeML: (row['volumeML'] as num?)?.toInt() ?? 0,
      name: row['name'] as String?,
      description: row['description'] as String?,
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      startedAt: _parseRequiredDateTime(row['startedAt'], 'startedAt'),
      userID: row['userID'] as String?,
      eventID: row['eventID'] as String?,
      durationMS: (row['durationMS'] as num?)?.toInt() ?? 0,
      valuesJSON: row['valuesJSON']?.toString(),
      calibrationFactor: (row['calibrationFactor'] as num?)?.toInt(),
      userDisplayName: row['userDisplayName'] as String?,
      userAvatarVersion: row['userAvatarVersion'] as String?,
      eventName: row['eventName'] as String?,
    );
  }

  /// Columns of the local Session table (without sync bookkeeping).
  Map<String, dynamic> toDb() {
    return {
      'sessionID': id,
      'groupID': groupID,
      'volumeML': volumeML,
      'name': name,
      'description': description,
      'latitude': latitude,
      'longitude': longitude,
      // Always UTC, so the text sorts correctly and the server needn't guess
      // the timezone. Display code calls .toLocal().
      'startedAt': startedAt.toUtc().toIso8601String(),
      'userID': userID,
      'eventID': eventID,
      'durationMS': durationMS,
      'valuesJSON': valuesJSON,
      'calibrationFactor': calibrationFactor,
    };
  }

  /// From an API/sync payload. Throws [ArgumentError] if it is unusable.
  factory Session.fromServer(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw ArgumentError('session without id: $json');
    }
    return Session(
      id: id,
      groupID: json['group'] as String?,
      volumeML: (json['volume'] as num?)?.toInt() ?? 0,
      name: json['name'] as String?,
      description: json['description'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      startedAt: _parseRequiredDateTime(json['started_at'], 'started_at'),
      userID: json['user'] as String?,
      eventID: json['event'] as String?,
      durationMS: (json['duration_ms'] as num?)?.toInt() ?? 0,
      valuesJSON: _valuesToJson(json['values']),
      calibrationFactor: (json['calibration_factor'] as num?)?.toInt(),
    );
  }

  /// The server sends a list; rows uploaded by older app versions may still
  /// hold a JSON-encoded string.
  static String? _valuesToJson(Object? values) => switch (values) {
        null => null,
        final String s => s,
        _ => jsonEncode(values),
      };

  /// The API payload (counterpart of [Session.fromServer]).
  Map<String, dynamic> toServer() => {
        'id': id,
        if (groupID != null) 'group': groupID,
        'name': name,
        'description': description,
        'user': userID,
        'event': eventID,
        'volume': volumeML,
        'duration_ms': durationMS,
        'latitude': latitude,
        'longitude': longitude,
        'started_at': startedAt.toUtc().toIso8601String(),
        'calibration_factor': calibrationFactor,
        'values': _valuesForServer(valuesJSON),
      };

  /// A real JSON list, not the string we store locally.
  static Object? _valuesForServer(String? valuesJSON) {
    if (valuesJSON == null) return null;
    try {
      return jsonDecode(valuesJSON);
    } on FormatException {
      return valuesJSON; // let the server reject it rather than lose it
    }
  }
}
