import 'package:flutter/material.dart';

/// Logo, title and subtitle of the login, register and password screens.
class AuthHeader extends StatelessWidget {
  const AuthHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.titleStyle,
    this.showLogo = true,
    this.compact = false,
  });

  final String title;
  final String subtitle;

  /// Size of the title, displaySmall by default.
  final TextStyle? titleStyle;
  final bool showLogo;

  /// Hides the logo and tightens the spacing while the keyboard is open. The
  /// screen has to pass it: below its Scaffold the keyboard isn't visible in
  /// MediaQuery anymore, see [isKeyboardOpen].
  final bool compact;

  static bool isKeyboardOpen(BuildContext context) =>
      MediaQuery.viewInsetsOf(context).bottom > 80;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      children: [
        if (showLogo) ...[
          SizedBox(height: compact ? 20 : 60),
          if (!compact)
            Image.asset(
              'assets/images/Logo_ohneText.png',
              width: 150,
              height: 150,
              color: cs.primary,
            ),
          SizedBox(height: compact ? 16 : 48),
        ],
        Text(
          title,
          textAlign: TextAlign.center,
          style: (titleStyle ?? theme.textTheme.displaySmall)?.copyWith(
            fontWeight: FontWeight.w900,
            color: cs.primary,
            height: 1.1,
            letterSpacing: -0.5,
          ),
        ),
        SizedBox(height: compact ? 6 : 12),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            color: cs.onSurfaceVariant.withValues(alpha: 0.7),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
