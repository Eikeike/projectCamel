import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/widgets/event_poster.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'package:share_plus/share_plus.dart';

/// Shows the poster of an event and shares exactly that as an image.
class EventPosterScreen extends ConsumerStatefulWidget {
  const EventPosterScreen({super.key, required this.eventId});

  final String eventId;

  @override
  ConsumerState<EventPosterScreen> createState() => _EventPosterScreenState();
}

class _EventPosterScreenState extends ConsumerState<EventPosterScreen> {
  final _posterKey = GlobalKey();

  /// Off at first: an event is often at someone's home, and a shared image
  /// can't be taken back.
  bool _showLocation = false;
  bool _isSharing = false;

  Future<void> _share() async {
    setState(() => _isSharing = true);
    try {
      final png = await _render();
      await ref.read(shareProvider).share(ShareParams(
            files: [XFile.fromData(png, mimeType: 'image/png')],
            fileNameOverrides: const ['event.png'],
          ));
    } catch (e) {
      debugPrint('Sharing the poster failed: $e');
      if (mounted) {
        showSnack(context, 'Teilen fehlgeschlagen', type: SnackType.error);
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  /// The poster as a PNG.
  Future<Uint8List> _render() async {
    // Right after opening the screen, the logo may still be missing.
    await precacheImage(EventPoster.logo, context);
    await WidgetsBinding.instance.endOfFrame;
    final poster =
        _posterKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await poster.toImage(pixelRatio: EventPoster.pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = ref.watch(eventByIdProvider(widget.eventId)).value;
    final recap = ref.watch(eventRecapProvider(widget.eventId)).value?.recap;
    // Synced changes can delete the event or its runs while this is open.
    final hasPoster =
        event != null && recap != null && recap.posterPodiums.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Als Bild teilen')),
      body: !hasPoster
          ? const Center(child: Text('Hier gibt es nichts zu teilen'))
          : SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: FittedBox(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: RepaintBoundary(
                            key: _posterKey,
                            child: EventPoster(
                              event: event,
                              recap: recap,
                              showLocation: _showLocation,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (event.location != null)
                    SwitchListTile(
                      title: const Text('Koordinaten zeigen'),
                      subtitle: const Text(
                          'Damit findet jeder, der das Bild sieht, den Ort'),
                      value: _showLocation,
                      onChanged: (show) => setState(() => _showLocation = show),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _isSharing ? null : _share,
                        icon: Icon(Icons.adaptive.share),
                        label: const Text('Teilen'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
