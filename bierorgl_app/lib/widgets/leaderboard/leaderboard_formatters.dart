import 'package:intl/intl.dart';
import '../../models/leaderboard.dart';
import '../../models/session.dart';

/// Formatters for leaderboard displays
class LeaderboardFormatter {
  /// Milliseconds as seconds, e.g. "1.23s".
  static String formatDurationMS(int milliseconds) {
    return '${(milliseconds / 1000).toStringAsFixed(2)}s';
  }

  /// Runs tab subtitle, e.g. "0.50 L • 12.01.2026".
  static String formatRunsSubtitle(Session session) {
    final date = DateFormat('dd.MM.yyyy').format(session.startedAt.toLocal());
    return '${session.volumeLiters.toStringAsFixed(2)} L • $date';
  }

  /// The value of a per-user ranking entry.
  static String formatAggregatedValue(
    AggregatedLeaderboardEntry entry,
    LeaderboardMetric metric,
  ) {
    final value = entry.value.toInt();
    return switch (metric) {
      LeaderboardMetric.avgTime => '${(value / 1000).toStringAsFixed(2)}s',
      LeaderboardMetric.count => '${value}x',
      LeaderboardMetric.volume => '${(value / 1000).toStringAsFixed(1)} L',
    };
  }
}
