import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/invite_screen.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:project_camel/widgets/group_actions.dart';
import 'package:project_camel/widgets/section.dart';
import 'package:project_camel/widgets/user_avatar.dart';

enum _GroupAction { rename, revokeInvites }

enum _MemberAction { makeAdmin, makeMember, remove }

/// A group: who is in it, invite, leave. Its admins manage it here.
class GroupScreen extends ConsumerStatefulWidget {
  const GroupScreen({super.key, required this.groupID});

  final String groupID;

  @override
  ConsumerState<GroupScreen> createState() => _GroupScreenState();
}

class _GroupScreenState extends ConsumerState<GroupScreen> {
  /// A request is running: no second one meanwhile.
  bool _busy = false;

  /// The group as last seen. It stays on the screen while leaving closes it.
  AppGroup? _group;
  bool _leaving = false;

  /// False at first for a group that was only just created.
  bool _found = false;

  Future<bool> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    final done = await tryGroupAction(context, action);
    if (mounted) setState(() => _busy = false);
    return done;
  }

  Future<void> _onGroupAction(_GroupAction action, AppGroup group) async {
    final service = ref.read(groupServiceProvider);
    switch (action) {
      case _GroupAction.rename:
        final name = await askGroupName(context,
            title: 'Gruppe umbenennen',
            action: 'Speichern',
            initial: group.name);
        if (name == null || name == group.name || !mounted) return;
        await _run(() => service.rename(group.id, name));
      case _GroupAction.revokeInvites:
        final ok = await confirm(context,
            title: 'Einladungen widerrufen?',
            message: 'Alle bisherigen Codes und Links dieser Gruppe gelten '
                'dann nicht mehr.',
            action: 'Widerrufen',
            destructive: true);
        if (!ok || !mounted) return;
        final done = await _run(() => service.revokeInvites(group.id));
        if (done && mounted) showSnack(context, 'Einladungen widerrufen');
    }
  }

  Future<void> _onMemberAction(
      _MemberAction action, AppGroup group, GroupMember member) async {
    final service = ref.read(groupServiceProvider);
    final id = member.user.id;
    switch (action) {
      case _MemberAction.makeAdmin:
        await _run(() => service.setAdmin(group.id, id, true));
      case _MemberAction.makeMember:
        await _run(() => service.setAdmin(group.id, id, false));
      case _MemberAction.remove:
        final name = member.user.displayName;
        final ok = await confirm(context,
            title: '$name entfernen?',
            message: 'Die Trichterungen bleiben in der Gruppe. Alle offenen '
                'Einladungen gelten danach nicht mehr.',
            action: 'Entfernen',
            destructive: true);
        if (!ok || !mounted) return;
        await _run(() => service.removeMember(group.id, id));
    }
  }

  Future<void> _leave(AppGroup group, List<GroupMember> members) async {
    final userID = ref.read(authControllerProvider).userId;
    if (userID == null) return;
    final pending =
        await ref.read(groupRepositoryProvider).countPending(group.id);
    if (!mounted) return;
    final isLast = members.every((m) => m.user.id == userID || m.user.isGuest);
    final ok = await confirm(
      context,
      title: 'Gruppe verlassen?',
      message: [
        'Du siehst ihre Events und Trichterungen dann nicht mehr. Deine '
            'eigenen bleiben in der Gruppe und fehlen in deinem Profil.',
        if (isLast)
          'Nach dir ist niemand mehr da: Dann kommt keiner mehr an die Daten '
              'dieser Gruppe.',
        if (pending > 0)
          '${pending == 1 ? 'Ein Eintrag ist' : '$pending Einträge sind'} '
              'noch nicht hochgeladen und '
              '${pending == 1 ? 'kommt' : 'kommen'} nicht mehr in der Gruppe an.',
      ].join('\n\n'),
      action: 'Verlassen',
      destructive: true,
    );
    if (!ok || !mounted) return;
    _leaving = true;
    final service = ref.read(groupServiceProvider);
    final done = await _run(() => service.leave(group.id, userID));
    if (!mounted) return;
    if (done) {
      closeIfOnTop(context);
    } else {
      _leaving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = ref.watch(groupsProvider).value;
    final current =
        groups?.where((group) => group.id == widget.groupID).firstOrNull;
    if (!_leaving || current != null) _group = current;
    final group = _group;
    if (group != null) _found = true;

    if (group == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: _found
              ? const Text('Du bist nicht mehr in dieser Gruppe.')
              : const CircularProgressIndicator(),
        ),
      );
    }

    final members =
        ref.watch(groupMembersProvider(widget.groupID)).value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: Text(group.name),
        actions: [
          if (group.isAdmin)
            PopupMenuButton<_GroupAction>(
              enabled: !_busy,
              tooltip: 'Gruppe verwalten',
              onSelected: (action) => _onGroupAction(action, group),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _GroupAction.rename,
                  child: Text('Umbenennen'),
                ),
                PopupMenuItem(
                  value: _GroupAction.revokeInvites,
                  child: Text('Einladungen widerrufen'),
                ),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            FilledButton.icon(
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                      builder: (_) => InviteScreen(group: group))),
              icon: const Icon(Icons.qr_code),
              label: const Text('Einladen'),
            ),
            const SizedBox(height: 24),
            SectionTitle(formatPeople(group.memberCount)),
            const SizedBox(height: 8),
            SectionCard(
              child: Column(
                children: [
                  for (final member in members) _member(group, member),
                ],
              ),
            ),
            const SizedBox(height: 24),
            TextButton.icon(
              onPressed: _busy ? null : () => _leave(group, members),
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error),
              icon: const Icon(Icons.logout),
              label: const Text('Gruppe verlassen'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _member(AppGroup group, GroupMember member) {
    final user = member.user;
    final isMe =
        user.id == ref.watch(authControllerProvider.select((s) => s.userId));
    final details = [
      if (isMe) 'Du',
      if (member.isAdmin) 'Admin',
      // Guests are shown by their name anyway.
      if (!user.isGuest && user.fullName != null) user.fullName!,
    ];

    return ListTile(
      leading:
          UserAvatar(avatar: user.avatar, name: user.displayName, radius: 20),
      title: Text(user.displayName),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      trailing: !group.isAdmin || isMe
          ? null
          : PopupMenuButton<_MemberAction>(
              enabled: !_busy,
              tooltip: '${user.displayName} verwalten',
              onSelected: (action) => _onMemberAction(action, group, member),
              itemBuilder: (_) => [
                if (!user.isGuest)
                  member.isAdmin
                      ? const PopupMenuItem(
                          value: _MemberAction.makeMember,
                          child: Text('Admin-Rechte entziehen'),
                        )
                      : const PopupMenuItem(
                          value: _MemberAction.makeAdmin,
                          child: Text('Zum Admin machen'),
                        ),
                const PopupMenuItem(
                  value: _MemberAction.remove,
                  child: Text('Aus der Gruppe entfernen'),
                ),
              ],
            ),
    );
  }
}
