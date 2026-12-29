import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/widgets/selection_list.dart';

void main() {
  const names = ['Anna', 'Berta', 'Hanna', 'Joanna', 'tim'];
  final users = [
    for (final name in names) User(id: name, username: name),
    const User(id: 'opa', firstName: 'Opa', isGuest: true),
    for (var i = 0; i < 40; i++) User(id: 'x$i', username: 'zz$i'),
  ];
  final picked = <String?>[];
  final guests = <String>[];

  /// The field, with its list open.
  Future<void> open(WidgetTester tester,
      {List<User>? choices, String? selected, bool isEditing = true}) async {
    picked.clear();
    guests.clear();
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: UserSelectionField(
          users: choices ?? users,
          selectedUserID: selected,
          onChanged: picked.add,
          onAddGuest: guests.add,
          isEditing: isEditing,
        ),
      ),
    ));
    await tester.tap(find.byType(UserSelectionField));
    await tester.pumpAndSettle();
  }

  final search = find.byType(TextField);
  final addGuest = find.text('Neuer Gast...');
  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(search, text);
    await tester.pump();
  }

  /// The names in the list that are on the screen.
  List<String> shown(WidgetTester tester) => [
        for (final tile in tester.widgetList<ListTile>(find.descendant(
            of: find.byType(ListView), matching: find.byType(ListTile))))
          (tile.title! as Text).data!,
      ];

  testWidgets('finds names while typing, also in the middle', (tester) async {
    await open(tester);
    expect(shown(tester).take(3), ['Anna', 'Berta', 'Hanna']);

    await type(tester, 'ANN');
    expect(shown(tester), ['Anna', 'Hanna', 'Joanna']);
    await type(tester, ' Tim ');
    expect(shown(tester), ['tim']);
    await type(tester, 'gast');
    expect(shown(tester), ['Opa (Gast)']);

    await tester.tap(find.byTooltip('Suche leeren'));
    await tester.pump();
    expect(shown(tester).first, 'Anna');

    await type(tester, 'han');
    await tester.tap(find.text('Hanna'));
    await tester.pumpAndSettle();
    expect(picked, ['Hanna']);
    expect(search, findsNothing);
  });

  testWidgets('a guest can be added whatever the search finds',
      (tester) async {
    await open(tester);
    expect(addGuest, findsOneWidget);
    // Stays while scrolling.
    await tester.drag(find.byType(ListView), const Offset(0, -1500));
    await tester.pump();
    expect(addGuest, findsOneWidget);

    await type(tester, 'Onkel Uwe');
    expect(find.text('Keine Treffer für „Onkel Uwe“'), findsOneWidget);
    await tester.tap(addGuest);
    await tester.pumpAndSettle();
    expect(guests, ['Onkel Uwe']);
    expect(picked, isEmpty);
    expect(search, findsNothing);
  });

  testWidgets('with nobody to choose from', (tester) async {
    await open(tester, choices: []);
    expect(find.text('Noch keine Personen'), findsOneWidget);
    await tester.tap(addGuest);
    await tester.pumpAndSettle();
    expect(guests, ['']);
  });

  testWidgets('marks who is selected and changes nothing when closed',
      (tester) async {
    await open(tester, selected: 'Berta');
    final marked = find.ancestor(
        of: find.byIcon(Icons.check), matching: find.byType(ListTile));
    expect(find.descendant(of: marked, matching: find.text('Berta')),
        findsOneWidget);

    await tester.tapAt(const Offset(200, 5)); // next to the list
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(picked, isEmpty);
    expect(guests, isEmpty);
    expect(find.text('Berta'), findsOneWidget);
  });

  testWidgets('stays above the keyboard', (tester) async {
    await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 350);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byType(ListView)).dy, 450);
    await type(tester, 'nichts');
    expect(tester.getBottomLeft(find.textContaining('Keine Treffer')).dy,
        lessThan(450));
  });

  testWidgets('does not open while the run is only shown', (tester) async {
    await open(tester, selected: 'Berta', isEditing: false);
    expect(search, findsNothing);
    expect(find.text('Berta'), findsOneWidget);
  });
}
