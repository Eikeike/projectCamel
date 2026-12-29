import 'package:flutter/material.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/models/user.dart';

/// "Gruppe" field of the run form.
class GroupSelectionField extends StatelessWidget {
  const GroupSelectionField({
    super.key,
    required this.groups,
    required this.selectedGroupID,
    required this.onChanged,
    this.isEditing = true,
  });

  final List<AppGroup> groups;
  final String? selectedGroupID;
  final ValueChanged<String> onChanged;
  final bool isEditing;

  @override
  Widget build(BuildContext context) => _SelectionField<AppGroup>(
        label: 'Gruppe',
        items: groups,
        idOf: (g) => g.id,
        textOf: (g) => g.name,
        selectedId: selectedGroupID,
        onChanged: (id) => id == null ? null : onChanged(id),
        isEditing: isEditing,
        hint: 'Gruppe wählen',
        emptyText: 'Keine Gruppen',
        noneText: 'Keine Gruppe',
      );
}

/// "Getrichtert von" field of the run form.
class UserSelectionField extends StatelessWidget {
  const UserSelectionField({
    super.key,
    required this.users,
    required this.selectedUserID,
    required this.onChanged,
    this.onAddGuest,
    this.isEditing = true,
  });

  final List<User> users;
  final String? selectedUserID;
  final ValueChanged<String?> onChanged;
  final VoidCallback? onAddGuest;
  final bool isEditing;

  @override
  Widget build(BuildContext context) => _SelectionField<User>(
        label: 'Getrichtert von',
        items: users,
        idOf: (u) => u.id,
        textOf: (u) => u.displayName,
        selectedId: selectedUserID,
        onChanged: onChanged,
        isEditing: isEditing,
        hint: 'User wählen',
        emptyText: 'Lade Benutzer...',
        // Not editing and no user: the run belongs to a deleted account.
        noneText: deletedUserLabel,
        action: onAddGuest == null
            ? null
            : (label: 'Neuer Gast...', onTap: onAddGuest!),
      );
}

/// "Event" field of the run form. "Kein Event" selects null.
class EventSelectionField extends StatelessWidget {
  const EventSelectionField({
    super.key,
    required this.events,
    required this.selectedEventID,
    required this.onChanged,
    this.isEditing = true,
  });

  final List<Event> events;
  final String? selectedEventID;

  /// Called with null when "Kein Event" is picked.
  final ValueChanged<String?> onChanged;
  final bool isEditing;

  @override
  Widget build(BuildContext context) => _SelectionField<Event>(
        label: 'Event',
        items: events,
        idOf: (e) => e.id,
        textOf: (e) => e.name.isNotEmpty ? e.name : 'Unbekannt',
        selectedId: selectedEventID,
        onChanged: onChanged,
        isEditing: isEditing,
        hint: 'Kein Event',
        emptyText: 'Keine Events verfügbar',
        noneText: 'Kein Event',
        noneOption: 'Kein Event',
      );
}

/// A labelled dropdown that shows plain text when not editing.
class _SelectionField<T> extends StatelessWidget {
  const _SelectionField({
    super.key,
    required this.label,
    required this.items,
    required this.idOf,
    required this.textOf,
    required this.selectedId,
    required this.onChanged,
    required this.isEditing,
    required this.hint,
    required this.emptyText,
    required this.noneText,
    this.noneOption,
    this.action,
  });

  final String label;
  final List<T> items;
  final String Function(T) idOf;
  final String Function(T) textOf;
  final String? selectedId;
  final ValueChanged<String?> onChanged;
  final bool isEditing;
  final String hint;

  /// Shown instead of the dropdown when there is nothing to choose from.
  final String emptyText;

  /// Read-only text when nothing is selected.
  final String noneText;

  /// If set, a first entry with this text that selects null.
  final String? noneOption;

  /// An extra first entry that runs a callback instead of selecting.
  final ({String label, VoidCallback onTap})? action;

  static const _actionValue = '__action__';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = items.where((i) => idOf(i) == selectedId).firstOrNull;

    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        enabled: isEditing,
      ),
      child: isEditing
          ? _dropdown(context, selected)
          : Text(
              selected != null
                  ? textOf(selected)
                  : (selectedId == null ? noneText : 'Unbekannt'),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.38),
                // Regular weight, so it looks exactly like a disabled TextField.
                fontWeight: FontWeight.w400,
              ),
            ),
    );
  }

  Widget _dropdown(BuildContext context, T? selected) {
    if (items.isEmpty && action == null) {
      return Text(emptyText,
          style:
              TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant));
    }
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        isExpanded: true,
        value: selected == null ? null : idOf(selected),
        hint: Text(hint),
        items: [
          if (action != null)
            DropdownMenuItem(
              value: _actionValue,
              child: Row(
                children: [
                  const Icon(Icons.add, size: 18),
                  const SizedBox(width: 8),
                  Text(action!.label,
                      style: const TextStyle(fontStyle: FontStyle.italic)),
                ],
              ),
            ),
          if (noneOption != null)
            DropdownMenuItem(value: null, child: Text(noneOption!)),
          for (final item in items)
            DropdownMenuItem(value: idOf(item), child: Text(textOf(item))),
        ],
        onChanged: (value) =>
            value == _actionValue ? action!.onTap() : onChanged(value),
      ),
    );
  }
}
