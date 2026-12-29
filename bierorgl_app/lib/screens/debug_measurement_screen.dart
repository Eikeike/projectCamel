import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/core/formatters.dart';
import '../models/debug_measurement.dart';
import '../models/trichter_diagnostics.dart';
import '../services/trichter_data_handler.dart';
import '../services/trichter_params_service.dart';

/// Pops with true if the measurement should be saved as a normal session.
class DebugMeasurementScreen extends ConsumerStatefulWidget {
  const DebugMeasurementScreen({
    required this.measurement,
    super.key,
  });

  final DebugMeasurement measurement;

  @override
  ConsumerState<DebugMeasurementScreen> createState() =>
      _DebugMeasurementScreenState();
}

class _DebugMeasurementScreenState
    extends ConsumerState<DebugMeasurementScreen> {
  // Not part of the snapshot: ticks after the end still come in while the
  // screen is open. Kept here so that the values survive a disconnect.
  late MeasurementDiagnostics? _diagnostics = widget.measurement.diagnostics;

  @override
  Widget build(BuildContext context) {
    ref.listen(trichterDataHandlerProvider.select((s) => s.diagnostics),
        (_, next) {
      if (next != null) setState(() => _diagnostics = next);
    });

    final theme = Theme.of(context);
    final measurement = widget.measurement;
    final diagnostics = _diagnostics;
    final params = ref.watch(measurementParamsProvider).value;
    final temperature = measurement.temperatureMilliC;
    final temperatureCelsius = temperature == null
        ? null
        // Round in integer tenths: 21450 m°C -> 21,5 (21.45 as a double
        // is 21.4499…, which toStringAsFixed would round down).
        : ((temperature / 100).round() / 10)
            .toStringAsFixed(1)
            .replaceFirst('.', ',');

    return Scaffold(
      appBar: AppBar(title: const Text('Debug-Messung')),
      body: Center(
        child: SingleChildScrollView(
            child: Card(
          color: theme.colorScheme.surfaceContainerLow,
          margin: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MeasurementValue(
                label: 'Gemessene Temperatur',
                value: temperatureCelsius == null
                    ? 'Nicht verfügbar'
                    : '$temperatureCelsius$unitSpace°C',
              ),
              const Divider(height: 1),
              _MeasurementValue(
                label: 'Anzahl Ticks',
                value: '${measurement.tickCount}',
              ),
              const Divider(height: 1),
              _MeasurementValue(
                label: 'Dauer',
                value: '${measurement.durationMS}${unitSpace}ms',
              ),
              const Divider(height: 1),
              _MeasurementValue(
                label: 'Kalibrierungsfaktor',
                value: measurement.volumeCalibrationFactor?.toString() ??
                    'Nicht verfügbar',
              ),
              if (diagnostics != null) ...[
                const Divider(height: 1),
                _MeasurementValue(
                  label: 'Verworfen beim langsamen Start',
                  value: '${diagnostics.discardedStart} Ticks in '
                      '${diagnostics.discardedAttempts} Versuchen',
                ),
                const Divider(height: 1),
                _MeasurementValue(
                  label: 'Nach dem Messende',
                  value: '${diagnostics.afterEnd} Ticks',
                ),
                const Divider(height: 1),
                _MeasurementValue(
                  label: 'Speicher voll',
                  value: '${diagnostics.bufferFull} Ticks',
                ),
              ],
              if (params != null) ...[
                const Divider(height: 1),
                _MeasurementValue(
                  label: params.status == MeasurementParamsStatus.defaults
                      ? 'Messparameter'
                      : 'Messparameter (angepasst)',
                  value: 'Start: ${params.params.minTicks} Ticks in '
                      '${params.params.windowMs}${unitSpace}ms, '
                      'Ende: ${params.params.endTimeoutMs}${unitSpace}ms',
                ),
              ],
            ],
          ),
        )),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(20),
        child: FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.save),
          label: const Text('Als Session speichern'),
        ),
      ),
    );
  }
}

class _MeasurementValue extends StatelessWidget {
  const _MeasurementValue({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      subtitle: Text(
        value,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    );
  }
}
