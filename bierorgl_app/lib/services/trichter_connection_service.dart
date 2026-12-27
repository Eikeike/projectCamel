import 'dart:async';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:io';
import '../core/constants.dart';

// ==========================================
// STATE DEFINITIONS
// ==========================================

enum TrichterConnectionStatus { disconnected, connecting, connected, error }

enum TrichterDeviceStatus {
  unknown,
  idle,
  ready,
  running,
  sending,
  calibrating,
  error
}

class TrichterConnectionState {
  final BluetoothDevice? connectedDevice;
  final TrichterConnectionStatus status;
  final TrichterDeviceStatus deviceStatus;
  final String? error;
  final String? firmwareVersion;
  final bool calibrationSuccessTrigger;

  const TrichterConnectionState({
    this.connectedDevice,
    this.status = TrichterConnectionStatus.disconnected,
    this.deviceStatus = TrichterDeviceStatus.unknown,
    this.error,
    this.firmwareVersion,
    this.calibrationSuccessTrigger = false
  });

  TrichterConnectionState copyWith({
    BluetoothDevice? connectedDevice,
    TrichterConnectionStatus? status,
    TrichterDeviceStatus? deviceStatus,
    String? error,
    String? firmwareVersion,
    bool? calibrationSuccessTrigger,
  }) {
    return TrichterConnectionState(
      connectedDevice: connectedDevice ?? this.connectedDevice,
      status: status ?? this.status,
      deviceStatus: deviceStatus ?? this.deviceStatus,
      error: error,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      calibrationSuccessTrigger: calibrationSuccessTrigger ?? false
    );
  }
}

// ==========================================
// SERVICE IMPLEMENTATION
// ==========================================

class TrichterConnectionService extends Notifier<TrichterConnectionState> {
  StreamSubscription? _connectionStateSubscription;
  StreamSubscription? _statusSubscription;
  BluetoothCharacteristic? _statusCharacteristic;

  bool _stateMachineInitialized = false;

  static final Guid _serviceGuid = Guid(BleConstants.serviceUuid);
  static final Guid _statusGuid = Guid(BleConstants.statusUuid);

  @override
  TrichterConnectionState build() {
  ref.keepAlive();
  
    // GLOBAL LISTENER: This stays alive as long as the Provider exists.
    // It's the most "pro" way to ensure you never miss a disconnect.
    final globalSub = FlutterBluePlus.events.onConnectionStateChanged.listen((event) {
    final device = event.device;
    final connectionState = event.connectionState;

    // Check if this is OUR device and if it just disconnected
    if (device.remoteId == state.connectedDevice?.remoteId && 
        connectionState == BluetoothConnectionState.disconnected) {
      print("Global Listener: Device disconnected!");
      _handleDisconnect();
    }
  });

  ref.onDispose(() {
    globalSub.cancel();
    _disposeInternal();
  });

  return const TrichterConnectionState();
  }

 void _disposeInternal() {
    _connectionStateSubscription?.cancel();
    _statusSubscription?.cancel();

    // NEU: Physische Trennung erzwingen, wenn der Provider gelöscht wird
    final device = state.connectedDevice;
    if (device != null) {
      device.disconnect().catchError((_) {});
    }
 }



  Future<String?> _readFirmwareVersion(BluetoothDevice device) async {
  try {
    // Already discovered by _setupStateMachine.
    final services = device.servicesList;

    final deviceInfoService = services.firstWhere(
      (s) => s.uuid.toString().toLowerCase() == BleConstants.deviceInfoServiceUuid,
      orElse: () => throw Exception('Device Information Service nicht gefunden'),
    );

    final firmwareCharacteristic = deviceInfoService.characteristics.firstWhere(
      (c) => c.uuid.toString().toLowerCase() == BleConstants.firmwareRevisionUuid,
      orElse: () => throw Exception('Firmware Revision Characteristic nicht gefunden'),
    );

    // Read the firmware version
    final value = await firmwareCharacteristic.read();
    final version = String.fromCharCodes(value).trim();
    
    return version;

  } catch (e) {
    // Non-fatal: just log the error, don't break the connection
    if (ref.mounted) {
      state = state.copyWith(
        error: "Firmware-Version konnte nicht gelesen werden: $e",
      );
    }
    return null;
  }
}

  // ==========================================
  // CONNECTION CONTROL
  // ==========================================

Future<void> connect(BluetoothDevice device) async {
  if (state.status == TrichterConnectionStatus.connecting ||
      state.status == TrichterConnectionStatus.connected) return;

  _handleDisconnect(); // Aufräumen vor Start

  state = state.copyWith(
    status: TrichterConnectionStatus.connecting,
    connectedDevice: device,
    error: null,
  );

  try {
    // NEU: Android-Fix gegen alte Cache-Verbindungen
    if (Platform.isAndroid) {
      try { await device.disconnect(); } catch (_) {}
    }

    // NEU: Listener VOR dem Connect starten
    _connectionStateSubscription =
        device.connectionState.listen((connectionStatus) {
      if (connectionStatus == BluetoothConnectionState.disconnected) {
        _handleDisconnect();
      }
    });

    await device.connect(
      timeout: const Duration(seconds: 15),
      autoConnect: false,
      license: License.free
    );

    await _setupStateMachine(device);

    final String? version = await _readFirmwareVersion(device);

    if (!ref.mounted) return;

    state = state.copyWith(
      connectedDevice: device,
      status: TrichterConnectionStatus.connected,
      firmwareVersion: version
    );
  } catch (e) {
    try { await device.disconnect(); } catch (_) {}
    if (ref.mounted) {
      state = state.copyWith(
        status: TrichterConnectionStatus.error,
        error: "Verbindung fehlgeschlagen: $e",
        connectedDevice: null
      );
    }
    _handleDisconnect();
  }
  }

  /// Scans for a specific device ID and connects to it.
  /// Used for seamless reconnection after a firmware update.
  Future<void> connectById(String deviceId) async {
    // 1. Check if we are already doing something
    if (state.status == TrichterConnectionStatus.connecting ||
        state.status == TrichterConnectionStatus.connected) return;

    state = state.copyWith(
        status: TrichterConnectionStatus.connecting, 
        error: "Suche Trichter..."
    );

    try {
      BluetoothDevice? targetDevice;

      // 2. Start scanning
      // We look for the device in the results
      var subscription = FlutterBluePlus.onScanResults.listen((results) {
        for (ScanResult r in results) {
          if (r.device.remoteId.toString() == deviceId) {
            targetDevice = r.device;
            FlutterBluePlus.stopScan(); // Found it, stop scanning
          }
        }
      });

      // Start the physical scan
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
      
      // Wait for scan to finish or device to be found
      await FlutterBluePlus.isScanning.where((scanning) => scanning == false).first;
      await subscription.cancel();

      if (targetDevice != null) {
        // 3. Reuse your existing connect logic
        await connect(targetDevice!);
      } else {
        throw Exception("Trichter nicht gefunden. Bitte manuell verbinden.");
      }
    } catch (e) {
      state = state.copyWith(
        status: TrichterConnectionStatus.error,
        error: e.toString(),
      );
    }
  }


Future<void> disconnect() async {
    final device = state.connectedDevice;
    final characteristic = _statusCharacteristic;

    // SCHRITT 1: Notifications ausschalten (WICHTIG!)
    if (characteristic != null) {
      try {
        await characteristic.setNotifyValue(false);
      } catch (_) {}
    }

    // SCHRITT 2: Warten (WICHTIG!)
    if (device != null) {
      await Future.delayed(const Duration(milliseconds: 200));
      try {
        await device.disconnect();
      } catch (e) {
        print("Fehler beim Disconnect: $e");
      }
    }

    // SCHRITT 3: Fallback Cleanup
    if (ref.mounted && state.status != TrichterConnectionStatus.disconnected) {
      await Future.delayed(const Duration(seconds: 1));
      if (ref.mounted && state.status != TrichterConnectionStatus.disconnected) {
        _handleDisconnect();
      }
    }
  }


  // ==========================================
  // DEVICE COMMANDS
  // ==========================================

  Future<void> requestState(TrichterDeviceStatus targetStatus) async {
    final characteristic = _statusCharacteristic;

    if (state.status != TrichterConnectionStatus.connected ||
        characteristic == null) {
      state = state.copyWith(
          error: "Nicht verbunden oder Status-Kanal nicht bereit.");
      return;
    }

    final int commandByte;

    switch (targetStatus) {
      case TrichterDeviceStatus.idle:
        commandByte = BleConstants.cmdSetIdle;
        break;
      case TrichterDeviceStatus.ready:
        commandByte = BleConstants.cmdSetReady;
        break;
      case TrichterDeviceStatus.calibrating:
        commandByte = BleConstants.cmdCalibrate;
        break;
      default:
        state = state.copyWith(
            error: "Dieser Status kann nicht angefordert werden.");
        return;
    }

    try {
      await characteristic.write(
        [commandByte],
        withoutResponse: false,
      );
    } catch (e) {
      state = state.copyWith(error: "Fehler beim Senden des Befehls: $e");
    }
  }

  // ==========================================
  // INTERNAL HANDLING
  // ==========================================

  void _handleDisconnect() {
    _connectionStateSubscription?.cancel();
    _connectionStateSubscription = null;

    _statusSubscription?.cancel();
    _statusSubscription = null;

    _statusCharacteristic = null;
    _stateMachineInitialized = false;

    if (ref.mounted && state.status != TrichterConnectionStatus.disconnected) {
      state = const TrichterConnectionState(
          status: TrichterConnectionStatus.disconnected);
    }
  }

  Future<void> _setupStateMachine(BluetoothDevice device) async {
    if (_stateMachineInitialized) return;
    _stateMachineInitialized = true;

    final services = await device.discoverServices();

    BluetoothService? targetService;
    for (final s in services) {
      if (s.uuid == _serviceGuid) {
        targetService = s;
        break;
      }
    }

    if (targetService == null) {
      throw "Service nicht gefunden";
    }

    BluetoothCharacteristic? statusChar;
    for (final c in targetService.characteristics) {
      if (c.uuid == _statusGuid) {
        statusChar = c;
        break;
      }
    }

    if (statusChar == null) {
      throw "Status Characteristic nicht gefunden";
    }

    _statusCharacteristic = statusChar;

    if (statusChar.properties.notify) {
      await statusChar.setNotifyValue(true);
      _statusSubscription =
          statusChar.onValueReceived.listen(_onDeviceStateChanged); //only physical answers from device are reported
    }

    if (statusChar.properties.read) {
      try {
        final val = await statusChar.read();
        if (val.isNotEmpty) _onDeviceStateChanged(val);
      } catch (_) {}
    }
  }

  // ==========================================
  // STATE MAPPING
  // ==========================================

  void _onDeviceStateChanged(List<int> value) {
    if (value.isEmpty) return;

    final byte = value[0];
    final TrichterDeviceStatus newStatus;

    final bool isSuccessTransition = 
      state.deviceStatus == TrichterDeviceStatus.calibrating && 
      byte == BleConstants.stateCalibratedWithSuccess;

    switch (byte) {
      case BleConstants.stateIdle:
        newStatus = TrichterDeviceStatus.idle;
        break;
      case BleConstants.stateReady || BleConstants.stateCalibratedWithSuccess:
        newStatus = TrichterDeviceStatus.ready;
        break;
      case BleConstants.stateRunning:
        newStatus = TrichterDeviceStatus.running;
        break;
      case BleConstants.stateSending:
        newStatus = TrichterDeviceStatus.sending;
        break;
      case BleConstants.stateCalibrating:
        newStatus = TrichterDeviceStatus.calibrating;
        break;
      case BleConstants.stateError:
        newStatus = TrichterDeviceStatus.error;
        break;
      default:
        newStatus = TrichterDeviceStatus.unknown;
    }

    if (state.deviceStatus != newStatus) {
      state = state.copyWith(
        deviceStatus: newStatus,
        calibrationSuccessTrigger: isSuccessTransition);
    }
  }

  // ==========================================
  // MANUAL QUERY
  // ==========================================

  Future<void> queryCurrentDeviceState() async {
    final characteristic = _statusCharacteristic;

    if (state.status != TrichterConnectionStatus.connected ||
        characteristic == null ||
        !characteristic.properties.read) {
      return;
    }

    try {
      final value = await characteristic.read();
      if (value.isNotEmpty) {
        _onDeviceStateChanged(value);
      }
    } catch (e) {
      state = state.copyWith(
        error: "Status konnte nicht gelesen werden: $e",
      );
    }
  }
}

// ==========================================
// PROVIDER
// ==========================================

final trichterConnectionProvider =
    NotifierProvider<TrichterConnectionService, TrichterConnectionState>(
        TrichterConnectionService.new);
