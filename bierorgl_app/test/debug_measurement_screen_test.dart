import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/models/debug_measurement.dart';
import 'package:project_camel/screens/debug_measurement_screen.dart';

void main() {
  testWidgets('shows measurement values from its immutable snapshot',
      (tester) async {
    final ticks = [1, 2, 3];
    final measurement = DebugMeasurement(
      temperatureMilliC: 21450,
      rawTicks: ticks,
      durationMS: 1234,
      volumeCalibrationFactor: 500,
    );
    ticks.add(4);

    await tester.pumpWidget(
      MaterialApp(
        home: DebugMeasurementScreen(measurement: measurement),
      ),
    );

    expect(find.text('21,5 °C'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1234 ms'), findsOneWidget);
    expect(find.text('500'), findsOneWidget);
  });
}
