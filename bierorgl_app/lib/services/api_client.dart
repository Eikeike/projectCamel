import 'package:dio/dio.dart';

/// Authenticated calls to the Trichter API. Implemented by AuthRepository
/// (adds the JWT and refreshes it); tests substitute a fake.
abstract interface class ApiClient {
  Future<Response> get(String path, {Map<String, dynamic>? queryParameters});
  Future<Response> post(String path, {dynamic data});
  Future<Response> put(String path, {dynamic data});
  Future<Response> delete(String path, {dynamic data});
}
