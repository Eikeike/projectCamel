import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/volume_dialog.dart';
import 'package:uuid/uuid.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/volume_filter.dart';

import '../services/session_calculator_service.dart';
import '../services/session_state_provider.dart';
import '../services/trichter_calibration_service.dart';
import '../services/trichter_connection_service.dart';
import '../widgets/location_picker.dart';
import '../widgets/reference_run_checkbox.dart';
import '../widgets/section.dart';
import '../widgets/speed_graph.dart';
import '../widgets/selection_list.dart'; // Stelle sicher, dass hier deine angepasste SelectionList liegt

class SessionScreen extends ConsumerStatefulWidget {
  final Session? session;

  // Parameter für neue Session (Ergebnis speichern)
  final int? durationMS;
  final List<int>? allValues;
  final double? calibrationFactor;
  final int? calculatedVolumeML;

  const SessionScreen({
    super.key,
    this.session,
    this.durationMS,
    this.allValues,
    this.calibrationFactor,
    this.calculatedVolumeML,
  });

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  late final TextEditingController _nameController;
  final _statsController = PageController(viewportFraction: 0.85);

  // State variables
  late bool _isEditing;
  LatLng? _selectedLocation;

  /// Calibrate the device with this run when it is saved.
  bool _useAsReference = false;

  /// The device this run was measured with.
  late final _deviceID =
      ref.read(trichterConnectionProvider).connectedDevice?.remoteId;

  int get _tickCount => widget.allValues?.length ?? 0;

  // Getter für effektive Werte (Fallback auf Session oder übergebene Parameter)
  int get _effectiveDurationMS =>
      widget.session?.durationMS ?? widget.durationMS ?? 0;

  /// The measurement; for a stored run it is loaded in [_loadValues].
  late List<FlowPoint> _curve = _toCurve(widget.allValues ?? const []);

  List<FlowPoint> _toCurve(List<int> values) =>
      SessionCalculatorService.flowCurve(values, _effectiveCalibrationFactor);

  double get _effectiveCalibrationFactor =>
      widget.session?.calibrationFactor?.toDouble() ??
      widget.calibrationFactor ??
      SessionCalculatorService.defaultCalibrationFactor;

  @override
  void initState() {
    super.initState();
    _deviceID; // Read now: another device may be connected later.
    // Wenn Session null ist, erstellen wir gerade neu -> Edit Modus an.
    // Wenn Session existiert, schauen wir nur an -> Edit Modus aus.
    _isEditing = widget.session == null;

    _nameController = TextEditingController();

    // Daten initialisieren
    _resetFieldsFromSessionOrParams();
    _loadValues();
  }

  /// Runs from a list come without their measurement.
  Future<void> _loadValues() async {
    final id = widget.session?.id;
    if (id == null) return;
    try {
      final run = await ref.read(sessionRepositoryProvider).getSessionById(id);
      final json = run?.valuesJSON;
      if (json == null || !mounted) return;
      setState(() => _curve = _toCurve(List<int>.from(jsonDecode(json))));
    } catch (e) {
      debugPrint('Error loading values: $e');
    }
  }

  void _resetFieldsFromSessionOrParams() {
    final s = widget.session;

    // 1. Name
    if (s != null) {
      _nameController.text = s.name ?? '';
    } else {
      _nameController.text =
          "Trichterung vom ${formatDateTime(DateTime.now())}";
    }

    // 2. Location
    if (s != null &&
        s.latitude != null &&
        s.longitude != null &&
        s.latitude != 0) {
      _selectedLocation = LatLng(s.latitude!, s.longitude!);
    } else {
      _selectedLocation = null;
    }

    // 3. Provider State resetten und füllen
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notifier = ref.read(sessionStateProvider.notifier);

      if (s != null) {
        // Existing run: the form shows exactly its values (also resets
        // unsaved edits on "Abbrechen").
        notifier.init(
          volumeML: s.volumeML,
          groupID: s.groupID,
          userID: s.userID,
          eventID: s.eventID,
        );
      } else {
        // New run: nothing preselected except the suggested volume and the
        // active group.
        notifier.init(
          volumeML:
              SessionCalculatorService.suggestVolume(widget.calculatedVolumeML),
          groupID: ref.read(activeGroupProvider),
        );
      }
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _statsController.dispose();
    super.dispose();
  }

  // --- MODES ---

  void _enterEditMode() {
    setState(() => _isEditing = true);
  }

  void _cancelEdit() {
    // Wenn wir gerade eine GANZ NEUE Session erstellen und abbrechen, gehen wir zurück
    if (widget.session == null) {
      if (mounted) Navigator.pop(context);
      return;
    }

    // Sonst resetten wir die Felder auf die alten Werte
    setState(() {
      _resetFieldsFromSessionOrParams();
      _isEditing = false;
    });
  }

  // --- CALIBRATION ---

  /// Whether this run can be a reference. [connection] has to be the device it
  /// was measured with, not one connected since.
  bool _canBeReference(int volumeML, TrichterConnectionState connection) =>
      widget.session == null &&
      volumeML == TrichterCalibration.referenceVolumeML &&
      connection.connectedDevice?.remoteId == _deviceID;

  /// Whether the device has taken over this run as its new factor.
  Future<bool> _calibrate(TrichterCalibration? calibration) async {
    try {
      if (calibration == null) throw StateError('Not connected');
      await calibration.setFactor(_tickCount);
      return true;
    } catch (e) {
      debugPrint('Calibration error: $e');
      return false;
    }
  }

  /// Gives the device and the run [sessionID] the [oldFactor] again. Works
  /// without this screen, which is closed by then.
  static Future<void> _undoCalibration(
      BuildContext context,
      TrichterCalibration calibration,
      SessionRepository sessions,
      String sessionID,
      int oldFactor) async {
    var restored = true;
    try {
      await calibration.setFactor(oldFactor);
      await sessions.setCalibrationFactor(sessionID, oldFactor);
    } catch (e) {
      debugPrint('Calibration undo error: $e');
      restored = false;
    }
    if (!context.mounted) return;
    showSnack(
        context,
        restored
            ? 'Alte Kalibrierung wiederhergestellt.'
            : 'Die alte Kalibrierung konnte nicht wiederhergestellt werden.',
        type: restored ? SnackType.info : SnackType.error);
  }

  // --- SAVE ---

  Future<void> _handleSave() async {
    final state = ref.read(sessionStateProvider);
    final notifier = ref.read(sessionStateProvider.notifier);

    if (state.selectedUserID == null) {
      showSnack(context, 'Wer hat getrichtert? Bitte User wählen.',
          type: SnackType.error);
      return;
    }

    // Runs from before the dialog checked this can still have such a volume.
    if (state.selectedVolumeML <= 0) {
      showSnack(context, 'Die Menge muss größer als 0 sein.',
          type: SnackType.error);
      return;
    }

    notifier.setSaving(true);

    try {
      final wantsReference = _useAsReference;
      final calibration = wantsReference &&
              _canBeReference(
                  state.selectedVolumeML, ref.read(trichterConnectionProvider))
          ? ref.read(trichterCalibrationProvider)
          : null;
      final calibrated = wantsReference && await _calibrate(calibration);
      if (!mounted) return;

      final session = Session(
        id: widget.session?.id ?? const Uuid().v4(),
        groupID: state.groupID,
        volumeML: state.selectedVolumeML,
        name: _nameController.text.isNotEmpty ? _nameController.text : null,
        description: widget.session?.description,
        // No location picked -> null (not 0,0, which is a real place).
        latitude: _selectedLocation?.latitude,
        longitude: _selectedLocation?.longitude,
        startedAt: widget.session?.startedAt ?? DateTime.now(),
        userID: state.selectedUserID,
        eventID: state.selectedEventID,
        durationMS: _effectiveDurationMS,
        // Only a new run has a measurement to store; editing keeps it.
        valuesJSON: widget.session == null && widget.allValues != null
            ? jsonEncode(widget.allValues)
            : null,
        calibrationFactor: widget.session != null
            ? widget.session!.calibrationFactor
            // It was 500 ml, even if the device can't be calibrated now.
            : wantsReference
                ? _tickCount
                : widget.calibrationFactor?.toInt(),
      );

      final sessions = ref.read(sessionRepositoryProvider);
      await sessions.saveSessionForSync(session);

      if (!mounted) return;

      final oldFactor = widget.calibrationFactor?.toInt();
      // Stays when this screen closes.
      final navigatorContext = Navigator.of(context).context;
      if (wantsReference && !calibrated) {
        showSnack(
            context,
            'Ergebnis gespeichert, aber der Trichter wurde nicht kalibriert.',
            type: SnackType.error);
      } else {
        showSnack(
            context,
            calibrated
                ? 'Ergebnis gespeichert und Trichter kalibriert!'
                : widget.session == null
                    ? 'Ergebnis gespeichert!'
                    : 'Änderungen gespeichert',
            type: SnackType.success,
            action: calibrated && oldFactor != null
                ? (
                    label: 'Kalibrierung rückgängig',
                    onPressed: () => _undoCalibration(
                        navigatorContext,
                        calibration!,
                        sessions,
                        session.id,
                        oldFactor),
                  )
                : null);
      }

      // Wenn neu -> schließen. Wenn edit -> Modus beenden.
      if (widget.session == null) {
        Navigator.of(context).pop();
      } else {
        setState(() => _isEditing = false);
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, 'Fehler: $e');
      }
    } finally {
      if (mounted) notifier.setSaving(false);
    }
  }

  // --- DELETE ---

  Future<void> _handleDelete() async {
    if (widget.session == null) {
      // Wenn wir noch nicht gespeichert haben (neue Session), einfach zurück
      Navigator.pop(context);
      return;
    }

    final ok = await confirm(
      context,
      title: 'Trichterung löschen?',
      message: 'Dieser Eintrag wird gelöscht.',
      action: 'Löschen',
      destructive: true,
    );
    if (!ok) return;

    await ref
        .read(sessionRepositoryProvider)
        .markSessionAsDeleted(widget.session!.id);

    if (!mounted) return;
    showSnack(context, 'Eintrag gelöscht.');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sessionStateProvider);
    final groups = ref.watch(groupsProvider).value ?? const [];
    final theme = Theme.of(context);
    final canBeReference = _canBeReference(
            state.selectedVolumeML, ref.watch(trichterConnectionProvider)) &&
        ref.watch(trichterCalibrationProvider) != null;
    // The confirmation was for the amount selected before.
    ref.listen(sessionStateProvider.select((s) => s.selectedVolumeML),
        (_, __) => setState(() => _useAsReference = false));
    // Only the user the run is assigned to or an admin (guest runs: admins
    // only); the server enforces the same rule.
    final canEdit = widget.session == null ||
        ref.watch(authControllerProvider).canModifySession(widget.session!);

    // Stats berechnen
    final avgFlow = SessionCalculatorService.calculateAverageFlow(
        _effectiveDurationMS, state.selectedVolumeML);
    final peakFlow = SessionCalculatorService.peakFlow(_curve);

    // Konsistente Abstände definieren
    const double sectionGap = 32.0; // Abstand zwischen Hauptbereichen
    const double fieldGap = 16.0; // Abstand zwischen Formularfeldern
    const double labelGap = 8.0; // Abstand zwischen Label und Inhalt

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: Text(widget.session == null
            ? 'Ergebnis speichern'
            : (_isEditing ? 'Bearbeiten' : 'Trichterung')),
        actions: [
          if (widget.session != null && !_isEditing && canEdit)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Bearbeiten',
              onPressed: _enterEditMode,
            ),
          if (widget.session != null && _isEditing)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Abbrechen',
              onPressed: _cancelEdit,
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Graphen und Stats
            _buildStatCarousel(theme, avgFlow, peakFlow),
            const SizedBox(height: 16),
            SessionChart(curve: _curve),

            const SizedBox(height: sectionGap), // Großer Abstand

            // 2. Formularfelder

            // Only a choice with several groups, and only for a new run: it
            // decides who sees the run, and can't be changed later.
            if (groups.length > 1 && state.groupID != null) ...[
              GroupSelectionField(
                groups: groups,
                selectedGroupID: state.groupID,
                isEditing: widget.session == null,
                onChanged: (id) =>
                    ref.read(sessionStateProvider.notifier).selectGroup(id),
              ),
              const SizedBox(height: fieldGap),
            ],

            // User Selection
            UserSelectionField(
              users: state.users,
              selectedUserID: state.selectedUserID,
              isEditing: _isEditing,
              onChanged: (id) =>
                  ref.read(sessionStateProvider.notifier).selectUser(id),
              onAddGuest: (name) => _showAddGuestDialog(ref, name),
            ),

            const SizedBox(height: fieldGap), // Mittlerer Abstand

            // Titel
            TextField(
              controller: _nameController,
              readOnly: !_isEditing,
              enabled: _isEditing,
              decoration: const InputDecoration(
                labelText: 'Titel',
                hintText: 'Z.B. Festival Warmup',
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: fieldGap), // Mittlerer Abstand

            // Event Selection
            EventSelectionField(
              events: state.events,
              selectedEventID: state.selectedEventID,
              isEditing: _isEditing,
              // null = "Kein Event" (a run without an event).
              onChanged: (id) =>
                  ref.read(sessionStateProvider.notifier).selectEvent(id),
            ),

            const SizedBox(height: sectionGap), // Großer Abstand

            // 3. Karte
            const SectionTitle('Ort'),
            const SizedBox(height: labelGap), // Kleiner Abstand zum Inhalt
            LocationPicker(
              location: _selectedLocation,
              isEditing: _isEditing,
              locateOnStart: widget.session == null,
              onChanged: (point) => setState(() => _selectedLocation = point),
            ),

            const SizedBox(height: sectionGap), // Großer Abstand

            // 4. Volumen
            const SectionTitle('Menge'),
            const SizedBox(height: labelGap), // Kleiner Abstand zum Inhalt

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final size in VolumeFilter.sizes)
                  _volChip(size.label, size.ml!, state),
                _volChip(
                  !VolumeFilter.isStandardSize(state.selectedVolumeML)
                      ? '${state.selectedVolumeML}${unitSpace}ml'
                      : 'Eigene',
                  state.selectedVolumeML,
                  state,
                  isCustom: true,
                ),
              ],
            ),

            if (canBeReference) ...[
              const SizedBox(height: labelGap),
              ReferenceRunCheckbox(
                ticks: _tickCount,
                currentFactor: widget.calibrationFactor?.toInt(),
                value: _useAsReference,
                onChanged: state.isSaving
                    ? null
                    : (value) => setState(() => _useAsReference = value),
              ),
            ],

            // HIER IST DER WICHTIGE NEUE ABSTAND ZU DEN BUTTONS
            const SizedBox(height: sectionGap),

            // 5. Buttons (Nur sichtbar wenn Editing)
            if (_isEditing) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: state.isSaving ? null : _handleSave,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: state.isSaving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(widget.session == null
                            ? 'Speichern'
                            : 'Änderungen speichern'),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (widget.session != null)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _handleDelete,
                    child: Text('Eintrag löschen',
                        style: TextStyle(color: theme.colorScheme.error)),
                  ),
                ),
            ],

            // Verwerfen Button (bei neuer Session)
            if (widget.session == null)
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _handleDelete,
                  child: Text('Verwerfen',
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              ),

            // Extra Abstand am unteren Rand fürs Scrollen
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // --- HELPER WIDGETS ---

  Widget _buildStatCarousel(ThemeData theme, double avgFlow, double peakFlow) {
    final List<Map<String, String>> stats = [
      {
        'label': 'GESAMTZEIT',
        'value': formatSeconds(_effectiveDurationMS),
        'sub': 'Dauer der Session'
      },
      {
        'label': 'Ø FLOW',
        'value': formatFlow(avgFlow),
        'sub': 'Durchschnittliche Rate'
      },
      {
        'label': 'PEAK FLOW',
        'value': formatFlow(peakFlow),
        'sub': 'Maximale Saugkraft'
      },
    ];

    return SizedBox(
      height: 140,
      child: PageView.builder(
        controller: _statsController,
        itemCount: stats.length,
        itemBuilder: (context, index) {
          final stat = stats[index];
          return Container(
            margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(stat['label']!,
                    style: TextStyle(
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    )),
                const SizedBox(height: 4),
                Text(stat['value']!,
                    style: theme.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: theme.colorScheme.onSurface,
                    )),
                Text(stat['sub']!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    )),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _volChip(String label, int ml, SessionState state,
      {bool isCustom = false}) {
    final bool selected = isCustom
        ? !VolumeFilter.isStandardSize(state.selectedVolumeML)
        : state.selectedVolumeML == ml;

    final theme = Theme.of(context);

    return ChoiceChip(
      label: Text(label),
      selected: selected,
      // WENN nicht editing -> null (deaktiviert Klick, behält aber Auswahl bei)
      onSelected: _isEditing
          ? (s) {
              if (isCustom) {
                _askCustomVolume();
              } else {
                ref.read(sessionStateProvider.notifier).setVolume(ml);
              }
            }
          : null,

      // Styling für aktiven Zustand
      selectedColor: theme.colorScheme.primary,
      checkmarkColor: theme.colorScheme.onPrimary,

      labelStyle: TextStyle(
          // Textfarbe anpassen: Weiß wenn ausgewählt, sonst Standard
          color: selected
              ? theme.colorScheme.onPrimary
              : (_isEditing
                  ? null
                  : theme.colorScheme.onSurface.withOpacity(0.6)),
          fontWeight: FontWeight.bold),
    );
  }

  void _showAddGuestDialog(WidgetRef ref, String name) {
    final controller = TextEditingController(text: name);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Gast hinzufügen'),
        content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Name eingeben')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () async {
              if (controller.text.trim().isEmpty) return;
              try {
                await ref
                    .read(sessionStateProvider.notifier)
                    .addGuest(controller.text);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) {
                  showSnack(context, 'Gast konnte nicht angelegt werden: $e');
                }
              }
            },
            child: const Text('Hinzufügen'),
          ),
        ],
      ),
    );
  }

  Future<void> _askCustomVolume() async {
    final ml = await askVolume(context);
    if (ml == null || !mounted) return;
    ref.read(sessionStateProvider.notifier).setVolume(ml);
  }
}
