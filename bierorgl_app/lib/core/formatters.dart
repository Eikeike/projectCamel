import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:project_camel/models/volume_filter.dart';

/// "24.12.2026". Also used to parse the event form's date fields.
final dateFormat = DateFormat('dd.MM.yyyy');

final _dateTimeFormat = DateFormat('dd.MM.yyyy HH:mm');
final _shortDateTimeFormat = DateFormat('dd.MM HH:mm');
final _timeFormat = DateFormat('HH:mm');

const _weekdays = [
  'Montag',
  'Dienstag',
  'Mittwoch',
  'Donnerstag',
  'Freitag',
  'Samstag',
  'Sonntag',
];

/// Goes between a number and its unit: about half a space, and never a line
/// break. That is U+202F, but Android's Roboto draws it as wide as a normal
/// space. So there it is a hair space, with a word joiner against the break.
String get unitSpace => defaultTargetPlatform == TargetPlatform.android
    ? '\u200A\u2060'
    : '\u202F';

// Dates are stored in UTC and shown in local time.
String formatDate(DateTime d) => dateFormat.format(d.toLocal());

/// "24.12.2026 – 26.12.2026", or one date if it is a single day or the end is
/// missing. Null without any date.
String? formatDateRange(DateTime? from, DateTime? to) {
  if (from == null) return to == null ? null : 'bis ${formatDate(to)}';
  final start = formatDate(from);
  final end = to == null ? start : formatDate(to);
  return start == end ? start : '$start – $end';
}

/// "24.12.2026 20:15"
String formatDateTime(DateTime d) => _dateTimeFormat.format(d.toLocal());

/// "24.12 20:15"
String formatShortDateTime(DateTime d) =>
    _shortDateTimeFormat.format(d.toLocal());

/// "04:37 Uhr"
String formatTime(DateTime d) => '${_timeFormat.format(d.toLocal())} Uhr';

/// An hour of the day (0-24) as "04:00".
String formatHour(int hour) => '${hour.toString().padLeft(2, '0')}:00';

/// "Samstag"
String formatWeekday(DateTime d) => _weekdays[d.toLocal().weekday - 1];

/// "Sa 20.6."
String formatShortDay(DateTime d) {
  final local = d.toLocal();
  return '${formatWeekday(d).substring(0, 2)} ${local.day}.${local.month}.';
}

/// Milliseconds as "4.25 s".
String formatSeconds(num ms) =>
    '${(ms / 1000).toStringAsFixed(2)}${unitSpace}s';

/// A longer time, as "42 s", "3:12 min" or "1:03:12 h".
String formatDuration(num ms) {
  final time = Duration(seconds: (ms / 1000).round());
  String two(int n) => n.toString().padLeft(2, '0');
  final seconds = time.inSeconds % 60;
  final minutes = time.inMinutes % 60;
  if (time.inHours > 0) {
    return '${time.inHours}:${two(minutes)}:${two(seconds)}${unitSpace}h';
  }
  return minutes > 0
      ? '$minutes:${two(seconds)}${unitSpace}min'
      : '$seconds${unitSpace}s';
}

/// Milliliters as "0.50 L".
String formatLiters(num ml, {int decimals = 2}) =>
    '${(ml / 1000).toStringAsFixed(decimals)}${unitSpace}L';

/// Liters per second as "0.52 L/s".
String formatFlow(num litersPerSecond, {int decimals = 2}) =>
    '${litersPerSecond.toStringAsFixed(decimals)}${unitSpace}L/s';

/// "53.5512° N, 9.9937° E", exact to about 10 m.
String formatCoordinates(double latitude, double longitude) {
  String part(double degrees, String positive, String negative) =>
      '${degrees.abs().toStringAsFixed(4)}° '
      '${degrees < 0 ? negative : positive}';
  return '${part(latitude, 'N', 'S')}, ${part(longitude, 'E', 'W')}';
}

/// "20 %"
String formatPercent(num percent, {int decimals = 0}) =>
    '${percent.toStringAsFixed(decimals)}$unitSpace%';

/// For sentences: [text] with a [unitSpace] before every unit, so "0.5 L" never
/// breaks before the "L". "Uhr" is a word and keeps a space of full width.
String keepUnits(String text) => text.replaceAllMapped(
    RegExp(r'(\d) (L/s|L|ml|ms|s|min|h|%|Uhr)(?![\w/])'),
    (match) => '${match[1]}${match[2] == 'Uhr' ? '\u00A0' : unitSpace}'
        '${match[2]}');

/// The name of a beer size, e.g. "0.5 L" or "Kölsch".
String formatSize(int ml) {
  for (final size in VolumeFilter.sizes) {
    if (size.ml == ml) return size.label;
  }
  return formatLiters(ml);
}
