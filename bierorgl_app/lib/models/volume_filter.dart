import 'package:project_camel/core/formatters.dart' show keepUnits;

/// The beer sizes runs can be filtered by (profile and leaderboard).
enum VolumeFilter {
  all(null, 'Alle'),
  koelsch(200, 'Kölsch'),
  l033(330, '0.33 L'),
  l05(500, '0.5 L');

  const VolumeFilter(this.ml, this._label);

  /// The volume to match, or null for "all".
  final int? ml;
  final String _label;

  String get label => keepUnits(_label);

  /// The standard beer sizes, i.e. everything but [all].
  static final sizes = [
    for (final v in values)
      if (v != all) v,
  ];

  /// Whether [ml] is one of the [sizes].
  static bool isStandardSize(int ml) => sizes.any((v) => v.ml == ml);
}
