import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/services/session_calculator_service.dart';
import 'package:project_camel/widgets/section.dart';

/// Replays the podium runs against each other: one glass each, emptying in
/// real time along the measurement. Has the columns of the podium above it, so
/// everyone's glass is right below them.
class RecapRace extends StatefulWidget {
  const RecapRace({super.key, required this.racers});

  /// See EventRecap.race. Never empty.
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

/// One glass [timeMS] after the start signal.
class _Racer extends StatelessWidget {
  const _Racer({required this.racer, required this.timeMS});

  final RecapRacer racer;
  final double timeMS;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final run = racer.run;
    final isDone = timeMS >= run.durationMS;
    final drunk = isDone
        ? 1.0
        : SessionCalculatorService.drunkShare(racer.ticks, timeMS);
    // The same two shades in both modes: foam is lighter than beer.
    final (beer, foam) = cs.brightness == Brightness.dark
        ? (cs.inversePrimary, cs.onPrimaryContainer)
        : (cs.primary, cs.primaryContainer);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          SizedBox(
            width: 52,
            height: 68,
            child: CustomPaint(
              painter: _GlassPainter(
                level: 1 - drunk,
                beer: beer,
                foam: foam,
                glass: cs.outline,
              ),
              child: isDone
                  ? Center(
                      child: Text(
                        '${racer.place}.',
                        semanticsLabel: 'Platz ${racer.place}',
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
          // A stopwatch that stops with the last sip.
          Text(
            formatSeconds(min(timeMS, run.durationMS)),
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

class _GlassPainter extends CustomPainter {
  const _GlassPainter({
    required this.level,
    required this.beer,
    required this.foam,
    required this.glass,
  });

  /// From 0 (empty) to 1 (full).
  final double level;
  final Color beer;
  final Color foam;
  final Color glass;

  static const _strokeWidth = 2.5;
  static const _foamHeight = 7.0;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(_strokeWidth / 2);
    const corner = Radius.circular(7);
    // Slightly narrower at the bottom, open at the top.
    final inset = box.width * 0.1;
    final outline = Path()
      ..moveTo(box.left, box.top)
      ..lineTo(box.left + inset, box.bottom - corner.y)
      ..arcToPoint(Offset(box.left + inset + corner.x, box.bottom),
          radius: corner, clockwise: false)
      ..lineTo(box.right - inset - corner.x, box.bottom)
      ..arcToPoint(Offset(box.right - inset, box.bottom - corner.y),
          radius: corner, clockwise: false)
      ..lineTo(box.right, box.top);

    if (level > 0) {
      // A full glass still shows its rim.
      final fullHeight = box.height - 5;
      final top = box.bottom - fullHeight * level;
      canvas
        ..save()
        ..clipPath(Path.from(outline)..close())
        ..drawRect(Rect.fromLTRB(box.left, top, box.right, box.bottom),
            Paint()..color = beer)
        ..drawRect(Rect.fromLTWH(box.left, top, box.width, _foamHeight),
            Paint()..color = foam)
        ..restore();
    }
    canvas.drawPath(
        outline,
        Paint()
          ..color = glass
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = _strokeWidth);
  }

  @override
  bool shouldRepaint(_GlassPainter old) =>
      level != old.level ||
      beer != old.beer ||
      foam != old.foam ||
      glass != old.glass;
}
