import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/services/session_state_provider.dart';
import 'package:project_camel/services/trichter_calibration_service.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_params_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Behaves like the firmware: uint16, stored a moment after the write.
class _FakeDevice implements ParamsChannel {
  int factor = 200;
  int? _pending;
  bool isMeasuring = false;
  bool isFlashBroken = false;
  int writes = 0;

  @override
  Future<List<int>> read() async {
    final bytes = [factor & 0xff, factor >> 8];
    if (!isFlashBroken) factor = _pending ?? factor;
    return bytes;
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (isMeasuring) throw Exception('WRITE_REQ_REJECTED');
    writes++;
    _pending = bytes[0] | bytes[1] << 8;
  }
}

class _Connection extends TrichterConnectionService {
  @override
  TrichterConnectionState build() => const TrichterConnectionState();
}

class _Form extends SessionStateNotifier {
  @override
  Future<void> init(
      {required int volumeML,
      String? groupID,
      String? userID,
      String? eventID}) async {
    state = SessionState(selectedVolumeML: volumeML, selectedUserID: 'u1');
  }
}

class _NoGroup extends ActiveGroupNotifier {
  @override
  String? build() => null;
}

class _Runs implements SessionRepository {
  final saved = <Session>[];
  final factors = <String, int>{};

  @override
  Future<void> setCalibrationFactor(String sessionID, int factor) async =>
      factors[sessionID] = factor;

  @override
  Future<void> saveSessionForSync(Session session) async => saved.add(session);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _checkbox = find.byType(CheckboxListTile);

/// Opens the form of a new run on top of an empty screen.
Future<_Runs> _open(WidgetTester tester, _FakeDevice? device,
    {int ticks = 190, int volumeML = 500}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (call) async => false);

  final runs = _Runs();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      trichterConnectionProvider.overrideWith(_Connection.new),
      trichterCalibrationProvider.overrideWithValue(
          device == null ? null : TrichterCalibration(device)),
      sessionStateProvider.overrideWith(_Form.new),
      sessionRepositoryProvider.overrideWithValue(runs),
      groupsProvider.overrideWith((ref) => Stream.value(const [])),
      activeGroupProvider.overrideWith(_NoGroup.new),
    ],
    child: const MaterialApp(home: Scaffold(body: Text('Start'))),
  ));
  Navigator.of(tester.element(find.text('Start'))).push(MaterialPageRoute<void>(
      builder: (_) => SessionScreen(
            durationMS: 4000,
            allValues: [for (var i = 0; i < ticks; i++) i * 20],
            calibrationFactor: 200,
            calculatedVolumeML: volumeML,
          )));
  await tester.pumpAndSettle();
  return runs;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool _isChecked(WidgetTester tester) =>
    tester.widget<CheckboxListTile>(_checkbox).value!;

void main() {
  testWidgets('does nothing unless it is checked', (tester) async {
    final device = _FakeDevice();
    final runs = await _open(tester, device);
    expect(_isChecked(tester), isFalse);

    await _tap(tester, find.text('Speichern'));
    expect(device.writes, 0);
    expect(runs.saved.single.calibrationFactor, 200);
  });

  testWidgets('calibrates on save, and can be undone', (tester) async {
    final device = _FakeDevice();
    final runs = await _open(tester, device);
    await _tap(tester, _checkbox);
    expect(device.writes, 0);
    expect(find.textContaining('Große Abweichung'), findsNothing);

    await _tap(tester, find.text('Speichern'));
    expect(device.factor, 190);
    expect(runs.saved.single.calibrationFactor, 190);
    expect(find.byType(SessionScreen), findsNothing);

    await _tap(tester, find.text('Kalibrierung rückgängig'));
    expect(device.factor, 200);
    expect(runs.factors, {runs.saved.single.id: 200});
    expect(find.textContaining('wiederhergestellt'), findsOneWidget);
  });

  testWidgets('warns about a big change', (tester) async {
    await _open(tester, _FakeDevice(), ticks: 141);
    expect(find.textContaining('Große Abweichung'), findsNothing);
    await _tap(tester, _checkbox);
    expect(find.textContaining('200 → 141'), findsOneWidget);
  });

  testWidgets('is only there for 500 ml and forgets the check',
      (tester) async {
    await _open(tester, _FakeDevice());
    await _tap(tester, _checkbox);
    await _tap(tester, find.text('Kölsch'));
    expect(_checkbox, findsNothing);
    await _tap(tester, find.widgetWithText(ChoiceChip, formatSize(500)));
    expect(_isChecked(tester), isFalse);
  });

  testWidgets('is locked if the ticks are no use', (tester) async {
    for (final ticks in [99, 300]) {
      await _open(tester, _FakeDevice(), ticks: ticks);
      expect(tester.widget<CheckboxListTile>(_checkbox).onChanged, isNull);
      expect(find.textContaining('Nicht möglich'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('is not there without a device that can do it', (tester) async {
    await _open(tester, null);
    expect(_checkbox, findsNothing);
  });

  testWidgets('saves the run even if the device refuses or fails',
      (tester) async {
    for (final device in [
      _FakeDevice()..isMeasuring = true,
      _FakeDevice()..isFlashBroken = true,
    ]) {
      final runs = await _open(tester, device);
      await _tap(tester, _checkbox);
      await _tap(tester, find.text('Speichern'));
      expect(runs.saved.single.calibrationFactor, 190);
      expect(find.textContaining('nicht kalibriert'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
