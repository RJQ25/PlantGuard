import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/material.dart';

import 'app_drawer.dart';
import 'app_shell.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'connect_screen.dart';
import 'custom_plant_screen.dart';
import 'device_service.dart';
import 'photo_log_screen.dart';
import 'photo_store.dart';
import 'plant_profile.dart';
import 'telemetry_service.dart';

// ===========================================================================
//  My Plant - the Figma's plant page.
//
//  The dashboard is about the device (is it online, run the pump, today's
//  chart). This page is about the plant: what it is, how old it is, when it
//  was last watered, and whether today's readings suit THIS species rather
//  than plants in general.
// ===========================================================================

class PlantColours {
  const PlantColours._();

  static const Color top = DashColours.fieldTop;
  static const Color mid = DashColours.fieldMid;
  static const Color bottom = DashColours.fieldBottom;

  static const LinearGradient field = DashColours.field;

  static const Color card = Color(0x1FFFFFFF);
  static const Color cardEdge = Color(0x24FFFFFF);
  static const Color ink = Colors.white;
  static const Color inkSoft = Color(0xCCFFFFFF);
  static const Color inkFaint = Color(0x99FFFFFF);
  static const Color latin = Color(0xFF9BE15D);

  static const Color good = Color(0xFF9BE15D);
  static const Color warn = Color(0xFFFFC857);
  static const Color bad = Color(0xFFFF8A7A);
}

class MyPlantScreen extends StatefulWidget {
  const MyPlantScreen({super.key});

  static Route<void> route() => fadeThroughRoute<void>(const MyPlantScreen());

  @override
  State<MyPlantScreen> createState() => _MyPlantScreenState();
}

class _MyPlantScreenState extends State<MyPlantScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(PlantProfileStore.instance.load());
    unawaited(PhotoStore.instance.load());
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 18);
    final TelemetryService tel = TelemetryService.instance;

    return Scaffold(
      backgroundColor: PlantColours.bottom,
      body: Container(
        decoration: const BoxDecoration(gradient: PlantColours.field),
        child: SafeArea(
          bottom: false,
          child: ValueListenableBuilder<PlantProfile>(
            valueListenable: PlantProfileStore.instance.profile,
            builder: (BuildContext context, PlantProfile p, Widget? _) {
              return ValueListenableBuilder<DeviceSnapshot>(
                valueListenable: DeviceService.instance.snapshot,
                builder: (BuildContext context, DeviceSnapshot dev, Widget? _) {
              return ValueListenableBuilder<DeviceTelemetry>(
                valueListenable: tel.telemetry,
                builder: (BuildContext context, DeviceTelemetry t, Widget? _) {
                  // Nothing paired yet: there is no plant to show. The
                  // species card, "last watered" and readings would all be
                  // made up, so show the way to connect instead.
                  final bool paired = dev.connected != null;
                  return Column(
                    children: <Widget>[
                      Expanded(
                        child: !paired
                            ? _noDevice(context, w, side)
                            : ListView(
                          padding: EdgeInsets.fromLTRB(side, 6, side, 18),
                          children: <Widget>[
                            _topBar(context, w),
                            SizedBox(height: AppMetrics.s(w, 6)),
                            _title(w),
                            SizedBox(height: AppMetrics.s(w, 14)),
                            _hero(context, w, p.species),
                            SizedBox(height: AppMetrics.s(w, 14)),
                            _ageRow(w, p),
                            SizedBox(height: AppMetrics.s(w, 10)),
                            _photoLogTile(context, w),
                            SizedBox(height: AppMetrics.s(w, 12)),
                            _soilCard(w, p.species, t),
                            SizedBox(height: AppMetrics.s(w, 12)),
                            _airRow(w, p.species, t),
                            if (!t.online) ...<Widget>[
                              SizedBox(height: AppMetrics.s(w, 12)),
                              _connectHint(context, w),
                            ],
                          ],
                        ),
                      ),
                      AppBottomNav(
                        screenW: w,
                        active: AppTab.plant,
                        onTap: (AppTab tab) =>
            goToTab(context, tab, current: AppTab.plant),
                      ),
                    ],
                  );
                },
              );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------

  Widget _topBar(BuildContext context, double w) {
    return Row(
      children: <Widget>[
        const Spacer(),
        PressableScale(
          pressedScale: 0.9,
          onTap: () {
            showEditPlantDialog(context);
          },
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: AppMetrics.s(w, 12),
              vertical: AppMetrics.s(w, 6),
            ),
            decoration: BoxDecoration(
              color: PlantColours.card,
              borderRadius: BorderRadius.circular(AppMetrics.s(w, 16)),
              border: Border.all(color: PlantColours.cardEdge),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.edit_rounded,
                  size: AppMetrics.s(w, 14),
                  color: PlantColours.ink,
                ),
                SizedBox(width: AppMetrics.s(w, 5)),
                Text(
                  'Edit plant',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 11),
                    fontWeight: FontWeight.w600,
                    color: PlantColours.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _title(double w) {
    return Row(
      children: <Widget>[
        Text(
          'My Plant',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(w, 24),
            fontWeight: FontWeight.w800,
            color: PlantColours.ink,
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 8)),
        Icon(
          Icons.yard_rounded,
          size: AppMetrics.s(w, 24),
          color: const Color(0xFFFFB74D),
        ),
      ],
    );
  }

  Widget _hero(BuildContext context, double w, PlantSpecies s) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        PlantPicture(screenW: w, species: s, size: AppMetrics.s(w, 132)),
        SizedBox(width: AppMetrics.s(w, 12)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                s.name,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 17),
                  fontWeight: FontWeight.w800,
                  color: PlantColours.ink,
                ),
              ),
              Text(
                s.scientific,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 10.5),
                  fontStyle: FontStyle.italic,
                  color: PlantColours.latin,
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 8)),
              _fact(w, Icons.local_florist_outlined, 'Family', s.family),
              _fact(w, Icons.category_outlined, 'Plant Type', s.type),
              _fact(w, Icons.public_rounded, 'Best Location', s.bestLocation),
              _fact(w, Icons.place_outlined, 'Origin', s.origin),
              SizedBox(height: AppMetrics.s(w, 6)),
              PressableScale(
                pressedScale: 0.95,
                onTap: () {
                  Navigator.of(context).push(PlantFullDetailsScreen.route());
                },
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppMetrics.s(w, 12),
                    vertical: AppMetrics.s(w, 7),
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x33000000),
                    borderRadius: BorderRadius.circular(AppMetrics.s(w, 18)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'View full details',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 10.5),
                          fontWeight: FontWeight.w600,
                          color: PlantColours.ink,
                        ),
                      ),
                      SizedBox(width: AppMetrics.s(w, 6)),
                      Icon(
                        Icons.arrow_circle_right_outlined,
                        size: AppMetrics.s(w, 15),
                        color: PlantColours.ink,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fact(double w, IconData icon, String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 4)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: AppMetrics.s(w, 13), color: PlantColours.latin),
          SizedBox(width: AppMetrics.s(w, 5)),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 10),
                  height: 1.3,
                  color: PlantColours.inkSoft,
                ),
                children: <InlineSpan>[
                  TextSpan(
                    text: '$label\n',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: PlantColours.ink,
                    ),
                  ),
                  TextSpan(text: value),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ageRow(double w, PlantProfile p) {
    final int d = p.ageDays;
    return Row(
      children: <Widget>[
        Expanded(
          child: _InfoTile(
            screenW: w,
            icon: Icons.yard_outlined,
            title: 'Plant Age',
            value: d == 1 ? '1 day old' : '$d days old',
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 10)),
        Expanded(
          child: _InfoTile(
            screenW: w,
            icon: Icons.calendar_month_rounded,
            title: 'Last Watered',
            value: friendlyWhen(p.lastWatered),
          ),
        ),
      ],
    );
  }

  Widget _photoLogTile(BuildContext context, double w) {
    return ValueListenableBuilder<List<PlantPhoto>>(
      valueListenable: PhotoStore.instance.photos,
      builder: (BuildContext context, List<PlantPhoto> photos, Widget? _) {
        final PlantPhoto? latest = photos.isEmpty ? null : photos.first;
        return PressableScale(
          pressedScale: 0.97,
          onTap: () => Navigator.of(context).push(PhotoLogScreen.route()),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: AppMetrics.s(w, 12),
              vertical: AppMetrics.s(w, 10),
            ),
            decoration: BoxDecoration(
              color: PlantColours.card,
              borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
              border: Border.all(color: PlantColours.cardEdge),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.photo_camera_rounded,
                  size: AppMetrics.s(w, 26),
                  color: Colors.white,
                ),
                SizedBox(width: AppMetrics.s(w, 10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Photo Log',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 12),
                          fontWeight: FontWeight.w700,
                          color: PlantColours.ink,
                        ),
                      ),
                      SizedBox(height: AppMetrics.s(w, 2)),
                      Text(
                        latest == null
                            ? 'Add your first photo'
                            : '${photos.length} photo'
                                '${photos.length == 1 ? '' : 's'} - last '
                                '${friendlyWhen(latest.at).toLowerCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 10),
                          color: PlantColours.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                if (latest != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppMetrics.s(w, 8)),
                    child: Image.file(
                      latest.file,
                      width: AppMetrics.s(w, 40),
                      height: AppMetrics.s(w, 40),
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      errorBuilder:
                          (BuildContext c, Object e, StackTrace? st) =>
                              const SizedBox.shrink(),
                    ),
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    color: PlantColours.inkFaint,
                    size: AppMetrics.s(w, 20),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _soilCard(double w, PlantSpecies s, DeviceTelemetry t) {
    final double v = t.sensors.soilMoisture;
    final _Judged j = t.loaded
        ? _judge(v, s.moistureLow, s.moistureHigh, 'Too dry', 'Good', 'Too wet')
        : const _Judged('Waiting', PlantColours.inkFaint);

    return Container(
      padding: EdgeInsets.all(AppMetrics.s(w, 14)),
      decoration: BoxDecoration(
        color: PlantColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 18)),
        border: Border.all(color: PlantColours.cardEdge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.water_drop_rounded,
                size: AppMetrics.s(w, 40),
                color: Colors.white,
              ),
              SizedBox(width: AppMetrics.s(w, 12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Soil Moisture',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 12),
                        color: PlantColours.inkSoft,
                      ),
                    ),
                    Text(
                      t.loaded ? '${v.toStringAsFixed(0)}%' : '--',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 32),
                        fontWeight: FontWeight.w800,
                        color: PlantColours.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                j.label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 13),
                  fontWeight: FontWeight.w700,
                  fontStyle: FontStyle.italic,
                  color: j.colour,
                ),
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(w, 10)),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              children: <Widget>[
                Container(
                  height: AppMetrics.s(w, 9),
                  color: const Color(0x33FFFFFF),
                ),
                AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOut,
                  widthFactor: t.loaded ? (v / 100).clamp(0.0, 1.0) : 0.0,
                  child: Container(
                    height: AppMetrics.s(w, 9),
                    color: const Color(0xFF8BC34A),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 8)),
          Text(
            'Suggested for ${s.name}: '
            '${s.moistureLow.toStringAsFixed(0)}-'
            '${s.moistureHigh.toStringAsFixed(0)}%',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 10),
              color: PlantColours.inkFaint,
            ),
          ),
        ],
      ),
    );
  }

  Widget _airRow(double w, PlantSpecies s, DeviceTelemetry t) {
    final double h = t.sensors.humidity;
    final double c = t.sensors.temperature;
    final _Judged hj = t.loaded
        ? _judge(h, s.humidityLow, s.humidityHigh, 'Low', 'Normal', 'High')
        : const _Judged('Waiting', PlantColours.inkFaint);
    final _Judged cj = t.loaded
        ? _judge(c, s.tempLow, s.tempHigh, 'Cold', 'Good', 'Hot')
        : const _Judged('Waiting', PlantColours.inkFaint);

    return Row(
      children: <Widget>[
        Expanded(
          child: _ReadingTile(
            screenW: w,
            icon: Icons.opacity_rounded,
            value: t.loaded ? '${h.toStringAsFixed(0)}%' : '--',
            caption: 'Humidity',
            judged: hj,
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 10)),
        Expanded(
          child: _ReadingTile(
            screenW: w,
            icon: Icons.thermostat_rounded,
            value: t.loaded ? '${c.toStringAsFixed(1)}°C' : '--',
            caption: 'Temperature',
            judged: cj,
          ),
        ),
      ],
    );
  }

  /// Shown instead of the plant until a PlantGuard is paired.
  Widget _noDevice(BuildContext context, double w, double side) {
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 6, side, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(height: AppMetrics.s(w, 30)),
          _title(w),
          const Spacer(),
          Center(
            child: Container(
              width: AppMetrics.s(w, 96),
              height: AppMetrics.s(w, 96),
              padding: EdgeInsets.all(AppMetrics.s(w, 18)),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: PlantColours.card,
                border: Border.all(color: PlantColours.cardEdge),
              ),
              child: Image.asset(
                'assets/images/plantguard_logo.png',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Icon(
                  Icons.eco_rounded,
                  size: AppMetrics.s(w, 44),
                  color: PlantColours.good,
                ),
              ),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 18)),
          Center(
            child: Text(
              'No PlantGuard connected yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 17),
                fontWeight: FontWeight.w800,
                color: PlantColours.ink,
              ),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 8)),
          Center(
            child: Text(
              'Connect your PlantGuard device first. Your plant, its soil '
              'moisture and watering history will show up here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 12),
                height: 1.45,
                color: PlantColours.inkSoft,
              ),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 20)),
          Center(
            child: PressableScale(
              pressedScale: 0.95,
              onTap: () => Navigator.of(context).push(ConnectScreen.route()),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: AppMetrics.s(w, 26),
                  vertical: AppMetrics.s(w, 12),
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.add_link_rounded,
                      size: AppMetrics.s(w, 18),
                      color: const Color(0xFF2F6B14),
                    ),
                    SizedBox(width: AppMetrics.s(w, 8)),
                    Text(
                      'Connect device',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 13),
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF2F6B14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Spacer(flex: 2),
        ],
      ),
    );
  }

  Widget _connectHint(BuildContext context, double w) {
    return PressableScale(
      pressedScale: 0.97,
      onTap: () {
        Navigator.of(context).push(ConnectScreen.route());
      },
      child: Container(
        padding: EdgeInsets.all(AppMetrics.s(w, 12)),
        decoration: BoxDecoration(
          color: const Color(0x33000000),
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.link_off_rounded,
              color: PlantColours.warn,
              size: AppMetrics.s(w, 20),
            ),
            SizedBox(width: AppMetrics.s(w, 10)),
            Expanded(
              child: Text(
                'Device not connected. The readings above are not live - '
                'tap to connect.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 11),
                  height: 1.35,
                  color: PlantColours.inkSoft,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: PlantColours.inkFaint,
              size: AppMetrics.s(w, 20),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
//  Pieces
// ===========================================================================

class _Judged {
  const _Judged(this.label, this.colour);
  final String label;
  final Color colour;
}

_Judged _judge(
  double v,
  double low,
  double high,
  String lowLabel,
  String okLabel,
  String highLabel,
) {
  if (v < low) return _Judged(lowLabel, PlantColours.warn);
  if (v > high) return _Judged(highLabel, PlantColours.bad);
  return _Judged(okLabel, PlantColours.good);
}

/// Stands in for a plant photo: the species' icon on its own colour.
class PlantPicture extends StatelessWidget {
  const PlantPicture({
    super.key,
    required this.screenW,
    required this.species,
    required this.size,
    this.dark = true,
    this.usePhoto = true,
  });

  final double screenW;
  final PlantSpecies species;
  final double size;

  /// Light version for white dialogs.
  final bool dark;

  /// Show the newest Photo Log picture instead of the species icon when
  /// there is one. Off in the species picker, where the icon is the point.
  final bool usePhoto;

  @override
  Widget build(BuildContext context) {
    if (!usePhoto) return _icon();
    return ValueListenableBuilder<List<PlantPhoto>>(
      valueListenable: PhotoStore.instance.photos,
      builder: (BuildContext context, List<PlantPhoto> photos, Widget? _) {
        if (photos.isEmpty) return _icon();
        return ClipRRect(
          borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 18)),
          child: Image.file(
            photos.first.file,
            width: size,
            height: size * 1.2,
            fit: BoxFit.cover,
            cacheWidth: (size * 3).round(),
            errorBuilder: (BuildContext c, Object e, StackTrace? st) =>
                _icon(),
          ),
        );
      },
    );
  }

  Widget _icon() {
    final String? own = species.photoPath;
    if (own != null && File(own).existsSync()) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 18)),
        child: Image.file(
          File(own),
          width: size,
          height: size * 1.2,
          fit: BoxFit.cover,
          cacheWidth: (size * 3).round(),
        ),
      );
    }
    return Container(
      width: size,
      height: size * 1.2,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 18)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? <Color>[
                  species.tint.withValues(alpha: 0.35),
                  const Color(0x14FFFFFF),
                ]
              : <Color>[
                  species.tint.withValues(alpha: 0.30),
                  species.tint.withValues(alpha: 0.08),
                ],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(species.icon, size: size * 0.56, color: species.tint),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({
    required this.screenW,
    required this.icon,
    required this.title,
    required this.value,
  });

  final double screenW;
  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppMetrics.s(w, 12),
        vertical: AppMetrics.s(w, 12),
      ),
      decoration: BoxDecoration(
        color: PlantColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: PlantColours.cardEdge),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: AppMetrics.s(w, 26), color: Colors.white),
          SizedBox(width: AppMetrics.s(w, 10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 12),
                    fontWeight: FontWeight.w700,
                    color: PlantColours.ink,
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 2)),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 10),
                    color: PlantColours.inkSoft,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadingTile extends StatelessWidget {
  const _ReadingTile({
    required this.screenW,
    required this.icon,
    required this.value,
    required this.caption,
    required this.judged,
  });

  final double screenW;
  final IconData icon;
  final String value;
  final String caption;
  final _Judged judged;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppMetrics.s(w, 12),
        vertical: AppMetrics.s(w, 12),
      ),
      decoration: BoxDecoration(
        color: PlantColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 16)),
        border: Border.all(color: PlantColours.cardEdge),
      ),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: AppMetrics.s(w, 24), color: Colors.white),
              SizedBox(width: AppMetrics.s(w, 6)),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 22),
                      fontWeight: FontWeight.w800,
                      color: PlantColours.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(w, 4)),
          Text(
            judged.label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 14),
              fontWeight: FontWeight.w700,
              color: judged.colour,
            ),
          ),
          Text(
            caption,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 9.5),
              color: PlantColours.inkFaint,
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
//  Full Details
// ===========================================================================

class PlantFullDetailsScreen extends StatelessWidget {
  const PlantFullDetailsScreen({super.key});

  static Route<void> route() =>
      slideSideRoute<void>(const PlantFullDetailsScreen());

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 16);

    return Scaffold(
      backgroundColor: PlantColours.bottom,
      body: Container(
        decoration: const BoxDecoration(gradient: PlantColours.field),
        child: SafeArea(
          child: ValueListenableBuilder<PlantProfile>(
            valueListenable: PlantProfileStore.instance.profile,
            builder: (BuildContext context, PlantProfile p, Widget? _) {
              final PlantSpecies s = p.species;
              return Column(
                children: <Widget>[
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                    child: Row(
                      children: <Widget>[
                        PressableScale(
                          pressedScale: 0.88,
                          onTap: () {
                            Navigator.of(context).maybePop();
                          },
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                            size: AppMetrics.s(w, 24),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Full Details',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 19),
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        SizedBox(width: AppMetrics.s(w, 24)),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(side, 4, side, 12),
                      children: <Widget>[
                        Container(
                          padding: EdgeInsets.all(AppMetrics.s(w, 16)),
                          decoration: BoxDecoration(
                            color: PlantColours.card,
                            borderRadius:
                                BorderRadius.circular(AppMetrics.s(w, 20)),
                            border: Border.all(color: PlantColours.cardEdge),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Center(
                                child: Text(
                                  s.name,
                                  style: TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: AppMetrics.s(w, 19),
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              SizedBox(height: AppMetrics.s(w, 10)),
                              _pair(w, 'Scientific Name', s.scientific),
                              SizedBox(height: AppMetrics.s(w, 8)),
                              _body(w, s.description),
                              _heading(w, Icons.eco_rounded,
                                  'Basic Information'),
                              _bullet(w, 'Family', s.family),
                              _bullet(w, 'Type', s.type),
                              _bullet(w, 'Origin', s.origin),
                              _bullet(w, 'Difficulty', s.difficulty),
                              _bullet(w, 'Best Location', s.bestLocation),
                              _heading(w, Icons.water_drop_rounded,
                                  'Care Guide'),
                              _bullet(w, 'Light', s.light),
                              _bullet(w, 'Water', s.water),
                              _bullet(w, 'Temperature', s.temperature),
                              _bullet(w, 'Humidity', s.humidity),
                              _bullet(w, 'Soil', s.soil),
                              _heading(w, Icons.home_rounded, 'Environment'),
                              _pair(w, 'Best', s.environmentBest),
                              _pair(w, 'Avoid', s.environmentAvoid),
                              _heading(w, Icons.spa_rounded, 'Appearance'),
                              _body(w, s.appearance),
                              _heading(w, Icons.warning_amber_rounded,
                                  'Important'),
                              _body(w, s.important),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(bottom: AppMetrics.s(w, 10)),
                    child: Text(
                      'From the PlantGuard plant library',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 10.5),
                        fontWeight: FontWeight.w600,
                        color: PlantColours.inkSoft,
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

  Widget _heading(double w, IconData icon, String text) {
    return Padding(
      padding: EdgeInsets.only(
        top: AppMetrics.s(w, 14),
        bottom: AppMetrics.s(w, 4),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: AppMetrics.s(w, 15), color: PlantColours.latin),
          SizedBox(width: AppMetrics.s(w, 6)),
          Text(
            text,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 13),
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(double w, String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: AppMetrics.s(w, 12),
        height: 1.45,
        color: PlantColours.inkSoft,
      ),
    );
  }

  Widget _pair(double w, String label, String value) {
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 12),
          height: 1.45,
          color: PlantColours.inkSoft,
        ),
        children: <InlineSpan>[
          TextSpan(
            text: '$label: ',
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          TextSpan(text: value),
        ],
      ),
    );
  }

  Widget _bullet(double w, String label, String value) {
    return Padding(
      padding: EdgeInsets.only(
        left: AppMetrics.s(w, 8),
        bottom: AppMetrics.s(w, 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '•  ',
            style: TextStyle(
              fontSize: AppMetrics.s(w, 12),
              height: 1.45,
              color: Colors.white,
            ),
          ),
          Expanded(child: _pair(w, label, value)),
        ],
      ),
    );
  }
}

// ===========================================================================
//  Edit Plant Profile
// ===========================================================================

Future<void> showEditPlantDialog(BuildContext context) async {
  final double w = MediaQuery.of(context).size.width;
  final double maxH = MediaQuery.of(context).size.height * 0.86;
  final PlantProfile start = PlantProfileStore.instance.profile.value;
  PlantSpecies chosen = start.species;
  DateTime planted = start.plantedOn;

  const Color ink = Color(0xFF15240F);
  const Color muted = Color(0xFF6E7F68);
  const Color green = Color(0xFF5E8F2E);

  String dateLabel(DateTime d) {
    const List<String> m = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  await showDialog<void>(
    context: context,
    barrierColor: const Color(0x80000000),
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) {
          Future<void> save() async {
            await PlantProfileStore.instance.save(
              species: chosen,
              plantedOn: planted,
            );
            AppSound.instance.success();
            if (ctx.mounted) Navigator.of(ctx).pop();
          }

          return Dialog(
            backgroundColor: Colors.white,
            insetPadding: EdgeInsets.symmetric(
              horizontal: AppMetrics.s(w, 18),
              vertical: AppMetrics.s(w, 24),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppMetrics.s(w, 26)),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxH),
              child: SingleChildScrollView(
                padding: EdgeInsets.all(AppMetrics.s(w, 16)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        PressableScale(
                          pressedScale: 0.88,
                          onTap: () => Navigator.of(ctx).pop(),
                          child: Icon(
                            Icons.chevron_left_rounded,
                            size: AppMetrics.s(w, 26),
                            color: ink,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Edit Plant Profile',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 15.5),
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ),
                        PressableScale(
                          pressedScale: 0.9,
                          onTap: save,
                          child: Text(
                            'Done',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 13),
                              fontWeight: FontWeight.w700,
                              color: green,
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: AppMetrics.s(w, 12)),
                    Center(
                      child: PlantPicture(
                        screenW: w,
                        species: chosen,
                        size: AppMetrics.s(w, 110),
                        dark: false,
                        usePhoto: false,
                      ),
                    ),
                    SizedBox(height: AppMetrics.s(w, 6)),
                    Text(
                      chosen.name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 14),
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    SizedBox(height: AppMetrics.s(w, 14)),
                    Text(
                      'Choose your plant',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 12.5),
                        fontWeight: FontWeight.w600,
                        color: muted,
                      ),
                    ),
                    SizedBox(height: AppMetrics.s(w, 8)),
                    LayoutBuilder(
                      builder: (BuildContext c, BoxConstraints box) {
                        final double gap = AppMetrics.s(w, 8);
                        final double cell = (box.maxWidth - gap * 2) / 3;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: <Widget>[
                            // Add your own: photo + AI-written care guide.
                            PressableScale(
                              pressedScale: 0.94,
                              onTap: () async {
                                final PlantSpecies? made = await Navigator.of(ctx)
                                    .push<PlantSpecies?>(CustomPlantScreen.route());
                                if (made != null) setLocal(() => chosen = made);
                              },
                              child: Container(
                                width: cell,
                                padding: EdgeInsets.symmetric(
                                  vertical: AppMetrics.s(w, 10),
                                  horizontal: AppMetrics.s(w, 4),
                                ),
                                decoration: BoxDecoration(
                                  color: green.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(
                                      AppMetrics.s(w, 16)),
                                  border: Border.all(
                                    color: green.withValues(alpha: 0.5),
                                    width: 1.5,
                                  ),
                                ),
                                child: Column(
                                  children: <Widget>[
                                    Icon(
                                      Icons.add_a_photo_rounded,
                                      size: AppMetrics.s(w, 30),
                                      color: green,
                                    ),
                                    SizedBox(height: AppMetrics.s(w, 4)),
                                    Text(
                                      'Add your own',
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      style: TextStyle(
                                        fontFamily: 'Inter',
                                        fontSize: AppMetrics.s(w, 9.5),
                                        fontWeight: FontWeight.w700,
                                        color: green,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            for (final PlantSpecies s in <PlantSpecies>[
                              ...PlantProfileStore.instance.customSpecies.value,
                              ...kPlantLibrary,
                            ])
                              PressableScale(
                                pressedScale: 0.94,
                                onTap: () {
                                  setLocal(() => chosen = s);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: cell,
                                  padding: EdgeInsets.symmetric(
                                    vertical: AppMetrics.s(w, 10),
                                    horizontal: AppMetrics.s(w, 4),
                                  ),
                                  decoration: BoxDecoration(
                                    color: s.tint.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(
                                        AppMetrics.s(w, 16)),
                                    border: Border.all(
                                      color: s.id == chosen.id
                                          ? green
                                          : Colors.transparent,
                                      width: 2,
                                    ),
                                  ),
                                  child: Column(
                                    children: <Widget>[
                                      if (s.photoPath != null)
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                              AppMetrics.s(w, 8)),
                                          child: Image.file(
                                            File(s.photoPath!),
                                            width: AppMetrics.s(w, 30),
                                            height: AppMetrics.s(w, 30),
                                            fit: BoxFit.cover,
                                            cacheWidth: 120,
                                            errorBuilder: (_, __, ___) => Icon(
                                              s.icon,
                                              size: AppMetrics.s(w, 30),
                                              color: s.tint,
                                            ),
                                          ),
                                        )
                                      else
                                      Icon(
                                        s.icon,
                                        size: AppMetrics.s(w, 30),
                                        color: s.tint,
                                      ),
                                      SizedBox(height: AppMetrics.s(w, 4)),
                                      Text(
                                        s.name,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        style: TextStyle(
                                          fontFamily: 'Inter',
                                          fontSize: AppMetrics.s(w, 9.5),
                                          fontWeight: FontWeight.w600,
                                          color: ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    SizedBox(height: AppMetrics.s(w, 14)),
                    PressableScale(
                      pressedScale: 0.97,
                      onTap: () async {
                        final DateTime now = DateTime.now();
                        final DateTime? picked = await showDatePicker(
                          context: ctx,
                          initialDate: planted.isAfter(now) ? now : planted,
                          firstDate: DateTime(now.year - 15),
                          lastDate: now,
                          helpText: 'When did you plant it?',
                        );
                        if (picked != null) setLocal(() => planted = picked);
                      },
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: AppMetrics.s(w, 14),
                          vertical: AppMetrics.s(w, 12),
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F2EE),
                          borderRadius:
                              BorderRadius.circular(AppMetrics.s(w, 22)),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.event_rounded,
                              size: AppMetrics.s(w, 18),
                              color: muted,
                            ),
                            SizedBox(width: AppMetrics.s(w, 10)),
                            Expanded(
                              child: Text(
                                'Planted on ${dateLabel(planted)}',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: AppMetrics.s(w, 12),
                                  color: ink,
                                ),
                              ),
                            ),
                            Text(
                              'Change',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: AppMetrics.s(w, 11.5),
                                fontWeight: FontWeight.w700,
                                color: green,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: AppMetrics.s(w, 16)),
                    PressableScale(
                      pressedScale: 0.97,
                      onTap: save,
                      child: Container(
                        alignment: Alignment.center,
                        padding: EdgeInsets.symmetric(
                          vertical: AppMetrics.s(w, 13),
                        ),
                        decoration: BoxDecoration(
                          color: green,
                          borderRadius:
                              BorderRadius.circular(AppMetrics.s(w, 24)),
                        ),
                        child: Text(
                          'Save Profile',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 14),
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
