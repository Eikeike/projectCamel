import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/theme/success_colors.dart';

/// Name, date and description of an event, at the top of its details.
class EventHeader extends StatelessWidget {
  const EventHeader({super.key, required this.event, this.isRunning = false});

  final Event event;

  /// Marks the page as an interim result.
  final bool isRunning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dates = formatDateRange(event.dateFrom, event.dateTo);
    final description = event.description ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          event.name,
          style: theme.textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        if (dates != null) ...[
          const SizedBox(height: 4),
          Text(
            dates,
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
        if (isRunning) ...[
          const SizedBox(height: 12),
          const _InterimBadge(),
        ],
        if (description.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(description, style: theme.textTheme.bodyLarge),
        ],
      ],
    );
  }
}

class _InterimBadge extends StatelessWidget {
  const _InterimBadge();

  @override
  Widget build(BuildContext context) {
    final colors = SuccessColors.of(context);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.success,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(
          'Zwischenstand',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: colors.onSuccess, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
