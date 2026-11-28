import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plant_profile.dart';
import 'telemetry_service.dart';

// ===========================================================================
//  What happened, and when - the Figma's notification list.
//
//  The board only reports its state. Events ("watering started", "tank ran
//  low") are worked out here by comparing each reading with the one before,
//  and kept on the phone so the list survives closing the app. They are
//  only recorded while the app is running: telling you about something the
//  board did while the app was closed would need a cloud function, which
//  this project deliberately does without.
// ===========================================================================

enum ActivityKind {
  wateringStarted,
  wateringComplete,
  wateringFailed,
  thirsty,
  waterLow,
  waterRefilled,
  batteryLow,
  deviceOnline,
  deviceOffline,
  scheduleUpdated,
  photoAdded,
}

@immutable
class ActivityEvent {
  const ActivityEvent({
    required this.kind,
    required this.title,
    required this.body,
    required this.at,
  });

  final ActivityKind kind;
  final String title;
  final String body;
  final DateTime at;

  Map<String, Object> toJson() => <String, Object>{
        'k': kind.name,
        't': title,
        'b': body,
        'a': at.millisecondsSinceEpoch,
      };

  static ActivityEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? k = raw['k'];
    final Object? a = raw['a'];
    if (k is! String || a is! int) return null;
    ActivityKind? kind;
    for (final ActivityKind v in ActivityKind.values) {
      if (v.name == k) kind = v;
    }
    if (kind == null) return null;
    return ActivityEvent(
      kind: kind,
      title: (raw['t'] as String?) ?? '',
      body: (raw['b'] as String?) ?? '',
      at: DateTime.fromMillisecondsSinceEpoch(a),
    );
  }

  /// Icon and colour per kind. The words carry the meaning too, so colour
  /// is never the only signal.
  IconData get icon {
    switch (kind) {
      case ActivityKind.wateringStarted:
        return Icons.water_drop_rounded;
      case ActivityKind.wateringComplete:
        return Icons.eco_rounded;
      case ActivityKind.wateringFailed:
        return Icons.warning_amber_rounded;
      case ActivityKind.thirsty:
        return Icons.grass_rounded;
      case ActivityKind.waterLow:
        return Icons.opacity_rounded;
      case ActivityKind.waterRefilled:
        return Icons.water_rounded;
      case ActivityKind.batteryLow:
        return Icons.battery_alert_rounded;
      case ActivityKind.deviceOnline:
        return Icons.link_rounded;
      case ActivityKind.deviceOffline:
        return Icons.link_off_rounded;
      case ActivityKind.scheduleUpdated:
        return Icons.event_available_rounded;
      case ActivityKind.photoAdded:
        return Icons.photo_camera_rounded;
    }
  }

  Color get tint {
    switch (kind) {
      case ActivityKind.wateringFailed:
      case ActivityKind.deviceOffline:
        return const Color(0xFFE05B4B);
      case ActivityKind.thirsty:
      case ActivityKind.waterLow:
      case ActivityKind.batteryLow:
        return const Color(0xFFE0A030);
      case ActivityKind.wateringStarted:
      case ActivityKind.waterRefilled:
        return const Color(0xFF3987E5);
      case ActivityKind.wateringComplete:
      case ActivityKind.deviceOnline:
      case ActivityKind.scheduleUpdated:
      case ActivityKind.photoAdded:
        return const Color(0xFF7CB342);
    }
  }
}

class ActivityLog {
  ActivityLog._();
  static final ActivityLog instance = ActivityLog._();

  static const String _kEvents = 'pg_activity_events';
  static const String _kSeen = 'pg_activity_seen';
  static const int _max = 120;

  /// Newest first.
  final ValueNotifier<List<ActivityEvent>> events =
      ValueNotifier<List<ActivityEvent>>(const <ActivityEvent>[]);

  /// Events newer than the last time the notifications screen was opened.
  final ValueNotifier<int> unread = ValueNotifier<int>(0);

  DateTime _seen = DateTime.fromMillisecondsSinceEpoch(0);
  bool _loaded = false;
  bool _watching = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      _seen = DateTime.fromMillisecondsSinceEpoch(p.getInt(_kSeen) ?? 0);
      final String? raw = p.getString(_kEvents);
      if (raw != null && raw.isNotEmpty) {
        final Object? list = jsonDecode(raw);
        if (list is List) {
          final List<ActivityEvent> out = <ActivityEvent>[];
          for (final Object? e in list) {
            final ActivityEvent? ev = ActivityEvent.fromJson(e);
            if (ev != null) out.add(ev);
          }
          // Anything recorded before load finished stays on top.
          events.value = <ActivityEvent>[...events.value, ...out];
        }
      }
      _recount();
    } catch (e) {
      debugPrint('ActivityLog.load: $e');
    }
  }

  Future<void> add(ActivityKind kind, String title, String body) async {
    final DateTime now = DateTime.now();
    // The same thing twice within two minutes is one event, not two - a
    // reading flickering across a threshold should not spam the list.
    for (final ActivityEvent e in events.value) {
      if (now.difference(e.at) > const Duration(minutes: 2)) break;
      if (e.kind == kind) return;
    }
    final List<ActivityEvent> next = <ActivityEvent>[
      ActivityEvent(kind: kind, title: title, body: body, at: now),
      ...events.value,
    ];
    if (next.length > _max) next.removeRange(_max, next.length);
    events.value = next;
    _recount();
    await _persist();
  }

  Future<void> clear() async {
    events.value = const <ActivityEvent>[];
    _recount();
    await _persist();
  }

  Future<void> markSeen() async {
    _seen = DateTime.now();
    _recount();
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setInt(_kSeen, _seen.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('ActivityLog.markSeen: $e');
    }
  }

  void _recount() {
    int n = 0;
    for (final ActivityEvent e in events.value) {
      if (e.at.isAfter(_seen)) n++;
    }
    unread.value = n;
  }

  Future<void> _persist() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setString(
        _kEvents,
        jsonEncode(events.value.map((ActivityEvent e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('ActivityLog.persist: $e');
    }
  }

  // -----------------------------------------------------------------
  //  Watching the readings
  // -----------------------------------------------------------------

  bool _primed = false;
  bool _wasOnline = false;
  bool _wasPump = false;
  bool _wasLow = false;
  bool _wasBatteryLow = false;
  bool _thirstyArmed = true;

  /// Starts turning readings into events. Safe to call more than once.
  void watch() {
    if (_watching) return;
    _watching = true;
    final TelemetryService tel = TelemetryService.instance;
    tel.telemetry.addListener(_check);
    // The clock ticks even when no readings arrive, which is the only way
    // to notice the board going quiet.
    tel.clock.addListener(_check);
  }

  void _check() {
    final DeviceTelemetry t = TelemetryService.instance.telemetry.value;
    if (!t.loaded) return;
    final PlantSpecies s = PlantProfileStore.instance.profile.value.species;
    final bool online = t.online;
    final bool pump = t.controls.pump;
    final bool low = t.water.isLow;
    final bool batteryLow = !t.power.batteryOk;
    final double soil = t.sensors.soilMoisture;

    // The first reading after launch sets the baseline. A tank that was
    // already low is not news, and announcing it on every launch would
    // bury the events that are.
    if (!_primed) {
      _primed = true;
      _wasOnline = online;
      _wasPump = pump;
      _wasLow = low;
      _wasBatteryLow = batteryLow;
      _thirstyArmed = soil >= s.moistureLow;
      return;
    }

    if (online != _wasOnline) {
      unawaited(online
          ? add(ActivityKind.deviceOnline, 'Device Connected',
              'PlantGuard is reporting again.')
          : add(ActivityKind.deviceOffline, 'Device Offline',
              'No readings from PlantGuard for a few minutes. Check that it '
                  'has power and is in range.'));
      _wasOnline = online;
    }
    if (!online) return;

    if (pump != _wasPump) {
      unawaited(pump
          ? add(ActivityKind.wateringStarted, 'Watering Started',
              'PlantGuard is watering your plant now.')
          : add(ActivityKind.wateringComplete, 'Watering Complete',
              'Your plant has been watered.'));
      _wasPump = pump;
    }

    if (low != _wasLow) {
      unawaited(low
          ? add(ActivityKind.waterLow, 'Low Water Supply',
              'The water tank is running low. Refill it so the pump can '
                  'keep working.')
          : add(ActivityKind.waterRefilled, 'Tank Refilled',
              'The water tank is full again.'));
      _wasLow = low;
    }

    if (batteryLow && !_wasBatteryLow) {
      unawaited(add(ActivityKind.batteryLow, 'Battery Low',
          'The battery is at ${t.power.batteryPercent.toStringAsFixed(0)}%. '
              'Plug in the USB-C charger.'));
    }
    _wasBatteryLow = batteryLow;

    // Thirsty fires once on the way down and re-arms only after the soil
    // has clearly recovered, so a reading hovering at the line does not
    // fire over and over.
    if (_thirstyArmed && soil < s.moistureLow) {
      _thirstyArmed = false;
      unawaited(add(ActivityKind.thirsty, 'Your Plant Is Thirsty',
          'Soil moisture is down to ${soil.toStringAsFixed(0)}%. '
              '${s.name} likes at least ${s.moistureLow.toStringAsFixed(0)}%.'));
    } else if (!_thirstyArmed && soil >= s.moistureLow + 5) {
      _thirstyArmed = true;
    }
  }

  /// Called when the user asks for water. The board refuses to pump from a
  /// low tank, so say so instead of leaving the switch to bounce back with
  /// no explanation.
  void wateringRequested(DeviceTelemetry t) {
    if (t.water.isLow) {
      unawaited(add(ActivityKind.wateringFailed, 'Watering Failed',
          'PlantGuard could not water because the tank is low. Refill it '
              'and try again.'));
    } else if (!t.online) {
      unawaited(add(ActivityKind.wateringFailed, 'Watering Failed',
          'PlantGuard is not connected, so the pump could not be started.'));
    }
  }
}

/// "8:30 AM"
String clockLabel(DateTime t) {
  final int h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h12:${t.minute.toString().padLeft(2, '0')} '
      '${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "Today" / "Yesterday" / "September 2, 2026"
String dayLabel(DateTime t) {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(t.year, t.month, t.day);
  final int diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  const List<String> months = <String>[
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December',
  ];
  return '${months[t.month - 1]} ${t.day}, ${t.year}';
}
