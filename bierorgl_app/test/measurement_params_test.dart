import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/models/trichter_diagnostics.dart';
import 'package:project_camel/services/debug_mode_provider.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_params_service.dart';
import 'package:project_camel/services/trichter_scanner_service.dart';
import 'package:project_camel/widgets/bluetooth_settings_tile.dart';
import 'package:project_camel/widgets/measurement_params_dialog.dart';

/// Behaves like the firmware: applies at once, reports "saving" for a while.
class _FakeDevice implements ParamsChannel {
  static const _defaults = [3, 150, 0, 0xE8, 3];
  List<int> values = [1, 0x2C, 1, 0xD0, 7]; // 1 tick, 300 ms, 2000 ms
  int status = 1;
  int savingReads = 0;
  bool flashBroken = false;
  final writes = <List<int>>[];

  @override
  Future<List<int>> read() async {
    if (savingReads > 0) {
      savingReads--;
      return [2, ...values];
    }
    return [status, ...values];
  }

  @override
  Future<void> write(List<int> bytes) async {
    writes.add(bytes);
    values = bytes[0] == 2 ? _defaults : bytes.sublist(1);
    status = flashBroken ? 3 : (bytes[0] == 2 ? 0 : 1);
    savingReads = 2;
  }
}

class _Connected extends TrichterConnectionService {
  @override
  TrichterConnectionState build() => const TrichterConnectionState(
      status: TrichterConnectionStatus.connected,
      deviceStatus: TrichterDeviceStatus.ready);
}

class _Scanner extends TrichterScannerService {
  @override
  TrichterScanState build() => TrichterScanState(isBluetoothEnabled: true);
}

class _DebugMode extends DebugModeNotifier {
  _DebugMode(this.enabled);
  final bool enabled;
  @override
  bool build() => enabled;
}

Future<void> _pumpDialog(WidgetTester tester, _FakeDevice device) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [paramsChannelProvider.overrideWithValue(device)],
    child: const MaterialApp(home: MeasurementParamsDialog()),
  ));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);

String _text(WidgetTester tester, String label) =>
    tester.widget<TextFormField>(_field(label)).controller!.text;

void main() {
  test('packets match the layout of the firmware', () {
    const params =
        MeasurementParams(minTicks: 3, windowMs: 150, endTimeoutMs: 1000);
    expect(params.toSetCommand(), [0x01, 3, 150, 0, 0xE8, 0x03]);

    final report = parseMeasurementParams([1, 5, 0x2C, 0x01, 0x10, 0x27]);
    expect(report.status, MeasurementParamsStatus.custom);
    expect(report.params.minTicks, 5);
    expect(report.params.windowMs, 300);
    expect(report.params.endTimeoutMs, 10000);
    expect(() => parseMeasurementParams([1, 5]), throwsFormatException);

    final diagnostics =
        MeasurementDiagnostics.parse([7, 0, 4, 0, 0x2C, 1, 1, 0])!;
    expect(diagnostics.discardedStart, 7);
    expect(diagnostics.discardedAttempts, 4);
    expect(diagnostics.afterEnd, 300);
    expect(diagnostics.bufferFull, 1);
    expect(MeasurementDiagnostics.parse([1, 2]), isNull);
  });

  testWidgets('saves changed values', (tester) async {
    final device = _FakeDevice();
    await _pumpDialog(tester, device);
    expect(_text(tester, 'Startfenster (ms)'), '300');
    expect(find.text('Angepasst'), findsOneWidget);

    await tester.enterText(_field('Mindestanzahl Ticks'), '2');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(device.writes, [
      [0x01, 2, 0x2C, 1, 0xD0, 7]
    ]);
    expect(find.textContaining('Gespeichert.'), findsOneWidget);
  });

  testWidgets('does not send values the device would reject', (tester) async {
    final device = _FakeDevice();
    await _pumpDialog(tester, device);

    await tester.enterText(_field('Mindestanzahl Ticks'), '0');
    await tester.enterText(_field('Startfenster (ms)'), '1800');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('1 bis 20'), findsOneWidget);
    expect(find.text('Mindestens 2300'), findsOneWidget);
    expect(device.writes, isEmpty);
  });

  testWidgets('shows the defaults the device restored', (tester) async {
    final device = _FakeDevice();
    await _pumpDialog(tester, device);

    await tester.tap(find.text('Standardwerte'));
    await tester.pumpAndSettle();
    expect(device.writes, isEmpty);
    await tester.tap(find.text('Zurücksetzen'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(device.writes, [
      [0x02]
    ]);
    expect(_text(tester, 'Mindestanzahl Ticks'), '3');
    expect(_text(tester, 'Startfenster (ms)'), '150');
    expect(_text(tester, 'Messende nach (ms)'), '1000');
    expect(find.text('Angepasst'), findsNothing);
  });

  testWidgets('tells when the device could not save', (tester) async {
    final device = _FakeDevice()..flashBroken = true;
    await _pumpDialog(tester, device);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(find.textContaining('nicht dauerhaft gespeichert'), findsOneWidget);
  });

  for (final (debug, supported) in [
    (true, true),
    (false, true),
    (true, false)
  ]) {
    testWidgets('settings icon: debug mode $debug, new firmware $supported',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          trichterConnectionProvider.overrideWith(_Connected.new),
          trichterScanProvider.overrideWith(_Scanner.new),
          debugModeProvider.overrideWith(() => _DebugMode(debug)),
          paramsChannelProvider
              .overrideWithValue(supported ? _FakeDevice() : null),
        ],
        child: const MaterialApp(home: Scaffold(body: BluetoothSettingsTile())),
      ));
      await tester.tap(find.text('Bluetooth'));
      await tester.pumpAndSettle();

      final icon = find.byIcon(Icons.settings);
      expect(icon, debug && supported ? findsOneWidget : findsNothing);
      if (debug && supported) {
        await tester.tap(icon);
        await tester.pumpAndSettle();
        expect(find.byType(MeasurementParamsDialog), findsOneWidget);
      }
    });
  }
}
