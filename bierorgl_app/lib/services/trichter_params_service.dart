import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../models/trichter_diagnostics.dart';
import 'trichter_connection_service.dart';

/// Access to a characteristic with a setting of the device.
abstract class ParamsChannel {
  Future<List<int>> read();
  Future<void> write(List<int> bytes);
}

class _BleParamsChannel implements ParamsChannel {
  _BleParamsChannel(this._characteristic);

  final BluetoothCharacteristic _characteristic;

  @override
  Future<List<int>> read() => _characteristic.read();

  @override
  Future<void> write(List<int> bytes) => _characteristic.write(bytes);
}

/// Null if not connected or if the firmware is too old for the parameters.
final paramsChannelProvider = Provider<ParamsChannel?>(
    (ref) => watchChannel(ref, BleConstants.measurementParamsUuid));

/// The channel to the characteristic [uuid]. Null if not connected or if the
/// firmware does not have it.
ParamsChannel? watchChannel(Ref ref, String uuid) {
  final (status, device) = ref.watch(
    trichterConnectionProvider.select((s) => (s.status, s.connectedDevice)),
  );
  if (status != TrichterConnectionStatus.connected || device == null) {
    return null;
  }
  final characteristic = findCharacteristic(device.servicesList, uuid);
  return characteristic == null ? null : _BleParamsChannel(characteristic);
}

BluetoothCharacteristic? findCharacteristic(
    List<BluetoothService> services, String uuid) {
  final guid = Guid(uuid);
  for (final service in services) {
    for (final characteristic in service.characteristics) {
      if (characteristic.uuid == guid) return characteristic;
    }
  }
  return null;
}

/// The parameters on the connected device, null if there are none to read.
class MeasurementParamsNotifier
    extends AsyncNotifier<MeasurementParamsReport?> {
  static const _savePollInterval = Duration(milliseconds: 200);
  static const _savePollAttempts = 15;

  @override
  Future<MeasurementParamsReport?> build() async {
    final channel = ref.watch(paramsChannelProvider);
    if (channel == null) return null;
    return parseMeasurementParams(await channel.read());
  }

  Future<MeasurementParamsReport> save(MeasurementParams params) =>
      _send(params.toSetCommand());

  Future<MeasurementParamsReport> restoreDefaults() =>
      _send(MeasurementParams.restoreDefaultsCommand);

  /// Returns what the device really uses afterwards.
  Future<MeasurementParamsReport> _send(List<int> command) async {
    final channel = ref.read(paramsChannelProvider);
    if (channel == null) throw StateError('Not connected');

    await channel.write(command);
    // The device applies the values at once, but writes its flash later.
    var report = parseMeasurementParams(await channel.read());
    for (var i = 0;
        i < _savePollAttempts &&
            report.status == MeasurementParamsStatus.saving;
        i++) {
      await Future<void>.delayed(_savePollInterval);
      report = parseMeasurementParams(await channel.read());
    }
    if (ref.mounted) state = AsyncData(report);
    return report;
  }
}

final measurementParamsProvider = AsyncNotifierProvider.autoDispose<
    MeasurementParamsNotifier,
    MeasurementParamsReport?>(MeasurementParamsNotifier.new);
