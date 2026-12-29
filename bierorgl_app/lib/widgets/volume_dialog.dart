import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Asks for an amount in ml. Null if the user cancelled, never 0 or less.
Future<int?> askVolume(BuildContext context) =>
    showDialog<int>(context: context, builder: (_) => const _VolumeDialog());

class _VolumeDialog extends StatefulWidget {
  const _VolumeDialog();

  @override
  State<_VolumeDialog> createState() => _VolumeDialogState();
}

class _VolumeDialogState extends State<_VolumeDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static int? _parse(String text) {
    final ml = int.tryParse(text);
    return ml != null && ml > 0 ? ml : null;
  }

  void _submit() {
    final ml = _parse(_controller.text);
    if (ml != null) Navigator.pop(context, ml);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _controller,
        builder: (context, value, _) {
          final isValid = _parse(value.text) != null;
          return AlertDialog(
            title: const Text('Eigene Menge (ml)'),
            content: TextField(
              controller: _controller,
              keyboardType: TextInputType.number,
              // No minus, no decimals, and nothing the server can't store.
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ],
              autofocus: true,
              decoration: InputDecoration(
                suffixText: 'ml',
                errorText: value.text.isEmpty || isValid
                    ? null
                    : 'Muss größer als 0 sein',
              ),
              onSubmitted: (_) => _submit(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Abbrechen'),
              ),
              TextButton(
                onPressed: isValid ? _submit : null,
                child: const Text('Übernehmen'),
              ),
            ],
          );
        },
      );
}
