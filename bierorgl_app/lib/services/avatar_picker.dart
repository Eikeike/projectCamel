import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

export 'package:image_picker/image_picker.dart' show ImageSource;

/// Lets the user take or choose a photo and pick the section to use.
class AvatarPicker {
  /// The server stores at most this size too (users/avatars.py).
  static const _size = 512;

  /// Larger than [_size], so a section of the photo is still sharp.
  static const _photoSize = 2048.0;

  final _picker = ImagePicker();
  final _cropper = ImageCropper();

  /// The chosen section as a JPEG, or null if the user cancelled. Throws a
  /// PlatformException, e.g. `camera_access_denied`.
  Future<Uint8List?> pick(ImageSource source, ColorScheme colors) async {
    final photo = await _picker.pickImage(
      source: source,
      maxWidth: _photoSize,
      maxHeight: _photoSize,
      preferredCameraDevice: CameraDevice.front,
      // Without this, iOS asks for access to all photos.
      requestFullMetadata: false,
    );
    return photo == null ? null : _crop(photo.path, colors);
  }

  /// Android may end the app while the camera or the crop screen is open.
  /// Continues where the user left off, null if there is nothing to continue.
  Future<Uint8List?> recoverLost(ColorScheme colors) async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    final cropped = await _cropper.recoverImage();
    if (cropped != null) return _take(cropped.path);
    final photo = (await _picker.retrieveLostData()).file;
    return photo == null ? null : _crop(photo.path, colors);
  }

  Future<Uint8List?> _crop(String path, ColorScheme colors) async {
    final isLight = colors.brightness == Brightness.light;
    final cropped = await _cropper.cropImage(
      sourcePath: path,
      maxWidth: _size,
      maxHeight: _size,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      // The server compresses further, so don't lose much here.
      compressQuality: 90,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Zuschneiden',
          toolbarColor: colors.surface,
          toolbarWidgetColor: colors.onSurface,
          backgroundColor: colors.surface,
          activeControlsWidgetColor: colors.primary,
          statusBarLight: isLight,
          navBarLight: isLight,
          cropStyle: CropStyle.circle,
          lockAspectRatio: true,
          showCropGrid: false,
          aspectRatioPresets: const [CropAspectRatioPreset.square],
        ),
        IOSUiSettings(
          title: 'Zuschneiden',
          doneButtonTitle: 'Fertig',
          cancelButtonTitle: 'Abbrechen',
          cropStyle: CropStyle.circle,
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
          aspectRatioPickerButtonHidden: true,
        ),
      ],
    );
    await _delete(path);
    if (cropped == null) return null;
    // Not lost: otherwise recoverLost would return it again later.
    await _cropper.recoverImage();
    return _take(cropped.path);
  }

  /// Reads a temporary file and deletes it.
  Future<Uint8List> _take(String path) async {
    final bytes = await File(path).readAsBytes();
    await _delete(path);
    return bytes;
  }

  Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // The system clears temporary files itself.
    }
  }
}
