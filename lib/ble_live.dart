import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_transport.dart';
import 'telemetry_service.dart';

// ===========================================================================
//  OFFLINE MODE - live readings over Bluetooth, no internet at all.
//
//  WHY THIS EXISTS ALONGSIDE THE CLOUD PATH
//  The normal path is: board -> Wi-Fi -> Firebase -> phone. That is what
//  makes "monitor it from anywhere" work, and it is the right default. But
//  it has three things that can be missing on the day: a router you know the
//  password to, internet behind it, and a board that managed to join. In a
//  classroom or on a stage, any of the three can be the one that fails.
//
//  Offline mode removes all three. The phone stays connected to the board
//  over the same Bluetooth link it paired with, and the board pushes a whole
//  reading down it every two seconds:
//
//      board  --bluetooth-->  phone          (about 10 metres, no internet)
//
//  WHAT IT COSTS: range, and one phone at a time. BLE reaches a room, not a
//  country, and a GATT server takes one central. That is the honest trade -
//  it is a fallback and a demo mode, not a replacement.
//
//  WHAT IT DOES NOT COST: anything above this layer. It implements the same
//  TelemetrySource the Firebase path does, so the dashboard, the water and
//  battery monitors and the notification screen are all completely unaware of
//  which one is feeding them.
// ===========================================================================

/// The open Bluetooth link offline mode reads through.
///
/// A singleton because the link is a piece of hardware state, not a value:
/// there is exactly one radio and exactly one connected board, and two
/// objects each believing they own it is a class of bug worth designing out.
/// BleTransport hands the link over after connecting; BleTelemetrySource
/// reads from it. Neither has to know about the other.
class BleLiveLink {
  BleLiveLink._();
  static final BleLiveLink instance = BleLiveLink._();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _cmd;

  StreamSubscription<List<int>>? _liveSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  /// Broadcast, because the link outlives any one screen's subscription.
  /// A single-subscription controller would throw the second time the
  /// dashboard was opened, which is a crash on a completely ordinary
  /// navigation.
  final StreamController<String> _lines = StreamController<String>.broadcast();

  /// Raw `key=value;key=value` lines exactly as the board sent them.
  Stream<String> get lines => _lines.stream;

  /// So the UI can say "Bluetooth" honestly, and stop saying it the moment
  /// the board is switched off or carried out of range.
  final ValueNotifier<bool> connected = ValueNotifier<bool>(false);

  /// The id the board publishes under, e.g. "PG-E703". Read out of the first
  /// live payload rather than guessed from the Bluetooth name, so the
  /// dashboard is keyed on the same id in both modes.
  String? deviceId;

  bool get isLive => _device != null && connected.value;

  /// True only while the user wants the link. detach() clears it, so a
  /// deliberate disconnect is not "repaired" by the reconnect loop below.
  bool _wanted = false;
  Timer? _retry;
  bool _reconnecting = false;

  /// AUTO-RECONNECT.
  ///
  /// The board reboots after every firmware upload and drops the link when
  /// carried out of range. Without this the dashboard froze on its last
  /// reading until the user went back and paired again - which looked
  /// exactly like "the data is not updating".
  void _scheduleReconnect() {
    if (!_wanted || _reconnecting) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 3), _reconnect);
  }

  Future<void> _reconnect() async {
    final BluetoothDevice? d = _device;
    if (!_wanted || d == null || _reconnecting) return;
    _reconnecting = true;
    try {
      debugPrint('BleLiveLink: reconnecting to ${d.remoteId.str}');
      await d.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 10),
        mtu: 512,
      );
      final List<BluetoothService> services = await d.discoverServices();
      BluetoothCharacteristic? live;
      BluetoothCharacteristic? cmd;
      for (final BluetoothService s in services) {
        if (s.uuid != BleTransport.serviceUuid) continue;
        for (final BluetoothCharacteristic c in s.characteristics) {
          if (c.uuid == BleTransport.liveUuid) live = c;
          if (c.uuid == BleTransport.cmdUuid) cmd = c;
        }
      }
      if (live == null) throw StateError('live characteristic missing');
      _reconnecting = false;
      await attach(device: d, live: live, cmd: cmd);
      debugPrint('BleLiveLink: reconnected');
    } catch (e) {
      debugPrint('BleLiveLink: reconnect failed ($e) - retrying');
      _reconnecting = false;
      _scheduleReconnect();
    }
  }

  /// Takes ownership of an already-connected board.
  ///
  /// Called by BleTransport.connectOffline, which has just done the connect
  /// and service discovery. Doing it there rather than here keeps all the
  /// flutter_blue_plus connection handling in one file.
  Future<void> attach({
    required BluetoothDevice device,
    required BluetoothCharacteristic live,
    BluetoothCharacteristic? cmd,
  }) async {
    await _detachSubscriptions();

    _device = device;
    _cmd = cmd;
    _wanted = true;
    _retry?.cancel();

    // Subscribe before anything else can await, so the first notification
    // the board sends is not the one that gets lost.
    _liveSub = live.onValueReceived.listen((List<int> raw) {
      final String line = utf8.decode(raw, allowMalformed: true).trim();
      if (line.isEmpty) return;
      final String? id = _idOf(line);
      if (id != null) deviceId = id;
      _lines.add(line);
    });
    device.cancelWhenDisconnected(_liveSub!);

    _connSub = device.connectionState.listen((BluetoothConnectionState st) {
      final bool up = st == BluetoothConnectionState.connected;
      if (connected.value != up) connected.value = up;
      if (!up) {
        debugPrint('BleLiveLink: link dropped');
        _scheduleReconnect();
      }
    });

    await live.setNotifyValue(true);
    connected.value = true;
    debugPrint('BleLiveLink: live on ${device.remoteId.str}');
  }

  /// Sends a control request. The app only sends `pump` now, which the
  /// firmware's CmdCallback takes as exactly `pump=1` / `pump=0`.
  Future<void> sendCommand(String key, bool value) async {
    final BluetoothCharacteristic? c = _cmd;
    if (c == null) {
      debugPrint('BleLiveLink: no command characteristic (old firmware?)');
      return;
    }
    final String payload = '$key=${value ? 1 : 0}';
    debugPrint('BleLiveLink -> $payload');
    await c
        .write(utf8.encode(payload), withoutResponse: false)
        .timeout(const Duration(seconds: 6));
  }

  Future<void> detach() async {
    _wanted = false;
    _retry?.cancel();
    _retry = null;
    await _detachSubscriptions();
    final BluetoothDevice? d = _device;
    _device = null;
    _cmd = null;
    connected.value = false;
    if (d == null) return;
    try {
      await d.disconnect();
    } catch (e) {
      debugPrint('BleLiveLink.detach: $e');
    }
  }

  Future<void> _detachSubscriptions() async {
    await _liveSub?.cancel();
    _liveSub = null;
    await _connSub?.cancel();
    _connSub = null;
  }

  String? _idOf(String line) {
    for (final String part in line.split(';')) {
      if (part.startsWith('i=')) {
        final String v = part.substring(2).trim();
        return v.isEmpty ? null : v;
      }
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
//  The TelemetrySource the screens see.
// ---------------------------------------------------------------------------

/// Live readings straight off the board over Bluetooth.
///
/// Same interface as FirebaseTelemetrySource, so main.dart swaps one for the
/// other and nothing else in the app changes.
class BleTelemetrySource implements TelemetrySource {
  /// How often a reading is kept for the Today's Data chart.
  ///
  /// The board pushes every 2 seconds, which would be 1,800 points an hour
  /// and a chart that is a solid block of ink. One point every 30 seconds
  /// draws a readable line and still fills visibly while someone watches.
  static const Duration _sampleEvery = Duration(seconds: 30);

  /// Enough for an hour at the rate above. Oldest fall off the front, so the
  /// list cannot grow without bound during a long demo.
  static const int _maxSamples = 120;

  DeviceTelemetry _latest = const DeviceTelemetry(deviceId: '');
  final List<TelemetrySample> _today = <TelemetrySample>[];
  DateTime? _lastKept;

  @override
  String get label => 'Bluetooth (offline - no internet needed)';

  @override
  Stream<DeviceTelemetry> watch(String deviceId) {
    StreamSubscription<String>? sub;
    late final StreamController<DeviceTelemetry> out;

    out = StreamController<DeviceTelemetry>(
      onListen: () {
        // A different board means the accumulated chart belongs to someone
        // else. Keeping it would draw one plant's history under another
        // plant's name, which is worse than an empty chart.
        if (_latest.deviceId != deviceId) {
          _latest = DeviceTelemetry(deviceId: deviceId);
          _today.clear();
          _lastKept = null;
        }

        // Emit at once. The contract on TelemetrySource.watch says the
        // current value arrives on listen, so a screen is never blank
        // waiting up to two seconds for the next notification.
        out.add(_latest);

        sub = BleLiveLink.instance.lines.listen(
          (String line) {
            final DeviceTelemetry? next = _parse(deviceId, line);
            if (next == null) return;
            _latest = next;
            if (!out.isClosed) out.add(next);
          },
          onError: (Object e) => debugPrint('BleTelemetrySource: $e'),
        );
      },
      onCancel: () async {
        await sub?.cancel();
        sub = null;
      },
    );

    return out.stream;
  }

  @override
  Future<void> setControl(String deviceId, String key, bool value) async {
    await BleLiveLink.instance.sendCommand(key, value);
  }

  /// `i=PG-E703;s=72.4;t=27.3;h=64.0;l=0;w=18.0;c=18;b=78;p=0;d=0;k=1`
  ///
  /// Returns null for a line it cannot make sense of rather than a telemetry
  /// full of zeroes - a garbled packet should leave the last good reading on
  /// screen, not replace a real 27C with a confident 0C.
  DeviceTelemetry? _parse(String deviceId, String line) {
    final Map<String, String> f = <String, String>{};
    for (final String part in line.split(';')) {
      final int eq = part.indexOf('=');
      if (eq > 0) {
        f[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
      }
    }
    // TRUNCATION GUARD.
    //
    // A BLE notification carries MTU-3 bytes. The app asks for an MTU of
    // 512 when it connects, but if that negotiation is refused the default
    // 23 leaves 20 bytes - enough for "i=PG-E703;s=72.4" and nothing else.
    // Parsing that half-packet would give a real moisture reading next to a
    // confident 0C and 0% humidity, which is worse than showing nothing.
    //
    // 'k' is the LAST field the firmware writes, so requiring it proves the
    // whole payload arrived. 's' is required too, so a status string or
    // some other board's chatter is rejected rather than parsed as zeroes.
    if (!f.containsKey('s') || !f.containsKey('k')) {
      debugPrint('BleTelemetrySource: dropped short packet (${line.length}B)');
      return null;
    }

    // Named `val`, not `num`: `num` is a built-in Dart type, and shadowing
    // a type name with a local function is legal and confusing in equal
    // measure.
    double val(String k, [double fallback = 0.0]) =>
        double.tryParse(f[k] ?? '') ?? fallback;
    bool flag(String k) => f[k] == '1';

    final PlantSensors sensors = PlantSensors(
      soilMoisture: val('s'),
      temperature: val('t'),
      humidity: val('h'),
      light: val('l'),
      soilRaw: val('r', -1),
    );

    final DateTime now = DateTime.now();

    // Thin the stream down to one point per _sampleEvery for the chart.
    final DateTime? kept = _lastKept;
    if (kept == null || now.difference(kept) >= _sampleEvery) {
      _lastKept = now;
      _today.add(TelemetrySample(at: now, sensors: sensors));
      if (_today.length > _maxSamples) _today.removeAt(0);
    }

    final bool tankOk = flag('k');
    final double battery = val('b');

    return DeviceTelemetry(
      deviceId: deviceId,
      updatedAt: now,
      loaded: true,
      sensors: sensors,
      water: WaterStatus(
        litres: val('w'),
        capacityLitres: val('c', 18.0),
        litresToday: 0.0,
        // The tank is a float switch, not a flow meter, so there is no
        // measured draw. 2 L/day matches what the cloud path reports, which
        // keeps the "estimated empty" figure consistent between the two
        // modes instead of changing when you switch.
        litresPerDay: tankOk ? 2.0 : 0.0,
      ),
      power: PowerStatus(
        batteryPercent: battery,
        batteryOk: battery >= 15,
      ),
      controls: DeviceControls(pump: flag('p')),
      today: List<TelemetrySample>.unmodifiable(_today),
    );
  }
}
