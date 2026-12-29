import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/debug_measurement_screen.dart';
import 'package:project_camel/screens/home_screen.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/screens/trichtern_screen.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/debug_mode_provider.dart';
import 'package:project_camel/services/session_state_provider.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
import 'package:project_camel/services/trichter_scanner_service.dart';
import 'package:project_camel/theme/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoSync implements AutoSyncController {
  @override
  void triggerSync() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeConnection extends TrichterConnectionService {
  @override
  TrichterConnectionState build() => const TrichterConnectionState();
}

class _FakeScanner extends TrichterScannerService {
  @override
  TrichterScanState build() => TrichterScanState();
}

class _FakeData extends TrichterDataHandler {
  @override
  TrichterDataState build() => TrichterDataState();

  void finishRun() => state = state.copyWith(
      rawTicks: [0, 4000],
      msValues: [0, 4000],
      volumeCalibrationFactor: 180,
      lastDurationMS: 4000,
      isSessionFinished: true);
}

/// The debug view goes the same way as the save form, but needs no database.
class _DebugModeOn extends DebugModeNotifier {
  @override
  bool build() => true;
}

/// The save form without loading users and events.
class _FakeRunForm extends SessionStateNotifier {
  @override
  Future<void> init(
          {required int volumeML,
          String? userID,
          String? eventID,
          String? groupID}) async =>
      state = state.copyWith(selectedVolumeML: volumeML);
}

/// Opens [tab] in debug mode and finishes a run there.
Future<ProviderContainer> _finishRun(WidgetTester tester, String tab) async {
  // The wide test font doesn't fit the save form at phone width.
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // Location services are off; without an answer the form would wait forever.
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (call) async => false);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(overrides: [
    trichterConnectionProvider.overrideWith(_FakeConnection.new),
    trichterScanProvider.overrideWith(_FakeScanner.new),
    trichterDataHandlerProvider.overrideWith(_FakeData.new),
    debugModeProvider.overrideWith(_DebugModeOn.new),
    sessionStateProvider.overrideWith(_FakeRunForm.new),
    groupsProvider.overrideWith((ref) => Stream.value([])),
    isInNoGroupProvider.overrideWith((ref) => Stream.value(false)),
    sharedPreferencesProvider.overrideWithValue(prefs),
    leaderboardUsersProvider.overrideWith((ref) => Stream.value([])),
    allEventsProvider.overrideWith((ref) => Stream.value([])),
    leaderboardSessionsProvider
        .overrideWith((ref, filters) => Stream.value([])),
    leaderboardAggregateProvider.overrideWith((ref, key) => Stream.value([])),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: HomeScreen(autoSyncController: _NoSync())),
  ));
  await tester.tap(find.descendant(
      of: find.byType(NavigationBar), matching: find.text(tab)));
  await tester.pumpAndSettle();

  (container.read(trichterDataHandlerProvider.notifier) as _FakeData)
      .finishRun();
  await tester.pumpAndSettle();
  return container;
}

void main() {
  for (final tab in ['Trichtern', 'Leaderboard']) {
    testWidgets('a run that finishes on the $tab tab opens its result',
        (tester) async {
      await _finishRun(tester, tab);
      expect(find.byType(DebugMeasurementScreen), findsOneWidget);
    });
  }

  testWidgets('a debug measurement can be saved like a new run',
      (tester) async {
    final container = await _finishRun(tester, 'Trichtern');
    await tester.tap(find.text('Als Session speichern'));
    await tester.pumpAndSettle();

    expect(find.byType(DebugMeasurementScreen, skipOffstage: false),
        findsNothing);
    final form = tester.widget<SessionScreen>(find.byType(SessionScreen));
    expect(form.session, isNull);
    expect(form.durationMS, 4000);
    expect(form.allValues, [0, 4000]);
    expect(form.calibrationFactor, 180);
    expect(form.calculatedVolumeML, calculateVolumeML(2, 180));

    // The device may only start the next run once the form is closed.
    expect(container.read(trichterDataHandlerProvider).isSessionFinished,
        isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(SessionScreen), findsNothing);
    expect(container.read(trichterDataHandlerProvider).isSessionFinished,
        isFalse);
  });

  testWidgets('leaving the debug view discards the measurement',
      (tester) async {
    final container = await _finishRun(tester, 'Trichtern');
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(DebugMeasurementScreen), findsNothing);
    expect(find.byType(SessionScreen), findsNothing);
    expect(container.read(trichterDataHandlerProvider).isSessionFinished,
        isFalse);
  });
}
