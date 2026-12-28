import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/widgets/event_recap/stat_row.dart';
import 'package:project_camel/widgets/section.dart';

/// How much the event drank, with a silly comparison.
class RecapNumbers extends StatelessWidget {
  const RecapNumbers({super.key, required this.recap});

  final EventRecap recap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final liters = formatLiters(recap.totalVolumeML, decimals: 1);

    return SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          StatRow([
            (value: liters, label: 'getrichtert'),
            (
              value: '${recap.runCount}',
              label: recap.runCount == 1 ? 'Trichterung' : 'Trichterungen'
            ),
            (
              value: '${recap.personCount}',
              label: recap.personCount == 1 ? 'Person' : 'Personen'
            ),
          ]),
          const SizedBox(height: 12),
          Text(
            keepUnits('$liters in ${formatDuration(recap.totalDurationMS)} '
                'reiner Trichterzeit. ${inBeerUnits(recap.totalVolumeML)}'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// "Das sind 1.5 Kästen.", or half litres if it is less than half a crate.
  static String inBeerUnits(int volumeML) {
    const crateML = 10000;
    final isSmall = volumeML < crateML / 2;
    // In tenths, so that 1.45 crates are rounded up reliably.
    final tenths = (volumeML * 10 / (isSmall ? 500 : crateML)).round();
    final amount =
        tenths % 10 == 0 ? '${tenths ~/ 10}' : (tenths / 10).toStringAsFixed(1);
    final isOne = tenths == 10;
    final unit = isSmall
        ? 'Halbe'
        : isOne
            ? 'Kasten'
            : 'Kästen';
    return 'Das ${isOne ? 'ist' : 'sind'} $amount $unit.';
  }
}
