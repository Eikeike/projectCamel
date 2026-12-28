import 'dart:convert';
import 'dart:math';

import 'package:project_camel/models/volume_filter.dart';

/// A point of the flow curve, see [SessionCalculatorService.flowCurve].
typedef FlowPoint = ({double timeS, double flow, double volumeL});

class SessionCalculatorService {
  /// Ticks per 0.5 L, for runs saved without a calibration.
  static const defaultCalibrationFactor = 200.0;

  /// The tick times (ms since the start signal, ascending) from
  /// Session.valuesJSON.
  /// Empty if there is no usable measurement.
  static List<int> parseTicks(String? valuesJSON) {
    if (valuesJSON == null) return const [];
    try {
      return [
        for (final tick in jsonDecode(valuesJSON) as List)
          (tick as num).toInt(),
      ]..sort();
    } catch (_) {
      return const [];
    }
  }

  /// Schlägt Volumen vor (10% Toleranz)
  static int suggestVolume(int? measuredML) {
    if (measuredML == null || measuredML <= 0) return 500;
    const double toleranceFactor = 0.10;
    for (final VolumeFilter(:ml!) in VolumeFilter.sizes) {
      if ((measuredML - ml).abs() <= ml * toleranceFactor) return ml;
    }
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

  /// The longest gap between two ticks. Leaves out the last 5 % of them: that
  /// is foam dripping, not a pause.
  static ({int startMS, int lengthMS})? longestPause(List<int> ticks) {
    ({int startMS, int lengthMS})? longest;
    for (var i = 1; i < (ticks.length * 0.95).floor(); i++) {
      final length = ticks[i] - ticks[i - 1];
      if (length > (longest?.lengthMS ?? 0)) {
        longest = (startMS: ticks[i - 1], lengthMS: length);
      }
    }
    return longest;
  }

  /// How much of the beer is gone [timeMS] after the start signal, from 0 to
  /// 1. Uses the raw ticks: [flowCurve] starts at the first tick, but a run is
  /// timed from the start signal.
  static double drunkShare(List<int> ticks, double timeMS) {
    if (ticks.isEmpty || timeMS <= 0) return 0;
    final passed = ticks.where((tick) => tick <= timeMS).length;
    if (passed == ticks.length) return 1;
    final last = passed == 0 ? 0 : ticks[passed - 1];
    final untilNext = (timeMS - last) / (ticks[passed] - last);
    return (passed + untilNext) / ticks.length;
  }

  /// Highest flow of a [flowCurve].
  static double peakFlow(List<FlowPoint> curve) =>
      curve.fold(0.0, (peak, p) => max(peak, p.flow));
}
