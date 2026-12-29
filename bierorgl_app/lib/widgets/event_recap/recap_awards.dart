import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/services/session_calculator_service.dart';
import 'package:project_camel/widgets/section.dart';
import 'package:project_camel/widgets/user_avatar.dart';

/// The high- and lowlights of an event, one card each.
class RecapAwards extends StatelessWidget {
  const RecapAwards(
      {super.key, required this.awards, required this.isMultiDay});

  final List<RecapAward> awards;
  final bool isMultiDay;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('High- und Lowlights'),
          const SizedBox(height: 4),
          for (final award in awards)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _AwardCard(award: award, isMultiDay: isMultiDay),
            ),
        ],
      );
}

class _AwardCard extends StatelessWidget {
  const _AwardCard({required this.award, required this.isMultiDay});

  final RecapAward award;
  final bool isMultiDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (icon, title) = switch (award.type) {
      AwardType.fireHose => (Icons.fire_truck, 'Feuerwehrschlauch'),
      AwardType.improvement => (Icons.trending_up, 'Über sich hinausgewachsen'),
      AwardType.firstRun => (Icons.sailing, 'Jungfernfahrt'),
      AwardType.clockwork => (Icons.av_timer, 'Uhrwerk'),
      AwardType.bottomless => (Icons.sports_bar, 'Fass ohne Boden'),
      AwardType.slowest => (
          Icons.wine_bar,
          isMultiDay ? 'Genießer des Events' : 'Genießer des Abends'
        ),
      AwardType.longestPause => (Icons.pause, 'Denkpause'),
      AwardType.slowdown => (Icons.trending_down, 'Formkurve'),
      AwardType.doubleShot => (Icons.fast_forward, 'Doppelschlag'),
      AwardType.lastRound => (Icons.nightlight, 'Letzte Runde'),
    };
    final (background, foreground) = switch (award.type.tone) {
      AwardTone.high => (cs.primaryContainer, cs.onPrimaryContainer),
      AwardTone.low => (cs.tertiaryContainer, cs.onTertiaryContainer),
    };
    final winner = award.runs.first;

    return SectionCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: background,
            child: Icon(icon, color: foreground),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  keepUnits(describeAward(award)),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                if (award.pauseStartMS case final start?) ...[
                  const SizedBox(height: 12),
                  _PauseCurve(
                    ticks:
                        SessionCalculatorService.parseTicks(winner.valuesJSON),
                    pauseStartMS: start,
                    pauseMS: award.value,
                  ),
                ],
              ],
            ),
          ),
          if (award.userIDs.length == 1) ...[
            const SizedBox(width: 12),
            UserAvatar(
              avatar: winner.userAvatar,
              name: winner.userDisplayName,
              radius: 20,
            ),
          ],
        ],
      ),
    );
  }
}

/// Who did what. The lowlights are about a run, never about drinking little.
@visibleForTesting
String describeAward(RecapAward award) {
  final run = award.runs.first;
  final name = _name(run);
  final size = formatSize(run.volumeML);
  final value = award.value;

  return switch (award.type) {
    AwardType.fireHose => '$name mit ${formatFlow(value)} in der Spitze',
    AwardType.improvement =>
      '$name war ${_percent(value)} schneller als je zuvor: '
          '${formatSeconds(run.durationMS)} ($size)',
    AwardType.firstRun => award.runs.length > 3
        ? '${award.runs.length} Leute haben zum allerersten Mal getrichtert'
        : 'Zum allerersten Mal getrichtert: '
            '${_list([for (final run in award.runs) _name(run)])}',
    AwardType.clockwork =>
      '$name: ${award.runs.length} × $size mit nur '
          '±${formatSeconds(value * _averageMS(award.runs))} Abweichung',
    AwardType.bottomless =>
      '$name: ${formatLiters(value, decimals: 1)} '
          'in ${award.runs.length} Trichterungen',
    AwardType.slowest => '$name ließ sich ${formatSeconds(value)} Zeit ($size)',
    AwardType.longestPause =>
      '$name: ${formatSeconds(value)} Pause mitten im Trichter',
    AwardType.slowdown =>
      '$name: erst ${formatSeconds(run.durationMS)}, am Ende '
          '${formatSeconds(award.runs.last.durationMS)} ($size)',
    AwardType.doubleShot =>
      '$name: nach ${formatDuration(value)} gleich der nächste Trichter',
    AwardType.lastRound => '${formatTime(run.startedAt)}, $name',
  };
}

String _name(Session run) => run.userDisplayName ?? 'Unbekannt';

/// "Max, Anna und Tom"
String _list(List<String> names) => names.length < 2
    ? names.join()
    : '${names.take(names.length - 1).join(', ')} und ${names.last}';

String _percent(double value) =>
    value < 1 ? 'knapp ${formatPercent(1)}' : formatPercent(value.round());

double _averageMS(List<Session> runs) =>
    runs.fold(0, (sum, run) => sum + run.durationMS) / runs.length;

/// How the glass emptied, with the pause marked. The amount instead of the
/// flow: a pause is a flat piece there.
class _PauseCurve extends StatelessWidget {
  const _PauseCurve({
    required this.ticks,
    required this.pauseStartMS,
    required this.pauseMS,
  });

  final List<int> ticks;
  final int pauseStartMS;
  final double pauseMS;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ExcludeSemantics(
      child: SizedBox(
        height: 56,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: ticks.last.toDouble(),
            minY: 0,
            maxY: ticks.length.toDouble(),
            titlesData: const FlTitlesData(show: false),
            gridData: const FlGridData(show: false),
            borderData: FlBorderData(show: false),
            lineTouchData: const LineTouchData(enabled: false),
            rangeAnnotations: RangeAnnotations(
              verticalRangeAnnotations: [
                VerticalRangeAnnotation(
                  x1: pauseStartMS.toDouble(),
                  x2: pauseStartMS + pauseMS,
                  color: cs.tertiaryContainer,
                ),
              ],
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  FlSpot.zero,
                  for (final (i, tick) in ticks.indexed)
                    FlSpot(tick.toDouble(), i + 1),
                ],
                color: cs.primary,
                barWidth: 2,
                dotData: const FlDotData(show: false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
