import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

/// The icon of an event, chosen in its form. Stored and synced by its [name],
/// so an entry can't be renamed.
///
/// Draw [data] with `fill: 1`, else [camping] is only an outline. The others
/// always look the same.
enum EventIcon {
  bar(Icons.sports_bar, 'Kneipe'),
  birthday(Icons.cake, 'Geburtstag'),
  party(Icons.celebration, 'Party'),
  music(Icons.music_note, 'Festival & Konzert'),
  bbq(Icons.outdoor_grill, 'Grillen'),
  vacation(Icons.beach_access, 'Urlaub'),
  cabin(Icons.cottage, 'Hütte'),
  camping(Symbols.camping, 'Camping');

  const EventIcon(this.data, this.label);

  final IconData data;
  final String label;

  /// The icon called [name]. [bar] if there is none (events from before there
  /// were icons) or if only a newer app knows it.
  static EventIcon fromName(Object? name) =>
      values.firstWhere((icon) => icon.name == name, orElse: () => bar);
}
