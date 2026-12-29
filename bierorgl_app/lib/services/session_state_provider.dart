import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/user.dart';
import 'package:project_camel/providers.dart';

/// Form state of the "save/edit run" screen (SessionScreen).
class SessionState {
  /// The group the run belongs to; [users] and [events] are those of this
  /// group. Null if there are no groups: then it's everyone and everything.
  final String? groupID;
  final List<User> users;
  final List<Event> events;
  final String? selectedUserID;

  /// Null means "no event", which is a valid choice.
  final String? selectedEventID;
  final int selectedVolumeML;
  final bool isSaving;

  const SessionState({
    this.groupID,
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
      groupID: groupID,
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

  /// Sets the whole form (new run: [volumeML] and [groupID]; existing run:
  /// its values) and loads the user/event choices. Fields not given are
  /// cleared, so nothing carries over from a run shown earlier.
  Future<void> init({
    required int volumeML,
    String? groupID,
    String? userID,
    String? eventID,
  }) async {
    state = SessionState(
      groupID: groupID,
      users: state.users,
      events: state.events,
      selectedVolumeML: volumeML,
      selectedUserID: userID,
      selectedEventID: eventID,
    );
    final (users, events) = await _choices(groupID, including: userID);
    if (!ref.mounted || state.groupID != groupID) return;
    state = state.copyWith(users: users, events: events);
  }

  /// Moves a new run to another group. The selected person stays if they are
  /// in that group too.
  Future<void> selectGroup(String groupID) async {
    state = SessionState(
      groupID: groupID,
      selectedVolumeML: state.selectedVolumeML,
      selectedUserID: state.selectedUserID,
    );
    final (users, events) = await _choices(groupID);
    if (!ref.mounted || state.groupID != groupID) return;
    final isMember = users.any((user) => user.id == state.selectedUserID);
    state = state.copyWith(
      users: users,
      events: events,
      selectedUserID: isMember ? state.selectedUserID : null,
    );
  }

  Future<(List<User>, List<Event>)> _choices(String? groupID,
      {String? including}) async {
    final users = ref.read(userRepositoryProvider);
    final events = ref.read(eventRepositoryProvider);
    return (
      groupID == null
          ? await users.getUsers()
          : await users.getGroupMembers(groupID, including: including),
      await events.getAllEvents(groupID: groupID),
    );
  }

  /// Creates a guest and selects them.
  Future<void> addGuest(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    final repo = ref.read(userRepositoryProvider);
    final groupID = state.groupID;
    final guest = await repo
        .getUserById(await repo.insertGuest(trimmed, groupID: groupID));
    if (!ref.mounted || state.groupID != groupID || guest == null) return;
    state = state
        .copyWith(users: [...state.users, guest], selectedUserID: guest.id);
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
