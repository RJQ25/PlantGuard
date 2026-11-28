import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'activity_log.dart';

// ===========================================================================
//  Plant photos and the profile picture, kept in the app's own storage.
//
//  Copies are made rather than pointing at the gallery, because a gallery
//  file can be deleted or moved by the user and the log would quietly fill
//  with broken images. Nothing is uploaded anywhere.
// ===========================================================================

@immutable
class PlantPhoto {
  const PlantPhoto({required this.file, required this.at});
  final File file;
  final DateTime at;
}

class PhotoStore {
  PhotoStore._();
  static final PhotoStore instance = PhotoStore._();

  /// Newest first.
  final ValueNotifier<List<PlantPhoto>> photos =
      ValueNotifier<List<PlantPhoto>>(const <PlantPhoto>[]);

  final ValueNotifier<File?> avatar = ValueNotifier<File?>(null);

  /// Bumped whenever the avatar file is replaced, so an Image.file showing
  /// the same path is rebuilt instead of serving the cached old picture.
  final ValueNotifier<int> avatarVersion = ValueNotifier<int>(0);

  final ImagePicker _picker = ImagePicker();
  Directory? _root;
  bool _loaded = false;

  Future<Directory> _dir(String name) async {
    final Directory base = _root ??= await getApplicationDocumentsDirectory();
    final Directory d = Directory('${base.path}${Platform.pathSeparator}$name');
    if (!d.existsSync()) await d.create(recursive: true);
    return d;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    await _reloadPhotos();
    try {
      final Directory d = await _dir('profile');
      final File f = File('${d.path}${Platform.pathSeparator}avatar.jpg');
      if (f.existsSync()) avatar.value = f;
    } catch (e) {
      debugPrint('PhotoStore.avatar: $e');
    }
  }

  Future<void> _reloadPhotos() async {
    try {
      final Directory d = await _dir('plant_photos');
      final List<PlantPhoto> out = <PlantPhoto>[];
      for (final FileSystemEntity e in d.listSync()) {
        if (e is! File) continue;
        final String name = e.uri.pathSegments.last;
        // Named by capture time, so the date survives copies and restores.
        final int? ms = int.tryParse(name.split('.').first);
        out.add(PlantPhoto(
          file: e,
          at: ms == null
              ? e.lastModifiedSync()
              : DateTime.fromMillisecondsSinceEpoch(ms),
        ));
      }
      out.sort((PlantPhoto a, PlantPhoto b) => b.at.compareTo(a.at));
      photos.value = out;
    } catch (e) {
      debugPrint('PhotoStore.reload: $e');
    }
  }

  /// Returns null on success, or a message to show.
  Future<String?> addPlantPhoto(ImageSource source) async {
    try {
      final XFile? x = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (x == null) return null; // cancelled
      final Directory d = await _dir('plant_photos');
      final int ms = DateTime.now().millisecondsSinceEpoch;
      await File(x.path).copy('${d.path}${Platform.pathSeparator}$ms.jpg');
      await _reloadPhotos();
      unawaited(ActivityLog.instance.add(
        ActivityKind.photoAdded,
        'Photo Added',
        'A new photo was added to your Photo Log.',
      ));
      return null;
    } catch (e) {
      debugPrint('PhotoStore.addPlantPhoto: $e');
      return source == ImageSource.camera
          ? 'Could not open the camera.'
          : 'Could not open your photos.';
    }
  }

  Future<void> deletePhoto(PlantPhoto p) async {
    try {
      if (p.file.existsSync()) await p.file.delete();
    } catch (e) {
      debugPrint('PhotoStore.delete: $e');
    }
    await _reloadPhotos();
  }

  /// Returns null on success, or a message to show.
  Future<String?> setAvatar(ImageSource source) async {
    try {
      final XFile? x = await _picker.pickImage(
        source: source,
        maxWidth: 600,
        maxHeight: 600,
        imageQuality: 85,
      );
      if (x == null) return null;
      final Directory d = await _dir('profile');
      final File f = await File(x.path)
          .copy('${d.path}${Platform.pathSeparator}avatar.jpg');
      // Same path as before, so the image cache has to be told it changed.
      await FileImage(f).evict();
      avatar.value = f;
      avatarVersion.value++;
      return null;
    } catch (e) {
      debugPrint('PhotoStore.setAvatar: $e');
      return 'Could not change the picture.';
    }
  }

  Future<void> removeAvatar() async {
    final File? f = avatar.value;
    try {
      if (f != null && f.existsSync()) {
        await FileImage(f).evict();
        await f.delete();
      }
    } catch (e) {
      debugPrint('PhotoStore.removeAvatar: $e');
    }
    avatar.value = null;
    avatarVersion.value++;
  }
}

/// Camera or gallery, as a small sheet. Returns null if dismissed.
Future<ImageSource?> pickImageSource(BuildContext context) {
  return showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (BuildContext ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded,
                  color: Color(0xFF5E8F2E)),
              title: const Text(
                'Take a photo',
                style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded,
                  color: Color(0xFF5E8F2E)),
              title: const Text(
                'Choose from gallery',
                style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
              ),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    ),
  );
}
