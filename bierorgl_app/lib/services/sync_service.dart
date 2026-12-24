import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/api_client.dart';
import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

/// Two-way sync with the Trichter API. See SYNC.md for the protocol.
///
/// push: uploads local rows whose syncStatus is pending.
/// pull: applies the server's change feed (/api/sync/) from our cursor on.
class SyncService {
  SyncService({
    required this.api,
    required this.db,
    required this.userRepo,
    required this.eventRepo,
    required this.sessionRepo,
    required this.bus,
  });

  final ApiClient api;
  final DatabaseHelper db;
  final UserRepository userRepo;
  final EventRepository eventRepo;
  final SessionRepository sessionRepo;
  final StreamController<DbTopic> bus;

  /// Changes per /api/sync/ request (the server caps it at 1000).
  static const pageSize = 500;

  Future<void> sync() async {
    _log('sync start');
    await push();
    await pull();
    _log('sync done');
  }

  // --- PUSH ---

  Future<void> push() async {
    // Guests first: runs reference them by user id.
    await _uploadGuests(await userRepo.getPendingGuests());

    // Before runs: a run may reference a new event.
    for (final p in await eventRepo.getPendingEvents()) {
      await _upload(
        p,
        endpoint: '/api/events/',
        id: p.item.id,
        payload: p.item.toServer,
        markSynced: eventRepo.markSynced,
        applyFromServer: eventRepo.upsertFromServer,
        deleteLocally: eventRepo.deleteFromServer,
        topic: DbTopic.events,
      );
    }

    // The server would reject runs of guests it doesn't know yet; keep them
    // pending until their guest is uploaded.
    final unsyncedGuestIDs = {
      for (final g in await userRepo.getPendingGuests()) g.id
    };
    for (final p in await sessionRepo.getPendingSessions()) {
      if (unsyncedGuestIDs.contains(p.item.userID)) continue;
      await _upload(
        p,
        endpoint: '/api/sessions/',
        id: p.item.id,
        payload: p.item.toServer,
        markSynced: sessionRepo.markSynced,
        applyFromServer: sessionRepo.upsertFromServer,
        deleteLocally: sessionRepo.deleteFromServer,
        topic: DbTopic.sessions,
      );
    }
  }

  Future<void> _uploadGuests(List<User> guests) async {
    for (final guest in guests) {
      try {
        // Idempotent on the server: re-posting an existing guest id is OK.
        await api.post('/api/guests/',
            data: {'id': guest.id, 'first_name': guest.firstName});
        await userRepo.markSynced(guest.id);
      } catch (e) {
        _log('guest ${guest.id} upload failed: ${_describe(e)}');
      }
    }
  }

  /// Uploads one pending item. Failures are logged and the item stays
  /// pending, so it is retried on the next sync.
  ///
  /// A 403 means we may not change this row (only its owner or an admin
  /// may, see AuthState.canModifySession): the local change is dropped and
  /// the server's version restored.
  Future<void> _upload(
    Pending<Object> pending, {
    required String endpoint,
    required String id,
    required Map<String, dynamic> Function() payload,
    required Future<void> Function(String id, int rev, {required bool deleted})
        markSynced,
    required Future<bool> Function(Map<String, dynamic> data,
            {DatabaseExecutor? executor})
        applyFromServer,
    required Future<void> Function(String id, {DatabaseExecutor? executor})
        deleteLocally,
    required DbTopic topic,
  }) async {
    final (:item, :status, :rev) = pending;
    try {
      switch (status) {
        case SyncStatus.pendingCreate:
          // Safe to retry: the server treats a known id as an update, or,
          // if it isn't ours to change, answers with its stored row.
          final response = await api.post(endpoint, data: payload());
          await markSynced(id, rev, deleted: false);
          await _adoptCreateResponse(response.data,
              id: id,
              applyFromServer: applyFromServer,
              deleteLocally: deleteLocally,
              topic: topic);
        case SyncStatus.pendingUpdate:
          try {
            await api.put('$endpoint$id/', data: payload());
            await markSynced(id, rev, deleted: false);
          } on DioException catch (e) {
            if (e.response?.statusCode == 403) {
              await _restoreFromServer('$endpoint$id/',
                  id: id,
                  applyFromServer: applyFromServer,
                  deleteLocally: deleteLocally,
                  topic: topic);
              return;
            }
            if (e.response?.statusCode != 404) rethrow;
            // Deleted on the server in the meantime: the delete wins.
            await deleteLocally(id);
            bus.add(topic);
          }
        case SyncStatus.pendingDelete:
          try {
            await api.delete('$endpoint$id/');
          } on DioException catch (e) {
            if (e.response?.statusCode == 403) {
              await _restoreFromServer('$endpoint$id/',
                  id: id,
                  applyFromServer: applyFromServer,
                  deleteLocally: deleteLocally,
                  topic: topic);
              return;
            }
            // Already gone, or never made it to the server: nothing to do.
            if (e.response?.statusCode != 404) rethrow;
          }
          await markSynced(id, rev, deleted: true);
        case SyncStatus.synced:
          break;
      }
    } catch (e) {
      _log('${item.runtimeType} $id upload (${status.name}) failed: '
          '${_describe(e)}');
    }
  }

  /// The server answers a create with the row it stored. That differs from
  /// ours when the id already existed and we may not change it (a retried
  /// create of a run recorded for someone else that was edited since), or
  /// when it was deleted meanwhile. Neither shows up in the change feed, so
  /// take the server's row now. A local edit made during the upload stays:
  /// [applyFromServer] skips rows that are pending again.
  Future<void> _adoptCreateResponse(
    Object? data, {
    required String id,
    required Future<bool> Function(Map<String, dynamic> data,
            {DatabaseExecutor? executor})
        applyFromServer,
    required Future<void> Function(String id, {DatabaseExecutor? executor})
        deleteLocally,
    required DbTopic topic,
  }) async {
    if (data is! Map<String, dynamic> || data['id'] != id) return;
    if (data['deleted_at'] != null) {
      await deleteLocally(id);
      bus.add(topic);
    } else if (await applyFromServer(data)) {
      bus.add(topic);
    }
  }

  /// Replaces our copy with the server's after it refused our change.
  /// If the fetch fails, the change stays pending and this runs again on
  /// the next sync.
  Future<void> _restoreFromServer(
    String path, {
    required String id,
    required Future<bool> Function(Map<String, dynamic> data,
            {DatabaseExecutor? executor})
        applyFromServer,
    required Future<void> Function(String id, {DatabaseExecutor? executor})
        deleteLocally,
    required DbTopic topic,
  }) async {
    _log('$path: not allowed to change it, restoring the server version');
    Map<String, dynamic>? data;
    try {
      data = (await api.get(path)).data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
      // Gone on the server too.
    }
    final database = await db.database;
    await database.transaction((txn) async {
      // Drop our pending copy first, else applyFromServer would keep it.
      await deleteLocally(id, executor: txn);
      if (data != null) await applyFromServer(data, executor: txn);
    });
    bus.add(topic);
  }

  // --- PULL ---

  /// Applies the change feed page by page until the server has no more.
  /// Each page is applied in one transaction together with the cursor, so
  /// an interrupted pull resumes cleanly.
  ///
  /// If the server answers `reset`, our cursor belongs to another feed
  /// (see SYNC.md, "Full resync"): we pull everything from 0 and then drop
  /// synced rows the server no longer has.
  Future<void> pull() async {
    var resets = 0;
    while (true) {
      final since = await db.getCurrentDbSequence();
      final epoch = await db.getSyncEpoch();
      final resyncing = await db.isResyncPending();
      final response = await api.get('/api/sync/', queryParameters: {
        'since': since,
        'limit': pageSize,
        // Always sent, empty if unknown: tells the server we handle resets.
        'epoch': epoch ?? '',
      });

      final body = response.data as Map<String, dynamic>;
      final serverEpoch = body['epoch'] as String?;

      if (body['reset'] == true) {
        // A second reset in one pull means something is off on the server;
        // stop instead of looping. The next sync tries again.
        if (serverEpoch == null || ++resets > 1) {
          throw StateError('sync: unexpected reset (epoch $serverEpoch)');
        }
        _log('server asked for a full resync (epoch $epoch -> $serverEpoch)');
        await db.startResync(serverEpoch);
        continue;
      }

      final changes = (body['changes'] as List<dynamic>?) ?? const [];
      final nextCursor = (body['next_cursor'] as num?)?.toInt() ?? since;
      final hasMore = body['has_more'] == true;

      final changed = <DbTopic>{};
      final database = await db.database;
      await database.transaction((txn) async {
        for (final change in changes) {
          try {
            final c = change as Map<String, dynamic>;
            changed.addAll(await _apply(c, txn));
            if (resyncing) {
              await db.markSeenInResync(
                  txn, c['type'] as String, c['id'] as String);
            }
          } catch (e) {
            // One unusable entry must not block every later change for
            // good. Skip it; the next change to that item repairs it.
            _log('skipping unusable change $change: $e');
          }
        }
        await db.setDbSequence(nextCursor, executor: txn);
        // First sync with an epoch-aware server: adopt its epoch.
        if (epoch == null && serverEpoch != null) {
          await db.setSyncEpoch(serverEpoch, executor: txn);
        }
      });
      changed.forEach(bus.add);
      _log('pulled ${changes.length} changes, cursor $since -> $nextCursor');

      if (!hasMore) {
        if (resyncing) {
          final dropped = await db.finishResync();
          _log(
              'full resync done, dropped $dropped rows the server no longer has');
          bus.add(DbTopic.all);
        }
        return;
      }
      // The cursor didn't move: stop instead of looping forever. A running
      // resync is not finished here (we haven't seen everything yet).
      if (nextCursor <= since) return;
    }
  }

  /// Applies one change. Returns the topics that changed.
  Future<Set<DbTopic>> _apply(
      Map<String, dynamic> change, DatabaseExecutor txn) async {
    final type = change['type'] as String;
    final op = change['op'] as String;
    final id = change['id'] as String;
    final data = change['data'];

    if (op == 'delete') {
      switch (type) {
        case 'user':
          await userRepo.deleteFromServer(id, executor: txn);
          return {DbTopic.users, DbTopic.sessions};
        case 'event':
          await eventRepo.deleteFromServer(id, executor: txn);
          return {DbTopic.events, DbTopic.sessions};
        case 'session':
          await sessionRepo.deleteFromServer(id, executor: txn);
          return {DbTopic.sessions};
      }
    } else if (op == 'upsert') {
      if (data is! Map<String, dynamic>) {
        throw ArgumentError('upsert without data');
      }
      switch (type) {
        case 'user':
          await userRepo.upsertFromServer(data, executor: txn);
          return {DbTopic.users, DbTopic.sessions};
        case 'event':
          final applied = await eventRepo.upsertFromServer(data, executor: txn);
          return applied ? {DbTopic.events, DbTopic.sessions} : {};
        case 'session':
          final applied =
              await sessionRepo.upsertFromServer(data, executor: txn);
          return applied ? {DbTopic.sessions} : {};
      }
    }
    // Unknown types/ops come from newer servers; ignore them.
    _log('ignoring change type=$type op=$op');
    return {};
  }

  static String _describe(Object e) {
    if (e is DioException && e.response != null) {
      return 'HTTP ${e.response!.statusCode}: ${e.response!.data}';
    }
    return e.toString();
  }

  static void _log(String message) {
    if (kDebugMode) debugPrint('SYNC: $message');
  }
}
