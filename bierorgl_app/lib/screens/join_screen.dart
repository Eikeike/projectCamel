import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/group_screen.dart';
import 'package:project_camel/services/invite_link.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/group_actions.dart';
import 'package:project_camel/widgets/section.dart';

/// Join a group with a code, or create one. With [code], from an invite link,
/// it goes straight to the confirmation.
class JoinScreen extends ConsumerStatefulWidget {
  const JoinScreen({super.key, this.code});

  final String? code;

  static const routeName = 'join';

  static Route<void> route({String? code}) => MaterialPageRoute<void>(
        settings: const RouteSettings(name: routeName),
        builder: (_) => JoinScreen(code: code),
      );

  @override
  ConsumerState<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends ConsumerState<JoinScreen> {
  late final _controller =
      TextEditingController(text: formatInviteCode(widget.code ?? ''));

  /// The group to confirm. Null as long as there is no valid code.
  GroupPreview? _group;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.code != null) _check();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _code => normalizeInviteCode(_controller.text);

  Future<void> _check() async {
    if (_code.length != inviteCodeLength) {
      setState(() => _error = 'Ein Code hat $inviteCodeLength Zeichen.');
      return;
    }
    await _run(() async {
      final group = await ref.read(groupServiceProvider).preview(_code);
      if (mounted) setState(() => _group = group);
    });
  }

  Future<void> _join(GroupPreview group) => _run(() async {
        await ref.read(groupServiceProvider).join(_code);
        if (!mounted) return;
        showSnack(context, 'Du bist jetzt in „${group.name}“.',
            type: SnackType.success);
        closeIfOnTop(context);
      });

  /// Runs [request]. If it fails, the code can be changed and tried again.
  Future<void> _run(Future<void> Function() request) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await request();
    } catch (e) {
      if (!mounted) return;
      final invalid = e is DioException && e.response?.statusCode == 404;
      setState(() {
        _error = invalid
            ? 'Dieser Code gilt nicht oder nicht mehr.'
            : groupErrorText(e);
        if (invalid) _group = null;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final id = await createGroup(context, ref);
    if (id == null || !mounted) return;
    closeIfOnTop(context);
    Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => GroupScreen(groupID: id)));
  }

  @override
  Widget build(BuildContext context) {
    final group = _group;
    return Scaffold(
      appBar: AppBar(title: const Text('Gruppe beitreten')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: group == null ? _enterCode() : _confirm(group),
        ),
      ),
    );
  }

  List<Widget> _enterCode() => [
        const Text('Gib den Code ein, den du bekommen hast. Einen QR-Code '
            'liest die Kamera deines Handys.'),
        const SizedBox(height: 20),
        TextField(
          controller: _controller,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          textAlign: TextAlign.center,
          textInputAction: TextInputAction.go,
          style: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(letterSpacing: 3),
          inputFormatters: [_CodeFormatter()],
          decoration: InputDecoration(
            labelText: 'Code',
            hintText: 'ABCD-EFGH',
            errorText: _error,
            errorMaxLines: 3,
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _check(),
        ),
        const SizedBox(height: 16),
        _BusyButton(label: 'Weiter', busy: _busy, onPressed: _check),
        const SizedBox(height: 40),
        const SectionTitle('Neue Gruppe'),
        const SizedBox(height: 8),
        const Text('Gründe eine eigene und lade die anderen ein.'),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: _busy ? null : _create,
          child: const Text('Neue Gruppe'),
        ),
      ];

  List<Widget> _confirm(GroupPreview group) {
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 24),
      Icon(Icons.groups, size: 72, color: theme.colorScheme.primary),
      const SizedBox(height: 16),
      Text(
        group.name,
        textAlign: TextAlign.center,
        style: theme.textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 4),
      Text(
        formatPeople(group.memberCount),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 24),
      const Text(
        'Alle in der Gruppe sehen deinen Namen, dein Bild und deine '
        'Trichterungen in dieser Gruppe.',
        textAlign: TextAlign.center,
      ),
      if (_error case final error?) ...[
        const SizedBox(height: 16),
        Text(error,
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.error)),
      ],
      const SizedBox(height: 24),
      _BusyButton(
          label: 'Beitreten', busy: _busy, onPressed: () => _join(group)),
      const SizedBox(height: 8),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
    ];
  }
}

/// Capital letters only, and just the code if a whole link is pasted.
class _CodeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.contains('/')) {
      final code = formatInviteCode(normalizeInviteCode(newValue.text));
      return TextEditingValue(
          text: code, selection: TextSelection.collapsed(offset: code.length));
    }
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class _BusyButton extends StatelessWidget {
  const _BusyButton(
      {required this.label, required this.busy, required this.onPressed});

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : Text(label),
      );
}
