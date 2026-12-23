import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'leaderboard_list_item_container.dart';

/// Layout shared by all leaderboard tabs: loading / error / empty states,
/// then a podium for the top 3 followed by the full ranked list.
class LeaderboardTabBody<T> extends StatelessWidget {
  const LeaderboardTabBody({
    super.key,
    required this.data,
    required this.storageKey,
    required this.podium,
    required this.item,
  });

  final AsyncValue<List<T>> data;

  /// Keeps each tab's scroll position.
  final String storageKey;
  final Widget Function(List<T> top3) podium;
  final Widget Function(T entry, int rank) item;

  @override
  Widget build(BuildContext context) {
    return data.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) {
        debugPrint('Leaderboard error: $error');
        return _message(context, Icons.error_outline,
            'Fehler beim Laden des Leaderboards',
            color: Theme.of(context).colorScheme.error);
      },
      data: (entries) {
        if (entries.isEmpty) {
          return _message(context, Icons.filter_list_off, 'Keine Ergebnisse');
        }
        return CustomScrollView(
          key: PageStorageKey(storageKey),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                child: podium(entries.take(3).toList()),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => LeaderboardListItemContainer(
                    index: index,
                    totalCount: entries.length,
                    child: item(entries[index], index + 1),
                  ),
                  childCount: entries.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static Widget _message(BuildContext context, IconData icon, String text,
      {Color? color}) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64, color: color ?? theme.colorScheme.outline),
          const SizedBox(height: 16),
          Text(text, style: theme.textTheme.titleMedium),
        ],
      ),
    );
  }
}
