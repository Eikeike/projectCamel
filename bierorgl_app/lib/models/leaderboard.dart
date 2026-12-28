import 'package:flutter/foundation.dart';

import 'volume_filter.dart';
import 'package:project_camel/models/user.dart';

enum LeaderboardSort {
  fastest('Schnellste zuerst'),
  slowest('Langsamste zuerst'),
  newest('Neueste zuerst'),
  oldest('Älteste zuerst');

  const LeaderboardSort(this.label);
  final String label;
}

/// The per-user rankings (the tabs after "Läufe").
enum LeaderboardMetric {
  avgTime('Durchschnitt / Liter'),
  count('Gesamtanzahl'),
  volume('Gesamtvolumen');

  const LeaderboardMetric(this.subtitle);
  final String subtitle;
}

/// The leaderboard's filter bar state. Also the key of the leaderboard
/// providers, hence value equality.
@immutable
class LeaderboardFilters {
  /// Empty = everyone.
  final Set<String> userIDs;
  final VolumeFilter volume;

  /// Null = all events.
  final String? eventID;

  /// Only used by the runs list.
  final LeaderboardSort sort;

  /// Leave out guests' runs. Runs of deleted accounts stay (they were real
  /// users); the per-user rankings never contain those anyway.
  final bool registeredOnly;

  const LeaderboardFilters({
    this.userIDs = const {},
    this.volume = VolumeFilter.l05,
    this.eventID,
    this.sort = LeaderboardSort.fastest,
    this.registeredOnly = false,
  });

  /// Whether anything differs from the defaults (shows the reset button).
  bool get hasActive =>
      userIDs.isNotEmpty ||
      volume != VolumeFilter.l05 ||
      eventID != null ||
      registeredOnly;

  static const _unset = Object();

  /// Pass `eventID: null` explicitly to clear the event filter.
  LeaderboardFilters copyWith({
    Set<String>? userIDs,
    VolumeFilter? volume,
    Object? eventID = _unset,
    LeaderboardSort? sort,
    bool? registeredOnly,
  }) {
    return LeaderboardFilters(
      userIDs: userIDs ?? this.userIDs,
      volume: volume ?? this.volume,
      eventID: eventID == _unset ? this.eventID : eventID as String?,
      sort: sort ?? this.sort,
      registeredOnly: registeredOnly ?? this.registeredOnly,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LeaderboardFilters &&
      setEquals(userIDs, other.userIDs) &&
      volume == other.volume &&
      eventID == other.eventID &&
      sort == other.sort &&
      registeredOnly == other.registeredOnly;

  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(userIDs), volume,
      eventID, sort, registeredOnly);
}

/// One row of a per-user ranking.
@immutable
class AggregatedLeaderboardEntry {
  final String userId;

  /// See User.displayName.
  final String? userDisplayName;
  final String? userAvatarVersion;
  final num value;
  final int rank;

  const AggregatedLeaderboardEntry({
    required this.userId,
    required this.value,
    required this.rank,
    this.userDisplayName,
    this.userAvatarVersion,
  });

  /// The user's profile picture, if they have one.
  AvatarKey? get userAvatar => avatarKey(userId, userAvatarVersion);

  /// From a row with the columns `userID`, `userDisplayName`,
  /// `userAvatarVersion`, `value`.
  factory AggregatedLeaderboardEntry.fromDb(Map<String, dynamic> row,
          {required int rank}) =>
      AggregatedLeaderboardEntry(
        userId: (row['userID'] ?? '').toString(),
        userDisplayName: row['userDisplayName'] as String?,
        userAvatarVersion: row['userAvatarVersion'] as String?,
        value: (row['value'] as num?) ?? 0,
        rank: rank,
      );
}
