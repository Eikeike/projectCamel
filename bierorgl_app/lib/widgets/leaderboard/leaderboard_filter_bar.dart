import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/leaderboard.dart';
import '../../models/volume_filter.dart';
import '../../providers.dart';
import '../../providers/leaderboard_filters_provider.dart';

/// Filter chips above the leaderboard (sort, users, volume, event).
class LeaderboardFilterBar extends ConsumerWidget {
  const LeaderboardFilterBar({super.key, required this.isRunsTab});

  /// The sort chip is only shown on the runs tab.
  final bool isRunsTab;

  static const _sortOptions = [
    LeaderboardSort.fastest,
    LeaderboardSort.slowest,
    LeaderboardSort.newest,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = ref.watch(leaderboardFiltersProvider);
    final notifier = ref.read(leaderboardFiltersProvider.notifier);
    // Choices update live when a sync brings new users/events.
    final users = ref.watch(leaderboardUsersProvider).asData?.value ?? const [];
    // With "Ohne Gäste" on, guests can't be picked in the user menu.
    final selectableUsers = filters.registeredOnly
        ? users.where((u) => !u.isGuest).toList()
        : users;
    final events = ref.watch(allEventsProvider).asData?.value ?? const [];
    final colorScheme = Theme.of(context).colorScheme;

    final userLabel = switch (filters.userIDs.length) {
      0 => 'Nutzer',
      1 => users
              .where((u) => u.id == filters.userIDs.first)
              .firstOrNull
              ?.displayName ??
          'Unbekannt',
      final n => '$n Nutzer',
    };
    final selectedEvent =
        events.where((e) => e.id == filters.eventID).firstOrNull;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (isRunsTab) ...[
              _MenuChip<LeaderboardSort>(
                tooltip: 'Sortierung',
                icon: Icons.sort,
                label: filters.sort.label,
                active: true,
                items: [
                  for (final s in _sortOptions)
                    _checkItem(context, s, s.label, s == filters.sort),
                ],
                onSelected: notifier.setSort,
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 24,
                child: VerticalDivider(color: colorScheme.outlineVariant),
              ),
              const SizedBox(width: 8),
            ],
            _MenuChip<String>(
              tooltip: 'Nutzer wählen',
              icon: Icons.group,
              label: userLabel,
              active: filters.userIDs.isNotEmpty,
              onClear: notifier.clearUsers,
              items: [
                for (final u in selectableUsers)
                  CheckedPopupMenuItem(
                    value: u.id,
                    checked: filters.userIDs.contains(u.id),
                    child: Text(u.displayName),
                  ),
              ],
              onSelected: notifier.toggleUser,
            ),
            const SizedBox(width: 8),
            FilterChip(
              tooltip: 'Nur registrierte Nutzer anzeigen',
              avatar: const Icon(Icons.person_off_outlined, size: 18),
              label: const Text('Ohne Gäste'),
              selected: filters.registeredOnly,
              showCheckmark: false,
              onSelected: (value) => notifier.setRegisteredOnly(
                value,
                guestIDs: {
                  for (final u in users)
                    if (u.isGuest) u.id
                },
              ),
            ),
            const SizedBox(width: 8),
            _MenuChip<VolumeFilter>(
              tooltip: 'Volumen filtern',
              icon: Icons.local_drink,
              label: filters.volume == VolumeFilter.all
                  ? 'Volumen'
                  : filters.volume.label,
              active: filters.volume != VolumeFilter.all,
              onClear: () => notifier.setVolume(VolumeFilter.all),
              items: [
                for (final v in VolumeFilter.values)
                  _checkItem(context, v, v.label, v == filters.volume),
              ],
              onSelected: notifier.setVolume,
            ),
            const SizedBox(width: 8),
            _MenuChip<String>(
              tooltip: 'Event filtern',
              icon: Icons.event,
              label: filters.eventID == null
                  ? 'Event'
                  : (selectedEvent?.name ?? 'Event'),
              active: filters.eventID != null,
              onClear: () => notifier.setEvent(null),
              items: [
                for (final e in events)
                  _checkItem(context, e.id, e.name.isNotEmpty ? e.name : 'Event',
                      e.id == filters.eventID),
              ],
              onSelected: notifier.setEvent,
            ),
            if (filters.hasActive)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: IconButton.filledTonal(
                  onPressed: notifier.reset,
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Filter zurücksetzen',
                  visualDensity: VisualDensity.compact,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A menu entry that is bold with a check mark when [selected].
  static PopupMenuItem<T> _checkItem<T>(
      BuildContext context, T value, String text, bool selected) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuItem<T>(
      value: value,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                color: selected ? colorScheme.primary : null,
              ),
            ),
          ),
          if (selected) Icon(Icons.check, color: colorScheme.primary, size: 20),
        ],
      ),
    );
  }
}

/// A chip that opens a popup menu. While [active] and clearable (an
/// [onClear] is given) its trailing icon clears the filter instead.
class _MenuChip<T> extends StatefulWidget {
  const _MenuChip({
    required this.tooltip,
    required this.icon,
    required this.label,
    required this.items,
    required this.onSelected,
    this.active = false,
    this.onClear,
  });

  final String tooltip;
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onClear;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;

  @override
  State<_MenuChip<T>> createState() => _MenuChipState<T>();
}

class _MenuChipState<T> extends State<_MenuChip<T>> {
  final _menuKey = GlobalKey<PopupMenuButtonState<T>>();

  void _open() => _menuKey.currentState?.showButtonMenu();

  @override
  Widget build(BuildContext context) {
    final clearable = widget.active && widget.onClear != null;
    return PopupMenuButton<T>(
      key: _menuKey,
      tooltip: widget.tooltip,
      onSelected: widget.onSelected,
      itemBuilder: (_) => widget.items,
      offset: const Offset(0, 45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InputChip(
        label: Text(widget.label),
        avatar: clearable ? null : Icon(widget.icon, size: 18),
        selected: widget.active,
        showCheckmark: false,
        deleteIcon:
            Icon(clearable ? Icons.close : Icons.arrow_drop_down, size: 18),
        onDeleted: clearable ? widget.onClear : _open,
        onPressed: _open,
      ),
    );
  }
}
