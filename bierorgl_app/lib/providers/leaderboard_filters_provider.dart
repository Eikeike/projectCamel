import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/volume_filter.dart';
import 'package:project_camel/providers.dart';

export 'package:project_camel/models/leaderboard.dart' show LeaderboardFilters;

/// The leaderboard's filter bar state.
class LeaderboardFiltersNotifier extends Notifier<LeaderboardFilters> {
  @override
  LeaderboardFilters build() {
    // Another group has other people and events. Keeping them selected would
    // show an empty leaderboard.
    ref.listen(activeGroupProvider, (_, __) {
      state = state.copyWith(userIDs: const {}, eventID: null);
    });
    return const LeaderboardFilters();
  }

  void reset() => state = const LeaderboardFilters();

  /// Adds or removes a user from the selection.
  void toggleUser(String userId) {
    final updated = {...state.userIDs};
    if (!updated.remove(userId)) updated.add(userId);
    state = state.copyWith(userIDs: updated);
  }

  void clearUsers() => state = state.copyWith(userIDs: const {});

  /// Switches the "Ohne Gäste" filter. Turning it on also deselects the
  /// given [guestIDs], which would otherwise silently match nothing.
  void setRegisteredOnly(bool value, {Set<String> guestIDs = const {}}) {
    state = state.copyWith(
      registeredOnly: value,
      userIDs: value ? state.userIDs.difference(guestIDs) : null,
    );
  }

  void setVolume(VolumeFilter volume) =>
      state = state.copyWith(volume: volume);

  /// null = all events.
  void setEvent(String? eventId) => state = state.copyWith(eventID: eventId);

  void setSort(LeaderboardSort sort) => state = state.copyWith(sort: sort);
}

final leaderboardFiltersProvider =
    NotifierProvider<LeaderboardFiltersNotifier, LeaderboardFilters>(
  LeaderboardFiltersNotifier.new,
);
