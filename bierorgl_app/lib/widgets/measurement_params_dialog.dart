import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/trichter_diagnostics.dart';
import '../services/trichter_params_service.dart';

/// Debug mode only: reads and writes the measurement parameters of the device.
class MeasurementParamsDialog extends ConsumerStatefulWidget {
  const MeasurementParamsDialog({super.key});

  @override
  ConsumerState<MeasurementParamsDialog> createState() =>
      _MeasurementParamsDialogState();
}

class _MeasurementParamsDialogState
    extends ConsumerState<MeasurementParamsDialog> {
  final _formKey = GlobalKey<FormState>();
  final _minTicks = TextEditingController();
  final _windowMs = TextEditingController();
  final _endTimeoutMs = TextEditingController();

  bool _filled = false;
  bool _busy = false;
  ({String text, bool isError})? _message;

  @override
  void dispose() {
    _minTicks.dispose();
    _windowMs.dispose();
    _endTimeoutMs.dispose();
    super.dispose();
  }

  void _fill(MeasurementParams params) {
    _minTicks.text = '${params.minTicks}';
    _windowMs.text = '${params.windowMs}';
    _endTimeoutMs.text = '${params.endTimeoutMs}';
    _filled = true;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final params = MeasurementParams(
      minTicks: int.parse(_minTicks.text),
      windowMs: int.parse(_windowMs.text),
      endTimeoutMs: int.parse(_endTimeoutMs.text),
    );
    await _run((notifier) => notifier.save(params), 'Gespeichert.');
  }

  Future<void> _restoreDefaults() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Standardwerte laden?'),
        content: const Text(
            'Die gespeicherten Messparameter auf dem Trichter werden gelöscht.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Zurücksetzen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run((notifier) => notifier.restoreDefaults(),
        'Standardwerte wiederhergestellt.');
  }

  Future<void> _run(
    Future<MeasurementParamsReport> Function(MeasurementParamsNotifier) action,
    String successText,
  ) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    ({String text, bool isError}) message;
    MeasurementParamsReport? report;
    try {
      report = await action(ref.read(measurementParamsProvider.notifier));
      message = switch (report.status) {
        MeasurementParamsStatus.saving ||
        MeasurementParamsStatus.saveFailed =>
          (
            text: 'Aktiv, aber nicht dauerhaft gespeichert. Nach einem '
                'Neustart gelten wieder die alten Werte.',
            isError: true
          ),
        _ => (text: '$successText Bitte neu kalibrieren.', isError: false),
      };
    } catch (e) {
      message = (text: _errorText(e), isError: true);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
      if (report != null) _fill(report.params);
    });
  }

  static String _errorText(Object error) {
    // ATT error codes, see write_meas_params in the firmware.
    final code = error is FlutterBluePlusException ? error.code : null;
    return switch (code) {
      0xFC => 'Nur im Standby oder wenn der Trichter bereit ist möglich.',
      0xFF => 'Der Trichter hat die Werte abgelehnt.',
      _ => 'Übertragung fehlgeschlagen: $error',
    };
  }

  String? _validateRange(String? text, ({int min, int max}) range) {
    final value = int.tryParse(text ?? '');
    if (value == null || value < range.min || value > range.max) {
      return '${range.min} bis ${range.max}';
    }
    return null;
  }

  String? _validateEndTimeout(String? text) {
    final error = _validateRange(text, MeasurementParams.endTimeoutMsRange);
    if (error != null) return error;
    final window = int.tryParse(_windowMs.text);
    if (window == null) return null;
    final minimum = window + MeasurementParams.endTimeoutMarginMs;
    return int.parse(text!) < minimum ? 'Mindestens $minimum' : null;
  }

  Widget _field(TextEditingController controller, String label, String helper,
      FormFieldValidator<String> validator) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextFormField(
        controller: controller,
        enabled: !_busy,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
        ),
        validator: validator,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(measurementParamsProvider);
    final value = report.value;
    if (value != null && !_filled) _fill(value.params);

    final scheme = Theme.of(context).colorScheme;
    final message = _message;

    return AlertDialog(
      title: const Text('Messparameter'),
      content: SingleChildScrollView(
        child: value == null
            ? (report.isLoading
                ? const Center(
                    heightFactor: 2, child: CircularProgressIndicator())
                : Text(report.hasError
                    ? 'Lesen fehlgeschlagen: ${report.error}'
                    : 'Nicht verbunden.'))
            : Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (value.status != MeasurementParamsStatus.defaults)
                      const Chip(label: Text('Angepasst')),
                    _field(
                      _minTicks,
                      'Mindestanzahl Ticks',
                      'So viele Ticks müssen im Startfenster kommen. '
                          '1 = Prüfung aus',
                      (v) => _validateRange(v, MeasurementParams.minTicksRange),
                    ),
                    _field(
                      _windowMs,
                      'Startfenster (ms)',
                      'Dauer der Prüfung ab dem ersten Tick',
                      (v) => _validateRange(v, MeasurementParams.windowMsRange),
                    ),
                    _field(
                      _endTimeoutMs,
                      'Messende nach (ms)',
                      'Pause ohne Tick, nach der die Messung endet',
                      _validateEndTimeout,
                    ),
                    if (message != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(
                          message.text,
                          style: TextStyle(
                              color: message.isError
                                  ? scheme.error
                                  : scheme.primary),
                        ),
                      ),
                  ],
                ),
              ),
      ),
      actions: [
        if (value != null)
          TextButton(
            onPressed: _busy ? null : _restoreDefaults,
            child: const Text('Standardwerte'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
        if (value != null)
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Speichern'),
          ),
      ],
    );
  }
}
