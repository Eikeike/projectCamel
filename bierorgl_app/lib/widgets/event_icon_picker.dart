import 'package:flutter/material.dart';
import 'package:project_camel/models/event_icon.dart';

/// All icons an event can have, one of them is selected.
class EventIconPicker extends StatelessWidget {
  const EventIconPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final EventIcon selected;
  final ValueChanged<EventIcon> onChanged;

  @override
  Widget build(BuildContext context) {
    return GridView(
      // Part of a form that scrolls as a whole.
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        // The icon and two lines of text, however large the text is.
        mainAxisExtent: 52 + MediaQuery.textScalerOf(context).scale(32),
      ),
      children: [
        for (final icon in EventIcon.values)
          _IconTile(
            icon: icon,
            isSelected: icon == selected,
            onTap: () => onChanged(icon),
          ),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final EventIcon icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final color = isSelected ? cs.onPrimaryContainer : cs.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? cs.primaryContainer : cs.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: isSelected
              ? BorderSide(color: cs.primary, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              children: [
                Icon(icon.data, size: 28, fill: 1, color: color),
                const SizedBox(height: 4),
                Expanded(
                  child: Center(
                    child: Text(
                      icon.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(color: color),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
