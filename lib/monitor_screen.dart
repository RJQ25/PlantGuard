import 'package:flutter/material.dart';

import 'app_drawer.dart';
import 'app_shell.dart';
import 'app_ui.dart';
import 'connect_screen.dart' show ConnectColours;
import 'dashboard_screen.dart' show HoldToWaterButton;
import 'device_service.dart';
import 'telemetry_service.dart';

enum MonitorKind { water, power }

/// Water Monitor and Battery Monitor are the same screen with different
/// numbers in it - same header, same two-column hero, same pair of stat
/// cards. Building them as one parameterised screen rather than two files
/// means a layout fix lands on both, which is what you want when they are
/// meant to look identical.
class MonitorScreen extends StatelessWidget {
  const MonitorScreen({super.key, required this.kind});

  final MonitorKind kind;

  static Route<void> water() =>
      slideSideRoute<void>(const MonitorScreen(kind: MonitorKind.water));

  static Route<void> power() =>
      slideSideRoute<void>(const MonitorScreen(kind: MonitorKind.power));

  bool get _isWater => kind == MonitorKind.water;
  String get _title => _isWater ? 'Water Monitor' : 'Battery Monitor';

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
          bottom: false,
        child: ValueListenableBuilder<DeviceTelemetry>(
          valueListenable: tel.telemetry,
          builder: (BuildContext context, DeviceTelemetry t, Widget? _) {
            return ValueListenableBuilder<int>(
              valueListenable: tel.clock,
              builder: (BuildContext context, int _, Widget? _) {
                return Column(
                  children: <Widget>[
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(side, 8, side, 18),
                        children: <Widget>[
                          _header(context, w, t),
                          SizedBox(height: AppMetrics.s(w, 14)),
                          _hero(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          _statCards(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          _detailRows(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          if (_isWater) ...<Widget>[
                            _waterNow(w, t),
                            SizedBox(height: AppMetrics.s(w, 12)),
                            _soilTrend(w, t),
                          ] else
                            _powerSource(w, t),
                          SizedBox(height: AppMetrics.s(w, 12)),
                          _tips(w, t),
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
        ),
      ),
      ),
    );
  }

  // -----------------------------------------------------------------

  Widget _header(BuildContext context, double w, DeviceTelemetry t) {
    return Row(
      children: <Widget>[
        PressableScale(
          pressedScale: 0.88,
          onTap: () => Navigator.of(context).pop(),
          child: Icon(
            Icons.arrow_back_rounded,
            size: AppMetrics.s(w, 22),
            color: Colors.white,
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 12)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _title,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 19),
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 2)),
              LiveDot(
                screenW: w,
                online: t.online,
                label: t.lastSeenLabel,
                dark: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _hero(double w, DeviceTelemetry t) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: AppMetrics.s(w, 130),
          child: _isWater
              ? _TankGraphic(screenW: w, percent: t.water.levelPercent)
              : _BatteryGraphic(
                  screenW: w,
                  percent: t.power.batteryPercent,
                  ok: t.power.batteryOk,
                ),
        ),
        SizedBox(width: AppMetrics.s(w, 12)),
        Expanded(
          child: Column(
            children: _isWater
                ? <Widget>[
                    _MiniCard(
                      screenW: w,
                      tint: const Color(0xFF3987E5),
                      label: 'Current Level',
                      value: '${t.water.litres.toStringAsFixed(1)} Litres',
                    ),
                    SizedBox(height: AppMetrics.s(w, 8)),
                    _MiniCard(
                      screenW: w,
                      tint: const Color(0xFF199E70),
                      label: 'Water Remaining',
                      value:
                          '${t.water.levelPercent.toStringAsFixed(0)}% of tank',
                    ),
                    SizedBox(height: AppMetrics.s(w, 8)),
                    _MiniCard(
                      screenW: w,
                      tint: const Color(0xFFD95926),
                      label: 'Estimated Empty',
                      // null rather than a fabricated number when the tank
                      // is not actually draining - "0 days" would read as an
                      // emergency and "999 days" as nonsense.
                      value: t.water.daysRemaining == null
                          ? 'Not draining'
                          : '${t.water.daysRemaining} days',
                    ),
                  ]
                : <Widget>[
                    _MiniCard(
                      screenW: w,
                      tint: const Color(0xFF199E70),
                      label: 'Battery Level',
                      value: '${t.power.batteryPercent.toStringAsFixed(0)}%',
                    ),
                    SizedBox(height: AppMetrics.s(w, 8)),
                    _MiniCard(
                      screenW: w,
                      tint: const Color(0xFF3987E5),
                      label: 'Condition',
                      value: t.loaded ? t.power.label : 'Waiting',
                    ),
                    SizedBox(height: AppMetrics.s(w, 8)),
                    _MiniCard(
                      screenW: w,
                      tint: const Color(0xFFD95926),
                      label: 'Board',
                      value: t.online ? 'Reporting' : 'Not reporting',
                    ),
                  ],
          ),
        ),
      ],
    );
  }

  Widget _statCards(double w, DeviceTelemetry t) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: _StatCard(
            screenW: w,
            title: _isWater ? 'Consumption' : 'Battery',
            accent: const Color(0xFFFF8A65),
            rows: _isWater
                ? <List<String>>[
                    <String>['Today', '${t.water.litresToday.toStringAsFixed(1)} L'],
                    <String>['Per day', '${t.water.litresPerDay.toStringAsFixed(1)} L'],
                    <String>['Capacity', '${t.water.capacityLitres.toStringAsFixed(0)} L'],
                  ]
                : <List<String>>[
                    <String>['Level', '${t.power.batteryPercent.toStringAsFixed(0)}%'],
                    <String>['Condition', t.power.label],
                    <String>['Low alert', 'Below 15%'],
                  ],
          ),
        ),
        SizedBox(width: AppMetrics.s(w, 10)),
        Expanded(
          child: _StatCard(
            screenW: w,
            title: _isWater ? 'Tank Status' : 'System Status',
            accent: const Color(0xFF9BE15D),
            rows: _isWater
                ? <List<String>>[
                    <String>['Level', '${t.water.levelPercent.toStringAsFixed(0)}%'],
                    <String>['State', t.water.isLow ? 'Low' : 'Healthy'],
                    <String>['Device', t.online ? 'Online' : 'Offline'],
                  ]
                : <List<String>>[
                    <String>['Device', t.online ? 'Online' : 'Offline'],
                    <String>['Link', DeviceService.instance.offlineMode ? 'Bluetooth' : 'Wi-Fi'],
                    <String>['Pump', t.controls.pump ? 'Running' : 'Off'],
                  ],
          ),
        ),
      ],
    );
  }

  // -----------------------------------------------------------------
  //  Extra cards - the screens used to end half-way down with nothing
  //  below. These add things you can act on, not filler.
  // -----------------------------------------------------------------

  Widget _sectionCard(double w, {required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(AppMetrics.s(w, 14)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 13),
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 10)),
          child,
        ],
      ),
    );
  }

  /// Water the plant from here too - you came to this screen to check the
  /// tank, and topping the plant up is the obvious next thing.
  Widget _waterNow(double w, DeviceTelemetry t) {
    return _sectionCard(
      w,
      title: 'Water now',
      child: HoldToWaterButton(
        screenW: w,
        enabled: t.online && !t.water.isLow,
        disabledLabel:
            !t.online ? 'Device offline' : 'Tank empty - refill first',
        onChanged: (bool on) => TelemetryService.instance.setPump(on),
      ),
    );
  }

  /// Soil moisture over the readings kept today, so you can see the tank
  /// actually doing its job: a dip, then a rise after each watering.
  Widget _soilTrend(double w, DeviceTelemetry t) {
    final List<double> values = t.today
        .map((TelemetrySample s) => s.sensors.soilMoisture)
        .toList();
    return _sectionCard(
      w,
      title: 'Soil moisture today',
      child: values.length < 2
          ? Padding(
              padding: EdgeInsets.symmetric(vertical: AppMetrics.s(w, 18)),
              child: Center(
                child: Text(
                  'Collecting readings...',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 11.5),
                    color: DashColours.inkMuted,
                  ),
                ),
              ),
            )
          : SizedBox(
              height: AppMetrics.s(w, 90),
              width: double.infinity,
              child: CustomPaint(painter: _SparkPainter(values)),
            ),
    );
  }

  /// What the board is running on right now.
  Widget _powerSource(double w, DeviceTelemetry t) {
    final bool hasBattery = t.loaded && t.power.batteryPercent > 0;
    return _sectionCard(
      w,
      title: 'Power source',
      child: Row(
        children: <Widget>[
          Icon(
            hasBattery ? Icons.battery_std_rounded : Icons.power_rounded,
            color: DashColours.accent,
            size: AppMetrics.s(w, 28),
          ),
          SizedBox(width: AppMetrics.s(w, 12)),
          Expanded(
            child: Text(
              !t.loaded
                  ? 'Waiting for the device...'
                  : hasBattery
                      ? 'Running on the backup battery. Plug the charger '
                          'into the board to keep it topped up.'
                      : 'No battery detected - running on USB / wall '
                          'power. The 0% reading is normal without a '
                          'battery connected.',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 11.5),
                height: 1.4,
                color: DashColours.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tips(double w, DeviceTelemetry t) {
    final List<String> tips = _isWater
        ? <String>[
            t.water.isLow
                ? 'The tank is low - refill it now. The pump is blocked '
                    'until it is refilled, so it can never run dry.'
                : 'Tank is fine. The level sensor sits on the outside of '
                    'the tank and only reports above / below its mark.',
            'When the soil is dry the pump waters in short 1-second '
                'pulses so the water can soak in.',
            'Hold "Water now" for a manual top-up. It stops when you let '
                'go, or after 15 seconds.',
          ]
        : <String>[
            'The battery is a backup for power cuts - day to day the '
                'board runs on its charger.',
            'Battery is reported low below 15%. Charge it through the '
                'USB-C port on the charger board.',
            'Unplug the laptop USB before using battery power, so two '
                'power sources are never connected at once.',
          ];
    return _sectionCard(
      w,
      title: 'Tips',
      child: Column(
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
                      width: AppMetrics.s(w, 6),
                      height: AppMetrics.s(w, 6),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: DashColours.accent,
                      ),
                    ),
                  ),
                  SizedBox(width: AppMetrics.s(w, 10)),
                  Expanded(
                    child: Text(
                      tip,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 11.5),
                        height: 1.4,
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

  Widget _detailRows(double w, DeviceTelemetry t) {
    final List<List<String>> rows = _isWater
        ? <List<String>>[
            <String>['Water level', '${t.water.levelPercent.toStringAsFixed(0)}%'],
            <String>['Litres in tank', t.water.litres.toStringAsFixed(1)],
            <String>['Soil moisture', '${t.sensors.soilMoisture.toStringAsFixed(0)}%'],
          ]
        : <List<String>>[
            <String>['Battery charge', '${t.power.batteryPercent.toStringAsFixed(0)}%'],
            <String>['How to charge', 'USB-C on the charger board'],
            <String>['Last reading', t.lastSeenLabel],
          ];

    return Container(
      padding: EdgeInsets.all(AppMetrics.s(w, 4)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Column(
        children: <Widget>[
          for (int i = 0; i < rows.length; i++)
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppMetrics.s(w, 12),
                vertical: AppMetrics.s(w, 12),
              ),
              decoration: BoxDecoration(
                border: i == rows.length - 1
                    ? null
                    : const Border(
                        bottom: BorderSide(color: Color(0x1AFFFFFF)),
                      ),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      rows[i][0],
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 12),
                        color: DashColours.inkSoft,
                      ),
                    ),
                  ),
                  Text(
                    rows[i][1],
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 12.5),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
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

// ===========================================================================
//  Graphics
// ===========================================================================

class _TankGraphic extends StatelessWidget {
  const _TankGraphic({required this.screenW, required this.percent});

  final double screenW;
  final double percent;

  @override
  Widget build(BuildContext context) {
    final double h = AppMetrics.s(screenW, 186);
    final double r = AppMetrics.s(screenW, 20);
    final double fill = (percent / 100).clamp(0.0, 1.0).toDouble();

    return Container(
      height: h,
      decoration: BoxDecoration(
        color: const Color(0xFFE6F0DE),
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: const Color(0xFFD3E2C8), width: 2),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(r - 2),
        child: Stack(
          children: <Widget>[
            // Fill grows from the bottom, animated so a refill reads as a
            // change rather than a jump.
            Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedFractionallySizedBox(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOut,
                heightFactor: fill == 0 ? 0.001 : fill,
                widthFactor: 1,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[Color(0xFF6FC2F0), Color(0xFF2E86C8)],
                    ),
                  ),
                ),
              ),
            ),
            Center(
              child: Text(
                '${percent.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(screenW, 30),
                  fontWeight: FontWeight.w800,
                  color: fill > 0.55 ? Colors.white : const Color(0xFF17405E),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A battery cell, the same height as the tank so both monitors keep one
/// layout. The fill turns amber when it is getting low and red at the
/// firmware's low-battery line.
class _BatteryGraphic extends StatelessWidget {
  const _BatteryGraphic({
    required this.screenW,
    required this.percent,
    required this.ok,
  });

  final double screenW;
  final double percent;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final double r = AppMetrics.s(screenW, 20);
    final double fill = (percent / 100).clamp(0.0, 1.0).toDouble();
    final List<Color> colours = !ok
        ? const <Color>[Color(0xFFF08A6F), Color(0xFFC8442E)]
        : percent < 40
            ? const <Color>[Color(0xFFF5C76A), Color(0xFFD9962B)]
            : const <Color>[Color(0xFF8BD66B), Color(0xFF3E9A2A)];
    final Color ink = fill > 0.55 ? Colors.white : const Color(0xFF2C4A1E);

    return SizedBox(
      height: AppMetrics.s(screenW, 186),
      child: Column(
        children: <Widget>[
          // The terminal nub on top.
          Container(
            width: AppMetrics.s(screenW, 44),
            height: AppMetrics.s(screenW, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFD3E2C8),
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppMetrics.s(screenW, 5)),
              ),
            ),
          ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFE6F0DE),
                borderRadius: BorderRadius.circular(r),
                border: Border.all(color: const Color(0xFFD3E2C8), width: 2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(r - 2),
                child: Stack(
                  children: <Widget>[
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: AnimatedFractionallySizedBox(
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeOut,
                        heightFactor: fill == 0 ? 0.001 : fill,
                        widthFactor: 1,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 400),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: colours,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            ok
                                ? Icons.bolt_rounded
                                : Icons.battery_alert_rounded,
                            size: AppMetrics.s(screenW, 22),
                            color: ink,
                          ),
                          Text(
                            '${percent.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(screenW, 30),
                              fontWeight: FontWeight.w800,
                              color: ink,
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
        ],
      ),
    );
  }
}

// ===========================================================================
//  Cards
// ===========================================================================

class _MiniCard extends StatelessWidget {
  const _MiniCard({
    required this.screenW,
    required this.tint,
    required this.label,
    required this.value,
  });

  final double screenW;
  final Color tint;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: AppMetrics.s(screenW, 11),
        vertical: AppMetrics.s(screenW, 10),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 12)),
        border: Border.all(color: ConnectColours.chipStroke),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: AppMetrics.s(screenW, 8),
            height: AppMetrics.s(screenW, 8),
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
          ),
          SizedBox(width: AppMetrics.s(screenW, 8)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(screenW, 9.5),
                    color: ConnectColours.muted,
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(screenW, 13),
                    fontWeight: FontWeight.w700,
                    color: ConnectColours.ink,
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

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.screenW,
    required this.title,
    required this.accent,
    required this.rows,
  });

  final double screenW;
  final String title;
  final Color accent;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    // Frosted like every other card, with the Figma's accent kept as a
    // thin bar and dot. A solid red block read as an error even when every
    // number in it was fine.
    return Container(
      padding: EdgeInsets.all(AppMetrics.s(screenW, 12)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 14)),
        // Uniform border: Flutter refuses a rounded border whose sides
        // differ in colour, so the accent is drawn as its own bar below.
        border: Border.all(color: DashColours.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: AppMetrics.s(screenW, 28),
            height: 3,
            margin: EdgeInsets.only(bottom: AppMetrics.s(screenW, 8)),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            children: <Widget>[
              Container(
                width: AppMetrics.s(screenW, 8),
                height: AppMetrics.s(screenW, 8),
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              SizedBox(width: AppMetrics.s(screenW, 6)),
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(screenW, 11.5),
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          SizedBox(height: AppMetrics.s(screenW, 8)),
          for (final List<String> r in rows)
            Padding(
              padding: EdgeInsets.only(bottom: AppMetrics.s(screenW, 5)),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      r[0],
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(screenW, 10),
                        color: const Color(0xCCFFFFFF),
                      ),
                    ),
                  ),
                  Text(
                    r[1],
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(screenW, 10.5),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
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


/// A minimal 0-100 line for the soil trend card.
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values);

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint grid = Paint()
      ..color = const Color(0x1AFFFFFF)
      ..strokeWidth = 1;
    for (int i = 0; i <= 2; i++) {
      final double y = size.height * i / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final Path line = Path();
    for (int i = 0; i < values.length; i++) {
      final double x = size.width * i / (values.length - 1);
      final double y =
          size.height * (1 - (values[i].clamp(0.0, 100.0) / 100.0));
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = SeriesColours.moisture
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) => old.values != values;
}
