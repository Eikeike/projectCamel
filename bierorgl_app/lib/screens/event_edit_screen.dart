import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_icon.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/widgets/event_icon_picker.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/location_picker.dart';
import 'package:project_camel/widgets/section.dart';

/// The form to create an event, or to change or delete [event]. Pops with true
/// if the event was deleted. Leaving without saving discards the changes.
class EventEditScreen extends ConsumerStatefulWidget {
  final Event? event;
  const EventEditScreen({super.key, this.event});

  @override
  ConsumerState<EventEditScreen> createState() => _EventEditScreenState();
}

class _EventEditScreenState extends ConsumerState<EventEditScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _descController;
  late final TextEditingController _dateFromController;
  late final TextEditingController _dateToController;

  late EventIcon _icon;
  LatLng? _selectedLocation;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    _nameController = TextEditingController(text: e?.name ?? '');
    _descController = TextEditingController(text: e?.description ?? '');
    _dateFromController = TextEditingController(text: _dateText(e?.dateFrom));
    _dateToController = TextEditingController(text: _dateText(e?.dateTo));
    _icon = e?.icon ?? EventIcon.bar;
    _selectedLocation = e?.location;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    _dateFromController.dispose();
    _dateToController.dispose();
    super.dispose();
  }

  static String _dateText(DateTime? date) =>
      date == null ? '' : formatDate(date);

  /// [notBefore] is the first day that can be picked.
  Future<void> _selectDate(TextEditingController controller,
      {DateTime? notBefore}) async {
    final first = notBefore ?? DateTime(1970);
    var initial = _parseDay(controller.text) ?? notBefore ?? DateTime.now();
    if (initial.isBefore(first)) initial = first;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime(2100),
    );

    if (picked != null) {
      setState(() => controller.text = dateFormat.format(picked));
    }
  }

  static DateTime? _parseDay(String text) =>
      text.isEmpty ? null : dateFormat.tryParse(text);

  /// Whether the event ends before it starts.
  bool get _isWrongOrder {
    final from = _parseDay(_dateFromController.text);
    final to = _parseDay(_dateToController.text);
    return from != null && to != null && to.isBefore(from);
  }

  // FIX 3: Robustes Parsing mit 12:00 Uhr UTC Trick
  DateTime? _parseDate(String text) {
    // Parse String zu lokalem Datum (00:00 Uhr)
    final localDate = _parseDay(text);
    if (localDate == null) return null;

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
  }

  Future<void> _save() async {
    if (_nameController.text.isEmpty) {
      showSnack(context, 'Name fehlt!', type: SnackType.error);
      return;
    }

    if (_isWrongOrder) {
      showSnack(context, 'Das Ende liegt vor dem Beginn!',
          type: SnackType.error);
      return;
    }

    final id = widget.event?.id ?? const Uuid().v4();

    final event = Event(
      id: id,
      groupID: widget.event == null
          ? ref.read(activeGroupProvider)
          : widget.event!.groupID,
      name: _nameController.text,
      description:
          _descController.text.isNotEmpty ? _descController.text : null,
      icon: _icon,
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
      showSnack(context,
          widget.event == null ? 'Event erstellt' : 'Änderungen gespeichert',
          type: SnackType.success);
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.event == null ? 'Neues Event' : 'Event bearbeiten'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Event Name',
                hintText: 'Z.B. Sommerfest 2026',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descController,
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
              // The fields stay in line if one shows an error.
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _dateField('Von (Datum)', _dateFromController,
                      onTap: () => _selectDate(_dateFromController)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _dateField('Bis (Datum)', _dateToController,
                      error: _isWrongOrder ? 'Liegt vor dem Beginn' : null,
                      onTap: () => _selectDate(_dateToController,
                          notBefore: _parseDay(_dateFromController.text))),
                ),
              ],
            ),
            const SizedBox(height: 24),
            const SectionTitle('Icon'),
            const SizedBox(height: 8),
            EventIconPicker(
              selected: _icon,
              onChanged: (icon) => setState(() => _icon = icon),
            ),
            const SizedBox(height: 24),
            const SectionTitle('Veranstaltungsort'),
            const SizedBox(height: 8),
            LocationPicker(
              location: _selectedLocation,
              isEditing: true,
              // Like a new run does (#42).
              locateOnStart: widget.event == null,
              height: 300,
              onChanged: (point) => setState(() => _selectedLocation = point),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _save,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    widget.event == null ? 'Event erstellen' : 'Speichern',
                  ),
                ),
              ),
            ),
            if (widget.event != null) ...[
              const SizedBox(height: 8),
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
          ],
        ),
      ),
    );
  }

  Widget _dateField(String label, TextEditingController controller,
          {required VoidCallback onTap, String? error}) =>
      TextField(
        controller: controller,
        readOnly: true,
        onTap: onTap,
        decoration: InputDecoration(
          labelText: label,
          errorText: error,
          errorMaxLines: 2,
          border: const OutlineInputBorder(),
          suffixIcon: IconButton(
            icon: const Icon(Icons.date_range),
            onPressed: onTap,
          ),
        ),
      );

  Future<void> _delete() async {
    if (widget.event == null) return;

    final ok = await confirm(
      context,
      title: 'Event löschen?',
      message: 'Dieses Event wird gelöscht.',
      action: 'Löschen',
      destructive: true,
    );
    if (!ok) return;

    await ref
        .read(eventRepositoryProvider)
        .markEventAsDeleted(widget.event!.id);

    if (!mounted) return;
    showSnack(context, 'Event gelöscht', type: SnackType.success);
    Navigator.pop(context, true);
  }
}
