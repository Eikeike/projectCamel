import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_camel/widgets/map_layers.dart';

/// Map with one marker for the place of a run or event. While [isEditing],
/// tapping the map or the "Mein Standort" button changes it.
class LocationPicker extends StatefulWidget {
  const LocationPicker({
    super.key,
    required this.location,
    required this.onChanged,
    required this.isEditing,
    this.locateOnStart = false,
    this.height = 250,
  });

  final LatLng? location;
  final ValueChanged<LatLng> onChanged;
  final bool isEditing;

  /// Preselect the current position (new runs and events).
  final bool locateOnStart;
  final double height;

  @override
  State<LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<LocationPicker> {
  static const _germany = LatLng(51.1657, 10.4515);
  static const _closeZoom = 15.0;

  final _mapController = MapController();
  bool _isLocating = false;

  @override
  void initState() {
    super.initState();
    if (widget.locateOnStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
    }
  }

  @override
  void didUpdateWidget(LocationPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Editing ended: back to the marker, wherever the map was moved to.
    if (oldWidget.isEditing && !widget.isEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final location = widget.location;
        if (mounted && location != null) {
          _mapController.move(location, _closeZoom);
        }
      });
    }
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    if (!mounted) return;
    setState(() => _isLocating = true);
    try {
      final position = await _currentPosition();
      if (position == null || !mounted) return;
      final location = LatLng(position.latitude, position.longitude);
      widget.onChanged(location);
      _mapController.move(location, _closeZoom);
    } catch (e) {
      debugPrint('Location error: $e');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  /// Null if location services are off or the permission is missing.
  static Future<Position?> _currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    final allowed = permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
    return allowed ? Geolocator.getCurrentPosition() : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final location = widget.location;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: widget.height,
                child: FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    backgroundColor: MapTiles.backgroundOf(context),
                    initialCenter: location ?? _germany,
                    initialZoom: location != null ? _closeZoom : 5.0,
                    interactionOptions: InteractionOptions(
                      flags: widget.isEditing
                          ? (InteractiveFlag.all & ~InteractiveFlag.rotate)
                          : InteractiveFlag.none,
                    ),
                    onTap: widget.isEditing
                        ? (_, point) => widget.onChanged(point)
                        : null,
                  ),
                  children: [
                    const MapTiles(),
                    MarkerLayer(
                      markers: [
                        if (location != null)
                          Marker(
                            point: location,
                            width: 40,
                            height: 40,
                            child: Icon(Icons.location_on,
                                color: cs.primary, size: 40),
                          ),
                      ],
                    ),
                    const MapAttribution(),
                  ],
                ),
              ),
            ),
            if (widget.isEditing)
              Positioned(top: 12, right: 12, child: _locateButton(cs)),
            if (widget.isEditing && location == null)
              Positioned(
                  bottom: 12, left: 0, right: 0, child: _tapHint(theme)),
          ],
        ),
        if (location != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${location.latitude.toStringAsFixed(6)}, '
              '${location.longitude.toStringAsFixed(6)}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _locateButton(ColorScheme cs) => Container(
        decoration: BoxDecoration(
          color: cs.surface,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: cs.shadow.withValues(alpha: 0.2), blurRadius: 6),
          ],
        ),
        child: IconButton(
          onPressed: _isLocating ? null : _locate,
          icon: _isLocating
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: cs.primary),
                )
              : Icon(Icons.my_location, color: cs.primary),
          tooltip: 'Mein Standort',
        ),
      );

  Widget _tapHint(ThemeData theme) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.inverseSurface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'Tippe auf die Karte, um den Ort zu setzen',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onInverseSurface),
          ),
        ),
      );
}
