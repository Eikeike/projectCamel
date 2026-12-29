import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/core/error_text.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/services/account_service.dart';
import 'package:project_camel/widgets/feedback.dart';

/// The logged-in user's own name on the profile. Tap to change it.
class UsernameButton extends StatelessWidget {
  const UsernameButton({super.key, required this.user});

  final User user;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => _UsernameDialog(user: user),
      ),
      style: TextButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurface,
        textStyle: theme.textTheme.bodyLarge,
      ),
      icon: const Icon(Icons.edit, size: 16, semanticLabel: 'Ändern'),
      iconAlignment: IconAlignment.end,
      label: Text('@${user.username ?? 'user'}'),
    );
  }
}

class _UsernameDialog extends ConsumerStatefulWidget {
  const _UsernameDialog({required this.user});

  final User user;

  @override
  ConsumerState<_UsernameDialog> createState() => _UsernameDialogState();
}

class _UsernameDialogState extends ConsumerState<_UsernameDialog> {
  late final _oldName = widget.user.username ?? '';
  late final _controller = TextEditingController(text: _oldName);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _check(String name) {
    if (!AccountService.isValidUsername(name)) {
      return 'Nur Buchstaben, Ziffern und @ . + - _ ohne Leerzeichen';
    }
    // To the server that is a name that is already taken: by the user.
    if (name.toLowerCase() == _oldName.toLowerCase()) {
      return 'Nur Groß- und Kleinschreibung ändern geht nicht';
    }
    return null;
  }

  Future<void> _submit() async {
    final name = _controller.text.trim();
    if (_busy || name.isEmpty || name == _oldName) return;
    final error = _check(name);
    setState(() {
      _error = error;
      _busy = error == null;
    });
    if (error != null) return;

    try {
      await ref
          .read(accountServiceProvider)
          .changeUsername(widget.user.id, name);
      if (!mounted) return;
      showSnack(context, 'Du heißt jetzt $name', type: SnackType.success);
      Navigator.pop(context);
    } catch (e) {
      if (kDebugMode) debugPrint('USERNAME: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = errorText(e, rejected: 'Dieser Name ist schon vergeben');
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Nutzernamen ändern'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          autocorrect: false,
          enabled: !_busy,
          maxLength: AccountService.maxUsernameLength,
          decoration: InputDecoration(
            labelText: 'Nutzername',
            errorText: _error,
            errorMaxLines: 3,
            counterText: '',
          ),
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          ValueListenableBuilder(
            valueListenable: _controller,
            builder: (_, value, __) {
              final name = value.text.trim();
              return TextButton(
                onPressed:
                    _busy || name.isEmpty || name == _oldName ? null : _submit,
                child: const Text('Speichern'),
              );
            },
          ),
        ],
      );
}
