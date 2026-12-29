import 'package:flutter/material.dart';

/// Chips side by side to choose one of [options]. Scrolls if there are many.
class ChipRow<T> extends StatelessWidget {
  const ChipRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<({T value, String label})> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (:value, :label) in options)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: value == selected,
                  showCheckmark: false,
                  onSelected: (_) => onSelected(value),
                ),
              ),
          ],
        ),
      );
}
