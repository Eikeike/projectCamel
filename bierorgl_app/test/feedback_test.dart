import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/widgets/feedback.dart';

void main() {
  testWidgets('confirm is only true when the action was tapped',
      (tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }),
    ));

    Future<bool> answer(Future<void> Function() act) async {
      final result = confirm(context,
          title: 'Löschen?', message: '...', action: 'Löschen');
      await tester.pumpAndSettle();
      await act();
      await tester.pumpAndSettle();
      return result;
    }

    expect(await answer(() => tester.tap(find.text('Löschen'))), isTrue);
    expect(await answer(() => tester.tap(find.text('Abbrechen'))), isFalse);
    // Tap next to the dialog.
    expect(await answer(() => tester.tapAt(const Offset(5, 5))), isFalse);
  });
}
