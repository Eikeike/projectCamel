import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/leaderboard.dart';
import '../providers/leaderboard_filters_provider.dart';
import '../widgets/leaderboard/leaderboard_filter_bar.dart';
import '../widgets/leaderboard/leaderboard_runs_tab.dart';
import '../widgets/leaderboard/leaderboard_aggregated_tab.dart';

class LeaderboardScreen extends ConsumerStatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  ConsumerState<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends ConsumerState<LeaderboardScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_handleTabSelection);
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabSelection);
    _tabController.dispose();
    super.dispose();
  }

  void _handleTabSelection() {
    if (_tabController.indexIsChanging ||
        _tabController.index != _tabController.previousIndex) {
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final filters = ref.watch(leaderboardFiltersProvider);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        title: Text('Leaderboard',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: colorScheme.primary)),
        centerTitle: true,
        backgroundColor: colorScheme.surface,
        scrolledUnderElevation: 0,
        bottom: TabBar(
          controller: _tabController,
          isScrollable: false,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: Colors.transparent,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.normal),
          tabs: const [
            Tab(text: "Läufe"),
            Tab(text: "Ø Zeit"),
            Tab(text: "∑ Anzahl"),
            Tab(text: "∑ Vol."),
          ],
        ),
      ),
      body: Column(
        children: [
          LeaderboardFilterBar(isRunsTab: _tabController.index == 0),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                LeaderboardRunsTab(filters: filters),
                for (final metric in LeaderboardMetric.values)
                  LeaderboardAggregatedTab(metric: metric, filters: filters),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
