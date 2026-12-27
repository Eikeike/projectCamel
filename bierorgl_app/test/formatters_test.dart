import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/core/formatters.dart';

void main() {
  test('dates, times and volumes', () {
    final date = DateTime(2026, 2, 3, 4, 5);
    expect(formatDate(date), '03.02.2026');
    expect(formatDate(date.toUtc()), '03.02.2026'); // shown in local time
    expect(formatDateTime(date), '03.02.2026 04:05');
    expect(formatShortDateTime(date), '03.02 04:05');
    expect(formatSeconds(4256), '4.26 s');
    expect(formatLiters(500), '0.50 L');
    expect(formatLiters(12340, decimals: 1), '12.3 L');
  });
}
