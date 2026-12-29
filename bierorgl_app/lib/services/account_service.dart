import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/api_client.dart';

/// Changes to the logged-in user's own account.
class AccountService {
  AccountService({required this.api, required this.users});

  final ApiClient api;
  final UserRepository users;

  /// The server's limit.
  static const maxUsernameLength = 150;

  // The server's rule: letters (also ä or é), digits and @ . + - _
  static final _username = RegExp(r'^[\p{L}\p{N}_.@+-]+$', unicode: true);

  static bool isValidUsername(String name) =>
      name.length <= maxUsernameLength && _username.hasMatch(name);

  /// Needs a connection: only the server knows whether [name] is taken, then
  /// it answers with a 400. Upper and lower case count as the same name.
  Future<void> changeUsername(String userId, String name) async {
    final response =
        await api.patch('/api/auth/user/', data: {'username': name});
    await users.setUsername(
        userId, (response.data as Map)['username'] as String);
  }
}
