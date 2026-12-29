import 'dart:math';

import 'package:flutter/material.dart';

/// A beer funnel with a valve and a hose, [timeMS] after the start signal.
/// Everything that moves follows from the time and [drunk], so it can be drawn
/// for any moment of a run.
class FunnelPainter extends CustomPainter {
  const FunnelPainter({
    required this.drunk,
    required this.timeMS,
    required this.isDone,
    required this.colors,
  });

  /// How much of the beer is gone, from 0 to 1.
  final double drunk;
  final double timeMS;
  final bool isDone;
  final ColorScheme colors;

  /// Everything below is drawn on a canvas of this size and scaled.
  static const designSize = Size(100, 113);

  static const _rimY = 20.0;
  static const _outletY = 82.0;

  /// The surface of a full and an empty funnel: inside its outline, so the last
  /// sips can be seen until the end.
  static const _fullY = 22.0;
  static const _emptyY = 80.0;

  static final _body = Path()
    ..moveTo(12, _rimY)
    ..lineTo(88, _rimY)
    ..lineTo(58, 68)
    ..lineTo(56, _outletY)
    ..lineTo(44, _outletY)
    ..lineTo(42, 68)
    ..close();

  static final _hose = Path()
    ..moveTo(50, _outletY)
    ..lineTo(50, 105);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / designSize.width, size.height / designSize.height);
    // The same two shades in both modes: foam is lighter than beer.
    final (beer, foam) = colors.brightness == Brightness.dark
        ? (colors.inversePrimary, colors.onPrimaryContainer)
        : (colors.primary, colors.primaryContainer);

    _paintHose(canvas, beer);
    canvas.drawPath(_body, _fill(colors.surfaceContainerLowest));
    _paintBeer(canvas, beer, foam);
    canvas
      ..drawPath(_body, _stroke(colors.outline, 3.5))
      ..drawLine(const Offset(8, _rimY), const Offset(92, _rimY),
          _stroke(colors.outline, 4));
    _paintHead(canvas, foam);
    _paintValve(canvas);
    canvas.restore();
  }

  /// Full as long as there is beer in the funnel.
  void _paintHose(Canvas canvas, Color beer) {
    final isFull = drunk > 0 && drunk < 1;
    canvas
      ..drawPath(_hose, _stroke(colors.outline, 11))
      ..drawPath(
          _hose, _stroke(isFull ? beer : colors.surfaceContainerLowest, 6))
      // Mouthpiece
      ..drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(44, 103, 12, 8),
              const Radius.circular(2.5)),
          _fill(colors.outline));
  }

  void _paintBeer(Canvas canvas, Color beer, Color foam) {
    final level = 1 - drunk;
    if (level <= 0) return;
    final top = _emptyY - level * (_emptyY - _fullY);
    final seconds = timeMS / 1000;
    // Gets thinner at the end, else only foam would be left in the neck.
    final foamHeight = min(10.0, (_emptyY - top) * 0.4);
    // The surface is calm at first and in the neck, the last fifth.
    final motion = min(drunk * 15, (level - 0.2) * 3).clamp(0.0, 1.0);
    final whirl = 5 * motion;
    final wave = 1.5 * motion * sin(seconds * 2 * pi);
    Path surface(double y) => Path()
      ..moveTo(0, y + wave)
      ..quadraticBezierTo(25, y - wave, 50, y + whirl)
      ..quadraticBezierTo(75, y - wave, 100, y + wave);

    canvas
      ..save()
      ..clipPath(_body)
      ..drawPath(
          // From the middle of the foam, which covers the edge.
          surface(top + foamHeight / 2)
            ..lineTo(100, 90)
            ..lineTo(0, 90)
            ..close(),
          _fill(beer));
    for (var i = 0; i < 6; i++) {
      // From 0 (at the outlet) to 1 (in the foam).
      final risen = (i * 0.37 + seconds) % 1;
      final height = risen * (_emptyY - top - foamHeight);
      // The funnel gets wider towards the top.
      final x = 50 + ((i * 29) % 40 - 20) * (0.35 + 0.65 * height / 62);
      // Smaller in the neck, so they don't hide the level.
      final radius = (1 + i % 3 * 0.5) * min(1.0, level * 3);
      canvas.drawCircle(Offset(x, _emptyY - height), radius,
          _fill(foam.withValues(alpha: 0.6)));
    }
    canvas
      ..drawPath(surface(top + foamHeight / 2), _stroke(foam, foamHeight))
      ..restore();
  }

  /// The foam above the rim. Sinks into the funnel with the first sip.
  void _paintHead(Canvas canvas, Color foam) {
    final height = 1 - drunk / 0.04;
    if (height <= 0) return;
    canvas
      ..save()
      ..translate(0, _rimY)
      ..scale(1, height)
      ..drawRect(const Rect.fromLTRB(18, -5, 80, 3), _fill(foam));
    for (final (x, y, radius) in const [
      (21.0, -2.0, 7.0),
      (33.0, -6.0, 9.0),
      (48.0, -8.0, 10.0),
      (63.0, -6.0, 9.0),
      (77.0, -2.0, 7.0),
    ]) {
      canvas.drawCircle(Offset(x, y), radius, _fill(foam));
    }
    canvas.restore();
  }

  /// The handle is on the side of the valve, so it doesn't cover the short hose.
  /// It points away from the hose when closed, down along it when open.
  void _paintValve(Canvas canvas) {
    const center = Offset(50, 89.5);
    const pivot = Offset(59.5, 89.5);
    final isOpen = timeMS > 0 && !isDone;
    canvas
      ..drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: center, width: 16, height: 11),
              const Radius.circular(3)),
          _fill(colors.outline))
      ..drawLine(
          pivot,
          pivot + (isOpen ? const Offset(0, 14) : const Offset(14, 0)),
          _stroke(colors.tertiary, 5))
      ..drawCircle(pivot, 3, _fill(colors.tertiary));
  }

  static Paint _fill(Color color) => Paint()..color = color;

  static Paint _stroke(Color color, double width,
          [StrokeCap cap = StrokeCap.round]) =>
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = cap
        ..strokeJoin = StrokeJoin.round;

  @override
  bool shouldRepaint(FunnelPainter old) =>
      drunk != old.drunk ||
      timeMS != old.timeMS ||
      isDone != old.isDone ||
      colors != old.colors;
}
