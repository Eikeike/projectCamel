import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/widgets/event_recap/recap_race.dart';
import 'package:project_camel/widgets/leaderboard/podium_widget.dart';
import 'package:project_camel/widgets/section.dart';

/// The three fastest people in the size drunk most often, and their race.
class RecapPodium extends StatelessWidget {
  const RecapPodium({
    super.key,
    required this.runs,
    required this.sizeML,
    required this.race,
  });

  /// See EventRecap.podium.
  final List<Session> runs;
  final int sizeML;

  /// See EventRecap.race.
  final List<RecapRacer> race;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Podium (${formatSize(sizeML)})'),
          const SizedBox(height: 12),
          PodiumSession(entries: runs),
          if (race.isNotEmpty) ...[
            const SizedBox(height: 12),
            RecapRace(racers: race),
          ],
        ],
      );
}
