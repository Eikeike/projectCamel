import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/leaderboard.dart';
import '../../providers.dart';
import 'leaderboard_formatters.dart';
import 'leaderboard_item.dart';
import 'leaderboard_tab_body.dart';
import 'podium_widget.dart';

/// A per-user ranking tab (Ø Zeit, ∑ Anzahl, ∑ Vol.).
class LeaderboardAggregatedTab extends ConsumerWidget {
  const LeaderboardAggregatedTab({
    super.key,
    required this.metric,
    required this.filters,
  });

  final LeaderboardMetric metric;
  final LeaderboardFilters filters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String title(AggregatedLeaderboardEntry e) =>
        e.userDisplayName ?? 'Unbekannt';
    String initial(AggregatedLeaderboardEntry e) =>
        title(e).isNotEmpty ? title(e)[0].toUpperCase() : '?';
    String value(AggregatedLeaderboardEntry e) =>
        LeaderboardFormatter.formatAggregatedValue(e, metric);

    return LeaderboardTabBody(
      data: ref.watch(leaderboardAggregateProvider((metric, filters))),
      storageKey: metric.name,
      podium: (top3) => PodiumWidget<AggregatedLeaderboardEntry>(
        entries: top3,
        getTitle: title,
        getValueText: value,
        getSubtitle: (_) => metric.subtitle,
        getInitial: initial,
      ),
      item: (entry, rank) => LeaderboardItem<AggregatedLeaderboardEntry>(
        rank: rank,
        entry: entry,
        getTitle: title,
        getSubtitle: (_) => metric.subtitle,
        getTrailing: value,
        getInitial: initial,
      ),
    );
  }
}
