import 'package:flutter/material.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/widgets/rounded_list_item.dart';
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
    return SliverList.builder(
      itemCount: sessions.length,
      itemBuilder: (context, index) => RoundedListItem(
        index: index,
        totalCount: sessions.length,
        child: SessionListTile(
          showAvatar: showAvatar,
          showEvent: showEvent,
          showName: showName,
          session: sessions[index],
          onTap: () => onSessionTap(sessions[index]),
        ),
      ),
    );
  }
}
