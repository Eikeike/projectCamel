import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/main.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/group_repository.dart';
import 'package:project_camel/screens/group_screen.dart';
import 'package:project_camel/screens/home_screen.dart';
import 'package:project_camel/screens/join_screen.dart';
import 'package:project_camel/screens/login_screen.dart';
import 'package:project_camel/screens/no_group_screen.dart';
import 'package:project_camel/screens/settings_screen.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/group_service.dart';
import 'package:project_camel/services/invite_link.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
import 'package:project_camel/services/trichter_scanner_service.dart';
import 'package:project_camel/theme/theme_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_service_test.dart' show FakeApi, httpError;

class _Sync implements AutoSyncController {
  int started = 0;

  @override
  void triggerSyncNow() => started++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Auth extends AuthController {
  _Auth(this.initial);

  final AuthState initial;

  @override
  AuthState build() => initial;

  void set(AuthState value) => state = value;
}

const _tim = AuthState(userId: 'tim');

final _people = {
  for (final user in const [
    User(id: 'tim', username: 'tim', firstName: 'Tim', lastName: 'Test'),
    User(id: 'anna', username: 'anna'),
    User(id: 'ben', username: 'ben'),
    User(id: 'gast', firstName: 'Opa', isGuest: true),
  ])
    user.id: user,
};

/// The local groups, without a database.
class _Groups implements GroupRepository {
  final rows = <String, Map<String, dynamic>>{};
  late StreamController<DbTopic> bus;
  bool loaded = true;
  int pending = 0;

  @override
  Future<List<AppGroup>> getGroups() async => [
        for (final row in rows.values)
          AppGroup(
            id: row['id'] as String,
            name: row['name'] as String,
            isAdmin: row['role'] == 'admin',
            memberCount: (row['members'] as List).length,
          ),
      ];

  @override
  Future<bool> isInNoGroup() async => loaded && rows.isEmpty;

  @override
  Future<List<GroupMember>> getMembers(String groupID) async => [
        for (final member in rows[groupID]?['members'] as List? ?? [])
          GroupMember(
              user: _people[member['user']]!,
              isAdmin: member['role'] == 'admin'),
      ];

  @override
  Future<int> countPending(String groupID) async => pending;

  @override
  Future<void> saveFromServer(Map<String, dynamic> group) async {
    rows[group['id'] as String] = group;
    bus.add(DbTopic.groups);
  }

  @override
  Future<void> remove(String groupID) async {
    rows.remove(groupID);
    bus.add(DbTopic.groups);
  }

  @override
  Future<void> removeMember(String groupID, String userID) async {
    (rows[groupID]!['members'] as List).removeWhere((m) => m['user'] == userID);
    bus.add(DbTopic.groups);
  }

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

/// A group as the server sends it. Members are admins if they end in "*".
Map<String, dynamic> _group(String id, String name, List<String> members) => {
      'id': id,
      'name': name,
      'role': members.contains('tim*') ? 'admin' : 'member',
      'members': [
        for (final member in members)
          {
            'user': member.replaceAll('*', ''),
            'role': member.endsWith('*') ? 'admin' : 'member',
          },
      ],
    };

final _offline = DioException(
    requestOptions: RequestOptions(path: '/'),
    type: DioExceptionType.connectionError);

void main() {
  late FakeApi api;
  late _Groups groups;
  late _Sync sync;
  late StreamController<Uri> links;
  late ProviderContainer container;

  /// What the server answers, by "METHOD path" without "/api/groups".
  late Map<String, FutureOr<dynamic> Function(dynamic data)> server;

  setUp(() {
    groups = _Groups();
    sync = _Sync();
    links = StreamController<Uri>();
    server = {};
    api = FakeApi()
      ..handler = (method, path, data, _) {
        final answer =
            server['$method ${path.replaceFirst('/api/groups', '')}'];
        return answer == null ? throw httpError(500, path) : answer(data);
      };
  });

  // Not awaited: that never ends if nobody listened.
  tearDown(() {
    links.close();
  });

  /// The real app. [mine] are the groups it knows.
  Future<void> openApp(
    WidgetTester tester, {
    List<Map<String, dynamic>> mine = const [],
    AuthState auth = _tim,
    bool settle = true,
  }) async {
    tester.view.physicalSize = const Size(600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    for (final group in mine) {
      groups.rows[group['id'] as String] = group;
    }
    container = ProviderContainer(overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      autoSyncControllerProvider.overrideWithValue(sync),
      authControllerProvider.overrideWith(() => _Auth(auth)),
      appLinksProvider.overrideWithValue(links.stream),
      groupRepositoryProvider
          .overrideWith((ref) => groups..bus = ref.watch(dbChangeBusProvider)),
      groupServiceProvider.overrideWith((ref) => GroupService(
            api: api,
            groups: groups,
            activate: (id) => ref.read(activeGroupProvider.notifier).select(id),
            syncNow: sync.triggerSyncNow,
          )),
      trichterConnectionProvider.overrideWith(_FakeConnection.new),
      trichterScanProvider.overrideWith(_FakeScanner.new),
      trichterDataHandlerProvider.overrideWith(_FakeData.new),
      userByIdProvider.overrideWith((ref, id) => Stream.value(_people[id])),
      sessionsByUserIDProvider.overrideWith((ref, id) => Stream.value([])),
      topEventsByUserProvider.overrideWith((ref, id) => Stream.value([])),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const MyApp()));
    // The spinner of the starting app never settles.
    await (settle ? tester.pumpAndSettle() : tester.pump());
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openProfile(WidgetTester tester) => tap(
      tester,
      find.descendant(
          of: find.byType(NavigationBar), matching: find.text('Profil')));

  /// Opens the only group from the profile.
  Future<void> openGroup(WidgetTester tester, List<String> members,
      {String name = 'Bootcamp'}) async {
    await openApp(tester, mine: [_group('a', name, members)]);
    await openProfile(tester);
    await tap(tester, find.text(name));
    expect(find.byType(GroupScreen), findsOneWidget);
  }

  String? active() => container.read(activeGroupProvider);
  void login() =>
      (container.read(authControllerProvider.notifier) as _Auth).set(_tim);

  group('profile card', () {
    testWidgets('chooses the active group and opens one', (tester) async {
      await openApp(tester, mine: [
        _group('a', 'Bootcamp', ['tim*', 'anna']),
        _group('b', 'Opas Freunde', ['tim']),
      ]);
      await openProfile(tester);
      expect(find.text('2 Personen'), findsOneWidget);
      expect(find.text('1 Person'), findsOneWidget);
      expect(active(), 'a');

      await tap(tester, find.text('Opas Freunde'));
      expect(active(), 'b');
      expect(find.byType(GroupScreen), findsNothing);

      await tap(tester, find.byTooltip('Bootcamp öffnen'));
      expect(find.byType(GroupScreen), findsOneWidget);
      expect(active(), 'b');
    });

    testWidgets('screen readers reach everything in it', (tester) async {
      await openApp(tester, mine: [
        _group('a', 'Bootcamp', ['tim*', 'anna']),
        _group('b', 'Opas Freunde', ['tim']),
      ]);
      await openProfile(tester);
      final nodes = {
        for (final finder in [
          find.text('Bootcamp'),
          find.byTooltip('Bootcamp öffnen'),
          find.text('Opas Freunde'),
          find.byTooltip('Opas Freunde öffnen'),
          find.text('Beitreten oder neue Gruppe'),
        ])
          tester.getSemantics(finder).id,
      };
      expect(nodes, hasLength(5));
      expect(tester.getSemantics(find.text('Beitreten oder neue Gruppe')),
          isNot(isSemantics(role: SemanticsRole.radioGroup)));
    });

    testWidgets('with one group there is nothing to choose', (tester) async {
      await openGroup(tester, ['tim']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(Radio<String>), findsNothing);
      await tap(tester, find.text('Beitreten oder neue Gruppe'));
      expect(find.byType(JoinScreen), findsOneWidget);
    });

    testWidgets('is hidden, and the tabs stay, if the groups are not known',
        (tester) async {
      groups.loaded = false;
      await openApp(tester);
      expect(find.byType(NoGroupScreen), findsNothing);
      await openProfile(tester);
      expect(find.text('Meine Gruppen'), findsNothing);
    });
  });

  group('group', () {
    testWidgets('members invite and leave, but manage nothing', (tester) async {
      await openGroup(tester, ['tim', 'anna*', 'gast']);
      expect(find.text('3 Personen'), findsOneWidget);
      expect(find.text('Du · Tim Test'), findsOneWidget);
      expect(find.text('Admin'), findsOneWidget);
      expect(find.text('Opa (Gast)'), findsOneWidget);
      expect(find.text('Einladen'), findsOneWidget);
      expect(find.text('Gruppe verlassen'), findsOneWidget);
      expect(find.byTooltip('Gruppe verwalten'), findsNothing);
      expect(find.byTooltip('ben verwalten'), findsNothing);
      expect(find.byTooltip('Opa (Gast) verwalten'), findsNothing);
    });

    testWidgets('admins rename it', (tester) async {
      await openGroup(tester, ['tim*', 'anna']);
      server['PATCH /a/'] =
          (data) => _group('a', data['name'] as String, ['tim*', 'anna']);
      await tap(tester, find.byTooltip('Gruppe verwalten'));
      await tap(tester, find.text('Umbenennen'));
      await tester.enterText(find.byType(TextField), '  Silvester ');
      await tester.pump();
      await tap(tester, find.text('Speichern'));

      expect(api.sent['PATCH /api/groups/a/'], {'name': 'Silvester'});
      expect(find.text('Silvester'), findsOneWidget);
    });

    testWidgets('a group needs a name', (tester) async {
      await openGroup(tester, ['tim*']);
      await tap(tester, find.byTooltip('Gruppe verwalten'));
      await tap(tester, find.text('Umbenennen'));
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      await tap(tester, find.text('Speichern'));
      expect(api.calls, isEmpty);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('admins make others admin and take it back', (tester) async {
      await openGroup(tester, ['tim*', 'anna']);
      server['PATCH /a/members/anna/'] = (data) => _group('a', 'Bootcamp',
          ['tim*', data['role'] == 'admin' ? 'anna*' : 'anna']);
      await tap(tester, find.byTooltip('anna verwalten'));
      await tap(tester, find.text('Zum Admin machen'));
      expect(api.sent.values.last, {'role': 'admin'});
      expect(find.text('Admin'), findsOneWidget);

      await tap(tester, find.byTooltip('anna verwalten'));
      await tap(tester, find.text('Admin-Rechte entziehen'));
      expect(api.sent.values.last, {'role': 'member'});
      expect(find.text('Admin'), findsNothing);
    });

    testWidgets('removing someone asks first', (tester) async {
      await openGroup(tester, ['tim*', 'anna']);
      server['DELETE /a/members/anna/'] = (_) => null;
      await tap(tester, find.byTooltip('anna verwalten'));
      await tap(tester, find.text('Aus der Gruppe entfernen'));
      await tap(tester, find.text('Abbrechen'));
      expect(api.calls, isEmpty);

      await tap(tester, find.byTooltip('anna verwalten'));
      await tap(tester, find.text('Aus der Gruppe entfernen'));
      await tap(tester, find.text('Entfernen'));
      expect(api.calls, ['DELETE /api/groups/a/members/anna/']);
      expect(find.text('anna'), findsNothing);
      expect(find.text('1 Person'), findsOneWidget);
    });

    testWidgets('guests can only be removed, and nobody manages themselves',
        (tester) async {
      await openGroup(tester, ['tim*', 'gast']);
      expect(find.byTooltip('tim verwalten'), findsNothing);
      await tap(tester, find.byTooltip('Opa (Gast) verwalten'));
      expect(find.text('Zum Admin machen'), findsNothing);
      expect(find.text('Aus der Gruppe entfernen'), findsOneWidget);
    });

    testWidgets('admins revoke invites', (tester) async {
      await openGroup(tester, ['tim*']);
      server['DELETE /a/invites/'] = (_) => null;
      await tap(tester, find.byTooltip('Gruppe verwalten'));
      await tap(tester, find.text('Einladungen widerrufen'));
      await tap(tester, find.text('Widerrufen'));
      expect(api.calls, ['DELETE /api/groups/a/invites/']);
      expect(find.text('Einladungen widerrufen'), findsOneWidget);
    });

    testWidgets('leaving goes back, with another group active', (tester) async {
      await openApp(tester, mine: [
        _group('a', 'Bootcamp', ['tim*', 'anna']),
        _group('b', 'Opas Freunde', ['tim']),
      ]);
      await openProfile(tester);
      await tap(tester, find.byTooltip('Bootcamp öffnen'));
      server['DELETE /a/members/tim/'] = (_) => null;
      await tap(tester, find.text('Gruppe verlassen'));
      expect(find.textContaining('niemand mehr da'), findsNothing);
      expect(find.textContaining('hochgeladen'), findsNothing);
      await tester.tap(find.text('Verlassen'));
      // While it closes, it must not say that the group is gone.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.textContaining('nicht mehr in dieser'), findsNothing);
      }
      await tester.pumpAndSettle();

      expect(find.byType(GroupScreen), findsNothing);
      expect(find.text('Bootcamp'), findsNothing);
      expect(active(), 'b');
      expect(sync.started, 1);
    });

    testWidgets('leaving the only group leads to the screen without one',
        (tester) async {
      groups.pending = 2;
      await openGroup(tester, ['tim*', 'gast']);
      server['DELETE /a/members/tim/'] = (_) => null;
      await tap(tester, find.text('Gruppe verlassen'));
      expect(find.textContaining('niemand mehr da'), findsOneWidget);
      expect(find.textContaining('2 Einträge sind noch nicht hochgeladen'),
          findsOneWidget);
      await tap(tester, find.text('Verlassen'));
      expect(find.byType(NoGroupScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('leaving can be cancelled', (tester) async {
      await openGroup(tester, ['tim*', 'anna']);
      await tap(tester, find.text('Gruppe verlassen'));
      await tap(tester, find.text('Abbrechen'));
      expect(api.calls, isEmpty);
      expect(find.byType(GroupScreen), findsOneWidget);
    });

    testWidgets('without a connection nothing changes', (tester) async {
      await openGroup(tester, ['tim*', 'anna']);
      server['DELETE /a/members/tim/'] = (_) => throw _offline;
      await tap(tester, find.text('Gruppe verlassen'));
      await tap(tester, find.text('Verlassen'));
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      expect(find.byType(GroupScreen), findsOneWidget);
      expect(groups.rows, contains('a'));
    });

    testWidgets('says so if someone removes the user meanwhile',
        (tester) async {
      await openGroup(tester, ['tim', 'anna*']);
      await groups.remove('a');
      await tester.pumpAndSettle();
      expect(find.text('Du bist nicht mehr in dieser Gruppe.'), findsOneWidget);
    });
  });

  group('invite', () {
    final invite = {
      'code': 'ABCDEFGH',
      'url': 'https://example.org/j/ABCDEFGH/',
      'expires_at': DateTime(2026, 12, 30, 20, 15).toUtc().toIso8601String(),
    };

    testWidgets('shows the QR code, the code and the end, copies the link',
        (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      await openGroup(tester, ['tim']);
      server['POST /a/invites/'] = (_) => invite;
      await tap(tester, find.text('Einladen'));

      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.bySemanticsLabel('QR-Code der Einladung'), findsOneWidget);
      expect(find.text('ABCD-EFGH'), findsOneWidget);
      expect(find.text('Gültig bis Mi 30.12., 20:15 Uhr'), findsOneWidget);
      await tap(tester, find.text('Link kopieren'));
      expect(copied, 'https://example.org/j/ABCDEFGH/');
    });

    testWidgets('can be tried again without a connection', (tester) async {
      await openGroup(tester, ['tim']);
      server['POST /a/invites/'] = (_) => throw _offline;
      await tap(tester, find.text('Einladen'));
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);

      server['POST /a/invites/'] = (_) => invite;
      await tap(tester, find.text('Erneut versuchen'));
      expect(find.byType(QrImageView), findsOneWidget);
    });
  });

  group('join', () {
    setUp(() {
      server['POST /preview/'] =
          (_) => {'name': 'Bootcamp', 'member_count': 31};
      server['POST /join/'] = (_) => _group('a', 'Bootcamp', ['anna*', 'tim']);
    });

    Future<void> enter(WidgetTester tester, String code) async {
      await tester.enterText(find.byType(TextField), code);
      await tap(tester, find.text('Weiter'));
    }

    testWidgets('with a typed code, from the screen without a group',
        (tester) async {
      await openApp(tester);
      expect(find.byType(NoGroupScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tap(tester, find.text('Code eingeben'));
      await enter(tester, 'abcd-efgh');

      expect(find.text('Bootcamp'), findsOneWidget);
      expect(find.text('31 Personen'), findsOneWidget);
      expect(
          find.text('Alle in der Gruppe sehen deinen Namen, dein Bild und '
              'deine Trichterungen in dieser Gruppe.'),
          findsOneWidget);
      expect(api.calls, ['POST /api/groups/preview/']);

      await tap(tester, find.text('Beitreten'));
      expect(api.sent['POST /api/groups/join/'], {'code': 'ABCDEFGH'});
      expect(find.byType(JoinScreen), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Du bist jetzt in „Bootcamp“.'), findsOneWidget);
      expect(active(), 'a');
      expect(sync.started, 1);
    });

    testWidgets('the new group becomes the active one', (tester) async {
      await openApp(tester, mine: [
        _group('b', 'Opas Freunde', ['tim'])
      ]);
      expect(active(), 'b');
      await openProfile(tester);
      await tap(tester, find.text('Beitreten oder neue Gruppe'));
      await enter(tester, 'ABCDEFGH');
      await tap(tester, find.text('Beitreten'));
      expect(active(), 'a');
      expect(find.text('Bootcamp'), findsOneWidget);
    });

    testWidgets('cancelling joins nothing', (tester) async {
      await openApp(tester);
      await tap(tester, find.text('Code eingeben'));
      await enter(tester, 'ABCDEFGH');
      await tap(tester, find.text('Abbrechen'));
      expect(api.calls, ['POST /api/groups/preview/']);
      expect(find.byType(NoGroupScreen), findsOneWidget);
    });

    for (final (name, code, error, text) in [
      ('a wrong code', 'ABCDEFGH', httpError(404, '/'), 'Dieser Code gilt'),
      ('too many tries', 'ABCDEFGH', httpError(429, '/'), 'Zu viele Versuche'),
      ('no connection', 'ABCDEFGH', _offline, 'Keine Verbindung'),
      ('a short code', 'ABC', null, 'Ein Code hat 8 Zeichen'),
    ]) {
      testWidgets('$name can be corrected', (tester) async {
        await openApp(tester);
        await tap(tester, find.text('Code eingeben'));
        final ok = server['POST /preview/']!;
        if (error != null) server['POST /preview/'] = (_) => throw error;
        await enter(tester, code);
        expect(find.textContaining(text), findsOneWidget);
        expect(api.calls, hasLength(error == null ? 0 : 1));

        server['POST /preview/'] = ok;
        await enter(tester, 'JKMNPQRS');
        expect(find.text('Beitreten'), findsOneWidget);
      });
    }

    testWidgets('an invite revoked meanwhile goes back to the code',
        (tester) async {
      await openApp(tester);
      await tap(tester, find.text('Code eingeben'));
      await enter(tester, 'ABCDEFGH');
      server['POST /join/'] = (_) => throw httpError(404, '/');
      await tap(tester, find.text('Beitreten'));
      expect(find.textContaining('Dieser Code gilt'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(groups.rows, isEmpty);
    });

    testWidgets('losing the connection can be tried again', (tester) async {
      await openApp(tester);
      await tap(tester, find.text('Code eingeben'));
      await enter(tester, 'ABCDEFGH');
      final ok = server['POST /join/']!;
      server['POST /join/'] = (_) => throw _offline;
      await tap(tester, find.text('Beitreten'));
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      server['POST /join/'] = ok;
      await tap(tester, find.text('Beitreten'));
      expect(active(), 'a');
    });

    testWidgets('does not close a run that finished meanwhile', (tester) async {
      await openApp(tester);
      await tap(tester, find.text('Code eingeben'));
      await enter(tester, 'ABCDEFGH');
      final answer = Completer<dynamic>();
      server['POST /join/'] = (_) => answer.future;
      await tester.tap(find.text('Beitreten'));
      await tester.pump();
      Navigator.of(tester.element(find.byType(JoinScreen))).push(
          MaterialPageRoute<void>(builder: (_) => const Text('Speichern?')));
      await tester.pump(const Duration(seconds: 1));

      answer.complete(_group('a', 'Bootcamp', ['tim']));
      await tester.pumpAndSettle();
      expect(find.text('Speichern?'), findsOneWidget);
    });
  });

  group('new group', () {
    setUp(() => server['POST /'] =
        (data) => _group('n', data['name'] as String, ['tim*']));

    testWidgets('from the screen without a group', (tester) async {
      await openApp(tester);
      await tap(tester, find.text('Neue Gruppe'));
      await tester.enterText(find.byType(TextField), 'Silvester');
      await tester.pump();
      await tap(tester, find.text('Erstellen'));

      expect(api.sent['POST /api/groups/'], {'name': 'Silvester'});
      expect(find.byType(GroupScreen), findsOneWidget);
      expect(find.text('Einladen'), findsOneWidget);
      expect(active(), 'n');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('from the profile', (tester) async {
      await openApp(tester, mine: [
        _group('b', 'Opas Freunde', ['tim'])
      ]);
      await openProfile(tester);
      await tap(tester, find.text('Beitreten oder neue Gruppe'));
      await tap(tester, find.widgetWithText(OutlinedButton, 'Neue Gruppe'));
      await tester.enterText(
          find.widgetWithText(TextField, 'Name der Gruppe'), 'Silvester');
      await tester.pump();
      await tap(tester, find.text('Erstellen'));
      expect(find.byType(GroupScreen), findsOneWidget);
      expect(active(), 'n');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(JoinScreen), findsNothing);
      expect(find.text('Meine Gruppen'), findsOneWidget);
    });

    testWidgets('without a connection', (tester) async {
      server['POST /'] = (_) => throw _offline;
      await openApp(tester);
      await tap(tester, find.text('Neue Gruppe'));
      await tester.enterText(find.byType(TextField), 'Silvester');
      await tester.pump();
      await tap(tester, find.text('Erstellen'));
      expect(find.textContaining('Keine Verbindung'), findsOneWidget);
      expect(find.byType(NoGroupScreen), findsOneWidget);
    });
  });

  testWidgets('without a group the settings are still there', (tester) async {
    await openApp(tester);
    await tap(tester, find.byTooltip('Einstellungen'));
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  group('invite link', () {
    final link = Uri.parse('bierorgl://join/ABCDEFGH');

    setUp(() => server['POST /preview/'] =
        (data) => {'name': 'Gruppe ${data['code']}', 'member_count': 31});

    testWidgets('opens the confirmation', (tester) async {
      await openApp(tester, mine: [
        _group('b', 'Opas Freunde', ['tim'])
      ]);
      links.add(link);
      await tester.pumpAndSettle();
      expect(find.text('Gruppe ABCDEFGH'), findsOneWidget);
      expect(find.text('Beitreten'), findsOneWidget);
    });

    testWidgets('waits while the app starts', (tester) async {
      links.add(link);
      await openApp(tester,
          auth: const AuthState(isStarting: true, isLoading: true),
          settle: false);
      expect(find.byType(JoinScreen), findsNothing);
      login();
      await tester.pumpAndSettle();
      expect(find.text('Gruppe ABCDEFGH'), findsOneWidget);
    });

    testWidgets('waits for the login', (tester) async {
      await openApp(tester, auth: const AuthState());
      expect(find.text('Anmelden um fortzufahren'), findsOneWidget);
      links.add(link);
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Anmelden, um der Gruppe beizutreten'), findsOneWidget);
      expect(api.calls, isEmpty);

      login();
      await tester.pumpAndSettle();
      expect(find.text('Gruppe ABCDEFGH'), findsOneWidget);

      // Only once, not at the next login too.
      expect(container.read(pendingInviteProvider), isNull);
    });

    testWidgets('waits for the registration', (tester) async {
      tester.view.physicalSize = const Size(600, 1400);
      await openApp(tester, auth: const AuthState());
      links.add(link);
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('KONTO ERSTELLEN'));
      await tester.pumpAndSettle();
      expect(find.text('Konto erstellen'), findsOneWidget);
      login();
      await tester.pumpAndSettle();
      expect(find.text('Gruppe ABCDEFGH'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NoGroupScreen), findsOneWidget);
    });

    testWidgets('a second one replaces the first', (tester) async {
      await openApp(tester);
      links.add(link);
      await tester.pumpAndSettle();
      links.add(Uri.parse('bierorgl://join/JKMNPQRS'));
      await tester.pumpAndSettle();
      expect(find.text('Gruppe JKMNPQRS'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NoGroupScreen), findsOneWidget);
    });

    testWidgets('does not close what is open', (tester) async {
      await openGroup(tester, ['tim']);
      links.add(link);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(GroupScreen), findsOneWidget);
    });

    testWidgets('other links do nothing', (tester) async {
      await openApp(tester);
      links
        ..add(Uri.parse('bierorgl://other/ABCDEFGH'))
        ..add(Uri.parse('https://join/ABCDEFGH'))
        ..add(Uri.parse('bierorgl://join/'));
      await tester.pumpAndSettle();
      expect(find.byType(JoinScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('with an expired code the field shows it', (tester) async {
      server['POST /preview/'] = (_) => throw httpError(404, '/');
      await openApp(tester);
      links.add(Uri.parse('bierorgl://join/JKMNPQRS'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dieser Code gilt'), findsOneWidget);
      expect(find.text('JKMN-PQRS'), findsOneWidget);
    });
  });

  test('codes are understood however they are typed or pasted', () {
    for (final text in [
      'ABCDEFGH',
      ' abcd-efgh ',
      'ABCD EFGH',
      'https://example.org/j/ABCDEFGH/',
      'example.org/j/abcdefgh?x=1',
      'bierorgl://join/ABCDEFGH',
      'Komm in die Gruppe: https://example.org/j/ABCDEFGH/ bis gleich',
    ]) {
      expect(normalizeInviteCode(text), 'ABCDEFGH', reason: text);
    }
    expect(formatInviteCode('ABCDEFGH'), 'ABCD-EFGH');
    expect(formatInviteCode('ABC'), 'ABC');
  });
}
