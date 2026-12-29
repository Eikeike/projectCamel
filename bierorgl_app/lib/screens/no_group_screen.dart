import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/screens/group_screen.dart';
import 'package:project_camel/screens/join_screen.dart';
import 'package:project_camel/screens/settings_screen.dart';
import 'package:project_camel/widgets/group_actions.dart';

/// Shown instead of the tabs while the user is in no group: there is nothing
/// to see yet, and nowhere a run could go.
class NoGroupScreen extends ConsumerWidget {
  const NoGroupScreen({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    final id = await createGroup(context, ref);
    if (id == null) return;
    navigator.push(
        MaterialPageRoute<void>(builder: (_) => GroupScreen(groupID: id)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Einstellungen',
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.groups, size: 96, color: theme.colorScheme.primary),
                const SizedBox(height: 24),
                Text(
                  'Du bist in keiner Gruppe',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'In einer Gruppe seht ihr gegenseitig eure Events und '
                  'Trichterungen. Lass dir von jemandem den QR-Code zeigen und '
                  'scanne ihn mit der Kamera deines Handys.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: () => Navigator.push(context, JoinScreen.route()),
                  child: const Text('Code eingeben'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => _create(context, ref),
                  child: const Text('Neue Gruppe'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
