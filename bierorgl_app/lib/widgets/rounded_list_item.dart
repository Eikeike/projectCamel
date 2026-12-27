import 'package:flutter/material.dart';

/// Background of a row in a list of runs or rankings. The rows form one block:
/// only the first and last one have rounded corners.
class RoundedListItem extends StatelessWidget {
  final int index;
  final int totalCount;
  final Widget child;

  const RoundedListItem({
    super.key,
    required this.index,
    required this.totalCount,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isFirst = index == 0;
    final isLast = index == totalCount - 1;

    final borderRadius = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(12) : Radius.zero,
      bottom: isLast ? const Radius.circular(12) : Radius.zero,
    );

    return Padding(
      padding: isFirst ? EdgeInsets.zero : const EdgeInsets.only(top: 5),
      // A Material, so the tap effect of the row is visible.
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
