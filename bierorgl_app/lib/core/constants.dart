import 'package:flutter/material.dart';
import 'color_constants.dart'; // Import der neuen Datei
import 'environment.dart';
import 'secrets.dart';

class AppConstants {
  /// Set per build via APP_ENV, see [AppEnvironment] and the README.
  static const apiBaseUrl = AppEnvironment.baseUrl;
  static const loginPath = '/api/auth/login/';
  static const registerPath = '/api/auth/registration/';
  static const tokenRefreshPath = '/api/auth/token/refresh/';
  static const String passwordResetPath = '/api/auth/password/reset/';
  static const String privacyURL =
      'https://github.com/Eikeike/projectCamel/blob/main/PRIVACY.md';
  // CARTO basemap tiles require an API key, from the gitignored
  // config/secrets.json (see Secrets and the README).
  static String mapTileUrl({required bool dark}) =>
      'https://basemaps.cartocdn.com/rastertiles/${dark ? 'dark_all' : 'light_all'}'
      '/{z}/{x}/{y}.png?key=${Secrets.cartoApiKey}';

  static const autoSyncDebounceIntervalSeconds = 7;

  // --- UI KONFIGURATION ---
  // Wir definieren die Liste hier, damit sie nicht im UI-Code liegt.
  // Das macht den SettingsScreen viel schlanker.
  static const List<({String name, Color seed})> themeOptions = [
    (name: 'Ocean', seed: AppColorConstants.ocean),
    (name: 'Nature', seed: AppColorConstants.nature),
    (name: 'Cherry', seed: AppColorConstants.cherry),
    (name: 'Royal', seed: AppColorConstants.royal),
    (name: 'Sunset', seed: AppColorConstants.sunset),
    (name: 'Coffee', seed: AppColorConstants.coffee),
  ];
}

enum SyncStatus {
  synced('SYNCED'),
  pendingCreate('PENDING_CREATE'),
  pendingUpdate('PENDING_UPDATE'),
  pendingDelete('PENDING_DELETE');

  final String value;
  const SyncStatus(this.value);

  /// The status stored in a `syncStatus` column; null/unknown = synced.
  static SyncStatus fromValue(Object? value) =>
      values.firstWhere((s) => s.value == value, orElse: () => synced);

  bool get isPending => this != synced;
}

/// A local row waiting to be uploaded: the item, what to do with it, and
/// the revision that is being uploaded (see SYNC.md).
typedef Pending<T> = ({T item, SyncStatus status, int rev});

/// Reads the sync columns of a Session/Event row.
Pending<T> pendingFromRow<T>(Map<String, dynamic> row, T item) => (
      item: item,
      status: SyncStatus.fromValue(row['syncStatus']),
      rev: (row['localRev'] as num?)?.toInt() ?? 0,
    );

abstract class BleConstants {
  // --- UUIDs ---
  static const serviceUuid = "af56d6dd-3c39-4d67-9bbe-4fb04fa327cc";

  // UUID für Messdaten
  static const sessionUuid = "f9d76937-bd70-4e4f-a4da-0b718d5f5b6d";

  // UUID für Kalibrierungswerte
  static const calibUuid = "23de2cad-0fc8-49f4-bbcc-5eb2c9fdb91b";

  // UUID für den Temperaturwert
  static const temperatureUuid = "7f2a1c40-9d35-4e58-b6aa-3d8ef0a12c55";

  // Zähler verlorener Ticks und Messparameter (nur Debug-Modus)
  static const diagnosticsUuid = "2c8e4b17-6fd0-4a93-8e21-90b7c5d3e4f6";
  static const measurementParamsUuid = "5ba93e62-14c7-4d0f-a3b8-67e1f2098d4c";

  // Biermodus: ein Byte, 0 = aus, 1 = an
  static const beerModeUuid = "c41d7e58-2b9a-4f36-9d04-5e8fa1637b20";

  // Kalibrierfaktor: Ticks für 500 ml (uint16)
  static const calibrationFactorUuid = "3e90b6d4-71fa-4c28-8b5d-a2c60f94e713";

  // UUID für State Machine
  static const statusUuid = "9b6d1c3a-91a2-4f23-8c11-1a2b3c4d5e6f";

  static const String deviceInfoServiceUuid = '180a';
  static const String firmwareRevisionUuid = '2a28';

  // --- Protokoll (Data Handler) ---
  static const flagStart = 0xAA;
  static const flagData = 0xBB;
  static const flagEnd = 0xCC;

  static const headerSize = 4;
  static const offsetCount = 4;
  static const offsetVolFactor = 6;

  // --- State Machine: VOM GERÄT GEMELDET (Read/Notify) ---
  static const int stateIdle = 0x00;
  static const int stateReady = 0x01;
  static const int stateRunning = 0x02;
  static const int stateCalibratedWithSuccess = (stateReady | 0x80);
  static const int stateSending = 0x03;
  static const int stateCalibrating = 0x04;
  static const int stateError = 0x05;

  // --- State Machine: ANFRAGE VOM HANDY (Write) ---
  static const int cmdSetIdle = 0x00;
  static const int cmdSetReady = 0x01;
  static const int cmdCalibrate = 0x02;
}
