import 'package:flutter/material.dart';
import 'package:project_camel/models/event_icon.dart';
import 'package:project_camel/theme/success_colors.dart';

/// The icon of an event in a circle. Looks like a UserAvatar without a picture.
class EventAvatar extends StatelessWidget {
  const EventAvatar({
    super.key,
    required this.icon,
    required this.radius,
    this.isActive = false,
  });

  final EventIcon icon;
  final double radius;

  /// Adds a green ring. It is drawn on the edge of the circle, so the size
  /// stays the same.
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: isActive ? 'aktiv' : null,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: isActive
              ? Border.all(color: SuccessColors.of(context).success, width: 3)
              : null,
        ),
        child: CircleAvatar(
          radius: radius,
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          child: Icon(icon.data, size: radius * 1.1, fill: 1),
        ),
      ),
    );
  }
}
