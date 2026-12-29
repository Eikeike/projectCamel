import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/widgets/section.dart';

/// When the runs were. An event of several days starts with one bar per day
/// and lets the reader pick a day to see its hours.
class RecapTimeline extends StatefulWidget {
  const RecapTimeline({super.key, required this.recap});

  final EventRecap recap;

  @override
  State<RecapTimeline> createState() => _RecapTimelineState();
}

class _RecapTimelineState extends State<RecapTimeline> {
  /// The chosen day, null for all of them.
  DateTime? _date;

  @override
  Widget build(BuildContext context) {
    final recap = widget.recap;
    // The chosen day can disappear when its runs are deleted.
    final day = recap.isMultiDay
        ? recap.days.where((day) => day.date == _date).firstOrNull
        : recap.days.single;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Zeitverlauf'),
        const SizedBox(height: 12),
        if (recap.isMultiDay) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip('Gesamt', null, isSelected: day == null),
                for (final other in recap.days)
                  _chip(formatShortDay(other.date), other.date,
                      isSelected: other == day),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        SectionCard(
          padding: const EdgeInsets.all(16),
          child: day == null ? _allDays(recap) : _hoursOf(day),
        ),
      ],
    );
  }

  Widget _chip(String label, DateTime? date, {required bool isSelected}) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: isSelected,
          showCheckmark: false,
          onSelected: (_) => setState(() => _date = date),
        ),
      );

  Widget _allDays(EventRecap recap) {
    final strongest = recap.strongestDay!.date;
    // Within a week the weekday is enough.
    final isLong =
        recap.days.last.date.difference(recap.days.first.date).inDays >= 7;

    return _Chart(
      bars: [
        for (final day in recap.days)
          (label: formatShortDay(day.date), count: day.runCount),
      ],
      labelWidth: 56,
      notes: [
        'Stärkster Tag: ${formatWeekday(strongest)}'
            '${isLong ? ', ${strongest.day}.${strongest.month}.' : ''}',
      ],
    );
  }

  Widget _hoursOf(RecapDay day) {
    final primetime = day.primetimeHour;
    final slowdown = day.slowdownPercent;

    return _Chart(
      bars: [
        for (final (i, count) in day.runsPerHour.indexed)
          (label: formatHour((day.firstHour + i) % 24), count: count),
      ],
      labelWidth: 40,
      notes: [
        'Primetime ${formatHour(primetime)}–${formatHour(primetime + 1)} Uhr',
        if (slowdown != null)
          'Gegen Ende ${formatPercent(slowdown.round())} langsamer',
      ],
    );
  }
}

/// Bars with their number on top, and what stands out below.
class _Chart extends StatelessWidget {
  const _Chart({
    required this.bars,
    required this.labelWidth,
    required this.notes,
  });

  final List<({String label, int count})> bars;

  /// The space a label below needs. If it gets tight, some are left out.
  final double labelWidth;
  final List<String> notes;

  /// The chart in words, for screen readers.
  String get _summary =>
      [for (final bar in bars) '${bar.label}: ${bar.count}'].join(', ');

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A single bar can't be compared with anything.
          if (bars.length > 1) ...[
            Semantics(
              label: _summary,
              excludeSemantics: true,
              child: SizedBox(
                height: 160,
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      _bars(context, constraints.maxWidth),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          for (final note in notes) Text(note),
        ],
      );

  Widget _bars(BuildContext context, double width) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final labelEvery =
        max(1, (bars.length * labelWidth * textScale / width).ceil());
    final highest = bars.map((bar) => bar.count).reduce(max);

    return BarChart(
      // A new chart for new data: fl_chart fails to animate the numbers on
      // the bars when the number of bars changes.
      key: ValueKey(_summary),
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        // Room for the number on the highest bar.
        maxY: highest * 1.2,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(
          show: true,
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        titlesData: FlTitlesData(
          leftTitles: const AxisTitles(),
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24 * textScale,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                return SideTitleWidget(
                  axisSide: meta.axisSide,
                  space: 6,
                  child: Text(
                    index % labelEvery == 0 ? bars[index].label : '',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                );
              },
            ),
          ),
        ),
        // The numbers on the bars are tooltips that are always visible.
        barTouchData: BarTouchData(
          enabled: false,
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => Colors.transparent,
            tooltipPadding: EdgeInsets.zero,
            tooltipMargin: 2,
            getTooltipItem: (_, index, __, ___) => BarTooltipItem(
              '${bars[index].count}',
              theme.textTheme.labelSmall!.copyWith(color: cs.onSurface),
            ),
          ),
        ),
        barGroups: [
          for (final (i, bar) in bars.indexed)
            BarChartGroupData(
              x: i,
              showingTooltipIndicators: [if (bar.count > 0) 0],
              barRods: [
                BarChartRodData(
                  toY: bar.count.toDouble(),
                  width: (width / bars.length * 0.6).clamp(4, 24),
                  color: cs.primary,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
