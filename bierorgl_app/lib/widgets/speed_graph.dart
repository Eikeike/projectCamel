import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/services/session_calculator_service.dart';

class SessionChart extends StatelessWidget {
  /// See SessionCalculatorService.flowCurve. Nothing is shown if it's empty.
  final List<FlowPoint> curve;

  const SessionChart({super.key, required this.curve});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (curve.isEmpty) return const SizedBox.shrink();

    final double maxFlow = SessionCalculatorService.peakFlow(curve);
    final double maxVol = curve.last.volumeL;
    final double maxTime = curve.last.timeS;
    final double yLeftMax = maxFlow * 1.2;
    final double yRightMax = maxVol * 1.2;
    final flowSpots = [for (final p in curve) FlSpot(p.timeS, p.flow)];
    // Scaled to the flow axis; the right axis shows the real volume.
    final normalizedVolumeSpots = [
      const FlSpot(0, 0),
      for (final p in curve)
        FlSpot(p.timeS, (p.volumeL / yRightMax) * yLeftMax),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildLegend(theme),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            // So schmal wie möglich, aber "0.00 L/s" muss in eine Zeile passen
            const double sideSize = 52.0;

            return Padding(
              // Kleineres Padding zum Bildschirmrand
              padding: const EdgeInsets.symmetric(horizontal: 0),
              child: SizedBox(
                height: 320, // Etwas mehr Höhe für die X-Achse
                width: constraints.maxWidth,
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: maxTime,
                    minY: 0,
                    maxY: yLeftMax,
                    lineTouchData: _buildTouchData(theme, yLeftMax, yRightMax),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: yLeftMax / 5,
                      getDrawingHorizontalLine: (v) => FlLine(
                        color: theme.colorScheme.onSurface.withOpacity(0.08),
                        strokeWidth: 1,
                      ),
                    ),
                    titlesData: FlTitlesData(
                      show: true,
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: sideSize,
                          interval: yLeftMax / 5,
                          getTitlesWidget: (v, m) => SideTitleWidget(
                            axisSide: m.axisSide,
                            space: 4,
                            child: Text(formatFlow(v),
                                style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                      rightTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: sideSize,
                          interval: yLeftMax / 5,
                          getTitlesWidget: (v, m) {
                            double realVol = (v / yLeftMax) * yRightMax;
                            return SideTitleWidget(
                              axisSide: m.axisSide,
                              space: 4,
                              child: Text(
                                  formatLiters(realVol * 1000, decimals: 1),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.tertiary,
                                      fontWeight: FontWeight.bold)),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize:
                              32, // RESERVIERTER PLATZ FÜR DIE X-ACHSE
                          interval: maxTime / 5,
                          getTitlesWidget: (v, m) => SideTitleWidget(
                            axisSide: m.axisSide,
                            space: 8,
                            child: Text('${v.toStringAsFixed(1)}${unitSpace}s',
                                style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurface
                                        .withOpacity(0.5))),
                          ),
                        ),
                      ),
                      topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false)),
                    ),
                    borderData: FlBorderData(show: false),
                    lineBarsData: [
                      LineChartBarData(
                        spots: normalizedVolumeSpots,
                        isCurved: true,
                        color: theme.colorScheme.tertiary,
                        //dashArray: [5, 10],
                        barWidth: 2,
                        dotData: const FlDotData(show: false),
                      ),
                      LineChartBarData(
                        spots: flowSpots,
                        isCurved: true,
                        color: theme.colorScheme.primary,
                        barWidth: 3,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                            show: true,
                            color: theme.colorScheme.primary.withOpacity(0.1)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // Die Hilfsmethoden bleiben identisch...
  Widget _buildLegend(ThemeData theme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _indicator(theme.colorScheme.primary, "Flow [L/s]", theme),
        const SizedBox(width: 24),
        _indicator(theme.colorScheme.tertiary, "Volumen [L]", theme),
      ],
    );
  }

  Widget _indicator(Color c, String t, ThemeData theme) => Row(children: [
        Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Text(t,
            style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.bold)),
      ]);

  LineTouchData _buildTouchData(
      ThemeData theme, double yLeftMax, double yRightMax) {
    return LineTouchData(
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (spot) => theme.colorScheme.surfaceContainerHigh,
        getTooltipItems: (spots) => spots.map((s) {
          // FLOW Linie
          if (s.barIndex == 1) {
            return LineTooltipItem(
              formatFlow(s.y, decimals: 3),
              TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            );
          }

          // VOLUMEN Linie
          double realVol = (s.y / yLeftMax) * yRightMax;
          return LineTooltipItem(
            formatLiters(realVol * 1000, decimals: 3),
            TextStyle(
              color: theme.colorScheme.tertiary,
              fontWeight: FontWeight.bold,
            ),
          );
        }).toList(),
      ),
    );
  }
}
