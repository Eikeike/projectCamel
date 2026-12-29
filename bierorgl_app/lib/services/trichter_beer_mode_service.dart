import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import 'trichter_params_service.dart';

/// Null if not connected or if the firmware is too old for the beer mode.
final beerModeChannelProvider = Provider<ParamsChannel?>(
    (ref) => watchChannel(ref, BleConstants.beerModeUuid));

/// Whether the connected device is in beer mode, null if it can't tell. The
/// device stores the setting, not the app.
class BeerModeNotifier extends AsyncNotifier<bool?> {
  @override
  Future<bool?> build() async {
    final channel = ref.watch(beerModeChannelProvider);
    if (channel == null) return null;
    final bytes = await channel.read();
    return bytes.isEmpty ? null : bytes[0] == 1;
  }

  /// Throws if the device refuses, e.g. during a measurement.
  Future<void> setEnabled(bool enabled) async {
    final channel = ref.read(beerModeChannelProvider);
    if (channel == null) throw StateError('Not connected');
    await channel.write([enabled ? 1 : 0]);
    if (ref.mounted) state = AsyncData(enabled);
  }
}

final beerModeProvider =
    AsyncNotifierProvider.autoDispose<BeerModeNotifier, bool?>(
        BeerModeNotifier.new);
