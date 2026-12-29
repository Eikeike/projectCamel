import 'dart:math';

import 'package:flutter/material.dart';
import 'package:project_camel/core/formatters.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/user.dart';

const _orange = Color(0xFFF7812B);
const _darkOrange = Color(0xFFEE7119);
const _black = Color(0xFF1D1712);

/// An event as a festival poster, to share as an image: the podiums are the
/// headliners, everyone else is in the lineup below. All in capitals, because
/// "l" and "I" look the same in this font.
///
/// Always has the same [size] and looks, whatever the theme and the text size
/// of the phone are.
class EventPoster extends StatelessWidget {
  const EventPoster({
    super.key,
    required this.event,
    required this.recap,
    this.showLocation = false,
  });

  final Event event;

  /// Needs at least one of [EventRecap.posterPodiums].
  final EventRecap recap;

  /// Whether the coordinates of the event are on it.
  final bool showLocation;

  /// The format of a story (9:16).
  static const size = Size(360, 640);

  /// Makes the image 1080 x 1920.
  static const pixelRatio = 3.0;

  static const logo = AssetImage('assets/images/Logo_ohneText.png');

  /// At the top and bottom, Instagram covers a story with its own buttons. Only
  /// the logo and the name of the app are there.
  static const _margin = EdgeInsets.fromLTRB(24, 84, 24, 84);

  @override
  Widget build(BuildContext context) {
    final podiums = recap.posterPodiums;
    final lineup = [for (final name in recap.posterLineup) _nameOnPoster(name)];

    return MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.noScaling, boldText: false),
      child: DefaultTextStyle(
        style: const TextStyle(
            fontFamily: 'Anton', color: _black, fontSize: 15, height: 1.3),
        textAlign: TextAlign.center,
        child: SizedBox.fromSize(
          size: size,
          child: CustomPaint(
            painter: const _RaysPainter(),
            child: Stack(
              children: [
                const Positioned(
                  top: 12,
                  left: 0,
                  right: 0,
                  height: 62,
                  child: Image(image: logo),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: _margin,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _header(),
                        for (final podium in podiums)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: _Podium(podium,
                                scale: podiums.length == 1 ? 1.6 : 1),
                          ),
                        // Takes what the others leave.
                        if (lineup.isNotEmpty)
                          Flexible(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: _Lineup(lineup),
                            ),
                          ),
                        _numbers(),
                      ],
                    ),
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 34,
                  child: Text('BIERORGL',
                      style: TextStyle(fontSize: 20, letterSpacing: 6)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final dates = formatDateRange(event.dateFrom, event.dateTo);
    final location = showLocation ? event.location : null;

    return Column(
      children: [
        if (event.name.isNotEmpty) _Title(event.name.toUpperCase()),
        if (dates != null) Text(dates, style: const TextStyle(fontSize: 16)),
        if (location != null)
          Text(formatCoordinates(location.latitude, location.longitude),
              style: const TextStyle(fontSize: 13)),
        if (recap.phase == EventPhase.running)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: _Label('ZWISCHENSTAND', fontSize: 11),
          ),
      ],
    );
  }

  Widget _numbers() {
    final runs = recap.runCount;
    final people = recap.personCount;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        [
          formatLiters(recap.totalVolumeML, decimals: 1),
          '$runs ${runs == 1 ? 'TRICHTERUNG' : 'TRICHTERUNGEN'}',
          '$people ${people == 1 ? 'PERSON' : 'PERSONEN'}',
        ].join('  |  '),
        style: const TextStyle(fontSize: 16),
      ),
    );
  }
}

/// [displayName] is that of a run or a user.
String _nameOnPoster(String displayName) =>
    withoutGuestMark(displayName).toUpperCase();

/// The name of the event, as large as it fits in two lines.
class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  static const _maxHeight = 88.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final base =
              DefaultTextStyle.of(context).style.copyWith(height: 1.15);
          var fontSize = 58.0;
          while (fontSize > 22 &&
              !_fits(base.copyWith(fontSize: fontSize), constraints.maxWidth)) {
            fontSize -= 2;
          }
          return Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: base.copyWith(fontSize: fontSize),
          );
        },
      );

  bool _fits(TextStyle style, double maxWidth) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: maxWidth);
    final fits = !painter.didExceedMaxLines &&
        painter.height <= _maxHeight &&
        // No word is broken.
        painter.minIntrinsicWidth <= maxWidth;
    painter.dispose();
    return fits;
  }
}

/// Orange on black.
class _Label extends StatelessWidget {
  const _Label(this.text, {required this.fontSize});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: _black,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: fontSize * 0.6),
          child: Text(text,
              style: TextStyle(color: _orange, fontSize: fontSize)),
        ),
      );
}

/// The fastest people in one size, the winner in the largest letters.
class _Podium extends StatelessWidget {
  const _Podium(this.podium, {required this.scale});

  final SizePodium podium;
  final double scale;

  @override
  Widget build(BuildContext context) {
    const line = Expanded(child: Divider(color: _black, thickness: 2));
    return Column(
      children: [
        Row(
          children: [
            line,
            const SizedBox(width: 8),
            _Label(formatSize(podium.sizeML).toUpperCase(),
                fontSize: 14 * scale),
            const SizedBox(width: 8),
            line,
          ],
        ),
        for (final (i, run) in podium.runs.indexed)
          _run(run, fontSize: (i == 0 ? 30 : 20) * scale),
      ],
    );
  }

  Widget _run(Session run, {required double fontSize}) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              _nameOnPoster(run.userDisplayName ?? 'Unbekannt'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fontSize),
            ),
          ),
          SizedBox(width: fontSize * 0.4),
          Text(formatSeconds(run.durationMS),
              style: TextStyle(fontSize: fontSize)),
        ],
      );
}

/// The names of a festival lineup, as large as they fit.
class _Lineup extends StatelessWidget {
  const _Lineup(this.names);

  final List<String> names;

  static const _lineHeight = 1.35;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final style =
              DefaultTextStyle.of(context).style.copyWith(height: _lineHeight);
          final (:fontSize, :lines) = layOutLineup(
            names,
            area: constraints.biggest,
            lineHeight: _lineHeight,
            widthOf: (text) => _widthOf(text, style),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in lines)
                // Only shrinks a line with a single, very long name.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(line, style: style.copyWith(fontSize: fontSize)),
                ),
            ],
          );
        },
      );

  /// At font size 1.
  static double _widthOf(String text, TextStyle style) {
    const fontSize = 100.0;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style.copyWith(fontSize: fontSize)),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width / fontSize;
    painter.dispose();
    return width;
  }
}

/// Spreads [names] over lines, with a dot between two names of a line. Takes
/// the largest font that fits into [area]. If not even the smallest one does,
/// the last names become "+ 12 WEITERE". [widthOf] measures at font size 1.
@visibleForTesting
({double fontSize, List<String> lines}) layOutLineup(
  List<String> names, {
  required Size area,
  required double lineHeight,
  required double Function(String text) widthOf,
}) {
  // Always smaller than the podium.
  const maxFontSize = 17.0, minFontSize = 9.0;
  const dot = ' · ';
  final dotWidth = widthOf('x${dot}x') - 2 * widthOf('x');
  final widths = <String, double>{};
  double width(String name) => widths[name] ??= widthOf(name);

  List<List<String>> wrap(List<String> names, double maxWidth) {
    final lines = <List<String>>[];
    var left = 0.0;
    for (final name in names) {
      final needed = dotWidth + width(name);
      if (lines.isEmpty || needed > left) {
        lines.add([name]);
        left = maxWidth - width(name);
      } else {
        lines.last.add(name);
        left -= needed;
      }
    }
    return lines;
  }

  List<String>? fit(List<String> names, double fontSize) {
    var maxWidth = area.width / fontSize;
    var lines = wrap(names, maxWidth);
    if (lines.length * fontSize * lineHeight > area.height) return null;
    // As narrow as possible, so the last line isn't much shorter.
    final widest = names.map(width).reduce(max);
    while ((maxWidth *= 0.98) > widest) {
      final narrower = wrap(names, maxWidth);
      if (narrower.length > lines.length) break;
      lines = narrower;
    }
    return [for (final line in lines) line.join(dot)];
  }

  for (var size = maxFontSize; size >= minFontSize; size -= 0.5) {
    if (fit(names, size) case final lines?) {
      return (fontSize: size, lines: lines);
    }
  }
  for (var shown = names.length - 2; shown > 0; shown--) {
    final some = [...names.take(shown), '+ ${names.length - shown} WEITERE'];
    if (fit(some, minFontSize) case final lines?) {
      return (fontSize: minFontSize, lines: lines);
    }
  }
  return (fontSize: minFontSize, lines: ['+ ${names.length} WEITERE']);
}

/// The background: rays from behind the logo.
class _RaysPainter extends CustomPainter {
  const _RaysPainter();

  static const _center = Offset(180, 50);
  static const _count = 16;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawPaint(Paint()..color = _orange);
    final rays = Path();
    final circle =
        Rect.fromCircle(center: _center, radius: size.longestSide * 2);
    for (var i = 0; i < _count; i++) {
      rays
        ..moveTo(_center.dx, _center.dy)
        ..arcTo(circle, 2 * pi * i / _count, pi / _count, false)
        ..close();
    }
    canvas
      ..drawPath(rays, Paint()..color = _darkOrange)
      ..restore();
  }

  @override
  bool shouldRepaint(_RaysPainter oldDelegate) => false;
}
