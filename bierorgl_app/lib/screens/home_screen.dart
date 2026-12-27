import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/models/debug_measurement.dart';
import 'package:project_camel/screens/debug_measurement_screen.dart';
import 'package:project_camel/screens/debug_screen.dart';
import 'package:project_camel/screens/new_event_screen.dart';
import 'package:project_camel/screens/new_session_screen.dart';
import 'package:project_camel/services/auto_sync_controller.dart';
import 'package:project_camel/services/debug_mode_provider.dart';
import 'package:project_camel/services/trichter_connection_service.dart';
import 'package:project_camel/services/trichter_data_handler.dart';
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

  /// Opens the save form (or the debug view) for a finished measurement.
  Future<void> _openMeasurement(TrichterDataState data) async {
    final Widget screen = ref.read(debugModeProvider)
        ? DebugMeasurementScreen(
            measurement: DebugMeasurement(
              temperatureMilliC: data.temperatureMilliC,
              rawTicks: data.rawTicks,
              durationMS: data.lastDurationMS,
              volumeCalibrationFactor: data.volumeCalibrationFactor,
            ),
          )
        : SessionScreen(
            durationMS: data.lastDurationMS,
            allValues: data.msValues,
            calibrationFactor: data.volumeCalibrationFactor?.toDouble(),
            calculatedVolumeML: calculateVolumeML(
                data.msValues.length, data.volumeCalibrationFactor),
          );

    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;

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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.error!),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    });

    return Scaffold(
      body: _screens[_currentIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).colorScheme.shadow.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: _currentIndex,
          onTap: (index) {
            setState(() {
              _currentIndex = index;
            });
            autoSyncController.triggerSync();
          },
          type: BottomNavigationBarType.fixed,
          backgroundColor:
              Theme.of(context).colorScheme.surfaceContainerHighest,
          selectedItemColor: Theme.of(context).colorScheme.primary,
          unselectedItemColor: Theme.of(context).colorScheme.onSurfaceVariant,
          selectedLabelStyle: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(fontWeight: FontWeight.w600),
          unselectedLabelStyle: Theme.of(context).textTheme.labelMedium,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.sports_bar),
              label: 'Trichtern',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.event),
              label: 'Events',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.emoji_events),
              label: 'Leaderboard',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person),
              label: 'Profil',
            ),
            // BottomNavigationBarItem(
            //   icon: Icon(Icons.bug_report),
            //   label: 'DEBUG',
            // ),
          ],
        ),
      ),
    );
  }
}
