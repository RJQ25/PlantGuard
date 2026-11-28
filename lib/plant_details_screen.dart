import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'app_ui.dart';
import 'device_service.dart';
import 'telemetry_service.dart';

// ===========================================================================
//  Everything about the plant, in one place.
//
//  The dashboard answers "is it fine?" at a glance. This screen answers the
//  question that follows - "fine according to what?" - by putting each
//  reading next to the range it is being judged against and saying, in
//  words, what the number means.
//
//  A number with no range is not information. "Soil 38%" tells you nothing
//  unless you also know that below 35 is dry for this plant, and that is
//  exactly the part a dashboard tile has no room for.
// ===========================================================================

/// Where a reading sits relative to what the plant wants.
enum _Verdict { good, watch, bad, unknown }

class PlantDetailsScreen extends StatelessWidget {
  const PlantDetailsScreen({super.key, this.plantName = 'My Plant'});

  final String plantName;

  static Route<void> route({String plantName = 'My Plant'}) =>
      slideUpRoute<void>(PlantDetailsScreen(plantName: plantName));

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 18);
    final TelemetryService tel = TelemetryService.instance;

    return Scaffold(
      backgroundColor: DashColours.page,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: DashColours.field),
        child: SafeArea(
        child: ValueListenableBuilder<DeviceTelemetry>(
          valueListenable: tel.telemetry,
          builder: (BuildContext context, DeviceTelemetry t, Widget? _) {
            // The minute ticker too, so "4 minutes ago" ages while the
            // screen is open instead of freezing at whatever it said on
            // the way in.
            return ValueListenableBuilder<int>(
              valueListenable: tel.clock,
              builder: (BuildContext context, int _, Widget? _) {
                return ListView(
                  padding: EdgeInsets.fromLTRB(side, 6, side, 28),
                  children: <Widget>[
                    _header(context, w),
                    SizedBox(height: AppMetrics.s(w, 14)),
                    _summary(w, t),
                    SizedBox(height: AppMetrics.s(w, 12)),
                    _readings(w, t),
                    SizedBox(height: AppMetrics.s(w, 12)),
                    _supplies(w, t),
                    SizedBox(height: AppMetrics.s(w, 12)),
                    _care(w, t),
                    SizedBox(height: AppMetrics.s(w, 12)),
                    _device(w, t),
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
  //  Sections
  // -----------------------------------------------------------------

  Widget _header(BuildContext context, double w) {
    return Row(
      children: <Widget>[
        PressableScale(
          pressedScale: 0.88,
          onTap: () {
            Navigator.of(context).maybePop();
          },
          child: Padding(
            padding: EdgeInsets.all(AppMetrics.s(w, 6)),
            child: Icon(
              Icons.arrow_back_rounded,
              color: DashColours.ink,
              size: AppMetrics.s(w, 22),
            ),
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 6)),
        Text(
          'Plant Details',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(w, 17),
            fontWeight: FontWeight.w800,
            color: DashColours.ink,
          ),
        ),
      ],
    );
  }

  /// The one-line answer, with the reason underneath it.
  Widget _summary(double w, DeviceTelemetry t) {
    final _Verdict v = _overall(t);
    final String headline;
    final String because;

    if (!t.loaded) {
      headline = 'Waiting for the first reading';
      because = 'The board has not sent anything yet.';
    } else if (!t.online) {
      headline = 'Not reporting';
      because = 'Last reading ${t.lastSeenLabel.toLowerCase()}. The numbers '
          'below are the last ones received, not current ones.';
    } else {
      switch (v) {
        case _Verdict.good:
          headline = 'Healthy';
          because = 'Soil moisture and temperature are both in range.';
          break;
        case _Verdict.watch:
          headline = 'Needs attention soon';
          because = 'Something is drifting out of range. See below.';
          break;
        case _Verdict.bad:
          headline = 'Needs attention now';
          because = 'A reading is outside the range this plant tolerates.';
          break;
        case _Verdict.unknown:
          headline = 'Not enough data';
          because = 'Waiting for readings to settle.';
          break;
      }
    }

    return _Panel(
      screenW: w,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: AppMetrics.s(w, 40),
            height: AppMetrics.s(w, 40),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _tint(v).withValues(alpha: 0.16),
            ),
            child: Icon(
              t.online ? Icons.eco_rounded : Icons.cloud_off_rounded,
              color: _tint(v),
              size: AppMetrics.s(w, 21),
            ),
          ),
          SizedBox(width: AppMetrics.s(w, 12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  plantName,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 11),
                    color: DashColours.inkMuted,
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 2)),
                Text(
                  headline,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 17),
                    fontWeight: FontWeight.w800,
                    color: _tint(v),
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 5)),
                Text(
                  because,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 11),
                    height: 1.45,
                    color: DashColours.inkSoft,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _readings(double w, DeviceTelemetry t) {
    final PlantSensors s = t.sensors;
    return _Panel(
      screenW: w,
      title: 'Live readings',
      child: Column(
        children: <Widget>[
          _ReadingRow(
            screenW: w,
            icon: Icons.water_drop_rounded,
            label: 'Soil moisture',
            value: '${s.soilMoisture.toStringAsFixed(0)}%',
            range: 'Comfortable between 35% and 75%',
            fill: (s.soilMoisture / 100).clamp(0.0, 1.0),
            verdict: t.loaded ? _band(s.soilMoisture, 35, 75) : _Verdict.unknown,
            note: s.soilMoisture < 35
                ? 'Dry. The pump runs automatically once it drops below the '
                    'threshold set on the board.'
                : null,
          ),
          _ReadingRow(
            screenW: w,
            icon: Icons.thermostat_rounded,
            label: 'Temperature',
            value: '${s.temperature.toStringAsFixed(1)}\u00B0C',
            range: 'Comfortable between 18\u00B0C and 32\u00B0C',
            fill: (s.temperature / 45).clamp(0.0, 1.0),
            verdict: t.loaded ? _band(s.temperature, 18, 32) : _Verdict.unknown,
          ),
          _ReadingRow(
            screenW: w,
            icon: Icons.cloud_rounded,
            label: 'Humidity',
            value: '${s.humidity.toStringAsFixed(0)}%',
            range: 'Comfortable between 40% and 80%',
            fill: (s.humidity / 100).clamp(0.0, 1.0),
            verdict: t.loaded ? _band(s.humidity, 40, 80) : _Verdict.unknown,
            last: true,
          ),
        ],
      ),
    );
  }

  Widget _supplies(double w, DeviceTelemetry t) {
    final int? days = t.water.daysRemaining;
    return _Panel(
      screenW: w,
      title: 'Water and power',
      child: Column(
        children: <Widget>[
          _ReadingRow(
            screenW: w,
            icon: Icons.opacity_rounded,
            label: 'Water tank',
            value: t.water.litres >= 10 ? 'OK' : 'Low',
            range: days == null
                ? 'The float switch reports full or low, not a level'
                : 'About $days day${days == 1 ? '' : 's'} left at the '
                    'current rate',
            fill: (t.water.levelPercent / 100).clamp(0.0, 1.0),
            verdict: t.water.isLow ? _Verdict.bad : _Verdict.good,
            note: t.water.isLow
                ? 'The pump is blocked while the tank is low, so the plant '
                    'will not be watered until it is refilled.'
                : null,
          ),
          _ReadingRow(
            screenW: w,
            icon: Icons.battery_charging_full_rounded,
            label: 'Battery',
            value: '${t.power.batteryPercent.toStringAsFixed(0)}%',
            range: 'Low below 15%',
            fill: (t.power.batteryPercent / 100).clamp(0.0, 1.0),
            verdict: t.power.batteryOk ? _Verdict.good : _Verdict.bad,
            last: true,
          ),
        ],
      ),
    );
  }

  Widget _care(double w, DeviceTelemetry t) {
    final List<String> tips = <String>[];
    if (!t.loaded) {
      tips.add('Readings will appear here once the board reports in.');
    } else {
      if (t.sensors.soilMoisture < 35) {
        tips.add('Soil is dry. Check the tank is full so the pump can run.');
      } else if (t.sensors.soilMoisture > 80) {
        tips.add('Soil is very wet. Hold off watering and check drainage.');
      }
      if (t.sensors.temperature > 32) {
        tips.add('It is hot. Move the plant out of direct afternoon sun.');
      } else if (t.sensors.temperature < 18 && t.sensors.temperature > 0) {
        tips.add('It is cool. Growth slows and the soil stays wet longer.');
      }
      if (t.sensors.humidity < 40) {
        tips.add('Air is dry. Misting or a tray of water nearby helps.');
      }
      if (t.water.isLow) tips.add('Refill the water tank.');
      if (!t.power.batteryOk) tips.add('Battery is low. Plug in the USB-C charger.');
      if (tips.isEmpty) {
        tips.add('Nothing needs doing. Everything is inside its range.');
      }
    }

    return _Panel(
      screenW: w,
      title: 'What to do',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final String tip in tips)
            Padding(
              padding: EdgeInsets.only(bottom: AppMetrics.s(w, 8)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: EdgeInsets.only(top: AppMetrics.s(w, 5)),
                    child: Container(
                      width: AppMetrics.s(w, 5),
                      height: AppMetrics.s(w, 5),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: DashColours.accent,
                      ),
                    ),
                  ),
                  SizedBox(width: AppMetrics.s(w, 9)),
                  Expanded(
                    child: Text(
                      tip,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 11.5),
                        height: 1.45,
                        color: DashColours.inkSoft,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _device(double w, DeviceTelemetry t) {
    final DeviceService svc = DeviceService.instance;
    return _Panel(
      screenW: w,
      title: 'Device',
      child: Column(
        children: <Widget>[
          _factRow(w, 'Device ID',
              t.deviceId.isEmpty ? 'Not paired' : t.deviceId),
          _factRow(w, 'Link',
              svc.offlineMode ? 'Bluetooth (offline)' : 'Wi-Fi to cloud'),
          _factRow(w, 'Last reading', t.lastSeenLabel),
          // Raw sensor count, for calibrating the board's dry/wet
          // thresholds (dry above 1800, wet below 1200).
          _factRow(
            w,
            'Soil sensor raw',
            t.sensors.soilRaw < 0
                ? 'Not sent'
                : t.sensors.soilRaw.toStringAsFixed(0),
          ),
          _factRow(w, 'Status', t.online ? 'Reporting' : 'Silent', last: true),
        ],
      ),
    );
  }

  Widget _factRow(double w, String label, String value, {bool last = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppMetrics.s(w, 10)),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 11.5),
                color: DashColours.inkMuted,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 11.5),
              fontWeight: FontWeight.w700,
              color: DashColours.ink,
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  //  Judgement
  // -----------------------------------------------------------------

  /// Inside the band is good; within 15% of its width outside is a warning;
  /// further than that is bad. One rule for every reading, so the colours
  /// mean the same thing on every row.
  static _Verdict _band(double v, double low, double high) {
    if (v >= low && v <= high) return _Verdict.good;
    final double slack = (high - low) * 0.15;
    if (v >= low - slack && v <= high + slack) return _Verdict.watch;
    return _Verdict.bad;
  }

  _Verdict _overall(DeviceTelemetry t) {
    if (!t.loaded) return _Verdict.unknown;
    final List<_Verdict> all = <_Verdict>[
      _band(t.sensors.soilMoisture, 35, 75),
      _band(t.sensors.temperature, 18, 32),
      _band(t.sensors.humidity, 40, 80),
      t.water.isLow ? _Verdict.bad : _Verdict.good,
      t.power.batteryOk ? _Verdict.good : _Verdict.bad,
    ];
    if (all.contains(_Verdict.bad)) return _Verdict.bad;
    if (all.contains(_Verdict.watch)) return _Verdict.watch;
    return _Verdict.good;
  }

  static Color _tint(_Verdict v) {
    switch (v) {
      case _Verdict.good:
        return DashColours.good;
      case _Verdict.watch:
        return DashColours.warn;
      case _Verdict.bad:
        return DashColours.bad;
      case _Verdict.unknown:
        return DashColours.inkMuted;
    }
  }
}

// ---------------------------------------------------------------------------
//  Pieces
// ---------------------------------------------------------------------------

class _Panel extends StatelessWidget {
  const _Panel({required this.screenW, required this.child, this.title});

  final double screenW;
  final Widget child;
  final String? title;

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title!,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(screenW, 13),
                fontWeight: FontWeight.w800,
                color: DashColours.ink,
              ),
            ),
            SizedBox(height: AppMetrics.s(screenW, 12)),
          ],
          child,
        ],
      ),
    );
  }
}

/// One reading: what it is, what it says, what range it is judged against,
/// and a bar so the position is readable without doing the arithmetic.
class _ReadingRow extends StatelessWidget {
  const _ReadingRow({
    required this.screenW,
    required this.icon,
    required this.label,
    required this.value,
    required this.range,
    required this.fill,
    required this.verdict,
    this.note,
    this.last = false,
  });

  final double screenW;
  final IconData icon;
  final String label;
  final String value;
  final String range;
  final double fill;
  final _Verdict verdict;
  final String? note;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    final Color tint = PlantDetailsScreen._tint(verdict);

    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : AppMetrics.s(w, 16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: AppMetrics.s(w, 16), color: tint),
              SizedBox(width: AppMetrics.s(w, 8)),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 12.5),
                    fontWeight: FontWeight.w600,
                    color: DashColours.ink,
                  ),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 15),
                  fontWeight: FontWeight.w800,
                  color: tint,
                ),
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(w, 8)),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppMetrics.s(w, 4)),
            child: LinearProgressIndicator(
              value: fill,
              minHeight: AppMetrics.s(w, 6),
              backgroundColor: DashColours.cardSoft,
              valueColor: AlwaysStoppedAnimation<Color>(tint),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 6)),
          Text(
            range,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 10),
              color: DashColours.inkMuted,
            ),
          ),
          if (note != null) ...<Widget>[
            SizedBox(height: AppMetrics.s(w, 6)),
            Container(
              padding: EdgeInsets.all(AppMetrics.s(w, 9)),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 9)),
              ),
              child: Text(
                note!,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 10.5),
                  height: 1.4,
                  color: DashColours.inkSoft,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
