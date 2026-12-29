import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/services/invite_link.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/group_actions.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Invites someone to a group, with a QR code to scan or a code to type. Opening
/// it creates a new invite.
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen({super.key, required this.group});

  final AppGroup group;

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  late Future<GroupInvite> _invite = _create();

  Future<GroupInvite> _create() =>
      ref.read(groupServiceProvider).createInvite(widget.group.id);

  Future<void> _copy(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) showSnack(context, 'Link kopiert');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Einladen')),
      body: SafeArea(
        child: FutureBuilder(
          future: _invite,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final invite = snapshot.data;
            return invite == null
                ? _failed(groupErrorText(snapshot.error!))
                : _show(invite);
          },
        ),
      ),
    );
  }

  Widget _failed(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => setState(() {
                  _invite = _create();
                }),
                child: const Text('Erneut versuchen'),
              ),
            ],
          ),
        ),
      );

  Widget _show(GroupInvite invite) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyLarge
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          widget.group.name,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text('Mit der Handykamera scannen',
            textAlign: TextAlign.center, style: secondary),
        const SizedBox(height: 20),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              // Black on white in dark mode too, or cameras can't read it.
              child: QrImageView(
                data: invite.url,
                backgroundColor: Colors.white,
                padding: const EdgeInsets.all(24),
                semanticsLabel: 'QR-Code der Einladung',
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Text('Oder den Code in der App eingeben:',
            textAlign: TextAlign.center, style: secondary),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: SelectableText(
            formatInviteCode(invite.code),
            style: theme.textTheme.displaySmall
                ?.copyWith(fontWeight: FontWeight.bold, letterSpacing: 2),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Gültig bis ${formatShortDay(invite.expiresAt)}, '
          '${formatTime(invite.expiresAt)}',
          textAlign: TextAlign.center,
          style: secondary,
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () => _copy(invite.url),
          icon: const Icon(Icons.link),
          label: const Text('Link kopieren'),
        ),
      ],
    );
  }
}
