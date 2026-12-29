import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/services/event_recap_service.dart';
import 'package:project_camel/widgets/event_poster.dart';

var _nextId = 0;

Session _run(String user, int durationMS, {int size = 500}) => Session(
      id: 'r${_nextId++}',
      userID: user,
      userDisplayName: user,
      durationMS: durationMS,
      volumeML: size,
      startedAt: DateTime(2026, 6, 19, 22),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Else every letter is a square, much wider than on the poster.
    await (FontLoader('Anton')
          ..addFont(rootBundle.load('assets/fonts/Anton-Regular.ttf')))
        .load();
  });

  /// A layout that is too large fails the test.
  Future<void> show(WidgetTester tester, List<Session> runs,
      {Event event = const Event(id: 'e', name: 'Kirmes'),
      DateTime? now,
      MediaQueryData media = const MediaQueryData()}) async {
    tester.view.physicalSize = EventPoster.size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: media,
        child: EventPoster(
          event: event,
          showLocation: true,
          recap: EventRecapService.calculate(
            event: event,
            runs: runs,
            earlierRuns: const [],
            now: now ?? DateTime(2026, 12, 1),
          ),
        ),
      ),
    ));
  }

  testWidgets('names the podiums and the lineup', (tester) async {
    await show(tester, [
      _run('lena', 3000), _run('Jonas (Gast)', 4000), _run('mo', 5000),
      _run('mo', 2000, size: 330),
      _run('paul', 6000), _run('Anna (Gast)', 7000),
    ]);
    for (final text in [
      'KIRMES', 'LENA', 'JONAS', '3.00 s', '2.00 s', '0.5 L', '0.33 L',
      'PAUL · ANNA', //
    ]) {
      expect(find.text(keepUnits(text)), findsOneWidget, reason: text);
    }
    expect(find.text('MO'), findsNWidgets(2));
    expect(find.text(keepUnits('2.8 L  |  6 TRICHTERUNGEN  |  5 PERSONEN')),
        findsOneWidget);
    expect(find.text('ZWISCHENSTAND'), findsNothing);
  });

  testWidgets('says that the event is still going', (tester) async {
    await show(tester, [_run('lena', 3000)], now: DateTime(2026, 6, 19, 23));
    expect(find.text('ZWISCHENSTAND'), findsOneWidget);
    expect(find.text(keepUnits('0.5 L  |  1 TRICHTERUNG  |  1 PERSON')),
        findsOneWidget);
  });

  testWidgets('has room for everything at once', (tester) async {
    await show(
      tester,
      [
        for (var i = 0; i < 120; i++) _run('person_$i', 9000 + i),
        for (var i = 0; i < 3; i++) _run('$i' * 150, 3000, size: 330),
      ],
      event: Event(
        id: 'e',
        name: 'Sommerfest der Feuerwehr ' * 8,
        dateFrom: DateTime(2026, 6, 19, 12),
        dateTo: DateTime(2026, 6, 21, 12),
        latitude: -53.55,
        longitude: -119.99,
      ),
      now: DateTime(2026, 6, 20),
    );
    expect(find.textContaining(RegExp(r'\+ \d+ WEITERE$')), findsOneWidget);
  });

  testWidgets('looks the same with large and bold text', (tester) async {
    final runs = [_run('lena', 3000), _run('mo', 4000)];
    await show(tester, runs);
    final normal = tester.getRect(find.text('LENA'));
    await show(tester, runs,
        media: const MediaQueryData(
            textScaler: TextScaler.linear(3), boldText: true));
    expect(tester.getRect(find.text('LENA')), normal);
  });

  group('lineup', () {
    /// Every letter is half as wide as the font is high.
    ({double fontSize, List<String> lines}) layOut(
            List<String> names, double width, double height) =>
        layOutLineup(names,
            area: Size(width, height),
            lineHeight: 1,
            widthOf: (text) => text.length / 2);

    test('uses the largest font if there is space', () {
      final (:fontSize, :lines) = layOut(['ab', 'cd'], 300, 100);
      expect(fontSize, 17);
      expect(lines, ['ab · cd']);
    });

    test('makes it smaller for many names, all of them stay', () {
      final names = [for (var i = 10; i < 60; i++) 'name$i'];
      final (:fontSize, :lines) = layOut(names, 300, 100);
      expect(fontSize, inInclusiveRange(9, 16.5));
      expect(lines.length * fontSize, lessThanOrEqualTo(100));
      expect(lines.join(' · ').split(' · '), names);
      for (final line in lines) {
        expect(line.length / 2 * fontSize, lessThanOrEqualTo(300));
        expect(line, isNot(anyOf(startsWith(' '), endsWith(' '))));
      }
    });

    test('has lines of similar length', () {
      final names = [for (var i = 0; i < 11; i++) 'abcd'];
      final lines = layOut(names, 300, 40).lines;
      expect(lines, hasLength(2));
      expect(lines.last.length, greaterThan(lines.first.length * 0.7));
    });

    test('counts who does not fit', () {
      final names = [for (var i = 100; i < 300; i++) 'name$i'];
      final (:fontSize, :lines) = layOut(names, 300, 30);
      expect(fontSize, 9);
      final shown = lines.join(' · ').split(' · ');
      expect(shown.last, '+ ${200 - (shown.length - 1)} WEITERE');
      expect(shown.take(shown.length - 1), names.take(shown.length - 1));
    });

    test('a very long name has its own line', () {
      expect(layOut(['ab', 'x' * 150, 'cd'], 300, 100).lines,
          ['ab', 'x' * 150, 'cd']);
    });
  });
}
