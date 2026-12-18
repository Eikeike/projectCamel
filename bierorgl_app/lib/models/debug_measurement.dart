class DebugMeasurement {
  final int? temperatureMilliC;
  final List<int> rawTicks;
  final int durationMS;
  final int? volumeCalibrationFactor;

  DebugMeasurement({
    required this.temperatureMilliC,
    required List<int> rawTicks,
    required this.durationMS,
    required this.volumeCalibrationFactor,
  }) : rawTicks = List.unmodifiable(rawTicks);

  int get tickCount => rawTicks.length;
}
