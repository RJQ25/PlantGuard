import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

// ===========================================================================
//  Live data from the PlantGuard board.
//
//  THE POINT OF THIS LAYER
//  Pairing over BLE only gets the board onto Wi-Fi. From then on the phone
//  never talks to the board directly - it reads what the board has published
//  to the cloud. That is what makes "monitor it from anywhere" work: the
//  phone and the board only have to be online, not near each other.
//
//      board  --wifi-->  Realtime Database  --internet-->  phone
//
//  WHY REALTIME DATABASE AND NOT FIRESTORE
//  A reading every 10 seconds is about 8,600 writes a day per board, against
//  a 20,000/day Firestore free tier, and Firestore bills per document write.
//  RTDB is priced and built for exactly this shape - small values, often,
//  streamed to listeners. Firestore keeps the accounts; RTDB keeps telemetry.
//
//  THE DATABASE LAYOUT
//    /devices/{deviceId}/
//        owner     uid of the person who paired it      (app writes, once)
//        writer    uid the board authenticates as       (app writes, once)
//        state/    latest values                        (board writes)
//        history/  {pushId}: one sample                 (board appends)
//        commands/ pump, light                          (app writes)
//
//  Splitting commands out from state matters: the board owns everything
//  under state/ and the app owns everything under commands/, so the two
//  never write to the same key and the rules can say so plainly.
// ===========================================================================

/// How long a board can go quiet before the app stops calling it online.
///
/// Deliberately computed from the last timestamp rather than trusting an
/// `online: true` flag. A board that loses power, loses Wi-Fi or crashes
/// cannot write `online: false` on its way out - which is exactly the case
/// you care about when the plant is somewhere else. Silence is the signal.
const Duration kStaleAfter = Duration(minutes: 3);

@immutable
class PlantSensors {
  const PlantSensors({
    this.soilMoisture = 0,
    this.temperature = 0,
    this.humidity = 0,
    this.light = 0,
    this.soilRaw = -1,
  });

  /// Percent, 0-100.
  final double soilMoisture;

  /// Celsius.
  final double temperature;

  /// Percent, 0-100.
  final double humidity;

  /// Percent of full sun, 0-100.
  final double light;

  /// The soil sensor's raw ADC count, straight off the board. -1 when the
  /// firmware does not send it. Shown on Plant Details so the dry/wet
  /// thresholds can be calibrated without a laptop and Serial Monitor.
  final double soilRaw;
}

@immutable
class WaterStatus {
  const WaterStatus({
    this.litres = 0,
    this.capacityLitres = 0,
    this.litresToday = 0,
    this.litresPerDay = 0,
  });

  final double litres;
  final double capacityLitres;
  final double litresToday;

  /// Rolling average draw, used for the "estimated empty" figure.
  final double litresPerDay;

  double get levelPercent {
    if (capacityLitres <= 0) return 0;
    return ((litres / capacityLitres) * 100).clamp(0, 100).toDouble();
  }

  /// Days until the tank runs dry at the current rate, or null when it is
  /// not drawing anything - in which case "estimated empty" is meaningless
  /// rather than infinite, and the UI should say so instead of printing a
  /// huge number.
  int? get daysRemaining {
    if (litresPerDay <= 0.01 || litres <= 0) return null;
    return (litres / litresPerDay).floor();
  }

  bool get isLow => levelPercent < 20;
}

/// Battery only. The solar panel came off the build, so there is nothing
/// generated to report - just how full the cell is, which the board reads
/// through its voltage sensor.
@immutable
class PowerStatus {
  const PowerStatus({
    this.batteryPercent = 0,
    this.batteryOk = true,
  });

  final double batteryPercent;

  /// The firmware's own verdict (below its low-battery line = false).
  final bool batteryOk;

  /// One word for the UI. "Low" follows the firmware, not a second
  /// threshold here, so the app and the board never disagree.
  String get label {
    if (!batteryOk) return 'Low';
    if (batteryPercent >= 60) return 'Good';
    return 'Fair';
  }
}

/// What the app can switch on the board. Only the pump now - the grow
/// light went with the extra LEDs.
@immutable
class DeviceControls {
  const DeviceControls({this.pump = false});

  final bool pump;

  DeviceControls copyWith({bool? pump}) =>
      DeviceControls(pump: pump ?? this.pump);
}

/// One point on the Today's Data chart.
@immutable
class TelemetrySample {
  const TelemetrySample({required this.at, required this.sensors});

  final DateTime at;
  final PlantSensors sensors;
}

@immutable
class DeviceTelemetry {
  const DeviceTelemetry({
    required this.deviceId,
    this.updatedAt,
    this.sensors = const PlantSensors(),
    this.water = const WaterStatus(),
    this.power = const PowerStatus(),
    this.controls = const DeviceControls(),
    this.today = const <TelemetrySample>[],
    this.loaded = false,
  });

  final String deviceId;
  final DateTime? updatedAt;
  final PlantSensors sensors;
  final WaterStatus water;
  final PowerStatus power;
  final DeviceControls controls;
  final List<TelemetrySample> today;

  /// False until the first payload arrives, so the UI can show a skeleton
  /// rather than a screen full of confident zeroes.
  final bool loaded;

  /// Whether the board has reported recently enough to be believed.
  bool get online {
    final DateTime? t = updatedAt;
    if (t == null) return false;
    return DateTime.now().difference(t) < kStaleAfter;
  }

  /// "2 minutes ago" for the header, so a stale screen is obviously stale
  /// instead of quietly showing old numbers as if they were current.
  String get lastSeenLabel {
    final DateTime? t = updatedAt;
    if (t == null) return 'No data yet';
    final Duration d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'Just now';
    if (d.inMinutes < 60) {
      return '${d.inMinutes} minute${d.inMinutes == 1 ? '' : 's'} ago';
    }
    if (d.inHours < 24) {
      return '${d.inHours} hour${d.inHours == 1 ? '' : 's'} ago';
    }
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }

  DeviceTelemetry copyWith({
    DateTime? updatedAt,
    PlantSensors? sensors,
    WaterStatus? water,
    PowerStatus? power,
    DeviceControls? controls,
    List<TelemetrySample>? today,
    bool? loaded,
  }) {
    return DeviceTelemetry(
      deviceId: deviceId,
      updatedAt: updatedAt ?? this.updatedAt,
      sensors: sensors ?? this.sensors,
      water: water ?? this.water,
      power: power ?? this.power,
      controls: controls ?? this.controls,
      today: today ?? this.today,
      loaded: loaded ?? this.loaded,
    );
  }
}

// ---------------------------------------------------------------------------
//  The seam, same pattern as DeviceTransport.
// ---------------------------------------------------------------------------

abstract class TelemetrySource {
  String get label;

  /// Pushes a new value every time the board publishes. Must emit the
  /// current value immediately on listen so a screen is never blank waiting
  /// for the next reading.
  Stream<DeviceTelemetry> watch(String deviceId);

  /// Turns the pump or grow light on or off. Writes a request; the board
  /// acts on it and reflects the result back through [watch], so the UI
  /// should follow the reported state rather than assume the tap worked.
  Future<void> setControl(String deviceId, String key, bool value);
}

/// Plausible drifting values, so every screen can be built and demoed before
/// a board exists. Mirrors the real shape exactly - same fields, same update
/// cadence - so swapping in the Firebase source changes nothing upstream.
class MockTelemetrySource implements TelemetrySource {
  final Random _rng = Random(7);
  final Map<String, DeviceControls> _controls = <String, DeviceControls>{};

  @override
  String get label => 'Mock telemetry (no hardware)';

  @override
  Stream<DeviceTelemetry> watch(String deviceId) async* {
    double moisture = 58;
    double temp = 27.5;
    double humidity = 64;
    double light = 72;
    double litres = 7.1;
    double battery = 78;

    final List<TelemetrySample> history = <TelemetrySample>[];
    final DateTime start = DateTime.now().subtract(const Duration(hours: 11));
    for (int i = 0; i < 12; i++) {
      history.add(TelemetrySample(
        at: start.add(Duration(hours: i)),
        sensors: PlantSensors(
          soilMoisture: 50 + sin(i / 2.0) * 12 + _rng.nextDouble() * 4,
          temperature: 25 + sin(i / 3.0) * 4,
          humidity: 60 + cos(i / 2.5) * 8,
          light: (i > 2 && i < 10) ? 40 + sin(i / 2.0) * 45 : 5,
        ),
      ));
    }

    while (true) {
      moisture = (moisture + (_rng.nextDouble() - 0.55) * 2).clamp(12, 92);
      temp = (temp + (_rng.nextDouble() - 0.5) * 0.4).clamp(18, 38);
      humidity = (humidity + (_rng.nextDouble() - 0.5) * 2).clamp(30, 95);
      light = (light + (_rng.nextDouble() - 0.5) * 6).clamp(0, 100);
      litres = (litres - _rng.nextDouble() * 0.01).clamp(0, 18);
      battery = (battery + (_rng.nextDouble() - 0.45) * 0.5).clamp(5, 100);

      yield DeviceTelemetry(
        deviceId: deviceId,
        updatedAt: DateTime.now(),
        loaded: true,
        sensors: PlantSensors(
          soilMoisture: moisture,
          temperature: temp,
          humidity: humidity,
          light: light,
        ),
        water: WaterStatus(
          litres: litres,
          capacityLitres: 18,
          litresToday: 2.4,
          litresPerDay: 2.1,
        ),
        power: PowerStatus(
          batteryPercent: battery,
          batteryOk: battery > 15,
        ),
        controls: _controls[deviceId] ?? const DeviceControls(),
        today: history,
      );

      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  @override
  Future<void> setControl(String deviceId, String key, bool value) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final DeviceControls now = _controls[deviceId] ?? const DeviceControls();
    if (key == 'pump') _controls[deviceId] = now.copyWith(pump: value);
  }
}

// ---------------------------------------------------------------------------
//  What the screens use.
// ---------------------------------------------------------------------------

class TelemetryService {
  TelemetryService._();
  static final TelemetryService instance = TelemetryService._();

  /// Swap for FirebaseTelemetrySource() in main.dart once the board is live.
  TelemetrySource source = MockTelemetrySource();

  final ValueNotifier<DeviceTelemetry> telemetry =
      ValueNotifier<DeviceTelemetry>(const DeviceTelemetry(deviceId: ''));

  /// Ticks once a minute purely so "2 minutes ago" and the online dot keep
  /// up when the board has gone quiet. Without it a dead board would show
  /// "Just now" forever, which is the most dangerous possible lie for a
  /// screen whose job is telling you something is wrong.
  final ValueNotifier<int> clock = ValueNotifier<int>(0);

  StreamSubscription<DeviceTelemetry>? _sub;
  Timer? _ticker;
  String? _deviceId;

  Future<void> start(String deviceId) async {
    if (_deviceId == deviceId && _sub != null) return;
    await stop();
    _deviceId = deviceId;

    telemetry.value = DeviceTelemetry(deviceId: deviceId);

    _sub = source.watch(deviceId).listen(
      (DeviceTelemetry t) => telemetry.value = t,
      onError: (Object e) {
        // Firebase ends the stream on "permission denied" - which is what
        // happens when the dashboard starts listening before the board is
        // registered to this account. Without a retry the app stayed
        // "offline" until it was restarted, even though data was flowing.
        debugPrint('TelemetryService: $e - retrying in 10 s');
        _sub?.cancel();
        _sub = null;
        Timer(const Duration(seconds: 10), () {
          if (_sub == null && _deviceId == deviceId) start(deviceId);
        });
      },
    );

    _ticker = Timer.periodic(
      const Duration(seconds: 30),
      (_) => clock.value++,
    );
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _ticker?.cancel();
    _ticker = null;
  }

  Future<void> setPump(bool on) => _set('pump', on);

  Future<void> _set(String key, bool value) async {
    final String? id = _deviceId;
    if (id == null) return;
    try {
      await source.setControl(id, key, value);
    } catch (e) {
      debugPrint('TelemetryService.setControl($key): $e');
    }
  }
}
