import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/theme/success_colors.dart';

class EventListTile extends StatelessWidget {
  final Event event;
  final VoidCallback? onTap;

  const EventListTile({
    super.key,
    required this.event,
    this.onTap,
  });

  bool get isActive {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final from = event.dateFrom;
    final to = event.dateTo;

    DateTime? start =
        from == null ? null : DateTime(from.year, from.month, from.day);
    DateTime? end = to == null ? null : DateTime(to.year, to.month, to.day);

    // both exist
    if (start != null && end != null) {
      return today.isAtSameMomentAs(start) ||
          today.isAtSameMomentAs(end) ||
          (today.isAfter(start) && today.isBefore(end));
    }

    // only start → already started
    if (start != null) {
      return today.isAtSameMomentAs(start) || today.isAfter(start);
    }

    // only end → still ongoing until that day
    if (end != null) {
      return today.isAtSameMomentAs(end) || today.isBefore(end);
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Its own Material, not ListTile.tileColor: that is painted on the Material
    // of the Scaffold, where the list does not clip it, so tiles scrolled out
    // of the list showed up behind the filters.
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: _ActiveIndicator(isActive: isActive),
        title: Text(
          event.name,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (event.description != null && event.description!.isNotEmpty)
              Text(
                event.description!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            const SizedBox(height: 4),
            Text(_formattedDateRange(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                )),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      ),
    );
  }

  String _formattedDateRange() {
    final from = event.dateFrom;
    final to = event.dateTo;

    if (from == null && to == null) return "No date";

    if (from != null && to != null) return "${formatDate(from)} - ${formatDate(to)}";
    if (from != null) return "From ${formatDate(from)}";
    return "Until ${formatDate(to!)}";
  }
}

class _ActiveIndicator extends StatelessWidget {
  final bool isActive;

  const _ActiveIndicator({required this.isActive});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isActive
            ? SuccessColors.of(context).success
            : Theme.of(context).colorScheme.outline,
      ),
    );
  }
}
