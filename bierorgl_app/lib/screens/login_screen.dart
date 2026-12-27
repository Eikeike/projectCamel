import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/screens/password_reset_screen.dart';
import 'package:project_camel/screens/register_screen.dart';

import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/login_form.dart';
import 'package:project_camel/widgets/unauthed/auth_header.dart';

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyboardOpen = AuthHeader.isKeyboardOpen(context);

    ref.listen<AuthState>(
      authControllerProvider,
      (previous, next) async {
        if (previous?.userId != next.userId && next.userId != null) {
          try {
            final dbHelper = DatabaseHelper();
            await dbHelper.updateLoggedInUser(next.userId!);
          } catch (_) {}
        }

        if (previous?.errorMessage != next.errorMessage &&
            next.errorMessage != null) {
          if (context.mounted) {
            showSnack(context, next.errorMessage!);
          }
        }
      },
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AuthHeader(
                title: 'BIERORGL',
                subtitle: 'Anmelden um fortzufahren',
                compact: keyboardOpen,
              ),
              SizedBox(height: keyboardOpen ? 20 : 48),

              const LoginForm(),

              const Spacer(),

              /// Footer: bleibt weg bis Tastatur WIRKLICH weg ist
              /// Footer: bleibt weg bis Tastatur WIRKLICH weg ist
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: keyboardOpen
                    ? const SizedBox.shrink()
                    : Column(
                        key: const ValueKey('footer'),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const PasswordResetScreen(),
                                ),
                              );
                            },
                            child: Text(
                              'PASSWORT VERGESSEN?',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const RegisterScreen(),
                                ),
                              );
                            },
                            child: RichText(
                              textAlign: TextAlign.center,
                              text: TextSpan(
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                children: [
                                  const TextSpan(text: 'NOCH KEIN KONTO? '),
                                  TextSpan(
                                    text: 'KONTO ERSTELLEN',
                                    style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
