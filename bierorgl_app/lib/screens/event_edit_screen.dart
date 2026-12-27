import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';
import 'package:intl/intl.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/widgets/location_picker.dart';
import 'package:project_camel/widgets/session_list.dart';

class EventEditScreen extends ConsumerStatefulWidget {
  final Event? event;
  const EventEditScreen({super.key, this.event});

  @override
  ConsumerState<EventEditScreen> createState() => _EventEditScreenState();
}

class _EventEditScreenState extends ConsumerState<EventEditScreen> {
  late TextEditingController _nameController;
  late TextEditingController _descController;
  late TextEditingController _dateFromController;
  late TextEditingController _dateToController;

  LatLng? _selectedLocation;

  final _dateFmt = DateFormat('dd.MM.yyyy');

  late bool _isEditing;

  @override
  void initState() {
    super.initState();
    _isEditing = widget.event == null;
    _resetFieldsFromEvent();
  }

  void _resetFieldsFromEvent() {
    final e = widget.event;

    _nameController = TextEditingController(text: e?.name ?? '');
    _descController = TextEditingController(text: e?.description ?? '');

    // FIX 1: .toLocal() hinzufügen für korrekte Anzeige
    _dateFromController = TextEditingController(
        text:
            e?.dateFrom != null ? _dateFmt.format(e!.dateFrom!.toLocal()) : '');
    _dateToController = TextEditingController(
        text: e?.dateTo != null ? _dateFmt.format(e!.dateTo!.toLocal()) : '');

    if (e?.latitude != null && e?.longitude != null) {
      _selectedLocation = LatLng(e!.latitude!, e.longitude!);
    } else {
      _selectedLocation = null;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _dateFromController.dispose();
    _dateToController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(TextEditingController controller) async {
    DateTime initial = DateTime.now();
    try {
      if (controller.text.isNotEmpty) {
        initial = _dateFmt.parse(controller.text);
      }
    } catch (_) {}

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1970),
      lastDate: DateTime(2100),
    );

    if (picked != null) {
      controller.text = _dateFmt.format(picked);
    }
  }

  void _enterEditMode() {
    setState(() => _isEditing = true);
  }

  void _cancelEdit() {
    if (widget.event == null) {
      if (mounted) Navigator.pop(context);
      return;
    }

    setState(() {
      final e = widget.event!;
      _nameController.text = e.name;
      _descController.text = e.description ?? '';

      // FIX 2: Auch hier .toLocal() beim Abbrechen
      _dateFromController.text =
          e.dateFrom != null ? _dateFmt.format(e.dateFrom!.toLocal()) : '';
      _dateToController.text =
          e.dateTo != null ? _dateFmt.format(e.dateTo!.toLocal()) : '';

      if (e.latitude != null && e.longitude != null) {
        _selectedLocation = LatLng(e.latitude!, e.longitude!);
      } else {
        _selectedLocation = null;
      }

      _isEditing = false;
    });
  }

  // FIX 3: Robustes Parsing mit 12:00 Uhr UTC Trick
  DateTime? _parseDate(String text) {
    if (text.isEmpty) return null;
    try {
      // Parse String zu lokalem Datum (00:00 Uhr)
      final localDate = _dateFmt.parse(text);

      // Erstelle UTC Datum um 12:00 Uhr mittags
      // Dies verhindert Datumsverschiebung durch Zeitzonen
      return DateTime.utc(
        localDate.year,
        localDate.month,
        localDate.day,
        12,
        0,
        0,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    final theme = Theme.of(context);

    if (_nameController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Name fehlt!'),
        backgroundColor: theme.colorScheme.error,
      ));
      return;
    }

    final id = widget.event?.id ?? const Uuid().v4();

    final event = Event(
      id: id,
      name: _nameController.text,
      description:
          _descController.text.isNotEmpty ? _descController.text : null,
      dateFrom: _parseDate(_dateFromController.text),
      dateTo: _parseDate(_dateToController.text),
      latitude: _selectedLocation?.latitude,
      longitude: _selectedLocation?.longitude,
      // The server sets the creator itself; keeping it locally lets the
      // creator edit the event before the first sync.
      createdBy:
          widget.event?.createdBy ?? ref.read(authControllerProvider).userId,
    );

    await ref.read(eventRepositoryProvider).saveEventForSync(event);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            widget.event == null ? 'Event erstellt' : 'Änderungen gespeichert'),
        backgroundColor: theme.colorScheme.primary,
      ));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Only the creator or an admin; the server enforces the same rule.
    final canEdit = widget.event == null ||
        ref.watch(authControllerProvider).canModifyEvent(widget.event!);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.event == null
            ? 'Neues Event'
            : (_isEditing ? 'Event bearbeiten' : 'Event ansehen')),
        actions: [
          if (widget.event != null && !_isEditing && canEdit)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Bearbeiten',
              onPressed: _enterEditMode,
            ),
          if (widget.event != null && _isEditing)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Abbrechen',
              onPressed: _cancelEdit,
            ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _nameController,
                    readOnly: !_isEditing,
                    enabled: _isEditing,
                    decoration: const InputDecoration(
                      labelText: 'Event Name',
                      hintText: 'Z.B. Sommerfest 2026',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _descController,
                    readOnly: !_isEditing,
                    enabled: _isEditing,
                    maxLines: 4,
                    minLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Beschreibung',
                      hintText: 'Kurze Beschreibung (optional)',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _dateFromController,
                          readOnly: true,
                          enabled: _isEditing,
                          onTap: _isEditing
                              ? () => _selectDate(_dateFromController)
                              : null,
                          decoration: InputDecoration(
                            labelText: 'Von (Datum)',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.date_range),
                              onPressed: _isEditing
                                  ? () => _selectDate(_dateFromController)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _dateToController,
                          readOnly: true,
                          enabled: _isEditing,
                          onTap: _isEditing
                              ? () => _selectDate(_dateToController)
                              : null,
                          decoration: InputDecoration(
                            labelText: 'Bis (Datum)',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.date_range),
                              onPressed: _isEditing
                                  ? () => _selectDate(_dateToController)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text('Veranstaltungsort',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  LocationPicker(
                    location: _selectedLocation,
                    isEditing: _isEditing,
                    // Like a new run does (#42).
                    locateOnStart: widget.event == null,
                    height: 300,
                    onChanged: (point) =>
                        setState(() => _selectedLocation = point),
                  ),
                  const SizedBox(height: 24),
                  if (_isEditing) ...[
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _save,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            widget.event == null ? 'Event erstellen' : 'Speichern',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (widget.event != null && _isEditing)
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: _delete,
                        child: Text(
                          'Löschen',
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (!_isEditing && widget.event != null)
            SliverPadding(
              padding: const EdgeInsets.all(16),
              sliver: _buildSessionHistory(),
            ),
        ],
      ),
    );
  }

  /// A sliver, see [SliverSessionList].
  Widget _buildSessionHistory() {
    final eventSessionsAsync =
        ref.watch(sessionsByEventIDProvider(widget.event!.id));
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Verlauf',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
        ),
        eventSessionsAsync.when(
          loading: () => SliverToBoxAdapter(
            child: Center(child: CircularProgressIndicator(color: cs.primary)),
          ),
          error: (err, stack) => SliverToBoxAdapter(
            child: Text(
              'Fehler beim Laden der Sessions',
              style: TextStyle(color: cs.error),
            ),
          ),
          data: (sessions) {
            if (sessions.isEmpty) {
              return SliverToBoxAdapter(
                child: Text(
                  'Keine Sessions für dieses Event',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              );
            }

            return SliverSessionList(
              sessions: sessions,
              showEvent: false,
              onSessionTap: (session) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SessionScreen(session: session),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Future<void> _delete() async {
    if (widget.event == null) return;

    final theme = Theme.of(context);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Event löschen?'),
        content: const Text('Dieses Event wird gelöscht.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Löschen',
                style: TextStyle(color: theme.colorScheme.error)),
          ),
        ],
      ),
    );

    if (ok != true) return;

    await ref
        .read(eventRepositoryProvider)
        .markEventAsDeleted(widget.event!.id);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Event gelöscht'),
      backgroundColor: theme.colorScheme.primary,
    ));
    Navigator.pop(context);
  }
}
