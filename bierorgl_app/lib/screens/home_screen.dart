import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/debug_measurement.dart';
import 'package:project_camel/providers.dart';
import 'package:project_camel/screens/debug_measurement_screen.dart';
import 'package:project_camel/screens/debug_screen.dart';
import 'package:project_camel/screens/new_event_screen.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/screens/no_group_screen.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/debug_mode_provider.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
import 'package:project_camel/widgets/feedback.dart';
import 'trichtern_screen.dart';
import 'leaderboard_screen.dart';
import 'profile_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    required this.autoSyncController,
  });

  final AutoSyncController autoSyncController;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _currentIndex = 0;
  AutoSyncController get autoSyncController => widget.autoSyncController;

  final List<Widget> _screens = [
    const TrichternScreen(),
    const NewEventScreen(),
    const LeaderboardScreen(),
    const ProfileScreen(),
    const DebugScreen(),
  ];

  /// Opens the save form for a finished measurement. In debug mode the debug
  /// view comes first and the form only follows on request.
  Future<void> _openMeasurement(TrichterDataState data) async {
    var save = true;
    if (ref.read(debugModeProvider)) {
      save = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => DebugMeasurementScreen(
                measurement: DebugMeasurement(
                  temperatureMilliC: data.temperatureMilliC,
                  rawTicks: data.rawTicks,
                  durationMS: data.lastDurationMS,
                  volumeCalibrationFactor: data.volumeCalibrationFactor,
                  diagnostics: data.diagnostics,
                ),
              ),
            ),
          ) ??
          false;
      if (!mounted) return;
    }

    if (save) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SessionScreen(
            durationMS: data.lastDurationMS,
            allValues: data.msValues,
            calibrationFactor: data.volumeCalibrationFactor?.toDouble(),
            calculatedVolumeML: calculateVolumeML(
                data.msValues.length, data.volumeCalibrationFactor),
          ),
        ),
      );
      if (!mounted) return;
    }

    // Make the device ready for the next run.
    ref.read(trichterDataHandlerProvider.notifier).resetSession();
    final connection = ref.read(trichterConnectionProvider.notifier);
    final deviceStatus = ref.read(trichterConnectionProvider).deviceStatus;
    if (deviceStatus == TrichterDeviceStatus.sending ||
        deviceStatus == TrichterDeviceStatus.running) {
      await connection.requestState(TrichterDeviceStatus.ready);
    }
    await connection.queryCurrentDeviceState();
  }

  @override
  Widget build(BuildContext context) {
    // Keeps it loaded: the save form needs it, even if a run finishes before
    // any screen has shown something of the group.
    ref.listen(activeGroupProvider, (_, __) {});

    // Here and not in TrichternScreen: that one only exists while its tab is
    // open, so a run finishing on another tab would be lost.
    ref.listen<TrichterDataState>(trichterDataHandlerProvider,
        (previous, next) {
      if (previous?.isSessionFinished == false &&
          next.isSessionFinished &&
          next.lastDurationMS > 0) {
        _openMeasurement(next);
      }
      if (next.error != null && previous?.error == null) {
        showSnack(context, next.error!, type: SnackType.error);
      }
    });

    if (ref.watch(isInNoGroupProvider).value ?? false) {
      return const NoGroupScreen();
    }

    return Scaffold(
      body: _screens[_currentIndex],
      bottomNavigationBar: NavigationBar(
        // Google's newer, shorter bar. Flutter still defaults to 80.
        height: 64,
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            _currentIndex = index;
          });
          autoSyncController.triggerSync();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.sports_bar),
            label: 'Trichtern',
          ),
          NavigationDestination(
            icon: Icon(Icons.event),
            label: 'Events',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events),
            label: 'Leaderboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.person),
            label: 'Profil',
          ),
          // NavigationDestination(
          //   icon: Icon(Icons.bug_report),
          //   label: 'DEBUG',
          // ),
        ],
      ),
    );
  }
}
