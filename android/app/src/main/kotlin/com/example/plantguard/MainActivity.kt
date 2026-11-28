package com.example.plantguard

import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Lets the connect screen's Wi-Fi and Bluetooth levers act on the PHONE's
 * radios, as far as Android allows:
 *
 *  - Wi-Fi: since Android 10 no app may switch Wi-Fi itself. We read whether
 *    it is on, and open the system Wi-Fi panel (a pop-up over the app) so
 *    the user can flip it in one tap.
 *  - Bluetooth: turning ON is done by flutter_blue_plus (system prompt).
 *    Turning OFF works directly up to Android 12; on 13+ Android removed
 *    that, so we open Bluetooth settings instead.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plantguard/radios")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "wifiEnabled" -> result.success(wifiEnabled())
                    "currentSsid" -> result.success(currentSsid())
                    "openWifiPanel" -> {
                        openWifiPanel()
                        result.success(null)
                    }
                    "disableBluetooth" -> result.success(disableBluetooth())
                    "openBluetoothSettings" -> {
                        openBluetoothSettings()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun wifiEnabled(): Boolean {
        return try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            wm.isWifiEnabled
        } catch (e: Exception) {
            false
        }
    }

    /**
     * The name of the Wi-Fi the phone is on right now, so the pairing form
     * can fill it in exactly (no typos like "Wifipayment170" vs
     * "Wifipayment_170"). Needs location permission, which the app already
     * has for Bluetooth scanning. Null when it cannot be read.
     */
    @Suppress("DEPRECATION")
    private fun currentSsid(): String? {
        return try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            val raw = wm.connectionInfo?.ssid ?: return null
            val ssid = raw.trim().removePrefix("\"").removeSuffix("\"")
            if (ssid.isEmpty() || ssid == "<unknown ssid>") null else ssid
        } catch (e: Exception) {
            null
        }
    }

    private fun openWifiPanel() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            Intent(Settings.Panel.ACTION_WIFI)
        } else {
            Intent(Settings.ACTION_WIFI_SETTINGS)
        }
        try {
            startActivity(intent)
        } catch (e: Exception) {
            startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS))
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun disableBluetooth(): Boolean {
        if (Build.VERSION.SDK_INT >= 33) return false
        return try {
            val bm = getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
            bm.adapter?.disable() ?: false
        } catch (e: Exception) {
            false
        }
    }

    private fun openBluetoothSettings() {
        try {
            startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
        } catch (e: Exception) {
            startActivity(Intent(Settings.ACTION_SETTINGS))
        }
    }
}
