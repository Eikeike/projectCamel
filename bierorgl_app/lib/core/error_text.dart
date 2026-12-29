import 'package:dio/dio.dart';

const _failed = 'Das hat nicht geklappt. Bitte versuche es noch einmal.';

/// Why a request to the server failed, for the user. [rejected] is the text
/// for when the server refused what they entered (400 or 401).
String errorText(Object error, {String? rejected}) {
  if (error is! DioException) return _failed;
  return switch (error.response?.statusCode) {
    null => 'Keine Verbindung. Bitte versuche es später noch einmal.',
    429 => 'Zu viele Versuche. Warte eine Minute und versuche es noch einmal.',
    400 || 401 => rejected ?? _failed,
    _ => _failed,
  };
}

/// The fields the server complained about, e.g. "username". Empty if it
/// didn't say.
Set<String> rejectedFields(Object error) =>
    switch (error is DioException ? error.response?.data : null) {
      final Map<dynamic, dynamic> data => {for (final key in data.keys) '$key'},
      _ => const {},
    };
