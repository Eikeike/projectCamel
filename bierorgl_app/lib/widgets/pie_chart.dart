import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
// WICHTIG: Pfad zu deinem Session Model anpassen!
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/volume_filter.dart';
import './indicator.dart';

class PieChartSample2 extends ConsumerStatefulWidget {
  // 1. Hier fügen wir die Variable hinzu
  final List<Session> sessions;

  const PieChartSample2({
    super.key,
    required this.sessions, // 2. Und machen sie im Konstruktor zur Pflicht
  });

  @override
  ConsumerState<PieChartSample2> createState() => _PieChart2State();
}

class _PieChart2State extends ConsumerState<PieChartSample2> {
  int touchedIndex = -1;

  @override
  Widget build(BuildContext context) {
    // Falls keine Sessions da sind, leeren Container oder Text zeigen
    if (widget.sessions.isEmpty) {
      return const SizedBox(
          height: 200, child: Center(child: Text("Keine Daten")));
    }

    return AspectRatio(
      aspectRatio: 1.3,
      child: Row(
        children: <Widget>[
          const SizedBox(height: 18),
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: PieChart(
                PieChartData(
                  pieTouchData: PieTouchData(
                    touchCallback: (FlTouchEvent event, pieTouchResponse) {
                      setState(() {
                        if (!event.isInterestedForInteractions ||
                            pieTouchResponse == null ||
                            pieTouchResponse.touchedSection == null) {
                          touchedIndex = -1;
                          return;
                        }
                        touchedIndex = pieTouchResponse
                            .touchedSection!.touchedSectionIndex;
                      });
                    },
                  ),
                  borderData: FlBorderData(show: false),
                  sectionsSpace: 2,
                  centerSpaceRadius: 40,
                  // Aufruf unserer dynamischen Sektionen
                  sections: showingSections(),
                ),
              ),
            ),
          ),
          // Legende
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (final slice in _slices(context)) ...[
                Indicator(
                    color: slice.color, text: slice.label, isSquare: true),
                const SizedBox(height: 4),
              ],
              const SizedBox(height: 14),
            ],
          ),
          const SizedBox(width: 28),
        ],
      ),
    );
  }

  /// One slice per standard size plus one for everything else.
  List<({String label, int count, Color color})> _slices(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colors = [
      cs.primaryContainer,
      cs.secondaryContainer,
      cs.tertiaryContainer,
    ];
    int count(bool Function(int ml) matches) =>
        widget.sessions.where((s) => matches(s.volumeML)).length;

    return [
      for (final (i, size) in VolumeFilter.sizes.indexed)
        (
          label: size.label,
          count: count((ml) => ml == size.ml),
          color: colors[i % colors.length],
        ),
      (
        label: 'Andere',
        count: count((ml) => !VolumeFilter.isStandardSize(ml)),
        color: cs.surfaceContainerHighest,
      ),
    ];
  }

  List<PieChartSectionData> showingSections() {
    // Gesamtanzahl für die Prozentrechnung
    final total = widget.sessions.length;
    final data = _slices(context);

    return List.generate(data.length, (i) {
      final isTouched = i == touchedIndex;
      final textTheme = Theme.of(context).textTheme;
      final titleStyle =
          isTouched ? textTheme.headlineSmall : textTheme.titleMedium;
      final radius = isTouched ? 60.0 : 50.0;

      final item = data[i];
      final double val = item.count.toDouble();

      // --- HIER IST DIE ÄNDERUNG ---

      // Berechnung der Prozentzahl
      // Wenn total 0 ist (sollte durch den check im build nicht passieren), fangen wir es ab.
      final double percentage = total > 0 ? (val / total * 100) : 0;

      // Titel formatieren: Keine Nachkommastellen (toStringAsFixed(0)) und "%" anhängen
      final String title = val > 0 ? formatPercent(percentage) : '';

      // -----------------------------

      return PieChartSectionData(
        color: item.color,
        value: val,
        title: title, // Jetzt steht hier z.B. "40 %"
        radius: radius,
        titleStyle: titleStyle?.copyWith(
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      );
    });
  }
}
