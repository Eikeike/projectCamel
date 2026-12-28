import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/services/avatar_picker.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/user_avatar.dart';

enum _Choice { camera, gallery, remove }

/// The logged-in user's own picture on the profile. Tap to change it.
class ProfileAvatar extends ConsumerStatefulWidget {
  const ProfileAvatar({super.key, required this.user, required this.name});

  final User user;
  final String name;

  @override
  ConsumerState<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends ConsumerState<ProfileAvatar> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _change((picker, colors) => picker.recoverLost(colors));
    });
  }

  Future<void> _choose() async {
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Foto aufnehmen'),
              onTap: () => Navigator.pop(context, _Choice.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Aus Galerie wählen'),
              onTap: () => Navigator.pop(context, _Choice.gallery),
            ),
            if (widget.user.avatar != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Bild entfernen'),
                onTap: () => Navigator.pop(context, _Choice.remove),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _Choice.camera:
        await _change((p, colors) => p.pick(ImageSource.camera, colors));
      case _Choice.gallery:
        await _change((p, colors) => p.pick(ImageSource.gallery, colors));
      case _Choice.remove:
        await _remove();
      case null:
        break;
    }
  }

  Future<void> _change(
      Future<Uint8List?> Function(AvatarPicker picker, ColorScheme colors)
          pick) {
    // Read before waiting: the upload goes on if the user leaves the profile.
    final picker = ref.read(avatarPickerProvider);
    final store = ref.read(avatarStoreProvider);
    final colors = Theme.of(context).colorScheme;
    return _run(() async {
      final jpeg = await pick(picker, colors);
      if (jpeg == null) return;
      if (mounted) setState(() => _busy = true);
      await store.upload(widget.user.id, jpeg);
    });
  }

  Future<void> _remove() async {
    final store = ref.read(avatarStoreProvider);
    if (!await confirm(context,
        title: 'Profilbild entfernen',
        message: 'Danach wird wieder dein Anfangsbuchstabe angezeigt.',
        action: 'Entfernen',
        destructive: true)) {
      return;
    }
    if (mounted) setState(() => _busy = true);
    await _run(() => store.remove(widget.user.id));
  }

  /// Runs [task] and tells the user if it fails.
  Future<void> _run(Future<void> Function() task) async {
    try {
      await task();
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code.startsWith('camera_access')) {
        if (await confirm(context,
            title: 'Kein Zugriff auf die Kamera',
            message: 'Erlaube den Zugriff in den Einstellungen, um ein Foto '
                'aufzunehmen.',
            action: 'Einstellungen')) {
          await openAppSettings();
        }
      } else {
        showSnack(context, 'Das Bild konnte nicht geöffnet werden.',
            type: SnackType.error);
      }
    } catch (e) {
      if (kDebugMode) debugPrint('AVATAR: $e');
      if (!mounted) return;
      final offline = e is DioException && e.response == null;
      showSnack(
          context,
          offline
              ? 'Keine Verbindung. Bitte versuche es später noch einmal.'
              : 'Das Profilbild konnte nicht gespeichert werden.',
          type: SnackType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Semantics(
      button: true,
      label: 'Profilbild ändern',
      onTap: _busy ? null : _choose,
      excludeSemantics: true, // else it is read as just the initial
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: cs.primaryContainer.withValues(alpha: 0.4),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                )
              ],
            ),
            child: UserAvatar(
              avatar: widget.user.avatar,
              name: widget.name,
              radius: 50,
              textStyle: theme.textTheme.displayMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _busy ? null : _choose,
                child: _busy
                    ? const Center(child: CircularProgressIndicator())
                    : null,
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: CircleAvatar(
                radius: 15,
                backgroundColor: cs.primary,
                child: Icon(Icons.photo_camera, size: 16, color: cs.onPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
