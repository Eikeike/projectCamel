import 'package:project_camel/core/environment.dart';
import 'package:project_camel/widgets/environment_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('non-prod build shows the env pill without blocking taps',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => EnvironmentBadge(child: child!),
      home: Scaffold(
        body: SizedBox.expand(
          child: GestureDetector(onTap: () => taps++),
        ),
      ),
    ));

    final label = find.text(AppEnvironment.current.name.toUpperCase());
    if (AppEnvironment.isProd) {
      expect(label, findsNothing);
      return;
    }
    expect(label, findsOneWidget);
    await tester.tap(label, warnIfMissed: false);
    expect(taps, 1);
  });
}
