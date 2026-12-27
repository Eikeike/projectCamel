import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/unauthed/auth_header.dart';
import 'package:project_camel/widgets/unauthed/password_reset_form.dart';

class PasswordResetScreen extends ConsumerWidget {
  const PasswordResetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final keyboardOpen = AuthHeader.isKeyboardOpen(context);

    // Optional: listen for errors/success from your auth controller
    ref.listen<AuthState>(
      authControllerProvider,
      (previous, next) {
        if (previous?.errorMessage != next.errorMessage &&
            next.errorMessage != null) {
          showSnack(context, next.errorMessage!);
        }

        // If you add a "resetEmailSent" flag/state later, you can show success here.
      },
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        //title: const Text('Passwort vergessen?'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AuthHeader(
                title: 'PASSWORT VERGESSEN?',
                subtitle: 'Gib deine E-Mail ein, wir senden dir einen Link.',
                titleStyle: Theme.of(context).textTheme.headlineMedium,
                compact: keyboardOpen,
              ),
              SizedBox(height: keyboardOpen ? 20 : 48),
              const PasswordResetForm(),
              const Spacer(),
              if (!keyboardOpen)
                Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(
                      'Zurück zum Login',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
