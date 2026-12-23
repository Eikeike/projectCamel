import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/models/volume_filter.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/database_helper.dart';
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

final allSessionsProvider = StreamProvider<List<Session>>((ref) {
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery(
    bus: bus.stream,
    topic: DbTopic.sessions,
    query: repo.getAllSessions,
  );
});

final sessionByIdProvider = StreamProvider.family<Session?, String>((ref, id) {
  final repo = ref.watch(sessionRepositoryProvider);
  final bus = ref.watch(dbChangeBusProvider);

  return watchQuery(
    bus: bus.stream,
    topic: DbTopic.sessions,
    query: () => repo.getSessionById(id),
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
