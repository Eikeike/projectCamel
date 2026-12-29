import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/services/trichter_beer_mode_service.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_params_service.dart';
import 'package:project_camel/widgets/beer_mode_tile.dart';

/// Behaves like the firmware: one byte, refused during a measurement.
class _FakeDevice implements ParamsChannel {
  _FakeDevice(this.value);

  int value;
  bool isMeasuring = false;

  @override
  Future<List<int>> read() async => [value];

  @override
  Future<void> write(List<int> bytes) async {
    if (isMeasuring) throw Exception('WRITE_REQ_REJECTED');
    value = bytes.single;
  }
}

class _Connection extends TrichterConnectionService {
  _Connection(this.status);
  final TrichterConnectionStatus status;
  @override
  TrichterConnectionState build() => TrichterConnectionState(status: status);
}

Future<void> _show(WidgetTester tester, _FakeDevice? device,
    {TrichterConnectionStatus status =
        TrichterConnectionStatus.connected}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      trichterConnectionProvider.overrideWith(() => _Connection(status)),
      beerModeChannelProvider.overrideWithValue(device),
    ],
    child: const MaterialApp(home: Scaffold(body: BeerModeTile())),
  ));
  await tester.pumpAndSettle();
}

SwitchListTile _tile(WidgetTester tester) =>
    tester.widget<SwitchListTile>(find.byType(SwitchListTile));

void main() {
  testWidgets('shows what the device has stored', (tester) async {
    await _show(tester, _FakeDevice(1));
    expect(_tile(tester).value, isTrue);
  });

  testWidgets('switches the device on and off', (tester) async {
    final device = _FakeDevice(0);
    await _show(tester, device);
    expect(_tile(tester).value, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(device.value, 1);
    expect(_tile(tester).value, isTrue);
    expect(find.textContaining("O'zapft"), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(device.value, 0);
    expect(_tile(tester).value, isFalse);
  });

  testWidgets('stays as it is if the device refuses', (tester) async {
    final device = _FakeDevice(0)..isMeasuring = true;
    await _show(tester, device);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(_tile(tester).value, isFalse);
    expect(_tile(tester).onChanged, isNotNull);
    expect(find.textContaining('konnte nicht geändert'), findsOneWidget);
  });

  testWidgets('is locked without a device or with an old firmware',
      (tester) async {
    await _show(tester, null, status: TrichterConnectionStatus.disconnected);
    expect(_tile(tester).onChanged, isNull);
    expect(find.textContaining('Verbinde dich'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await _show(tester, null);
    expect(_tile(tester).onChanged, isNull);
    expect(find.textContaining('Software-Update'), findsOneWidget);
  });
}
