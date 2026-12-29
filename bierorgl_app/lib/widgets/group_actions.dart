import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/widgets/feedback.dart';

/// Why something with a group didn't work, for the user.
String groupErrorText(Object error) {
  if (kDebugMode) debugPrint('GROUPS: $error');
  if (error is! DioException) return _failed;
  return switch (error.response?.statusCode) {
    null => 'Keine Verbindung. Bitte versuche es später noch einmal.',
    429 => 'Zu viele Versuche. Warte eine Minute und versuche es noch einmal.',
    _ => _failed,
  };
}

const _failed = 'Das hat nicht geklappt. Bitte versuche es noch einmal.';

/// Closes the screen of [context], unless something is open on top of it by
/// now: a run can finish at any time, and its form must not be closed.
void closeIfOnTop(BuildContext context) {
  if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.pop(context);
}

/// Runs [action] and says so if it fails. Returns whether it worked.
Future<bool> tryGroupAction(
    BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    final text = groupErrorText(e);
    if (context.mounted) showSnack(context, text, type: SnackType.error);
    return false;
  }
}

/// Asks for a name and creates a group. Returns its id, or null if the user
/// cancelled or it failed.
Future<String?> createGroup(BuildContext context, WidgetRef ref) async {
  // Read before waiting: with the first group, the screen that called this
  // is replaced by the tabs.
  final service = ref.read(groupServiceProvider);
  final name =
      await askGroupName(context, title: 'Neue Gruppe', action: 'Erstellen');
  if (name == null || !context.mounted) return null;
  String? id;
  await tryGroupAction(context, () async => id = await service.create(name));
  return id;
}

/// Null if the user cancelled.
Future<String?> askGroupName(
  BuildContext context, {
  required String title,
  required String action,
  String initial = '',
}) =>
    showDialog<String>(
      context: context,
      builder: (_) =>
          _GroupNameDialog(title: title, action: action, initial: initial),
    );

class _GroupNameDialog extends StatefulWidget {
  const _GroupNameDialog(
      {required this.title, required this.action, required this.initial});

  final String title;
  final String action;
  final String initial;

  @override
  State<_GroupNameDialog> createState() => _GroupNameDialogState();
}

class _GroupNameDialogState extends State<_GroupNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 60, // the server's limit
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Name der Gruppe'),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (_, value, __) => TextButton(
              onPressed: value.text.trim().isEmpty ? null : _submit,
              child: Text(widget.action),
            ),
          ),
        ],
      );
}
