import 'package:dio/dio.dart';
import 'package:project_camel/models/group.dart';
import 'package:project_camel/repositories/group_repository.dart';
import 'package:project_camel/services/api_client.dart';

/// Everything the user does with groups. Unlike runs and events nothing is
/// queued: it needs a connection, and throws if the server didn't do it. What
/// it did shows right away, and the sync it starts brings the rest.
class GroupService {
  GroupService({
    required this.api,
    required this.groups,
    required this.activate,
    required this.syncNow,
  });

  final ApiClient api;
  final GroupRepository groups;

  /// Makes a group the active one.
  final void Function(String groupID) activate;
  final void Function() syncNow;

  static const _path = '/api/groups/';

  /// What [code] leads to. Throws a 404 if it isn't valid (anymore).
  Future<GroupPreview> preview(String code) async {
    final response = await api.post('${_path}preview/', data: {'code': code});
    return (
      name: response.data['name'] as String,
      memberCount: response.data['member_count'] as int,
    );
  }

  /// Joins the group of [code] and makes it the active one. Throws a 404 if
  /// the code isn't valid (anymore).
  Future<void> join(String code) async =>
      _enter(await api.post('${_path}join/', data: {'code': code}));

  /// Creates a group, makes it the active one and returns its id.
  Future<String> create(String name) async =>
      _enter(await api.post(_path, data: {'name': name}));

  Future<String> _enter(Response response) async {
    final id = response.data['id'] as String;
    await groups.saveFromServer(response.data as Map<String, dynamic>);
    activate(id);
    syncNow();
    return id;
  }

  Future<void> rename(String groupID, String name) async =>
      groups.saveFromServer(
          (await api.patch('$_path$groupID/', data: {'name': name})).data
              as Map<String, dynamic>);

  Future<void> setAdmin(String groupID, String userID, bool isAdmin) async {
    final response = await api.patch('$_path$groupID/members/$userID/', data: {
      'role': isAdmin ? AppGroup.adminRole : AppGroup.memberRole,
    });
    await groups.saveFromServer(response.data as Map<String, dynamic>);
  }

  Future<void> removeMember(String groupID, String userID) async {
    await api.delete('$_path$groupID/members/$userID/');
    await groups.removeMember(groupID, userID);
    syncNow();
  }

  /// [userID] is the logged-in user.
  Future<void> leave(String groupID, String userID) async {
    await api.delete('$_path$groupID/members/$userID/');
    await groups.remove(groupID);
    syncNow();
  }

  Future<GroupInvite> createInvite(String groupID) async {
    final data = (await api.post('$_path$groupID/invites/', data: {})).data;
    return (
      code: data['code'] as String,
      url: data['url'] as String,
      expiresAt: DateTime.parse(data['expires_at'] as String),
    );
  }

  Future<void> revokeInvites(String groupID) =>
      api.delete('$_path$groupID/invites/');
}
