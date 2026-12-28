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

/// "Samstag"
String formatWeekday(DateTime d) => _weekdays[d.toLocal().weekday - 1];

/// "Sa 20.6."
String formatShortDay(DateTime d) {
  final local = d.toLocal();
  return '${formatWeekday(d).substring(0, 2)} ${local.day}.${local.month}.';
}

/// Milliseconds as "4.25 s".
String formatSeconds(num ms) => '${(ms / 1000).toStringAsFixed(2)} s';

/// A longer time, as "42 s", "3:12 min" or "1:03:12 h".
String formatDuration(num ms) {
  final time = Duration(seconds: (ms / 1000).round());
  String two(int n) => n.toString().padLeft(2, '0');
  final seconds = time.inSeconds % 60;
  final minutes = time.inMinutes % 60;
  if (time.inHours > 0) {
    return '${time.inHours}:${two(minutes)}:${two(seconds)} h';
  }
  return minutes > 0 ? '$minutes:${two(seconds)} min' : '$seconds s';
}

/// Milliliters as "0.50 L".
String formatLiters(num ml, {int decimals = 2}) =>
    '${(ml / 1000).toStringAsFixed(decimals)} L';

/// For sentences: [text] with every number on one line with its unit, so
/// "0.5 L" never breaks before the "L".
String keepUnits(String text) => text.replaceAllMapped(
    RegExp(r'(\d) (?=(?:L|L/s|s|min|h|%|Uhr)(?![\w/]))'),
    (match) => '${match[1]}\u00A0');

/// The name of a beer size, e.g. "0.5 L" or "Kölsch".
String formatSize(int ml) {
  for (final size in VolumeFilter.sizes) {
    if (size.ml == ml) return size.label;
  }
  return formatLiters(ml);
}
