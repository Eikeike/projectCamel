import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:project_camel/core/environment.dart';
import 'package:project_camel/models/session.dart';
import 'package:project_camel/providers.dart';
import '../services/trichter_connection_service.dart';
import '../services/trichter_data_handler.dart';
import '../services/trichter_firmware_update.dart';
import '../services/debug_mode_provider.dart';
import '../models/debug_measurement.dart';
import 'debug_measurement_screen.dart';
import 'new_session_screen.dart';
import 'settings_screen.dart';
import '../theme/success_colors.dart';
import '../widgets/bluetooth_settings_tile.dart';

class TrichternScreen extends ConsumerStatefulWidget {
  const TrichternScreen({super.key});

  @override
  ConsumerState<TrichternScreen> createState() => _TrichternScreenState();
}

class _TrichternScreenState extends ConsumerState<TrichternScreen> {
  bool _firmwareStatusDismissed = false;
  String? _firmwareCheckKey;

  // ===========================================================================
  // 1. LIFECYCLE & LOGIC
  // ===========================================================================

  @override
  void initState() {
    super.initState();
    // Initialer State-Refresh nur einmal beim Laden, nicht via Polling im Build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(trichterConnectionProvider.notifier).queryCurrentDeviceState();
      _checkFirmwareAfterConnection();
    });
  }

  void _checkFirmwareAfterConnection() {
    final connection = ref.read(trichterConnectionProvider);
    if (connection.status != TrichterConnectionStatus.connected ||
        connection.connectedDevice == null ||
        connection.firmwareVersion == null) {
      return;
    }

    final deviceId = connection.connectedDevice!.remoteId.toString();
    final checkKey = '$deviceId:${connection.firmwareVersion}';
    if (_firmwareCheckKey == checkKey) return;

    _firmwareCheckKey = checkKey;
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(firmwareUpdateProvider.notifier)
          .checkForUpdates(connection.firmwareVersion!);
    });
  }

  void _handleSessionFinished(TrichterDataState next) {
    final calculatedVolumeML = calculateVolumeML(
        next.msValues.length, next.volumeCalibrationFactor);

    if (mounted) {
      // Debug-Ausgaben (könnten in Production entfernt werden)
      debugPrint("--- SESSION FINISHED ---");
      debugPrint(
          "Dauer: ${next.lastDurationMS}ms | Ticks: ${next.msValues.length}");

      final bool debugModeEnabled = ref.read(debugModeProvider);
      final Widget measurementScreen = debugModeEnabled
          ? DebugMeasurementScreen(
              measurement: DebugMeasurement(
                temperatureMilliC: next.temperatureMilliC,
                rawTicks: next.rawTicks,
                durationMS: next.lastDurationMS,
                volumeCalibrationFactor: next.volumeCalibrationFactor,
              ),
            )
          : SessionScreen(
              durationMS: next.lastDurationMS,
              allValues: next.msValues,
              calibrationFactor: next.volumeCalibrationFactor?.toDouble(),
              calculatedVolumeML: calculatedVolumeML,
            );

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => measurementScreen,
        ),
      ).then((_) => _onReturnFromSession());
    }
  }

  void _onReturnFromSession() {
    if (!mounted) return;

    // Reset Logic direkt hier, statt via Flags im Build-Cycle
    final connNotifier = ref.read(trichterConnectionProvider.notifier);
    final dataNotifier = ref.read(trichterDataHandlerProvider.notifier);
    final connState = ref.read(trichterConnectionProvider);

    dataNotifier.resetSession();

    // Force Ready falls nötig
    if (connState.deviceStatus == TrichterDeviceStatus.sending ||
        connState.deviceStatus == TrichterDeviceStatus.running) {
      connNotifier.requestState(TrichterDeviceStatus.ready);
    }

    // State Refresh
    connNotifier.queryCurrentDeviceState();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<TrichterConnectionState>(
      trichterConnectionProvider,
      (previous, next) {
        final previousDeviceId = previous?.connectedDevice?.remoteId.toString();
        final nextDeviceId = next.connectedDevice?.remoteId.toString();

        if (previous?.status == TrichterConnectionStatus.connected &&
            next.status != TrichterConnectionStatus.connected) {
          _firmwareStatusDismissed = false;
          _firmwareCheckKey = null;
          final firmwareState = ref.read(firmwareUpdateProvider);
          if (!firmwareState.isUpdating && !firmwareState.isSuccess) {
            ref.read(firmwareUpdateProvider.notifier).reset();
          }
        }

        if (next.status == TrichterConnectionStatus.connected &&
            (previous?.status != TrichterConnectionStatus.connected ||
                previousDeviceId != nextDeviceId)) {
          _firmwareStatusDismissed = false;
          _firmwareCheckKey = null;
          if (ref.read(firmwareUpdateProvider).isSuccess) {
            ref.read(firmwareUpdateProvider.notifier).reset();
          }
          _checkFirmwareAfterConnection();
        }

        // 1. Handle Success (using the trigger flag from the service)
        if (next.calibrationSuccessTrigger) {
          final successColors = SuccessColors.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Kalibrierung erfolgreich!',
                style: TextStyle(color: successColors.onSuccess),
              ),
              backgroundColor: successColors.success,
              duration: const Duration(seconds: 2),
            ),
          );
        }

        if (previous?.deviceStatus == TrichterDeviceStatus.calibrating &&
            !next.calibrationSuccessTrigger) {
          // We use a local variable to make the code cleaner and avoid context issues
          final messenger = ScaffoldMessenger.of(context);
          final ColorScheme colorScheme = Theme.of(context).colorScheme;

          messenger.showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration:
                  const Duration(seconds: 8), // Longer duration for reading
              backgroundColor: colorScheme.error,
              content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kalibrierung fehlgeschlagen!',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onError, // Ensure high contrast
                          ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Für eine erfolgreiche Kalibrierung:',
                      softWrap: false, // Disables line breaking
                      overflow: TextOverflow.visible,
                      style: TextStyle(color: colorScheme.onError),
                    ),
                    const SizedBox(height: 6),
                    // Using a simple bullet point list
                    Text(
                      '• Starte den Vorgang erneut',
                      softWrap: false, // Disables line breaking
                      overflow: TextOverflow.visible,
                      style: TextStyle(color: colorScheme.onError),
                    ),
                    Text(
                      '• Fülle exakt 500ml in die Bierorgl',
                      softWrap: false, // Disables line breaking
                      overflow: TextOverflow.visible,
                      style: TextStyle(color: colorScheme.onError),
                    ),
                    Text(
                      '• Öffne den Hahn vollständig',
                      softWrap: false, // Disables line breaking
                      overflow: TextOverflow.visible,
                      style: TextStyle(color: colorScheme.onError),
                    ),
                  ]),
              action: SnackBarAction(
                label: 'VERSTANDEN',
                textColor: colorScheme.onError,
                onPressed: () => messenger.hideCurrentSnackBar(),
              ),
            ),
          );
        }
      },
    );

    // --- LISTENER (Navigation & Fehler) ---
    // Wir hören hier nur auf spezifische Änderungen für Events
    ref.listen<TrichterDataState>(trichterDataHandlerProvider,
        (previous, next) {
      // Navigation
      final wasJustFinished = (previous?.isSessionFinished == false &&
          next.isSessionFinished == true);
      if (wasJustFinished && next.lastDurationMS > 0) {
        _handleSessionFinished(next);
      }

      // Fehlerbehandlung
      if (next.error != null && previous?.error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.error!),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    });

    // ===========================================================================
    // 2. UI LAYOUT
    // ===========================================================================
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Statischer Header (kein Rebuild nötig)
            const _HeaderSection(),

            // Bluetooth Status Tile (Self-contained widget)
            const BluetoothSettingsTile(),

            _FirmwareStatusRow(
              dismissed: _firmwareStatusDismissed,
              onClose: () {
                setState(() {
                  _firmwareStatusDismissed = true;
                });
              },
            ),

            // Status Circle
            // Isoliert in Expanded, damit der Rest der Column statisch bleiben kann
            const Expanded(
              child: Center(
                // RepaintBoundary für Performance bei Animationen (Progress Spinner)
                child: RepaintBoundary(
                  child: _StatusCircle(),
                ),
              ),
            ),

            // Nur in Dev-Builds ohne verbundenes Gerät sichtbar
            const _SimulateSessionButton(),
          ],
        ),
      ),
    );
  }
}

/// Volume from the tick count: [volumeCalibrationFactor] ticks = 500 ml.
/// Null without a usable factor.
int? calculateVolumeML(int tickCount, num? volumeCalibrationFactor) {
  if (volumeCalibrationFactor == null || volumeCalibrationFactor <= 0) {
    return null;
  }
  return (tickCount / volumeCalibrationFactor * 500).round();
}

/// Dev builds only: replays the timing (duration, tick values, calibration
/// factor) of a random stored run, so the save flow can be tested without a
/// device. Everything else is a normal new run: new id, current time and
/// location, user/event chosen in the form, normal save and sync.
class _SimulateSessionButton extends ConsumerWidget {
  const _SimulateSessionButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConnected = ref.watch(trichterConnectionProvider
        .select((c) => c.status == TrichterConnectionStatus.connected));

    if (AppEnvironment.current != AppEnvironment.dev || isConnected) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextButton.icon(
        onPressed: () => _simulate(context, ref),
        icon: const Icon(Icons.science_outlined, size: 18),
        label: const Text('Session simulieren'),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          textStyle: Theme.of(context).textTheme.labelMedium,
        ),
      ),
    );
  }

  Future<void> _simulate(BuildContext context, WidgetRef ref) async {
    final sessions =
        await ref.read(sessionRepositoryProvider).getAllSessions();

    final candidates = <(Session, List<int>)>[];
    for (final s in sessions) {
      if (s.durationMS <= 0 || s.valuesJSON == null) continue;
      try {
        final decoded = jsonDecode(s.valuesJSON!);
        if (decoded is List && decoded.isNotEmpty) {
          candidates.add((s, List<int>.from(decoded)));
        }
      } catch (_) {
        // unusable values, skip this run
      }
    }

    if (!context.mounted) return;
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Keine gespeicherten Sessions mit Messwerten gefunden.'),
      ));
      return;
    }

    final (source, values) = candidates[Random().nextInt(candidates.length)];
    debugPrint('--- SIMULATED SESSION --- timing from ${source.id} '
        '(${source.durationMS}ms, ${values.length} ticks)');

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SessionScreen(
          durationMS: source.durationMS,
          allValues: values,
          calibrationFactor: source.calibrationFactor?.toDouble(),
          calculatedVolumeML:
              calculateVolumeML(values.length, source.calibrationFactor),
        ),
      ),
    );
  }
}

class _FirmwareStatusRow extends ConsumerWidget {
  const _FirmwareStatusRow({
    required this.dismissed,
    required this.onClose,
  });

  final bool dismissed;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(trichterConnectionProvider);
    final firmware = ref.watch(firmwareUpdateProvider);

    if (dismissed) {
      return const SizedBox.shrink();
    }

    if (firmware.isSuccess) {
      return _buildSuccessMessage(context, onClose);
    }

    if (connection.status != TrichterConnectionStatus.connected) {
      return const SizedBox.shrink();
    }

    final firmwareInfo = firmware.firmwareInfo;
    final hasMatchingAvailableUpdate = firmwareInfo != null &&
        firmwareInfo.currentVersion == connection.firmwareVersion &&
        firmwareInfo.isUpdateAvailable;
    if (!hasMatchingAvailableUpdate) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 20, top: 8),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 40,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SettingsScreen(
                          highlightFirmwareUpdate: true,
                        ),
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(
                        Icons.system_update,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Firmware-Update verfügbar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: Icon(
                  Icons.close,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                tooltip: 'Ausblenden',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessMessage(BuildContext context, VoidCallback onClose) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 20, top: 8),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.check_circle,
                  color: SuccessColors.of(context).success),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Firmware-Update erfolgreich',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Verbinde dich erneut und leg direkt los!',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onClose,
                icon: Icon(
                  Icons.close,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                tooltip: 'Ausblenden',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// 3. OPTIMIZED SUB-WIDGETS
// ===========================================================================

class _HeaderSection extends StatelessWidget {
  const _HeaderSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(
            'BIERORGL',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.bold, color: theme.colorScheme.primary),
          ),
          const SizedBox(height: 8),
          Text(
            'Bereit zum Ballern!',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}

class _StatusCircle extends ConsumerWidget {
  const _StatusCircle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connState = ref.watch(trichterConnectionProvider);
    final progress =
        ref.watch(trichterDataHandlerProvider.select((d) => d.progress));

    final theme = Theme.of(context);
    final status = connState.deviceStatus;
    final isConnected = connState.status == TrichterConnectionStatus.connected;

    // Visuals bestimmen
    final (Color color, IconData icon, String text) =
        _getStatusVisuals(isConnected, status, theme.colorScheme);

    final bool isTransferringWithProgress = progress > 0 && progress < 1;

    // Zugriff auf den Notifier für Aktionen
    final notifier = ref.read(trichterConnectionProvider.notifier);

    return GestureDetector(
      onTap: () {
        // Nur wenn verbunden UND idle -> Wakeup senden
        if (isConnected && status == TrichterDeviceStatus.idle) {
          notifier.requestState(TrichterDeviceStatus.ready);
        }
      },
      child: Container(
        width: 280,
        height: 280,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: theme.colorScheme.surfaceContainer,
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.3),
              blurRadius: 25,
              spreadRadius: 5,
            ),
          ],
          border: Border.all(color: color, width: 8),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isTransferringWithProgress)
              SizedBox(
                width: 80,
                height: 80,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 8,
                  color: color,
                  backgroundColor: color.withOpacity(0.2),
                ),
              )
            else
              Icon(
                // Wenn idle -> Power-Icon anzeigen, um Wakeup zu symbolisieren
                status == TrichterDeviceStatus.idle
                    ? Icons.power_settings_new
                    : icon,
                size: 80,
                color: color,
              ),
            const SizedBox(height: 20),
            Text(
              status == TrichterDeviceStatus.idle
                  ? "Tippen zum \n Aufwecken"
                  : text,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            if (isTransferringWithProgress)
              Text(
                "${(progress * 100).toInt()}%",
                style: theme.textTheme.titleMedium
                    ?.copyWith(color: color, fontWeight: FontWeight.bold),
              )
          ],
        ),
      ),
    );
  }

  (Color, IconData, String) _getStatusVisuals(
      bool isConnected, TrichterDeviceStatus status, ColorScheme colors) {
    if (!isConnected) {
      return (colors.error, Icons.bluetooth_disabled, 'Keine Verbindung');
    }

    switch (status) {
      case TrichterDeviceStatus.idle:
        return (
          colors.secondary,
          Icons.nights_stay_rounded,
          'Warte auf Wakeup'
        );
      case TrichterDeviceStatus.ready:
        return (colors.primary, Icons.sports_bar, 'Bereit!');
      case TrichterDeviceStatus.running:
        return (colors.tertiary, Icons.timer, 'Läuft...');
      case TrichterDeviceStatus.sending:
        return (
          colors.tertiary,
          Icons.move_to_inbox_rounded,
          'Empfange Daten...'
        );
      case TrichterDeviceStatus.calibrating:
        return (colors.tertiary, Icons.build_rounded, 'Kalibrieren');
      case TrichterDeviceStatus.error:
        return (colors.error, Icons.warning_amber_rounded, 'Gerätefehler');
      default:
        return (colors.outline, Icons.question_mark, 'Unbekannt');
    }
  }
}
