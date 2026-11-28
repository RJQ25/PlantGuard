import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart'
    show BluetoothAdapterState, FlutterBluePlus;

import 'app_shell.dart';
import 'app_sound.dart';
import 'app_ui.dart';
import 'ble_live.dart';
import 'device_service.dart';
import 'firebase_telemetry.dart';
import 'phone_radios.dart';
import 'profile_sync.dart';
import 'radar_scanner.dart';
import 'telemetry_service.dart';

// ===========================================================================
//  Pairing the phone with the PlantGuard board (ESP32-C5).
//
//  This screen is deliberately light-themed, unlike login and signup. Those
//  are a "front door" and lean on the photographic background; this one is a
//  tool you come back to, and a dark glass panel makes a radar harder to read
//  rather than easier.
// ===========================================================================

/// Light palette. Kept here rather than in app_ui.dart because AppColors is
/// built around the dark glass screens and mixing the two sets in one class
/// makes it very easy to grab the wrong one.
class ConnectColours {
  const ConnectColours._();

  static const Color page = Color(0xFFFBFDF9);
  static const Color ink = Color(0xFF15240F);
  static const Color muted = Color(0xFF7A8A74);

  static const Color panelTop = Color(0xFF63AC2F);
  static const Color panelBottom = Color(0xFF3A7715);

  static const Color chipFill = Color(0xFFFFFFFF);
  static const Color chipStroke = Color(0xFFE4EBDE);
  static const Color chipIdleFill = Color(0xFFEDF2E9);
  static const Color chipIdleInk = Color(0xFF9CAA95);

  static const Color navActive = Color(0xFF4C8C2B);
  static const Color navIdle = Color(0xFFAEBAA8);

  // ---- full-bleed green ----
  //
  // The screen used to be a white page with one green card on it. The Figma
  // is the other way round: green from the status bar to the gesture bar,
  // and everything else floats on top of it. Three stops rather than two so
  // the bottom of a tall phone does not go flat.
  // Transparent: the single app background (DashColours.appBackground)
  // shows through, so this screen matches every other one.
  static const Color fieldTop = Color(0x00000000);
  static const Color fieldMid = Color(0x00000000);
  static const Color fieldBottom = Color(0x00000000);

  /// Text on the green. Pure white for headings, dimmed for body copy -
  /// full-strength white body text on a saturated green vibrates.
  static const Color onField = Color(0xFFFFFFFF);
  static const Color onFieldSoft = Color(0xCCFFFFFF);
  static const Color onFieldFaint = Color(0x99FFFFFF);

  /// A panel ON the green. Darkening rather than lightening keeps the radar
  /// readable; a white scrim would wash the sweep out.
  static const Color inset = Color(0x1F000000);
  static const Color insetEdge = Color(0x24FFFFFF);
}

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, this.title = 'Connect to hardware'});

  /// The Figma has two wordings for the same screen - "Wi-Fi" and
  /// "Connect to hardware" - so it is a parameter rather than two files.
  ///
  /// The default is "Bluetooth" because that is the radio this screen
  /// actually drives. It was labelled Wi-Fi while the transport was still a
  /// mock, and the label never caught up: the switch has always gated a BLE
  /// scan, and calling it Wi-Fi sent us looking for router problems that
  /// were never there.
  final String title;

  static Route<void> route({String title = 'Connect to hardware'}) =>
      slideUpRoute<void>(ConnectScreen(title: title));

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Follows the phone's real Bluetooth state, so the lever moves when
  /// Bluetooth is switched from quick settings too.
  StreamSubscription<BluetoothAdapterState>? _adapterSub;

  late final AnimationController _intro;

  /// Tracks whether the modal progress dialog is on screen, so it is popped
  /// exactly once. Popping a dialog that already closed takes the whole
  /// screen with it.
  bool _connectingOpen = false;

  /// Set when the user taps Cancel. The transport call cannot actually be
  /// aborted mid-handshake, so instead its result is ignored - honest about
  /// what is really happening rather than pretending to kill it.
  bool _cancelled = false;

  /// Remembered for the session so a second board does not mean typing the
  /// Wi-Fi password again. Never written to disk - see WifiCredentials.
  WifiCredentials? _wifi;

  /// Scan failures arrive asynchronously through the notifier, so without
  /// this the same dialog would reappear on every rebuild.
  String? _lastShownError;

  DeviceService get _svc => DeviceService.instance;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    // Everything that touches the first frame waits for it, so the intro
    // animation and the prompt do not fight the route transition.
    _svc.snapshot.addListener(_onSnapshot);

    WidgetsBinding.instance.addObserver(this);
    _watchPhoneRadios();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _svc.loadLastDevice();
      await _loadSavedWifi();
      if (!mounted) return;
      _intro.forward();

      if (_svc.value.connected == null) {
        await Future<void>.delayed(const Duration(milliseconds: 420));
        if (!mounted) return;
        await _showPrompt();
      }
    });
  }

  // -----------------------------------------------------------------
  //  The phone's radios
  // -----------------------------------------------------------------

  void _watchPhoneRadios() {
    try {
      _adapterSub = FlutterBluePlus.adapterState.listen(
        (BluetoothAdapterState st) {
          if (st == BluetoothAdapterState.unknown) return;
          final bool on = st == BluetoothAdapterState.on;
          if (on != _svc.value.radioOn) _svc.setRadio(on);
        },
        onError: (Object e) => debugPrint('adapterState: $e'),
      );
    } catch (e) {
      debugPrint('Bluetooth state unavailable: $e');
    }
    _refreshWifi();
  }

  /// Reads the phone's Wi-Fi. Wi-Fi on means the board gets put on your
  /// network (monitor from anywhere); off means Bluetooth-only pairing.
  Future<void> _refreshWifi() async {
    final bool on = await PhoneRadios.wifiEnabled();
    if (!mounted) return;
    if (on != _svc.value.wifiMode) _svc.setWifiMode(on);
  }

  /// Coming back from the Wi-Fi panel or Bluetooth settings.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshWifi();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _adapterSub?.cancel();
    _svc.snapshot.removeListener(_onSnapshot);
    _intro.dispose();
    _svc.stopScan();
    super.dispose();
  }

  /// Surfaces a failure that happened outside a tap - Bluetooth switched off
  /// mid-scan, permission denied, no radio. Connection failures are reported
  /// by _connect instead, and the _lastShownError guard stops both paths
  /// reporting the same thing twice.
  /// True while an error dialog is on screen. Without this, a burst of
  /// failures stacked several dialogs, and every tap landed on a modal
  /// barrier - which reads as the whole screen having frozen.
  bool _errorDialogOpen = false;

  void _onSnapshot() {
    final DeviceSnapshot snap = _svc.value;
    if (snap.state != DeviceState.failed) return;
    final String? err = snap.error;
    if (err == null ||
        err == _lastShownError ||
        _connectingOpen ||
        _errorDialogOpen) {
      return;
    }
    _lastShownError = err;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _errorDialogOpen = true;
      await showAppDialog(context, message: err);
      if (mounted) _errorDialogOpen = false;
    });
  }

  // -----------------------------------------------------------------
  //  Actions
  // -----------------------------------------------------------------

  Future<void> _showPrompt() async {
    final bool? go = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x66000000),
      builder: (BuildContext ctx) => const _ConnectPromptDialog(),
    );
    if (go == true && mounted) {
      await _startScan();
    }
  }

  Future<void> _startScan() async {
    _lastShownError = null;
    if (!_svc.value.radioOn) _svc.setRadio(true);
    await AppSound.instance.whoosh(variant: 2, volumeScale: 0.4);
    await _svc.startScan();
  }

  /// No app may switch Wi-Fi on Android 10+, so this opens the system
  /// Wi-Fi panel over the app. The lever follows the real state when the
  /// panel closes (see didChangeAppLifecycleState).
  Future<void> _toggleWifiMode(bool on) async {
    AppSound.instance.tap();
    await PhoneRadios.openWifiPanel();
    await _refreshWifi();
  }

  Future<void> _toggleRadio(bool on) async {
    AppSound.instance.tap();
    _lastShownError = null;

    if (!on) {
      // Android 12 and below: switched off directly. Android 13+: not
      // allowed for apps, so Bluetooth settings open instead. Either way
      // the lever follows the real adapter state through _adapterSub.
      final bool done = await PhoneRadios.disableBluetooth();
      if (!done) await PhoneRadios.openBluetoothSettings();
      return;
    }

    // Flip it immediately so the lever follows the thumb, then ask the OS.
    // Waiting for Android's prompt before moving the knob makes the control
    // feel broken for however long the user takes to answer it.
    _svc.setRadio(true);

    final bool ready = await _svc.enableRadio();
    if (!mounted) return;
    if (!ready) {
      // Back off, or the radar spins over a radio that is still off.
      _svc.setRadio(false);
      await AppSound.instance.error();
      if (!mounted) return;
      await showAppDialog(
        context,
        message: 'Bluetooth stayed off, so there is nothing to scan with. '
            'Turn it on from your phone\'s quick settings and try again.',
      );
      return;
    }
    await _startScan();
  }

  // The last network that paired successfully, so the sheet opens already
  // filled in and re-pairing is one tap instead of retyping a password.
  static const String _kWifiSsid = 'pg_wifi_ssid';
  static const String _kWifiPass = 'pg_wifi_pass';

  Future<void> _loadSavedWifi() async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      final String? ssid = p.getString(_kWifiSsid);
      if (ssid == null || ssid.isEmpty) return;
      _wifi ??= WifiCredentials(
        ssid: ssid,
        password: p.getString(_kWifiPass) ?? '',
      );
    } catch (e) {
      debugPrint('Could not load saved Wi-Fi: $e');
    }
  }

  Future<void> _saveWifi(WifiCredentials w) async {
    try {
      final SharedPreferences p = await SharedPreferences.getInstance();
      await p.setString(_kWifiSsid, w.ssid);
      await p.setString(_kWifiPass, w.password);
    } catch (e) {
      debugPrint('Could not save Wi-Fi: $e');
    }
  }

  Future<PairingChoice?> _askWifi() async {
    // Fill the name in from the network the phone is on, exactly as the
    // router spells it - a typed name ("Wifipayment170" for
    // "Wifipayment_170") is the most common reason pairing fails.
    final String? phoneSsid = await PhoneRadios.currentSsid();
    if (phoneSsid != null) {
      final WifiCredentials? saved = _wifi;
      _wifi = WifiCredentials(
        ssid: phoneSsid,
        password: saved != null && saved.ssid == phoneSsid ? saved.password : '',
      );
    }
    if (!mounted) return null;
    return showModalBottomSheet<PairingChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext ctx) => _WifiSheet(prefill: _wifi),
    );
  }

  Future<void> _connect(DiscoveredDevice device) async {
    // BLE and SoftAP hand the board a network it cannot otherwise reach;
    // cloud pairing does not. Asking the transport rather than assuming keeps
    // this screen correct when the transport is swapped.
    // The Wi-Fi lever decides this now, before a single dialog appears.
    // It used to be a button buried at the bottom of the credentials sheet,
    // which meant the only way to discover offline mode was to first be
    // asked for a network you might not have.
    WifiCredentials? wifi = _wifi;
    bool offline = !_svc.value.wifiMode;

    if (!offline && _svc.needsWifiCredentials) {
      final PairingChoice? choice = await _askWifi();
      if (choice == null || !mounted) return; // dismissed
      offline = choice.bluetoothOnly;
      // Two controls, one truth. Skipping from inside the sheet flips the
      // lever as well, or the user lands on the dashboard over Bluetooth
      // while the screen behind them still says Wi-Fi is on.
      if (offline) _svc.setWifiMode(false);
      if (!offline) {
        wifi = choice.wifi;
        _wifi = wifi;
      }
    }

    _cancelled = false;
    final NavigatorState nav = Navigator.of(context, rootNavigator: true);

    _connectingOpen = true;
    // Intentionally not awaited - the dialog stays up while the connection
    // runs underneath it, and it is popped from here when that finishes.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0x66000000),
      builder: (BuildContext ctx) => _ConnectingDialog(
        deviceName: device.name,
        offline: offline,
        onCancel: () {
          _cancelled = true;
          _connectingOpen = false;
          Navigator.of(ctx).pop();
        },
      ),
    );

    // Two different paths, deliberately chosen rather than fallen back to.
    // An automatic fallback to Bluetooth when Wi-Fi fails would quietly
    // give the user a 10-metre leash while the app still said "monitor from
    // anywhere" - the difference matters too much to hide.
    final String? error = offline
        ? await _svc.connectOffline(device)
        : await _svc.connect(device, wifi: wifi);

    if (!mounted) return;
    if (_connectingOpen) {
      nav.pop();
      _connectingOpen = false;
    }
    if (_cancelled) return;

    if (error != null) {
      _lastShownError = error; // stop _onSnapshot repeating it
      await AppSound.instance.error();
      if (!mounted) return;
      await showAppDialog(context, message: error);
      return;
    }

    if (offline) {
      // Point the whole app at the Bluetooth link. stop() first because
      // TelemetryService.start() is a no-op when it is already running on
      // the same device id - without it the dashboard would keep listening
      // to the old source and show nothing.
      await TelemetryService.instance.stop();
      TelemetryService.instance.source = BleTelemetrySource();
      final String? id = _svc.cloudDeviceId;
      if (id != null) await TelemetryService.instance.start(id);

      await AppSound.instance.success();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierColor: const Color(0x66000000),
        builder: (BuildContext ctx) => _SuccessDialog(
          deviceName: device.name,
          subtitle: 'Bluetooth only - works without internet',
        ),
      );
      return;
    }

    // Back on the cloud path: point the app at Firebase again, in case this
    // pairing follows an offline session in the same app run.
    if (TelemetryService.instance.source is BleTelemetrySource) {
      await TelemetryService.instance.stop();
      TelemetryService.instance.source = FirebaseTelemetrySource();
    }

    // Record who owns this board and who may publish for it. Without this
    // the database rules reject every reading the board sends, and the
    // dashboard sits on "waiting for the device" forever with no error.
    final String? writerUid = _svc.transport.pairedWriterUid;
    final String? cloudId = _svc.transport.pairedCloudId;
    if (writerUid != null && cloudId != null) {
      try {
        await FirebaseTelemetrySource()
            .claimDevice(deviceId: cloudId, writerUid: writerUid);
      } catch (e) {
        debugPrint('Could not claim device: $e');
        if (!mounted) return;
        await showAppDialog(
          context,
          message: 'Paired, but could not register the device with your '
              'account. Readings will not arrive until this succeeds. '
              'Check your connection and pair again.',
        );
        return;
      }
    }

    if (wifi != null) await _saveWifi(wifi);

    // Listen again now that the database lets this account read the board -
    // an earlier attempt (before it was registered) was refused and ended.
    if (cloudId != null) {
      await TelemetryService.instance.stop();
      await TelemetryService.instance.start(cloudId);
      ProfileSync.instance.start();
    }

    await AppSound.instance.success();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierColor: const Color(0x66000000),
      builder: (BuildContext ctx) => _SuccessDialog(deviceName: device.name),
    );
  }

  Future<void> _disconnect() async {
    await _svc.disconnect();

    // Offline mode's data path IS the link that just closed. Leaving
    // BleTelemetrySource installed would leave every screen subscribed to a
    // stream that can never emit again - a dashboard frozen on its last
    // reading, which looks exactly like a live one.
    if (TelemetryService.instance.source is BleTelemetrySource) {
      await TelemetryService.instance.stop();
      TelemetryService.instance.source = FirebaseTelemetrySource();
    }
  }

  // -----------------------------------------------------------------
  //  Build
  // -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double side = AppMetrics.s(w, 22);

    // The green runs under the status bar, so the clock and battery icons
    // have to be drawn light or they disappear into it.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: ConnectColours.fieldBottom,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            // Stops, not an even split: the top third carries the logo and
            // the title and wants the brighter green, while the lower half
            // sits behind the radar and reads better darker.
            stops: <double>[0.0, 0.52, 1.0],
            colors: <Color>[
              ConnectColours.fieldTop,
              ConnectColours.fieldMid,
              ConnectColours.fieldBottom,
            ],
          ),
        ),
        // Bottom inset KEPT. The nav bar floats with its own 14pt margin,
        // but on a gesture-navigation phone that margin is nowhere near the
        // system gesture bar's height - without SafeArea the nav sits under
        // it and the labels are half-covered.
        child: SafeArea(
        child: ValueListenableBuilder<DeviceSnapshot>(
          valueListenable: _svc.snapshot,
          builder: (BuildContext context, DeviceSnapshot snap, Widget? _) {
            return Column(
              children: <Widget>[
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(side, AppMetrics.s(w, 14), side, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        StaggerIn(
                          controller: _intro,
                          slot: 0,
                          child: BrandLockup(
                            screenW: w,
                            logoPx: 30,
                            guardColour: ConnectColours.onField,
                          ),
                        ),
                        SizedBox(height: AppMetrics.s(w, 22)),

                        StaggerIn(
                          controller: _intro,
                          slot: 1,
                          child: _titleRow(w, snap),
                        ),
                        SizedBox(height: AppMetrics.s(w, 8)),

                        StaggerIn(
                          controller: _intro,
                          slot: 2,
                          child: Text(
                            'Connect your smart appliance to PlantGuard, tap '
                            'PlantGuard to monitor your plants and receive '
                            'real-time information from the device.',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 11.5),
                              height: 1.5,
                              color: ConnectColours.onFieldSoft,
                            ),
                          ),
                        ),
                        SizedBox(height: AppMetrics.s(w, 14)),

                        StaggerIn(
                          controller: _intro,
                          slot: 3,
                          child: _levers(w, snap),
                        ),
                        SizedBox(height: AppMetrics.s(w, 14)),

                        StaggerIn(
                          controller: _intro,
                          slot: 3,
                          child: _radarPanel(w, snap),
                        ),
                        SizedBox(height: AppMetrics.s(w, 20)),

                        StaggerIn(
                          controller: _intro,
                          slot: 4,
                          child: Text(
                            'Connected Device',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: AppMetrics.s(w, 12.5),
                              fontWeight: FontWeight.w700,
                              color: ConnectColours.onField,
                            ),
                          ),
                        ),
                        SizedBox(height: AppMetrics.s(w, 10)),

                        StaggerIn(
                          controller: _intro,
                          slot: 5,
                          child: _deviceChip(w, snap),
                        ),
                        SizedBox(height: AppMetrics.s(w, 24)),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        ),
      ),
      ),
    );
  }

  // Same header as the Water and Battery screens: a back arrow and the
  // title, no bottom bar. This screen is a step you finish and leave, not
  // a tab, so a nav bar here only looked out of place.
  Widget _titleRow(double w, DeviceSnapshot snap) {
    final bool canBack = Navigator.of(context).canPop();
    return Row(
      children: <Widget>[
        if (canBack) ...<Widget>[
          PressableScale(
            pressedScale: 0.88,
            onTap: () => Navigator.of(context).maybePop(),
            child: Icon(
              Icons.arrow_back_rounded,
              size: AppMetrics.s(w, 22),
              color: ConnectColours.onField,
            ),
          ),
          SizedBox(width: AppMetrics.s(w, 12)),
        ],
        Expanded(
          child: Text(
            widget.title,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 19),
              fontWeight: FontWeight.w800,
              color: ConnectColours.onField,
            ),
          ),
        ),
      ],
    );
  }

  /// THE TWO LEVERS.
  ///
  /// They are not the same kind of switch, and the subtitles say so rather
  /// than leaving the user to assume they are a matched pair:
  ///
  ///   Bluetooth is a RADIO. It is the phone's, the app can turn it on, and
  ///   nothing can be found while it is off - pairing happens over BLE in
  ///   both modes.
  ///
  ///   Wi-Fi is a MODE. No app can switch a modern Android phone's Wi-Fi,
  ///   and the phone's Wi-Fi is not what matters anyway - what matters is
  ///   whether the BOARD gets put on a network. On means cloud and worldwide
  ///   range; off means Bluetooth-only and about ten metres.
  Widget _levers(double w, DeviceSnapshot snap) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: AppMetrics.s(w, 14),
        vertical: AppMetrics.s(w, 4),
      ),
      decoration: BoxDecoration(
        color: ConnectColours.inset,
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 18)),
        border: Border.all(color: ConnectColours.insetEdge),
      ),
      child: Column(
        children: <Widget>[
          _LeverRow(
            screenW: w,
            icon: snap.wifiMode
                ? Icons.wifi_rounded
                : Icons.wifi_off_rounded,
            label: 'Wi-Fi',
            subtitle: snap.wifiMode
                ? 'Phone Wi-Fi on - board joins your network'
                : 'Phone Wi-Fi off - Bluetooth only, stay within ~10m',
            value: snap.wifiMode,
            onChanged: _toggleWifiMode,
          ),
          Divider(
            height: 1,
            thickness: 1,
            color: ConnectColours.insetEdge,
          ),
          _LeverRow(
            screenW: w,
            icon: snap.radioOn
                ? Icons.bluetooth_rounded
                : Icons.bluetooth_disabled_rounded,
            label: 'Bluetooth',
            subtitle: snap.radioOn
                ? 'Phone Bluetooth on - ready to scan'
                : 'Phone Bluetooth off - turn on to pair',
            value: snap.radioOn,
            onChanged: _toggleRadio,
          ),
        ],
      ),
    );
  }

  Widget _radarPanel(double w, DeviceSnapshot snap) {
    final double panelPad = AppMetrics.s(w, 18);
    final double radar = AppMetrics.s(w, 212);

    final String caption;
    if (!snap.radioOn) {
      caption = 'Bluetooth is off';
    } else if (snap.state == DeviceState.scanning) {
      caption = 'Scanning for PlantGuard devices';
    } else if (snap.connected != null) {
      caption = 'Connected to ${snap.connected!.name}';
    } else if (snap.found.isEmpty) {
      caption = 'No devices found yet';
    } else {
      caption = 'Tap a device to connect';
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: panelPad),
      // The gradient and drop shadow are gone. Both existed to lift a green
      // card off a white page; on a green page they only muddy it. What is
      // left is a slight darkening and a hairline edge - just enough to say
      // "the radar lives in here" without redrawing a card.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppMetrics.s(w, 24)),
        color: ConnectColours.inset,
        border: Border.all(color: ConnectColours.insetEdge),
      ),
      child: Column(
        children: <Widget>[
          Text(
            caption,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 11.5),
              fontWeight: FontWeight.w600,
              color: ConnectColours.onField,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 4)),
          Text(
            snap.radioOn
                ? 'Place your device near your phone'
                : 'Turn Bluetooth on to start scanning',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 10),
              color: ConnectColours.onFieldFaint,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 14)),
          RadarScanner(
            size: radar,
            scanning: snap.state == DeviceState.scanning,
            devices: snap.radioOn ? snap.found : const <DiscoveredDevice>[],
            selectedId: snap.connected?.id,
            onTapDevice: snap.isBusy ? null : _connect,
          ),
          SizedBox(height: AppMetrics.s(w, 14)),
          _scanButton(w, snap),
        ],
      ),
    );
  }

  /// The closest board found, i.e. the strongest signal.
  DiscoveredDevice? _best(DeviceSnapshot snap) {
    if (snap.found.isEmpty) return null;
    DiscoveredDevice best = snap.found.first;
    for (final DiscoveredDevice d in snap.found) {
      if (d.rssi > best.rssi) best = d;
    }
    return best;
  }

  Future<void> _connectBest(DiscoveredDevice d) async {
    await _svc.stopScan();
    await _connect(d);
  }

  Widget _scanButton(double w, DeviceSnapshot snap) {
    final bool scanning = snap.state == DeviceState.scanning;
    final DiscoveredDevice? best =
        snap.radioOn && snap.connected == null ? _best(snap) : null;

    // FOUND ONE: the button becomes the way in. Tapping a dot on the radar
    // still works, but the button is the big, obvious target.
    if (best != null) {
      return PressableScale(
        onTap: snap.isBusy && !scanning ? null : () => _connectBest(best),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: AppMetrics.s(w, 22),
            vertical: AppMetrics.s(w, 11),
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppMetrics.s(w, 22)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.link_rounded,
                size: AppMetrics.s(w, 16),
                color: DashColours.appBackground,
              ),
              SizedBox(width: AppMetrics.s(w, 6)),
              Text(
                'Connect to device',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 12),
                  fontWeight: FontWeight.w800,
                  color: DashColours.appBackground,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return PressableScale(
      onTap: !snap.radioOn
          ? null
          : (scanning ? () => _svc.stopScan() : _startScan),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: AppMetrics.s(w, 20),
          vertical: AppMetrics.s(w, 9),
        ),
        decoration: BoxDecoration(
          color: const Color(0x2BFFFFFF),
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 20)),
          border: Border.all(color: const Color(0x59FFFFFF)),
        ),
        child: Text(
          scanning ? 'Stop scanning' : 'Scan for devices',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(w, 11.5),
            fontWeight: FontWeight.w700,
            color: snap.radioOn ? Colors.white : const Color(0x80FFFFFF),
          ),
        ),
      ),
    );
  }

  Widget _deviceChip(double w, DeviceSnapshot snap) {
    final DiscoveredDevice? dev = snap.connected;
    final bool live = dev != null && snap.state == DeviceState.connected;

    if (dev == null) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: AppMetrics.s(w, 14)),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
          border: Border.all(color: ConnectColours.insetEdge),
        ),
        child: Text(
          'Not Connected',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(w, 13),
            fontWeight: FontWeight.w600,
            color: ConnectColours.onFieldFaint,
          ),
        ),
      );
    }

    return PressableScale(
      onTap: _disconnect,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: AppMetrics.s(w, 14),
          vertical: AppMetrics.s(w, 11),
        ),
        decoration: BoxDecoration(
          color: ConnectColours.chipFill,
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
          border: Border.all(color: ConnectColours.chipStroke),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: AppMetrics.s(w, 32),
              height: AppMetrics.s(w, 32),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFEAF4E1),
              ),
              padding: EdgeInsets.all(AppMetrics.s(w, 5)),
              child: Image.asset(
                'assets/images/plantguard_logo.png',
                fit: BoxFit.contain,
                errorBuilder: (BuildContext c, Object e, StackTrace? s) =>
                    const Icon(Icons.eco, color: Color(0xFF5EA82E), size: 18),
              ),
            ),
            SizedBox(width: AppMetrics.s(w, 11)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    dev.name,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 13.5),
                      fontWeight: FontWeight.w700,
                      color: ConnectColours.ink,
                    ),
                  ),
                  Text(
                    // Not on Bluetooth is normal after Wi-Fi pairing - the
                    // board talks through the internet from then on.
                    live
                        ? 'Connected - tap to disconnect'
                        : TelemetryService.instance.telemetry.value.online
                            ? 'Online via Wi-Fi'
                            : 'Paired - waiting for readings',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 10.5),
                      color: ConnectColours.muted,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: AppMetrics.s(w, 9),
              height: AppMetrics.s(w, 9),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: live
                    ? const Color(0xFF4CAF50)
                    : const Color(0xFFCBD5C4),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
//  Controls
// ===========================================================================

/// Hand-rolled rather than Material's Switch, because Switch's colour
/// parameters were renamed across recent Flutter versions and a custom pill
/// also matches the Figma more closely than the platform one does.
class _PillSwitch extends StatelessWidget {
  const _PillSwitch({
    required this.screenW,
    required this.value,
    required this.onChanged,
  });

  final double screenW;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final double track = AppMetrics.s(screenW, 48);
    final double height = AppMetrics.s(screenW, 28);
    final double pad = AppMetrics.s(screenW, 3);
    final double knob = height - pad * 2;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        width: track,
        height: height,
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(
          // On a green field the old "green = on" track was invisible. The
          // ON state is now near-white and the knob goes dark green, so the
          // contrast flips with the state instead of vanishing into it.
          color: value ? const Color(0xFFF2FBEC) : const Color(0x2EFFFFFF),
          borderRadius: BorderRadius.circular(height),
          border: Border.all(
            color: value ? Colors.transparent : const Color(0x47FFFFFF),
          ),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: knob,
            height: knob,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value ? const Color(0xFF3F7F17) : Colors.white,
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One labelled lever: icon, name, a line of consequence, and the switch.
///
/// The subtitle is not decoration. These two switches do very different
/// things, and a bare "Wi-Fi / Bluetooth" pair invites the reading that one
/// is simply the other's alternative.
class _LeverRow extends StatelessWidget {
  const _LeverRow({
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
      // The whole row is the target, not just the switch. A 48x28 pill is
      // under the comfortable minimum for a thumb.
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: AppMetrics.s(w, 11)),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: AppMetrics.s(w, 20),
              color: value
                  ? ConnectColours.onField
                  : ConnectColours.onFieldFaint,
            ),
            SizedBox(width: AppMetrics.s(w, 11)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 14),
                      fontWeight: FontWeight.w700,
                      color: ConnectColours.onField,
                    ),
                  ),
                  SizedBox(height: AppMetrics.s(w, 2)),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 10),
                      height: 1.3,
                      color: ConnectColours.onFieldFaint,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: AppMetrics.s(w, 10)),
            _PillSwitch(screenW: w, value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _GreenButton extends StatelessWidget {
  const _GreenButton({
    required this.label,
    required this.screenW,
    this.onPressed,
  });

  final String label;
  final double screenW;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      onTap: onPressed,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: AppMetrics.s(screenW, 13)),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppMetrics.s(screenW, 12)),
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF6DB735), Color(0xFF4A8C1F)],
          ),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x404A8C1F),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: AppMetrics.s(screenW, 14),
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(horizontal: AppMetrics.s(w, 38)),
      child: Container(
        padding: EdgeInsets.all(AppMetrics.s(w, 22)),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppMetrics.s(w, 20)),
          boxShadow: const <BoxShadow>[
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 28,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class _LogoDisc extends StatelessWidget {
  const _LogoDisc({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.18),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFFEAF4E1),
      ),
      child: Image.asset(
        'assets/images/plantguard_logo.png',
        fit: BoxFit.contain,
        errorBuilder: (BuildContext c, Object e, StackTrace? s) => Icon(
          Icons.eco,
          color: const Color(0xFF5EA82E),
          size: size * 0.5,
        ),
      ),
    );
  }
}

class _ConnectPromptDialog extends StatelessWidget {
  const _ConnectPromptDialog();

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return _DialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _LogoDisc(size: AppMetrics.s(w, 54)),
          SizedBox(height: AppMetrics.s(w, 14)),
          Text(
            'Connect To PlantGuard',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 16),
              fontWeight: FontWeight.w800,
              color: ConnectColours.ink,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 8)),
          Text(
            'Connect to PlantGuard to monitor your plants and access '
            'real-time information from the device.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 11.5),
              height: 1.5,
              color: ConnectColours.muted,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 18)),
          _GreenButton(
            label: 'Connect Now',
            screenW: w,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          SizedBox(height: AppMetrics.s(w, 6)),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              'Not now',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 12),
                color: ConnectColours.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectingDialog extends StatelessWidget {
  const _ConnectingDialog({
    required this.deviceName,
    required this.onCancel,
    this.offline = false,
  });

  final String deviceName;
  final VoidCallback onCancel;

  /// Offline mode waits on a Bluetooth reading, not a Wi-Fi join, and those
  /// take wildly different amounts of time. Saying which one is happening
  /// stops a 3-second wait feeling broken and a 30-second one feeling hung.
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    // Back gesture must not strand the dialog with the connection still
    // running underneath, so it routes through the same cancel path.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) onCancel();
      },
      child: _DialogShell(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: AppMetrics.s(w, 46),
              height: AppMetrics.s(w, 46),
              child: const CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF5EA82E)),
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 16)),
            Text(
              offline
                  ? 'Reading over Bluetooth...'
                  : 'Connecting to device...',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 14),
                fontWeight: FontWeight.w700,
                color: ConnectColours.ink,
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 4)),
            Text(
              offline
                  ? '$deviceName  -  no internet needed'
                  : deviceName,
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: AppMetrics.s(w, 11.5),
                color: ConnectColours.muted,
              ),
            ),
            SizedBox(height: AppMetrics.s(w, 12)),
            TextButton(
              onPressed: onCancel,
              child: Text(
                'Cancel',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 12.5),
                  fontWeight: FontWeight.w600,
                  color: ConnectColours.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuccessDialog extends StatefulWidget {
  const _SuccessDialog({required this.deviceName, this.subtitle});

  final String deviceName;

  /// Says which path was taken when it is not the usual one. Offline mode
  /// looks identical otherwise, and a user who does not know they are on
  /// Bluetooth will walk away from the board and think the app broke.
  final String? subtitle;

  @override
  State<_SuccessDialog> createState() => _SuccessDialogState();
}

class _SuccessDialogState extends State<_SuccessDialog> {
  Timer? _close;

  @override
  void initState() {
    super.initState();
    // A confirmation, not a decision - it does not need an OK button the way
    // an error does. Tapping anywhere still dismisses it immediately.
    _close = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    _close?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    return _DialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 520),
            curve: Curves.easeOutBack,
            builder: (BuildContext c, double t, Widget? child) =>
                Transform.scale(scale: t, child: child),
            child: Container(
              width: AppMetrics.s(w, 54),
              height: AppMetrics.s(w, 54),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF5EA82E),
              ),
              child: Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: AppMetrics.s(w, 30),
              ),
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 14)),
          Text(
            'Successfully Connected',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 15),
              fontWeight: FontWeight.w800,
              color: ConnectColours.ink,
            ),
          ),
          SizedBox(height: AppMetrics.s(w, 5)),
          Text(
            widget.deviceName,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: AppMetrics.s(w, 11.5),
              color: ConnectColours.muted,
            ),
          ),
          if (widget.subtitle != null) ...<Widget>[
            SizedBox(height: AppMetrics.s(w, 6)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.bluetooth_rounded,
                  size: AppMetrics.s(w, 13),
                  color: const Color(0xFF3987E5),
                ),
                SizedBox(width: AppMetrics.s(w, 4)),
                Text(
                  widget.subtitle!,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: AppMetrics.s(w, 10.5),
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF3987E5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ===========================================================================
//  Toast - the floating "Device Connected Successfully" card in the Figma.
// ===========================================================================

void showDeviceToast(BuildContext context, String message) {
  final OverlayState? overlay = Overlay.maybeOf(context);
  if (overlay == null) return;

  final double w = MediaQuery.of(context).size.width;
  late final OverlayEntry entry;

  entry = OverlayEntry(
    builder: (BuildContext ctx) => Positioned(
      top: MediaQuery.of(ctx).padding.top + AppMetrics.s(w, 14),
      left: AppMetrics.s(w, 22),
      right: AppMetrics.s(w, 22),
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
          builder: (BuildContext c, double t, Widget? child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, (1 - t) * -14),
              child: child,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: AppMetrics.s(w, 14),
                vertical: AppMetrics.s(w, 11),
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppMetrics.s(w, 14)),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: <Widget>[
                  _LogoDisc(size: AppMetrics.s(w, 28)),
                  SizedBox(width: AppMetrics.s(w, 10)),
                  Expanded(
                    child: Text(
                      message,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 12),
                        fontWeight: FontWeight.w600,
                        color: ConnectColours.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  overlay.insert(entry);
  Timer(const Duration(milliseconds: 2200), entry.remove);
}

// ===========================================================================
//  Wi-Fi handover sheet
//
//  The board has no keyboard, so the phone collects the home network and
//  passes it across the BLE link. This screen is not in the Figma because
//  the Figma assumes the board is already online - but with BLE or SoftAP
//  provisioning there is no way to skip it.
// ===========================================================================

class _WifiSheet extends StatefulWidget {
  const _WifiSheet({this.prefill});

  final WifiCredentials? prefill;

  @override
  State<_WifiSheet> createState() => _WifiSheetState();
}

class _WifiSheetState extends State<_WifiSheet> {
  late final TextEditingController _ssid;
  late final TextEditingController _pass;
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _ssid = TextEditingController(text: widget.prefill?.ssid ?? '');
    _pass = TextEditingController(text: widget.prefill?.password ?? '');
  }

  @override
  void dispose() {
    _ssid.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      AppSound.instance.error();
      return;
    }
    Navigator.of(context).pop(
      PairingChoice.online(
        WifiCredentials(ssid: _ssid.text.trim(), password: _pass.text),
      ),
    );
  }

  /// Leaves the form alone on purpose - skipping Wi-Fi is not a validation
  /// failure, and making the user clear two fields to get past them would
  /// be absurd.
  void _skipWifi() {
    Navigator.of(context).pop(const PairingChoice.skipWifi());
  }

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.of(context).size.width;
    final double pad = AppMetrics.s(w, 22);

    return Padding(
      // Lifts the sheet clear of the keyboard instead of letting it cover
      // the password field, which on a short phone hides the only field
      // that matters.
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        padding: EdgeInsets.fromLTRB(pad, AppMetrics.s(w, 12), pad, pad),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppMetrics.s(w, 22)),
          ),
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: Container(
                  width: AppMetrics.s(w, 40),
                  height: AppMetrics.s(w, 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDDE4D7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 16)),
              Text(
                'Which Wi-Fi should the device use?',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 16),
                  fontWeight: FontWeight.w800,
                  color: ConnectColours.ink,
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 6)),
              Text(
                'PlantGuard sends this to the device over Bluetooth so it can '
                'get online by itself. Your password is not saved on your '
                'phone.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: AppMetrics.s(w, 11.5),
                  height: 1.5,
                  color: ConnectColours.muted,
                ),
              ),
              SizedBox(height: AppMetrics.s(w, 18)),

              _LightField(
                screenW: w,
                controller: _ssid,
                label: 'Network name (SSID)',
                icon: Icons.wifi_rounded,
                textInputAction: TextInputAction.next,
                validator: (String? v) =>
                    (v == null || v.trim().isEmpty)
                        ? 'Enter your Wi-Fi name'
                        : null,
              ),
              SizedBox(height: AppMetrics.s(w, 12)),
              _LightField(
                screenW: w,
                controller: _pass,
                label: 'Password',
                icon: Icons.lock_outline_rounded,
                obscure: _obscure,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                // Deliberately no validator: open networks have no password,
                // and refusing to continue without one would make those
                // impossible to set up.
                trailing: PressableScale(
                  pressedScale: 0.85,
                  onTap: () => setState(() => _obscure = !_obscure),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Icon(
                      _obscure
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: AppMetrics.s(w, 19),
                      color: ConnectColours.muted,
                    ),
                  ),
                ),
              ),

              SizedBox(height: AppMetrics.s(w, 10)),
              Row(
                children: <Widget>[
                  Icon(
                    Icons.info_outline_rounded,
                    size: AppMetrics.s(w, 14),
                    color: ConnectColours.muted,
                  ),
                  SizedBox(width: AppMetrics.s(w, 6)),
                  Expanded(
                    child: Text(
                      'Your ESP32-C5 supports 2.4GHz and 5GHz, so either band '
                      'works.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: AppMetrics.s(w, 10.5),
                        color: ConnectColours.muted,
                      ),
                    ),
                  ),
                ],
              ),

              SizedBox(height: AppMetrics.s(w, 18)),
              _GreenButton(
                label: 'Connect device',
                screenW: w,
                onPressed: _submit,
              ),
              SizedBox(height: AppMetrics.s(w, 8)),

              // OFFLINE MODE.
              //
              // Placed here, under the Wi-Fi form, because this is where
              // someone ends up when the network will not cooperate - no
              // password to hand, no internet behind the router, or a join
              // that keeps failing. The trade-off is spelled out rather
              // than buried: it works with nothing, within one room.
              Center(
                child: PressableScale(
                  pressedScale: 0.96,
                  onTap: _skipWifi,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: AppMetrics.s(w, 14),
                      vertical: AppMetrics.s(w, 10),
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x143987E5),
                      borderRadius:
                          BorderRadius.circular(AppMetrics.s(w, 12)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.bluetooth_rounded,
                          size: AppMetrics.s(w, 16),
                          color: const Color(0xFF3987E5),
                        ),
                        SizedBox(width: AppMetrics.s(w, 7)),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Skip Wi-Fi - use Bluetooth only',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: AppMetrics.s(w, 12),
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF2B6FC4),
                              ),
                            ),
                            SizedBox(height: AppMetrics.s(w, 1)),
                            Text(
                              'No internet needed. Stay within ~10m.',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: AppMetrics.s(w, 10),
                                color: ConnectColours.muted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              SizedBox(height: AppMetrics.s(w, 4)),
              Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: AppMetrics.s(w, 12.5),
                      color: ConnectColours.muted,
                    ),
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

/// A light-theme text field. AppField exists but is built for the dark glass
/// screens, and its colours are unreadable on white.
class _LightField extends StatelessWidget {
  const _LightField({
    required this.screenW,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.validator,
    this.trailing,
    this.textInputAction,
    this.onSubmitted,
  });

  final double screenW;
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final String? Function(String?)? validator;
  final Widget? trailing;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final double r = AppMetrics.s(screenW, 12);
    final OutlineInputBorder base = OutlineInputBorder(
      borderRadius: BorderRadius.circular(r),
      borderSide: const BorderSide(color: Color(0xFFE2EADC)),
    );

    return TextFormField(
      controller: controller,
      obscureText: obscure,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      textInputAction: textInputAction,
      onFieldSubmitted: onSubmitted,
      validator: validator,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: AppMetrics.s(screenW, 13.5),
        color: ConnectColours.ink,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(screenW, 12),
          color: ConnectColours.muted,
        ),
        prefixIcon: Icon(
          icon,
          size: AppMetrics.s(screenW, 19),
          color: ConnectColours.muted,
        ),
        suffixIcon: trailing,
        filled: true,
        fillColor: const Color(0xFFF6F9F3),
        contentPadding: EdgeInsets.symmetric(
          horizontal: AppMetrics.s(screenW, 14),
          vertical: AppMetrics.s(screenW, 14),
        ),
        border: base,
        enabledBorder: base,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(r),
          borderSide: const BorderSide(color: Color(0xFF5EA82E), width: 1.6),
        ),
        errorStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: AppMetrics.s(screenW, 10.5),
        ),
      ),
    );
  }
}
