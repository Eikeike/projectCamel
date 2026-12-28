import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:project_camel/models/user.dart';
import 'package:project_camel/repositories/user_repository.dart';
import 'package:project_camel/services/api_client.dart';

/// Profile pictures: changes the user's own, and keeps everyone's as files,
/// so each version is downloaded once and also shows offline.
class AvatarStore {
  AvatarStore({
    required this.api,
    required this.users,
    required this.directory,
  });

  final ApiClient api;
  final UserRepository users;
  final Future<Directory> Function() directory;

  /// Running downloads: a user can be in a list many times.
  final _downloads = <AvatarKey, Future<File>>{};

  static String _path(String userId) => '/api/users/$userId/avatar/';
  static String _name(AvatarKey a) => '${a.userId}_${a.version}.webp';

  /// The picture as a local file, downloaded on first use.
  Future<File> file(AvatarKey avatar) =>
      _downloads[avatar] ??= _load(avatar).whenComplete(() {
        _downloads.remove(avatar);
      });

  Future<File> _load(AvatarKey avatar) async {
    final file = File(p.join((await directory()).path, _name(avatar)));
    if (await file.exists()) return file;

    final bytes =
        await api.getBytes('${_path(avatar.userId)}${avatar.version}/');
    await file.parent.create(recursive: true);
    // Renamed when complete, so a broken-off write is never shown.
    final part = await File('${file.path}.part').writeAsBytes(bytes);
    return part.rename(file.path);
  }

  /// Uploads [jpeg] as the picture of [userId]. Needs a connection: unlike
  /// runs, a picture is not queued for the next sync.
  Future<void> upload(String userId, Uint8List jpeg) async {
    final response =
        await api.putBytes(_path(userId), jpeg, contentType: 'image/jpeg');
    final version = (response.data as Map)['avatar_version'] as String;
    try {
      // First the file, then the version, so the old picture stays until the
      // new one is there.
      await file((userId: userId, version: version));
    } catch (_) {
      // It is saved on the server; it loads after the next sync.
    }
    await users.setAvatarVersion(userId, version);
  }

  Future<void> remove(String userId) async {
    await api.delete(_path(userId));
    await users.setAvatarVersion(userId, null);
  }

  /// Deletes pictures that were replaced or removed, or whose user is gone.
  Future<void> prune() async {
    final dir = await directory();
    if (!await dir.exists()) return;
    final keep = {
      for (final user in await users.getUsers())
        if (user.avatar case final avatar?) _name(avatar),
      for (final avatar in _downloads.keys) ...[
        _name(avatar),
        '${_name(avatar)}.part',
      ],
    };
    await for (final entry in dir.list()) {
      if (!keep.contains(p.basename(entry.path))) await entry.delete();
    }
  }
}
