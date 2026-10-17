import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/auth_repository.dart';
import '../services/database_helper.dart';

class AuthState {
  final bool isLoading;
  final String? userId;
  final String? errorMessage;

  /// One-shot informational message (e.g. "session expired"), shown once by
  /// AuthGate and then consumed.
  final String? notice;

  const AuthState({
    this.isLoading = false,
    this.userId,
    this.errorMessage,
    this.notice,
  });

  bool get isAuthenticated => userId != null;

  static const _unset = Object();

  AuthState copyWith({
    bool? isLoading,
    Object? userId = _unset,
    Object? errorMessage = _unset,
    Object? notice = _unset,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      userId: userId == _unset ? this.userId : userId as String?,
      errorMessage:
          errorMessage == _unset ? this.errorMessage : errorMessage as String?,
      notice: notice == _unset ? this.notice : notice as String?,
    );
  }
}

const sessionExpiredMessage =
    'Deine Sitzung ist abgelaufen – bitte melde dich erneut an.';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    // Tokens are already cleared by the repository when this fires.
    onSessionExpired: () =>
        ref.read(authControllerProvider.notifier).handleSessionExpired(),
  );
});

class AuthController extends Notifier<AuthState> {
  AuthRepository get _authRepository => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    _loadInitialAuthState();
    return const AuthState(isLoading: true);
  }

  Future<void> _loadInitialAuthState() async {
    try {
      var userId = await _authRepository.getStoredUserIdAllowingExpired();
      String? notice;

      if (userId != null && await _authRepository.isStoredRefreshTokenExpired()) {
        // Refresh token is dead: skip the home screen and the failing sync.
        await _authRepository.logout();
        userId = null;
        notice = sessionExpiredMessage;
      }

      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        userId: userId, // null => not logged in
        errorMessage: null,
        notice: notice,
      );
      if (userId == null) return;
      ref.read(autoSyncControllerProvider).triggerSync();
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        userId: null,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> login(String email, String password) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      await _authRepository.login(email: email, password: password);
      await _afterAuthSuccess();
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
          isLoading: false, userId: null, errorMessage: e.toString());
    }
  }

  Future<void> logout() async {
    print('AUTH: logout() called - clearing tokens');
    await _authRepository.logout();
    if (!ref.mounted) return;
    state = state.copyWith(
      userId: null,
      errorMessage: null,
      isLoading: false,
      notice: null,
    );
  }

  /// Called by the repository after a rejected refresh (tokens already
  /// cleared). Unlike [logout] this tells the user why.
  void handleSessionExpired() {
    if (!ref.mounted) return;
    state = state.copyWith(
      userId: null,
      errorMessage: null,
      isLoading: false,
      notice: sessionExpiredMessage,
    );
  }

  void consumeNotice() {
    if (!ref.mounted || state.notice == null) return;
    state = state.copyWith(notice: null);
  }

  Future<void> register({
    required String email,
    required String username,
    String? firstName,
    String? lastName,
    required String password,
    required String confirmPassword,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      await _authRepository.register(
        email: email,
        username: username,
        firstName: firstName,
        lastName: lastName,
        password: password,
        confirmPassword: confirmPassword,
      );

      await _afterAuthSuccess();
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        userId: null,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> requestPasswordReset(String email) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      await _authRepository.requestPasswordReset(email: email);
    } catch (e) {
      state = state.copyWith(errorMessage: e.toString());
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  Future<void> _afterAuthSuccess() async {
    final userId = await _authRepository.getStoredUserIdAllowingExpired();
    if (userId == null) {
      throw Exception('Auth erfolgreich, aber User-ID fehlt im Token.');
    }
    await DatabaseHelper().updateLoggedInUser(userId);

    if (!ref.mounted) return;
    state =
        state.copyWith(isLoading: false, userId: userId, errorMessage: null);
    ref.read(autoSyncControllerProvider).triggerSync();
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
