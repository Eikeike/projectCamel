import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/trichter_beer_mode_service.dart';
import '../services/trichter_connection_service.dart';
import 'feedback.dart';

/// Switches the beer mode of the connected device.
class BeerModeTile extends ConsumerStatefulWidget {
  const BeerModeTile({super.key});

  @override
  ConsumerState<BeerModeTile> createState() => _BeerModeTileState();
}

class _BeerModeTileState extends ConsumerState<BeerModeTile> {
  bool _isSaving = false;

  Future<void> _set(bool enabled) async {
    setState(() => _isSaving = true);
    try {
      await ref.read(beerModeProvider.notifier).setEnabled(enabled);
      if (mounted && enabled) showSnack(context, "O'zapft is! 🍻");
    } catch (e) {
      debugPrint('Beer mode error: $e');
      if (mounted) {
        showSnack(
            context,
            'Biermodus konnte nicht geändert werden. '
            'Während einer Messung geht das nicht.',
            type: SnackType.error);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isConnected = ref.watch(
        trichterConnectionProvider.select((s) => s.status)) ==
        TrichterConnectionStatus.connected;
    final isSupported = ref.watch(beerModeChannelProvider) != null;
    final enabled = ref.watch(beerModeProvider).value;

    return SwitchListTile(
      title: const Text('Biermodus'),
      subtitle: Text(!isConnected
          ? 'Verbinde dich mit dem Trichter, um den Biermodus umzuschalten.'
          : !isSupported
              ? 'Dafür braucht der Trichter ein Software-Update.'
              : 'Zeigt „bier“ statt „rdy“ auf der Anzeige des Gerätes.'),
      activeThumbColor: cs.primary,
      secondary: Icon(Icons.sports_bar, color: cs.primary),
      value: enabled ?? false,
      onChanged: enabled == null || _isSaving ? null : _set,
    );
  }
}
