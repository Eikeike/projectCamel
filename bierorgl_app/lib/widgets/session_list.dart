import 'package:flutter/material.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/widgets/session_list_tile.dart';

/// Runs as a sliver for a CustomScrollView: only the visible rows are built,
/// however long the history is.
class SliverSessionList extends StatelessWidget {
  const SliverSessionList({
    super.key,
    required this.sessions,
    required this.onSessionTap,
    this.showAvatar = true,
    this.showEvent = true,
    this.showName = true,
  });

  final List<Session> sessions;
  final void Function(Session) onSessionTap;

  final bool showAvatar;
  final bool showEvent;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SliverList.separated(
      itemCount: sessions.length,
      separatorBuilder: (_, __) => const SizedBox(height: 5),
      itemBuilder: (context, index) {
        final session = sessions[index];

        final isFirst = index == 0;
        final isLast = index == sessions.length - 1;

        final borderRadius = BorderRadius.vertical(
          top: isFirst ? const Radius.circular(14) : Radius.zero,
          bottom: isLast ? const Radius.circular(14) : Radius.zero,
        );

        return Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerLow,
            borderRadius: borderRadius,
          ),
          child: SessionListTile(
            showAvatar: showAvatar,
            showEvent: showEvent,
            showName: showName,
            session: session,
            onTap: () => onSessionTap(session),
          ),
        );
      },
    );
  }
}
