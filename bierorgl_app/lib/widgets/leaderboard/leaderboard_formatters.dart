import '../../core/formatters.dart';
import '../../models/leaderboard.dart';
import '../../models/session.dart';

/// Formatters for leaderboard displays
class LeaderboardFormatter {
  /// Runs tab subtitle, e.g. "0.50 L • 12.01.2026".
  static String formatRunsSubtitle(Session session) =>
      '${formatLiters(session.volumeML)} • ${formatDate(session.startedAt)}';

  /// The value of a per-user ranking entry.
  static String formatAggregatedValue(
    AggregatedLeaderboardEntry entry,
    LeaderboardMetric metric,
  ) {
    final value = entry.value.toInt();
    return switch (metric) {
      LeaderboardMetric.avgTime => formatSeconds(value),
      LeaderboardMetric.count => '${value}x',
      LeaderboardMetric.volume => formatLiters(value, decimals: 1),
    };
  }
}
