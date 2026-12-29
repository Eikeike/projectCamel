import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/group_screen.dart';
import 'package:project_camel/screens/join_screen.dart';
import 'package:project_camel/widgets/section.dart';

/// "Meine Gruppen" on the profile: choose the active group, open one, join or
/// create another. Shows nothing if we don't know the groups.
class GroupsCard extends ConsumerWidget {
  const GroupsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(groupsProvider).value ?? const [];
    if (groups.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    void open(AppGroup group) => Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => GroupScreen(groupID: group.id)));

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Meine Gruppen'),
          if (groups.length > 1)
            Text(
              'Events und Leaderboard zeigen die ausgewählte Gruppe.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          const SizedBox(height: 8),
          SectionCard(
            child: Column(
              children: [
                if (groups.length > 1)
                  _choice(context, ref, groups, open)
                else
                  // Nothing to choose, so the whole row opens it.
                  ListTile(
                    leading: const Icon(Icons.group_outlined),
                    title: Text(groups.single.name),
                    subtitle: Text(formatPeople(groups.single.memberCount)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => open(groups.single),
                  ),
                const Divider(indent: 16, endIndent: 16, height: 1),
                ListTile(
                  leading: const Icon(Icons.group_add_outlined),
                  title: const Text('Beitreten oder neue Gruppe'),
                  onTap: () => Navigator.push(context, JoinScreen.route()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _choice(BuildContext context, WidgetRef ref, List<AppGroup> groups,
          void Function(AppGroup group) open) =>
      RadioGroup<String>(
        groupValue: ref.watch(activeGroupProvider),
        onChanged: (id) {
          if (id != null) ref.read(activeGroupProvider.notifier).select(id);
        },
        child: Column(
          children: [
            for (final group in groups)
              Row(
                children: [
                  Expanded(
                    child: RadioListTile<String>(
                      value: group.id,
                      title: Text(group.name),
                      subtitle: Text(formatPeople(group.memberCount)),
                      // In line with the icon of the last row.
                      contentPadding: const EdgeInsets.only(left: 4),
                      horizontalTitleGap: 4,
                    ),
                  ),
                  // Not the tile's `secondary`: screen readers can't reach a
                  // button in there.
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    tooltip: '${group.name} öffnen',
                    onPressed: () => open(group),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
          ],
        ),
      );
}
