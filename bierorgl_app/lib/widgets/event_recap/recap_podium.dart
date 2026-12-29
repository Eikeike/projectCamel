import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/widgets/event_recap/chip_row.dart';
import 'package:project_camel/widgets/event_recap/recap_race.dart';
import 'package:project_camel/widgets/leaderboard/podium_widget.dart';
import 'package:project_camel/widgets/section.dart';

/// The three fastest people in one size, and their race. Starts with the size
/// drunk most often; if there were several, the reader can pick another.
class RecapPodium extends StatefulWidget {
  const RecapPodium({
    super.key,
    required this.podiums,
    required this.mainSizeML,
    required this.onRunTap,
  });

  /// See EventRecap.podiums. Has one for [mainSizeML].
  final List<SizePodium> podiums;
  final int mainSizeML;
  final void Function(Session run) onRunTap;

  @override
  State<RecapPodium> createState() => _RecapPodiumState();
}

class _RecapPodiumState extends State<RecapPodium> {
  /// The chosen size, null as long as the reader hasn't picked one.
  int? _sizeML;

  SizePodium? _of(int? sizeML) =>
      widget.podiums.where((podium) => podium.sizeML == sizeML).firstOrNull;

  @override
  Widget build(BuildContext context) {
    // The chosen size can disappear when its runs are changed or deleted.
    final podium = _of(_sizeML) ?? _of(widget.mainSizeML)!;
    final hasChoice = widget.podiums.length > 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
            hasChoice ? 'Podium' : 'Podium (${formatSize(podium.sizeML)})'),
        const SizedBox(height: 12),
        if (hasChoice) ...[
          ChipRow(
            options: [
              for (final (:sizeML, runs: _, race: _) in widget.podiums)
                (value: sizeML, label: formatSize(sizeML)),
            ],
            selected: podium.sizeML,
            onSelected: (sizeML) => setState(() => _sizeML = sizeML),
          ),
          const SizedBox(height: 8),
        ],
        PodiumSession(entries: podium.runs, onTap: widget.onRunTap),
        if (podium.race.isNotEmpty) ...[
          const SizedBox(height: 12),
          RecapRace(racers: podium.race),
        ],
      ],
    );
  }
}
