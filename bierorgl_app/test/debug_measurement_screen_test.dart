import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/debug_measurement.dart';
import 'package:project_camel/models/trichter_diagnostics.dart';
import 'package:project_camel/screens/debug_measurement_screen.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
import 'package:project_camel/services/trichter_params_service.dart';

class _FakeData extends TrichterDataHandler {
  @override
  TrichterDataState build() => TrichterDataState();

  void receive(MeasurementDiagnostics diagnostics) =>
      state = state.copyWith(diagnostics: diagnostics);

  void disconnect() => state = TrichterDataState();
}

ProviderContainer _container() {
  final container = ProviderContainer(overrides: [
    trichterDataHandlerProvider.overrideWith(_FakeData.new),
    paramsChannelProvider.overrideWithValue(null),
  ]);
  addTearDown(container.dispose);
  return container;
}

Widget _app(ProviderContainer container, DebugMeasurement measurement) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: DebugMeasurementScreen(measurement: measurement),
      ),
    );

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

    await tester.pumpWidget(_app(_container(), measurement));

    expect(find.text('21,5$unitSpace°C'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1234${unitSpace}ms'), findsOneWidget);
    expect(find.text('500'), findsOneWidget);
    expect(find.text('Nach dem Messende'), findsNothing);
  });

  testWidgets('counts ticks after the end live and keeps them on disconnect',
      (tester) async {
    MeasurementDiagnostics diagnostics(int afterEnd) => MeasurementDiagnostics(
        discardedStart: 7,
        discardedAttempts: 4,
        afterEnd: afterEnd,
        bufferFull: 0);
    final container = _container();
    await tester.pumpWidget(_app(
      container,
      DebugMeasurement(
        temperatureMilliC: null,
        rawTicks: [1, 2, 3],
        durationMS: 1234,
        volumeCalibrationFactor: 500,
        diagnostics: diagnostics(0),
      ),
    ));
    expect(find.text('7 Ticks in 4 Versuchen'), findsOneWidget);
    expect(find.text('0 Ticks'), findsNWidgets(2));

    final data =
        container.read(trichterDataHandlerProvider.notifier) as _FakeData;
    data.receive(diagnostics(9));
    await tester.pump();
    expect(find.text('9 Ticks'), findsOneWidget);

    data.disconnect();
    await tester.pump();
    expect(find.text('9 Ticks'), findsOneWidget);
  });
}
