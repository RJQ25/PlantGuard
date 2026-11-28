import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import 'activity_log.dart';
import 'app_shell.dart';
import 'app_ui.dart';
import 'settings_screen.dart' show confirmDialog;
import 'telemetry_service.dart';

/// What the app is telling you about, and how loudly.
enum NoticeLevel { info, good, warning, critical }

@immutable
class Notice {
  const Notice({
    required this.title,
    required this.body,
    required this.level,
    required this.at,
  });

  final String title;
  final String body;
  final NoticeLevel level;
  final DateTime at;
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  static Route<void> route() =>
      slideSideRoute<void>(const NotificationsScreen());

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(ActivityLog.instance.load());
    unawaited(ActivityLog.instance.markSeen());
  }

  @override
  void dispose() {
    // Anything that arrived while the screen was open has been seen too.
    unawaited(ActivityLog.instance.markSeen());
    super.dispose();
  }

  /// "Right now": derived from the current telemetry, so these always match
  /// the board. The history underneath comes from ActivityLog.
  List<Notice> _build(DeviceTelemetry t) {
    final DateTime now = DateTime.now();
    final List<Notice> out = <Notice>[];

    if (!t.online) {
      out.add(Notice(
        title: 'Device offline',
        body: 'No readings since ${t.lastSeenLabel.toLowerCase()}. Check the '
            'board has power and is in range of your Wi-Fi.',
        level: NoticeLevel.critical,
        at: now,
      ));
    }

    if (t.water.isLow) {
      out.add(Notice(
        title: 'Water tank is low',
        body: 'Only ${t.water.litres.toStringAsFixed(1)} litres left'
            '${t.water.daysRemaining == null ? '' : ', about '
                '${t.water.daysRemaining} days at the current rate'}.',
        level: NoticeLevel.warning,
        at: now,
      ));
    }

    if (t.loaded && t.sensors.soilMoisture < 35) {
      out.add(Notice(
        title: 'Your PlantGuard is thirsty',
        body: 'Soil moisture is down to '
            '${t.sensors.soilMoisture.toStringAsFixed(0)}%. Start the pump '
            'from the dashboard, or wait for the next automatic cycle.',
        level: NoticeLevel.warning,
        at: now,
      ));
    }

    if (!t.power.batteryOk) {
      out.add(Notice(
        title: 'Battery running low',
        body: 'The battery is at '
            '${t.power.batteryPercent.toStringAsFixed(0)}%. If it runs flat '
            'the board stops reporting. Plug a USB-C charger into the '
            'charging board.',
        level: NoticeLevel.warning,
        at: now,
      ));
    }

    if (out.isEmpty && t.loaded) {
      out.add(Notice(
        title: 'Everything looks good',
        body: 'Your plant is in range on every reading. Nothing needs you '
            'right now.',
        level: NoticeLevel.good,
        at: now,
      ));
    }

    return out;
  }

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
            final List<Notice> notices = _build(t);

            return Column(
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                  child: Row(
                    children: <Widget>[
                      PressableScale(
                        pressedScale: 0.88,
                        onTap: () => Navigator.of(context).pop(),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          size: AppMetrics.s(w, 22),
                          color: DashColours.ink,
                        ),
                      ),
                      SizedBox(width: AppMetrics.s(w, 12)),
                      Text(
                        'Notification',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 18),
                          fontWeight: FontWeight.w800,
                          color: DashColours.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 14)),
                Expanded(
                  child: ValueListenableBuilder<List<ActivityEvent>>(
                    valueListenable: ActivityLog.instance.events,
                    builder: (BuildContext context, List<ActivityEvent> ev,
                        Widget? _) {
                      final List<Widget> rows = <Widget>[
                        _label(w, 'Right now'),
                        for (final Notice n in notices) _row(w, n),
                        if (notices.isEmpty)
                          _empty(w, 'Waiting for the first reading.'),
                        SizedBox(height: AppMetrics.s(w, 8)),
                        Row(
                          children: <Widget>[
                            Expanded(child: _label(w, 'Activity')),
                            if (ev.isNotEmpty)
                              PressableScale(
                                pressedScale: 0.9,
                                onTap: () async {
                                  final bool ok = await confirmDialog(
                                    context,
                                    message: 'Clear the activity history on '
                                        'this phone?',
                                    confirmLabel: 'Clear',
                                  );
                                  if (ok) await ActivityLog.instance.clear();
                                },
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    bottom: AppMetrics.s(w, 10),
                                  ),
                                  child: Text(
                                    'Clear',
                                    style: TextStyle(
                                      fontFamily: 'Inter',
                                      fontSize: AppMetrics.s(w, 11),
                                      fontWeight: FontWeight.w700,
                                      color: DashColours.accent,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (ev.isEmpty)
                          _empty(
                            w,
                            'Watering, tank and connection events will show '
                            'up here while the app is running.',
                          ),
                      ];
                      String? lastDay;
                      for (final ActivityEvent e in ev) {
                        final String day = dayLabel(e.at);
                        if (day != lastDay) {
                          rows.add(_day(w, day));
                          lastDay = day;
                        }
                        rows.add(_eventRow(w, e));
                      }
                      return ListView(
                        padding: EdgeInsets.fromLTRB(side, 0, side, 20),
                        children: rows,
                      );
                    },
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

  Widget _label(double w, String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 10)),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 12),
          fontWeight: FontWeight.w800,
          color: DashColours.ink,
        ),
      ),
    );
  }

  Widget _day(double w, String text) {
    return Padding(
      padding: EdgeInsets.only(
        top: AppMetrics.s(w, 4),
        bottom: AppMetrics.s(w, 8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 11),
          fontWeight: FontWeight.w700,
          color: DashColours.inkMuted,
        ),
      ),
    );
  }

  Widget _empty(double w, String text) {
    return Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 12)),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 11),
          height: 1.45,
          color: DashColours.inkMuted,
        ),
      ),
    );
  }

  Widget _eventRow(double w, ActivityEvent e) {
    return Container(
      margin: EdgeInsets.only(bottom: AppMetrics.s(w, 8)),
      padding: EdgeInsets.all(AppMetrics.s(w, 12)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: AppMetrics.s(w, 32),
            height: AppMetrics.s(w, 32),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: e.tint.withValues(alpha: 0.16),
            ),
            child: Icon(e.icon, size: AppMetrics.s(w, 17), color: e.tint),
          ),
          SizedBox(width: AppMetrics.s(w, 11)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        e.title,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 12.5),
                          fontWeight: FontWeight.w700,
                          color: DashColours.ink,
                        ),
                      ),
                    ),
                    Text(
                      clockLabel(e.at),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 10),
                        color: DashColours.inkMuted,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: AppMetrics.s(w, 3)),
                Text(
                  e.body,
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

  Widget _row(double w, Notice n) {
    // Icon AND wording carry the level, never the colour on its own.
    final IconData icon;
    final Color tint;
    switch (n.level) {
      case NoticeLevel.critical:
        icon = Icons.error_outline_rounded;
        tint = DashColours.bad;
      case NoticeLevel.warning:
        icon = Icons.warning_amber_rounded;
        tint = DashColours.warn;
      case NoticeLevel.good:
        icon = Icons.check_circle_outline_rounded;
        tint = DashColours.good;
      case NoticeLevel.info:
        icon = Icons.info_outline_rounded;
        tint = DashColours.accent;
    }

    return Container(
      margin: EdgeInsets.only(bottom: AppMetrics.s(w, 10)),
      padding: EdgeInsets.all(AppMetrics.s(w, 12)),
      decoration: BoxDecoration(
        color: DashColours.card,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: DashColours.stroke),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: AppMetrics.s(w, 32),
            height: AppMetrics.s(w, 32),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: DashColours.cardSoft,
            ),
            child: Icon(icon, size: AppMetrics.s(w, 18), color: tint),
          ),
          SizedBox(width: AppMetrics.s(w, 11)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  n.title,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 12.5),
                    fontWeight: FontWeight.w700,
                    color: DashColours.ink,
                  ),
                ),
                SizedBox(height: AppMetrics.s(w, 3)),
                Text(
                  n.body,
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
}
