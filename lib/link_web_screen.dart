import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'app_drawer.dart' show safeUsername;
import 'app_shell.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'device_service.dart';
import 'firebase_telemetry.dart';
import 'plant_profile.dart';

/// "Link web dashboard": scan the QR code the PlantGuard website shows to
/// sign that browser in to this account's board, like WhatsApp Web.
///
/// The website shows `plantguard-link:<webUid>`, where webUid is the
/// browser's anonymous Firebase uid. This screen writes
/// `webLinks/<webUid>` = { owner, deviceId, email, linkedAt }, and the website
/// opens the dashboard as soon as that node appears. See docs/WEB_LINK.md.
class LinkWebScreen extends StatefulWidget {
  const LinkWebScreen({super.key});

  static Route<void> route() => slideSideRoute<void>(const LinkWebScreen());

  @override
  State<LinkWebScreen> createState() => _LinkWebScreenState();
}

class _LinkWebScreenState extends State<LinkWebScreen> {
  final MobileScannerController _camera = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
  );

  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  /// Accepts `plantguard-link:<id>` or any URL carrying `?link=<id>`.
  String? _sessionFrom(String raw) {
    final String v = raw.trim();
    const String prefix = 'plantguard-link:';
    if (v.startsWith(prefix)) {
      final String id = v.substring(prefix.length).trim();
      return id.isEmpty ? null : id;
    }
    final Uri? u = Uri.tryParse(v);
    final String? q = u?.queryParameters['link'];
    return (q == null || q.isEmpty) ? null : q;
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;
    String? session;
    for (final Barcode b in capture.barcodes) {
      final String? raw = b.rawValue;
      if (raw != null) session = _sessionFrom(raw);
      if (session != null) break;
    }
    if (session == null) {
      setState(() => _message = 'That is not a PlantGuard web code.');
      return;
    }

    final String? deviceId = DeviceService.instance.cloudDeviceId;
    if (deviceId == null) {
      setState(() => _message = 'Pair your PlantGuard first, then link the web.');
      return;
    }

    setState(() {
      _busy = true;
      _message = 'Linking…';
    });
    await _camera.stop();

    try {
      // The website has no access to this phone's settings, so the name and
      // the chosen plant travel with the link for its welcome and plant card.
      final PlantSpecies sp = PlantProfileStore.instance.profile.value.species;
      await FirebaseTelemetrySource().linkWebSession(
        webUid: session,
        deviceId: deviceId,
        name: await safeUsername(),
        plant: <String, Object?>{
          'name': sp.name,
          'scientific': sp.scientific,
          'family': sp.family,
          'type': sp.type,
          'origin': sp.origin,
          'bestLocation': sp.bestLocation,
          'moistureLow': sp.moistureLow,
          'moistureHigh': sp.moistureHigh,
          'tempLow': sp.tempLow,
          'tempHigh': sp.tempHigh,
          'humidityLow': sp.humidityLow,
          'humidityHigh': sp.humidityHigh,
        },
      );
      await AppSound.instance.success();
      if (!mounted) return;
      await showAppDialog(
        context,
        title: 'Linked',
        isError: false,
        message: 'Web dashboard linked. Your PlantGuard data is now showing '
            'in the browser.',
      );
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      debugPrint('Web link failed: $e');
      await AppSound.instance.error();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'Could not link. Check your internet and scan again.';
      });
      await _camera.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 20);
    final double box = w - side * 2;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 12), side, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  PressableScale(
                    pressedScale: 0.88,
                    onTap: () => Navigator.of(context).maybePop(),
                    child: Icon(
                      Icons.arrow_back_rounded,
                      size: AppMetrics.s(w, 22),
                      color: DashColours.ink,
                    ),
                  ),
                  SizedBox(width: AppMetrics.s(w, 12)),
                  Text(
                    'Link web dashboard',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 19),
                      fontWeight: FontWeight.w800,
                      color: DashColours.ink,
                    ),
                  ),
                ],
              ),
              SizedBox(height: AppMetrics.s(w, 10)),
              Text(
                'Open the PlantGuard website on a computer and point your '
                'camera at the QR code it shows.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 12),
                  height: 1.45,
                  color: DashColours.ink.withValues(alpha: 0.75),
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 18)),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 20)),
                child: SizedBox(
                  width: box,
                  height: box,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      MobileScanner(
                        controller: _camera,
                        onDetect: _onDetect,
                      ),
                      // Frame so it is obvious where the code should go.
                      Center(
                        child: Container(
                          width: box * 0.62,
                          height: box * 0.62,
                          decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(AppMetrics.s(w, 16)),
                            border: Border.all(
                              color: Colors.white,
                              width: 2.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 16)),
              if (_message != null)
                Center(
                  child: Text(
                    _message!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 13),
                      fontWeight: FontWeight.w600,
                      color: DashColours.ink,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
