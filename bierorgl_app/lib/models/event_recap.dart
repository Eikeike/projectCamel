import 'package:flutter/foundation.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/models/volume_filter.dart';

/// Where an event is in time, see EventRecapService.phaseOf.
enum EventPhase { upcoming, running, over }

/// Everything the recap of an event shows. Calculated by EventRecapService.
/// The same for everyone: what only concerns the reader is in [OwnRecap].
@immutable
class EventRecap {
  const EventRecap({
    required this.phase,
    required this.runCount,
    required this.participants,
    required this.totalVolumeML,
    required this.totalDurationMS,
    required this.mainSizeML,
    required this.podiums,
    required this.awards,
    required this.days,
  });

  final EventPhase phase;
  final int runCount;

  /// Everyone who drank, most beer first. Without deleted accounts: nobody
  /// knows how many people they were.
  final List<Participant> participants;
  final int totalVolumeML;

  /// Pure drinking time: the sum of all runs.
  final int totalDurationMS;

  /// The size drunk most often. Null if there is no podium.
  final int? mainSizeML;

  /// One per standard size somebody drank, smallest first. If nobody drank one,
  /// only that of [mainSizeML].
  final List<SizePodium> podiums;

  /// The chosen high- and lowlights, in the order of [AwardType].
  final List<RecapAward> awards;

  /// The party days with runs, oldest first.
  final List<RecapDay> days;

  /// The one of the main size. Awards and "Dein Abend" go by it.
  SizePodium? get mainPodium =>
      podiums.where((podium) => podium.sizeML == mainSizeML).firstOrNull;

  int get personCount => participants.length;

  /// Those on the poster to share: 0.5 L, then 0.33 L. If nobody drank either,
  /// the one of the main size.
  List<SizePodium> get posterPodiums {
    final shown = [
      for (final size in [VolumeFilter.l05, VolumeFilter.l033])
        ...podiums.where((podium) => podium.sizeML == size.ml),
    ];
    if (shown.isNotEmpty) return shown;
    return [if (mainPodium case final podium?) podium];
  }

  /// The names of everyone who isn't on one of the [posterPodiums].
  List<String> get posterLineup {
    final onPodium = {
      for (final podium in posterPodiums)
        for (final run in podium.runs) run.userID,
    };
    return [
      for (final (:userID, :name) in participants)
        if (!onPodium.contains(userID)) name,
    ];
  }

  bool get isMultiDay => days.length > 1;

  /// With only a few runs, a chart of them says nothing.
  bool get hasTimeline => runCount >= 5;

  /// The day with the most runs, then the most beer.
  RecapDay? get strongestDay {
    RecapDay? strongest;
    for (final day in days) {
      if (strongest == null ||
          day.runCount > strongest.runCount ||
          day.runCount == strongest.runCount &&
              day.volumeML > strongest.volumeML) {
        strongest = day;
      }
    }
    return strongest;
  }
}

/// Someone who drank at the event. [name] is how to show them, see Session.
typedef Participant = ({String userID, String name});

/// The best in one size. [runs] are the fastest ones of the up to three fastest
/// people, fastest first. [race] are those that have a measurement, for the
/// replay; empty if there are fewer than two.
typedef SizePodium = ({int sizeML, List<Session> runs, List<RecapRacer> race});

/// A funnel of the race. [ticks] are ms since the start signal, [place] is the
/// one on the podium (not everyone there has a measurement).
typedef RecapRacer = ({int place, Session run, List<int> ticks});

enum AwardTone { high, low }

/// The order matters: if two awards fit equally well, the first one is chosen.
enum AwardType {
  /// "Feuerwehrschlauch": highest peak flow, in L/s.
  fireHose(AwardTone.high),

  /// "Über sich hinausgewachsen": largest improvement on the own best, in %.
  improvement(AwardTone.high),

  /// "Jungfernfahrt": first run ever, one run per person. Value: how many.
  firstRun(AwardTone.high),

  /// "Uhrwerk": most even times in one size. Value: their standard deviation
  /// divided by their mean.
  clockwork(AwardTone.high),

  /// "Fass ohne Boden": most beer, in mL. Holds all runs of the person.
  bottomless(AwardTone.high),

  /// "Genießer": slowest run in the main size, in ms.
  slowest(AwardTone.low),

  /// "Denkpause": longest gap in a run, in ms. See [RecapAward.pauseStartMS].
  longestPause(AwardTone.low),

  /// "Formkurve": largest slowdown from first to last run of a day, in %.
  /// Holds both runs.
  slowdown(AwardTone.low),

  /// "Doppelschlag": shortest time between two runs, in ms. Holds both runs.
  doubleShot(AwardTone.low),

  /// "Letzte Runde": latest run of a night, in ms since the day's start.
  lastRound(AwardTone.low);

  const AwardType(this.tone);

  final AwardTone tone;
}

@immutable
class RecapAward {
  const RecapAward(this.type, this.runs, this.value, {this.pauseStartMS});

  final AwardType type;

  /// The runs it was won with. Their users are the winners.
  final List<Session> runs;

  /// What was measured, see [AwardType] for the unit.
  final double value;

  /// Only for [AwardType.longestPause]: when the gap began, in ms since the
  /// start signal.
  final int? pauseStartMS;

  Set<String> get userIDs => {for (final run in runs) run.userID!};
}

/// The runs of one party day, see EventRecapService.partyDayOf.
@immutable
class RecapDay {
  const RecapDay({
    required this.date,
    required this.runCount,
    required this.volumeML,
    required this.firstHour,
    required this.runsPerHour,
    this.slowdownPercent,
  });

  /// The day the night started on, at midnight.
  final DateTime date;
  final int runCount;
  final int volumeML;

  /// The hour (0-23) of the first entry in [runsPerHour].
  final int firstHour;

  /// From the first to the last run, hours without runs included.
  final List<int> runsPerHour;

  /// How much slower the last third of the runs was than the first. Null if
  /// it wasn't noticeably slower or there are too few runs.
  final double? slowdownPercent;

  /// The hour (0-23) with the most runs, the earliest if there are several.
  int get primetimeHour {
    var best = 0;
    for (var i = 1; i < runsPerHour.length; i++) {
      if (runsPerHour[i] > runsPerHour[best]) best = i;
    }
    return (firstHour + best) % 24;
  }
}

/// A run that beat the person's best time from before the event.
typedef PersonalBest = ({Session run, int previousMS});

/// One person's part of an event ("Dein Abend"). Not part of [EventRecap],
/// because it is only for that person.
@immutable
class OwnRecap {
  const OwnRecap({
    required this.runCount,
    required this.volumeML,
    required this.best,
    required this.rank,
    required this.rankedPeople,
    required this.personalBests,
  });

  final int runCount;
  final int volumeML;

  /// The fastest run in the main size of the event, or in the person's own
  /// if they didn't drink that one.
  final Session? best;

  /// The place among everyone in the main size, starting at 1. Null if the
  /// person didn't drink it.
  final int? rank;
  final int rankedPeople;

  /// One per size at most, the largest improvement first.
  final List<PersonalBest> personalBests;
}
