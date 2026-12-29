import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How many characters the code of an invite has.
const inviteCodeLength = 8;

/// The code in what someone typed or pasted: "abcd-efgh", or the whole link.
String normalizeInviteCode(String text) {
  final inLink = RegExp(r'/(?:j|join)/([^/?#\s]+)').firstMatch(text)?.group(1);
  return (inLink ?? text).replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
}

/// "ABCDEFGH" as "ABCD-EFGH", easier to read out.
String formatInviteCode(String code) => code.length == inviteCodeLength
    ? '${code.substring(0, 4)}-${code.substring(4)}'
    : code;

/// The links that open the app, including the one that started it.
final appLinksProvider = Provider<Stream<Uri>>((_) => AppLinks().uriLinkStream);

/// The code of an invite link (`bierorgl://join/<code>`) that wasn't opened
/// yet. It waits here until someone is logged in; AuthGate opens it.
class PendingInviteNotifier extends Notifier<String?> {
  @override
  String? build() {
    final links = ref.watch(appLinksProvider).listen((link) {
      if (link.scheme != 'bierorgl' || link.host != 'join') return;
      final code = normalizeInviteCode(link.path);
      if (code.isNotEmpty) state = code;
    });
    ref.onDispose(links.cancel);
    return null;
  }

  String? take() {
    final code = state;
    state = null;
    return code;
  }
}

final pendingInviteProvider = NotifierProvider<PendingInviteNotifier, String?>(
  PendingInviteNotifier.new,
);
