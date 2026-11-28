// Renders every main screen to a PNG in test/shots/, with fixed sample data,
// so the UI can be reviewed without a phone. Run with:
//
//   flutter test --update-goldens test/ui_shots_test.dart
//
// Not a regression test - the images are for looking at.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:plantguard/activity_log.dart';
import 'package:plantguard/app_drawer.dart';
import 'package:plantguard/app_sound.dart';
import 'package:plantguard/dashboard_screen.dart';
import 'package:plantguard/history_screen.dart';
import 'package:plantguard/login_screen.dart';
import 'package:plantguard/monitor_screen.dart';
import 'package:plantguard/my_plant_screen.dart';
import 'package:plantguard/notifications_screen.dart';
import 'package:plantguard/photo_log_screen.dart';
import 'package:plantguard/plant_details_screen.dart';
import 'package:plantguard/settings_screen.dart';
import 'package:plantguard/telemetry_service.dart';
import 'package:plantguard/watering_screen.dart';

class _FixedSource implements TelemetrySource {
  _FixedSource(this.value);
  final DeviceTelemetry value;

  @override
  String get label => 'fixed';

  @override
  Stream<DeviceTelemetry> watch(String deviceId) =>
      Stream<DeviceTelemetry>.value(value);

  @override
  Future<void> setControl(String deviceId, String key, bool value) async {}
}

DeviceTelemetry sample({bool online = true}) {
  final DateTime now = DateTime.now();
  final List<TelemetrySample> today = <TelemetrySample>[
    for (int i = 0; i < 48; i++)
      TelemetrySample(
        at: now.subtract(Duration(minutes: 30 * (47 - i))),
        sensors: PlantSensors(
          soilMoisture: 55 + sin(i / 5) * 12,
          temperature: 26 + sin(i / 8) * 3,
          humidity: 66 + cos(i / 6) * 8,
        ),
      ),
  ];
  return DeviceTelemetry(
    deviceId: 'PG-E703',
    updatedAt: online ? now : now.subtract(const Duration(hours: 2)),
    loaded: true,
    sensors: const PlantSensors(
      soilMoisture: 62,
      temperature: 27.4,
      humidity: 64,
    ),
    water: const WaterStatus(
      litres: 14,
      capacityLitres: 18,
      litresPerDay: 2,
    ),
    power: const PowerStatus(batteryPercent: 78, batteryOk: true),
    controls: const DeviceControls(pump: false),
    today: today,
  );
}

Future<void> _font(String family, List<String> paths) async {
  final FontLoader l = FontLoader(family);
  for (final String p in paths) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final Uint8List b = f.readAsBytesSync();
    l.addFont(Future<ByteData>.value(ByteData.view(b.buffer)));
  }
  await l.load();
}

Future<void> _show(WidgetTester tester, Widget home) async {
  _quietPlugins();
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: 'Inter',
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6BA342)),
      useMaterial3: true,
    ),
    home: home,
  ));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  // Lets images (the logo) actually decode.
  await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)));
  for (int i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  // ignore: avoid_print
  print('SHOT $name');
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('shots/$name.png'),
  );
}

Future<void> _cleanUp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  unawaited(TelemetryService.instance.stop());
  await tester.pump(const Duration(seconds: 10));
  FlutterError.onError = _prevOnError;
}

FlutterExceptionHandler? _prevOnError;

/// Plugins have no native side under `flutter test`. Their "missing plugin"
/// noise is not what these pictures are about, so it is filtered out.
void _quietPlugins() {
  _prevOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails d) {
    if (d.exception is MissingPluginException) return;
    _prevOnError?.call(d);
  };
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final TestDefaultBinaryMessenger m =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final String name in <String>[
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global/events',
    ]) {
      m.setMockMethodCallHandler(
          MethodChannel(name), (MethodCall c) async => null);
    }
    final String tmp = Directory.systemTemp.createTempSync('pgshots').path;
    m.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall c) async => tmp,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final String root =
        Platform.environment['FLUTTER_ROOT'] ?? r'C:\Users\user\dev\flutter';
    await _font('Inter', <String>[
      'fonts/Inter-Regular.ttf',
      'fonts/Inter-SemiBold.ttf',
      'fonts/Inter-Bold.ttf',
      'fonts/Inter-ExtraBold.ttf',
    ]);
    await _font('MaterialIcons', <String>[
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    AppSound.instance.soundEnabled = false;
    AppSound.instance.musicEnabled = false;
    AppSound.instance.hapticsEnabled = false;
  });

  setUp(() {
    TelemetryService.instance.source = _FixedSource(sample());
  });

  Future<void> live() async {
    await TelemetryService.instance.start('PG-E703');
  }

  testWidgets('dashboard', (WidgetTester t) async {
    await _show(t, const DashboardScreen());
    await _shot(t, '01_dashboard');
    await _cleanUp(t);
  });

  testWidgets('dashboard offline', (WidgetTester t) async {
    TelemetryService.instance.source = _FixedSource(sample(online: false));
    await _show(t, const DashboardScreen());
    await _shot(t, '02_dashboard_offline');
    await _cleanUp(t);
  });

  testWidgets('not connected dialog', (WidgetTester t) async {
    await _show(t, const DashboardScreen());
    unawaited(showNotConnectedDialog(t.element(find.byType(Scaffold).first)));
    await _settle(t);
    await _shot(t, '04_not_connected');
    await _cleanUp(t);
  });

  testWidgets('my plant', (WidgetTester t) async {
    await live();
    await _show(t, const MyPlantScreen());
    await _shot(t, '05_my_plant');
    await _cleanUp(t);
  });

  testWidgets('full details', (WidgetTester t) async {
    await _show(t, const PlantFullDetailsScreen());
    await _shot(t, '06_full_details');
    await _cleanUp(t);
  });

  testWidgets('edit plant', (WidgetTester t) async {
    await live();
    await _show(t, const MyPlantScreen());
    unawaited(showEditPlantDialog(t.element(find.byType(Scaffold).first)));
    await _settle(t);
    await _shot(t, '07_edit_plant');
    await _cleanUp(t);
  });

  testWidgets('settings', (WidgetTester t) async {
    await _show(t, const SettingsScreen());
    await _shot(t, '08_settings');
    await _cleanUp(t);
  });

  testWidgets('notifications', (WidgetTester t) async {
    await live();
    final DateTime now = DateTime.now();
    ActivityLog.instance.events.value = <ActivityEvent>[
      ActivityEvent(
          kind: ActivityKind.wateringComplete,
          title: 'Watering Complete',
          body: 'Your plant has been watered.',
          at: now.subtract(const Duration(minutes: 5))),
      ActivityEvent(
          kind: ActivityKind.wateringStarted,
          title: 'Watering Started',
          body: 'PlantGuard is watering your plant now.',
          at: now.subtract(const Duration(minutes: 6))),
      ActivityEvent(
          kind: ActivityKind.thirsty,
          title: 'Your Plant Is Thirsty',
          body: 'Soil moisture is down to 31%.',
          at: now.subtract(const Duration(hours: 3))),
      ActivityEvent(
          kind: ActivityKind.scheduleUpdated,
          title: 'Schedule Updated',
          body: 'Watering set for 7:00 AM on Mon, Wed, Fri.',
          at: now.subtract(const Duration(days: 1))),
    ];
    await _show(t, const NotificationsScreen());
    await _shot(t, '09_notifications');
    await _cleanUp(t);
  });

  testWidgets('water monitor', (WidgetTester t) async {
    await live();
    await _show(t, const MonitorScreen(kind: MonitorKind.water));
    await _shot(t, '10_water_monitor');
    await _cleanUp(t);
  });

  testWidgets('battery monitor', (WidgetTester t) async {
    await live();
    await _show(t, const MonitorScreen(kind: MonitorKind.power));
    await _shot(t, '11_battery_monitor');
    await _cleanUp(t);
  });

  testWidgets('watering', (WidgetTester t) async {
    await _show(t, const WateringScreen());
    await _shot(t, '12_watering');
    await _cleanUp(t);
  });

  testWidgets('history', (WidgetTester t) async {
    await live();
    await _show(t, const HistoryScreen());
    await _shot(t, '13_history');
    await _cleanUp(t);
  });

  testWidgets('help', (WidgetTester t) async {
    await _show(t, const HelpScreen());
    await _shot(t, '14_help');
    await _cleanUp(t);
  });

  testWidgets('about', (WidgetTester t) async {
    await _show(t, const AboutScreen());
    await _shot(t, '15_about');
    await _cleanUp(t);
  });

  testWidgets('photo log', (WidgetTester t) async {
    await _show(t, const PhotoLogScreen());
    await _shot(t, '16_photo_log');
    await _cleanUp(t);
  });

  testWidgets('plant details', (WidgetTester t) async {
    await live();
    await _show(t, const PlantDetailsScreen());
    await _shot(t, '17_plant_details');
    await _cleanUp(t);
  });

  testWidgets('login', (WidgetTester t) async {
    await _show(t, const LoginScreen());
    await _shot(t, '18_login');
    await _cleanUp(t);
  });
}
