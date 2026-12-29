import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/widgets/event_avatar.dart';

class EventListTile extends StatelessWidget {
  final Event event;

  /// Shows a green ring around the icon.
  final bool isActive;
  final VoidCallback? onTap;

  const EventListTile({
    super.key,
    required this.event,
    required this.isActive,
    this.onTap,
  });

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
        // The avatar is where SessionListTile has it, in the same size.
        leading: EventAvatar(icon: event.icon, radius: 20, isActive: isActive),
        horizontalTitleGap: 12,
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
