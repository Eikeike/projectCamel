import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/widgets/event_recap/stat_row.dart';
import 'package:project_camel/widgets/section.dart';

/// The logged-in user's part of the event.
class OwnRecapCard extends StatelessWidget {
  const OwnRecapCard({super.key, required this.own, required this.isMultiDay});

  final OwnRecap own;
  final bool isMultiDay;

  @override
  Widget build(BuildContext context) {
    final best = own.best;
    final size = best == null ? '' : ' (${formatSize(best.volumeML)})';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(isMultiDay ? 'Dein Event' : 'Dein Abend'),
        const SizedBox(height: 12),
        SectionCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              StatRow([
                (
                  value: '${own.runCount}',
                  label: own.runCount == 1 ? 'Trichterung' : 'Trichterungen'
                ),
                (
                  value: formatLiters(own.volumeML, decimals: 1),
                  label: 'getrichtert'
                ),
                if (best != null)
                  (
                    value: formatSeconds(best.durationMS),
                    label: 'Bestzeit$size'
                  ),
              ]),
              // First of one is no achievement.
              if (own.rank != null && own.rankedPeople > 1)
                _Line(
                  icon: Icons.emoji_events_outlined,
                  text: 'Platz ${own.rank} von ${own.rankedPeople}$size',
                ),
              for (final (:run, :previousMS) in own.personalBests)
                _Line(
                  icon: Icons.trending_up,
                  text: 'Neue persönliche Bestzeit '
                      '(${formatSize(run.volumeML)}): '
                      '${formatSeconds(run.durationMS)}, '
                      'vorher ${formatSeconds(previousMS)}',
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(keepUnits(text))),
          ],
        ),
      );
}
