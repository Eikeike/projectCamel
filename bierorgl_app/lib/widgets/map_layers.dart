import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:project_camel/core/constants.dart';

/// The base map of every FlutterMap in the app, light or dark like the theme.
class MapTiles extends StatelessWidget {
  const MapTiles({super.key});

  @override
  Widget build(BuildContext context) => TileLayer(
        urlTemplate: AppConstants.mapTileUrl(
            dark: Theme.of(context).brightness == Brightness.dark),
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
