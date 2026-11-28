import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'activity_log.dart';
import 'app_drawer.dart';
import 'app_shell.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'ble_live.dart';
import 'device_service.dart';
import 'monitor_screen.dart';
import 'notifications_screen.dart';
import 'photo_store.dart';
import 'plant_details_screen.dart';
import 'plant_profile.dart';
import 'profile_sync.dart';
import 'telemetry_service.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.deviceId = 'PG-101'});

  final String deviceId;

  static Route<void> route({String deviceId = 'PG-101'}) =>
      slideUpRoute<void>(
        DashboardScreen(deviceId: deviceId),
        settings: const RouteSettings(name: kDashboardRoute),
      );

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String _name = '';

  TelemetryService get _tel => TelemetryService.instance;

  @override
  void initState() {
    super.initState();
    _startTelemetry();
    // Ambient loop belongs to the dashboard only - not the splash, login or
    // signup, which was the rule from the start.
    AppSound.instance.retainAmbient();
    _loadName();
    unawaited(PlantProfileStore.instance.load());
    PlantProfileStore.instance.watchPump();
    unawaited(ActivityLog.instance.load());
    ActivityLog.instance.watch();
    unawaited(PhotoStore.instance.load());
    // Web dashboard copy of name / photo / plant (after the stores load).
    Timer(const Duration(seconds: 3), ProfileSync.instance.start);
    // The Figma's "Device Not Connected" pop-up. Given a few seconds first,
    // because a board that is fine still takes a moment to report in, and a
    // pop-up that flashes on every launch teaches people to dismiss it.
    _offlineCheck = Timer(const Duration(seconds: 8), _maybeAskToConnect);
  }

  Timer? _offlineCheck;
  bool _askedToConnect = false;

  Future<void> _maybeAskToConnect() async {
    if (!mounted || _askedToConnect) return;
    if (_tel.telemetry.value.online) return;
    // Only when this screen is on top - not over Settings or a monitor.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _askedToConnect = true;

    // A board was paired before but is silent on Wi-Fi (router down, no
    // internet, moved away from the network). Offer Bluetooth instead of
    // sending the user back through pairing.
    final DeviceService svc = DeviceService.instance;
    final DiscoveredDevice? last = svc.snapshot.value.connected;
    if (last != null && !svc.offlineMode) {
      final bool useBle = await showBluetoothFallbackDialog(context);
      if (!useBle || !mounted) return;
      final String? err = await svc.connectOffline(last);
      if (!mounted) return;
      if (err != null) {
        await showAppDialog(context, message: err);
        return;
      }
      await _tel.stop();
      _tel.source = BleTelemetrySource();
      final String? id = svc.cloudDeviceId;
      if (id != null) await _tel.start(id);
      return;
    }

    await showNotConnectedDialog(context);
  }

  /// Listens to the board this phone actually paired with, falling back to
  /// the placeholder id only when nothing has been paired yet.
  Future<void> _startTelemetry() async {
    await DeviceService.instance.loadLastDevice();
    final String id = DeviceService.instance.cloudDeviceId ?? widget.deviceId;
    await _tel.start(id);
  }

  Future<void> _loadName() async {
    final String? n = await safeUsername();
    if (mounted && n != null && n.isNotEmpty) setState(() => _name = n);
  }

  @override
  void dispose() {
    _offlineCheck?.cancel();
    AppSound.instance.releaseAmbient();
    super.dispose();
  }

  String get _greeting {
    final int h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  /// Hold-to-water: pump on while the button is held, off on release.
  Future<void> _holdPump(bool on) async {
    if (on) ActivityLog.instance.wateringRequested(_tel.telemetry.value);
    await _tel.setPump(on);
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 18);

    return Scaffold(
      backgroundColor: DashColours.page,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: DashColours.field),
        child: SafeArea(
          bottom: false,
        child: ValueListenableBuilder<DeviceTelemetry>(
          valueListenable: _tel.telemetry,
          builder: (BuildContext context, DeviceTelemetry t, Widget? _) {
            // Rebuilds on the minute ticker too, so "2 minutes ago" and the
            // online dot keep moving when the board has gone quiet.
            return ValueListenableBuilder<int>(
              valueListenable: _tel.clock,
              builder: (BuildContext context, int _, Widget? _) {
                return Column(
                  children: <Widget>[
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(side, 8, side, 18),
                        children: <Widget>[
                          _header(w, t),
                          SizedBox(height: AppMetrics.s(w, 16)),
                          _plantCard(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          _statusRow(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          _controls(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          _chartCard(w, t),
                          SizedBox(height: AppMetrics.s(w, 14)),
                          _monitorButtons(w),
                        ],
                      ),
                    ),
                    AppBottomNav(
                      screenW: w,
                      active: AppTab.home,
                      onTap: (AppTab tab) =>
            goToTab(context, tab, current: AppTab.home),
                    ),
                  ],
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

  Widget _header(double w, DeviceTelemetry t) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              BrandLockup(screenW: w, logoPx: 28),
              SizedBox(height: AppMetrics.s(w, 4)),
              Text(
                _name.isEmpty ? '$_greeting!' : '$_greeting, $_name!',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 13),
                  fontWeight: FontWeight.w600,
                  color: DashColours.inkSoft,
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 6)),
              LiveDot(
                screenW: w,
                online: t.online,
                label: t.lastSeenLabel,
              ),
            ],
          ),
        ),
        PressableScale(
          pressedScale: 0.88,
          onTap: () =>
              Navigator.of(context).push(NotificationsScreen.route()),
          child: ValueListenableBuilder<int>(
            valueListenable: ActivityLog.instance.unread,
            builder: (BuildContext context, int unread, Widget? _) {
              return Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Container(
                    padding: EdgeInsets.all(AppMetrics.s(w, 9)),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: DashColours.card,
                    ),
                    child: Icon(
                      unread > 0
                          ? Icons.notifications_active_rounded
                          : Icons.notifications_none_rounded,
                      size: AppMetrics.s(w, 20),
                      color: DashColours.inkSoft,
                    ),
                  ),
                  if (unread > 0)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        constraints: BoxConstraints(
                          minWidth: AppMetrics.s(w, 16),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: AppMetrics.s(w, 4),
                          vertical: AppMetrics.s(w, 1),
                        ),
                        decoration: BoxDecoration(
                          color: DashColours.bad,
                          borderRadius:
                              BorderRadius.circular(AppMetrics.s(w, 10)),
                        ),
                        child: Text(
                          unread > 9 ? '9+' : '$unread',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 9),
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _plantCard(double w, DeviceTelemetry t) {
    return _Card(
      screenW: w,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                'My Plant',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 15),
                  fontWeight: FontWeight.w800,
                  color: DashColours.ink,
                ),
              ),
              SizedBox(width: AppMetrics.s(w, 8)),
              Expanded(
                child: ValueListenableBuilder<PlantProfile>(
                  valueListenable: PlantProfileStore.instance.profile,
                  builder: (BuildContext context, PlantProfile p, Widget? _) =>
                      Text(
                    p.species.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 11),
                      color: DashColours.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(w, 10)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 12)),
                child: SizedBox(
                  width: AppMetrics.s(w, 92),
                  height: AppMetrics.s(w, 104),
                  child: _plantThumb(w, t),
                ),
              ),
              SizedBox(width: AppMetrics.s(w, 12)),
              // A GRID, NOT A WRAP.
              //
              // Wrap sizes each child to its own content, so "Temp 27.5C"
              // came out wider than "Humidity 64%" and the four tiles never
              // lined up - and worse, the widths changed as the readings
              // changed, so the card visibly twitched every few seconds.
              //
              // These are measured instead: two equal columns across the
              // space left over, and two rows whose combined height is
              // exactly the photo's, so the block squares off against it.
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext ctx, BoxConstraints c) {
                    final double gap = AppMetrics.s(w, 8);
                    final double cellW = (c.maxWidth - gap) / 2;
                    final double cellH = (AppMetrics.s(w, 104) - gap) / 2;

                    Widget cell(Widget child) => SizedBox(
                          width: cellW,
                          height: cellH,
                          child: child,
                        );

                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: <Widget>[
                        cell(_chip(w, Icons.water_drop_rounded, 'Moisture',
                            '${t.sensors.soilMoisture.toStringAsFixed(0)}%')),
                        cell(_chip(w, Icons.thermostat_rounded, 'Temp',
                            '${t.sensors.temperature.toStringAsFixed(1)}\u00B0C')),
                        cell(_chip(w, Icons.cloud_rounded, 'Humidity',
                            '${t.sensors.humidity.toStringAsFixed(0)}%')),
                    // Was a "Light" tile. There is no light sensor on this
                    // build - the firmware publishes a hard-coded 0 - so
                    // the tile read "Light 0%" forever, which is not a
                    // missing reading, it is a wrong one. The slot now goes
                    // to something that uses the space: the full picture.
                        cell(_detailsChip(w)),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The newest Photo Log picture, or the species icon, with the Figma's
  /// health badge along the bottom.
  Widget _plantThumb(double w, DeviceTelemetry t) {
    return ValueListenableBuilder<PlantProfile>(
      valueListenable: PlantProfileStore.instance.profile,
      builder: (BuildContext context, PlantProfile p, Widget? _) {
        final PlantSpecies s = p.species;
        final bool live = t.loaded && t.online;
        final bool healthy = live &&
            !t.water.isLow &&
            t.sensors.soilMoisture >= s.moistureLow &&
            t.sensors.soilMoisture <= s.moistureHigh;
        final String badge = !live ? 'No data' : (healthy ? 'Healthy' : 'Needs care');
        final Color tint = !live
            ? DashColours.inkMuted
            : (healthy ? DashColours.good : DashColours.warn);

        return ValueListenableBuilder<List<PlantPhoto>>(
          valueListenable: PhotoStore.instance.photos,
          builder: (BuildContext context, List<PlantPhoto> photos, Widget? _) {
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (photos.isNotEmpty)
                  Image.file(
                    photos.first.file,
                    fit: BoxFit.cover,
                    cacheWidth: 300,
                    errorBuilder: (BuildContext c, Object e, StackTrace? st) =>
                        Container(color: DashColours.cardSoft),
                  )
                else if (s.photoPath != null)
                  Image.file(
                    File(s.photoPath!),
                    fit: BoxFit.cover,
                    cacheWidth: 300,
                    errorBuilder: (BuildContext c, Object e, StackTrace? st) =>
                        Container(color: DashColours.cardSoft),
                  )
                else
                  Container(
                    color: s.tint.withValues(alpha: 0.18),
                    alignment: Alignment.center,
                    child: Icon(
                      s.icon,
                      size: AppMetrics.s(w, 46),
                      color: s.tint,
                    ),
                  ),
                Positioned(
                  left: AppMetrics.s(w, 6),
                  right: AppMetrics.s(w, 6),
                  bottom: AppMetrics.s(w, 6),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      vertical: AppMetrics.s(w, 3),
                    ),
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(AppMetrics.s(w, 8)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          healthy
                              ? Icons.check_rounded
                              : (live
                                  ? Icons.priority_high_rounded
                                  : Icons.cloud_off_rounded),
                          size: AppMetrics.s(w, 11),
                          color: Colors.white,
                        ),
                        SizedBox(width: AppMetrics.s(w, 3)),
                        Text(
                          badge,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 9),
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Sized to match _chip so the 2x2 grid stays square, but tinted and
  /// chevroned so it reads as somewhere to go rather than a reading.
  Widget _detailsChip(double w) {
    return PressableScale(
      onTap: () {
        Navigator.of(context).push(PlantDetailsScreen.route());
      },
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppMetrics.s(w, 9),
          vertical: AppMetrics.s(w, 6),
        ),
        decoration: BoxDecoration(
          color: DashColours.accent.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 10)),
          border: Border.all(
            color: DashColours.accent.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.description_rounded,
              size: AppMetrics.s(w, 14),
              color: DashColours.accent,
            ),
            SizedBox(width: AppMetrics.s(w, 6)),
            Expanded(
              child: Text(
                'Details',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 12),
                  fontWeight: FontWeight.w700,
                  color: DashColours.accent,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: AppMetrics.s(w, 15),
              color: DashColours.accent,
            ),
          ],
        ),
      ),
    );
  }

  /// Fills whatever cell it is given. mainAxisSize.min is deliberately
  /// gone: the cell decides the size now, and a chip that still hugged its
  /// text would sit inside the cell instead of being it.
  ///
  /// Both lines are capped at one line with an ellipsis. Without that, a
  /// reading one character longer than expected silently overflows into a
  /// yellow-and-black stripe at the exact moment someone is demonstrating
  /// the app.
  Widget _chip(double w, IconData icon, String label, String value) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppMetrics.s(w, 9),
        vertical: AppMetrics.s(w, 6),
      ),
      decoration: BoxDecoration(
        color: DashColours.cardSoft,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 10)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: AppMetrics.s(w, 14), color: DashColours.accent),
          SizedBox(width: AppMetrics.s(w, 6)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 8.5),
                    height: 1.2,
                    color: DashColours.inkMuted,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 12),
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: DashColours.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusRow(double w, DeviceTelemetry t) {
    final bool dry = t.sensors.soilMoisture <
        PlantProfileStore.instance.profile.value.species.moistureLow;
    final bool lowWater = t.water.isLow;

    final String message;
    final Color tint;
    if (!t.online) {
      message = 'No readings - check the device is powered and online';
      tint = DashColours.bad;
    } else if (lowWater) {
      message = 'Water tank is low - refill soon';
      tint = DashColours.warn;
    } else if (dry) {
      message = 'Soil is dry - your plant needs watering';
      tint = DashColours.warn;
    } else {
      message = 'No changes - your plant is doing well';
      tint = DashColours.good;
    }

    // A plain GestureDetector, not PressableScale: that one dims itself
    // when it has no onTap, and the card must look the same when online.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Offline is the one status you can act on from here.
      onTap: t.online ? null : () => showNotConnectedDialog(context),
      child: _Card(
      screenW: w,
      child: Row(
        children: <Widget>[
          Container(
            width: AppMetrics.s(w, 30),
            height: AppMetrics.s(w, 30),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tint,
            ),
            child: Icon(
              // Status is never colour alone - the icon and the sentence
              // both carry it, so it survives colourblindness and a
              // greyscale screenshot in a report.
              !t.online
                  ? Icons.cloud_off_rounded
                  : (lowWater || dry
                      ? Icons.priority_high_rounded
                      : Icons.check_rounded),
              size: AppMetrics.s(w, 18),
              color: Colors.white,
            ),
          ),
          SizedBox(width: AppMetrics.s(w, 10)),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 11.5),
                color: DashColours.inkSoft,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _controls(double w, DeviceTelemetry t) {
    return _Card(
      screenW: w,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Plant Controls',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 13),
              fontWeight: FontWeight.w800,
              color: DashColours.ink,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 4)),
          Text(
            t.controls.pump
                ? 'Pump running'
                : 'Waters automatically in short pulses when the soil is dry',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 10.5),
              color: t.controls.pump ? DashColours.accent : DashColours.inkMuted,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 12)),
          HoldToWaterButton(
            screenW: w,
            // A control that cannot reach the board, or would run the pump
            // dry, is disabled rather than accepting a press that goes nowhere.
            enabled: t.online && !t.water.isLow,
            disabledLabel: !t.online
                ? 'Device offline'
                : 'Tank empty - refill first',
            onChanged: _holdPump,
          ),
        ],
      ),
    );
  }

  Widget _chartCard(double w, DeviceTelemetry t) {
    return PressableScale(
      pressedScale: 0.98,
      onTap: () => Navigator.of(context).push(_ChartFullScreen.route()),
      child: _chartBody(w, t),
    );
  }

  Widget _chartBody(double w, DeviceTelemetry t) {
    return Container(
      padding: EdgeInsets.all(AppMetrics.s(w, 14)),
      decoration: BoxDecoration(
        color: DashColours.chartSurface,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 16)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  "Today's Data",
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 13),
                    fontWeight: FontWeight.w800,
                    color: DashColours.ink,
                  ),
                ),
              ),
              Text(
                'last 24h',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 10),
                  color: DashColours.inkMuted,
                ),
              ),
              SizedBox(width: AppMetrics.s(w, 6)),
              Icon(
                Icons.open_in_full_rounded,
                size: AppMetrics.s(w, 14),
                color: DashColours.inkMuted,
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(w, 4)),
          // Temperature is deliberately NOT on this chart. Moisture,
          // and humidity are both percentages and share one axis;
          // adding Celsius would mean a second y-scale, which is the single
          // most misleading thing a chart can do. It lives as a chip above.
          Text(
            'Moisture and humidity, both as % of range',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 9.5),
              color: DashColours.inkMuted,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 10)),
          _legend(w),
          SizedBox(height: AppMetrics.s(w, 10)),
          SizedBox(
            height: AppMetrics.s(w, 132),
            child: t.today.length < 2
                ? Center(
                    child: Text(
                      t.loaded
                          ? 'Not enough readings yet'
                          : 'Waiting for the device...',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 11),
                        color: DashColours.inkMuted,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: _SensorChartPainter(
                      samples: t.today,
                      labelSize: AppMetrics.s(w, 9),
                    ),
                    child: const SizedBox.expand(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _legend(double w) {
    // Always present, so identity never rests on colour
    // alone. The labels wear text ink, not the series colour - the dot
    // beside them carries the identity.
    return Wrap(
      spacing: AppMetrics.s(w, 14),
      runSpacing: AppMetrics.s(w, 6),
      children: <Widget>[
        _legendItem(w, SeriesColours.moisture, 'Moisture'),
        _legendItem(w, SeriesColours.humidity, 'Humidity'),
        // The Light series is gone. There is no light sensor on this
        // build, so the firmware published a hard-coded zero and the chart
        // drew a flat line along the axis - a reading that looks broken
        // rather than absent. A missing measurement is better shown by not
        // being there.
      ],
    );
  }

  Widget _legendItem(double w, Color c, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: AppMetrics.s(w, 9),
          height: AppMetrics.s(w, 9),
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        SizedBox(width: AppMetrics.s(w, 5)),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(w, 10),
            color: DashColours.inkSoft,
          ),
        ),
      ],
    );
  }

  Widget _monitorButtons(double w) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _BigButton(
            screenW: w,
            icon: Icons.water_drop_rounded,
            label: 'Water Monitoring',
            onTap: () => Navigator.of(context).push(MonitorScreen.water()),
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 10)),
        Expanded(
          child: _BigButton(
            screenW: w,
            icon: Icons.battery_charging_full_rounded,
            label: 'Battery Power',
            onTap: () => Navigator.of(context).push(MonitorScreen.power()),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
//  Pieces
// ===========================================================================

class _Card extends StatelessWidget {
  const _Card({required this.screenW, required this.child});

  final double screenW;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(AppMetrics.s(screenW, 14)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 16)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: child,
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({
    required this.screenW,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final double screenW;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: AppMetrics.s(screenW, 13)),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 14)),
          color: DashColours.card,
          border: Border.all(color: DashColours.stroke),
        ),
        child: Column(
          children: <Widget>[
            Icon(icon, color: Colors.white, size: AppMetrics.s(screenW, 20)),
            SizedBox(height: AppMetrics.s(screenW, 5)),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(screenW, 11),
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
//  Today's Data, full screen (the Figma's "Data Maximize")
// ===========================================================================

class _ChartFullScreen extends StatelessWidget {
  const _ChartFullScreen();

  static Route<void> route() => slideUpRoute<void>(const _ChartFullScreen());

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 16);
    final TelemetryService tel = TelemetryService.instance;

    return Scaffold(
      backgroundColor: DashColours.page,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: DashColours.field),
        child: SafeArea(
        child: ValueListenableBuilder<DeviceTelemetry>(
          valueListenable: tel.telemetry,
          builder: (BuildContext context, DeviceTelemetry t, Widget? _) {
            final List<TelemetrySample> s = t.today;
            return Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, side),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      PressableScale(
                        pressedScale: 0.88,
                        onTap: () => Navigator.of(context).maybePop(),
                        child: Icon(
                          Icons.close_rounded,
                          size: AppMetrics.s(w, 24),
                          color: DashColours.ink,
                        ),
                      ),
                      SizedBox(width: AppMetrics.s(w, 10)),
                      Text(
                        "Today's Data",
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 18),
                          fontWeight: FontWeight.w800,
                          color: DashColours.ink,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: AppMetrics.s(w, 14)),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _BigStat(
                          screenW: w,
                          colour: SeriesColours.moisture,
                          label: 'Moisture',
                          value: t.loaded
                              ? '${t.sensors.soilMoisture.toStringAsFixed(0)}%'
                              : '--',
                        ),
                      ),
                      SizedBox(width: AppMetrics.s(w, 10)),
                      Expanded(
                        child: _BigStat(
                          screenW: w,
                          colour: SeriesColours.humidity,
                          label: 'Humidity',
                          value: t.loaded
                              ? '${t.sensors.humidity.toStringAsFixed(0)}%'
                              : '--',
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: AppMetrics.s(w, 14)),
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(AppMetrics.s(w, 14)),
                      decoration: BoxDecoration(
                        color: DashColours.chartSurface,
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 16)),
                        border: Border.all(color: DashColours.stroke),
                      ),
                      child: s.length < 2
                          ? Center(
                              child: Text(
                                t.loaded
                                    ? 'Not enough readings yet'
                                    : 'Waiting for the device...',
                                style: TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: AppMetrics.s(w, 12),
                                  color: DashColours.inkMuted,
                                ),
                              ),
                            )
                          : CustomPaint(
                              painter: _SensorChartPainter(
                                samples: s,
                                labelSize: AppMetrics.s(w, 10.5),
                              ),
                              child: const SizedBox.expand(),
                            ),
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 8)),
                  Text(
                    '${s.length} readings kept today. Temperature is left off '
                    'because it is not a percentage.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 10),
                      color: DashColours.inkMuted,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
      ),
    );
  }
}

class _BigStat extends StatelessWidget {
  const _BigStat({
    required this.screenW,
    required this.colour,
    required this.label,
    required this.value,
  });

  final double screenW;
  final Color colour;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    return Container(
      padding: EdgeInsets.all(AppMetrics.s(w, 12)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: AppMetrics.s(w, 9),
                height: AppMetrics.s(w, 9),
                decoration:
                    BoxDecoration(color: colour, shape: BoxShape.circle),
              ),
              SizedBox(width: AppMetrics.s(w, 6)),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 11),
                  color: DashColours.inkSoft,
                ),
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(w, 4)),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 24),
              fontWeight: FontWeight.w800,
              color: DashColours.ink,
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
//  The chart
// ===========================================================================

class _SensorChartPainter extends CustomPainter {
  _SensorChartPainter({required this.samples, required this.labelSize});

  final List<TelemetrySample> samples;
  final double labelSize;

  static const double _leftGutter = 26;
  static const double _rightGutter = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final double plotLeft = _leftGutter;
    final double plotW = size.width - _leftGutter - _rightGutter;
    final double plotH = size.height - 14;
    if (plotW <= 0 || plotH <= 0) return;

    // --- recessive grid, three lines only -----------------------------
    final Paint grid = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 1;

    for (final int pct in <int>[0, 50, 100]) {
      final double y = plotH * (1 - pct / 100.0);
      canvas.drawLine(Offset(plotLeft, y), Offset(size.width - _rightGutter, y), grid);
      _text(canvas, '$pct', Offset(0, y - labelSize * 0.8),
          const Color(0xFF8A9287));
    }

    // --- one line per series, 2px, no markers on a dense series -------
    _line(canvas, plotLeft, plotW, plotH, SeriesColours.moisture,
        samples.map((TelemetrySample s) => s.sensors.soilMoisture).toList());
    _line(canvas, plotLeft, plotW, plotH, SeriesColours.humidity,
        samples.map((TelemetrySample s) => s.sensors.humidity).toList());
    // No light line: see the legend above.

    // --- time labels at the ends only ---------------------------------
    _text(canvas, _hhmm(samples.first.at),
        Offset(plotLeft, plotH + 2), const Color(0xFF8A9287));
    _text(canvas, _hhmm(samples.last.at),
        Offset(size.width - _rightGutter - 28, plotH + 2),
        const Color(0xFF8A9287));
  }

  void _line(Canvas canvas, double left, double w, double h, Color colour,
      List<double> values) {
    if (values.length < 2) return;

    final Path path = Path();
    for (int i = 0; i < values.length; i++) {
      final double x = left + (i / (values.length - 1)) * w;
      final double y = h * (1 - values[i].clamp(0, 100) / 100.0);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = colour
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // A single marker on the latest point - the current value is the one
    // worth pointing at, and a dot on every sample would be noise.
    final double lastY = h * (1 - values.last.clamp(0, 100) / 100.0);
    canvas.drawCircle(Offset(left + w, lastY), 3.5, Paint()..color = colour);
  }

  void _text(Canvas canvas, String s, Offset at, Color colour) {
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: labelSize,
          color: colour,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  bool shouldRepaint(covariant _SensorChartPainter old) =>
      old.samples != samples;
}


// ===========================================================================
//  Hold to water
// ===========================================================================

/// Press and hold to run the pump; let go to stop it.
///
/// A switch could be left on by accident and run the tank dry. A held button
/// can't: the moment the thumb lifts - or slides off, or the screen changes -
/// the pump is told to stop. The board also caps a manual run at 15 seconds
/// in case the "stop" message is ever lost.
class HoldToWaterButton extends StatefulWidget {
  const HoldToWaterButton({
    super.key,
    required this.screenW,
    required this.enabled,
    required this.onChanged,
    this.disabledLabel = 'Unavailable',
  });

  final double screenW;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final String disabledLabel;

  /// Matches REMOTE_PUMP_MAX_MS in the firmware.
  static const Duration maxRun = Duration(seconds: 15);

  @override
  State<HoldToWaterButton> createState() => _HoldToWaterButtonState();
}

class _HoldToWaterButtonState extends State<HoldToWaterButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: HoldToWaterButton.maxRun,
  )..addStatusListener((AnimationStatus st) {
      // Reached the board's safety cap: stop exactly as the board does.
      if (st == AnimationStatus.completed) _release();
    });

  bool _held = false;

  void _press() {
    if (!widget.enabled || _held) return;
    setState(() => _held = true);
    AppSound.instance.tap();
    _fill.forward(from: 0);
    widget.onChanged(true);
  }

  void _release() {
    if (!_held) return;
    setState(() => _held = false);
    _fill.stop();
    _fill.value = 0;
    widget.onChanged(false);
  }

  @override
  void didUpdateWidget(covariant HoldToWaterButton old) {
    super.didUpdateWidget(old);
    // Tank ran dry or the board went offline mid-press. Deferred to after
    // this frame, because setState is not allowed while the parent builds.
    if (!widget.enabled && _held) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _release();
      });
    }
  }

  @override
  void dispose() {
    // Leaving the screen with a thumb still down must not leave it running.
    if (_held) widget.onChanged(false);
    _fill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double w = widget.screenW;
    final double h = AppMetrics.s(w, 52);
    final String label = !widget.enabled
        ? widget.disabledLabel
        : (_held ? 'Watering... release to stop' : 'Hold to water');

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: AnimatedScale(
        scale: _held ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Opacity(
          opacity: widget.enabled ? 1.0 : 0.45,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(h / 2),
            child: SizedBox(
              height: h,
              width: double.infinity,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Container(
                      color: _held
                          ? const Color(0x33A5D86B)
                          : const Color(0x1FFFFFFF),
                    ),
                  ),
                  // Fills left to right over the 15 s safety window, so the
                  // user can see how long they have been watering.
                  AnimatedBuilder(
                    animation: _fill,
                    builder: (BuildContext context, Widget? _) =>
                        FractionallySizedBox(
                      widthFactor: _fill.value,
                      heightFactor: 1,
                      child: Container(color: const Color(0x66A5D86B)),
                    ),
                  ),
                  Positioned.fill(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          _held
                              ? Icons.water_drop_rounded
                              : Icons.water_drop_outlined,
                          color: Colors.white,
                          size: AppMetrics.s(w, 20),
                        ),
                        SizedBox(width: AppMetrics.s(w, 8)),
                        Text(
                          label,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 13),
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
