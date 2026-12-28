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

  test('date ranges', () {
    final friday = DateTime(2026, 6, 19, 12);
    final sunday = DateTime(2026, 6, 21, 12);
    expect(formatDateRange(friday, sunday), '19.06.2026 – 21.06.2026');
    expect(formatDateRange(friday, friday), '19.06.2026');
    expect(formatDateRange(friday, null), '19.06.2026');
    expect(formatDateRange(null, sunday), 'bis 21.06.2026');
    expect(formatDateRange(null, null), isNull);
  });

  test('longer times and beer sizes', () {
    expect(formatDuration(41600), '42 s');
    expect(formatDuration(59900), '1:00 min');
    expect(formatDuration(192000), '3:12 min');
    expect(formatDuration(3792000), '1:03:12 h');
    expect(formatSize(500), '0.5 L');
    expect(formatSize(200), 'Kölsch');
    expect(formatSize(1000), '1.00 L');
  });

  test('numbers stay on one line with their unit', () {
    String shown(String text) => keepUnits(text).replaceAll('\u00A0', '_');
    expect(shown('erst 4.18 s, am Ende 5.17 s (0.5 L)'),
        'erst 4.18_s, am Ende 5.17_s (0.5_L)');
    expect(shown('0.33 L/s, 20 % und 1:36 min'), '0.33_L/s, 20_% und 1:36_min');
    expect(shown('04:37 Uhr, 1:03:12 h'), '04:37_Uhr, 1:03:12_h');
    expect(shown('4 Leute, 3 × 0.5 L, 2 sind da'),
        '4 Leute, 3 × 0.5_L, 2 sind da');
  });

  test('days and times', () {
    final saturday = DateTime(2026, 6, 20, 4, 37);
    expect(formatWeekday(saturday), 'Samstag');
    expect(formatShortDay(saturday), 'Sa 20.6.');
    expect(formatShortDay(DateTime(2026, 12, 28)), 'Mo 28.12.');
    expect(formatTime(saturday.toUtc()), '04:37 Uhr');
  });
}
