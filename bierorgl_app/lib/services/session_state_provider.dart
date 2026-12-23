import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';

/// Form state of the "save/edit run" screen (SessionScreen).
class SessionState {
  final List<User> users;
  final List<Event> events;
  final String? selectedUserID;

  /// Null means "no event", which is a valid choice.
  final String? selectedEventID;
  final int selectedVolumeML;
  final bool isSaving;

  const SessionState({
    this.users = const [],
    this.events = const [],
    this.selectedUserID,
    this.selectedEventID,
    this.selectedVolumeML = 500,
    this.isSaving = false,
  });

  static const _unset = Object();

  /// Pass `null` explicitly to clear [selectedUserID] / [selectedEventID].
  SessionState copyWith({
    List<User>? users,
    List<Event>? events,
    Object? selectedUserID = _unset,
    Object? selectedEventID = _unset,
    int? selectedVolumeML,
    bool? isSaving,
  }) {
    return SessionState(
      users: users ?? this.users,
      events: events ?? this.events,
      selectedUserID: selectedUserID == _unset
          ? this.selectedUserID
          : selectedUserID as String?,
      selectedEventID: selectedEventID == _unset
          ? this.selectedEventID
          : selectedEventID as String?,
      selectedVolumeML: selectedVolumeML ?? this.selectedVolumeML,
      isSaving: isSaving ?? this.isSaving,
    );
  }
}

class SessionStateNotifier extends Notifier<SessionState> {
  @override
  SessionState build() => const SessionState();

  /// Sets the whole form (new run: only [volumeML]; existing run: its
  /// values) and loads the user/event choices. Fields not given are cleared,
  /// so nothing carries over from a run shown earlier.
  Future<void> init({
    required int volumeML,
    String? userID,
    String? eventID,
  }) async {
    state = SessionState(
      users: state.users,
      events: state.events,
      selectedVolumeML: volumeML,
      selectedUserID: userID,
      selectedEventID: eventID,
    );
    final users = await ref.read(userRepositoryProvider).getUsers();
    final events = await ref.read(eventRepositoryProvider).getAllEvents();
    if (!ref.mounted) return;
    state = state.copyWith(users: users, events: events);
  }

  /// Creates a guest and selects them.
  Future<void> addGuest(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    final repo = ref.read(userRepositoryProvider);
    final guestID = await repo.insertGuest(trimmed);
    final users = await repo.getUsers();
    if (!ref.mounted) return;
    state = state.copyWith(users: users, selectedUserID: guestID);
  }

  void selectUser(String? id) => state = state.copyWith(selectedUserID: id);
  void selectEvent(String? id) => state = state.copyWith(selectedEventID: id);
  void setVolume(int ml) => state = state.copyWith(selectedVolumeML: ml);
  void setSaving(bool value) => state = state.copyWith(isSaving: value);
}

/// autoDispose: every SessionScreen starts from a clean form instead of
/// inheriting the user/event of the run shown before.
final sessionStateProvider =
    NotifierProvider.autoDispose<SessionStateNotifier, SessionState>(
  SessionStateNotifier.new,
);
