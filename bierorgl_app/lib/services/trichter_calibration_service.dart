import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import 'trichter_params_service.dart';

/// Sets the calibration factor of a device: the ticks it counts for 500 ml.
class TrichterCalibration {
  const TrichterCalibration(this._channel);

  final ParamsChannel _channel;

  /// The volume a run needs to be a reference.
  static const referenceVolumeML = 500;

  /// The device refuses a lower factor.
  static const _minTicks = 100;

  /// The buffer of the device is full: there may have been more ticks.
  static const _bufferSize = 300;

  /// From this difference to the present factor on, the user gets a warning.
  static const _bigChange = 0.15;

  static const _pollInterval = Duration(milliseconds: 200);
  static const _pollAttempts = 15;

  /// Why a run with [ticks] can't be a reference, null if it can.
  static String? problem(int ticks) {
    if (ticks < _minTicks) return 'Nicht möglich: zu wenige Ticks gemessen.';
    if (ticks >= _bufferSize) {
      return 'Nicht möglich: Der Messspeicher war voll.';
    }
    return null;
  }

  static bool isBigChange(int from, int to) =>
      from > 0 && (to / from - 1).abs() > _bigChange;

  /// Returns once the device has stored [factor]. Throws if it refuses, e.g.
  /// during a measurement.
  Future<void> setFactor(int factor) async {
    final bytes = Uint8List(2);
    ByteData.sublistView(bytes).setUint16(0, factor, Endian.little);
    await _channel.write(bytes);

    // The device writes its flash a moment later.
    for (var i = 0; i < _pollAttempts; i++) {
      final stored = await _channel.read();
      if (stored.length == 2 &&
          stored[0] == bytes[0] &&
          stored[1] == bytes[1]) {
        return;
      }
      await Future<void>.delayed(_pollInterval);
    }
    throw StateError('The device did not store the factor');
  }
}

/// Null if not connected or if the firmware is too old for it.
final trichterCalibrationProvider = Provider<TrichterCalibration?>((ref) {
  final channel = watchChannel(ref, BleConstants.calibrationFactorUuid);
  return channel == null ? null : TrichterCalibration(channel);
});
