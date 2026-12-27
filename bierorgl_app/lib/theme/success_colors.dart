import 'package:flutter/material.dart';

/// The app's "success" color. Material 3 has no such role, so it is added to
/// the theme as an extension (see main.dart).
@immutable
class SuccessColors extends ThemeExtension<SuccessColors> {
  const SuccessColors({required this.success, required this.onSuccess});

  final Color success;

  /// Text and icons on top of [success].
  final Color onSuccess;

  static const light = SuccessColors(
    success: Color(0xFF2E7D32),
    onSuccess: Colors.white,
  );
  static const dark = SuccessColors(
    success: Color(0xFF81C784),
    onSuccess: Colors.black,
  );

  /// Falls back by brightness if the theme has no extension (e.g. in tests).
  static SuccessColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<SuccessColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  SuccessColors copyWith({Color? success, Color? onSuccess}) => SuccessColors(
        success: success ?? this.success,
        onSuccess: onSuccess ?? this.onSuccess,
      );

  @override
  SuccessColors lerp(SuccessColors? other, double t) {
    if (other == null) return this;
    return SuccessColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
    );
  }
}
