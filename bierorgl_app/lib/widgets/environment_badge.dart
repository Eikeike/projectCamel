import 'package:flutter/material.dart';

import '../core/environment.dart';

/// Marks non-prod builds with a tiny "DEV" / "LOCAL" pill so it's always
/// clear which backend the app talks to. Prod builds render [child] as is.
///
/// The pill sits centered in the bottom system inset (above the iOS home
/// indicator / Android gesture handle), where no app content is drawn, and
/// ignores touches, so it never blocks or hides anything.
class EnvironmentBadge extends StatelessWidget {
  const EnvironmentBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppEnvironment.isProd) return child;

    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    // Upper part of the inset, clear of the home indicator; flush with the
    // edge on devices without an inset.
    final bottom = bottomInset >= 24 ? bottomInset - 15 : 1.0;

    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          bottom: bottom,
          child: IgnorePointer(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xCCE65100), // deep orange, 80 %
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  AppEnvironment.current.name.toUpperCase(),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
