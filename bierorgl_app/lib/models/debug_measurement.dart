import 'trichter_diagnostics.dart';

class DebugMeasurement {
  final int? temperatureMilliC;
  final List<int> rawTicks;
  final int durationMS;
  final int? volumeCalibrationFactor;

  /// Null with a firmware that does not count lost ticks.
  final MeasurementDiagnostics? diagnostics;

  DebugMeasurement({
    required this.temperatureMilliC,
    required List<int> rawTicks,
    required this.durationMS,
    required this.volumeCalibrationFactor,
    this.diagnostics,
  }) : rawTicks = List.unmodifiable(rawTicks);

  int get tickCount => rawTicks.length;
}
