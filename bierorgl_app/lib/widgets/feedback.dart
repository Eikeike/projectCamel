import 'package:flutter/material.dart';

enum SnackType { info, success, error }

/// Shows a short message at the bottom of the screen.
void showSnack(BuildContext context, String text,
    {SnackType type = SnackType.info}) {
  final cs = Theme.of(context).colorScheme;
  final (background, foreground) = switch (type) {
    SnackType.info => (null, null),
    SnackType.success => (cs.primary, cs.onPrimary),
    SnackType.error => (cs.error, cs.onError),
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text,
        style: foreground == null ? null : TextStyle(color: foreground)),
    backgroundColor: background,
  ));
}

/// Asks "[title]?" with "Abbrechen" and [action]. True only if [action] was
/// tapped. [destructive] shows it in the error color.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Abbrechen'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: destructive
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error)
              : null,
          child: Text(action),
        ),
      ],
    ),
  );
  return result ?? false;
}
