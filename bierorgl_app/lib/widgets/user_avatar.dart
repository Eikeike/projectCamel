import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';

/// A user's profile picture. Shows the first letter of [name] if there is
/// none, or while it can't be loaded.
class UserAvatar extends ConsumerWidget {
  const UserAvatar({
    super.key,
    required this.avatar,
    required this.name,
    required this.radius,
    this.backgroundColor,
    this.textStyle,
  });

  final AvatarKey? avatar;
  final String? name;
  final double radius;
  final Color? backgroundColor;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avatar = this.avatar;
    final file =
        avatar == null ? null : ref.watch(avatarFileProvider(avatar)).value;
    final name = this.name ?? '';

    return CircleAvatar(
      radius: radius,
      backgroundColor:
          backgroundColor ?? Theme.of(context).colorScheme.primaryContainer,
      foregroundImage: file == null
          ? null
          // Decoded at the size it is shown, long lists stay light.
          : ResizeImage(FileImage(file),
              width: (radius * 2 * MediaQuery.devicePixelRatioOf(context))
                  .round()),
      onForegroundImageError: file == null ? null : (_, __) {},
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: textStyle,
      ),
    );
  }
}
