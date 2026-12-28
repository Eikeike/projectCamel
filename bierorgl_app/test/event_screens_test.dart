import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/main.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
import 'package:project_camel/services/trichter_scanner_service.dart';
import 'package:project_camel/theme/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoSync implements AutoSyncController {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LoggedIn extends AuthController {
  @override
  AuthState build() => const AuthState(isLoading: false, userId: 'u1');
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
}

/// The pixels of the screen from the top down to [height].
Future<Uint8List> _pixelsAbove(WidgetTester tester, double height) async {
  final screen = tester
      .renderObject<RenderRepaintBoundary>(find.byKey(const Key('screen')));
  return (await tester.runAsync(() async {
    final image = await screen.toImage();
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    final end = image.width * height.floor() * 4;
    image.dispose();
    return bytes.sublist(0, end);
  }))!;
}

/// The real app with its theme, on the Events tab.
Future<void> _openEvents(WidgetTester tester, ThemeMode mode) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'theme_mode': mode.toString()});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(RepaintBoundary(
    key: const Key('screen'),
    child: ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        autoSyncControllerProvider.overrideWithValue(_NoSync()),
        authControllerProvider.overrideWith(_LoggedIn.new),
        trichterConnectionProvider.overrideWith(_FakeConnection.new),
        trichterScanProvider.overrideWith(_FakeScanner.new),
        trichterDataHandlerProvider.overrideWith(_FakeData.new),
        usersProvider.overrideWith((ref) => Stream.value([])),
        sessionsByEventIDProvider.overrideWith((ref, id) => Stream.value([])),
        allEventsProvider.overrideWith((ref) => Stream.value([
              for (var i = 0; i < 20; i++)
                Event(
                  id: '$i',
                  name: 'Event $i',
                  dateFrom: DateTime(2026, 1, 20 - i),
                ),
            ])),
      ],
      child: const MyApp(),
    ),
  ));
  await tester.pump();
  await tester.tap(find.descendant(
      of: find.byType(NavigationBar), matching: find.text('Events')));
  await tester.pumpAndSettle();
}

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('scrolling the events changes nothing above the list ($mode)',
        (tester) async {
      await _openEvents(tester, mode);
      final list = find.ancestor(
          of: find.text('Event 0'), matching: find.byType(ListView));
      final listTop = tester.getTopLeft(list).dy;
      final before = await _pixelsAbove(tester, listTop);

      // Half of the first tile is now above the edge of the list.
      await tester.drag(list, const Offset(0, -60));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(find.text('Event 0')).dy, lessThan(listTop));
      expect(await _pixelsAbove(tester, listTop), before);
    });

    testWidgets('the bar of an event keeps its color while scrolled ($mode)',
        (tester) async {
      await _openEvents(tester, mode);
      await tester.tap(find.text('Event 0'));
      await tester.pumpAndSettle();
      final barHeight = tester.getSize(find.byType(AppBar)).height;
      final before = await _pixelsAbove(tester, barHeight);

      final titleTop = tester.getTopLeft(find.text('Veranstaltungsort')).dy;
      await tester.drag(
          find.byType(CustomScrollView), const Offset(0, -100));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(find.text('Veranstaltungsort')).dy,
          lessThan(titleTop));
      expect(await _pixelsAbove(tester, barHeight), before);
    });
  }
}
