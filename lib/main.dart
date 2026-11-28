import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_shell.dart';
import 'app_sound.dart';
import 'ble_transport.dart';
import 'device_service.dart';
import 'firebase_telemetry.dart';
import 'telemetry_service.dart';
import 'firebase_options.dart';
import 'splashscreen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Draw behind the phone's status and gesture bars so the green fills the
  // whole screen and the bottom tab bar reaches the very edge.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarDividerColor: Color(0x00000000),
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  ));

  // Must finish BEFORE runApp - anything touching FirebaseAuth or Firestore
  // before this throws "No Firebase App '[DEFAULT]' has been created".
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  await AppSound.instance.init();

  // Which radio the connect screen pairs over.
  //
  // Swap this one line for MockTransport() to demo the entire pairing flow
  // with no hardware present - useful on an emulator, which has no BLE, and
  // for showing the app before the board is built.
  DeviceService.instance.transport = BleTransport();

  // Live readings from Realtime Database. Swap for MockTelemetrySource() to
  // demo every screen with drifting fake values and no hardware at all.
  // Reads from the asia-southeast1 database; the URL is kDatabaseUrl in
  // firebase_telemetry.dart, defaulted so no call site can forget it.
  TelemetryService.instance.source = FirebaseTelemetrySource();

  runApp(const PlantGuardApp());
}

/// Plays the transition whoosh on screen changes, anywhere in the app.
///
/// Doing it here rather than inside each route helper means any navigation
/// gets the sound automatically - including pops and back-gesture pops - and
/// no call site can forget it.
///
/// WHY THE SOUND WAS DOUBLING
/// This observer used to fire on EVERY route, and in Flutter a dialog and a
/// bottom sheet are routes. So one pairing attempt played: prompt dialog
/// open, prompt close, Wi-Fi sheet open, sheet close, connecting dialog
/// open, connecting close, success dialog open, success close - eight
/// whooshes, several of them back to back, on top of the tap and success
/// sounds the screens play deliberately.
///
/// Two filters fix it, and they fix different halves of the problem:
///
///   1. PAGE ROUTES ONLY. A dialog is not a journey. PageRoute and
///      PopupRoute are siblings, so asking for PageRoute excludes every
///      dialog, sheet and menu while keeping real screen changes.
///
///   2. A COOLDOWN. Even among real screens, one gesture often produces two
///      events - pushReplacement fires didReplace and didRemove, and
///      pushAndRemoveUntil fires a push plus a pop per discarded route.
///      Those are one movement to the user, so they get one sound.
class SoundNavigatorObserver extends NavigatorObserver {
  DateTime _lastPlayed = DateTime.fromMillisecondsSinceEpoch(0);

  /// Comfortably longer than a transition, so the two ends of one
  /// pop-then-push chain collapse, and short enough that deliberately
  /// tapping through two screens still sounds twice.
  static const Duration _cooldown = Duration(milliseconds: 280);

  void _play({required double volume}) {
    final DateTime now = DateTime.now();
    if (now.difference(_lastPlayed) < _cooldown) return;
    _lastPlayed = now;
    AppSound.instance.whoosh(variant: 2, volumeScale: volume);
  }

  /// Dialogs, bottom sheets, menus and the modal barrier are all routes and
  /// none of them are a change of screen.
  bool _isScreen(Route<dynamic>? route) =>
      route is PageRoute && route is! PopupRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // previousRoute is null for the very first route, i.e. app launch. The
    // splash shouldn't whoosh itself into existence.
    if (previousRoute != null && _isScreen(route)) _play(volume: 0.4);
    super.didPush(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Quieter going back. Returning somewhere you have already been is a
    // smaller event than arriving somewhere new, and matching their volumes
    // made every back gesture feel like a fresh announcement.
    if (_isScreen(route)) _play(volume: 0.26);
    super.didPop(route, previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_isScreen(newRoute)) _play(volume: 0.4);
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
  }
}

class PlantGuardApp extends StatefulWidget {
  const PlantGuardApp({super.key});

  @override
  State<PlantGuardApp> createState() => _PlantGuardAppState();
}

class _PlantGuardAppState extends State<PlantGuardApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppSound.instance.dispose();
    super.dispose();
  }

  /// Ambient shouldn't keep playing once the app is backgrounded, and should
  /// pick back up on return. Both calls no-op unless it was actually running,
  /// so this is harmless while the user is still on splash/login/signup.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        AppSound.instance.resumeAmbient();
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        AppSound.instance.pauseAmbient();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PlantGuard',
      debugShowCheckedModeBanner: false,
      navigatorObservers: <NavigatorObserver>[SoundNavigatorObserver()],
      // The one background every signed-in screen sits on. Painted here,
      // under the Navigator, so it never takes part in a transition.
      builder: (BuildContext context, Widget? child) => ColoredBox(
        color: DashColours.appBackground,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        // Inter is bundled (see the fonts: block in pubspec.yaml), so it is
        // the app-wide default rather than being set widget by widget.
        fontFamily: 'Inter',
        primaryColor: const Color(0xFF6BA342),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6BA342),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}