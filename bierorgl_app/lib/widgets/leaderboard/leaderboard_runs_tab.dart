import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/leaderboard.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import '../../providers.dart';
import 'leaderboard_item.dart';
import 'leaderboard_tab_body.dart';
import 'podium_widget.dart';

/// "Läufe" tab: individual runs, sorted by the chosen order.
class LeaderboardRunsTab extends ConsumerWidget {
  const LeaderboardRunsTab({super.key, required this.filters});

  final LeaderboardFilters filters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Session run) => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => SessionScreen(session: run)),
        );

    return LeaderboardTabBody(
      data: ref.watch(leaderboardSessionsProvider(filters)),
      storageKey: 'leaderboard_runs',
      podium: (top3) => PodiumSession(entries: top3, onTap: open),
      item: (session, rank) => LeaderboardItemSession(
        rank: rank,
        session: session,
        onTap: open,
      ),
    );
  }
}
