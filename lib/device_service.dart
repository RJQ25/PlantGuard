import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ===========================================================================
//  Talking to the PlantGuard hardware (ESP32-C5)
//
//  WHY THERE IS AN ABSTRACTION HERE INSTEAD OF DIRECT CALLS
//  There are three different ways a phone can reach an ESP32-C5, and they
//  produce completely different code:
//
//    1. SoftAP provisioning - the board brings up its own Wi-Fi network, the
//       phone joins it, sends your home SSID and password, the board reboots
//       onto your network.
//    2. BLE provisioning - same handover, but over Bluetooth LE, so the phone
//       never has to leave your Wi-Fi. Nicer, and the C5 has BLE.
//    3. Cloud pairing - the board is already online and the app just claims it
//       by ID. No local radio work at all.
//
//  The screens should not care which one you pick. So the UI talks to
//  DeviceService, DeviceService talks to a DeviceTransport, and swapping
//  transports later changes exactly one line in main.dart.
//
//  Right now the transport is MockTransport, so the whole flow is clickable
//  and demoable before any hardware exists.
// ===========================================================================

/// Where the pairing flow currently is.
enum DeviceState {
  /// Nothing happening. Radio may be off.
  idle,

  /// Looking for boards.
  scanning,

  /// Handshaking with one board.
  connecting,

  /// Paired and talking.
  connected,

  /// The last attempt failed; [DeviceSnapshot.error] says why.
  failed,
}

/// The home network the board should join, handed over during pairing.
///
/// Held in memory for the length of the handover only. It is never written to
/// SharedPreferences or Firestore: a stored Wi-Fi password is a far worse
/// thing to leak than a stored session token, and the board only needs it
/// once because it keeps its own copy in NVS afterwards.
@immutable
class WifiCredentials {
  const WifiCredentials({required this.ssid, required this.password});

  final String ssid;
  final String password;
}

/// How the user chose to set the board up.
///
/// The Wi-Fi sheet has two exits, not one, and `WifiCredentials?` could only
/// express "typed something" or "backed out" - not "deliberately skip Wi-Fi".
/// Returning this instead means the connect screen cannot confuse a
/// dismissed sheet with a request for offline mode, which would silently
/// pair over the wrong path.
@immutable
class PairingChoice {
  /// Hand the board a network so it can reach the cloud. Monitoring then
  /// works from anywhere.
  const PairingChoice.online(WifiCredentials credentials)
      : wifi = credentials,
        bluetoothOnly = false;

  /// Skip Wi-Fi completely and read the board over Bluetooth. Works with no
  /// router and no internet, within about 10 metres.
  const PairingChoice.skipWifi()
      : wifi = null,
        bluetoothOnly = true;

  final WifiCredentials? wifi;
  final bool bluetoothOnly;
}

/// A PlantGuard board the app can see but has not necessarily paired with.
@immutable
class DiscoveredDevice {
  const DiscoveredDevice({
    required this.id,
    required this.name,
    this.rssi = -60,
  });

  /// Stable per board. BLE address, or the SoftAP SSID suffix.
  final String id;

  /// What the user sees, e.g. "PlantGuard 101".
  final String name;

  /// Signal strength in dBm. Around -30 means it is on the desk next to you,
  /// -90 means it is barely in range.
  final int rssi;

  /// 0.0 = right next to the phone, 1.0 = edge of range.
  ///
  /// The radar uses this for how far from the centre to draw the dot, which
  /// is the whole reason rssi is carried around. Clamped so a very strong
  /// signal does not land exactly under the centre badge and a very weak one
  /// does not fall off the outer ring.
  double get nearness {
    const double strong = -40;
    const double weak = -90;
    final double t = (rssi - strong) / (weak - strong);
    return t.clamp(0.18, 0.92).toDouble();
  }

  @override
  bool operator ==(Object other) =>
      other is DiscoveredDevice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Everything the UI needs in one immutable value, so a screen can rebuild
/// from a single listener rather than juggling four booleans.
@immutable
class DeviceSnapshot {
  const DeviceSnapshot({
    this.state = DeviceState.idle,
    this.found = const <DiscoveredDevice>[],
    this.connected,
    this.error,
    this.radioOn = true,
    this.wifiMode = true,
  });

  final DeviceState state;
  final List<DiscoveredDevice> found;
  final DiscoveredDevice? connected;
  final String? error;

  /// The Bluetooth lever. Gates scanning - BLE is how pairing happens in
  /// both modes, so nothing can be found with this off.
  final bool radioOn;

  /// The Wi-Fi lever. Chooses what happens AFTER pairing, not whether the
  /// phone has Wi-Fi - an app cannot turn a modern Android phone's Wi-Fi on
  /// or off, and a lever pretending otherwise would be a lie.
  ///
  ///   on  - hand the board your network. It reaches Firebase, and you can
  ///         watch the plant from anywhere in the world.
  ///   off - offline mode. The board streams over Bluetooth only: no
  ///         router, no internet, about 10 metres.
  final bool wifiMode;

  bool get isBusy =>
      state == DeviceState.scanning || state == DeviceState.connecting;

  DeviceSnapshot copyWith({
    DeviceState? state,
    List<DiscoveredDevice>? found,
    DiscoveredDevice? connected,
    bool clearConnected = false,
    String? error,
    bool clearError = false,
    bool? radioOn,
    bool? wifiMode,
  }) {
    return DeviceSnapshot(
      state: state ?? this.state,
      found: found ?? this.found,
      connected: clearConnected ? null : (connected ?? this.connected),
      error: clearError ? null : (error ?? this.error),
      radioOn: radioOn ?? this.radioOn,
      wifiMode: wifiMode ?? this.wifiMode,
    );
  }
}

// ---------------------------------------------------------------------------
//  The seam. Implement this once for real hardware and nothing above changes.
// ---------------------------------------------------------------------------

/// Thrown by a transport for the conditions the user can fix themselves -
/// Bluetooth off, permission denied, no BLE radio. The message is written to
/// be shown verbatim, so it says what to do rather than what went wrong.
///
/// It lives here rather than in ble_transport.dart so that DeviceService can
/// recognise it without importing a specific transport, which would make the
/// dependency point the wrong way.
class TransportUnavailable implements Exception {
  const TransportUnavailable(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A transport that can also stay connected and stream readings itself,
/// instead of only handing the board off to Wi-Fi.
///
/// Kept separate from DeviceTransport on purpose. Not every transport can do
/// this - cloud pairing has nothing to stream over - and folding it into the
/// main interface would force every transport to implement a method it has
/// no answer for. A transport opts in by implementing this as well, and
/// DeviceService checks with `is OfflineCapable`.
abstract class OfflineCapable {
  /// Connects and leaves the link OPEN as the data path.
  /// Returns null on success, or a message to show the user.
  Future<String?> connectOffline(DiscoveredDevice device);
}

abstract class DeviceTransport {
  /// Shown in diagnostics so you can tell at a glance which one is wired in.
  String get label;

  /// Emits boards as they are found. Must close itself when [timeout] runs
  /// out so the UI can stop the radar without needing a separate cancel.
  Stream<DiscoveredDevice> scan({
    Duration timeout = const Duration(seconds: 12),
  });

  /// True when [connect] needs [WifiCredentials] to do anything useful.
  ///
  /// BLE and SoftAP provisioning both exist to hand the board a network it
  /// cannot otherwise reach. Cloud pairing does not, so the UI asks the
  /// transport rather than assuming.
  bool get needsWifiCredentials;

  /// Asks the OS to turn this transport's radio on.
  ///
  /// Returns true when the radio is on afterwards. A toggle in the UI that
  /// only sets an app-level flag while the phone's Bluetooth stays off is
  /// theatre: the user flips it, nothing is found, and nothing says why.
  /// Default is true for transports with no radio of their own to manage.
  Future<bool> enableRadio() async => true;

  /// Stops the radio immediately.
  ///
  /// Separate from cancelling the scan stream on purpose. Cancelling a
  /// subscription to an async* generator only completes once that generator
  /// unwinds, and one parked on a stream that never emits again never does -
  /// so anything that waits on the cancel can hang forever. This gives the
  /// transport a way to stop that returns straight away.
  Future<void> stopRadio() async {}

  /// Returns null on success, or a message to show the user.
  Future<String?> connect(DiscoveredDevice device, {WifiCredentials? wifi});

  /// After a successful pairing, the uid the BOARD authenticates as.
  ///
  /// The board signs in to Firebase anonymously and reports its uid back on
  /// the status characteristic. The app records it as that device's
  /// "writer", which is what the database rules check before letting the
  /// board publish. Null for transports that do not provision.
  String? get pairedWriterUid => null;

  /// The id the board publishes under, e.g. "PG-1A2B".
  ///
  /// Deliberately NOT the BLE address: that is a property of the radio, and
  /// the telemetry path has to survive BLE being switched off - which the
  /// firmware does a few minutes after pairing to free memory.
  String? get pairedCloudId => null;

  Future<void> disconnect();
}

/// Stands in for real hardware so the screens can be built and demoed first.
///
/// It deliberately imitates the annoying parts of the real thing: devices
/// appear after a delay rather than instantly, and connecting takes long
/// enough that the progress dialog is actually visible. If the UI feels good
/// against this, it will feel good against a real board.
class MockTransport implements DeviceTransport {
  MockTransport({this.failFirstAttempt = false});

  /// Flip to true to exercise the failure path without unplugging anything.
  final bool failFirstAttempt;

  bool _hasFailedOnce = false;

  @override
  String get label => 'Mock (no hardware)';

  @override
  bool get needsWifiCredentials => false;

  // `implements` means every member must be supplied here, even the ones
  // the interface gives a default body - that default is only inherited by
  // a class that `extends`. The mock provisions nothing, so both are null.
  @override
  Future<void> stopRadio() async {}

  @override
  Future<bool> enableRadio() async => true;

  @override
  String? get pairedWriterUid => null;

  @override
  String? get pairedCloudId => null;

  @override
  Stream<DiscoveredDevice> scan({Duration timeout = const Duration(seconds: 12)}) async* {
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    yield const DiscoveredDevice(
      id: 'PG-101',
      name: 'PlantGuard 101',
      rssi: -48,
    );

    await Future<void>.delayed(const Duration(milliseconds: 2400));
    yield const DiscoveredDevice(
      id: 'PG-207',
      name: 'PlantGuard 207',
      rssi: -74,
    );
  }

  @override
  Future<String?> connect(
    DiscoveredDevice device, {
    WifiCredentials? wifi,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    if (failFirstAttempt && !_hasFailedOnce) {
      _hasFailedOnce = true;
      return 'Could not reach ${device.name}. Move closer and try again.';
    }
    return null;
  }

  @override
  Future<void> disconnect() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}

// ---------------------------------------------------------------------------
//  The service the screens actually use.
// ---------------------------------------------------------------------------

class DeviceService {
  DeviceService._();
  static final DeviceService instance = DeviceService._();

  /// Swap this for a real implementation when the hardware is ready.
  DeviceTransport transport = MockTransport();

  /// Single source of truth for the connect screen. A ValueNotifier rather
  /// than a state-management package, to match how AppSound is wired - one
  /// fewer dependency for a project this size.
  final ValueNotifier<DeviceSnapshot> snapshot =
      ValueNotifier<DeviceSnapshot>(const DeviceSnapshot());

  static const String _kLastId = 'pg_last_device_id';
  static const String _kLastName = 'pg_last_device_name';
  static const String _kCloudId = 'pg_cloud_device_id';

  /// The id telemetry is read from. Survives restarts so the dashboard has
  /// something to listen to before anything is paired again.
  String? cloudDeviceId;

  /// True when the board is being read over Bluetooth rather than the cloud.
  ///
  /// The screens do not branch on this - they read whatever TelemetrySource
  /// is installed. It is here so the connect screen can skip claiming the
  /// device in Firebase (there is nothing to claim; the board never signs
  /// in) and so disconnecting tears down the right thing.
  bool offlineMode = false;

  StreamSubscription<DiscoveredDevice>? _scanSub;
  Timer? _scanTimer;

  DeviceSnapshot get value => snapshot.value;

  void _set(DeviceSnapshot s) => snapshot.value = s;

  /// Restores the chip at the bottom of the connect screen ("PlantGuard 101")
  /// after an app restart. It shows the last board as remembered, NOT as
  /// live-connected - the radio has to prove that again.
  Future<void> loadLastDevice() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      cloudDeviceId = prefs.getString(_kCloudId);
      final String? id = prefs.getString(_kLastId);
      final String? name = prefs.getString(_kLastName);
      if (id == null || name == null) return;
      _set(value.copyWith(
        connected: DiscoveredDevice(id: id, name: name),
        state: DeviceState.idle,
      ));
    } catch (e) {
      debugPrint('DeviceService.loadLastDevice: $e');
    }
  }

  Future<void> _remember(DiscoveredDevice d) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kLastId, d.id);
      await prefs.setString(_kLastName, d.name);
    } catch (e) {
      debugPrint('DeviceService._remember: $e');
    }
  }

  Future<void> _forget() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kLastId);
      await prefs.remove(_kLastName);
    } catch (e) {
      debugPrint('DeviceService._forget: $e');
    }
  }

  /// Asks the phone to turn Bluetooth on, for the lever on the connect
  /// screen. Returns false if it is still off afterwards - the user
  /// declined Android's prompt, or the phone refused.
  Future<bool> enableRadio() async {
    try {
      return await transport.enableRadio();
    } catch (e) {
      debugPrint('DeviceService.enableRadio: $e');
      return false;
    }
  }

  /// The Wi-Fi lever. Picks what pairing does, so it can be flipped freely
  /// before connecting and changes nothing that is already running.
  void setWifiMode(bool on) => _set(value.copyWith(wifiMode: on));

  /// The radio switch. Turning it off stops any scan in flight, because
  /// leaving a radar spinning over a disabled radio is a lie.
  void setRadio(bool on) {
    if (!on) {
      stopScan();
      _set(value.copyWith(
        radioOn: false,
        state: DeviceState.idle,
        found: const <DiscoveredDevice>[],
      ));
    } else {
      _set(value.copyWith(radioOn: true));
    }
  }

  Future<void> startScan({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (!value.radioOn) return;
    await stopScan();

    _set(value.copyWith(
      state: DeviceState.scanning,
      found: const <DiscoveredDevice>[],
      clearError: true,
    ));

    // The timeout lives here rather than inside each transport so that every
    // transport gets the same behaviour for free, including ones that forget.
    _scanTimer = Timer(timeout, stopScan);

    _scanSub = transport.scan(timeout: timeout).listen(
      (DiscoveredDevice d) {
        final List<DiscoveredDevice> next =
            List<DiscoveredDevice>.from(value.found);
        final int at = next.indexWhere((DiscoveredDevice e) => e.id == d.id);
        if (at >= 0) {
          next[at] = d; // refresh signal strength
        } else {
          next.add(d);
        }
        _set(value.copyWith(found: next));
      },
      onError: (Object e) {
        debugPrint('DeviceService scan error: $e');
        // Turning the radio off makes the scan stream throw on its way out.
        // Reporting that as a failure put an error dialog on screen every
        // time the user flipped the switch off.
        if (_stoppingOnPurpose || !value.radioOn) return;
        // A transport that knows exactly what is wrong gets to say so;
        // anything else falls back to the generic advice.
        _set(value.copyWith(
          state: DeviceState.failed,
          error: e is TransportUnavailable
              ? e.message
              : 'Scan failed. Check that Bluetooth is on and try again.',
        ));
      },
      onDone: () {
        if (value.state == DeviceState.scanning) {
          _set(value.copyWith(state: DeviceState.idle));
        }
      },
      cancelOnError: true,
    );
  }

  /// Set when the user stops a scan or switches the radio off, so the error
  /// the transport raises on the way down is not reported as a failure.
  bool _stoppingOnPurpose = false;

  Future<void> stopScan() async {
    _stoppingOnPurpose = true;
    _scanTimer?.cancel();
    _scanTimer = null;

    // State goes idle FIRST. This used to come after `await cancel()`, and
    // that await can never complete when the generator is parked on a stream
    // with nothing left to emit - so the screen stayed stuck on "Stop
    // scanning" with the radar spinning and the button doing nothing.
    if (value.state == DeviceState.scanning) {
      _set(value.copyWith(state: DeviceState.idle));
    }

    // Tell the radio directly rather than waiting for the generator to
    // notice it has been cancelled.
    try {
      await transport.stopRadio();
    } catch (e) {
      debugPrint('DeviceService.stopRadio: $e');
    }

    final StreamSubscription<DiscoveredDevice>? sub = _scanSub;
    _scanSub = null;
    // Deliberately NOT awaited - see stopRadio's note. If it never
    // completes, nothing upstream is left waiting on it.
    sub?.cancel();

    _stoppingOnPurpose = false;
  }

  /// True when the UI must collect a Wi-Fi SSID and password first.
  bool get needsWifiCredentials => transport.needsWifiCredentials;

  /// Returns null on success, or a message to show.
  Future<String?> connect(
    DiscoveredDevice device, {
    WifiCredentials? wifi,
  }) async {
    await stopScan();
    _set(value.copyWith(state: DeviceState.connecting, clearError: true));

    String? error;
    try {
      error = await transport.connect(device, wifi: wifi);
    } catch (e) {
      debugPrint('DeviceService.connect: $e');
      error = 'Could not connect. Please try again.';
    }

    if (error != null) {
      _set(value.copyWith(state: DeviceState.failed, error: error));
      return error;
    }

    await _remember(device);

    // Keep whatever the board told us about itself during the handshake.
    offlineMode = false;
    await _rememberCloudId(transport.pairedCloudId);

    _set(value.copyWith(state: DeviceState.connected, connected: device));
    return null;
  }

  /// Connects over Bluetooth and keeps the link open as the data path.
  ///
  /// No Wi-Fi, no router, no internet. Mirrors [connect] exactly - same
  /// states, same remembering - so the connect screen treats the two the
  /// same way and only the branch that chooses between them differs.
  Future<String?> connectOffline(DiscoveredDevice device) async {
    final DeviceTransport t = transport;
    if (t is! OfflineCapable) {
      return 'This connection type cannot run without Wi-Fi.';
    }

    // A CAST, NOT A PROMOTION.
    //
    // The `is!` check above does not narrow `t`. Dart only promotes a
    // variable to a SUBTYPE of its declared type, and OfflineCapable is not
    // a subtype of DeviceTransport - they are two unrelated interfaces that
    // BleTransport happens to implement both of. Dart has no intersection
    // types, so there is nothing for `t` to be promoted to and it stays a
    // plain DeviceTransport, which has no connectOffline.
    //
    // The check makes the cast safe; it is not redundant with it. Without
    // the check this would be a runtime crash on a transport that cannot do
    // offline mode, instead of a message the user can read.
    final OfflineCapable link = t as OfflineCapable;

    await stopScan();
    _set(value.copyWith(state: DeviceState.connecting, clearError: true));

    String? error;
    try {
      error = await link.connectOffline(device);
    } catch (e) {
      debugPrint('DeviceService.connectOffline: $e');
      error = 'Could not connect over Bluetooth. Please try again.';
    }

    if (error != null) {
      offlineMode = false;
      _set(value.copyWith(state: DeviceState.failed, error: error));
      return error;
    }

    offlineMode = true;
    await _remember(device);
    await _rememberCloudId(transport.pairedCloudId);
    _set(value.copyWith(state: DeviceState.connected, connected: device));
    return null;
  }

  Future<void> _rememberCloudId(String? cloud) async {
    if (cloud == null || cloud.isEmpty) return;
    cloudDeviceId = cloud;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kCloudId, cloud);
    } catch (e) {
      debugPrint('DeviceService: could not save cloud id - $e');
    }
  }

  Future<void> disconnect() async {
    offlineMode = false;
    try {
      await transport.disconnect();
    } catch (e) {
      debugPrint('DeviceService.disconnect: $e');
    }
    await _forget();
    _set(value.copyWith(state: DeviceState.idle, clearConnected: true));
  }

  /// Deterministic angle per device, so a given board always sits in the same
  /// spot on the radar instead of jumping around on every rebuild.
  static double angleFor(String id) {
    final int h = id.hashCode & 0x7fffffff;
    return (h % 360) * pi / 180.0;
  }
}
