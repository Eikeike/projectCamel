import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/repositories/sesion_repository.dart';
import 'package:project_camel/services/database_helper.dart';
import 'package:project_camel/services/event_recap_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Friday, 19.6.2026, 20:00 plus [minutes].
DateTime friday([int minutes = 0]) => DateTime(2026, 6, 19, 20, minutes);

var _nextId = 0;

Session run(
  String? user,
  int durationMS, {
  DateTime? at,
  int minute = 0,
  int size = 500,
  String? values,
  int? calibration,
}) =>
    Session(
      id: 'r${(_nextId++).toString().padLeft(4, '0')}',
      userID: user,
      durationMS: durationMS,
      volumeML: size,
      startedAt: at ?? friday(minute),
      valuesJSON: values,
      calibrationFactor: calibration,
      userDisplayName: user,
    );

/// A steady measurement: [count] ticks, one every [stepMS].
List<int> ticks(int count, int stepMS) =>
    [for (var i = 1; i <= count; i++) i * stepMS];

EventRecap recapOf(
  List<Session> runs, {
  List<Session> earlier = const [],
  Event event = const Event(id: 'e', name: 'Fest'),
  DateTime? now,
}) =>
    EventRecapService.calculate(
      event: event,
      runs: runs,
      earlierRuns: earlier,
      now: now ?? DateTime(2026, 12, 1),
    );

/// Makes everyone experienced, so nobody has their first run.
List<Session> before(Iterable<String> users, {int durationMS = 1000}) => [
      for (final user in users)
        run(user, durationMS, at: DateTime(2026, 1, 1), size: 200),
    ];

void main() {
  setUp(() => _nextId = 0);

  test('a party day lasts from 07:00 to 07:00', () {
    final saturday = DateTime(2026, 6, 20);
    DateTime day(DateTime t) => EventRecapService.partyDayOf(t);
    expect(day(DateTime(2026, 6, 20, 6, 59)), DateTime(2026, 6, 19));
    expect(day(DateTime(2026, 6, 20, 7)), saturday);
    expect(day(DateTime(2026, 6, 20, 23, 59)), saturday);
    expect(day(DateTime(2026, 6, 21)), saturday);
    expect(day(DateTime(2026, 6, 21, 3).toUtc()), saturday);
    expect(day(DateTime(2026, 7, 1, 2)), DateTime(2026, 6, 30));
  });

  group('phase', () {
    EventPhase phase(DateTime now,
            {DateTime? from, DateTime? to, DateTime? lastRun}) =>
        EventRecapService.phaseOf(
            Event(id: 'e', name: '', dateFrom: from, dateTo: to),
            lastRun: lastRun,
            now: now);
    // How the form saves dates.
    final from = DateTime.utc(2026, 6, 19, 12);
    final to = DateTime.utc(2026, 6, 21, 12);

    test('with both dates', () {
      expect(phase(DateTime(2026, 6, 18, 20), from: from, to: to),
          EventPhase.upcoming);
      expect(phase(DateTime(2026, 6, 19, 8), from: from, to: to),
          EventPhase.running);
      expect(phase(DateTime(2026, 6, 22, 6, 59), from: from, to: to),
          EventPhase.running);
      expect(phase(DateTime(2026, 6, 22, 7), from: from, to: to),
          EventPhase.over);
    });

    test('with only a start, it ends the morning after', () {
      expect(phase(DateTime(2026, 6, 20, 5), from: from), EventPhase.running);
      expect(phase(DateTime(2026, 6, 20, 7), from: from), EventPhase.over);
    });

    test('a later run extends it', () {
      final lastRun = DateTime(2026, 6, 20, 22);
      expect(phase(DateTime(2026, 6, 21, 3), from: from, lastRun: lastRun),
          EventPhase.running);
      expect(phase(DateTime(2026, 6, 21, 7), from: from, lastRun: lastRun),
          EventPhase.over);
    });

    test('without dates only the runs count', () {
      expect(phase(friday()), EventPhase.upcoming);
      expect(phase(friday(30), lastRun: friday()), EventPhase.running);
      expect(phase(DateTime(2026, 6, 25), lastRun: friday()), EventPhase.over);
    });

    test('a run before the start means it is already going', () {
      expect(
          phase(DateTime(2026, 6, 18, 21),
              from: from, lastRun: DateTime(2026, 6, 18, 20)),
          EventPhase.running);
    });
  });

  group('totals', () {
    test('without runs', () {
      final recap = recapOf([]);
      expect(recap.phase, EventPhase.upcoming);
      expect((recap.runCount, recap.personCount, recap.totalVolumeML),
          (0, 0, 0));
      expect(recap.mainSizeML, isNull);
      expect(recap.podiums, isEmpty);
      expect(recap.awards, isEmpty);
      expect(recap.days, isEmpty);
      expect(recap.strongestDay, isNull);
    });

    test('with one run', () {
      final recap = recapOf([run('a', 4000)]);
      expect((recap.runCount, recap.personCount, recap.totalVolumeML),
          (1, 1, 500));
      expect(recap.mainPodium!.runs.single.userID, 'a');
      expect(recap.awards, isEmpty);
    });

    test('deleted accounts count, but do not win', () {
      final recap = recapOf([run(null, 1000), run('a', 4000), run(null, 1500)]);
      expect((recap.runCount, recap.personCount, recap.totalVolumeML),
          (3, 1, 1500));
      expect(recap.totalDurationMS, 6500);
      expect(recap.mainPodium!.runs.map((r) => r.userID), ['a']);
      expect(recap.days.single.runCount, 3);

      final onlyDeleted = recapOf([for (var i = 0; i < 6; i++) run(null, 900)]);
      expect(onlyDeleted.mainSizeML, isNull);
      expect(onlyDeleted.podiums, isEmpty);
      expect(onlyDeleted.awards, isEmpty);
    });
  });

  group('main size', () {
    int? mainSize(List<(String, int)> runs) =>
        recapOf([for (final (user, size) in runs) run(user, 4000, size: size)])
            .mainSizeML;

    test('is the size drunk most often', () {
      expect(mainSize([('a', 330), ('a', 330), ('b', 500)]), 330);
    });
    test('prefers standard sizes', () {
      expect(mainSize([('a', 400), ('b', 400), ('c', 330)]), 330);
      expect(mainSize([('a', 400), ('b', 400), ('c', 700)]), 400);
    });
    test('tie: more people, then the larger one', () {
      expect(mainSize([('a', 500), ('a', 500), ('b', 330), ('c', 330)]), 330);
      expect(mainSize([('a', 330), ('b', 500)]), 500);
    });
  });

  group('podium and race', () {
    test('has the best run of the three fastest people', () {
      final recap = recapOf([
        run('a', 5000), run('a', 3000), run('b', 2000), run('c', 6000),
        run('d', 4000),
        run('e', 1000, size: 330), // other size
        run('f', 0), // no time
      ]);
      expect(recap.mainPodium!.runs.map((r) => (r.userID, r.durationMS)),
          [('b', 2000), ('a', 3000), ('d', 4000)]);
    });

    test('there is one for every standard size, smallest first', () {
      final recap = recapOf([
        run('a', 5000), run('b', 4000),
        run('a', 2000, size: 330, values: '[1000,2000]'),
        run('b', 3000, size: 330, values: '[1000,3000]'),
        run('c', 9000, size: 200),
        run('c', 3000, size: 250), run('a', 3000, size: 251), // odd sizes
        run('d', 0, size: 200), // no time
        run(null, 900, size: 200), // nobody to put on it
      ]);
      expect([
        for (final podium in recap.podiums)
          (podium.sizeML, podium.runs.map((r) => r.userID).join())
      ], [(200, 'c'), (330, 'ab'), (500, 'ba')]);
      expect(recap.podiums.map((p) => p.race.length), [0, 2, 0]);
      expect(recap.mainPodium!.sizeML, 500);
    });

    test('an odd size only has one if nobody drank a standard one', () {
      final odd = [
        run('a', 5000, size: 250), run('b', 4000, size: 250),
        run('c', 3000, size: 251),
      ];
      expect(recapOf(odd).podiums.single.sizeML, 250);
      expect(recapOf([...odd, run('d', 9000)]).podiums.single.sizeML, 500);
    });

    test('same time: the earlier run wins', () {
      final recap =
          recapOf([run('late', 3000, minute: 9), run('early', 3000, minute: 1)]);
      expect(recap.mainPodium!.runs.map((r) => r.userID), ['early', 'late']);
    });

    test('only runs with a measurement race, and never alone', () {
      final a = run('a', 1000, values: '[500,1000]');
      final b = run('b', 2000, values: '[1000,2000]');
      for (final broken in [null, '', '[]', 'x', '{"a":1}', '["1"]', '[1,']) {
        final c = run('c', 3000, values: broken);
        SizePodium podium(List<Session> runs) => recapOf(runs).mainPodium!;
        expect(podium([a, b, c]).race.map((r) => r.run.userID), ['a', 'b'],
            reason: '$broken');
        expect(podium([a, c]).race, isEmpty, reason: '$broken');
        // The place is the one on the podium, also with a gap before it.
        final d = run('d', 1500, values: broken);
        expect(podium([a, b, d]).race.map((r) => r.place), [1, 3],
            reason: '$broken');
        expect(podium([a, c]).runs, hasLength(2), reason: '$broken');
      }
    });
  });

  group('poster', () {
    List<int> sizes(EventRecap recap) =>
        [for (final podium in recap.posterPodiums) podium.sizeML];

    test('has 0.5 L before 0.33 L, however often they were drunk', () {
      final small = [for (var i = 0; i < 3; i++) run('a', 2000, size: 330)];
      final koelsch = [for (var i = 0; i < 9; i++) run('b', 900, size: 200)];
      expect(sizes(recapOf([...small, ...koelsch, run('c', 5000)])), [500, 330]);
      expect(sizes(recapOf([...small, ...koelsch])), [330]);
      expect(sizes(recapOf([...koelsch, run('c', 5000)])), [500]);
    });

    test('has the main size if nobody drank either', () {
      expect(sizes(recapOf([run('a', 900, size: 200)])), [200]);
      expect(sizes(recapOf([run('a', 900, size: 250)])), [250]);
      expect(sizes(recapOf([])), isEmpty);
      expect(sizes(recapOf([run(null, 900)])), isEmpty);
    });

    test('has everyone else in the lineup, most beer first', () {
      final recap = recapOf([
        run('a', 1000), run('b', 2000), run('c', 3000), // podium 0.5 L
        run('d', 1000, size: 330), // podium 0.33 L
        run('one', 9000, minute: 1),
        run('small', 900, size: 200, minute: 2),
        run('late', 9000, minute: 4), run('early', 9000, minute: 3),
        run('two', 8000, minute: 5), run('two', 8000, minute: 6),
        run('untimed', 0, minute: 7), // was there, but is on no podium
        run(null, 9000), // nobody to name
      ]);
      expect(recap.posterLineup,
          ['two', 'one', 'early', 'late', 'untimed', 'small']);
      expect(recap.personCount, 10);
    });

    test('has nobody in the lineup if all are on a podium', () {
      expect(recapOf([run('a', 1000), run('b', 2000)]).posterLineup, isEmpty);
    });
  });

  group('awards', () {
    RecapAward? award(AwardType type, List<Session> runs,
            {List<Session>? earlier, bool isOver = true}) =>
        EventRecapService.earnedAwards(
          runs: runs,
          earlierRuns:
              earlier ?? before({for (final r in runs) r.userID ?? ''}),
          isOver: isOver,
        ).where((a) => a.type == type).firstOrNull;

    /// Runs hours apart by two people, all the same: nothing special.
    List<Session> filler([int count = 5]) => [
          for (var i = 0; i < count; i++)
            run(i.isEven ? 'x' : 'y', 4000, minute: -60 * i - 60),
        ];

    test('need five runs and two people', () {
      final four = [
        for (final (i, u) in ['a', 'a', 'b', 'b'].indexed)
          run(u, 3000 + 1000 * i, minute: i),
      ];
      expect(recapOf(four).awards, isEmpty);
      expect(recapOf([...four, run('a', 9000)]).awards, isNotEmpty);
      expect(
          recapOf([for (var i = 0; i < 6; i++) run('a', 3000 + i * 1000)])
              .awards,
          isEmpty);
    });

    test('Feuerwehrschlauch: highest peak flow', () {
      final won = award(AwardType.fireHose, [
        ...filler(),
        // 0.0025 L per tick: 0.25 and 0.5 L/s.
        run('a', 2000, values: '${ticks(200, 10)}', calibration: 200),
        run('b', 1000, values: '${ticks(200, 5)}', calibration: 200),
      ])!;
      expect(won.userIDs, {'b'});
      expect(won.value, closeTo(0.5, 1e-9));

      expect(award(AwardType.fireHose, [...filler(), run('a', 1)]), isNull);
    });

    test('Über sich hinausgewachsen: best improvement in the same size', () {
      final earlier = [
        run('a', 5000), run('a', 8000), run('b', 4000), run('c', 9000, size: 330),
      ];
      final won = award(
          AwardType.improvement,
          [
            ...filler(),
            run('a', 4000), // 20 % better than 5000
            run('b', 3600), // 10 %
            run('c', 1000), // no earlier run in this size
          ],
          earlier: earlier)!;
      expect(won.userIDs, {'a'});
      expect(won.value, closeTo(20, 1e-9));

      expect(
          award(AwardType.improvement, [...filler(), run('a', 5000)],
              earlier: earlier),
          isNull);
    });

    test('Jungfernfahrt: first run ever, unless it is for everyone', () {
      final runs = [
        ...filler(),
        run('new', 5000, minute: 5), run('new', 3000, minute: 90),
      ];
      final won =
          award(AwardType.firstRun, runs, earlier: before(['x', 'y']))!;
      expect(won.runs.single.durationMS, 5000);
      expect(won.value, 1);

      expect(award(AwardType.firstRun, runs, earlier: []), isNull);
      expect(award(AwardType.firstRun, runs), isNull);
    });

    test('Uhrwerk: most even times, from three runs', () {
      final won = award(AwardType.clockwork, [
        run('a', 4000, minute: 0), run('a', 4100, minute: 60),
        run('a', 4000, minute: 120),
        run('b', 4000, minute: 0), run('b', 6000, minute: 60),
        run('b', 5000, minute: 120),
        run('c', 4000, minute: 0), run('c', 4000, minute: 60), // only two
      ])!;
      expect(won.userIDs, {'a'});
      expect(won.runs, hasLength(3));
      expect(won.value, closeTo(47.14 / 4033.33, 1e-4));

      expect(
          award(AwardType.clockwork, [
            for (final user in ['a', 'b', 'c'])
              for (final size in [330, 500]) run(user, 4000, size: size),
          ]),
          isNull);
    });

    test('Fass ohne Boden: most beer, no tie, not with a single run', () {
      final won = award(AwardType.bottomless, [...filler(), run('x', 4000)])!;
      expect(won.userIDs, {'x'});
      expect(won.value, 2000);

      // x and y are level.
      expect(award(AwardType.bottomless, filler(6)), isNull);
      expect(
          award(AwardType.bottomless, [...filler(), run('a', 9000, size: 5000)]),
          isNull);
    });

    test('Genießer: slowest in the main size, not on the podium', () {
      final podium = [run('a', 1000), run('b', 2000), run('c', 3000)];
      final won = award(AwardType.slowest, [
        ...podium, run('d', 9000), run('e', 8000),
        run('f', 20000, size: 330), // other size
      ])!;
      expect(won.userIDs, {'d'});
      expect(won.value, 9000);

      expect(
          award(AwardType.slowest,
              [...podium, run('d', 8000), run('a', 9000, minute: 60)]),
          isNull);
      // Only three runs in the main size.
      expect(
          award(AwardType.slowest,
              [...podium, run('d', 9000, size: 330), run('e', 9, size: 330)]),
          isNull);
    });

    test('Denkpause: longest gap, without the dripping at the end', () {
      List<int> withGap(int index, int gapMS) => [
            for (final (i, t) in ticks(100, 20).indexed)
              i >= index ? t + gapMS : t,
          ];
      final won = award(AwardType.longestPause, [
        ...filler(),
        run('a', 3000, values: '${withGap(50, 700)}'),
        run('b', 3000, values: '${withGap(50, 600)}'),
        run('c', 9000, values: '${withGap(97, 5000)}'),
      ])!;
      expect(won.userIDs, {'a'});
      expect(won.value, 720);
      expect(won.pauseStartMS, 1000);

      expect(
          award(AwardType.longestPause,
              [...filler(), run('a', 3000, values: '${withGap(50, 479)}')]),
          isNull);
      expect(
          award(AwardType.longestPause,
              [...filler(), run('a', 3000, values: '${withGap(50, 480)}')]),
          isNotNull);
    });

    test('Formkurve: largest slowdown within a day and size', () {
      final won = award(AwardType.slowdown, [
        run('a', 4000), run('a', 9000, minute: 60),
        run('a', 6000, minute: 120), // 50 %
        run('b', 4000), run('b', 5000, minute: 60), // 25 %
        run('c', 1000), run('c', 9000, minute: 60, size: 330), // other size
        run('d', 1000),
        run('d', 9000, at: DateTime(2026, 6, 20, 20)), // next day
      ])!;
      expect(won.userIDs, {'a'});
      expect(won.runs.map((r) => r.durationMS), [4000, 6000]);
      expect(won.value, closeTo(50, 1e-9));

      List<Session> slower(int ms) =>
          [...filler(), run('a', 4000), run('a', ms, minute: 60)];
      expect(award(AwardType.slowdown, slower(4399)), isNull);
      expect(award(AwardType.slowdown, slower(4400)), isNotNull);
    });

    test('Doppelschlag: two runs within ten minutes', () {
      final won = award(AwardType.doubleShot, [
        ...filler(),
        run('a', 4000), run('a', 4000, minute: 8),
        run('b', 4000, minute: 1), run('b', 4000, minute: 5),
      ])!;
      expect(won.userIDs, {'b'});
      expect(won.value, 4 * 60 * 1000);

      List<Session> apart(int minutes) =>
          [...filler(), run('a', 4000), run('a', 4000, minute: minutes)];
      expect(award(AwardType.doubleShot, apart(10)), isNotNull);
      expect(award(AwardType.doubleShot, apart(11)), isNull);
    });

    test('Letzte Runde: latest at night, once the event is over', () {
      final runs = [
        ...filler(),
        run('a', 4000, at: DateTime(2026, 6, 20, 4, 37)),
        // Later, but earlier in its night.
        run('b', 4000, at: DateTime(2026, 6, 20, 23)),
      ];
      final won = award(AwardType.lastRound, runs)!;
      expect(won.userIDs, {'a'});
      expect(Duration(milliseconds: won.value.toInt()),
          const Duration(hours: 21, minutes: 37));

      expect(award(AwardType.lastRound, runs, isOver: false), isNull);
      bool isShown(DateTime now) => recapOf(runs, now: now)
          .awards
          .any((a) => a.type == AwardType.lastRound);
      expect(isShown(DateTime(2026, 6, 21, 6)), isFalse);
      expect(isShown(DateTime(2026, 6, 21, 7)), isTrue);
    });

    test('runs of deleted accounts earn nothing', () {
      expect(
          EventRecapService.earnedAwards(
            runs: [
              for (var i = 0; i < 6; i++)
                run(null, 3000 + i * 1000,
                    minute: i, values: '[1,2,3,900,901,902,903,904]'),
            ],
            earlierRuns: [],
            isOver: true,
          ),
          isEmpty);
    });

    group('choice', () {
      List<(AwardType, String)> choose(List<(AwardType, String)> earned,
              {List<String> podium = const []}) =>
          [
            for (final award in EventRecapService.chooseAwards(
              [
                for (final (type, users) in earned)
                  RecapAward(
                      type, [for (final u in users.split('')) run(u, 4000)], 1),
              ],
              podium: [for (final user in podium) run(user, 4000)],
            ))
              (award.type, award.userIDs.join()),
          ];

      test('takes three per tone, the first ones if all fit equally', () {
        // Everybody has one.
        final chosen = choose([
          for (final type in AwardType.values) (type, 'abcdefghij'[type.index]),
        ]);
        expect(chosen, [
          (AwardType.fireHose, 'a'),
          (AwardType.improvement, 'b'),
          (AwardType.firstRun, 'c'),
          (AwardType.slowest, 'f'),
          (AwardType.longestPause, 'g'),
          (AwardType.slowdown, 'h'),
        ]);
      });

      test('fills up from the other tone', () {
        final chosen = choose([
          (AwardType.fireHose, 'a'),
          for (final type in AwardType.values.skip(5)) (type, 'b'),
        ]);
        expect(chosen, hasLength(6));

        expect(
            choose([for (final t in AwardType.values.take(5)) (t, 'a')]),
            hasLength(5));
      });

      test('prefers people who were shown least, podium included', () {
        final chosen = choose([
          (AwardType.fireHose, 'a'),
          (AwardType.improvement, 'a'),
          (AwardType.firstRun, 'bc'),
          (AwardType.clockwork, 'b'),
          (AwardType.bottomless, 'd'),
          (AwardType.slowest, 'e'),
          (AwardType.longestPause, 'e'),
          (AwardType.slowdown, 'e'),
          (AwardType.lastRound, 'f'),
        ], podium: [
          'a',
          'b'
        ]);
        expect(chosen, [
          // d and c are new. a and b were both on the podium, and b had the
          // first run too, so the last place is for a.
          (AwardType.fireHose, 'a'),
          (AwardType.firstRun, 'bc'),
          (AwardType.bottomless, 'd'),
          (AwardType.slowest, 'e'),
          (AwardType.longestPause, 'e'),
          (AwardType.lastRound, 'f'),
        ]);
      });

      test('is the same whatever the order of the runs', () {
        final runs = [
          for (final (i, user) in ['a', 'b', 'c', 'd', 'e', 'f'].indexed)
            for (var n = 0; n < 3; n++)
              run(user, 3000 + i * 500 + n * (100 + i * 200),
                  minute: i * 3 + n * (7 + i * 10),
                  values: '${ticks(200, 10 + i)..[100] += 600 + i}'),
        ];
        List<(AwardType, String)> awards(List<Session> runs) => [
              for (final a in recapOf(runs, earlier: before(['a', 'b'])).awards)
                (a.type, a.runs.map((r) => r.id).join()),
            ];
        expect(awards(runs), hasLength(6));
        expect(awards(runs.reversed.toList()), awards(runs));
      });
    });
  });

  group('days', () {
    test('an evening has one entry per hour', () {
      final day = recapOf([
        run('a', 4000, at: DateTime(2026, 6, 19, 22, 10)),
        run('a', 4000, at: DateTime(2026, 6, 19, 23, 5)),
        run('b', 4000, at: DateTime(2026, 6, 19, 23, 50)),
        run('a', 4000, at: DateTime(2026, 6, 20, 1, 59)),
      ]).days.single;
      expect(day.date, DateTime(2026, 6, 19));
      expect(day.firstHour, 22);
      expect(day.runsPerHour, [1, 2, 0, 1]);
      expect(day.primetimeHour, 23);
    });

    test('a festival has one entry per day with runs', () {
      final recap = recapOf([
        run('a', 4000),
        run('a', 4000, at: DateTime(2026, 6, 20, 3)), // still Friday
        run('a', 4000, at: DateTime(2026, 6, 21, 20)),
        run('b', 4000, at: DateTime(2026, 6, 21, 21), size: 1000),
      ]);
      expect(recap.isMultiDay, isTrue);
      expect(recap.days.map((d) => (d.date.day, d.runCount)), [(19, 2), (21, 2)]);
      expect(recap.strongestDay!.date.day, 21); // same count, more beer
    });

    test('getting slower needs nine runs and 10 %', () {
      double? slowdown(List<int> times) => recapOf([
            for (final (i, ms) in times.indexed) run('a', ms, minute: i),
          ]).days.single.slowdownPercent;
      // 0.5 L in 4 s, then in 5 s: 20 % less flow.
      expect(slowdown([4000, 4000, 4000, 1, 1, 1, 5000, 5000, 5000]),
          closeTo(20, 1e-9));
      expect(slowdown([4000, 4000, 4000, 1, 1, 1, 4100, 4100, 4100]), isNull);
      expect(slowdown([4000, 4000, 1, 1, 1, 5000, 5000, 5000]), isNull);
    });
  });

  group('own part', () {
    OwnRecap? own(String user, List<Session> runs,
            [List<Session> earlier = const []]) =>
        EventRecapService.own(userID: user, runs: runs, earlierRuns: earlier);

    test('is missing without an own run', () {
      expect(own('a', [run('b', 4000), run(null, 4000)]), isNull);
    });

    test('has totals, best time, rank and new bests', () {
      final part = own('a', [
        run('a', 4000), run('a', 3500), run('a', 2000, size: 330),
        run('b', 3000), run('c', 5000),
      ], [
        run('a', 3600), run('a', 9000), run('a', 2500, size: 330),
        run('b', 1000),
      ])!;
      expect((part.runCount, part.volumeML), (3, 1330));
      expect(part.best!.durationMS, 3500);
      expect((part.rank, part.rankedPeople), (2, 3));
      expect(part.personalBests.map((b) => (b.run.volumeML, b.previousMS)),
          [(330, 2500), (500, 3600)]); // 20 % before 3 %
    });

    test('without a run in the main size it shows the own best', () {
      final part = own('a', [
        run('a', 2000, size: 330), run('b', 3000), run('c', 5000),
      ])!;
      expect(part.best!.durationMS, 2000);
      expect(part.rank, isNull);
      expect(part.personalBests, isEmpty); // the first one is no improvement
    });
  });

  group('queries', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    late DatabaseHelper db;
    late StreamController<DbTopic> bus;
    late SessionRepository sessions;

    setUp(() async {
      db = DatabaseHelper.forTesting(inMemoryDatabasePath);
      bus = StreamController<DbTopic>.broadcast();
      sessions = SessionRepository(db, bus);
      for (final (id, user, event, minute) in [
        ('old-a', 'a', null, 0),
        ('old-b', 'b', 'other', 5),
        ('old-c', 'c', 'other', 6),
        ('first', 'a', 'e', 10),
        ('second', 'b', 'e', 20),
        ('deleted', 'a', 'e', 30),
        ('elsewhere', 'a', null, 15),
      ]) {
        await sessions.saveSessionForSync(Session(
          id: id,
          userID: user,
          eventID: event,
          durationMS: 4000,
          volumeML: 500,
          startedAt: friday(minute),
          valuesJSON: '[1,2]',
        ));
      }
      await sessions.markSessionAsDeleted('deleted');
    });

    tearDown(() async {
      await db.close();
      await bus.close();
    });

    test("an event's runs come with measurements, oldest first", () async {
      final runs = await sessions.getEventRunsWithValues('e');
      expect(runs.map((r) => (r.id, r.valuesJSON)),
          [('first', '[1,2]'), ('second', '[1,2]')]);
    });

    test('earlier runs of the given people', () async {
      final runs =
          await sessions.getRunsBefore(friday(10), userIDs: {'a', 'b'});
      expect({for (final r in runs) r.id}, {'old-a', 'old-b'});
      expect(runs.first.valuesJSON, isNull);
      expect(await sessions.getRunsBefore(friday(10), userIDs: {}), isEmpty);
    });

    test('the last run of each event', () async {
      final last = await sessions.getLastRunPerEvent();
      expect(last.keys, {'e', 'other'});
      expect(last['e']!.isAtSameMomentAs(friday(20)), isTrue);
    });
  });
}
