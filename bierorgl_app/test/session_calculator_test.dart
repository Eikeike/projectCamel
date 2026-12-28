import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/services/session_calculator_service.dart';

void main() {
  test('constant drinking gives a flat flow curve', () {
    // 200 ticks per 0.5 L, one every 10 ms: 0.0025 L / 0.01 s = 0.25 L/s.
    final ticks = [for (var i = 0; i <= 200; i++) 1000 + i * 10];
    final curve = SessionCalculatorService.flowCurve(ticks, 200);

    expect(curve.length, 200);
    expect(curve.first.timeS, closeTo(0.01, 1e-9));
    expect(curve.last.timeS, closeTo(2.0, 1e-9));
    expect(curve.last.volumeL, closeTo(0.5, 1e-9));
    for (final p in curve) {
      expect(p.flow, closeTo(0.25, 1e-9));
    }
    expect(SessionCalculatorService.peakFlow(curve), closeTo(0.25, 1e-9));
  });

  test('smooths over the neighbouring ticks', () {
    // One double-speed gap (0.5 instead of 0.25 L/s) among 13 averaged ones.
    final ticks = [for (var i = 0; i <= 40; i++) i <= 20 ? i * 10 : i * 10 - 5];
    final curve = SessionCalculatorService.flowCurve(ticks, 200);
    expect(SessionCalculatorService.peakFlow(curve),
        closeTo((12 * 0.25 + 0.5) / 13, 1e-9));
  });

  test('suggests a standard size within 10 %, else the measured volume', () {
    expect(SessionCalculatorService.suggestVolume(null), 500);
    expect(SessionCalculatorService.suggestVolume(215), 200);
    expect(SessionCalculatorService.suggestVolume(300), 330);
    expect(SessionCalculatorService.suggestVolume(545), 500);
    expect(SessionCalculatorService.suggestVolume(420), 420);
  });

  test('no curve from too few or simultaneous ticks', () {
    expect(SessionCalculatorService.flowCurve([1, 2, 3, 4], 200), isEmpty);
    expect(SessionCalculatorService.flowCurve([5, 5, 5, 5, 5], 200), isEmpty);
    expect(SessionCalculatorService.peakFlow(const []), 0);
  });

  test('the drunk share ends exactly with the last tick', () {
    final share = SessionCalculatorService.drunkShare;
    const ticks = [1000, 1000, 2000, 4000];
    expect(share(ticks, 0), 0);
    expect(share(ticks, 500), closeTo(0.125, 1e-9)); // on the way to tick one
    expect(share(ticks, 1000), 0.5);
    expect(share(ticks, 3000), closeTo(0.875, 1e-9));
    expect(share(ticks, 3999), lessThan(1));
    expect(share(ticks, 4000), 1);
    expect(share(ticks, 9999), 1);
    expect(share(const [], 1000), 0);
  });

  test('unusable measurements have no ticks', () {
    expect(SessionCalculatorService.parseTicks('[3, 1, 2.0]'), [1, 2, 3]);
    for (final broken in [null, '', 'x', '{}', '[null]', '["1"]', '[1,']) {
      expect(SessionCalculatorService.parseTicks(broken), isEmpty);
    }
  });
}
