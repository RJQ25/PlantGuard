import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_drawer.dart';
import 'app_shell.dart';
import 'auth_service.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'connect_screen.dart';
import 'history_screen.dart';
import 'link_web_screen.dart';
import 'login_screen.dart';
import 'my_plant_screen.dart';
import 'notifications_screen.dart';
import 'photo_log_screen.dart';
import 'watering_screen.dart';

// ===========================================================================
//  Settings, and the five places it leads.
//
//  Laid out on the same full-bleed green as the connect screen, so the two
//  destinations you reach from the bottom bar feel like the same app. The
//  dashboard stays dark: it is a screen you read numbers off, and a bright
//  field behind a chart costs contrast the chart needs.
// ===========================================================================

class SettingsColours {
  const SettingsColours._();

  static const Color fieldTop = DashColours.fieldTop;
  static const Color fieldMid = DashColours.fieldMid;
  static const Color fieldBottom = DashColours.fieldBottom;

  static const Color onField = Color(0xFFFFFFFF);
  static const Color onFieldSoft = Color(0xCCFFFFFF);
  static const Color onFieldFaint = Color(0x99FFFFFF);

  static const Color row = Color(0x1AFFFFFF);
  static const Color rowEdge = Color(0x24FFFFFF);

  /// The white sheet Help and About us sit on.
  static const Color sheet = Color(0xFFFFFFFF);
  static const Color sheetInk = Color(0xFF15240F);
  static const Color sheetMuted = Color(0xFF6E7F68);
  static const Color sheetTile = Color(0xFFEFF5EA);
}

/// Shared chrome: the green field, a back arrow and a title.
///
/// Pulled out because five screens needed exactly this and five copies of a
/// gradient is how a palette drifts - one gets tweaked, the rest do not, and
/// the section stops looking like one section.
class GreenScaffold extends StatelessWidget {
  const GreenScaffold({
    super.key,
    required this.title,
    required this.child,
    this.showBack = true,
    this.bottom,
  });

  final String title;
  final Widget child;
  final bool showBack;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 20);

    return Scaffold(
      backgroundColor: SettingsColours.fieldTop,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: <double>[0.0, 0.55, 1.0],
            colors: <Color>[
              SettingsColours.fieldTop,
              SettingsColours.fieldMid,
              SettingsColours.fieldBottom,
            ],
          ),
        ),
        child: SafeArea(
          // With a bottom bar the bar handles the gesture-bar space itself.
          bottom: bottom == null,
          child: Column(
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 6), side, 0),
                child: Row(
                  children: <Widget>[
                    if (showBack)
                      PressableScale(
                        pressedScale: 0.88,
                        onTap: () {
                          Navigator.of(context).maybePop();
                        },
                        child: Padding(
                          padding: EdgeInsets.only(right: AppMetrics.s(w, 10)),
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: SettingsColours.onField,
                            size: AppMetrics.s(w, 22),
                          ),
                        ),
                      ),
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 20),
                        fontWeight: FontWeight.w800,
                        color: SettingsColours.onField,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: child),
              ?bottom,
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  The menu
// ---------------------------------------------------------------------------

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static Route<void> route() => fadeThroughRoute<void>(const SettingsScreen());

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 20);

    return GreenScaffold(
      title: 'Settings',
      showBack: false,
      bottom: AppBottomNav(
        screenW: w,
        active: AppTab.settings,
        onTap: (AppTab tab) =>
            goToTab(context, tab, current: AppTab.settings),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 18), side, 24),
        children: <Widget>[
          // Everything that used to live in the slide-out menu is here now:
          // who you are, your notifications, and (at the bottom) sign out.
          _ProfileCard(screenW: w),
          SizedBox(height: AppMetrics.s(w, 10)),
          _MenuRow(
            screenW: w,
            icon: Icons.notifications_rounded,
            label: 'Notifications',
            onTap: () =>
                Navigator.of(context).push(NotificationsScreen.route()),
          ),
          SizedBox(height: AppMetrics.s(w, 8)),
          _SectionLabel(screenW: w, text: 'Sound and vibration'),
          const _SoundSettings(),
          SizedBox(height: AppMetrics.s(w, 18)),

          _SectionLabel(screenW: w, text: 'Plant'),
          _MenuRow(
            screenW: w,
            icon: Icons.eco_rounded,
            label: 'Edit Plant Profile',
            onTap: () => showEditPlantDialog(context),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.photo_camera_rounded,
            label: 'Photo Log',
            onTap: () => Navigator.of(context).push(PhotoLogScreen.route()),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.bluetooth_searching_rounded,
            label: 'Connect device',
            onTap: () => Navigator.of(context).push(ConnectScreen.route()),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.qr_code_scanner_rounded,
            label: 'Link web dashboard',
            onTap: () => Navigator.of(context).push(LinkWebScreen.route()),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.schedule_rounded,
            label: 'Automatic Watering',
            onTap: () => Navigator.of(context).push(WateringScreen.route()),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.history_rounded,
            label: 'View History Data',
            onTap: () => Navigator.of(context).push(HistoryScreen.route()),
          ),
          SizedBox(height: AppMetrics.s(w, 18)),
          _SectionLabel(screenW: w, text: 'About'),
          _MenuRow(
            screenW: w,
            icon: Icons.star_rounded,
            label: 'Rate',
            onTap: () => showRateDialog(context),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.help_outline_rounded,
            label: 'Help',
            onTap: () => Navigator.of(context).push(HelpScreen.route()),
          ),
          _MenuRow(
            screenW: w,
            icon: Icons.info_outline_rounded,
            label: 'About us',
            onTap: () => Navigator.of(context).push(AboutScreen.route()),
          ),

          SizedBox(height: AppMetrics.s(w, 18)),
          _SectionLabel(screenW: w, text: 'Account'),
          _MenuRow(
            screenW: w,
            icon: Icons.logout_rounded,
            label: 'Sign out',
            danger: true,
            onTap: () => signOutWithConfirm(context),
          ),
          SizedBox(height: AppMetrics.s(w, 10)),
        ],
      ),
    );
  }
}

/// Signing out had no way in at all before this: once you logged in, the
/// only exit was clearing the app's data from Android settings. That is a
/// problem on a shared or demo phone, and it makes testing the signup flow
/// twice in a row impossible.
Future<void> signOutWithConfirm(BuildContext context) async {
  final bool ok = await confirmDialog(
    context,
    message: 'You will need your username and password to get back in. '
        'The device you paired stays paired.',
    confirmLabel: 'Sign out',
  );
  if (!ok || !context.mounted) return;

  // The ambient bed belongs to a signed-in session, so it stops here rather
  // than looping on behind the login screen.
  await AppSound.instance.stopAmbient();
  try {
    await AuthService.instance.signOut();
  } catch (e) {
    debugPrint('Sign out: $e');
  }
  if (!context.mounted) return;

  // removeUntil, so the back gesture cannot walk into a dashboard that no
  // longer has a signed-in user behind it.
  Navigator.of(context).pushAndRemoveUntil(
    LoginScreen.route(),
    (Route<dynamic> route) => false,
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.screenW, required this.text});

  final double screenW;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: AppMetrics.s(screenW, 4),
        bottom: AppMetrics.s(screenW, 8),
      ),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(screenW, 10),
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: SettingsColours.onFieldFaint,
        ),
      ),
    );
  }
}

/// The three sound switches.
///
/// Stateful and local rather than driven from above: these are the only
/// place in the app that displays AppSound's flags, so a notifier and a
/// listener everywhere else would be machinery with one subscriber.
class _SoundSettings extends StatefulWidget {
  const _SoundSettings();

  @override
  State<_SoundSettings> createState() => _SoundSettingsState();
}

class _SoundSettingsState extends State<_SoundSettings> {
  AppSound get _s => AppSound.instance;

  Future<void> _set(Future<void> Function(bool) apply, bool value) async {
    // THE KNOB MOVES FIRST.
    //
    // Each setter assigns its field synchronously and only then awaits the
    // disk write, so by the time apply() has handed back its Future the
    // flag already reads the new value. Rebuilding here rather than after
    // the await means the switch slides on the tap instead of waiting on
    // storage - a few milliseconds, but it is the difference between a
    // control that answers and one that feels stuck.
    final Future<void> saved = apply(value);
    setState(() {});

    // Deliberately AFTER the change: turning sound on is confirmed by a
    // sound, and turning it off is confirmed by silence.
    if (value) unawaited(_s.tap());

    await saved;
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: AppMetrics.s(w, 14)),
      decoration: BoxDecoration(
        color: SettingsColours.row,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 12)),
        border: Border.all(color: SettingsColours.rowEdge),
      ),
      child: Column(
        children: <Widget>[
          _ToggleRow(
            screenW: w,
            icon: _s.soundEnabled
                ? Icons.volume_up_rounded
                : Icons.volume_off_rounded,
            label: 'Sound effects',
            subtitle: 'Taps, confirmations and screen changes',
            value: _s.soundEnabled,
            onChanged: (bool v) => _set(_s.setSoundEnabled, v),
          ),
          Divider(height: 1, thickness: 1, color: SettingsColours.rowEdge),
          _ToggleRow(
            screenW: w,
            icon: _s.musicEnabled
                ? Icons.music_note_rounded
                : Icons.music_off_rounded,
            label: 'Background music',
            subtitle: 'The ambient loop on the dashboard',
            value: _s.musicEnabled,
            onChanged: (bool v) => _set(_s.setMusicEnabled, v),
          ),
          Divider(height: 1, thickness: 1, color: SettingsColours.rowEdge),
          _ToggleRow(
            screenW: w,
            icon: Icons.vibration_rounded,
            label: 'Vibration',
            subtitle: 'A tick under your thumb on every control',
            value: _s.hapticsEnabled,
            onChanged: (bool v) => _set(_s.setHapticsEnabled, v),
          ),
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.screenW,
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final double screenW;
  final IconData icon;
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    return GestureDetector(
      // The whole row, not just the pill: a 48x28 switch is under the
      // comfortable minimum for a thumb.
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: AppMetrics.s(w, 12)),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: AppMetrics.s(w, 19),
              color: value
                  ? SettingsColours.onField
                  : SettingsColours.onFieldFaint,
            ),
            SizedBox(width: AppMetrics.s(w, 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 13.5),
                      fontWeight: FontWeight.w600,
                      color: SettingsColours.onField,
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 2)),
                  Text(
                    subtitle,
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
            _SettingsSwitch(screenW: w, value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// Same pill as the connect screen's levers, so a switch means the same
/// thing wherever it appears.
class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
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

    return AnimatedContainer(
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
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.screenW,
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final double screenW;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Sign out is the one row here that loses you something, so it does not
  /// look like the five that simply open a page.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    return Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 10)),
      child: PressableScale(
        pressedScale: 0.97,
        onTap: () {
          onTap();
        },
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppMetrics.s(w, 14),
            vertical: AppMetrics.s(w, 14),
          ),
          decoration: BoxDecoration(
            color: SettingsColours.row,
            borderRadius: BorderRadius.circular(AppMetrics.s(w, 12)),
            border: Border.all(color: SettingsColours.rowEdge),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: AppMetrics.s(w, 18),
                color: danger
                    ? const Color(0xFFFFC9C2)
                    : SettingsColours.onFieldSoft,
              ),
              SizedBox(width: AppMetrics.s(w, 12)),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 13.5),
                    fontWeight: FontWeight.w600,
                    color: danger
                        ? const Color(0xFFFFC9C2)
                        : SettingsColours.onField,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: AppMetrics.s(w, 18),
                color: SettingsColours.onFieldFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Help and About: a white sheet with a curved top, per the Figma
// ---------------------------------------------------------------------------

/// The white panel both Help and About us sit on.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.screenW, required this.children});

  final double screenW;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final double w = screenW;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(top: AppMetrics.s(w, 12)),
      decoration: BoxDecoration(
        color: SettingsColours.sheet,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppMetrics.s(w, 32)),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppMetrics.s(w, 22),
          AppMetrics.s(w, 26),
          AppMetrics.s(w, 22),
          AppMetrics.s(w, 28),
        ),
        children: <Widget>[
          Center(
            child: BrandLockup(
              screenW: w,
              logoPx: 28,
              guardColour: SettingsColours.sheetInk,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 20)),
          ...children,
        ],
      ),
    );
  }
}

Widget _sheetHeading(double w, String text) => Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 8)),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 15),
          fontWeight: FontWeight.w800,
          color: SettingsColours.sheetInk,
        ),
      ),
    );

Widget _sheetBody(double w, String text) => Padding(
      padding: EdgeInsets.only(bottom: AppMetrics.s(w, 18)),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(w, 11.5),
          height: 1.6,
          color: SettingsColours.sheetMuted,
        ),
      ),
    );

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  static Route<void> route() => slideSideRoute<void>(const HelpScreen());

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return GreenScaffold(
      title: 'Help',
      child: _Sheet(
        screenW: w,
        children: <Widget>[
          _sheetHeading(w, 'What is PlantGuard?'),
          _sheetBody(
            w,
            'PlantGuard is a plant monitor you build yourself. A sensor in '
            'the soil, a temperature and humidity sensor in the air, a water '
            'tank and a pump - all run by an ESP32-C5 board that reports '
            'what it sees to this app.',
          ),
          _sheetHeading(w, 'How do I connect my device?'),
          _sheetBody(
            w,
            'Open My Plant from the bottom bar, turn Bluetooth on and tap '
            'Scan. When your board appears on the radar, tap it.\n\n'
            'Leave the Wi-Fi lever ON and you will be asked for your network '
            '- the board then reports through the internet, so you can check '
            'the plant from anywhere.\n\n'
            'Turn the Wi-Fi lever OFF and the board talks straight to your '
            'phone over Bluetooth. No router and no internet needed, but you '
            'have to stay within about ten metres.',
          ),
          _sheetHeading(w, 'The dashboard says Offline'),
          _sheetBody(
            w,
            'That means no reading has arrived for three minutes. The board '
            'is unplugged, out of range, or off its network. PlantGuard '
            'works this out from silence rather than waiting to be told, '
            'because a board that loses power cannot report that it has.',
          ),
          _sheetHeading(w, 'The pump will not run'),
          _sheetBody(
            w,
            'Check the water tank first. The board blocks the pump whenever '
            'the tank reads low, including when you ask for it from the app, '
            'so that it can never run dry.',
          ),
          _sheetHeading(w, 'Contact us'),
          _sheetBody(
            w,
            'Found a problem, or something here does not match what you see? '
            'Tell us through the repository and include what the Serial '
            'monitor printed - it is almost always the fastest way to an '
            'answer.',
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  static Route<void> route() => slideSideRoute<void>(const AboutScreen());

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return GreenScaffold(
      title: 'About us',
      child: _Sheet(
        screenW: w,
        children: <Widget>[
          _sheetHeading(w, 'About PlantGuard'),
          _sheetBody(
            w,
            'PlantGuard started as a simple question: why does a houseplant '
            'die while someone is away for a week, when everything needed to '
            'prevent it is cheap and well understood?',
          ),
          _sheetHeading(w, 'What it does'),
          _sheetBody(
            w,
            'It watches soil moisture, air temperature and humidity, keeps '
            'an eye on the water tank and the battery, and waters the plant '
            'by itself when the soil dries out. Everything it measures is '
            'kept so you can see how the week went, not just this minute.',
          ),
          _sheetHeading(w, 'How it is built'),
          _sheetBody(
            w,
            'An ESP32-C5 runs the sensors and the pump relay, powered by a '
            'rechargeable battery that charges over USB-C. '
            'It pairs with this app over Bluetooth, then publishes readings '
            'either to the cloud over Wi-Fi or straight to your phone. '
            'The app is written in Flutter and runs on Android.',
          ),
          _sheetHeading(w, 'Version'),
          _sheetBody(w, 'PlantGuard 1.0'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Rate
// ---------------------------------------------------------------------------

/// Stored on the phone, because there is nowhere honest to send it.
///
/// Wiring this to a store listing would be a lie - the app is not published
/// - and posting it to the database would collect opinions nobody reads. It
/// is kept locally so the screen is real and the button does what it says.
Future<void> showRateDialog(BuildContext context) async {
  final double w = MediaQuery.of(context).size.width;
  int stars = 0;

  await showDialog<void>(
    context: context,
    barrierColor: const Color(0x66000000),
    builder: (BuildContext ctx) {
      return StatefulBuilder(
        builder: (BuildContext ctx, void Function(void Function()) setLocal) {
          return Dialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppMetrics.s(w, 22)),
            ),
            child: Padding(
              padding: EdgeInsets.all(AppMetrics.s(w, 22)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'Rate PlantGuard',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 16),
                      fontWeight: FontWeight.w800,
                      color: SettingsColours.sheetInk,
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 6)),
                  Text(
                    'How has it been so far?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 11.5),
                      color: SettingsColours.sheetMuted,
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 16)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      for (int i = 1; i <= 5; i++)
                        PressableScale(
                          pressedScale: 0.8,
                          onTap: () {
                            setLocal(() => stars = i);
                          },
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: AppMetrics.s(w, 4),
                            ),
                            child: Icon(
                              i <= stars
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: AppMetrics.s(w, 32),
                              color: i <= stars
                                  ? const Color(0xFFE0A030)
                                  : const Color(0xFFCBD5C4),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SizedBox(height: AppMetrics.s(w, 20)),
                  SizedBox(
                    width: double.infinity,
                    child: PressableScale(
                      onTap: stars == 0
                          ? null
                          : () async {
                              AppSound.instance.success();
                              try {
                                final SharedPreferences p =
                                    await SharedPreferences.getInstance();
                                await p.setInt('pg_rating', stars);
                              } catch (_) {
                                // A rating that fails to save is not worth
                                // interrupting anyone over.
                              }
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                      child: Container(
                        alignment: Alignment.center,
                        padding: EdgeInsets.symmetric(
                          vertical: AppMetrics.s(w, 13),
                        ),
                        decoration: BoxDecoration(
                          borderRadius:
                              BorderRadius.circular(AppMetrics.s(w, 12)),
                          color: stars == 0
                              ? const Color(0xFFD9E0D4)
                              : const Color(0xFF5EA82E),
                        ),
                        child: Text(
                          'Submit',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: AppMetrics.s(w, 13.5),
                            fontWeight: FontWeight.w700,
                            color: stars == 0
                                ? const Color(0xFF9CAA95)
                                : Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(
                      'Not now',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 12.5),
                        color: SettingsColours.sheetMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// The "Are you sure?" from the Figma. Returns true only on confirm.
Future<bool> confirmDialog(
  BuildContext context, {
  required String message,
  String confirmLabel = 'Confirm',
}) async {
  final double w = MediaQuery.of(context).size.width;
  final bool? yes = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x66000000),
    builder: (BuildContext ctx) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 20)),
      ),
      child: Padding(
        padding: EdgeInsets.all(AppMetrics.s(w, 20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: AppMetrics.s(w, 44),
              height: AppMetrics.s(w, 44),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFEAF4E1),
              ),
              child: Icon(
                Icons.help_outline_rounded,
                color: const Color(0xFF5EA82E),
                size: AppMetrics.s(w, 24),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 12)),
            Text(
              'Are you sure?',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 15.5),
                fontWeight: FontWeight.w800,
                color: SettingsColours.sheetInk,
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 6)),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 11.5),
                height: 1.5,
                color: SettingsColours.sheetMuted,
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 18)),
            Row(
              children: <Widget>[
                Expanded(
                  child: PressableScale(
                    onTap: () => Navigator.of(ctx).pop(false),
                    child: Container(
                      alignment: Alignment.center,
                      padding:
                          EdgeInsets.symmetric(vertical: AppMetrics.s(w, 12)),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 11)),
                        border: Border.all(color: const Color(0xFFE4EBDE)),
                      ),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 12.5),
                          fontWeight: FontWeight.w600,
                          color: SettingsColours.sheetMuted,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: AppMetrics.s(w, 10)),
                Expanded(
                  child: PressableScale(
                    onTap: () => Navigator.of(ctx).pop(true),
                    child: Container(
                      alignment: Alignment.center,
                      padding:
                          EdgeInsets.symmetric(vertical: AppMetrics.s(w, 12)),
                      decoration: BoxDecoration(
                        borderRadius:
                            BorderRadius.circular(AppMetrics.s(w, 11)),
                        color: const Color(0xFF5EA82E),
                      ),
                      child: Text(
                        confirmLabel,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: AppMetrics.s(w, 12.5),
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return yes ?? false;
}


/// Who is signed in - the top of the old slide-out menu, moved here.
/// Tapping it edits the profile (name and photo).
class _ProfileCard extends StatefulWidget {
  const _ProfileCard({required this.screenW});

  final double screenW;

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  String _name = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final String? n = await safeUsername();
    if (mounted && n != null && n.isNotEmpty) setState(() => _name = n);
  }

  Future<void> _edit() async {
    final bool saved = await showEditProfileDialog(context, currentName: _name);
    if (saved) await _load();
    // The avatar widget reads the saved photo itself; a rebuild picks it up.
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final double w = widget.screenW;
    final String email = safeEmail();
    return PressableScale(
      pressedScale: 0.98,
      onTap: _edit,
      child: Container(
        padding: EdgeInsets.all(AppMetrics.s(w, 14)),
        decoration: BoxDecoration(
          color: SettingsColours.row,
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 16)),
          border: Border.all(color: SettingsColours.rowEdge),
        ),
        child: Row(
          children: <Widget>[
            ProfileAvatar(size: AppMetrics.s(w, 52)),
            SizedBox(width: AppMetrics.s(w, 14)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _name.isEmpty ? 'PlantGuard user' : _name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 15),
                      fontWeight: FontWeight.w800,
                      color: SettingsColours.onField,
                    ),
                  ),
                  if (email.isNotEmpty)
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 11),
                        color: SettingsColours.onFieldFaint,
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              Icons.edit_rounded,
              size: AppMetrics.s(w, 16),
              color: SettingsColours.onFieldSoft,
            ),
          ],
        ),
      ),
    );
  }
}
