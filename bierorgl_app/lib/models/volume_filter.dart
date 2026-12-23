/// The beer sizes runs can be filtered by (profile and leaderboard).
enum VolumeFilter {
  all(null, 'Alle'),
  koelsch(200, 'Kölsch'),
  l033(330, '0,33 L'),
  l05(500, '0,5 L');

  const VolumeFilter(this.ml, this.label);

  /// The volume to match, or null for "all".
  final int? ml;
  final String label;
}
