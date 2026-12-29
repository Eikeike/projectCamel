import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/auth/auth_providers.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/event_edit_screen.dart';
import 'package:project_camel/screens/event_poster_screen.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/widgets/event_recap/event_header.dart';
import 'package:project_camel/widgets/event_recap/own_recap_card.dart';
import 'package:project_camel/widgets/event_recap/recap_awards.dart';
import 'package:project_camel/widgets/event_recap/recap_numbers.dart';
import 'package:project_camel/widgets/event_recap/recap_podium.dart';
import 'package:project_camel/widgets/event_recap/recap_timeline.dart';
import 'package:project_camel/widgets/location_picker.dart';
import 'package:project_camel/widgets/section.dart';
import 'package:project_camel/widgets/session_list.dart';

/// Everything about one event. Watches it by id, so edits and synced changes
/// show up immediately.
class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({super.key, required this.eventId});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eventAsync = ref.watch(eventByIdProvider(eventId));
    final event = eventAsync.value;
    // Only the creator or an admin; the server enforces the same rule.
    final canEdit = event != null &&
        ref.watch(authControllerProvider).canModifyEvent(event);
    final hasPoster = event != null &&
        ref.watch(eventRecapProvider(eventId).select(
            (recap) => recap.value?.recap.posterPodiums.isNotEmpty ?? false));

    return Scaffold(
      // No title: the name is the headline below.
      appBar: AppBar(
        actions: [
          if (hasPoster)
            IconButton(
              icon: Icon(Icons.adaptive.share),
              tooltip: 'Als Bild teilen',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => EventPosterScreen(eventId: eventId)),
              ),
            ),
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Bearbeiten',
              onPressed: () => _edit(context, event),
            ),
        ],
      ),
      body: eventAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) =>
            const Center(child: Text('Fehler beim Laden des Events')),
        data: (event) => event == null
            ? const Center(child: Text('Dieses Event gibt es nicht mehr'))
            : _EventDetails(event: event),
      ),
    );
  }

  Future<void> _edit(BuildContext context, Event event) async {
    final deleted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        // A close button instead of the back arrow: leaving discards.
        fullscreenDialog: true,
        builder: (_) => EventEditScreen(event: event),
      ),
    );
    // Nothing left to show: back to where the details were opened from.
    if (deleted == true && context.mounted) Navigator.pop(context);
  }
}

void _openRun(BuildContext context, Session run) => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => SessionScreen(session: run)),
    );

class _EventDetails extends ConsumerWidget {
  const _EventDetails({required this.event});

  final Event event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recapAsync = ref.watch(eventRecapProvider(event.id));
    // Wait, so the sections don't push the runs down once they are there. If
    // the recap fails, the rest of the page still works.
    if (recapAsync.isLoading && !recapAsync.hasValue && !recapAsync.hasError) {
      return const Center(child: CircularProgressIndicator());
    }
    final recap = recapAsync.value?.recap;
    final own = recapAsync.value?.own;
    final location = event.location;

    final sections = [
      EventHeader(
        event: event,
        isRunning: recap?.phase == EventPhase.running,
      ),
      if (recap == null && recapAsync.hasError)
        Text(
          'Fehler beim Laden der Auswertung',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (recap != null && recap.runCount > 0) RecapNumbers(recap: recap),
      if (recap?.mainSizeML case final size?)
        RecapPodium(
          podiums: recap!.podiums,
          mainSizeML: size,
          onRunTap: (run) => _openRun(context, run),
        ),
      if (recap != null && recap.awards.isNotEmpty)
        RecapAwards(awards: recap.awards, isMultiDay: recap.isMultiDay),
      if (recap != null && recap.hasTimeline) RecapTimeline(recap: recap),
      if (own != null) OwnRecapCard(own: own, isMultiDay: recap!.isMultiDay),
      if (location != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Veranstaltungsort'),
            const SizedBox(height: 12),
            LocationPicker(
              // The map only centers on the place it starts with.
              key: ValueKey(location),
              location: location,
              isEditing: false,
              onChanged: (_) {},
            ),
          ],
        ),
    ];

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final section in sections) ...[
                  section,
                  const SizedBox(height: 24),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          sliver: _EventRuns(eventId: event.id),
        ),
      ],
    );
  }
}

/// A sliver, see [SliverSessionList].
class _EventRuns extends ConsumerWidget {
  const _EventRuns({required this.eventId});

  final String eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;

    return SliverMainAxisGroup(
      slivers: [
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: SectionTitle('Alle Trichterungen'),
          ),
        ),
        ref.watch(sessionsByEventIDProvider(eventId)).when(
              loading: () => const SliverToBoxAdapter(
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, __) => SliverToBoxAdapter(
                child: Text(
                  'Fehler beim Laden der Trichterungen',
                  style: TextStyle(color: cs.error),
                ),
              ),
              data: (sessions) => sessions.isEmpty
                  ? SliverToBoxAdapter(
                      child: Text(
                        'Noch keine Trichterungen',
                        style: TextStyle(color: cs.onSurfaceVariant),
                      ),
                    )
                  : SliverSessionList(
                      sessions: sessions,
                      showEvent: false,
                      onSessionTap: (session) => _openRun(context, session),
                    ),
            ),
      ],
    );
  }
}
