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

  /// Called with what was searched for, the name if nobody was found.
  final ValueChanged<String>? onAddGuest;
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
        emptyText: 'Noch keine Personen',
        // Not editing and no user: the run belongs to a deleted account.
        noneText: deletedUserLabel,
        action: onAddGuest == null
            ? null
            : (label: 'Neuer Gast...', onTap: onAddGuest!),
        searchHint: 'Name suchen',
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

/// A labelled dropdown that shows plain text when not editing. With a
/// [searchHint] it opens a list with a search field instead.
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
    this.searchHint,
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

  /// An extra first entry that runs a callback instead of selecting. It gets
  /// what was searched for, empty without a search.
  final ({String label, ValueChanged<String> onTap})? action;

  /// The hint of the search field, null for a plain dropdown.
  final String? searchHint;

  static const _actionValue = '__action__';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = items.where((i) => idOf(i) == selectedId).firstOrNull;

    final field = InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        enabled: isEditing,
      ),
      child: isEditing
          ? (searchHint == null
              ? _dropdown(context, selected)
              : _searchable(context, selected))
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
    if (!isEditing || searchHint == null) return field;

    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () => _search(context),
          child: field,
        ),
      ),
    );
  }

  /// Looks like the dropdown.
  Widget _searchable(BuildContext context, T? selected) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Row(
        children: [
          Expanded(
            child: Text(
              selected == null ? hint : textOf(selected),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: selected == null ? theme.hintColor : null),
            ),
          ),
          Icon(Icons.arrow_drop_down,
              color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }

  Future<void> _search(BuildContext context) async {
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      // Leaves room above it, to tap there and close it.
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.9,
        child: _SearchSheet(
          entries: [
            for (final item in items) (id: idOf(item), text: textOf(item)),
          ],
          selectedId: selectedId,
          hint: searchHint!,
          emptyText: emptyText,
          actionLabel: action?.label,
        ),
      ),
    );
    switch (choice) {
      case _Entry(:final id):
        onChanged(id);
      case _Action(:final query):
        action!.onTap(query);
      case null: // closed without choosing
    }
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
            value == _actionValue ? action!.onTap('') : onChanged(value),
      ),
    );
  }
}

/// What was tapped in a [_SearchSheet].
sealed class _Choice {}

class _Entry extends _Choice {
  _Entry(this.id);

  final String id;
}

class _Action extends _Choice {
  _Action(this.query);

  final String query;
}

/// A list that gets shorter while typing. The action stays on top, whatever
/// the search finds.
class _SearchSheet extends StatefulWidget {
  const _SearchSheet({
    required this.entries,
    required this.selectedId,
    required this.hint,
    required this.emptyText,
    required this.actionLabel,
  });

  final List<({String id, String text})> entries;
  final String? selectedId;
  final String hint;
  final String emptyText;
  final String? actionLabel;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final query = _controller.text.trim();
    final found = [
      for (final entry in widget.entries)
        if (entry.text.toLowerCase().contains(query.toLowerCase())) entry,
    ];

    return Padding(
      // Above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _controller,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: widget.hint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: 'Suche leeren',
                        onPressed: () => setState(_controller.clear),
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (widget.actionLabel case final label?)
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(label),
              onTap: () => Navigator.pop(context, _Action(query)),
            ),
          Expanded(
            child: found.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      query.isEmpty
                          ? widget.emptyText
                          : 'Keine Treffer für „$query“',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    itemCount: found.length,
                    itemBuilder: (context, i) {
                      final (:id, :text) = found[i];
                      final isSelected = id == widget.selectedId;
                      return ListTile(
                        title: Text(text),
                        selected: isSelected,
                        trailing: isSelected ? const Icon(Icons.check) : null,
                        onTap: () => Navigator.pop(context, _Entry(id)),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
