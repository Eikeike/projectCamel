import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Authenticated calls to the Trichter API. Implemented by AuthRepository
/// (adds the JWT and refreshes it); tests substitute a fake.
abstract interface class ApiClient {
  Future<Response> get(String path, {Map<String, dynamic>? queryParameters});
  Future<Response> post(String path, {dynamic data});
  Future<Response> put(String path, {dynamic data});
  Future<Response> patch(String path, {dynamic data});
  Future<Response> delete(String path, {dynamic data});

  /// Downloads a file.
  Future<Uint8List> getBytes(String path);

  /// Uploads a file as the request body. Not as FormData: that can't be sent
  /// again after a token refresh.
  Future<Response> putBytes(String path, Uint8List bytes,
      {required String contentType});
}
