import 'package:flutter/material.dart';
import '../models/debug_measurement.dart';

class DebugMeasurementScreen extends StatelessWidget {
  const DebugMeasurementScreen({
    required this.measurement,
    super.key,
  });

  final DebugMeasurement measurement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                    : '$temperatureCelsius °C',
              ),
              const Divider(height: 1),
              _MeasurementValue(
                label: 'Anzahl Ticks',
                value: '${measurement.tickCount}',
              ),
              const Divider(height: 1),
              _MeasurementValue(
                label: 'Dauer',
                value: '${measurement.durationMS} ms',
              ),
              const Divider(height: 1),
              _MeasurementValue(
                label: 'Kalibrierungsfaktor',
                value: measurement.volumeCalibrationFactor?.toString() ??
                    'Nicht verfügbar',
              ),
            ],
          ),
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
