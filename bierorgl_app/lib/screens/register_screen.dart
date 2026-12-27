import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/unauthed/auth_header.dart';
import 'package:project_camel/widgets/unauthed/register_form.dart';

class RegisterScreen extends ConsumerWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      final wasAuthed = prev?.isAuthenticated ?? false;
      final isAuthed = next.isAuthenticated;

      if (!wasAuthed && isAuthed) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }

      if (prev?.errorMessage != next.errorMessage &&
          next.errorMessage != null) {
        showSnack(context, next.errorMessage!);
      }
    });

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            const AuthHeader(
              title: 'BIERORGL',
              subtitle: 'Konto erstellen',
              showLogo: false,
            ),
            const SizedBox(height: 32),
            const RegisterForm(),
            const SizedBox(height: 32),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'ZURÜCK ZUM LOGIN',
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
    );
  }
}
