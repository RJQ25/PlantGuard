import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import 'app_ui.dart';
import 'my_plant_screen.dart' show PlantColours;
import 'photo_store.dart';
import 'plant_profile.dart';
import 'settings_screen.dart' show confirmDialog;

// ===========================================================================
//  Photo Log - a dated record of how the plant looks, so slow changes
//  (yellowing, new growth) can actually be seen side by side.
// ===========================================================================

class PhotoLogScreen extends StatefulWidget {
  const PhotoLogScreen({super.key});

  static Route<void> route() => slideSideRoute<void>(const PhotoLogScreen());

  @override
  State<PhotoLogScreen> createState() => _PhotoLogScreenState();
}

class _PhotoLogScreenState extends State<PhotoLogScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    PhotoStore.instance.load();
  }

  Future<void> _add() async {
    final ImageSource? src = await pickImageSource(context);
    if (src == null || !mounted) return;
    setState(() => _busy = true);
    final String? err = await PhotoStore.instance.addPlantPhoto(src);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) showAppSnack(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 16);

    return Scaffold(
      backgroundColor: PlantColours.bottom,
      body: Container(
        decoration: const BoxDecoration(gradient: PlantColours.field),
        child: SafeArea(
          child: ValueListenableBuilder<List<PlantPhoto>>(
            valueListenable: PhotoStore.instance.photos,
            builder: (BuildContext context, List<PlantPhoto> photos,
                Widget? _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 4),
                    child: Row(
                      children: <Widget>[
                        PressableScale(
                          pressedScale: 0.88,
                          onTap: () => Navigator.of(context).maybePop(),
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                            size: AppMetrics.s(w, 24),
                          ),
                        ),
                        SizedBox(width: AppMetrics.s(w, 10)),
                        Expanded(
                          child: Text(
                            'Photo Log',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 20),
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Text(
                      photos.isEmpty
                          ? 'Take a photo now and then to see how your plant '
                              'changes over time.'
                          : '${photos.length} photo'
                              '${photos.length == 1 ? '' : 's'} - first one '
                              '${_ago(photos.last.at)}',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 11.5),
                        height: 1.4,
                        color: PlantColours.inkSoft,
                      ),
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 12)),
                  Expanded(
                    child: photos.isEmpty
                        ? Center(
                            child: Icon(
                              Icons.photo_camera_back_rounded,
                              size: AppMetrics.s(w, 72),
                              color: PlantColours.inkFaint,
                            ),
                          )
                        : GridView.builder(
                            padding: EdgeInsets.fromLTRB(side, 0, side, 16),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: AppMetrics.s(w, 8),
                              crossAxisSpacing: AppMetrics.s(w, 8),
                              childAspectRatio: 0.78,
                            ),
                            itemCount: photos.length,
                            itemBuilder: (BuildContext context, int i) =>
                                _tile(context, w, photos[i]),
                          ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 4, side, 14),
                    child: PressableScale(
                      pressedScale: 0.97,
                      onTap: _busy ? null : _add,
                      child: Container(
                        alignment: Alignment.center,
                        padding: EdgeInsets.symmetric(
                          vertical: AppMetrics.s(w, 14),
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius:
                              BorderRadius.circular(AppMetrics.s(w, 26)),
                        ),
                        child: _busy
                            ? SizedBox(
                                width: AppMetrics.s(w, 18),
                                height: AppMetrics.s(w, 18),
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xFF3E7A1F),
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.add_a_photo_rounded,
                                    size: AppMetrics.s(w, 18),
                                    color: const Color(0xFF3E7A1F),
                                  ),
                                  SizedBox(width: AppMetrics.s(w, 8)),
                                  Text(
                                    'Add photo',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: AppMetrics.s(w, 14),
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF3E7A1F),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, double w, PlantPhoto p) {
    final int cache = (w / 3 * MediaQuery.of(context).devicePixelRatio).round();
    return PressableScale(
      pressedScale: 0.96,
      onTap: () => Navigator.of(context).push(_PhotoViewer.route(p)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
              child: Image.file(
                p.file,
                fit: BoxFit.cover,
                cacheWidth: cache,
                errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                    Container(color: PlantColours.card),
              ),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 4)),
          Text(
            friendlyWhen(p.at),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 9.5),
              color: PlantColours.inkSoft,
            ),
          ),
        ],
      ),
    );
  }

  static String _ago(DateTime t) {
    final int d = DateTime.now().difference(t).inDays;
    if (d <= 0) return 'today';
    if (d == 1) return 'yesterday';
    return '$d days ago';
  }
}

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.photo});

  final PlantPhoto photo;

  static Route<void> route(PlantPhoto p) =>
      fadeThroughRoute<void>(_PhotoViewer(photo: p));

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 5,
                child: Center(child: Image.file(photo.file)),
              ),
            ),
            Positioned(
              left: 8,
              right: 8,
              top: 4,
              child: Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  Expanded(
                    child: Text(
                      friendlyWhen(photo.at),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 13),
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () async {
                      final bool ok = await confirmDialog(
                        context,
                        message: 'Delete this photo from the Photo Log?',
                        confirmLabel: 'Delete',
                      );
                      if (!ok) return;
                      await PhotoStore.instance.deletePhoto(photo);
                      if (context.mounted) Navigator.of(context).maybePop();
                    },
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
