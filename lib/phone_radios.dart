import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone's own Wi-Fi and Bluetooth, for the connect screen's levers.
///
/// Backed by a small method channel in MainActivity.kt. Android limits what
/// any app may do here, and the levers are honest about it:
///   - Wi-Fi cannot be switched by an app since Android 10, so turning it
///     on or off opens the system Wi-Fi panel over the app.
///   - Bluetooth can be turned ON by the app (system prompt). Turning it OFF
///     works up to Android 12; on 13 and later it opens Bluetooth settings.
class PhoneRadios {
  PhoneRadios._();

  static const MethodChannel _ch = MethodChannel('plantguard/radios');

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Whether the phone's Wi-Fi is on. Assumes on where it cannot be read
  /// (iOS, desktop), which keeps the old default behaviour there.
  static Future<bool> wifiEnabled() async {
    if (!_android) return true;
    try {
      return await _ch.invokeMethod<bool>('wifiEnabled') ?? true;
    } catch (e) {
      debugPrint('PhoneRadios.wifiEnabled: $e');
      return true;
    }
  }

  /// The Wi-Fi network the phone is on right now, or null if unknown.
  static Future<String?> currentSsid() async {
    if (!_android) return null;
    try {
      return await _ch.invokeMethod<String>('currentSsid');
    } catch (e) {
      debugPrint('PhoneRadios.currentSsid: $e');
      return null;
    }
  }

  static Future<void> openWifiPanel() async {
    if (!_android) return;
    try {
      await _ch.invokeMethod<void>('openWifiPanel');
    } catch (e) {
      debugPrint('PhoneRadios.openWifiPanel: $e');
    }
  }

  /// Returns true if Bluetooth was switched off directly. False means the
  /// phone does not allow it (Android 13+) and settings should be opened.
  static Future<bool> disableBluetooth() async {
    if (!_android) return false;
    try {
      return await _ch.invokeMethod<bool>('disableBluetooth') ?? false;
    } catch (e) {
      debugPrint('PhoneRadios.disableBluetooth: $e');
      return false;
    }
  }

  static Future<void> openBluetoothSettings() async {
    if (!_android) return;
    try {
      await _ch.invokeMethod<void>('openBluetoothSettings');
    } catch (e) {
      debugPrint('PhoneRadios.openBluetoothSettings: $e');
    }
  }
}
