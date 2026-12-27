import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_camel/widgets/location_picker.dart';

void main() {
  LatLng? location;

  /// Answers the geolocator plugin; 0 = denied, 1 = denied forever,
  /// 2 = while in use.
  void mockGps(int permission) => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (call) async => switch (call.method) {
                'isLocationServiceEnabled' => true,
                'checkPermission' || 'requestPermission' => permission,
                'getCurrentPosition' => {
                    'latitude': 53.5,
                    'longitude': 10.0,
                    'timestamp': 0,
                    'accuracy': 1.0,
                    'altitude': 0.0,
                    'altitude_accuracy': 0.0,
                    'heading': 0.0,
                    'heading_accuracy': 0.0,
                    'speed': 0.0,
                    'speed_accuracy': 0.0,
                  },
                _ => null,
              });

  Future<void> show(WidgetTester tester,
      {required bool isEditing,
      bool locateOnStart = false,
      Brightness brightness = Brightness.light}) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, setState) => LocationPicker(
            location: location,
            isEditing: isEditing,
            locateOnStart: locateOnStart,
            onChanged: (point) => setState(() => location = point),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
  }

  setUp(() => location = null);

  testWidgets('tapping the map sets the place while editing', (tester) async {
    await show(tester, isEditing: true);
    expect(find.textContaining('Tippe auf die Karte'), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump(const Duration(seconds: 1));

    expect(location, isNotNull);
    expect(find.byIcon(Icons.location_on), findsOneWidget);
    expect(find.textContaining('Tippe auf die Karte'), findsNothing);
  });

  testWidgets('is read-only while not editing', (tester) async {
    await show(tester, isEditing: false);
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump(const Duration(seconds: 1));

    expect(location, isNull);
    expect(find.byTooltip('Mein Standort'), findsNothing);
  });

  testWidgets('has a dark background in dark mode', (tester) async {
    await show(tester, isEditing: false, brightness: Brightness.dark);

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.backgroundColor.computeLuminance(), lessThan(0.1));
  });

  testWidgets('preselects the current position', (tester) async {
    mockGps(2);
    await show(tester, isEditing: true, locateOnStart: true);

    expect(location, const LatLng(53.5, 10.0));
    expect(find.text('53.500000, 10.000000'), findsOneWidget);
  });

  testWidgets('stops loading without permission', (tester) async {
    for (final permission in [0, 1]) {
      mockGps(permission);
      await tester.pumpWidget(const SizedBox());
      await show(tester, isEditing: true, locateOnStart: true);

      expect(location, isNull);
      expect(find.byIcon(Icons.my_location), findsOneWidget);
    }
  });
}
