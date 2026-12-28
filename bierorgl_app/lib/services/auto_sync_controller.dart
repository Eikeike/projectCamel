import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/services/sync_service.dart';
import 'package:project_camel/auth/auth_providers.dart'; // for authControllerProvider
import 'package:project_camel/providers.dart';

class AutoSyncController {
  final SyncService _syncService;
  final Ref _ref;

  Timer? _debounceTimer;
  bool _isSyncing = false;
  bool _hasPendingChanges = false;
  bool _enabled = true;

  AutoSyncController(this._syncService, this._ref);

  void disable() {
    _enabled = false;
    _debounceTimer?.cancel();
  }

  void triggerSync() {
    if (!_enabled) return;
    _hasPendingChanges = true;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      const Duration(seconds: AppConstants.autoSyncDebounceIntervalSeconds),
      _runIfNeeded,
    );
  }

  void triggerSyncNow() {
    if (!_enabled) return;
    _hasPendingChanges = true; // probably würd bessser passen als true lol
    _debounceTimer?.cancel();
    _runIfNeeded();
  }

  Future<void> _runIfNeeded() async {
    if (!_enabled) return;

    final authState = _ref.read(authControllerProvider);
    if (!authState.isAuthenticated) {
      _hasPendingChanges = false; // drop pending while logged out
      return;
    }

    if (_isSyncing || !_hasPendingChanges) return;

    _isSyncing = true;
    _hasPendingChanges = false;

    try {
      await _syncService.sync();
      await _ref.read(avatarStoreProvider).prune();
      // We are online: try again to load pictures that failed before.
      _ref.invalidate(avatarFileProvider);
    } on DioException catch (e, s) {
      print("AutoSyncController: sync failed (DioException): $e\n$s");
      // Session teardown on a rejected refresh is handled centrally in
      // AuthRepository; network failures must not log the user out.
    } catch (e, s) {
      print("AutoSyncController: sync failed (unexpected): $e\n$s");
    } finally {
      _isSyncing = false;

      if (_hasPendingChanges) {
        _runIfNeeded();
      }
    }
  }
}
