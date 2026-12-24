import 'dart:async';
import 'package:dio/dio.dart';
import 'package:jwt_decoder/jwt_decoder.dart';
import 'package:project_camel/auth/token_storage.dart';
import 'package:project_camel/core/constants.dart';
import 'package:project_camel/services/api_client.dart';

/// Outcome of a token refresh attempt.
enum RefreshResult {
  success,

  /// Refresh endpoint unreachable, timed out, or answered with a transient
  /// error (5xx etc.). The stored tokens may still be valid -> never log out.
  networkError,

  /// Refresh endpoint answered 401/400: the refresh token is invalid,
  /// expired or blacklisted. The session is genuinely over.
  rejected,
}

/// Without timeouts a dead connection hangs forever, and since only one sync
/// runs at a time, a hung sync would block every later one.
BaseOptions _apiOptions() => BaseOptions(
      baseUrl: AppConstants.apiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    );

class AuthRepository implements ApiClient {
  final Dio _dio;
  final Dio _authDio;
  final TokenStorage _storage;

  /// Called once (per rejected refresh) after the stored tokens were cleared.
  final void Function()? onSessionExpired;

  Completer<RefreshResult>? _refreshCompleter;

  AuthRepository({
    this.onSessionExpired,
    TokenStorage? storage,
    Dio? dio,
    Dio? authDio,
  })  : _storage = storage ?? createTokenStorage(),
        _dio = dio ?? Dio(_apiOptions()),
        _authDio = authDio ?? Dio(_apiOptions()) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await _storage.read('access_token');
          if (token != null) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
        onError: (error, handler) async {
          final status = error.response?.statusCode;
          final isUnauthorized = status == 401;

          // Prevent recursion
          final isRefreshCall =
              error.requestOptions.path.contains(AppConstants.tokenRefreshPath);
          final alreadyRetried =
              error.requestOptions.extra['__retried'] == true;

          if (!isUnauthorized || isRefreshCall || alreadyRetried) {
            return handler.next(error);
          }

          final refreshResult = await _refreshSingleFlight();

          if (refreshResult == RefreshResult.networkError) {
            // Session may still be valid: report a transient network failure
            // instead of the 401, so callers never mistake it for "logged out".
            return handler.next(DioException(
              requestOptions: error.requestOptions,
              type: DioExceptionType.connectionError,
              error: 'Token refresh failed (network); session kept',
            ));
          }

          if (refreshResult == RefreshResult.success) {
            final newAccessToken = await _storage.read('access_token');

            final requestOptions = error.requestOptions;
            requestOptions.extra['__retried'] = true;

            if (newAccessToken != null) {
              requestOptions.headers['Authorization'] =
                  'Bearer $newAccessToken';
            }

            try {
              final response = await _dio.fetch(requestOptions);
              return handler.resolve(response);
            } catch (e) {
              return handler.next(e is DioException ? e : error);
            }
          } else {
            return handler.next(error);
          }
        },
      ),
    );
  }

  Future<RefreshResult> _refreshSingleFlight() async {
    if (_refreshCompleter != null) {
      return _refreshCompleter!.future;
    }

    final completer = _refreshCompleter = Completer<RefreshResult>();

    var result = RefreshResult.networkError;
    try {
      result = await _tryRefreshToken();
      if (result == RefreshResult.rejected) {
        // Single place where a dead session is torn down (once per flight).
        await logout();
        onSessionExpired?.call();
      }
    } catch (_) {
      result = RefreshResult.networkError;
    } finally {
      _refreshCompleter = null;
      completer.complete(result);
    }
    return result;
  }

  bool _looksLikeNetworkError(DioException e) {
    return e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.sendTimeout ||
        e.type == DioExceptionType.receiveTimeout;
  }

  Future<RefreshResult> _tryRefreshToken() async {
    print('AUTH: trying refresh...');

    final refreshToken = await _storage.read('refresh_token');
    // Nothing to refresh with: the session cannot be recovered.
    if (refreshToken == null) return RefreshResult.rejected;

    try {
      final response = await _authDio.post(
        AppConstants.tokenRefreshPath,
        data: {'refresh': refreshToken},
        options: Options(
          // Ensure refresh call itself doesn't get stuck on weird interceptors
          extra: {'__isRefresh': true},
        ),
      );

      final newAccessToken = response.data['access'] as String?;
      final newRefreshToken = response.data['refresh'] as String?; // rotation

      if (newAccessToken == null) return RefreshResult.networkError;

      await _storage.write('access_token', newAccessToken);
      if (newRefreshToken != null && newRefreshToken.isNotEmpty) {
        await _storage.write('refresh_token', newRefreshToken);
      }
      print('AUTH: refresh success. ');

      return RefreshResult.success;
    } on DioException catch (e) {
      print('AUTH: refresh failed: $e');
      if (_looksLikeNetworkError(e)) return RefreshResult.networkError;

      final status = e.response?.statusCode;
      if (status == 401 || status == 400) return RefreshResult.rejected;

      // 5xx, 403 from a proxy, etc.: not proof that the token is dead.
      return RefreshResult.networkError;
    } catch (_) {
      return RefreshResult.networkError;
    }
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    final response = await _authDio.post(
      AppConstants.loginPath,
      data: {'email': email, 'password': password},
    );

    if (response.statusCode == 200) {
      final accessToken = response.data['access'] as String?;
      final refreshToken = response.data['refresh'] as String?;

      if (accessToken != null && refreshToken != null) {
        await _storage.write('access_token', accessToken);
        await _storage.write('refresh_token', refreshToken);
      } else {
        throw Exception('Login-Antwort unvollständig');
      }
    } else {
      throw Exception('Login fehlgeschlagen');
    }
  }

  Future<void> register({
    required String email,
    required String username,
    String? firstName,
    String? lastName,
    required String password,
    required String confirmPassword,
  }) async {
    final data = <String, dynamic>{
      'email': email,
      'username': username,
      'password1': password,
      'password2': confirmPassword,
    };

    if (firstName != null && firstName.trim().isNotEmpty) {
      data['first_name'] = firstName.trim();
    }
    if (lastName != null && lastName.trim().isNotEmpty) {
      data['last_name'] = lastName.trim();
    }

    final response = await _authDio.post(AppConstants.registerPath, data: data);

    final ok = response.statusCode != null &&
        (response.statusCode == 200 || response.statusCode == 201);

    if (!ok) throw Exception('Registrierung fehlgeschlagen');

    final accessToken = response.data['access'] as String?;
    final refreshToken = response.data['refresh'] as String?;

    if (accessToken == null || refreshToken == null) {
      throw Exception('Register-Antwort unvollständig (Tokens fehlen)');
    }

    await _storage.write('access_token', accessToken);
    await _storage.write('refresh_token', refreshToken);
  }

  Future<String?> _ensureValidAccessTokenOfflineSafe() async {
    final token = await _storage.read('access_token');
    if (token == null) return null;

    if (!JwtDecoder.isExpired(token)) return token;
    final refreshed = await _refreshSingleFlight();
    if (refreshed != RefreshResult.success) return null;

    return await _storage.read('access_token');
  }

  Future<String?> getUserID() async {
    try {
      final token = await _ensureValidAccessTokenOfflineSafe();
      if (token == null) return null;

      final decodedToken = JwtDecoder.decode(token);
      return decodedToken['user_id']?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    await _storage.delete('access_token');
    await _storage.delete('refresh_token');
  }

  @override
  Future<Response> get(String path, {Map<String, dynamic>? queryParameters}) {
    return _dio.get(path, queryParameters: queryParameters);
  }

  @override
  Future<Response> post(String path, {dynamic data}) {
    return _dio.post(path, data: data);
  }

  @override
  Future<Response> put(String path, {dynamic data}) {
    return _dio.put(path, data: data);
  }

  @override
  Future<Response> delete(String path, {dynamic data}) {
    return _dio.delete(path, data: data);
  }

  /// True if the stored refresh token is present, decodable and its `exp`
  /// has passed, i.e. the session can no longer be refreshed. Undecodable
  /// tokens are not reported as expired (the server decides on first use).
  Future<bool> isStoredRefreshTokenExpired() async {
    try {
      final token = await _storage.read('refresh_token');
      if (token == null) return false;
      return JwtDecoder.isExpired(token);
    } catch (_) {
      return false;
    }
  }

  Future<String?> getStoredUserIdAllowingExpired() async {
    try {
      final token = await _storage.read('access_token');
      if (token == null) return null;

      final decodedToken = JwtDecoder.decode(token);
      return decodedToken['user_id']?.toString();
    } catch (_) {
      return null;
    }
  }

  /// The token's `is_admin` claim (the server's `is_staff`), false if
  /// missing. Only decides which buttons the app shows: the server checks
  /// every change itself. Set at login, so a change shows after the next one.
  Future<bool> getStoredIsAdmin() async {
    try {
      final token = await _storage.read('access_token');
      if (token == null) return false;
      return JwtDecoder.decode(token)['is_admin'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestPasswordReset({required String email}) async {
    final response = await _authDio.post(
      AppConstants.passwordResetPath,
      data: {'email': email},
    );

    // Most APIs return 200/204 for “sent” (sometimes 201). Accept a range.
    final ok = response.statusCode != null &&
        (response.statusCode == 200 ||
            response.statusCode == 201 ||
            response.statusCode == 204);

    if (!ok) {
      throw Exception('Passwort-Reset fehlgeschlagen');
    }
  }
}
