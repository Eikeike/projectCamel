import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:project_camel/core/environment.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/models/volume_filter.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/avatar_picker.dart';
import 'package:project_camel/services/avatar_store.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/event_recap_service.dart';
import 'package:project_camel/services/sync_service.dart';
import 'package:project_camel/auth/auth_providers.dart';

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    api: ref.read(authRepositoryProvider),
    db: ref.read(databaseHelperProvider),
    userRepo: ref.read(userRepositoryProvider),
    eventRepo: ref.read(eventRepositoryProvider),
    sessionRepo: ref.read(sessionRepositoryProvider),
    bus: ref.read(dbChangeBusProvider),
  );
});

final autoSyncControllerProvider = Provider<AutoSyncController>((ref) {
  final syncService = ref.read(syncServiceProvider); //oder ref.watch
  final controller = AutoSyncController(syncService, ref);
  ref.onDispose(controller.disable);
  return controller;
});

final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  return DatabaseHelper();
});

/// Passed to repositories: every local write schedules a (debounced) sync.
/// Read lazily, because the sync controller itself depends on the
/// repositories.
void Function() _scheduleSync(Ref ref) =>
    () => ref.read(autoSyncControllerProvider).triggerSync();

/// --- User ---

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(
    ref.watch(databaseHelperProvider),
    ref.watch(dbChangeBusProvider),
    onLocalChange: _scheduleSync(ref),
  );
});

/// --- Profile pictures ---

final avatarPickerProvider = Provider<AvatarPicker>((ref) => AvatarPicker());

final avatarStoreProvider = Provider<AvatarStore>((ref) {
  return AvatarStore(
    api: ref.watch(authRepositoryProvider),
    users: ref.watch(userRepositoryProvider),
    // The cache folder: the system may clear it, then they load again.
    directory: () async => Directory(p.join(
        (await getApplicationCacheDirectory()).path,
        'avatars${AppEnvironment.storageSuffix}')),
  );
});

/// The picture as a local file, downloaded if needed. Failed downloads are
/// not retried on their own but after the next sync (AutoSyncController).
final avatarFileProvider = FutureProvider.family<File, AvatarKey>(
  (ref, avatar) => ref.watch(avatarStoreProvider).file(avatar),
  retry: (_, __) => null,
);

/// --- Event ---

final eventRepositoryProvider = Provider<EventRepository>((ref) {
  return EventRepository(
    ref.watch(databaseHelperProvider),
    ref.watch(dbChangeBusProvider),
    onLocalChange: _scheduleSync(ref),
  );
});

final allEventsProvider = StreamProvider<List<Event>>((ref) {
  final repo = ref.watch(eventRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery(
    bus: bus.stream,
    topic: DbTopic.events,
    query: repo.getAllEvents,
  );
});

final eventByIdProvider = StreamProvider.family<Event?, String>((ref, id) {
  final repo = ref.watch(eventRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery(
    bus: bus.stream,
    topic: DbTopic.events,
    query: () => repo.getEventById(id),
  );
});

final topEventsByUserProvider =
    StreamProvider.family<List<EventStats>, String>((ref, userId) {
  final repo = ref.watch(eventRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQueryMulti(
    bus: bus.stream,
    topics: {DbTopic.sessions, DbTopic.events},
    query: () => repo.getTopEventsByUser(userId, limit: 3),
  );
});

// --- User ---
final userByIdProvider =
    StreamProvider.family<User?, String>((ref, userId) {
  final repo = ref.watch(userRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery<User?>(
    bus: bus.stream,
    topic: DbTopic.users,
    query: () => repo.getUserById(userId),
  );
});

/// --- Session ---

final sessionRepositoryProvider = Provider<SessionRepository>((ref) {
  return SessionRepository(
    ref.watch(databaseHelperProvider),
    ref.watch(dbChangeBusProvider),
    onLocalChange: _scheduleSync(ref),
  );
});

final sessionsByUserIDProvider =
    StreamProvider.family<List<Session>, String>((ref, userID) {
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery<List<Session>>(
    bus: bus.stream,
    topic: DbTopic.sessions,
    query: () => repo.getSessionsByUserID(userID),
  );
});

final sessionsByEventIDProvider =
    StreamProvider.family<List<Session>, String>((ref, eventID) {
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery<List<Session>>(
    bus: bus.stream,
    topic: DbTopic.sessions,
    query: () => repo.getSessionsByEventID(eventID),
  );
});

/// When the last run of each event was. Decides whether it is still running.
final lastRunPerEventProvider = StreamProvider<Map<String, DateTime>>((ref) {
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery(
    bus: bus.stream,
    topic: DbTopic.sessions,
    query: repo.getLastRunPerEvent,
  );
});

// --- Event recap ---

/// The recap of an event, and the part of the logged-in user if they have a
/// run there. Null if the event is gone.
final eventRecapProvider = StreamProvider.autoDispose
    .family<({EventRecap recap, OwnRecap? own})?, String>((ref, eventID) {
  final eventRepo = ref.watch(eventRepositoryProvider);
  final sessionRepo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);
  final userID = ref.watch(authControllerProvider.select((s) => s.userId));

  // It depends on the time too: an event left open at night is over in the
  // morning. For the same reason it is not kept when the screen is closed.
  final lifecycle = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(lifecycle.dispose);

  return watchQueryMulti(
    bus: bus.stream,
    topics: {DbTopic.events, DbTopic.sessions, DbTopic.users},
    query: () async {
      final event = await eventRepo.getEventById(eventID);
      if (event == null) return null;
      final runs = await sessionRepo.getEventRunsWithValues(eventID);
      final earlierRuns = runs.isEmpty
          ? const <Session>[]
          : await sessionRepo.getRunsBefore(
              runs.first.startedAt,
              userIDs: {
                for (final run in runs)
                  if (run.userID case final id?) id,
              },
            );
      return (
        recap: EventRecapService.calculate(
            event: event,
            runs: runs,
            earlierRuns: earlierRuns,
            now: DateTime.now()),
        own: userID == null
            ? null
            : EventRecapService.own(
                userID: userID, runs: runs, earlierRuns: earlierRuns),
      );
    },
  );
});

// --- Leaderboard ---
// Display names come from the User table, so user changes refresh too.

final leaderboardSessionsProvider =
    StreamProvider.family<List<Session>, LeaderboardFilters>((ref, filters) {
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQueryMulti(
    bus: bus.stream,
    topics: {DbTopic.sessions, DbTopic.users},
    query: () => repo.getLeaderboardSessions(filters),
  );
});

final leaderboardAggregateProvider = StreamProvider.family<
    List<AggregatedLeaderboardEntry>,
    (LeaderboardMetric, LeaderboardFilters)>((ref, key) {
  final (metric, filters) = key;
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQueryMulti(
    bus: bus.stream,
    topics: {DbTopic.sessions, DbTopic.users},
    query: () => repo.getAggregated(metric, filters),
  );
});

// --- Users (list from DB) ---
final usersProvider = StreamProvider<List<User>>((ref) {
  final repo = ref.watch(userRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery(
    bus: bus.stream,
    topic: DbTopic.users,
    query: repo.getUsers,
  );
});

// --- UI state: profile volume filter ---
class VolumeFilterNotifier extends Notifier<VolumeFilter> {
  @override
  VolumeFilter build() => VolumeFilter.all;

  void setFilter(VolumeFilter filter) {
    state = filter;
  }
}

final volumeFilterProvider =
    NotifierProvider<VolumeFilterNotifier, VolumeFilter>(
  VolumeFilterNotifier.new,
);
