import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/core/formatters.dart';

void main() {
  test('dates, times and volumes', () {
    final date = DateTime(2026, 2, 3, 4, 5);
    expect(formatDate(date), '03.02.2026');
    expect(formatDate(date.toUtc()), '03.02.2026'); // shown in local time
    expect(formatDateTime(date), '03.02.2026 04:05');
    expect(formatShortDateTime(date), '03.02 04:05');
    expect(formatSeconds(4256), '4.26${unitSpace}s');
    expect(formatLiters(500), '0.50${unitSpace}L');
    expect(formatLiters(12340, decimals: 1), '12.3${unitSpace}L');
    expect(formatFlow(0.518), '0.52${unitSpace}L/s');
    expect(formatPercent(20), '20$unitSpace%');
    expect(formatPercent(45.67, decimals: 1), '45.7$unitSpace%');
  });

  test('date ranges', () {
    final friday = DateTime(2026, 6, 19, 12);
    final sunday = DateTime(2026, 6, 21, 12);
    expect(formatDateRange(friday, sunday), '19.06.2026 – 21.06.2026');
    expect(formatDateRange(friday, friday), '19.06.2026');
    expect(formatDateRange(friday, null), '19.06.2026');
    expect(formatDateRange(null, sunday), 'bis 21.06.2026');
    expect(formatDateRange(null, null), isNull);
  });

  test('coordinates', () {
    expect(formatCoordinates(53.55117, 9.9937), '53.5512° N, 9.9937° E');
    expect(formatCoordinates(-33.5, -70), '33.5000° S, 70.0000° W');
  });

  test('longer times and beer sizes', () {
    expect(formatDuration(41600), '42${unitSpace}s');
    expect(formatDuration(59900), '1:00${unitSpace}min');
    expect(formatDuration(192000), '3:12${unitSpace}min');
    expect(formatDuration(3792000), '1:03:12${unitSpace}h');
    expect(formatSize(500), '0.5${unitSpace}L');
    expect(formatSize(200), 'Kölsch');
    expect(formatSize(1000), '1.00${unitSpace}L');
  });

  test('the space before a unit is narrow on every platform', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(formatLiters(500), '0.50\u202FL');
    expect(formatSize(500), '0.5\u202FL');
    // Android's Roboto has no narrow U+202F.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(formatLiters(500), '0.50\u200A\u2060L');
    expect(formatSize(500), '0.5\u200A\u2060L');
  });

  test('sentences get a narrow space before units, a full one before "Uhr"', () {
    String shown(String text) => keepUnits(text)
        .replaceAll(unitSpace, '_')
        .replaceAll('\u00A0', '~');
    expect(shown('erst 4.18 s, am Ende 5.17 s (0.5 L)'),
        'erst 4.18_s, am Ende 5.17_s (0.5_L)');
    expect(shown('0.33 L/s, 20 % und 1:36 min'), '0.33_L/s, 20_% und 1:36_min');
    expect(shown('04:37 Uhr, 1:03:12 h'), '04:37~Uhr, 1:03:12_h');
    expect(shown('4 Leute, 3 × 0.5 L, 2 sind da'),
        '4 Leute, 3 × 0.5_L, 2 sind da');
    expect(shown('250 ml in 1234 ms'), '250_ml in 1234_ms');
    // Already done by the helpers above.
    expect(shown('in ${formatSeconds(4180)}'), 'in 4.18_s');
  });

  test('days and times', () {
    final saturday = DateTime(2026, 6, 20, 4, 37);
    expect(formatWeekday(saturday), 'Samstag');
    expect(formatShortDay(saturday), 'Sa 20.6.');
    expect(formatShortDay(DateTime(2026, 12, 28)), 'Mo 28.12.');
    expect(formatTime(saturday.toUtc()), '04:37 Uhr');
    expect(formatHour(4), '04:00');
    expect(formatHour(24), '24:00');
  });
}
