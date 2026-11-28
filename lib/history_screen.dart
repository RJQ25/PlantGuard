import 'package:flutter/material.dart';

import 'app_shell.dart';
import 'app_ui.dart';
import 'settings_screen.dart';
import 'telemetry_service.dart';

// ===========================================================================
//  View History Data.
//
//  Reads the same `today` series the dashboard chart draws, but as a list,
//  because a chart answers "what is the trend" and a list answers "what was
//  it at four o'clock" - and the second question is the one you ask when
//  something has gone wrong.
//
//  WHERE THE DATA COMES FROM, AND ITS LIMIT
//  Over Wi-Fi the board appends a point every 15 minutes, so this goes back
//  as far as the database holds. Over Bluetooth the series is built in the
//  phone's memory while the app runs, so it starts empty and only covers
//  this session. The screen says which one you are looking at rather than
//  showing a short list as if it were the whole history.
// ===========================================================================

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  static Route<void> route() => slideSideRoute<void>(const HistoryScreen());

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  DateTime? _day;

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 20);

    return GreenScaffold(
      title: 'History Data',
      child: ValueListenableBuilder<DeviceTelemetry>(
        valueListenable: TelemetryService.instance.telemetry,
        builder: (BuildContext context, DeviceTelemetry t, Widget? _) {
          final List<TelemetrySample> all =
              t.today.reversed.toList(growable: false);
          final List<TelemetrySample> shown = _day == null
              ? all
              : all
                  .where((TelemetrySample s) =>
                      s.at.year == _day!.year &&
                      s.at.month == _day!.month &&
                      s.at.day == _day!.day)
                  .toList(growable: false);

          return ListView(
            padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 14), side, 28),
            children: <Widget>[
              Text(
                'Search Your Plant History',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 16),
                  fontWeight: FontWeight.w800,
                  color: SettingsColours.onField,
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 12)),
              _datePicker(w, all),
              SizedBox(height: AppMetrics.s(w, 14)),
              if (shown.isEmpty)
                _empty(w, all.isEmpty)
              else
                for (final TelemetrySample s in shown)
                  _SampleRow(screenW: w, sample: s),
            ],
          );
        },
      ),
    );
  }

  Widget _datePicker(double w, List<TelemetrySample> all) {
    final String label = _day == null
        ? 'All readings (${all.length})'
        : '${_day!.day}/${_day!.month}/${_day!.year}';

    return Row(
      children: <Widget>[
        Expanded(
          child: PressableScale(
            pressedScale: 0.97,
            onTap: () async {
              final DateTime now = DateTime.now();
              final DateTime? picked = await showDatePicker(
                context: context,
                initialDate: _day ?? now,
                firstDate: now.subtract(const Duration(days: 365)),
                lastDate: now,
                builder: (BuildContext ctx, Widget? child) => Theme(
                  data: Theme.of(ctx).copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: Color(0xFF4A8C1F),
                      onPrimary: Colors.white,
                      surface: Colors.white,
                      onSurface: Color(0xFF15240F),
                    ),
                  ),
                  child: child ?? const SizedBox.shrink(),
                ),
              );
              if (picked != null && mounted) setState(() => _day = picked);
            },
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppMetrics.s(w, 14),
                vertical: AppMetrics.s(w, 13),
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 12)),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.calendar_today_rounded,
                    size: AppMetrics.s(w, 15),
                    color: const Color(0xFF4A8C1F),
                  ),
                  SizedBox(width: AppMetrics.s(w, 9)),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 12.5),
                        fontWeight: FontWeight.w600,
                        color: SettingsColours.sheetInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_day != null) ...<Widget>[
          SizedBox(width: AppMetrics.s(w, 8)),
          PressableScale(
            pressedScale: 0.88,
            onTap: () {
              setState(() => _day = null);
            },
            child: Container(
              padding: EdgeInsets.all(AppMetrics.s(w, 12)),
              decoration: BoxDecoration(
                color: SettingsColours.row,
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 12)),
                border: Border.all(color: SettingsColours.rowEdge),
              ),
              child: Icon(
                Icons.close_rounded,
                size: AppMetrics.s(w, 16),
                color: SettingsColours.onField,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _empty(double w, bool nothingAtAll) {
    return Container(
      padding: EdgeInsets.all(AppMetrics.s(w, 20)),
      decoration: BoxDecoration(
        color: SettingsColours.row,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: SettingsColours.rowEdge),
      ),
      child: Column(
        children: <Widget>[
          Icon(
            Icons.timeline_rounded,
            size: AppMetrics.s(w, 30),
            color: SettingsColours.onFieldFaint,
          ),
          SizedBox(height: AppMetrics.s(w, 10)),
          Text(
            nothingAtAll ? 'No readings yet' : 'Nothing on that day',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 13.5),
              fontWeight: FontWeight.w700,
              color: SettingsColours.onField,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 5)),
          Text(
            nothingAtAll
                ? 'History fills up as the board reports. Over Wi-Fi it '
                    'keeps a point every 15 minutes; over Bluetooth it is '
                    'collected while the app is open.'
                : 'Try another date, or clear the filter to see everything.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 10.5),
              height: 1.5,
              color: SettingsColours.onFieldFaint,
            ),
          ),
        ],
      ),
    );
  }
}

/// One stored reading.
///
/// Tinted by soil moisture, because that is the number this whole project
/// exists to act on - a row you can triage by colour before reading it.
class _SampleRow extends StatelessWidget {
  const _SampleRow({required this.screenW, required this.sample});

  final double screenW;
  final TelemetrySample sample;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    final double m = sample.sensors.soilMoisture;
    final Color tint = m < 25
        ? DashColours.bad
        : (m < 35 ? DashColours.warn : DashColours.good);
    final String state = m < 25 ? 'Dry' : (m < 35 ? 'Getting dry' : 'Healthy');

    final DateTime at = sample.at;
    final int h12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final String time =
        '$h12:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';

    return Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 9)),
      child: Container(
        padding: EdgeInsets.all(AppMetrics.s(w, 12)),
        decoration: BoxDecoration(
          color: SettingsColours.row,
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 13)),
          border: Border.all(color: SettingsColours.rowEdge),
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: AppMetrics.s(w, 36),
              height: AppMetrics.s(w, 36),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tint.withValues(alpha: 0.22),
                border: Border.all(color: tint.withValues(alpha: 0.6)),
              ),
              child: Icon(
                Icons.water_drop_rounded,
                size: AppMetrics.s(w, 17),
                color: tint,
              ),
            ),
            SizedBox(width: AppMetrics.s(w, 11)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    state,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 13),
                      fontWeight: FontWeight.w700,
                      color: SettingsColours.onField,
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 2)),
                  Text(
                    '${at.day}/${at.month}  -  $time',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 10),
                      color: SettingsColours.onFieldFaint,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  '${m.toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 16),
                    fontWeight: FontWeight.w800,
                    color: tint,
                  ),
                ),
                Text(
                  '${sample.sensors.temperature.toStringAsFixed(1)}\u00B0C  '
                  '${sample.sensors.humidity.toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 9.5),
                    color: SettingsColours.onFieldFaint,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
