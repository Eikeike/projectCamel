import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/main.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_icon.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/event_repository.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/screens/event_detail_screen.dart';
import 'package:project_camel/screens/event_edit_screen.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/invite_link.dart';
import 'package:project_camel/services/session_state_provider.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
import 'package:project_camel/services/trichter_scanner_service.dart';
import 'package:project_camel/theme/success_colors.dart';
import 'package:project_camel/theme/theme_provider.dart';
import 'package:project_camel/widgets/event_avatar.dart';
import 'package:project_camel/widgets/event_icon_picker.dart';
import 'package:project_camel/widgets/event_poster.dart';
import 'package:project_camel/widgets/event_recap/funnel_painter.dart';
import 'package:project_camel/widgets/event_recap/own_recap_card.dart';
import 'package:project_camel/widgets/event_recap/recap_awards.dart';
import 'package:project_camel/widgets/event_recap/recap_numbers.dart';
import 'package:project_camel/widgets/event_recap/recap_podium.dart';
import 'package:project_camel/widgets/event_recap/recap_race.dart';
import 'package:project_camel/widgets/event_recap/recap_timeline.dart';
import 'package:project_camel/widgets/leaderboard/podium_widget.dart';
import 'package:project_camel/widgets/selection_list.dart';
import 'package:project_camel/widgets/session_list_tile.dart';
import 'package:project_camel/widgets/user_avatar.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_service_test.dart' show localSession;

class _NoSync implements AutoSyncController {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LoggedIn extends AuthController {
  _LoggedIn({this.isAdmin = false});

  final bool isAdmin;

  @override
  AuthState build() =>
      AuthState(isLoading: false, userId: 'u1', isAdmin: isAdmin);
}

/// Events in memory. Announces changes like the real repository, so the real
/// providers can watch it.
class _Events implements EventRepository {
  final rows = <String, Event>{};
  late StreamController<DbTopic> bus;

  void put(Event event) {
    rows[event.id] = event;
    bus.add(DbTopic.events);
  }

  void remove(String id) {
    rows.remove(id);
    bus.add(DbTopic.events);
  }

  @override
  Future<List<Event>> getAllEvents({String? groupID}) async =>
      rows.values.toList();

  @override
  Future<Event?> getEventById(String id) async => rows[id];

  @override
  Future<List<EventStats>> getTopEventsByUser(String userId,
          {int limit = 3}) async =>
      [
        for (final event in rows.values.take(limit))
          EventStats(
              eventId: event.id,
              eventName: event.name,
              sessionCount: 2,
              totalVolumeML: 1000),
      ];

  @override
  Future<void> saveEventForSync(Event event) async => put(event);

  @override
  Future<void> markEventAsDeleted(String eventID) async => remove(eventID);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The same runs for every event and user.
class _Runs implements SessionRepository {
  _Runs(this.runs, this.earlierRuns);

  final List<Session> runs;
  final List<Session> earlierRuns;

  /// Makes the recap fail.
  bool isBroken = false;

  /// How often a recap was calculated.
  int recaps = 0;

  @override
  Future<List<Session>> getEventRunsWithValues(String eventID) async {
    recaps++;
    return isBroken ? throw StateError('broken') : runs;
  }

  @override
  Future<List<Session>> getRunsBefore(DateTime time,
          {required Set<String> userIDs, String? groupID}) async =>
      earlierRuns;

  @override
  Future<Map<String, DateTime>> getLastRunPerEvent() async => const {};

  @override
  Future<List<Session>> getSessionsByEventID(String eventID) async => runs;

  @override
  Future<List<Session>> getSessionsByUserID(String userID) async => runs;

  @override
  Future<Session?> getSessionById(String id) async =>
      runs.firstWhere((run) => run.id == id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The form of [SessionScreen], without loading users and events.
class _FakeRunForm extends SessionStateNotifier {
  @override
  Future<void> init(
      {required int volumeML,
      String? groupID,
      String? userID,
      String? eventID}) async {
    state = SessionState(groupID: groupID);
  }
}

class _Database implements DatabaseHelper {
  _Database(this.pending);

  final int pending;

  @override
  Future<int> countPending() async => pending;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

/// Keeps what would be shared.
class _Share implements SharePlus {
  final shared = <ShareParams>[];
  bool isBroken = false;

  @override
  Future<ShareResult> share(ShareParams params) async {
    if (isBroken) throw PlatformException(code: 'broken');
    shared.add(params);
    return const ShareResult('', ShareResultStatus.success);
  }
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

/// The real app with its theme, on the tab called [tab].
Future<_Events> _openApp(
  WidgetTester tester, {
  required List<Event> events,
  List<Session> runs = const [],
  List<Session> earlierRuns = const [],
  bool isRecapBroken = false,
  bool isAdmin = false,
  List<AppGroup> groups = const [],
  int pending = 0,
  SharePlus? share,
  ThemeMode mode = ThemeMode.light,
  String tab = 'Events',
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'theme_mode': mode.toString()});
  final prefs = await SharedPreferences.getInstance();
  final repo = _Events();
  for (final event in events) {
    repo.rows[event.id] = event;
  }

  await tester.pumpWidget(RepaintBoundary(
    key: const Key('screen'),
    child: ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        autoSyncControllerProvider.overrideWithValue(_NoSync()),
        authControllerProvider.overrideWith(() => _LoggedIn(isAdmin: isAdmin)),
        trichterConnectionProvider.overrideWith(_FakeConnection.new),
        trichterScanProvider.overrideWith(_FakeScanner.new),
        trichterDataHandlerProvider.overrideWith(_FakeData.new),
        groupsProvider.overrideWith((ref) => Stream.value(groups)),
        isInNoGroupProvider.overrideWith((ref) => Stream.value(false)),
        appLinksProvider.overrideWithValue(const Stream.empty()),
        databaseHelperProvider.overrideWithValue(_Database(pending)),
        leaderboardUsersProvider.overrideWith((ref) => Stream.value([])),
        if (share != null) shareProvider.overrideWithValue(share),
        userByIdProvider.overrideWith(
            (ref, id) => Stream.value(User(id: id, username: 'tim'))),
        sessionRepositoryProvider.overrideWithValue(
            _Runs(runs, earlierRuns)..isBroken = isRecapBroken),
        sessionStateProvider.overrideWith(_FakeRunForm.new),
        eventRepositoryProvider.overrideWith(
            (ref) => repo..bus = ref.watch(dbChangeBusProvider)),
      ],
      child: const MyApp(),
    ),
  ));
  await tester.pump();
  await tester.tap(find.descendant(
      of: find.byType(NavigationBar), matching: find.text(tab)));
  await tester.pumpAndSettle();
  return repo;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  // After entering text, the form first scrolls to the cursor.
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

final _nameField = find.widgetWithText(TextField, 'Event Name');
final _pencil = find.byTooltip('Bearbeiten');

/// Created by the logged-in user.
final _kirmes = Event(
  id: 'e1',
  name: 'Kirmes',
  description: 'Hinter dem Autoscooter',
  dateFrom: DateTime(2026, 6, 19, 12),
  dateTo: DateTime(2026, 6, 21, 12),
  latitude: 53.5,
  longitude: 10,
  createdBy: 'u1',
);

/// A run at the Kirmes, on Friday unless [day] says otherwise.
Session _run(String user, int durationMS,
        {int day = 19,
        int hour = 22,
        int minute = 0,
        int size = 500,
        String? values}) =>
    Session(
      id: '$user-$durationMS-$day-$hour-$minute',
      name: 'Lauf',
      volumeML: size,
      startedAt: DateTime(2026, 6, day, hour, minute),
      userID: user,
      userDisplayName: 'name-$user',
      durationMS: durationMS,
      valuesJSON: values,
    );

void main() {
  group('colors', () {
    final events = [
      for (var i = 0; i < 20; i++)
        Event(
          id: '$i',
          name: 'Event $i',
          dateFrom: DateTime(2026, 1, 20 - i),
          latitude: 53.5,
          longitude: 10,
        ),
    ];

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('scrolling the events changes nothing above the list ($mode)',
          (tester) async {
        await _openApp(tester, events: events, mode: mode);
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
        await _openApp(tester,
            events: events,
            runs: [for (var i = 0; i < 20; i++) localSession('r$i')],
            mode: mode);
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
  });

  group('icons', () {
    final now = DateTime.now();
    final active = Event(
        id: 'now', name: 'Läuft', icon: EventIcon.camping, dateFrom: now);
    final over = Event(
        id: 'over', name: 'Vorbei', dateFrom: DateTime(2026, 1, 1));

    for (final (mode, colors) in [
      (ThemeMode.light, SuccessColors.light),
      (ThemeMode.dark, SuccessColors.dark),
    ]) {
      testWidgets('an active event has a green ring ($mode)', (tester) async {
        await _openApp(tester, events: [active, over], mode: mode);
        Finder avatar(String name) => find.descendant(
            of: find.widgetWithText(ListTile, name),
            matching: find.byType(EventAvatar));
        BoxBorder? ring(String name) => (tester
                .widget<DecoratedBox>(find
                    .descendant(
                        of: avatar(name), matching: find.byType(DecoratedBox))
                    .first)
                .decoration as BoxDecoration)
            .border;

        expect(ring('Läuft'), Border.all(color: colors.success, width: 3));
        expect(ring('Vorbei'), isNull);
        expect(tester.getSize(avatar('Läuft')), const Size.square(40));
        expect(tester.getSize(avatar('Vorbei')), const Size.square(40));
        expect(tester.getTopLeft(avatar('Läuft')).dx,
            tester.getTopLeft(avatar('Vorbei')).dx);
        expect(
            find.descendant(
                of: avatar('Läuft'),
                matching: find.byIcon(EventIcon.camping.data)),
            findsOneWidget);

        // Not only the color says it.
        final semantics = tester.ensureSemantics();
        expect(find.bySemanticsLabel(RegExp('aktiv[^]*Läuft')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('aktiv')), findsOneWidget);
        semantics.dispose();
      });
    }

    testWidgets('are where the avatar of a run is, in the same size',
        (tester) async {
      await _openApp(tester, events: [over], runs: [_run('u1', 3500)]);

      // Relative to the row it is in.
      (Rect, double) place(Type tile, Type avatar, String title) {
        final row = tester.getRect(find.byType(tile));
        final circle = tester.getRect(find.descendant(
            of: find.byType(tile), matching: find.byType(avatar)));
        final text = tester.getRect(find.descendant(
            of: find.byType(tile), matching: find.text(title)));
        expect(circle.center.dy, closeTo(row.center.dy, 0.5));
        return (
          Rect.fromLTWH(circle.left - row.left, 0, circle.width, circle.height),
          text.left - circle.right,
        );
      }

      final event = place(ListTile, EventAvatar, 'Vorbei');
      await _tap(tester, find.text('Vorbei'));
      await tester.scrollUntilVisible(find.byType(SessionListTile), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle(); // the end of the list is stretched
      expect(event, place(SessionListTile, UserAvatar, 'Lauf'));
    });

    testWidgets('are chosen in the form, at first a beer', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (call) async => false);
      EventIcon selected() => tester
          .widget<EventIconPicker>(find.byType(EventIconPicker))
          .selected;
      final repo = await _openApp(tester, events: []);
      await _tap(tester, find.byType(FloatingActionButton));
      expect(selected(), EventIcon.bar);
      for (final icon in EventIcon.values) {
        expect(find.text(icon.label), findsOneWidget);
      }
      // Four in a row.
      double top(EventIcon icon) => tester.getTopLeft(find.byIcon(icon.data)).dy;
      expect(top(EventIcon.music), top(EventIcon.bar));
      expect(top(EventIcon.bbq), greaterThan(top(EventIcon.bar)));

      await tester.enterText(_nameField, 'Hurricane');
      await _tap(tester, find.text('Festival & Konzert'));
      expect(selected(), EventIcon.music);
      final semantics = tester.ensureSemantics();
      expect(
          tester.getSemantics(find.text('Festival & Konzert')),
          isSemantics(isSelected: true, isButton: true));
      expect(tester.getSemantics(find.text('Kneipe')),
          isSemantics(isSelected: false, isButton: true));
      semantics.dispose();
      await _tap(tester, find.text('Event erstellen'));
      expect(repo.rows.values.single.icon, EventIcon.music);

      // Editing starts with it, and can change it.
      await _tap(tester, find.text('Hurricane'));
      await _tap(tester, _pencil);
      expect(selected(), EventIcon.music);
      await _tap(tester, find.text('Camping'));
      await _tap(tester, find.text('Speichern'));
      expect(repo.rows.values.single.icon, EventIcon.camping);
    });

    testWidgets('have room for large text', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: EventIconPicker(selected: EventIcon.bar, onChanged: (_) {}),
          ),
        ),
      ));
      expect(find.byIcon(EventIcon.camping.data), findsOneWidget);
    });
  });

  group('details', () {
    testWidgets('show the event and its runs, a tap opens the run',
        (tester) async {
      await _openApp(tester,
          events: [_kirmes], runs: [localSession('r', name: 'Der Erste')]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.text('Kirmes'), findsOneWidget);
      expect(find.text('19.06.2026 – 21.06.2026'), findsOneWidget);
      expect(find.text('Hinter dem Autoscooter'), findsOneWidget);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      // The wide test font doesn't fit the run's screen at phone width.
      tester.view.physicalSize = const Size(1000, 1600);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Der Erste'));
      expect(find.byType(SessionScreen), findsOneWidget);
    });

    testWidgets('without a place, dates and runs', (tester) async {
      await _openApp(tester, events: [const Event(id: 'e', name: 'Leer')]);
      await _tap(tester, find.text('Leer'));

      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.byType(FlutterMap), findsNothing);
      expect(find.text('Veranstaltungsort'), findsNothing);
      expect(find.text('Noch keine Trichterungen'), findsOneWidget);
    });

    testWidgets('open from the profile', (tester) async {
      await _openApp(tester, events: [_kirmes], tab: 'Profil');
      await _tap(tester, find.text('Kirmes'));
      expect(find.byType(EventDetailScreen), findsOneWidget);

      await _tap(tester, _pencil);
      await _tap(tester, find.text('Löschen'));
      await _tap(tester, find.text('Löschen').last);

      expect(find.byType(EventDetailScreen), findsNothing);
      expect(find.text('Meistgetrichtert'), findsOneWidget);
    });

    testWidgets('follow synced changes', (tester) async {
      final repo = await _openApp(tester, events: [_kirmes]);
      await _tap(tester, find.text('Kirmes'));

      repo.put(const Event(
          id: 'e1', name: 'Dorffest', latitude: 48.1, longitude: 11.5));
      await tester.pumpAndSettle();

      expect(find.text('Dorffest'), findsOneWidget);
      expect(find.text('Kirmes'), findsNothing);
      final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
      expect(camera.center, const LatLng(48.1, 11.5));
      expect(_pencil, findsNothing); // no longer the creator

      repo.remove('e1');
      await tester.pumpAndSettle();
      expect(find.text('Dieses Event gibt es nicht mehr'), findsOneWidget);
    });

    for (final (who, createdBy, isAdmin, visible) in [
      ('the creator', 'u1', false, true),
      ('someone else', 'u2', false, false),
      ('anyone, if the creator is unknown', null, false, false),
      ('an admin', 'u2', true, true),
    ]) {
      testWidgets('the pencil is ${visible ? 'shown to' : 'hidden from'} $who',
          (tester) async {
        await _openApp(tester,
            events: [Event(id: 'e', name: 'Fest', createdBy: createdBy)],
            isAdmin: isAdmin);
        await _tap(tester, find.text('Fest'));

        expect(find.byType(EventDetailScreen), findsOneWidget);
        expect(_pencil, visible ? findsOneWidget : findsNothing);
      });
    }
  });

  group('recap', () {
    Finder inside(Type section, String text) =>
        find.descendant(
            of: find.byType(section), matching: find.text(keepUnits(text)));

    /// The label of the selected chip, with a normal space.
    String chosenSize(WidgetTester tester) => tester
        .widgetList<ChoiceChip>(find.descendant(
            of: find.byType(RecapPodium), matching: find.byType(ChoiceChip)))
        .where((chip) => chip.selected)
        .map((chip) => (chip.label as Text).data!)
        .single
        .replaceAll(unitSpace, ' ');

    testWidgets('of a finished event', (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        _run('u1', 3500), _run('u1', 4000), _run('u2', 3000),
        _run('u3', 5000), _run('u4', 6000),
        _run('u1', 2000, size: 330),
      ], earlierRuns: [
        _run('u1', 3900, day: 1),
      ]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.text('Zwischenstand'), findsNothing);
      expect(inside(RecapNumbers, '2.8 L'), findsOneWidget);
      expect(inside(RecapNumbers, '6'), findsOneWidget);
      expect(inside(RecapNumbers, '4'), findsOneWidget);
      expect(find.textContaining(keepUnits('2.8 L in 24 s reiner Trichterzeit')),
          findsOneWidget);

      // Two sizes: the one drunk most often is chosen.
      expect(find.text('Podium'), findsOneWidget);
      expect(chosenSize(tester), '0.5 L');
      final podium = tester.widget<PodiumSession>(find.byType(PodiumSession));
      expect(podium.entries.map((r) => r.userID), ['u2', 'u1', 'u3']);

      expect(find.text('Dein Abend'), findsOneWidget);
      expect(inside(OwnRecapCard, '3'), findsOneWidget);
      expect(inside(OwnRecapCard, '1.3 L'), findsOneWidget);
      expect(inside(OwnRecapCard, '3.50 s'), findsOneWidget);
      expect(find.text(keepUnits('Platz 2 von 4 (0.5 L)')), findsOneWidget);
      expect(
          find.text(keepUnits('Neue persönliche Bestzeit (0.5 L): '
              '3.50 s, vorher 3.90 s')),
          findsOneWidget);
    });

    testWidgets('has a podium and a race for every standard size',
        (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        _run('u1', 3000), _run('u2', 4000), _run('u3', 5000),
        _run('u4', 2000, size: 330, values: '[1000,2000]'),
        _run('u2', 2500, size: 330, values: '[1000,2500]'),
        _run('u5', 1500, size: 200),
        // Both would be called "0.25 L".
        _run('u6', 1400, size: 250), _run('u7', 1300, size: 251),
      ]);
      await _tap(tester, find.text('Kirmes'));
      List<String?> podium() => [
            for (final run in tester
                .widget<PodiumSession>(find.byType(PodiumSession))
                .entries)
              run.userID
          ];
      Finder chip(String label) =>
          find.widgetWithText(ChoiceChip, keepUnits(label));

      expect(find.byType(ChoiceChip), findsNWidgets(3));
      expect(podium(), ['u1', 'u2', 'u3']);
      expect(find.byType(RecapRace), findsNothing);

      await _tap(tester, chip('0.33 L'));
      expect(chosenSize(tester), '0.33 L');
      expect(podium(), ['u4', 'u2']);
      expect(find.byType(RecapRace), findsOneWidget);

      await _tap(tester, chip('Kölsch'));
      expect(podium(), ['u5']);
      expect(find.byType(RecapRace), findsNothing);
      // The rest of the page still goes by the main size.
      expect(find.text(keepUnits('Platz 1 von 3 (0.5 L)')), findsOneWidget);
    });

    testWidgets('names the size if there is only one', (tester) async {
      await _openApp(tester, events: [_kirmes], runs: [_run('u1', 3000)]);
      await _tap(tester, find.text('Kirmes'));
      expect(find.text(keepUnits('Podium (0.5 L)')), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('opens a run from the podium', (tester) async {
      // The forms ask for the current position; location services are off.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (call) async => false);
      final runs = [_run('u1', 3000), _run('u2', 4000), _run('u3', 5000)];
      await _openApp(tester, events: [_kirmes], runs: runs);
      await _tap(tester, find.text('Kirmes'));
      // The wide test font doesn't fit the run's screen at phone width.
      tester.view.physicalSize = const Size(1000, 1600);
      await tester.pumpAndSettle();

      // Anywhere on a step: the name, and the block below.
      for (final (target, run) in [
        (inside(PodiumSession, 'name-u2'), runs[1]),
        (
          find.descendant(
              of: find.byType(PodiumSession),
              matching: find.byIcon(Icons.emoji_events_outlined)),
          runs[0]
        ),
      ]) {
        // The tap effect lies on top of what is tapped.
        await tester.tapAt(tester.getCenter(target));
        await tester.pumpAndSettle();
        expect(
            tester.widget<SessionScreen>(find.byType(SessionScreen)).session!.id,
            run.id);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('a podium step is one button for screen readers',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _openApp(tester, events: [_kirmes], runs: [_run('u2', 4000)]);
      await _tap(tester, find.text('Kirmes'));
      final step = tester.getSemantics(inside(PodiumSession, 'name-u2'));
      expect(step.label, contains(formatSeconds(4000)));
      expect(step, isSemantics(isButton: true, hasTapAction: true));
      semantics.dispose();
    });

    testWidgets('of several days, without an own run', (tester) async {
      await _openApp(tester,
          events: [_kirmes], runs: [_run('u2', 3000), _run('u3', 3000, day: 20)]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.byType(RecapPodium), findsOneWidget);
      expect(find.byType(OwnRecapCard), findsNothing);
    });

    testWidgets('calls several days an event, not an evening', (tester) async {
      await _openApp(tester,
          events: [_kirmes], runs: [_run('u1', 3000), _run('u1', 3000, day: 20)]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.text('Dein Event'), findsOneWidget);
      // The only one: no place worth mentioning.
      expect(find.textContaining('Platz 1'), findsNothing);
    });

    testWidgets('only of runs by deleted accounts', (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        for (var i = 0; i < 6; i++) localSession('r$i', userID: null),
      ]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.byType(RecapNumbers), findsOneWidget);
      expect(find.byType(RecapPodium), findsNothing);
    });

    testWidgets('of a running and an upcoming event', (tester) async {
      final now = DateTime.now();
      await _openApp(tester, events: [
        Event(
          id: 'now',
          name: 'Läuft',
          dateFrom: now.subtract(const Duration(days: 2)),
          dateTo: now.add(const Duration(days: 2)),
        ),
        Event(
          id: 'soon',
          name: 'Kommt',
          dateFrom: now.add(const Duration(days: 9)),
          latitude: 53.5,
          longitude: 10,
        ),
      ]);
      // Only the running one is marked as active.
      final avatars = tester.widgetList<EventAvatar>(find.byType(EventAvatar));
      expect(avatars.where((avatar) => avatar.isActive), hasLength(1));

      await _tap(tester, find.text('Läuft'));
      expect(find.text('Zwischenstand'), findsOneWidget);
      await _tap(tester, find.byType(BackButton));

      await _tap(tester, find.text('Kommt'));
      expect(find.text('Zwischenstand'), findsNothing);
      expect(find.byType(RecapNumbers), findsNothing);
      expect(find.byType(RecapPodium), findsNothing);
      expect(find.byType(OwnRecapCard), findsNothing);
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Noch keine Trichterungen'), findsOneWidget);
    });

    group('race', () {
      final runs = [
        _run('u1', 3000, values: '[1000,2000,3000]'),
        _run('u2', 4000, values: '[2000,4000]'),
        _run('u3', 5000), // no measurement, no funnel
      ];
      final start = find.text('Rennen starten');
      final again = find.text('Nochmal ansehen');

      Future<_Events> open(WidgetTester tester, List<Session> runs) async {
        final repo = await _openApp(tester, events: [_kirmes], runs: runs);
        await _tap(tester, find.text('Kirmes'));
        return repo;
      }

      testWidgets('runs in real time and ends with the podium times',
          (tester) async {
        await open(tester, runs);
        expect(inside(RecapRace, 'name-u3'), findsNothing);
        expect(inside(RecapRace, '0.00 s'), findsNWidgets(2));

        for (final button in [start, again]) {
          await tester.ensureVisible(button);
          await tester.pump();
          await tester.tap(button);
          await tester.pump();
          expect(inside(RecapRace, '0.00 s'), findsNWidgets(2));
          expect(inside(RecapRace, '1.'), findsNothing);

          await tester.pump(const Duration(milliseconds: 2900));
          expect(inside(RecapRace, '2.90 s'), findsNWidgets(2));
          expect(inside(RecapRace, '1.'), findsNothing);

          await tester.pump(const Duration(milliseconds: 200));
          expect(inside(RecapRace, '3.00 s'), findsOneWidget);
          expect(inside(RecapRace, '1.'), findsOneWidget);
          expect(inside(RecapRace, '3.10 s'), findsOneWidget);
          expect(inside(RecapRace, '2.'), findsNothing);

          await tester.pump(const Duration(milliseconds: 1000));
          await tester.pump();
          expect(inside(RecapRace, '2.'), findsOneWidget);
          for (final time in ['3.00 s', '4.00 s']) {
            expect(inside(RecapRace, time), findsOneWidget);
            expect(inside(PodiumSession, time), findsOneWidget);
          }
        }
      });

      testWidgets('empties every funnel along its measurement',
          (tester) async {
        await open(tester, runs);
        // From left to right: second, first.
        List<double> drunk() => [
              for (final paint in tester.widgetList<CustomPaint>(
                  find.descendant(
                      of: find.byType(RecapRace),
                      matching: find.byType(CustomPaint))))
                if (paint.painter case final FunnelPainter funnel)
                  funnel.drunk,
            ];
        expect(drunk(), [0, 0]);

        await tester.ensureVisible(start);
        await tester.pump();
        await tester.tap(start);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1500));
        expect(drunk(), [moreOrLessEquals(0.375), moreOrLessEquals(0.5)]);

        await tester.pump(const Duration(milliseconds: 1500));
        expect(drunk(), [moreOrLessEquals(0.75), 1]);

        await tester.pumpAndSettle();
        expect(drunk(), [1, 1]);
      });

      testWidgets('has every funnel below its podium step', (tester) async {
        for (final missing in [null, 'u1', 'u2', 'u3']) {
          await open(tester, [
            for (final (i, id) in ['u1', 'u2', 'u3'].indexed)
              _run(id, 3000 + i * 1000,
                  values: id == missing ? null : '[1000,2000]'),
          ]);
          for (final id in ['u1', 'u2', 'u3']) {
            final name = inside(RecapRace, 'name-$id');
            if (id == missing) {
              expect(name, findsNothing);
              continue;
            }
            expect(tester.getCenter(name).dx,
                tester.getCenter(inside(PodiumSession, 'name-$id')).dx,
                reason: '$id without $missing');
          }
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('goes on when something else changes', (tester) async {
        final repo = await open(tester, runs);
        await tester.ensureVisible(start);
        await tester.pump();
        await tester.tap(start);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 2000));

        repo.put(const Event(id: 'e1', name: 'Dorffest'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Dorffest'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 500));

        expect(inside(RecapRace, '2.50 s'), findsNWidgets(2));
        await tester.pumpAndSettle();
      });

      testWidgets('shows only the result without animations', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        await open(tester, runs);

        expect(start, findsNothing);
        expect(inside(RecapRace, '1.'), findsOneWidget);
        expect(inside(RecapRace, '4.00 s'), findsOneWidget);
      });

      testWidgets('needs two measurements', (tester) async {
        await open(tester, [runs.first, runs.last]);
        expect(find.byType(RecapPodium), findsOneWidget);
        expect(find.byType(RecapRace), findsNothing);
      });
    });

    testWidgets('has awards, the pause with a curve', (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        _run('u1', 3000), _run('u2', 4000), _run('u3', 5000),
        _run('u4', 9000),
        _run('u5', 6000, values: '[100,200,300,1500,1600,1700,1800]'),
      ]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.text('High- und Lowlights'), findsOneWidget);
      expect(find.text('Genießer des Abends'), findsOneWidget);
      expect(find.text(keepUnits('name-u4 ließ sich 9.00 s Zeit (0.5 L)')),
          findsOneWidget);
      expect(find.text(keepUnits('name-u5: 1.20 s Pause mitten im Trichter')),
          findsOneWidget);
      final curve = tester.widget<LineChart>(find.descendant(
          of: find.byType(RecapAwards), matching: find.byType(LineChart)));
      final pause =
          curve.data.rangeAnnotations.verticalRangeAnnotations.single;
      expect((pause.x1, pause.x2), (300, 1500));
    });

    testWidgets('has no awards and timeline with four runs', (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        for (var i = 1; i <= 4; i++) _run('u$i', 3000, hour: 18 + i),
      ]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.byType(RecapNumbers), findsOneWidget);
      expect(find.byType(RecapAwards), findsNothing);
      expect(find.byType(RecapTimeline), findsNothing);
    });

    Finder chart(String values) => find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == values);

    testWidgets('shows one evening by the hour', (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        _run('u1', 4000, hour: 22),
        _run('u2', 4000, hour: 23), _run('u3', 4000, hour: 23),
        _run('u2', 4000, hour: 23, minute: 30),
        _run('u1', 4000, day: 20, hour: 1),
      ]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.byType(ChoiceChip), findsNothing);
      expect(chart('22:00: 1, 23:00: 3, 00:00: 0, 01:00: 1'), findsOneWidget);
      expect(find.text('Primetime 23:00–24:00 Uhr'), findsOneWidget);
      expect(find.textContaining('langsamer'), findsNothing);
    });

    testWidgets('shows several days, and the hours of a chosen one',
        (tester) async {
      await _openApp(tester, events: [
        _kirmes
      ], runs: [
        _run('u1', 4000, hour: 20), _run('u2', 4000, hour: 21),
        // Saturday gets slower: from 4 to 5 seconds.
        for (var i = 0; i < 9; i++)
          _run('u${i % 3}', i < 6 ? 4000 : 5000, day: 20, hour: 13 + i),
      ]);
      await _tap(tester, find.text('Kirmes'));

      expect(find.byType(ChoiceChip), findsNWidgets(3));
      expect(chart('Fr 19.6.: 2, Sa 20.6.: 9'), findsOneWidget);
      expect(find.text('Stärkster Tag: Samstag'), findsOneWidget);
      expect(find.text('Dein Event'), findsOneWidget);

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Fr 19.6.'));
      expect(chart('20:00: 1, 21:00: 1'), findsOneWidget);
      expect(find.text('Primetime 20:00–21:00 Uhr'), findsOneWidget);
      expect(find.text('Stärkster Tag: Samstag'), findsNothing);

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Sa 20.6.'));
      expect(find.text(keepUnits('Gegen Ende 20 % langsamer')), findsOneWidget);

      await _tap(tester, find.widgetWithText(ChoiceChip, 'Gesamt'));
      expect(find.text('Stärkster Tag: Samstag'), findsOneWidget);
    });

    test('describes every award', () {
      final run = _run('u1', 4000, day: 20, hour: 4, minute: 37);
      final slower = _run('u1', 6000);
      String text(AwardType type, double value, [List<Session>? runs]) =>
          describeAward(RecapAward(type, runs ?? [run], value));
      List<Session> firsts(int count) =>
          [for (var i = 1; i <= count; i++) _run('u$i', 4000)];

      expect(text(AwardType.fireHose, 0.518),
          keepUnits('name-u1 mit 0.52 L/s in der Spitze'));
      expect(text(AwardType.improvement, 19.6),
          keepUnits('name-u1 war 20 % schneller als je zuvor: 4.00 s (0.5 L)'));
      expect(text(AwardType.improvement, 0.2), contains(keepUnits('knapp 1 %')));
      expect(text(AwardType.firstRun, 1),
          'Zum allerersten Mal getrichtert: name-u1');
      expect(text(AwardType.firstRun, 3, firsts(3)),
          'Zum allerersten Mal getrichtert: name-u1, name-u2 und name-u3');
      expect(text(AwardType.firstRun, 4, firsts(4)),
          '4 Leute haben zum allerersten Mal getrichtert');
      expect(text(AwardType.clockwork, 0.03, [run, run, run]),
          keepUnits('name-u1: 3 × 0.5 L mit nur ±0.12 s Abweichung'));
      expect(text(AwardType.bottomless, 3500, [run, run]),
          keepUnits('name-u1: 3.5 L in 2 Trichterungen'));
      expect(text(AwardType.slowest, 14200),
          keepUnits('name-u1 ließ sich 14.20 s Zeit (0.5 L)'));
      expect(text(AwardType.longestPause, 1200),
          keepUnits('name-u1: 1.20 s Pause mitten im Trichter'));
      expect(text(AwardType.slowdown, 50, [run, slower]),
          keepUnits('name-u1: erst 4.00 s, am Ende 6.00 s (0.5 L)'));
      expect(text(AwardType.doubleShot, 250000, [run, slower]),
          keepUnits('name-u1: nach 4:10 min gleich der nächste Trichter'));
      expect(text(AwardType.lastRound, 1), '04:37 Uhr, name-u1');
    });

    testWidgets('does not take the page down if it fails', (tester) async {
      await _openApp(tester,
          events: [_kirmes], runs: [_run('u1', 3000)], isRecapBroken: true);
      await _tap(tester, find.text('Kirmes'));

      expect(find.text('Fehler beim Laden der Auswertung'), findsOneWidget);
      expect(find.text('Hinter dem Autoscooter'), findsOneWidget);
      expect(find.text('Alle Trichterungen'), findsOneWidget);
      expect(find.text('Lauf'), findsOneWidget);
    });

    testWidgets('is calculated again when the app comes back', (tester) async {
      await _openApp(tester, events: [_kirmes], runs: [_run('u1', 3000)]);
      await _tap(tester, find.text('Kirmes'));
      final container = ProviderScope.containerOf(
          tester.element(find.byType(EventDetailScreen)));
      final runs = container.read(sessionRepositoryProvider) as _Runs;
      final before = runs.recaps;

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      // The old one stays visible meanwhile.
      expect(find.byType(RecapNumbers), findsOneWidget);
      await tester.pumpAndSettle();

      expect(runs.recaps, before + 1);
      expect(find.byType(RecapNumbers), findsOneWidget);
    });

    test('counts in half litres first, then in crates', () {
      String units(int ml) => RecapNumbers.inBeerUnits(ml);
      expect(units(330), 'Das sind 0.7 Halbe.');
      expect(units(500), 'Das ist 1 Halbe.');
      expect(units(4500), 'Das sind 9 Halbe.');
      expect(units(5000), 'Das sind 0.5 Kästen.');
      expect(units(10000), 'Das ist 1 Kasten.');
      expect(units(14500), 'Das sind 1.5 Kästen.');
      expect(units(20000), 'Das sind 2 Kästen.');
    });
  });

  group('poster', () {
    final openPoster = find.byTooltip('Als Bild teilen');
    final shareButton = find.widgetWithText(FilledButton, 'Teilen');

    /// Making an image needs real time.
    Future<void> tapShare(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(shareButton);
        for (var i = 0; i < 100; i++) {
          await tester.pump();
          if (tester.widget<FilledButton>(shareButton).enabled) break;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets('is shared as an image for a story', (tester) async {
      final share = _Share();
      await _openApp(tester,
          events: [_kirmes], runs: [_run('u1', 3500)], share: share);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, openPoster);
      expect(find.byType(EventPoster), findsOneWidget);

      await tapShare(tester);
      final file = share.shared.single.files!.single;
      expect(file.mimeType, 'image/png');
      expect(share.shared.single.fileNameOverrides, ['event.png']);
      await tester.runAsync(() async {
        final image = await decodeImageFromList(await file.readAsBytes());
        expect((image.width, image.height), (1080, 1920));
        image.dispose();
      });
    });

    testWidgets('only has the coordinates if they are switched on',
        (tester) async {
      await _openApp(tester, events: [_kirmes], runs: [_run('u1', 3500)]);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, openPoster);
      expect(find.textContaining('53.5'), findsNothing);
      await _tap(tester, find.text('Koordinaten zeigen'));
      expect(find.text('53.5000° N, 10.0000° E'), findsOneWidget);

      // Off again the next time.
      await _tap(tester, find.byType(BackButton));
      await _tap(tester, openPoster);
      expect(find.textContaining('53.5'), findsNothing);
    });

    testWidgets('has no switch without a place', (tester) async {
      await _openApp(tester,
          events: [const Event(id: 'e', name: 'WG')], runs: [_run('u1', 3500)]);
      await _tap(tester, find.text('WG'));
      await _tap(tester, openPoster);
      expect(find.byType(EventPoster), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
    });

    testWidgets('is not offered without a podium', (tester) async {
      await _openApp(tester,
          events: [_kirmes], runs: [localSession('r', userID: null)]);
      await _tap(tester, find.text('Kirmes'));
      expect(find.byType(RecapNumbers), findsOneWidget);
      expect(openPoster, findsNothing);
    });

    testWidgets('survives that the event is deleted', (tester) async {
      final repo =
          await _openApp(tester, events: [_kirmes], runs: [_run('u1', 3500)]);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, openPoster);
      repo.remove(_kirmes.id);
      await tester.pumpAndSettle();
      expect(find.text('Hier gibt es nichts zu teilen'), findsOneWidget);
    });

    testWidgets('says if sharing failed', (tester) async {
      await _openApp(tester,
          events: [_kirmes],
          runs: [_run('u1', 3500)],
          share: _Share()..isBroken = true);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, openPoster);
      await tapShare(tester);
      expect(find.text('Teilen fehlgeschlagen'), findsOneWidget);
      expect(tester.widget<FilledButton>(shareButton).enabled, isTrue);
    });
  });

  group('form', () {
    testWidgets('creates an event', (tester) async {
      // The form asks for the current position; location services are off.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (call) async => false);
      final repo = await _openApp(tester, events: []);
      await _tap(tester, find.byType(FloatingActionButton));
      expect(find.text('Neues Event'), findsOneWidget);
      expect(find.text('Löschen'), findsNothing);

      await _tap(tester, find.text('Event erstellen'));
      expect(find.text('Name fehlt!'), findsOneWidget);
      expect(repo.rows, isEmpty);
      // The message is on top of the button.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      await tester.enterText(_nameField, 'Sommerfest');
      await _tap(tester, find.text('Event erstellen'));

      expect(find.byType(EventEditScreen), findsNothing);
      expect(find.text('Sommerfest'), findsOneWidget);
      expect(repo.rows.values.single.createdBy, 'u1');
    });

    testWidgets('saving returns to the changed details', (tester) async {
      final repo = await _openApp(tester, events: [_kirmes]);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, _pencil);
      expect(find.text('Event bearbeiten'), findsOneWidget);

      await tester.enterText(_nameField, 'Große Kirmes');
      await _tap(tester, find.text('Speichern'));

      expect(find.byType(EventEditScreen), findsNothing);
      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('Große Kirmes'), findsOneWidget);
      // Everything else is kept.
      expect(repo.rows['e1']!.toDb(), {
        ..._kirmes.toDb(),
        'name': 'Große Kirmes',
        // Dates are saved as noon UTC of the same day.
        'dateFrom': '2026-06-19T12:00:00.000Z',
        'dateTo': '2026-06-21T12:00:00.000Z',
      });
    });

    testWidgets('an event can not end before it starts', (tester) async {
      final wrong = Event(
        id: 'e1',
        name: 'Kirmes',
        dateFrom: DateTime(2026, 6, 21, 12),
        dateTo: DateTime(2026, 6, 19, 12),
        createdBy: 'u1',
      );
      final repo = await _openApp(tester, events: [wrong]);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, _pencil);
      expect(find.text('Liegt vor dem Beginn'), findsOneWidget);

      await _tap(tester, find.text('Speichern'));
      expect(find.text('Das Ende liegt vor dem Beginn!'), findsOneWidget);
      expect(find.byType(EventEditScreen), findsOneWidget);
      expect(repo.rows['e1'], same(wrong));

      // The calendar for the end starts with the first day.
      await _tap(tester, find.widgetWithText(TextField, 'Bis (Datum)'));
      final calendar =
          tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
      expect(calendar.firstDate, DateTime(2026, 6, 21));
      expect(calendar.initialDate, DateTime(2026, 6, 21));
      await _tap(tester, find.text('23'));
      await _tap(tester, find.text('OK'));
      expect(find.text('Liegt vor dem Beginn'), findsNothing);

      // Moving the start past the end shows it right away.
      await _tap(tester, find.widgetWithText(TextField, 'Von (Datum)'));
      await _tap(tester, find.text('25'));
      await _tap(tester, find.text('OK'));
      expect(find.text('Liegt vor dem Beginn'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextField, 'Von (Datum)'));
      await _tap(tester, find.text('23'));
      await _tap(tester, find.text('OK'));

      // One day is fine.
      await _tap(tester, find.text('Speichern'));
      expect(find.byType(EventEditScreen), findsNothing);
      expect(repo.rows['e1']!.dateFrom, DateTime.utc(2026, 6, 23, 12));
      expect(repo.rows['e1']!.dateTo, DateTime.utc(2026, 6, 23, 12));
    });

    testWidgets('closing discards the changes', (tester) async {
      final repo = await _openApp(tester, events: [_kirmes]);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, _pencil);
      await tester.enterText(_nameField, 'Quatsch');
      await _tap(tester, find.byType(CloseButton));

      expect(find.byType(EventDetailScreen), findsOneWidget);
      expect(find.text('Kirmes'), findsOneWidget);
      expect(repo.rows['e1'], same(_kirmes));

      await _tap(tester, _pencil);
      expect(find.text('Quatsch'), findsNothing);
    });

    testWidgets('deleting asks first and returns to the list', (tester) async {
      final repo = await _openApp(tester, events: [_kirmes]);
      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, _pencil);

      await _tap(tester, find.text('Löschen'));
      await _tap(tester, find.text('Abbrechen'));
      expect(repo.rows, isNotEmpty);
      expect(find.byType(EventEditScreen), findsOneWidget);

      await _tap(tester, find.text('Löschen'));
      await _tap(tester, find.text('Löschen').last);

      expect(repo.rows, isEmpty);
      expect(find.byType(EventEditScreen), findsNothing);
      expect(find.byType(EventDetailScreen), findsNothing);
      expect(find.text('Nix los hier'), findsOneWidget);
    });
  });

  testWidgets('the volume filter of the profile looks like the other chips',
      (tester) async {
    await _openApp(tester,
        events: [_kirmes],
        runs: [
          _run('u1', 3000), _run('u1', 4000), _run('u1', 2000, size: 330),
        ],
        tab: 'Profil');
    final chips = find.byType(ChoiceChip);
    List<String> selected() => [
          for (final chip in tester.widgetList<ChoiceChip>(chips))
            if (chip.selected) (chip.label as Text).data!,
        ];
    /// The number of runs in the first card.
    Finder count(String n) => find.text(n);

    expect(chips, findsNWidgets(4));
    expect(selected(), ['Alle']);
    expect(count('3'), findsOneWidget);
    for (final chip in tester.widgetList<ChoiceChip>(chips)) {
      expect((chip.selectedColor, chip.labelStyle, chip.showCheckmark),
          (null, null, false));
    }

    await _tap(tester, find.widgetWithText(ChoiceChip, keepUnits('0.5 L')));
    expect(selected(), [keepUnits('0.5 L')]);
    expect(count('2'), findsOneWidget);
    expect(count('3'), findsNothing);
  });

  group('groups', () {
    const one = AppGroup(id: 'a', name: 'Bootcamp');
    const two = AppGroup(id: 'b', name: 'Opas Freunde');

    // The forms ask for the current position; location services are off.
    setUp(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('flutter.baseflow.com/geolocator'),
            (call) async => false));

    /// The wide test font doesn't fit the run's screen at phone width.
    void widen(WidgetTester tester) =>
        tester.view.physicalSize = const Size(1000, 1600);

    /// Opens the form for a new run.
    Future<void> openNewRun(WidgetTester tester) async {
      widen(tester);
      Navigator.of(tester.element(find.byType(NavigationBar))).push(
          MaterialPageRoute<void>(
              builder: (_) => const SessionScreen(durationMS: 4000)));
      await tester.pumpAndSettle();
    }

    testWidgets('a new run can go to another group', (tester) async {
      await _openApp(tester, events: [_kirmes], groups: [one, two]);
      await openNewRun(tester);

      final field = find.byType(GroupSelectionField);
      expect(find.descendant(of: field, matching: find.text('Bootcamp')),
          findsOneWidget);
      await _tap(tester,
          find.descendant(of: field, matching: find.text('Bootcamp')));
      expect(find.text('Opas Freunde'), findsWidgets);
    });

    testWidgets('an own amount has to be more than 0', (tester) async {
      await _openApp(tester, events: [_kirmes]);
      await openNewRun(tester);
      final field = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField));
      final apply = find.widgetWithText(TextButton, 'Übernehmen');
      bool canApply() => tester.widget<TextButton>(apply).onPressed != null;

      await _tap(tester, find.text('Eigene'));
      expect(canApply(), isFalse);
      for (final zero in ['0', '000']) {
        await tester.enterText(field, zero);
        await tester.pump();
        expect(find.text('Muss größer als 0 sein'), findsOneWidget);
        expect(canApply(), isFalse);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
      }
      // Minus, decimals and more digits than make sense can't be entered.
      await tester.enterText(field, '-2.501234');
      expect(tester.widget<TextField>(field).controller!.text, '25012');

      await tester.enterText(field, '250');
      await tester.pump();
      await _tap(tester, apply);
      final form = ProviderScope.containerOf(
              tester.element(find.byType(SessionScreen)))
          .read(sessionStateProvider);
      expect(form.selectedVolumeML, 250);
      expect(find.text(keepUnits('250 ml')), findsOneWidget);
    });

    testWidgets('a run right after the start knows the active group',
        (tester) async {
      // No screen has asked for the groups yet.
      await _openApp(tester,
          events: [_kirmes], groups: [one], tab: 'Trichtern');
      await openNewRun(tester);
      final container = ProviderScope.containerOf(
          tester.element(find.byType(SessionScreen)));
      expect(container.read(sessionStateProvider).groupID, 'a');
    });

    testWidgets('with one group there is nothing to choose', (tester) async {
      await _openApp(tester, events: [_kirmes], groups: [one]);
      await openNewRun(tester);
      expect(find.byType(GroupSelectionField), findsNothing);
    });

    testWidgets('the group of a saved run is shown but fixed', (tester) async {
      final run = Session(
        id: 'r',
        groupID: 'b',
        name: 'Der Erste',
        volumeML: 500,
        startedAt: DateTime(2026, 6, 19, 22),
        userID: 'u1',
        durationMS: 4000,
      );
      await _openApp(tester,
          events: [_kirmes], runs: [run], groups: [one, two]);
      await _tap(tester, find.text('Kirmes'));
      widen(tester);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Der Erste'));

      final field = find.byType(GroupSelectionField);
      expect(find.descendant(of: field, matching: find.text('Opas Freunde')),
          findsOneWidget);
      expect(tester.widget<GroupSelectionField>(field).isEditing, isFalse);
    });

    testWidgets('a new event goes to the active group, an edited one stays',
        (tester) async {
      final repo =
          await _openApp(tester, events: [_kirmes], groups: [two, one]);
      await _tap(tester, find.byType(FloatingActionButton));
      await tester.enterText(_nameField, 'Neues Fest');
      await _tap(tester, find.text('Event erstellen'));
      final added = repo.rows.values.singleWhere((e) => e.name == 'Neues Fest');
      expect(added.groupID, 'b');

      await _tap(tester, find.text('Kirmes'));
      await _tap(tester, _pencil);
      await tester.enterText(_nameField, 'Kirmes 2');
      await _tap(tester, find.text('Speichern'));
      expect(repo.rows['e1']!.name, 'Kirmes 2');
      expect(repo.rows['e1']!.groupID, isNull);
    });
  });

  group('logging out', () {
    for (final (pending, text) in [
      (0, 'Möchtest du dich wirklich'),
      (1, 'Ein Eintrag ist noch nicht hochgeladen'),
      (3, '3 Einträge sind noch nicht hochgeladen'),
    ]) {
      testWidgets('with $pending pending rows', (tester) async {
        await _openApp(tester, events: [_kirmes], tab: 'Profil', pending: pending);
        await _tap(tester, find.byIcon(Icons.settings));
        await _tap(tester, find.text('Abmelden'));
        expect(find.textContaining(text), findsOneWidget);
      });
    }
  });
}
