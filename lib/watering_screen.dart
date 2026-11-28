import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'activity_log.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'settings_screen.dart';

// ===========================================================================
//  Automatic Watering - the schedule.
//
//  WHAT THIS DOES AND WHAT IT DOES NOT
//  The board already waters on its own: when the soil sensor reads dry and
//  the tank is not empty, the pump runs. That is a reflex, and it needs no
//  schedule.
//
//  This screen sets a TIMED watering on top of that reflex - "also water at
//  7am on Mon, Wed, Fri for 30 seconds". The schedule is kept on the phone
//  and sent to the board as a pump request when the time comes, which means
//  it only fires while the app is running.
//
//  That limitation is stated on the screen rather than hidden. Making the
//  board keep its own clock and schedule is a firmware change, and a setting
//  that silently does nothing overnight is worse than one that says so.
// ===========================================================================

class WateringSchedule {
  const WateringSchedule({
    this.enabled = false,
    this.hour = 7,
    this.minute = 0,
    this.days = const <bool>[true, false, true, false, true, false, false],
    this.seconds = 30,
  });

  final bool enabled;
  final int hour;
  final int minute;

  /// Monday first, matching how the Figma lists them.
  final List<bool> days;
  final int seconds;

  String get timeLabel {
    final int h12 = hour % 12 == 0 ? 12 : hour % 12;
    final String mm = minute.toString().padLeft(2, '0');
    return '$h12:$mm ${hour < 12 ? 'AM' : 'PM'}';
  }

  static const List<String> dayNames = <String>[
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
  ];

  String get daysLabel {
    final List<String> on = <String>[];
    for (int i = 0; i < 7; i++) {
      if (days[i]) on.add(dayNames[i]);
    }
    if (on.isEmpty) return 'No days selected';
    if (on.length == 7) return 'Every day';
    return on.join(', ');
  }

  WateringSchedule copyWith({
    bool? enabled,
    int? hour,
    int? minute,
    List<bool>? days,
    int? seconds,
  }) {
    return WateringSchedule(
      enabled: enabled ?? this.enabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      days: days ?? this.days,
      seconds: seconds ?? this.seconds,
    );
  }

  // Stored as one compact string rather than six keys, so a half-written
  // save cannot leave a schedule that is partly old and partly new.
  String encode() =>
      '${enabled ? 1 : 0}|$hour|$minute|${days.map((bool d) => d ? 1 : 0).join('')}|$seconds';

  static WateringSchedule decode(String? raw) {
    if (raw == null) return const WateringSchedule();
    try {
      final List<String> p = raw.split('|');
      if (p.length != 5 || p[3].length != 7) return const WateringSchedule();
      return WateringSchedule(
        enabled: p[0] == '1',
        hour: int.parse(p[1]).clamp(0, 23),
        minute: int.parse(p[2]).clamp(0, 59),
        days: p[3].split('').map((String c) => c == '1').toList(),
        seconds: int.parse(p[4]).clamp(5, 300),
      );
    } catch (_) {
      // A corrupt value should not take the screen down with it.
      return const WateringSchedule();
    }
  }

  static const String prefsKey = 'pg_watering_schedule';

  static Future<WateringSchedule> load() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      return decode(p.getString(prefsKey));
    } catch (_) {
      return const WateringSchedule();
    }
  }

  Future<void> save() async {
    final SharedPreferences p = await SharedPreferences.getInstance();
    await p.setString(prefsKey, encode());
  }
}

class WateringScreen extends StatefulWidget {
  const WateringScreen({super.key});

  static Route<void> route() => slideSideRoute<void>(const WateringScreen());

  @override
  State<WateringScreen> createState() => _WateringScreenState();
}

class _WateringScreenState extends State<WateringScreen> {
  WateringSchedule _s = const WateringSchedule();
  WateringSchedule _saved = const WateringSchedule();
  bool _loading = true;

  bool get _dirty => _s.encode() != _saved.encode();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final WateringSchedule s = await WateringSchedule.load();
    if (!mounted) return;
    setState(() {
      _s = s;
      _saved = s;
      _loading = false;
    });
  }

  Future<void> _pickTime() async {
    final TimeOfDay? t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _s.hour, minute: _s.minute),
      builder: (BuildContext ctx, Widget? child) {
        // The platform picker is light by default and this screen is not,
        // so it is themed rather than left to flash white.
        return Theme(
          data: Theme.of(ctx).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF4A8C1F),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Color(0xFF15240F),
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (t == null || !mounted) return;
    setState(() => _s = _s.copyWith(hour: t.hour, minute: t.minute));
  }

  void _toggleDay(int i) {
    final List<bool> next = List<bool>.from(_s.days);
    next[i] = !next[i];
    setState(() => _s = _s.copyWith(days: next));
  }

  Future<void> _save() async {
    if (_s.enabled && !_s.days.contains(true)) {
      await showAppDialog(
        context,
        message: 'Pick at least one day, or turn the schedule off.',
      );
      return;
    }

    final bool ok = await confirmDialog(
      context,
      message: _s.enabled
          ? 'Water at ${_s.timeLabel} on ${_s.daysLabel.toLowerCase()}, '
              'for ${_s.seconds} seconds.'
          : 'Turn the watering schedule off? The board will still water on '
              'its own when the soil reads dry.',
      confirmLabel: 'Save',
    );
    if (!ok || !mounted) return;

    try {
      await _s.save();
    } catch (e) {
      if (!mounted) return;
      await showAppDialog(context, message: 'Could not save the schedule.');
      return;
    }
    if (!mounted) return;
    setState(() => _saved = _s);
    unawaited(ActivityLog.instance.add(
      ActivityKind.scheduleUpdated,
      'Schedule Updated',
      _s.enabled
          ? 'Watering set for ${_s.timeLabel} on '
              '${_s.daysLabel.toLowerCase()}, ${_s.seconds} seconds.'
          : 'Scheduled watering is turned off.',
    ));
    await AppSound.instance.success();
    if (!mounted) return;
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 20);

    if (_loading) {
      return const GreenScaffold(
        title: 'Automatic Watering',
        child: Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
          ),
        ),
      );
    }

    return GreenScaffold(
      title: 'Automatic Watering',
      child: ListView(
        padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 16), side, 28),
        children: <Widget>[
          _panel(
            w,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Scheduled watering',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 14),
                          fontWeight: FontWeight.w700,
                          color: SettingsColours.onField,
                        ),
                      ),
                      SizedBox(height: AppMetrics.s(w, 3)),
                      Text(
                        _s.enabled
                            ? 'On - ${_s.timeLabel}, ${_s.daysLabel}'
                            : 'Off - the board still waters when soil is dry',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 10),
                          height: 1.3,
                          color: SettingsColours.onFieldFaint,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: AppMetrics.s(w, 10)),
                _Lever(
                  screenW: w,
                  value: _s.enabled,
                  onChanged: (bool v) {
                    AppSound.instance.tap();
                    setState(() => _s = _s.copyWith(enabled: v));
                  },
                ),
              ],
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 12)),

          // Everything below is dimmed and inert while the schedule is off.
          // Letting someone carefully set a time that will never fire is a
          // small cruelty that costs nothing to avoid.
          Opacity(
            opacity: _s.enabled ? 1.0 : 0.45,
            child: IgnorePointer(
              ignoring: !_s.enabled,
              child: Column(
                children: <Widget>[
                  _panel(
                    w,
                    label: 'Watering time',
                    child: PressableScale(
                      pressedScale: 0.97,
                      onTap: _pickTime,
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.schedule_rounded,
                            size: AppMetrics.s(w, 20),
                            color: SettingsColours.onFieldSoft,
                          ),
                          SizedBox(width: AppMetrics.s(w, 10)),
                          Expanded(
                            child: Text(
                              _s.timeLabel,
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: AppMetrics.s(w, 22),
                                fontWeight: FontWeight.w800,
                                color: SettingsColours.onField,
                              ),
                            ),
                          ),
                          Text(
                            'Change',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 11.5),
                              fontWeight: FontWeight.w700,
                              color: SettingsColours.onFieldSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 12)),
                  _panel(
                    w,
                    label: 'Repeat on',
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        for (int i = 0; i < 7; i++)
                          _DayDot(
                            screenW: w,
                            label: WateringSchedule.dayNames[i]
                                .substring(0, 1),
                            on: _s.days[i],
                            onTap: () => _toggleDay(i),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 12)),
                  _panel(
                    w,
                    label: 'Run the pump for',
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.water_drop_rounded,
                              size: AppMetrics.s(w, 20),
                              color: SettingsColours.onFieldSoft,
                            ),
                            SizedBox(width: AppMetrics.s(w, 10)),
                            Text(
                              '${_s.seconds} seconds',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: AppMetrics.s(w, 18),
                                fontWeight: FontWeight.w800,
                                color: SettingsColours.onField,
                              ),
                            ),
                          ],
                        ),
                        SliderTheme(
                          data: SliderThemeData(
                            activeTrackColor: Colors.white,
                            inactiveTrackColor: const Color(0x33FFFFFF),
                            thumbColor: Colors.white,
                            overlayColor: const Color(0x22FFFFFF),
                            trackHeight: AppMetrics.s(w, 4),
                          ),
                          child: Slider(
                            value: _s.seconds.toDouble(),
                            min: 5,
                            max: 120,
                            divisions: 23,
                            onChanged: (double v) => setState(
                              () => _s = _s.copyWith(seconds: v.round()),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          SizedBox(height: AppMetrics.s(w, 14)),
          _note(
            w,
            'The schedule runs from your phone, so it only fires while '
            'PlantGuard is open. Watering when the soil dries out happens on '
            'the board itself and works whether the app is running or not.',
          ),
          SizedBox(height: AppMetrics.s(w, 18)),

          PressableScale(
            onTap: _dirty ? _save : null,
            child: Container(
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(vertical: AppMetrics.s(w, 14)),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 13)),
                color: _dirty ? Colors.white : const Color(0x24FFFFFF),
              ),
              child: Text(
                _dirty ? 'Save' : 'Saved',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 14),
                  fontWeight: FontWeight.w800,
                  color: _dirty
                      ? const Color(0xFF2B5B0E)
                      : SettingsColours.onFieldFaint,
                ),
              ),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 8)),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(
                'Cancel',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 12.5),
                  color: SettingsColours.onFieldFaint,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(double w, {required Widget child, String? label}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(AppMetrics.s(w, 14)),
      decoration: BoxDecoration(
        color: SettingsColours.row,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
        border: Border.all(color: SettingsColours.rowEdge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (label != null) ...<Widget>[
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 10.5),
                fontWeight: FontWeight.w600,
                color: SettingsColours.onFieldFaint,
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 8)),
          ],
          child,
        ],
      ),
    );
  }

  Widget _note(double w, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(
          Icons.info_outline_rounded,
          size: AppMetrics.s(w, 14),
          color: SettingsColours.onFieldFaint,
        ),
        SizedBox(width: AppMetrics.s(w, 7)),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 10),
              height: 1.45,
              color: SettingsColours.onFieldFaint,
            ),
          ),
        ),
      ],
    );
  }
}

class _Lever extends StatelessWidget {
  const _Lever({
    required this.screenW,
    required this.value,
    required this.onChanged,
  });

  final double screenW;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final double h = AppMetrics.s(screenW, 28);
    final double pad = AppMetrics.s(screenW, 3);
    final double knob = h - pad * 2;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        width: AppMetrics.s(screenW, 48),
        height: h,
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(
          color: value ? const Color(0xFFF2FBEC) : const Color(0x2EFFFFFF),
          borderRadius: BorderRadius.circular(h),
          border: Border.all(
            color: value ? Colors.transparent : const Color(0x47FFFFFF),
          ),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: knob,
            height: knob,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value ? const Color(0xFF3F7F17) : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  const _DayDot({
    required this.screenW,
    required this.label,
    required this.on,
    required this.onTap,
  });

  final double screenW;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final double d = AppMetrics.s(screenW, 34);
    return PressableScale(
      pressedScale: 0.88,
      onTap: onTap,
      child: Container(
        width: d,
        height: d,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? Colors.white : const Color(0x1AFFFFFF),
          border: Border.all(
            color: on ? Colors.transparent : const Color(0x3DFFFFFF),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(screenW, 12),
            fontWeight: FontWeight.w700,
            color: on ? const Color(0xFF2B5B0E) : SettingsColours.onFieldSoft,
          ),
        ),
      ),
    );
  }
}
