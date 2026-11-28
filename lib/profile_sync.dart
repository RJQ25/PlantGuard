import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'app_drawer.dart' show safeUsername;
import 'device_service.dart';
import 'firebase_telemetry.dart';
import 'photo_store.dart';
import 'plant_profile.dart';

/// Keeps the web dashboard's copy of "who you are and what you grow" in step
/// with the app: name, profile photo, the chosen plant and its photo.
///
/// Photos go up as small thumbnails inside the database record (a few dozen
/// KB), which works on the free Firebase plan with no Storage bucket.
class ProfileSync {
  ProfileSync._();
  static final ProfileSync instance = ProfileSync._();

  Timer? _debounce;
  bool _wired = false;

  /// Hooks the stores up once; safe to call repeatedly.
  void start() {
    if (!_wired) {
      _wired = true;
      PlantProfileStore.instance.onChanged = schedule;
      PhotoStore.instance.avatarVersion.addListener(schedule);
      PhotoStore.instance.photos.addListener(schedule);
    }
    schedule();
  }

  void schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => unawaited(syncNow()));
  }

  Future<void> syncNow() async {
    final String? deviceId = DeviceService.instance.cloudDeviceId;
    final User? me = FirebaseAuth.instance.currentUser;
    if (deviceId == null || me == null) return;
    try {
      final PlantProfile p = PlantProfileStore.instance.profile.value;
      final PlantSpecies sp = p.species;

      // The plant's picture: its own photo (custom plants), else the newest
      // Photo Log picture, else none (the website draws an illustration).
      File? plantPhoto;
      if (sp.photoPath != null && File(sp.photoPath!).existsSync()) {
        plantPhoto = File(sp.photoPath!);
      } else if (PhotoStore.instance.photos.value.isNotEmpty) {
        plantPhoto = PhotoStore.instance.photos.value.first.file;
      }

      await FirebaseTelemetrySource().writeProfile(deviceId, <String, Object?>{
        'name': await safeUsername(),
        'email': me.email,
        'avatar': await _thumb(PhotoStore.instance.avatar.value, 160),
        'plant': <String, Object?>{
          'name': sp.name,
          'scientific': sp.scientific,
          'family': sp.family,
          'type': sp.type,
          'origin': sp.origin,
          'difficulty': sp.difficulty,
          'bestLocation': sp.bestLocation,
          'description': sp.description,
          'light': sp.light,
          'water': sp.water,
          'temperature': sp.temperature,
          'humidity': sp.humidity,
          'soil': sp.soil,
          'important': sp.important,
          'moistureLow': sp.moistureLow,
          'moistureHigh': sp.moistureHigh,
          'tempLow': sp.tempLow,
          'tempHigh': sp.tempHigh,
          'humidityLow': sp.humidityLow,
          'humidityHigh': sp.humidityHigh,
          'plantedOn': p.plantedOn.millisecondsSinceEpoch,
          'lastWatered': p.lastWatered?.millisecondsSinceEpoch,
          'custom': sp.isCustom,
          'photo': await _thumb(plantPhoto, 360),
        },
      });
    } catch (e) {
      debugPrint('ProfileSync: $e');
    }
  }

  /// A small PNG as a data: URL, or null.
  Future<String?> _thumb(File? f, int width) async {
    if (f == null || !f.existsSync()) return null;
    try {
      final Uint8List bytes = await f.readAsBytes();
      final ui.Codec codec =
          await ui.instantiateImageCodec(bytes, targetWidth: width);
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ByteData? data =
          await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return null;
      return 'data:image/png;base64,${base64Encode(data.buffer.asUint8List())}';
    } catch (e) {
      debugPrint('ProfileSync thumb: $e');
      return null;
    }
  }
}
