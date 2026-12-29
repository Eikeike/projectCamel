import 'dart:math';

import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/event_recap.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/volume_filter.dart';
import 'package:project_camel/services/session_calculator_service.dart';

/// Calculates the recap of an event. Everything it needs is passed in, also
/// the current time, so the same input always gives the same result.
///
/// Runs of deleted accounts (no userID) count for the totals and the days,
/// but can't win anything.
class EventRecapService {
  const EventRecapService._();

  /// A night belongs to the day it started on: a party day runs from this
  /// hour to the same hour of the next day, in local time.
  static const partyDayStartHour = 7;

  static const _minRunsForAwards = 5;
  static const _minPeopleForAwards = 2;
  static const _awardsPerTone = 3;

  static const _minPauseMS = 500;
  static const _minSlowdownPercent = 10;
  static const _maxDoubleShot = Duration(minutes: 10);

  /// [runs] are the event's runs with their measurements, [earlierRuns] all
  /// runs of their users from before the first of them. "Earlier" doesn't move
  /// with later runs, so the recap of an old event never changes.
  static EventRecap calculate({
    required Event event,
    required List<Session> runs,
    required List<Session> earlierRuns,
    required DateTime now,
  }) {
    final all = [...runs]..sort(_byTime);
    final known = _known(all);
    final people = {for (final run in known) run.userID!};
    final mainSize = _mainSize(known);
    // Odd sizes get no podium of their own: 250 and 251 ml would both be
    // "0.25 L". Only if nobody drank a standard one, the main size is odd.
    final sizes = {
      for (final run in known)
        if (_isTimed(run) &&
            (VolumeFilter.isStandardSize(run.volumeML) ||
                run.volumeML == mainSize))
          run.volumeML,
    }.toList()
      ..sort();
    final phase = phaseOf(event, lastRun: all.lastOrNull?.startedAt, now: now);

    return EventRecap(
      phase: phase,
      runCount: all.length,
      participants: _participants(known),
      totalVolumeML: _volume(all),
      totalDurationMS: all.fold(0, (sum, run) => sum + run.durationMS),
      mainSizeML: mainSize,
      podiums: [for (final size in sizes) _podium(known, size)],
      awards: all.length < _minRunsForAwards ||
              people.length < _minPeopleForAwards
          ? const []
          : chooseAwards(
              earnedAwards(
                  runs: known,
                  earlierRuns: earlierRuns,
                  isOver: phase == EventPhase.over),
              podium: _ranking(known, mainSize).take(3).toList()),
      days: [
        for (final MapEntry(key: date, value: runs)
            in _groupBy(all, (run) => partyDayOf(run.startedAt)).entries)
          _day(date, runs),
      ],
    );
  }

  /// The part of [userID], or null if they have no run. The other parameters
  /// are those of [calculate].
  static OwnRecap? own({
    required String userID,
    required List<Session> runs,
    required List<Session> earlierRuns,
  }) {
    final known = _known([...runs]..sort(_byTime));
    final own = known.where((run) => run.userID == userID).toList();
    if (own.isEmpty) return null;

    final ranking = _ranking(known, _mainSize(known));
    final place = ranking.indexWhere((run) => run.userID == userID);
    return OwnRecap(
      runCount: own.length,
      volumeML: _volume(own),
      best: place >= 0
          ? ranking[place]
          : _ranking(own, _mainSize(own)).firstOrNull,
      rank: place >= 0 ? place + 1 : null,
      rankedPeople: ranking.length,
      personalBests: _personalBests(own, earlierRuns),
    );
  }

  /// An event ends with its last party day, or with that of its last run if
  /// people kept going. One without dates and runs is still to come.
  static EventPhase phaseOf(Event event,
      {required DateTime? lastRun, required DateTime now}) {
    final from = _calendarDay(event.dateFrom);
    final to = _calendarDay(event.dateTo);
    final days = [
      if (from != null) from,
      if (to != null) to,
      if (lastRun != null) partyDayOf(lastRun),
    ];
    if (days.isEmpty) return EventPhase.upcoming;

    final today = partyDayOf(now);
    if (days.every(today.isAfter)) return EventPhase.over;
    final started = lastRun != null || from == null || !today.isBefore(from);
    return started ? EventPhase.running : EventPhase.upcoming;
  }

  /// The day (at midnight) whose night [time] belongs to.
  static DateTime partyDayOf(DateTime time) {
    final local = time.toLocal();
    return DateTime(local.year, local.month,
        local.hour < partyDayStartHour ? local.day - 1 : local.day);
  }

  /// Event dates are plain days, their time of day means nothing.
  static DateTime? _calendarDay(DateTime? date) {
    if (date == null) return null;
    final local = date.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  /// By the clock, so nights with a time change need no special care.
  static Duration _sincePartyDayStart(DateTime time) {
    final local = time.toLocal();
    return Duration(
      hours: (local.hour - partyDayStartHour) % 24,
      minutes: local.minute,
      seconds: local.second,
    );
  }

  // --- RUNS ---

  static int _byTime(Session a, Session b) {
    final byTime = a.startedAt.compareTo(b.startedAt);
    return byTime != 0 ? byTime : a.id.compareTo(b.id);
  }

  static List<Session> _known(List<Session> runs) =>
      [for (final run in runs) if (run.userID != null) run];

  /// Whether time and size are known, i.e. the run can be compared.
  static bool _isTimed(Session run) => run.durationMS > 0 && run.volumeML > 0;

  static int _volume(Iterable<Session> runs) =>
      runs.fold(0, (sum, run) => sum + run.volumeML);

  static Map<K, List<Session>> _groupBy<K>(
      Iterable<Session> runs, K Function(Session run) key) {
    final groups = <K, List<Session>>{};
    for (final run in runs) {
      groups.putIfAbsent(key(run), () => []).add(run);
    }
    return groups;
  }

  /// The runs of each person in each size.
  static Map<(String, int), List<Session>> _byPersonAndSize(
          Iterable<Session> runs) =>
      _groupBy(runs.where(_isTimed), (run) => (run.userID!, run.volumeML));

  static Session _fastest(List<Session> runs) =>
      runs.reduce((best, run) => run.durationMS < best.durationMS ? run : best);

  /// The size with the most runs. Odd sizes only count if nobody drank a
  /// standard one.
  static int? _mainSize(List<Session> runs) {
    final bySize = _groupBy(runs.where(_isTimed), (run) => run.volumeML);
    var sizes = bySize.keys.where(VolumeFilter.isStandardSize).toList();
    if (sizes.isEmpty) sizes = bySize.keys.toList();
    if (sizes.isEmpty) return null;

    int people(int size) => {for (final run in bySize[size]!) run.userID}.length;
    return sizes.reduce((a, b) {
      var order = bySize[a]!.length.compareTo(bySize[b]!.length);
      if (order == 0) order = people(a).compareTo(people(b));
      if (order == 0) order = a.compareTo(b);
      return order >= 0 ? a : b;
    });
  }

  /// Each person's fastest run in [size], fastest first.
  static List<Session> _ranking(List<Session> runs, int? size) {
    final inSize =
        runs.where((run) => _isTimed(run) && run.volumeML == size);
    return [
      for (final own in _groupBy(inSize, (run) => run.userID).values)
        _fastest(own),
    ]..sort((a, b) {
        final byDuration = a.durationMS.compareTo(b.durationMS);
        return byDuration != 0 ? byDuration : _byTime(a, b);
      });
  }

  static SizePodium _podium(List<Session> runs, int size) {
    final podium = _ranking(runs, size).take(3).toList();
    final race = [
      for (final (i, run) in podium.indexed)
        if (SessionCalculatorService.parseTicks(run.valuesJSON)
            case final ticks when ticks.isNotEmpty)
          (place: i + 1, run: run, ticks: ticks),
    ];
    return (
      sizeML: size,
      runs: podium,
      race: race.length < 2 ? const [] : race,
    );
  }

  /// By volume, then by runs, then who started first.
  static List<Participant> _participants(List<Session> runs) {
    final byPerson = _groupBy(runs, (run) => run.userID!).values.toList()
      ..sort((a, b) {
        var order = _volume(b).compareTo(_volume(a));
        if (order == 0) order = b.length.compareTo(a.length);
        return order != 0 ? order : _byTime(a.first, b.first);
      });
    return [
      for (final own in byPerson)
        (
          userID: own.first.userID!,
          name: own.first.userDisplayName ?? 'Unbekannt',
        ),
    ];
  }

  static List<PersonalBest> _personalBests(
      List<Session> runs, List<Session> earlierRuns) {
    final earlier = _byPersonAndSize(_known(earlierRuns));
    return [
      for (final MapEntry(:key, value: own) in _byPersonAndSize(runs).entries)
        if (earlier[key] case final before?)
          if ((run: _fastest(own), previousMS: _fastest(before).durationMS)
              case final best when best.run.durationMS < best.previousMS)
            best,
    ]..sort((a, b) {
        final byGain = _gain(b).compareTo(_gain(a));
        return byGain != 0 ? byGain : _byTime(a.run, b.run);
      });
  }

  /// The improvement in %.
  static double _gain(PersonalBest best) =>
      (best.previousMS - best.run.durationMS) * 100 / best.previousMS;

  // --- AWARDS ---

  /// Every award somebody earned, in the order of [AwardType]. More than are
  /// shown, see [chooseAwards].
  static List<RecapAward> earnedAwards({
    required List<Session> runs,
    required List<Session> earlierRuns,
    required bool isOver,
  }) {
    final known = _known([...runs]..sort(_byTime));
    return [
      _fireHose(known),
      _improvement(known, earlierRuns),
      _firstRun(known, earlierRuns),
      _clockwork(known),
      _bottomless(known),
      _slowest(known),
      _longestPause(known),
      _slowdown(known),
      _doubleShot(known),
      if (isOver) _lastRound(known),
    ].nonNulls.toList();
  }

  /// The award with the highest [score], the first one if there are several.
  static RecapAward? _top(Iterable<RecapAward> awards,
      {double Function(RecapAward award)? score}) {
    score ??= (award) => award.value;
    RecapAward? top;
    for (final award in awards) {
      if (top == null || score(award) > score(top)) top = award;
    }
    return top;
  }

  static RecapAward? _lowest(Iterable<RecapAward> awards) =>
      _top(awards, score: (award) => -award.value);

  static RecapAward? _fireHose(List<Session> runs) => _top([
        for (final run in runs)
          if (SessionCalculatorService.flowCurve(
            SessionCalculatorService.parseTicks(run.valuesJSON),
            run.calibrationFactor?.toDouble() ??
                SessionCalculatorService.defaultCalibrationFactor,
          )
              case final curve when curve.isNotEmpty)
            RecapAward(AwardType.fireHose, [run],
                SessionCalculatorService.peakFlow(curve)),
      ]);

  static RecapAward? _improvement(
      List<Session> runs, List<Session> earlierRuns) {
    final best = _personalBests(runs, earlierRuns).firstOrNull;
    return best == null
        ? null
        : RecapAward(AwardType.improvement, [best.run], _gain(best));
  }

  static RecapAward? _firstRun(List<Session> runs, List<Session> earlierRuns) {
    final experienced = {for (final run in earlierRuns) run.userID};
    final byPerson = _groupBy(runs, (run) => run.userID);
    final firsts = [
      for (final MapEntry(key: userID, value: own) in byPerson.entries)
        if (!experienced.contains(userID)) own.first,
    ];
    // Nothing special if it was everyone's first.
    if (firsts.isEmpty || firsts.length == byPerson.length) return null;
    return RecapAward(AwardType.firstRun, firsts, firsts.length.toDouble());
  }

  static RecapAward? _clockwork(List<Session> runs) => _lowest([
        for (final own in _byPersonAndSize(runs).values)
          if (own.length >= 3)
            RecapAward(AwardType.clockwork, own,
                _variation([for (final run in own) run.durationMS])),
      ]);

  /// Standard deviation / mean.
  static double _variation(List<int> values) {
    final mean = values.reduce((a, b) => a + b) / values.length;
    final squares =
        values.fold(0.0, (sum, value) => sum + pow(value - mean, 2));
    return sqrt(squares / values.length) / mean;
  }

  static RecapAward? _bottomless(List<Session> runs) {
    final awards = [
      for (final own in _groupBy(runs, (run) => run.userID).values)
        RecapAward(AwardType.bottomless, own, _volume(own).toDouble()),
    ];
    final top = _top(awards);
    if (top == null || top.runs.length < 2) return null;
    final isTie = awards.where((a) => a.value == top.value).length > 1;
    return isTie ? null : top;
  }

  static RecapAward? _slowest(List<Session> runs) {
    final mainSize = _mainSize(runs);
    final inSize = [
      for (final run in runs)
        if (_isTimed(run) && run.volumeML == mainSize) run,
    ];
    if (inSize.length < 4) return null;
    final slowest = _top([
      for (final run in inSize)
        RecapAward(AwardType.slowest, [run], run.durationMS.toDouble()),
    ])!;
    final onPodium = {
      for (final run in _ranking(runs, mainSize).take(3)) run.userID,
    };
    return onPodium.contains(slowest.runs.single.userID) ? null : slowest;
  }

  static RecapAward? _longestPause(List<Session> runs) => _top([
        for (final run in runs)
          if (SessionCalculatorService.longestPause(
                  SessionCalculatorService.parseTicks(run.valuesJSON))
              case final pause? when pause.lengthMS >= _minPauseMS)
            RecapAward(
                AwardType.longestPause, [run], pause.lengthMS.toDouble(),
                pauseStartMS: pause.startMS),
      ]);

  static RecapAward? _slowdown(List<Session> runs) => _top([
        for (final day
            in _groupBy(runs, (run) => partyDayOf(run.startedAt)).values)
          for (final own in _byPersonAndSize(day).values)
            if (_slowdownPercent(own.first.durationMS, own.last.durationMS)
                case final percent when percent >= _minSlowdownPercent)
              RecapAward(
                  AwardType.slowdown, [own.first, own.last], percent),
      ]);

  static double _slowdownPercent(int firstMS, int lastMS) =>
      (lastMS - firstMS) * 100 / firstMS;

  static RecapAward? _doubleShot(List<Session> runs) => _lowest([
        for (final own in _groupBy(runs, (run) => run.userID).values)
          for (var i = 1; i < own.length; i++)
            if (own[i].startedAt.difference(own[i - 1].startedAt)
                case final gap when gap <= _maxDoubleShot)
              RecapAward(AwardType.doubleShot, [own[i - 1], own[i]],
                  gap.inMilliseconds.toDouble()),
      ]);

  static RecapAward? _lastRound(List<Session> runs) => _top([
        for (final run in runs)
          RecapAward(AwardType.lastRound, [run],
              _sincePartyDayStart(run.startedAt).inMilliseconds.toDouble()),
      ]);

  /// Up to three awards per tone; if one tone has fewer, the other fills up.
  /// Always takes the award whose people were shown least so far, so everyone
  /// gets their share.
  static List<RecapAward> chooseAwards(List<RecapAward> earned,
      {required List<Session> podium}) {
    final left = [...earned];
    int available(AwardTone tone) =>
        left.where((award) => award.type.tone == tone).length;
    final high = available(AwardTone.high);
    final low = available(AwardTone.low);
    final places = {
      AwardTone.high: _awardsPerTone + max(0, _awardsPerTone - low),
      AwardTone.low: _awardsPerTone + max(0, _awardsPerTone - high),
    };

    final shown = <String, int>{for (final run in podium) run.userID!: 1};
    int timesShown(RecapAward award) =>
        award.userIDs.map((id) => shown[id] ?? 0).reduce(min);

    final chosen = <RecapAward>[];
    while (true) {
      final next = _top(
          left.where((award) => places[award.type.tone]! > 0),
          score: (award) => -timesShown(award).toDouble());
      if (next == null) break;
      left.remove(next);
      chosen.add(next);
      places.update(next.type.tone, (places) => places - 1);
      for (final id in next.userIDs) {
        shown.update(id, (times) => times + 1, ifAbsent: () => 1);
      }
    }
    return chosen..sort((a, b) => a.type.index.compareTo(b.type.index));
  }

  // --- DAYS ---

  static RecapDay _day(DateTime date, List<Session> runs) {
    final hours = [
      for (final run in runs) _sincePartyDayStart(run.startedAt).inHours,
    ];
    final first = hours.reduce(min);
    final runsPerHour = List.filled(hours.reduce(max) - first + 1, 0);
    for (final hour in hours) {
      runsPerHour[hour - first]++;
    }
    return RecapDay(
      date: date,
      runCount: runs.length,
      volumeML: _volume(runs),
      firstHour: (partyDayStartHour + first) % 24,
      runsPerHour: runsPerHour,
      slowdownPercent: _daySlowdown(runs),
    );
  }

  /// Compares the median speed (L/s) of the first and last third.
  static double? _daySlowdown(List<Session> runs) {
    final speeds = [
      for (final run in runs)
        if (_isTimed(run))
          SessionCalculatorService.calculateAverageFlow(
              run.durationMS, run.volumeML),
    ];
    if (speeds.length < 9) return null;
    final third = speeds.length ~/ 3;
    final early = _median(speeds.sublist(0, third));
    final late = _median(speeds.sublist(speeds.length - third));
    final percent = (early - late) * 100 / early;
    return percent >= _minSlowdownPercent ? percent : null;
  }

  static double _median(List<double> values) {
    final sorted = [...values]..sort();
    final middle = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[middle]
        : (sorted[middle - 1] + sorted[middle]) / 2;
  }
}
