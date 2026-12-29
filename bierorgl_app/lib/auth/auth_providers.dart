import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/core/error_text.dart';
import 'package:project_camel/models/event.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/repositories/auth_repository.dart';
import '../services/database_helper.dart';

class AuthState {
  /// The app has just been opened and doesn't know yet if someone is logged in.
  final bool isStarting;

  /// Also while logging in or registering.
  final bool isLoading;
  final String? userId;

  /// Admins may change every run and event. See [canModifySession].
  final bool isAdmin;
  final String? errorMessage;

  /// One-shot informational message (e.g. "session expired"), shown once by
  /// AuthGate and then consumed.
  final String? notice;

  const AuthState({
    this.isStarting = false,
    this.isLoading = false,
    this.userId,
    this.isAdmin = false,
    this.errorMessage,
    this.notice,
  });

  bool get isAuthenticated => userId != null;

  /// Same rules as the server (trichter-api api/permissions.py): a run can
  /// be changed by the user it is assigned to, so guest runs only by admins.
  bool canModifySession(Session session) =>
      isAdmin || (userId != null && session.userID == userId);

  /// An event can be changed by its creator. Events from before the server
  /// recorded creators have none: admins only.
  bool canModifyEvent(Event event) =>
      isAdmin || (userId != null && event.createdBy == userId);

  static const _unset = Object();

  AuthState copyWith({
    bool? isStarting,
    bool? isLoading,
    Object? userId = _unset,
    bool? isAdmin,
    Object? errorMessage = _unset,
    Object? notice = _unset,
  }) {
    return AuthState(
      isStarting: isStarting ?? this.isStarting,
      isLoading: isLoading ?? this.isLoading,
      userId: userId == _unset ? this.userId : userId as String?,
      // Logging out (userId: null) always drops admin rights.
      isAdmin: userId == null ? false : (isAdmin ?? this.isAdmin),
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
    return const AuthState(isStarting: true, isLoading: true);
  }

  Future<void> _loadInitialAuthState() async {
    try {
      var userId = await _authRepository.getStoredUserIdAllowingExpired();
      String? notice;
      if (userId != null) await _claimDatabase(userId);

      if (userId != null &&
          await _authRepository.isStoredRefreshTokenExpired()) {
        // Refresh token is dead: skip the home screen and the failing sync.
        await _authRepository.logout();
        userId = null;
        notice = sessionExpiredMessage;
      }

      final isAdmin =
          userId != null && await _authRepository.getStoredIsAdmin();

      if (!ref.mounted) return;
      state = state.copyWith(
        isStarting: false,
        isLoading: false,
        userId: userId, // null => not logged in
        isAdmin: isAdmin,
        errorMessage: null,
        notice: notice,
      );
      if (userId == null) return;
      ref.read(autoSyncControllerProvider).triggerSync();
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isStarting: false,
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
          isLoading: false,
          userId: null,
          errorMessage:
              errorText(e, rejected: 'E-Mail oder Passwort ist falsch.'));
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
        errorMessage: errorText(e, rejected: _whyNotRegistered(e)),
      );
    }
  }

  static String? _whyNotRegistered(Object error) {
    final fields = rejectedFields(error);
    if (fields.contains('email')) {
      return 'Diese E-Mail-Adresse ist ungültig oder schon registriert.';
    }
    if (fields.contains('username')) {
      return 'Dieser Nutzername ist schon vergeben oder ungültig. Erlaubt sind '
          'Buchstaben, Ziffern und @ . + - _';
    }
    if (fields.contains('password1')) {
      return 'Das Passwort ist zu einfach. Nimm mindestens 8 Zeichen, nicht '
          'nur Ziffern.';
    }
    return null;
  }

  Future<void> requestPasswordReset(String email) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      await _authRepository.requestPasswordReset(email: email);
    } catch (e) {
      state = state.copyWith(errorMessage: errorText(e));
    } finally {
      if (ref.mounted) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  /// The local database survives a logout. If it belongs to someone else, it
  /// is emptied before [userId] sees anything.
  Future<void> _claimDatabase(String userId) async {
    await ref.read(databaseHelperProvider).claimFor(userId);
    if (ref.mounted) ref.read(dbChangeBusProvider).add(DbTopic.all);
  }

  Future<void> _afterAuthSuccess() async {
    final userId = await _authRepository.getStoredUserIdAllowingExpired();
    if (userId == null) {
      throw Exception('Auth erfolgreich, aber User-ID fehlt im Token.');
    }
    await _claimDatabase(userId);
    final isAdmin = await _authRepository.getStoredIsAdmin();

    if (!ref.mounted) return;
    state = state.copyWith(
        isLoading: false, userId: userId, isAdmin: isAdmin, errorMessage: null);
    ref.read(autoSyncControllerProvider).triggerSync();
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
