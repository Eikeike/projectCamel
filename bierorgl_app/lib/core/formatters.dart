import 'package:intl/intl.dart';

/// "24.12.2026". Also used to parse the event form's date fields.
final dateFormat = DateFormat('dd.MM.yyyy');

final _dateTimeFormat = DateFormat('dd.MM.yyyy HH:mm');
final _shortDateTimeFormat = DateFormat('dd.MM HH:mm');

// Dates are stored in UTC and shown in local time.
String formatDate(DateTime d) => dateFormat.format(d.toLocal());

/// "24.12.2026 20:15"
String formatDateTime(DateTime d) => _dateTimeFormat.format(d.toLocal());

/// "24.12 20:15"
String formatShortDateTime(DateTime d) =>
    _shortDateTimeFormat.format(d.toLocal());

/// Milliseconds as "4.25 s".
String formatSeconds(num ms) => '${(ms / 1000).toStringAsFixed(2)} s';

/// Milliliters as "0.50 L".
String formatLiters(num ml, {int decimals = 2}) =>
    '${(ml / 1000).toStringAsFixed(decimals)} L';
