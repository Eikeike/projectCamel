import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

// Use a prefix to prevent "UpdateManager" and "Image" conflicts
import 'package:mcumgr_flutter/mcumgr_flutter.dart' as mcumgr;
import 'package:mcumgr_flutter/models/image_upload_alignment.dart';
import 'package:mcumgr_flutter/models/firmware_upgrade_mode.dart';

// ============================================================================
// MODELS
// ============================================================================

/// The latest released firmware, as described by firmware-manifest.json.
/// The "Firmware release" GitHub workflow writes that file.
class FirmwareManifest {
  final String version;
  final Uri url;
  final int size;
  final String sha256;

  FirmwareManifest({
    required this.version,
    required this.url,
    required this.size,
    required this.sha256,
  });

  factory FirmwareManifest.fromJson(Map<String, dynamic> json) =>
      FirmwareManifest(
        version: json['version'] as String,
        url: Uri.parse(json['url'] as String),
        size: json['size'] as int,
        sha256: json['sha256'] as String,
      );
}

class FirmwareInfo {
  final String currentVersion;
  final FirmwareManifest? manifest;
  final bool isUpdateAvailable;

  String? get latestVersion => manifest?.version;

  FirmwareInfo({
    required this.currentVersion,
    this.manifest,
    required this.isUpdateAvailable,
  });
}

class FirmwareUpdateState {
  final FirmwareInfo? firmwareInfo;
  final bool isLoading;
  final String? error;
  final bool isUpdating;
  final bool isSuccess;
  final double? updateProgress;
  final String? updateStatus;

  FirmwareUpdateState({
    this.firmwareInfo,
    this.isLoading = false,
    this.error,
    this.isUpdating = false,
    this.isSuccess = false,
    this.updateProgress,
    this.updateStatus,
  });

  FirmwareUpdateState copyWith({
    FirmwareInfo? firmwareInfo,
    bool? isLoading,
    String? error,
    bool? isUpdating,
    bool? isSuccess,
    double? updateProgress,
    String? updateStatus,
  }) {
    return FirmwareUpdateState(
      firmwareInfo: firmwareInfo ?? this.firmwareInfo,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      isUpdating: isUpdating ?? this.isUpdating,
      isSuccess: isSuccess ?? this.isSuccess,
      updateProgress: updateProgress ?? this.updateProgress,
      updateStatus: updateStatus ?? this.updateStatus,
    );
  }
}

// ============================================================================
// SERVICE (API Logic)
// ============================================================================

class FirmwareUpdateService {
  static final Uri manifestUrl = Uri.parse(
      'https://raw.githubusercontent.com/Eikeike/projectCamel/main/trichter-device/firmware-manifest.json');

  Future<FirmwareManifest> getLatestFirmware() async {
    try {
      final response = await http.get(manifestUrl);
      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }
      return FirmwareManifest.fromJson(
          json.decode(response.body) as Map<String, dynamic>);
    } catch (e) {
      throw Exception('Firmware manifest could not be loaded: $e');
    }
  }

  bool isNewerVersion(String currentVersion, String latestVersion) {
    return _compareVersions(latestVersion, currentVersion) > 0;
  }

  /// Downloads the image and checks that it is exactly the released one.
  Future<Uint8List> downloadFirmware(FirmwareManifest manifest) async {
    final response = await http.get(manifest.url);
    if (response.statusCode != 200) {
      throw Exception('Download Failed: ${response.statusCode}');
    }
    final image = response.bodyBytes;
    if (image.length != manifest.size ||
        sha256.convert(image).toString() != manifest.sha256) {
      throw Exception('Downloaded firmware does not match the manifest');
    }
    return image;
  }

  static int _compareVersions(String v1, String v2) {
    try {
      final v1Parts = v1.split('.').map(int.parse).toList();
      final v2Parts = v2.split('.').map(int.parse).toList();
      while (v1Parts.length < 3) v1Parts.add(0);
      while (v2Parts.length < 3) v2Parts.add(0);
      for (int i = 0; i < 3; i++) {
        if (v1Parts[i] > v2Parts[i]) return 1;
        if (v1Parts[i] < v2Parts[i]) return -1;
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }
}

// ============================================================================
// PROVIDERS & NOTIFIER
// ============================================================================

final firmwareUpdateServiceProvider = Provider<FirmwareUpdateService>((ref) {
  return FirmwareUpdateService();
});

class FirmwareUpdateNotifier extends Notifier<FirmwareUpdateState> {
  // Use the prefix to specify the library's UpdateManager
  mcumgr.FirmwareUpdateManager? _updateManager;
  String? _lastCheckKey;
  Future<void>? _activeCheck;
  int _checkGeneration = 0;

  @override
  FirmwareUpdateState build() {
    ref.onDispose(() {
      _killManager();
    });
    return FirmwareUpdateState();
  }

  void _killManager() {
    _updateManager?.kill();
    _updateManager = null;
  }

  Future<void> checkForUpdates(String currentVersion) async {
    final checkKey = currentVersion;
    if (_lastCheckKey == checkKey &&
        state.firmwareInfo?.currentVersion == currentVersion &&
        !state.isLoading) {
      return;
    }
    if (_activeCheck != null) {
      await _activeCheck;
      return;
    }

    state = state.copyWith(isLoading: true, error: null);
    final generation = ++_checkGeneration;
    _activeCheck = _performUpdateCheck(checkKey, generation);
    await _activeCheck;
    _activeCheck = null;
  }

  Future<void> _performUpdateCheck(
      String currentVersion, int generation) async {
    try {
      final service = ref.read(firmwareUpdateServiceProvider);
      final manifest = await service.getLatestFirmware();
      if (generation != _checkGeneration) return;

      final isUpdateAvailable =
          service.isNewerVersion(currentVersion, manifest.version);
      _lastCheckKey = currentVersion;

      state = state.copyWith(
        isLoading: false,
        firmwareInfo: FirmwareInfo(
          currentVersion: currentVersion,
          manifest: manifest,
          isUpdateAvailable: isUpdateAvailable,
        ),
      );
    } catch (e) {
      if (generation != _checkGeneration) return;
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  Future<void> performUpdate(String deviceId) async {
    final manifest = state.firmwareInfo?.manifest;
    if (manifest == null) {
      state = state.copyWith(error: 'No update version available');
      return;
    }

    state = state.copyWith(
      isUpdating: true,
      updateProgress: 0.0,
      updateStatus: 'Firmware herunterladen...',
      error: null,
    );

    try {
      final service = ref.read(firmwareUpdateServiceProvider);
      final firmwareData = await service.downloadFirmware(manifest);

      final managerFactory = mcumgr.FirmwareUpdateManagerFactory();
      _updateManager = await managerFactory.getUpdateManager(deviceId);

      state = state.copyWith(updateStatus: 'Verbinde...');

      // Call setup as required
      _updateManager!.setup();

      // Listen to State Changes
      _updateManager!.updateStateStream?.listen((event) {
        if (event == mcumgr.FirmwareUpgradeState.success) {
          _finishUpdate();
        } else if (event == mcumgr.FirmwareUpgradeState.confirm) {
          state = state.copyWith(updateStatus: 'Update wird installiert...');
        } else {
          state =
              state.copyWith(updateStatus: event.toString().split('.').last);
        }
      }, onError: (e) {
        state = state.copyWith(isUpdating: false, error: 'Update Error: $e');
        _killManager();
      });

      // Listen to Progress
      _updateManager!.progressStream.listen((event) {
        final progress =
            event.bytesSent.toDouble() / event.imageSize.toDouble();
        state = state.copyWith(
          updateProgress: progress,
          updateStatus:
              'Uploading: ${(event.bytesSent / 1000).toStringAsFixed(2)} / ${(event.imageSize / 1000).toStringAsFixed(2)} kB',
        );
      });

      _updateManager!.logger.logMessageStream
          .where((log) => log.level.rawValue > 0) // filter out debug messages
          .listen((log) {
        print(log.message);
      });

      final configuration = const mcumgr.FirmwareUpgradeConfiguration(
        estimatedSwapTime: Duration(seconds: 10),
        byteAlignment: ImageUploadAlignment.disabled,
        firmwareUpgradeMode: FirmwareUpgradeMode.testAndConfirm,
        eraseAppSettings: true,
        pipelineDepth: 1,
      );

      // Start the update
      await _updateManager!.updateWithImageData(
          imageData: firmwareData, configuration: configuration);
    } catch (e) {
      state = state.copyWith(isUpdating: false, error: 'Exception: $e');
      _killManager();
    }
  }

  void _finishUpdate() {
    state = state.copyWith(
      isUpdating: false,
      isSuccess: true,
      updateProgress: 1.0,
      updateStatus: 'Neuste Software eingetrichtert! Probier sie sofort aus:',
    );
    _killManager();
  }

  void reset() {
    _killManager();
    _lastCheckKey = null;
    _activeCheck = null;
    _checkGeneration++;
    state = FirmwareUpdateState();
  }

  void cancelUpdate() {
    _updateManager?.cancel();
    _killManager();
    state = state.copyWith(isUpdating: false, updateStatus: 'Cancelled');
  }
}

final firmwareUpdateProvider =
    NotifierProvider<FirmwareUpdateNotifier, FirmwareUpdateState>(() {
  return FirmwareUpdateNotifier();
});
