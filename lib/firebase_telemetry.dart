import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import 'telemetry_service.dart';

// ===========================================================================
//  Realtime Database implementation of TelemetrySource.
//
//  Reads /devices/{deviceId} and turns whatever the board published into the
//  model the screens bind to. Everything coming out of RTDB is dynamic and
//  may be missing, the wrong type, or written by firmware you changed last
//  week - so every field goes through a tolerant parser rather than a cast.
//  A malformed reading should show as a zero, never as a crashed screen the
//  user cannot get past while standing in a greenhouse.
// ===========================================================================

/// Where this project's Realtime Database actually lives.
///
/// It is in asia-southeast1, NOT the project's default region, and
/// FirebaseDatabase.instance only ever resolves the default one. Pointing at
/// the wrong database produces no data AND no error - the listener simply
/// never fires - so this is a constant rather than something each call site
/// remembers to pass. Change it in one place if the database ever moves.
const String kDatabaseUrl =
    'https://plantguard-27d5f-default-rtdb.asia-southeast1.firebasedatabase.app';

class FirebaseTelemetrySource implements TelemetrySource {
  FirebaseTelemetrySource({this.databaseUrl = kDatabaseUrl});

  /// Only needed when the database is NOT in the project's default region.
  /// Firebase creates Realtime Database instances region by region, and a
  /// europe-west1 or asia-southeast1 database will not be found by
  /// FirebaseDatabase.instance - it silently listens to a database that does
  /// not exist and you get no data and no error. If that happens, copy the
  /// URL from the console (it looks like
  /// https://plantguard-27d5f-default-rtdb.asia-southeast1.firebasedatabase.app)
  /// and pass it here.
  final String databaseUrl;

  FirebaseDatabase get _db => FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: databaseUrl,
      );

  @override
  String get label => 'Realtime Database';

  /// How many history points the chart ever needs. Bounded on purpose - see
  /// the note in watch().
  static const int kHistoryPoints = 48;

  @override
  Stream<DeviceTelemetry> watch(String deviceId) {
    final DatabaseReference root = _db.ref('devices/$deviceId');

    // THREE listeners, not one on the parent node.
    //
    // This looks like extra work and is the single most important decision
    // in this file. An onValue listener on /devices/{id} re-sends the WHOLE
    // subtree every time any descendant changes - so with a board writing
    // every 10 seconds and a history node holding thousands of samples, the
    // phone would re-download the entire history several times a minute.
    // That is how a free tier gets burned through in a week, and it makes
    // the app slower the longer it has been running.
    //
    // Listening to state/ and commands/ separately keeps each payload a
    // handful of bytes, and limitToLast caps history at what the chart can
    // actually draw no matter how much the board has stored.
    final StreamController<DeviceTelemetry> out =
        StreamController<DeviceTelemetry>();
    final List<StreamSubscription<DatabaseEvent>> subs =
        <StreamSubscription<DatabaseEvent>>[];

    DeviceTelemetry current = DeviceTelemetry(deviceId: deviceId);

    out.onListen = () {
      subs.add(root.child('state').onValue.listen(
        (DatabaseEvent e) {
          current = _applyState(current, e.snapshot.value);
          if (!out.isClosed) out.add(current);
        },
        onError: out.addError,
      ));

      subs.add(root.child('commands').onValue.listen(
        (DatabaseEvent e) {
          current = current.copyWith(controls: _controls(e.snapshot.value));
          if (!out.isClosed) out.add(current);
        },
        onError: out.addError,
      ));

      subs.add(root
          .child('history')
          .orderByKey()
          .limitToLast(kHistoryPoints)
          .onValue
          .listen(
        (DatabaseEvent e) {
          current = current.copyWith(today: _history(e.snapshot.value));
          if (!out.isClosed) out.add(current);
        },
        onError: out.addError,
      ));
    };

    out.onCancel = () async {
      for (final StreamSubscription<DatabaseEvent> s in subs) {
        await s.cancel();
      }
      subs.clear();
      await out.close();
    };

    return out.stream;
  }

  @override
  Future<void> setControl(String deviceId, String key, bool value) {
    // Written under commands/ and never under state/. The board owns state,
    // the app owns commands, so the two never contend for a key and the
    // rules can grant each side exactly one subtree.
    return _db.ref('devices/$deviceId/commands/$key').set(value);
  }

  /// Records who owns a board and who is allowed to publish for it.
  ///
  /// Called once, right after BLE pairing succeeds, while the user is signed
  /// in. [writerUid] is the uid the board itself authenticates as - the
  /// firmware signs in anonymously on first boot and reports that uid back
  /// over the BLE status characteristic.
  Future<void> claimDevice({
    required String deviceId,
    required String writerUid,
  }) async {
    final User? me = FirebaseAuth.instance.currentUser;
    if (me == null) throw StateError('Must be signed in to claim a device.');

    await _db.ref('devices/$deviceId').update(<String, Object?>{
      'owner': me.uid,
      'writer': writerUid,
      'claimedAt': ServerValue.timestamp,
    });

    // Lets the app find this user's boards on a fresh install without
    // scanning the whole /devices tree, which the rules forbid anyway.
    await _db.ref('users/${me.uid}/devices/$deviceId').set(true);
  }

  /// The owner's name, photo and plant for the web dashboard, kept at
  /// devices/<id>/profile so the website updates when they change.
  Future<void> writeProfile(String deviceId, Map<String, Object?> profile) =>
      _db.ref('devices/$deviceId/profile').set(<String, Object?>{
        ...profile,
        'updatedAt': ServerValue.timestamp,
      });

  /// Approves a web dashboard session (the QR code shown on the website).
  ///
  /// The website signs in anonymously and shows its own uid as a QR code.
  /// Writing it here tells the database "this browser may see this account's
  /// board" - the website is listening on this node and opens the dashboard
  /// the moment it appears. See docs/WEB_LINK.md for the web side.
  Future<void> linkWebSession({
    required String webUid,
    required String deviceId,
    String? name,
    Map<String, Object?>? plant,
  }) async {
    final User? me = FirebaseAuth.instance.currentUser;
    if (me == null) throw StateError('Must be signed in to link the web.');
    await _db.ref('webLinks/$webUid').set(<String, Object?>{
      'owner': me.uid,
      'deviceId': deviceId,
      'email': me.email,
      'name': name,
      'plant': plant,
      'linkedAt': ServerValue.timestamp,
    });
  }

  /// The device ids this account owns.
  Future<List<String>> myDeviceIds() async {
    final User? me = FirebaseAuth.instance.currentUser;
    if (me == null) return <String>[];
    final DataSnapshot snap = await _db.ref('users/${me.uid}/devices').get();
    return _asMap(snap.value).keys.toList();
  }

  // -----------------------------------------------------------------
  //  Parsing
  // -----------------------------------------------------------------

  DeviceTelemetry _applyState(DeviceTelemetry current, Object? raw) {
    final Map<String, Object?> state = _asMap(raw);
    if (state.isEmpty) return current;

    final Map<String, Object?> sensors = _asMap(state['sensors']);
    final Map<String, Object?> water = _asMap(state['water']);
    // The firmware still files the battery under its old `solar` key. The
    // panel numbers next to it are fixed placeholders and are ignored.
    final Map<String, Object?> power = _asMap(state['solar']);

    return current.copyWith(
      loaded: true,
      updatedAt: _time(state['updatedAt']),
      sensors: PlantSensors(
        soilMoisture: _num(sensors['moisture']),
        temperature: _num(sensors['temperature']),
        humidity: _num(sensors['humidity']),
        light: _num(sensors['light']),
        soilRaw: sensors.containsKey('soilRaw') ? _num(sensors['soilRaw']) : -1,
      ),
      water: WaterStatus(
        litres: _num(water['litres']),
        capacityLitres: _num(water['capacity']),
        litresToday: _num(water['today']),
        litresPerDay: _num(water['perDay']),
      ),
      power: PowerStatus(
        batteryPercent: _num(power['battery']),
        batteryOk: _bool(power['batteryOk'], true),
      ),
    );
  }

  DeviceControls _controls(Object? raw) {
    final Map<String, Object?> c = _asMap(raw);
    return DeviceControls(
      pump: _bool(c['pump']),
    );
  }

  List<TelemetrySample> _history(Object? raw) {
    final Map<String, Object?> all = _asMap(raw);
    final DateTime cutoff = DateTime.now().subtract(const Duration(hours: 24));

    final List<TelemetrySample> out = <TelemetrySample>[];
    for (final Object? entry in all.values) {
      final Map<String, Object?> m = _asMap(entry);
      final DateTime? at = _time(m['t']);
      if (at == null || at.isBefore(cutoff)) continue;
      out.add(TelemetrySample(
        at: at,
        sensors: PlantSensors(
          soilMoisture: _num(m['moisture']),
          temperature: _num(m['temperature']),
          humidity: _num(m['humidity']),
          light: _num(m['light']),
        ),
      ));
    }

    // RTDB push keys sort chronologically, but only if nothing was ever
    // written with a manual key - so the sort is done explicitly rather
    // than trusted.
    out.sort((TelemetrySample a, TelemetrySample b) => a.at.compareTo(b.at));
    return out;
  }

  // -- tolerant readers ---------------------------------------------

  Map<String, Object?> _asMap(Object? v) {
    if (v is Map) {
      return v.map<String, Object?>(
        (Object? k, Object? val) => MapEntry<String, Object?>('$k', val),
      );
    }
    return <String, Object?>{};
  }

  double _num(Object? v, [double fallback = 0]) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? fallback;
    return fallback;
  }

  bool _bool(Object? v, [bool fallback = false]) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v == 'true' || v == '1';
    return fallback;
  }

  /// Handles both conventions, because the two sides naturally disagree:
  /// ServerValue.timestamp gives MILLISECONDS, while a plain time(nullptr)
  /// on the ESP32 gives SECONDS. Interpreting one as the other puts every
  /// reading in 1970 or in the year 57000, and the chart silently empties.
  DateTime? _time(Object? v) {
    if (v is! num) return null;
    final double raw = v.toDouble();
    if (raw <= 0) return null;
    final int ms = raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
    final DateTime t = DateTime.fromMillisecondsSinceEpoch(ms);
    if (t.year < 2020 || t.year > 2100) {
      debugPrint('FirebaseTelemetry: implausible timestamp $v - ignoring');
      return null;
    }
    return t;
  }
}
