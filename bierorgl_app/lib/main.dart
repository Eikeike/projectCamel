import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// --- PROJEKT IMPORTS ---
// Passe diese Pfade an deine Struktur an, falls nötig
import 'providers.dart'; // Hier sollte dein autoSyncControllerProvider sein
import 'auth/auth_providers.dart'; // Hier ist dein authControllerProvider
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/join_screen.dart';
import 'services/invite_link.dart';
import 'widgets/environment_badge.dart';
import 'widgets/feedback.dart';

// Core & Theme Imports
import 'theme/success_colors.dart';
import 'theme/theme_provider.dart';
import 'core/environment.dart';
import 'core/secrets.dart';
import 'core/color_constants.dart'; // WICHTIG: Deine neuen Farben

void main() async {
  // 0. Falsch konfigurierten Build sofort stoppen (APP_ENV, siehe README)
  AppEnvironment.validate();
  debugPrint('APP_ENV=${AppEnvironment.current.name} -> ${AppEnvironment.baseUrl}');

  // 1. Flutter Engine initialisieren
  WidgetsFlutterBinding.ensureInitialized();

  // 1b. API-Keys aus config/secrets.json (siehe README)
  await Secrets.load();

  // 2. Speicher (SharedPrefs) laden BEVOR die App startet
  final prefs = await SharedPreferences.getInstance();

  // 3. Orientierung auf Portrait festlegen (optional, aber für Bier-Apps meist sinnvoll)
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // 4. App starten
  runApp(
    ProviderScope(
      // Hier injizieren wir die geladene Instanz in unseren Provider
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  static ThemeData _modernTheme(
      Color seedColor, Brightness brightness, SuccessColors successColors) {
    final colorScheme =
        ColorScheme.fromSeed(seedColor: seedColor, brightness: brightness);
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      // Same color as the screen, also while scrolled. Without these two
      // Material tints the bar as soon as content scrolls under it.
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        scrolledUnderElevation: 0,
      ),
      extensions: [successColors],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hintergrund-Controller am Leben erhalten
    ref.watch(autoSyncControllerProvider);

    // Theme State beobachten (Modus, SeedColor, LegacyMode)
    final themeState = ref.watch(themeProvider);

    // --- THEME LOGIK ---
    ThemeData themeData;
    ThemeMode themeMode;
    ThemeData? darkThemeData;

    if (themeState.isLegacyMode) {
      // =======================================================
      // MODUS 1: LEGACY / ALPHA (Retro Look)
      // =======================================================
      // Zwinge Light Mode, da die alte App keinen Dark Mode hatte
      themeMode = ThemeMode.light;

      themeData = ThemeData(
        useMaterial3: true,
        // Nutze das handgebaute Schema aus AppColorConstants
        colorScheme: AppColorConstants.legacyScheme,
        extensions: const [SuccessColors.light],

        // WICHTIG: Hintergrund auf das Creme-Weiß setzen (surface im legacyScheme)
        scaffoldBackgroundColor: AppColorConstants.legacyScheme.surface,

        // AppBar passend zum Retro-Look (transparent oder creme)
        appBarTheme: AppBarTheme(
          backgroundColor: AppColorConstants.legacyScheme.surface,
          surfaceTintColor:
              Colors.transparent, // Entfernt den M3 Farbschleier beim Scrollen
          iconTheme:
              IconThemeData(color: AppColorConstants.legacyScheme.primary),
          // The M3 type scale, since ThemeData.textTheme carries no sizes until
          // it is localized by Theme.of(context).
          titleTextStyle: Typography.englishLike2021.titleLarge
              ?.merge(Typography.material2021().black.titleLarge)
              .copyWith(
                color: AppColorConstants.legacyScheme.primary,
                fontWeight: FontWeight.bold,
              ),
        ),
      );

      // Im Legacy Modus gibt es kein separates Dark Theme
      darkThemeData = null;
    } else {
      // =======================================================
      // MODUS 2: MODERN (Material 3 Standard)
      // =======================================================
      themeMode = themeState.mode;

      themeData = _modernTheme(
          themeState.seedColor, Brightness.light, SuccessColors.light);
      darkThemeData = _modernTheme(
          themeState.seedColor, Brightness.dark, SuccessColors.dark);
    }

    return MaterialApp(
      title: 'Bierorgl App',
      debugShowCheckedModeBanner: false,
      // Kleines DEV/LOCAL-Label bei Nicht-Prod-Builds (siehe EnvironmentBadge)
      builder: (context, child) =>
          EnvironmentBadge(child: child ?? const SizedBox.shrink()),

      // --- THEME KONFIGURATION ---
      themeMode: themeMode,
      theme: themeData,
      darkTheme: darkThemeData,

      // --- NAVIGATION ---
      home: const AuthGate(),
    );
  }
}

// Diese Klasse regelt den Zugriff (Login vs. Home)
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  late final ProviderSubscription<AuthState> _authSub;
  late final ProviderSubscription<String?> _inviteSub;

  // Sync when the app comes back to the foreground: picks up friends' runs
  // and retries uploads that failed while offline.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onResume: () {
      if (ref.read(authControllerProvider).isAuthenticated) {
        ref.read(autoSyncControllerProvider).triggerSyncNow();
      }
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle; // create the listener

    _authSub =
        ref.listenManual<AuthState>(authControllerProvider, (prev, next) {
      final wasAuthed = prev?.isAuthenticated ?? false;
      final isAuthed = next.isAuthenticated;

      final notice = next.notice;
      if (notice != null && !isAuthed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showSnack(context, notice);
          ref.read(authControllerProvider.notifier).consumeNotice();
        });
      }

      if (!wasAuthed && isAuthed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref.read(autoSyncControllerProvider).triggerSyncNow();
          _openInvite();
        });
      }
      if (wasAuthed && !isAuthed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Navigator.of(context).popUntil((route) => route.isFirst);
        });
      }
    });
    _inviteSub = ref.listenManual(pendingInviteProvider, (_, code) {
      if (code != null) _openInvite();
    });
  }

  /// Opens the invite link that started the app or came in. If nobody is
  /// logged in, it waits until someone is.
  void _openInvite() {
    if (!ref.read(authControllerProvider).isAuthenticated) return;
    final code = ref.read(pendingInviteProvider.notifier).take();
    if (code == null) return;
    // On top of what is open, which may be a run that isn't saved yet. Only an
    // older invite is replaced.
    Navigator.of(context).pushAndRemoveUntil(JoinScreen.route(code: code),
        (route) => route.settings.name != JoinScreen.routeName);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _inviteSub.close();
    _authSub.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);

    // Not isLoading: the login screen has to stay while someone logs in, else
    // their input and the error would be gone.
    if (authState.isStarting) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!authState.isAuthenticated) {
      return const LoginScreen();
    }
    final autoSyncController = ref.read(autoSyncControllerProvider);
    return HomeScreen(autoSyncController: autoSyncController);
  }
}
