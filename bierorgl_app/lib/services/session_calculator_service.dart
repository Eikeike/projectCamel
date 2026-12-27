import 'dart:math';

/// A point of the flow curve, see [SessionCalculatorService.flowCurve].
typedef FlowPoint = ({double timeS, double flow, double volumeL});

class SessionCalculatorService {
  /// Schlägt Volumen vor (10% Toleranz)
  static int suggestVolume(int? measuredML) {
    if (measuredML == null || measuredML <= 0) return 500;
    const double toleranceFactor = 0.10;
    bool isInTolerance(int target, int measured) =>
        (measured - target).abs() <= (target * toleranceFactor);

    if (isInTolerance(200, measuredML)) return 200;
    if (isInTolerance(330, measuredML)) return 330;
    if (isInTolerance(500, measuredML)) return 500;
    return measuredML;
  }

  /// Durchschnittlicher Flow
  static double calculateAverageFlow(int durationMS, int volumeML) {
    if (durationMS <= 0) return 0;
    return (volumeML / 1000.0) / (durationMS / 1000.0);
  }

  /// Flow (L/s, smoothed over +/- 6 ticks) and volume over time.
  ///
  /// [allValues] are the tick times in ms, [calibrationFactor] the number of
  /// ticks per 0.5 L. Empty if there are too few ticks.
  static List<FlowPoint> flowCurve(
      List<int> allValues, double calibrationFactor) {
    if (allValues.length < 5) return const [];

    final volStep = 0.5 / (calibrationFactor > 0 ? calibrationFactor : 1.0);

    final raw = <FlowPoint>[];
    for (int i = 1; i < allValues.length; i++) {
      final deltaS = (allValues[i] - allValues[i - 1]) / 1000.0;
      if (deltaS <= 0) continue;
      raw.add((
        timeS: (allValues[i] - allValues.first) / 1000.0,
        flow: (volStep / deltaS).clamp(0.0, 5.0),
        volumeL: i * volStep,
      ));
    }

    return [
      for (final (i, p) in raw.indexed)
        (
          timeS: p.timeS,
          flow: _averageFlow(raw, max(0, i - 6), min(raw.length, i + 7)),
          volumeL: p.volumeL,
        ),
    ];
  }

  static double _averageFlow(List<FlowPoint> points, int start, int end) {
    var sum = 0.0;
    for (int i = start; i < end; i++) {
      sum += points[i].flow;
    }
    return sum / (end - start);
  }

  /// Highest flow of a [flowCurve].
  static double peakFlow(List<FlowPoint> curve) =>
      curve.fold(0.0, (peak, p) => max(peak, p.flow));
}
