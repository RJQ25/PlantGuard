import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_live.dart';
import 'device_service.dart';

// ===========================================================================
//  Real pairing over Bluetooth LE.
//
//  THE CONTRACT WITH THE FIRMWARE
//  These five UUIDs must match plantguard_firmware.ino exactly. If pairing
//  silently finds nothing, a mismatch here is the first thing to check -
//  the scan filters on the service UUID, so one wrong digit means the board
//  advertises into the void.
//
//    service   7f2d1a00-...   advertised, and what the scan filters on
//    ssid      7f2d1a01-...   write   - home network name, UTF-8
//    password  7f2d1a02-...   write   - home network password, UTF-8
//    apply     7f2d1a03-...   write   - any byte means "try it now"
//    status    7f2d1a04-...   notify  - IDLE | CONNECTING | OK:<ip> | FAIL:<why>
//
//  WHY SSID AND PASSWORD ARE SEPARATE CHARACTERISTICS rather than one JSON
//  blob: a BLE write is capped by the negotiated MTU, and a long password
//  plus a long SSID in one payload is exactly the case that silently
//  truncates. Separate writes keep each one comfortably inside a single
//  packet even if the MTU request below is refused.
// ===========================================================================

class BleTransport implements DeviceTransport, OfflineCapable {
  BleTransport();

  static final Guid serviceUuid = Guid('7f2d1a00-5c3e-4b9a-9d21-0a6e5f3c81b4');
  static final Guid ssidUuid = Guid('7f2d1a01-5c3e-4b9a-9d21-0a6e5f3c81b4');
  static final Guid passUuid = Guid('7f2d1a02-5c3e-4b9a-9d21-0a6e5f3c81b4');
  static final Guid applyUuid = Guid('7f2d1a03-5c3e-4b9a-9d21-0a6e5f3c81b4');
  static final Guid statusUuid = Guid('7f2d1a04-5c3e-4b9a-9d21-0a6e5f3c81b4');

  /// Offline mode. live notifies a whole reading every ~2s; cmd takes
  /// "pump=1" / "pump=0". Added in the same firmware as these comments -
  /// a board without them is detected in connectOffline and reported, rather
  /// than connecting and then showing an empty dashboard forever.
  static final Guid liveUuid = Guid('7f2d1a05-5c3e-4b9a-9d21-0a6e5f3c81b4');
  static final Guid cmdUuid = Guid('7f2d1a06-5c3e-4b9a-9d21-0a6e5f3c81b4');

  /// How long to wait for the board to come back with a verdict after it has
  /// been handed credentials. Joining a Wi-Fi network, getting DHCP and
  /// reporting back takes well over the usual BLE round trip, so this is
  /// generous on purpose.
  // 45s was too short. The board's own join sequence - radio teardown,
  // association, DHCP - can run past 30s, and the 2s loop delay sits on top
  // of that. The app was giving up and disconnecting while the board was
  // still working, then reporting that as the board's failure.
  static const Duration _provisionTimeout = Duration(seconds: 120);

  /// Scan results, so connect() can find the real BluetoothDevice again from
  /// the plain id the UI hands back.
  final Map<String, BluetoothDevice> _seen = <String, BluetoothDevice>{};

  BluetoothDevice? _current;

  String? _writerUid;
  String? _cloudId;

  @override
  String? get pairedWriterUid => _writerUid;

  @override
  String? get pairedCloudId => _cloudId;

  @override
  String get label => 'Bluetooth LE';

  @override
  bool get needsWifiCredentials => true;

  // -----------------------------------------------------------------
  //  Scanning
  // -----------------------------------------------------------------

  @override
  Stream<DiscoveredDevice> scan({
    Duration timeout = const Duration(seconds: 12),
  }) async* {
    await _preflight();

    // Scanned UNFILTERED on purpose, then matched in _isPlantGuard below.
    //
    // A service-UUID filter is handled by the phone's Bluetooth stack and is
    // cheaper - but it only matches boards whose advertisement actually
    // carries the UUID, and a 31-byte advert does not always have room for a
    // 128-bit one. One truncated packet and the board is invisible with no
    // error anywhere. Matching here costs a little battery and always works.
    await FlutterBluePlus.startScan(timeout: timeout);

    try {
      // onScanResults re-emits the whole list on every change, so the same
      // board is yielded repeatedly with a fresh rssi. DeviceService dedupes
      // by id and updates signal strength, which is what makes the radar dot
      // drift toward the centre as you carry the phone closer.
      //
      // This loop has no natural end: the stream stays open. DeviceService
      // owns the stop timer and cancels the subscription, which runs the
      // finally below. Deliberate - one timeout in one place beats every
      // transport reimplementing it slightly differently.
      await for (final List<ScanResult> batch in FlutterBluePlus.onScanResults) {
        for (final ScanResult r in batch) {
          if (!_isPlantGuard(r)) {
            // Logged so a board that IS nearby but not matching shows up in
            // `flutter logs` instead of being silently skipped.
            final String n = r.advertisementData.advName;
            if (n.isNotEmpty) debugPrint('BLE saw: "$n" rssi ${r.rssi}');
            continue;
          }
          debugPrint('BLE MATCH: "${_nameOf(r)}" rssi ${r.rssi}');
          final String id = r.device.remoteId.str;
          _seen[id] = r.device;
          yield DiscoveredDevice(id: id, name: _nameOf(r), rssi: r.rssi);
        }
      }
    } finally {
      try {
        await FlutterBluePlus.stopScan();
      } catch (e) {
        debugPrint('BleTransport.stopScan: $e');
      }
    }
  }

  /// A board counts as ours if it advertises our service UUID OR its name
  /// looks like a PlantGuard. Either alone is fragile: the UUID can be
  /// dropped from a full advertising packet, and a name can be missing from
  /// the first packet before the scan response arrives.
  bool _isPlantGuard(ScanResult r) {
    if (r.advertisementData.serviceUuids.contains(serviceUuid)) return true;
    final String name =
        '${r.advertisementData.advName} ${r.device.platformName}'.toLowerCase();
    return name.contains('plantguard') || name.contains('pg-');
  }

  String _nameOf(ScanResult r) {
    final String advertised = r.advertisementData.advName.trim();
    if (advertised.isNotEmpty) return advertised;
    final String platform = r.device.platformName.trim();
    if (platform.isNotEmpty) return platform;
    // Last resort so the chip never reads as a blank row.
    final String id = r.device.remoteId.str;
    return 'PlantGuard ${id.substring(id.length - 4)}';
  }

  // -----------------------------------------------------------------
  //  Pairing and handover
  // -----------------------------------------------------------------

  @override
  Future<String?> connect(
    DiscoveredDevice device, {
    WifiCredentials? wifi,
  }) async {
    if (wifi == null || wifi.ssid.trim().isEmpty) {
      return 'Enter your Wi-Fi network before connecting.';
    }

    final BluetoothDevice? target = _seen[device.id];
    if (target == null) {
      return 'That device is no longer in range. Scan again.';
    }

    StreamSubscription<List<int>>? statusSub;
    StreamSubscription<BluetoothConnectionState>? connSub;

    try {
      // license is required by flutter_blue_plus 2.x. nonprofit covers
      // personal, educational and nonprofit use, which is what this is; a
      // for-profit release would need License.commercial.
      //
      // mtu: 512 matters more than it looks. The default BLE payload is 20
      // bytes, while an SSID can be 32 characters and a WPA password 63, so
      // at the default a long password is silently truncated and the board
      // fails to join with no useful error. connect() negotiates this for
      // us, which is why there is no separate requestMtu call.
      await target.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        mtu: 512,
      );
      _current = target;

      final List<BluetoothService> services = await target.discoverServices();
      final BluetoothService? svc = _findService(services, serviceUuid);
      if (svc == null) {
        await target.disconnect();
        return 'That device is not a PlantGuard board.';
      }

      final BluetoothCharacteristic? ssidC = _findChar(svc, ssidUuid);
      final BluetoothCharacteristic? passC = _findChar(svc, passUuid);
      final BluetoothCharacteristic? applyC = _findChar(svc, applyUuid);
      final BluetoothCharacteristic? statusC = _findChar(svc, statusUuid);

      if (ssidC == null || passC == null || statusC == null) {
        await target.disconnect();
        return 'This board is running older firmware. Please update it.';
      }

      // Subscribe BEFORE writing. The board can answer faster than the
      // subscription is set up, and a missed notification looks exactly like
      // a hang.
      final Completer<String> verdict = Completer<String>();
      statusSub = statusC.onValueReceived.listen((List<int> raw) {
        final String msg = utf8.decode(raw, allowMalformed: true).trim();
        debugPrint('BleTransport status: $msg');
        if (msg.startsWith('OK') || msg.startsWith('FAIL')) {
          if (!verdict.isCompleted) verdict.complete(msg);
        }
      });
      target.cancelWhenDisconnected(statusSub);

      // WATCH THE LINK ITSELF.
      //
      // Without this, a board that crashes and reboots during pairing looks
      // exactly like a board that is quietly working: the status
      // subscription gets cancelled on disconnect, the completer never
      // completes, and 45 seconds later this reports a plain timeout. Those
      // two cases have completely different causes - one is power or
      // stability on the board, the other is the network - and telling them
      // apart is the whole difference between fixing it and guessing.
      connSub = target.connectionState.listen((BluetoothConnectionState st) {
        if (st == BluetoothConnectionState.disconnected &&
            !verdict.isCompleted) {
          debugPrint('BLE link dropped mid-pairing (board restarted?)');
          verdict.complete('FAIL:disconnected');
        }
      });

      await statusC.setNotifyValue(true);

      // Each write is logged and individually bounded. A GATT write that
      // never completes otherwise just hangs here, and the only symptom is
      // the generic timeout 45 seconds later - which tells you nothing
      // about which of the three writes stalled.
      Future<void> step(
        String label,
        BluetoothCharacteristic c,
        List<int> bytes,
      ) async {
        debugPrint('BLE write -> $label (${bytes.length} bytes)');
        await c
            .write(bytes, withoutResponse: false)
            .timeout(const Duration(seconds: 10));
        debugPrint('BLE write OK  $label');
      }

      try {
        await step('ssid', ssidC, utf8.encode(wifi.ssid));
        await step('password', passC, utf8.encode(wifi.password));
        if (applyC != null) await step('apply', applyC, <int>[1]);
      } on TimeoutException {
        await _safeDisconnect(target);
        return 'The device stopped responding while being set up. Power it '
            'off and on, then pair again.';
      }

      final String result = await verdict.future.timeout(
        _provisionTimeout,
        onTimeout: () => 'FAIL:timeout',
      );

      debugPrint('BLE board replied: $result');
      if (result.startsWith('OK')) {
        // The firmware answers "OK:<ip>;uid=<uid>;dev=<id>" - everything the
        // app needs to claim the board, in the same round trip, because BLE
        // is shut down on the board shortly afterwards.
        _writerUid = _field(result, 'uid');
        _cloudId = _field(result, 'dev');
        return null;
      }
      await target.disconnect();
      // The board's raw answer is appended. My friendly translation has
      // been wrong more than once in this project; the device's own words
      // are the thing that is actually true.
      return '${_explainFailure(result)}\n\nDevice said: $result';
    } on FlutterBluePlusException catch (e) {
      debugPrint('BleTransport FBP error: ${e.code} ${e.description}');
      await _safeDisconnect(target);
      return _explainBleError(e);
    } on TimeoutException {
      await _safeDisconnect(target);
      return 'The board stopped responding. Move closer and try again.';
    } catch (e) {
      debugPrint('BleTransport.connect: $e');
      await _safeDisconnect(target);
      return 'Could not set up the device. Please try again.';
    } finally {
      await statusSub?.cancel();
      await connSub?.cancel();
    }
  }

  // -----------------------------------------------------------------
  //  Offline mode: connect, and KEEP the link as the data path
  // -----------------------------------------------------------------

  /// Unlike [connect], this does not hand the board a network and then step
  /// out of the way - the Bluetooth link IS the telemetry path, so it is
  /// deliberately left open and handed to BleLiveLink.
  @override
  Future<String?> connectOffline(DiscoveredDevice device) async {
    // Seen in this scan, or the board remembered from an earlier pairing:
    // connecting by its address works without scanning first, which is what
    // lets the dashboard offer Bluetooth when Wi-Fi drops.
    final BluetoothDevice target =
        _seen[device.id] ?? BluetoothDevice.fromId(device.id);

    StreamSubscription<String>? firstSub;

    try {
      await target.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        mtu: 512,
      );
      _current = target;

      // Offline mode's whole payload is ~60 bytes, and a notification
      // carries MTU-3. Logged because a refused MTU request shows up as
      // half-filled readings, and that symptom is impossible to guess at
      // without this number.
      debugPrint('Offline mode MTU: ${target.mtuNow}');

      final List<BluetoothService> services = await target.discoverServices();
      final BluetoothService? svc = _findService(services, serviceUuid);
      if (svc == null) {
        await _safeDisconnect(target);
        return 'That device is not a PlantGuard board.';
      }

      final BluetoothCharacteristic? liveC = _findChar(svc, liveUuid);
      final BluetoothCharacteristic? cmdC = _findChar(svc, cmdUuid);
      if (liveC == null) {
        await _safeDisconnect(target);
        return 'This board\'s firmware does not have offline mode yet. '
            'Re-upload the sketch, then try again.';
      }

      // WAIT FOR ONE REAL READING BEFORE CALLING THIS A SUCCESS.
      //
      // A GATT connection proves the radios found each other, nothing more.
      // Reporting success on the connection alone would show "Successfully
      // Connected" and then an empty dashboard, with no way to tell a board
      // that is not sending from an app that is not listening. One reading
      // proves the whole path, and carries the device id as a bonus.
      final Completer<String> first = Completer<String>();
      firstSub = BleLiveLink.instance.lines.listen((String line) {
        if (!first.isCompleted) first.complete(line);
      });

      await BleLiveLink.instance.attach(
        device: target,
        live: liveC,
        cmd: cmdC,
      );

      try {
        // The board's loop is a 2s delay plus sensing, so a reading can be
        // ~3s away even when everything is working. 12s leaves room for a
        // slow DHT read without waiting long enough to feel broken.
        await first.future.timeout(const Duration(seconds: 12));
      } on TimeoutException {
        await BleLiveLink.instance.detach();
        return 'Connected, but the board sent no readings. Check it is '
            'powered and its Serial monitor is printing "Soil avg".';
      }

      _cloudId = BleLiveLink.instance.deviceId ?? _idFromName(device.name);
      // Nothing signs in to Firebase in offline mode, so there is no writer
      // uid - which is what tells the connect screen to skip claiming the
      // device in the database.
      _writerUid = null;
      debugPrint('Offline mode live on $_cloudId');
      return null;
    } on FlutterBluePlusException catch (e) {
      debugPrint('connectOffline FBP error: ${e.code} ${e.description}');
      await _safeDisconnect(target);
      return _explainBleError(e);
    } on TimeoutException {
      await _safeDisconnect(target);
      return 'The board did not answer. Make sure it is powered on and '
          'close to your phone.';
    } catch (e) {
      debugPrint('BleTransport.connectOffline: $e');
      await _safeDisconnect(target);
      return 'Could not connect over Bluetooth. Please try again.';
    } finally {
      await firstSub?.cancel();
    }
  }

  /// "PlantGuard E703" -> "PG-E703", matching how the firmware builds its
  /// advertised name from its device id. Only a fallback: the id in the live
  /// payload is authoritative, because a renamed board would break this.
  String _idFromName(String name) {
    const String prefix = 'PlantGuard ';
    if (name.startsWith(prefix)) {
      final String suffix = name.substring(prefix.length).trim();
      if (suffix.isNotEmpty) return 'PG-$suffix';
    }
    return name;
  }

  /// Android shows its own system prompt here and the future completes
  /// when the user answers it. iOS has no API for this at all, which is
  /// why the result is checked rather than assumed - turnOn() returning
  /// without throwing does not by itself mean the radio came on.
  @override
  Future<bool> enableRadio() async {
    if (FlutterBluePlus.adapterStateNow == BluetoothAdapterState.on) {
      return true;
    }
    try {
      await FlutterBluePlus.turnOn();
    } catch (e) {
      debugPrint('BleTransport.enableRadio: $e');
    }
    // Re-read rather than trusting the call. The user can dismiss the
    // prompt, and the adapter takes a moment to come up even when they do.
    try {
      final BluetoothAdapterState st = await FlutterBluePlus.adapterState
          .where((BluetoothAdapterState s) => s != BluetoothAdapterState.unknown)
          .first
          .timeout(const Duration(seconds: 6));
      return st == BluetoothAdapterState.on;
    } on TimeoutException {
      return FlutterBluePlus.adapterStateNow == BluetoothAdapterState.on;
    }
  }

  @override
  Future<void> stopRadio() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (e) {
      debugPrint('BleTransport.stopRadio: $e');
    }
  }

  @override
  Future<void> disconnect() async {
    // Offline mode's link lives in BleLiveLink, which owns the notification
    // subscription. Disconnecting the device without telling it would leave
    // a subscription pointing at a dead characteristic.
    await BleLiveLink.instance.detach();
    await _safeDisconnect(_current);
    _current = null;
  }

  Future<void> _safeDisconnect(BluetoothDevice? d) async {
    if (d == null) return;
    try {
      await d.disconnect();
    } catch (e) {
      debugPrint('BleTransport.disconnect: $e');
    }
  }

  // -----------------------------------------------------------------
  //  Preflight: the three things that make a scan silently find nothing
  // -----------------------------------------------------------------

  Future<void> _preflight() async {
    if (!await FlutterBluePlus.isSupported) {
      throw const TransportUnavailable('This phone does not support Bluetooth LE.');
    }

    // No permission_handler here on purpose.
    //
    // flutter_blue_plus_android requests the Android 12+ runtime permissions
    // itself - its plugin calls ActivityCompat.requestPermissions through
    // ensurePermissions() before every scan and connect. Adding
    // permission_handler on top of that was redundant, and its Android
    // module does not build against this project's Gradle toolchain.
    //
    // The manifest entries still matter: without BLUETOOTH_SCAN declared,
    // a scan returns an EMPTY LIST rather than an error, which is the most
    // confusing way this can fail.

    // BUG THIS FIXES: adapterState.first often emits `unknown` on Android
    // before the platform has reported the real state. Taking the first
    // value therefore failed with "Turn Bluetooth on" on a phone whose
    // Bluetooth was already on - every scan refused before it started.
    //
    // Wait for a value that actually means something, and if nothing
    // definitive arrives, try the scan anyway rather than blocking the user.
    BluetoothAdapterState state = BluetoothAdapterState.on;
    try {
      state = await FlutterBluePlus.adapterState
          .where((BluetoothAdapterState s) =>
              s == BluetoothAdapterState.on ||
              s == BluetoothAdapterState.off ||
              s == BluetoothAdapterState.unauthorized)
          .first
          .timeout(const Duration(seconds: 4));
    } on TimeoutException {
      debugPrint('BleTransport: adapter state never settled - scanning anyway');
    }

    if (state == BluetoothAdapterState.unauthorized) {
      throw const TransportUnavailable(
        'PlantGuard needs Bluetooth permission. Enable it in Settings > Apps '
        '> PlantGuard > Permissions > Nearby devices.',
      );
    }
    if (state == BluetoothAdapterState.off) {
      throw const TransportUnavailable('Turn Bluetooth on, then scan again.');
    }
  }

  // -----------------------------------------------------------------
  //  Lookups and messages
  // -----------------------------------------------------------------

  // Written as loops rather than firstWhere(orElse: null), which does not
  // type-check against a non-nullable element, and without pulling in the
  // collection package for one helper.
  BluetoothService? _findService(List<BluetoothService> all, Guid id) {
    for (final BluetoothService s in all) {
      if (s.uuid == id) return s;
    }
    return null;
  }

  BluetoothCharacteristic? _findChar(BluetoothService svc, Guid id) {
    for (final BluetoothCharacteristic c in svc.characteristics) {
      if (c.uuid == id) return c;
    }
    return null;
  }

  /// Pulls "key=value" out of the semicolon-separated status message.
  /// Returns null rather than an empty string when absent, so older
  /// firmware that only sends `OK:<ip>` is detected rather than silently
  /// claiming a device with a blank uid.
  String? _field(String message, String key) {
    for (final String part in message.split(';')) {
      final int eq = part.indexOf('=');
      if (eq > 0 && part.substring(0, eq).trim() == key) {
        final String v = part.substring(eq + 1).trim();
        return v.isEmpty ? null : v;
      }
    }
    return null;
  }

  /// Turns the firmware's terse `FAIL:<reason>` into something a person can
  /// act on. The reasons come from plantguard_firmware.ino.
  String _explainFailure(String raw) {
    // "FAIL:<reason>;key=value;..." - the reason is between ':' and ';'.
    final String head = raw.split(';').first;
    final String reason = head.contains(':')
        ? head.substring(head.indexOf(':') + 1).trim().toLowerCase()
        : '';
    switch (reason) {
      case 'cloud': {
        // Wi-Fi joined fine; Firebase refused the board's sign-in.
        final String err = _field(raw, 'e') ?? '';
        if (err.contains('ADMIN_ONLY') ||
            err.contains('OPERATION_NOT_ALLOWED') ||
            err.contains('CONFIGURATION_NOT_FOUND')) {
          return 'Wi-Fi worked, but Firebase blocked the device. In the '
              'Firebase console open Authentication > Sign-in method and '
              'enable Anonymous.';
        }
        if (err.contains('API_KEY') || err.contains('API key')) {
          return 'Wi-Fi worked, but the Firebase API key in the firmware is '
              'wrong. Copy it again from Project settings.';
        }
        return 'Wi-Fi worked, but the device could not reach Firebase. '
            'Check that this network has internet, then try again.';
      }
      case 'auth':
      case 'wrong_password': {
        final String? n = _field(raw, 'n');
        return 'The router rejected the password'
            '${n == null ? '' : ' (the device received $n characters)'}. '
            'The board found the network, so the name is right - only the '
            'password did not match. Re-type it carefully: capitals, '
            'spaces and similar characters (0/O, 1/l/I) all count.';
      }
      case 'no_ap':
      case 'not_found': {
        final String ssid = _field(raw, 's') ?? 'that network';
        final String seen = _field(raw, 'seen') ?? '';
        final String list = seen.isEmpty || seen == 'none'
            ? 'It could not see ANY Wi-Fi network - check the board\'s antenna '
                'and power.'
            : 'Networks the board can see:\n  ${seen.split('|').join('\n  ')}';
        return 'The board could not find "$ssid".\n\n$list\n\nIf your '
            'network is not listed, it is probably 5 GHz only or hidden. Turn '
            'on the 2.4 GHz band on your router, or use a phone hotspot.';
      }
      case 'disconnected':
        // Not a network problem at all. The board stopped talking, which on
        // this hardware has meant a crash or a brownout every time we have
        // seen it - the serial log shows "Guru Meditation" or a POWERON
        // reset at the same moment.
        return 'The device restarted while being set up, so it never got '
            'your Wi-Fi. This is almost always power: add a large capacitor '
            'across its 5V and ground, and give the pump its own supply.';
      case 'timeout':
        // Deliberately does NOT say "move closer". That wording was a guess
        // and it sent us chasing a distance problem that did not exist.
        return 'The board stayed connected but never reported a result. '
            'Its Serial monitor prints the exact stage it stopped at.';
      default:
        return 'The board could not join that Wi-Fi network. Check the name '
            'and password, then try again.';
    }
  }

  String _explainBleError(FlutterBluePlusException e) {
    final String code = (e.description ?? '').toLowerCase();
    if (code.contains('timeout')) {
      return 'The board did not answer. Make sure it is powered on and close '
          'to your phone.';
    }
    if (code.contains('permission')) {
      return 'PlantGuard needs Bluetooth permission. Enable it in Settings.';
    }
    return 'Bluetooth error. Try turning Bluetooth off and on again.';
  }
}
