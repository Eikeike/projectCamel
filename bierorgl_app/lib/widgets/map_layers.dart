import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:project_camel/core/constants.dart';

/// The base map of every FlutterMap in the app, light or dark like the theme.
class MapTiles extends StatelessWidget {
  const MapTiles({super.key});

  /// The land color of the tiles, for [MapOptions.backgroundColor]. Without it
  /// the map is light gray until the tiles are loaded, a flash in dark mode.
  static Color backgroundOf(BuildContext context) =>
      _isDark(context) ? const Color(0xFF262626) : const Color(0xFFFAFAF8);

  static bool _isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  @override
  Widget build(BuildContext context) => TileLayer(
        urlTemplate: AppConstants.mapTileUrl(dark: _isDark(context)),
        userAgentPackageName: 'com.tim.bierorgl',
      );
}

/// The credits OpenStreetMap and CARTO require. Goes on top of [MapTiles].
class MapAttribution extends StatelessWidget {
  const MapAttribution({super.key});

  @override
  Widget build(BuildContext context) => const RichAttributionWidget(
        attributions: [
          TextSourceAttribution('OpenStreetMap contributors'),
          TextSourceAttribution('CARTO'),
        ],
      );
}
