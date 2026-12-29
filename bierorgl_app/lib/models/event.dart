import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_camel/models/event_icon.dart';

@immutable
class Event {
  final String id;

  /// The group that sees this event, it never changes. Null if we don't know
  /// it (yet): the server has no groups, or the event wasn't uploaded since.
  final String? groupID;
  final String name;
  final String? description;
  final EventIcon icon;
  final DateTime? dateFrom;
  final DateTime? dateTo;
  final double? latitude;
  final double? longitude;

  /// User id of the creator, set by the server (read-only there). Null for
  /// events from before it was recorded. See AuthState.canModifyEvent.
  final String? createdBy;

  const Event({
    required this.id,
    this.groupID,
    required this.name,
    this.description,
    this.icon = EventIcon.bar,
    this.dateFrom,
    this.dateTo,
    this.latitude,
    this.longitude,
    this.createdBy,
  });

  LatLng? get location => latitude == null || longitude == null
      ? null
      : LatLng(latitude!, longitude!);

  static DateTime? _parseDate(Object? value) =>
      value is String && value.isNotEmpty ? DateTime.tryParse(value) : null;

  /// From a row of the local Event table.
  factory Event.fromDb(Map<String, dynamic> row) => Event(
        id: row['eventID'] as String,
        groupID: row['groupID'] as String?,
        name: row['name'] as String? ?? '',
        description: row['description'] as String?,
        icon: EventIcon.fromName(row['icon']),
        dateFrom: _parseDate(row['dateFrom']),
        dateTo: _parseDate(row['dateTo']),
        latitude: (row['latitude'] as num?)?.toDouble(),
        longitude: (row['longitude'] as num?)?.toDouble(),
        createdBy: row['createdBy'] as String?,
      );

  /// Columns of the local Event table (without sync bookkeeping).
  Map<String, dynamic> toDb() => {
        'eventID': id,
        'groupID': groupID,
        'name': name,
        'description': description,
        'icon': icon.name,
        // UTC, like Session.startedAt. Display code calls .toLocal().
        'dateFrom': dateFrom?.toUtc().toIso8601String(),
        'dateTo': dateTo?.toUtc().toIso8601String(),
        'latitude': latitude,
        'longitude': longitude,
        'createdBy': createdBy,
      };

  /// From an API/sync payload.
  factory Event.fromServer(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw ArgumentError('event without id: $json');
    }
    return Event(
      id: id,
      groupID: json['group'] as String?,
      name: (json['name'] as String?) ?? '',
      description: json['description'] as String?,
      icon: EventIcon.fromName(json['icon']),
      dateFrom: _parseDate(json['date_from']),
      dateTo: _parseDate(json['date_to']),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      createdBy: json['created_by'] as String?,
    );
  }

  /// The API payload (counterpart of [Event.fromServer]).
  Map<String, dynamic> toServer() => {
        'id': id,
        if (groupID != null) 'group': groupID,
        'name': name,
        'description': description,
        'icon': icon.name,
        'date_from': dateFrom?.toUtc().toIso8601String(),
        'date_to': dateTo?.toUtc().toIso8601String(),
        'latitude': latitude,
        'longitude': longitude,
      };
}

/// How often a user drank at an event (profile "most visited").
class EventStats {
  final String eventId;
  final String eventName;
  final int sessionCount;
  final int totalVolumeML;

  const EventStats({
    required this.eventId,
    required this.eventName,
    required this.sessionCount,
    required this.totalVolumeML,
  });

  factory EventStats.fromRow(Map<String, dynamic> row) {
    return EventStats(
      eventId: row['eventID'] as String,
      eventName: row['name'] as String? ?? '',
      sessionCount: (row['count'] as num?)?.toInt() ?? 0,
      totalVolumeML: (row['totalVol'] as num?)?.toInt() ?? 0,
    );
  }
}
