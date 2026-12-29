import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/services/session_calculator_service.dart';
import 'package:project_camel/widgets/event_recap/funnel_painter.dart';
import 'package:project_camel/widgets/section.dart';

/// Replays the podium runs against each other: one funnel each, emptying
/// in real time along the measurement. Has the columns of the podium above it,
/// so everyone's funnel is right below them.
class RecapRace extends StatefulWidget {
  const RecapRace({super.key, required this.racers});

  /// See [SizePodium]. Never empty.
  final List<RecapRacer> racers;

  @override
  State<RecapRace> createState() => _RecapRaceState();
}

class _RecapRaceState extends State<RecapRace>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(vsync: this, duration: _lengthOf(widget));

  /// Until the slowest one is done.
  static Duration _lengthOf(RecapRace race) => Duration(
      milliseconds:
          race.racers.map((racer) => racer.run.durationMS).reduce(max));

  static List<Object> _runsOf(RecapRace race) =>
      [for (final racer in race.racers) (racer.run.id, racer.run.durationMS)];

  @override
  void didUpdateWidget(RecapRace oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Every sync can bring a new recap. Only other runs are another race.
    if (listEquals(_runsOf(oldWidget), _runsOf(widget))) return;
    _controller
      ..reset()
      ..duration = _lengthOf(widget);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Without animations only the result is shown.
    final isStill = MediaQuery.disableAnimationsOf(context);

    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final progress = isStill ? 1.0 : _controller.value;
          final timeMS = progress * _lengthOf(widget).inMilliseconds;

          return Column(
            children: [
              Row(
                children: [
                  _column(2, timeMS),
                  const SizedBox(width: 12),
                  _column(1, timeMS),
                  const SizedBox(width: 12),
                  _column(3, timeMS),
                ],
              ),
              if (!isStill) ...[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: _controller.isAnimating
                      ? null
                      : () => _controller.forward(from: 0),
                  icon: Icon(_controller.isCompleted
                      ? Icons.replay
                      : Icons.play_arrow),
                  label: Text(_controller.isCompleted
                      ? 'Nochmal ansehen'
                      : 'Rennen starten'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Empty if nobody is on [place] or their run has no measurement.
  Widget _column(int place, double timeMS) => Expanded(
        child: Column(
          children: [
            for (final racer in widget.racers)
              if (racer.place == place) _Racer(racer: racer, timeMS: timeMS),
          ],
        ),
      );
}

/// One funnel [timeMS] after the start signal.
class _Racer extends StatelessWidget {
  const _Racer({required this.racer, required this.timeMS});

  final RecapRacer racer;
  final double timeMS;

  static const _width = 76.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final run = racer.run;
    final isDone = timeMS >= run.durationMS;
    final drunk = isDone
        ? 1.0
        : SessionCalculatorService.drunkShare(racer.ticks, timeMS);
    // A stopwatch that stops with the last sip.
    final ownTimeMS = min(timeMS, run.durationMS.toDouble());

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          SizedBox(
            width: _width,
            height: _width / FunnelPainter.designSize.aspectRatio,
            child: CustomPaint(
              painter: FunnelPainter(
                drunk: drunk,
                timeMS: ownTimeMS,
                isDone: isDone,
                colors: cs,
              ),
              // In the wide part of the funnel, which is empty by then.
              child: isDone
                  ? Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        '${racer.place}.',
                        semanticsLabel: 'Platz ${racer.place}',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            run.userDisplayName ?? 'Unbekannt',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            formatSeconds(ownTimeMS),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: isDone ? cs.primary : cs.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
