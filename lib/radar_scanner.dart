import 'dart:math';

import 'package:flutter/material.dart';

import 'device_service.dart';

// ===========================================================================
//  The scanning radar on the connect screen.
//
//  Two animations run at once and they are deliberately different lengths so
//  the motion never visibly loops: a sweep arm rotating once every 3.2s, and
//  a ring pulsing out every 2.4s. A single shared period would make the whole
//  thing snap back into the same frame twice a minute, which reads as a
//  stutter even when nothing is actually wrong.
//
//  Both animations keep running while idle but the sweep and pulse are only
//  PAINTED while scanning, so stopping a scan costs no rebuild storm and
//  restarting one does not have to wait for a controller to spin up.
// ===========================================================================

class RadarScanner extends StatefulWidget {
  const RadarScanner({
    super.key,
    required this.size,
    required this.scanning,
    this.devices = const <DiscoveredDevice>[],
    this.selectedId,
    this.onTapDevice,
    this.logoAsset = 'assets/images/plantguard_logo.png',
    this.ringColour = const Color(0x3DFFFFFF),
    this.gridColour = const Color(0x24FFFFFF),
    this.dotColour = const Color(0xFFFFFFFF),
  });

  final double size;
  final bool scanning;
  final List<DiscoveredDevice> devices;
  final String? selectedId;
  final ValueChanged<DiscoveredDevice>? onTapDevice;
  final String logoAsset;
  final Color ringColour;
  final Color gridColour;
  final Color dotColour;

  @override
  State<RadarScanner> createState() => _RadarScannerState();
}

class _RadarScannerState extends State<RadarScanner>
    with TickerProviderStateMixin {
  late final AnimationController _sweep;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _sweep.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double box = widget.size;
    final double centre = box / 2;

    // Dots are kept off the outermost ring and clear of the centre badge, so
    // the furthest device still reads as "inside the radar" rather than
    // clipped at the edge.
    final double usableRadius = centre * 0.80;
    final double badge = box * 0.21;
    // Big enough to hit with a thumb (about 30pt on a phone, with a 48pt
    // invisible touch area around it - see _dotFor).
    final double dot = box * 0.14;

    return SizedBox(
      width: box,
      height: box,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // --- rings, grid, sweep -------------------------------------
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _RadarPainter(
                  repaint: Listenable.merge(<Listenable>[_sweep, _pulse]),
                  sweep: _sweep,
                  pulse: _pulse,
                  scanning: widget.scanning,
                  ringColour: widget.ringColour,
                  gridColour: widget.gridColour,
                ),
              ),
            ),
          ),

          // --- discovered devices --------------------------------------
          for (final DiscoveredDevice d in widget.devices)
            _dotFor(d, centre, usableRadius, dot, badge),

          // --- centre badge --------------------------------------------
          Positioned(
            left: centre - badge / 2,
            top: centre - badge / 2,
            child: _CentreBadge(size: badge, logoAsset: widget.logoAsset),
          ),
        ],
      ),
    );
  }

  Widget _dotFor(
    DiscoveredDevice d,
    double centre,
    double usableRadius,
    double dot,
    double badge,
  ) {
    final double angle = DeviceService.angleFor(d.id);
    // NEVER ON TOP OF THE CENTRE BADGE.
    //
    // nearness is ~0 for a board right next to the phone, so the old
    // `usableRadius * nearness` put the closest - most likely - device
    // under the logo, where it could not be pressed. The dot now starts
    // just outside the badge and moves out as the signal weakens.
    final double minR = badge / 2 + dot * 0.75;
    final double r = minR + (usableRadius - minR) * d.nearness;
    final double x = centre + cos(angle) * r;
    final double y = centre + sin(angle) * r;
    final bool selected = d.id == widget.selectedId;
    final double hit = max(dot, 48.0);

    return Positioned(
      left: x - hit / 2,
      top: y - hit / 2,
      // Keyed by id so Flutter reuses the same element when the signal
      // strength updates - otherwise the entrance animation would replay on
      // every scan tick and the dot would appear to flicker.
      child: TweenAnimationBuilder<double>(
        key: ValueKey<String>('dot-${d.id}'),
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutBack,
        builder: (BuildContext context, double t, Widget? child) {
          return Opacity(
            opacity: t.clamp(0.0, 1.0).toDouble(),
            child: Transform.scale(scale: t, child: child),
          );
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTapDevice == null
              ? null
              : () => widget.onTapDevice!(d),
          child: SizedBox(
            width: hit,
            height: hit,
            child: Center(
              child: Container(
                width: dot,
                height: dot,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.dotColour,
                  border: selected
                      ? Border.all(color: const Color(0xFF2F6B14), width: 2)
                      : null,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: const Color(0x66000000),
                      blurRadius: dot * 0.4,
                      offset: Offset(0, dot * 0.1),
                    ),
                  ],
                ),
                // A small hardware-box glyph: reads as "a device", which is
                // what the dot is, without dressing it up as the app logo.
                child: Icon(
                  Icons.router_rounded,
                  size: dot * 0.56,
                  color: const Color(0xFF2F6B14),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CentreBadge extends StatelessWidget {
  const _CentreBadge({required this.size, required this.logoAsset});

  final double size;
  final String logoAsset;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x4D000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      padding: EdgeInsets.all(size * 0.16),
      child: Image.asset(
        logoAsset,
        fit: BoxFit.contain,
        // The screen must still render if the asset is missing or renamed,
        // rather than throwing a grey exception box in the middle of it.
        errorBuilder: (BuildContext c, Object e, StackTrace? s) => Icon(
          Icons.eco,
          size: size * 0.55,
          color: const Color(0xFF5EA82E),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({
    required Listenable repaint,
    required this.sweep,
    required this.pulse,
    required this.scanning,
    required this.ringColour,
    required this.gridColour,
  }) : super(repaint: repaint);

  final Animation<double> sweep;
  final Animation<double> pulse;
  final bool scanning;
  final Color ringColour;
  final Color gridColour;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = size.shortestSide / 2;

    // --- concentric rings -------------------------------------------
    final Paint ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = ringColour;

    for (int i = 1; i <= 4; i++) {
      canvas.drawCircle(c, r * (i / 4.0), ring);
    }

    // --- crosshairs ---------------------------------------------------
    final Paint grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = gridColour;

    canvas.drawLine(Offset(c.dx - r, c.dy), Offset(c.dx + r, c.dy), grid);
    canvas.drawLine(Offset(c.dx, c.dy - r), Offset(c.dx, c.dy + r), grid);

    if (!scanning) return;

    // --- rotating sweep ------------------------------------------------
    // A sweep gradient that is transparent for most of its turn and brightest
    // at the leading edge, which is what makes it read as an arm rather than
    // a spinning disc.
    final Rect rect = Rect.fromCircle(center: c, radius: r);
    final double angle = sweep.value * pi * 2;

    final Paint arm = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: pi * 2,
        // Literal ARGB rather than withOpacity()/Color.red, both of which
        // Flutter deprecated in 3.27. These compile warning-free on every
        // version you are likely to be on.
        colors: <Color>[
          Color(0x00BDE88A),
          Color(0x00BDE88A),
          Color(0x38BDE88A),
          Color(0x00BDE88A),
        ],
        stops: const <double>[0.0, 0.58, 0.95, 1.0],
        transform: GradientRotation(angle),
      ).createShader(rect);

    canvas.drawCircle(c, r, arm);

    // --- outward pulse --------------------------------------------------
    final double p = pulse.value;
    final Paint ripple = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Color.fromARGB(
        ((1.0 - p) * 0.40 * 255).round().clamp(0, 255),
        0xBD,
        0xE8,
        0x8A,
      );
    canvas.drawCircle(c, r * p, ripple);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) =>
      old.scanning != scanning ||
      old.ringColour != ringColour ||
      old.gridColour != gridColour;
}
