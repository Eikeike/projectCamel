import 'dart:typed_data';

/// Where ticks of the last measurement got lost, as counted by the device.
class MeasurementDiagnostics {
  const MeasurementDiagnostics({
    required this.discardedStart,
    required this.discardedAttempts,
    required this.afterEnd,
    required this.bufferFull,
  });

  /// Ticks discarded by the slow start check, and in how many attempts.
  final int discardedStart;
  final int discardedAttempts;

  /// Ticks between the end of the measurement and the next READY.
  final int afterEnd;

  /// Ticks that did not fit into the buffer of the device.
  final int bufferFull;

  /// Null if [bytes] is not a diagnostics packet.
  static MeasurementDiagnostics? parse(List<int> bytes) {
    if (bytes.length != 8) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    return MeasurementDiagnostics(
      discardedStart: data.getUint16(0, Endian.little),
      discardedAttempts: data.getUint16(2, Endian.little),
      afterEnd: data.getUint16(4, Endian.little),
      bufferFull: data.getUint16(6, Endian.little),
    );
  }
}

/// Same values as `enum meas_params_status` in the firmware.
enum MeasurementParamsStatus { defaults, custom, saving, saveFailed }

/// The parameters of the measurement that can be changed on the device. The
/// app does not know the defaults, only the device does.
class MeasurementParams {
  const MeasurementParams({
    required this.minTicks,
    required this.windowMs,
    required this.endTimeoutMs,
  });

  /// Ticks needed within [windowMs] to count as a real flow. 1 = check off.
  final int minTicks;
  final int windowMs;

  /// The measurement ends after this time without a tick.
  final int endTimeoutMs;

  // Same limits as in the firmware (meas_params.c), which has the last word.
  static const minTicksRange = (min: 1, max: 20);
  static const windowMsRange = (min: 50, max: 2000);
  static const endTimeoutMsRange = (min: 500, max: 10000);
  static const endTimeoutMarginMs = 500;

  static const _cmdSet = 0x01;
  static const restoreDefaultsCommand = [0x02];

  List<int> toSetCommand() {
    final data = ByteData(6)
      ..setUint8(0, _cmdSet)
      ..setUint8(1, minTicks)
      ..setUint16(2, windowMs, Endian.little)
      ..setUint16(4, endTimeoutMs, Endian.little);
    return data.buffer.asUint8List();
  }
}

/// What the device reports: its parameters and where they come from.
typedef MeasurementParamsReport = ({
  MeasurementParams params,
  MeasurementParamsStatus status,
});

MeasurementParamsReport parseMeasurementParams(List<int> bytes) {
  if (bytes.length != 6 || bytes[0] >= MeasurementParamsStatus.values.length) {
    throw const FormatException('Unknown measurement parameter packet');
  }
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  return (
    status: MeasurementParamsStatus.values[bytes[0]],
    params: MeasurementParams(
      minTicks: data.getUint8(1),
      windowMs: data.getUint16(2, Endian.little),
      endTimeoutMs: data.getUint16(4, Endian.little),
    ),
  );
}
