import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../services/trichter_calibration_service.dart';

/// Makes a run of 500 ml the new calibration of the device.
class ReferenceRunCheckbox extends StatelessWidget {
  const ReferenceRunCheckbox({
    super.key,
    required this.ticks,
    required this.currentFactor,
    required this.value,
    required this.onChanged,
  });

  final int ticks;
  final int? currentFactor;
  final bool value;

  /// Null locks the checkbox.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final problem = TrichterCalibration.problem(ticks);
    final factor = currentFactor;
    final onChanged = this.onChanged;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Diese Trichterung als Referenz verwenden',
              style: TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
              problem ?? 'Nur wenn es genau 500${unitSpace}ml waren'),
          value: value && problem == null,
          onChanged: problem != null || onChanged == null
              ? null
              : (checked) => onChanged(checked ?? false),
        ),
        if (value &&
            problem == null &&
            factor != null &&
            TrichterCalibration.isBigChange(factor, ticks))
          Text(
            'Große Abweichung: Faktor $factor → $ticks '
            '(${_percent(factor, ticks)}). '
            'Waren es wirklich 500${unitSpace}ml?',
            style: TextStyle(color: cs.error),
          ),
      ],
    );
  }

  static String _percent(int from, int to) {
    final change = ((to / from - 1) * 100).round();
    return '${change > 0 ? '+' : '−'}${change.abs()}$unitSpace%';
  }
}
