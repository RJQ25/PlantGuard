import 'package:flutter/material.dart';

import 'app_ui.dart';

// ===========================================================================
//  Shared chrome for the signed-in screens.
//
//  Lives in its own file so the dashboard, the monitors and the connect
//  screen can all use it without importing one another - four screens each
//  importing the next is how you end up with an import cycle.
// ===========================================================================

/// Dark palette for the signed-in screens.
///
/// The chart surface is deliberately close in lightness to the neutral dark
/// the series palette was validated against. Contrast is driven by lightness,
/// so a slight green cast is free; going darker or lighter would invalidate
/// the 3:1 checks the three series colours passed.
class DashColours {
  const DashColours._();

  // ONE palette for the whole app, taken from the Figma: deep forest green
  // at the top easing into leaf green at the bottom, with frosted cards on
  // top. Every screen used to have its own idea of green - near-black here,
  // lime there, mint on the monitors - which is what made moving between
  // them feel jumpy.
  // ONE COLOUR, PAINTED ONCE.
  //
  // The app background is a single solid green, drawn by MaterialApp's
  // builder (main.dart) underneath the Navigator. Every signed-in screen
  // is transparent on top of it, so a page transition only moves the
  // CONTENT - the background never changes, never cross-fades and never
  // flashes. The old per-screen gradients (and the brighter green on the
  // connect screen) are what made moving between screens look jumpy.
  static const Color appBackground = Color(0xFF1E3A17);

  // Kept as names because many screens reference them; all transparent now
  // so they show appBackground through.
  static const Color fieldTop = Color(0x00000000);
  static const Color fieldMid = Color(0x00000000);
  static const Color fieldBottom = Color(0x00000000);

  static const LinearGradient field = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: <double>[0.0, 0.55, 1.0],
    colors: <Color>[fieldTop, fieldMid, fieldBottom],
  );

  static const Color page = fieldTop;
  static const Color card = Color(0x1FFFFFFF);
  static const Color cardSoft = Color(0x14FFFFFF);
  static const Color chartSurface = Color(0x33000000);
  static const Color stroke = Color(0x24FFFFFF);

  static const Color ink = Color(0xFFFFFFFF);
  static const Color inkSoft = Color(0xDDFFFFFF);
  static const Color inkMuted = Color(0x99FFFFFF);

  static const Color accent = Color(0xFFA5D86B);

  // Status colours are reserved for state and never reused as a series hue.
  static const Color good = Color(0xFF4CAF50);
  static const Color warn = Color(0xFFE0A030);
  static const Color bad = Color(0xFFE05B4B);
}

/// The three series on the Today's Data chart, in fixed slot order.
///
/// These are the first three slots of a palette validated for colour-vision
/// deficiency against a dark surface: worst adjacent pair deltaE 9.4 for
/// deuteranopia, 26.5 for normal vision, all three above 3:1 contrast. The
/// ORDER is the safety mechanism, not decoration - do not reshuffle them or
/// add a fourth without re-validating, and never let a filter repaint a
/// surviving series.
class SeriesColours {
  const SeriesColours._();

  static const Color moisture = Color(0xFF3987E5); // slot 1, blue
  static const Color humidity = Color(0xFFD95926); // slot 2, orange
  static const Color light = Color(0xFF199E70); // slot 3, aqua
}

enum AppTab { home, plant, settings }

/// The name the dashboard's route carries, so tab switches can find home
/// in the stack instead of guessing how deep they are.
const String kDashboardRoute = '/dashboard';

class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.screenW,
    required this.active,
    this.onTap,
    this.dark = true,
  });

  final double screenW;
  final AppTab active;
  final ValueChanged<AppTab>? onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    // The bar runs all the way to the bottom edge of the screen (behind the
    // phone's gesture bar), and its buttons sit just above that bar. The
    // screens using it turn off SafeArea's bottom so nothing is left showing
    // underneath it.
    final double inset = MediaQuery.of(context).viewPadding.bottom;
    return Container(
      padding: EdgeInsets.only(
        left: AppMetrics.s(screenW, 28),
        right: AppMetrics.s(screenW, 28),
        top: AppMetrics.s(screenW, 8),
        bottom: AppMetrics.s(screenW, 8) + inset,
      ),
      decoration: BoxDecoration(
        color: dark ? const Color(0xF0142A10) : Colors.white,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppMetrics.s(screenW, 22)),
        ),
        border: Border(
          top: BorderSide(
            color: dark ? DashColours.stroke : const Color(0xFFEDF1E9),
          ),
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, -4)),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          _item(AppTab.home, Icons.home_rounded, 'Home'),
          _item(AppTab.plant, Icons.eco_rounded, 'My Plant'),
          _item(AppTab.settings, Icons.settings_rounded, 'Settings'),
        ],
      ),
    );
  }

  Widget _item(AppTab tab, IconData icon, String label) {
    final bool on = tab == active;
    final Color tint = on
        ? (dark ? Colors.white : const Color(0xFF3E7A1F))
        : (dark ? DashColours.inkMuted : const Color(0xFFAEBAA8));

    return PressableScale(
      onTap: onTap == null ? null : () => onTap!(tab),
      pressedScale: 0.9,
      // The active tab sits in a soft pill, so where you are reads at a
      // glance instead of relying on a colour change alone.
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: AppMetrics.s(screenW, 16),
          vertical: AppMetrics.s(screenW, 4),
        ),
        decoration: BoxDecoration(
          color: on
              ? (dark ? const Color(0x24FFFFFF) : const Color(0x1A7CB342))
              : const Color(0x00000000),
          borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 14)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: AppMetrics.s(screenW, 23), color: tint),
            SizedBox(height: AppMetrics.s(screenW, 2)),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(screenW, 9.5),
                fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                color: tint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The small "online / 2 minutes ago" pill used on every monitoring screen.
///
/// Staleness is shown everywhere on purpose: the whole point of this app is
/// watching a plant you are not standing next to, and a screen of numbers
/// with no indication of age is worse than no screen at all.
class LiveDot extends StatelessWidget {
  const LiveDot({
    super.key,
    required this.screenW,
    required this.online,
    required this.label,
    this.dark = true,
  });

  final double screenW;
  final bool online;
  final String label;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color tint = online ? DashColours.good : DashColours.bad;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: AppMetrics.s(screenW, 7),
          height: AppMetrics.s(screenW, 7),
          decoration: BoxDecoration(shape: BoxShape.circle, color: tint),
        ),
        SizedBox(width: AppMetrics.s(screenW, 6)),
        Text(
          online ? label : 'Offline - $label',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(screenW, 10.5),
            color: dark ? DashColours.inkMuted : const Color(0xFF7A8A74),
          ),
        ),
      ],
    );
  }
}
