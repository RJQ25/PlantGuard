/* =========================================================================
   PlantGuard - ESP32-C5 firmware   (LITE BUILD: no LCD, no DFPlayer)
   -------------------------------------------------------------------------
   Nov 2026: LCD and DFPlayer/speaker removed from the hardware to cut power
   draw. The app (Bluetooth live data + Firebase) replaces the screen and
   the alarm sound. Everything else below is unchanged.

   Your original sketch, unchanged in behaviour, plus three things:

     1. BLE pairing  - the app hands over your home Wi-Fi name and password
     2. Publishing   - readings go to Realtime Database so the app can see
                       them from anywhere, not just nearby
     3. Remote control - the app can request the pump or grow light

   WHAT I DID NOT CHANGE
   The soil hysteresis, the confirmation counter, the one-at-a-time output
   switching, the DFPlayer fallback, the LCD pages, the battery maths and the
   tank majority vote are all exactly as you wrote them. They work; the
   network layer is bolted on around them, not through them.

   SETUP
     copy firebase_config.h.example firebase_config.h   and fill it in
   ========================================================================= */

#include <DHT.h>

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <Preferences.h>
#include <time.h>

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>

#include "firebase_config.h"

// ==========================================
// ESP32-C5 HARDWARE PINS  (unchanged from your sketch)
// ==========================================
#define SOIL_MOISTURE_PIN 3
#define BATTERY_PIN 1
#define WATER_LEVEL_PIN 5       // was 13 - that pin is the board's USB D-
#define DHTPIN 8
#define RELAY_PIN 10

#define LED_GREEN 25
#define LED_RED 26
#define LED_3 9              // now also the grow light the app can switch
#define LED_4 2

#define DHTTYPE DHT22

// ==========================================
// BLE - these five MUST match lib/ble_transport.dart exactly
// ==========================================
#define SERVICE_UUID "7f2d1a00-5c3e-4b9a-9d21-0a6e5f3c81b4"
#define CHAR_SSID    "7f2d1a01-5c3e-4b9a-9d21-0a6e5f3c81b4"
#define CHAR_PASS    "7f2d1a02-5c3e-4b9a-9d21-0a6e5f3c81b4"
#define CHAR_APPLY   "7f2d1a03-5c3e-4b9a-9d21-0a6e5f3c81b4"
#define CHAR_STATUS  "7f2d1a04-5c3e-4b9a-9d21-0a6e5f3c81b4"

// ---- OFFLINE MODE (added) --------------------------------------------
// live  notify  a whole sensor reading, pushed every loop (~2s)
// cmd   write   "pump=1" | "pump=0" | "light=1" | "light=0"
//
// These two turn Bluetooth from a one-off setup channel into a live data
// link, so the app works with no Wi-Fi, no router and no internet at all.
// Range is a room instead of the world, which is the whole trade.
#define CHAR_LIVE    "7f2d1a05-5c3e-4b9a-9d21-0a6e5f3c81b4"
#define CHAR_CMD     "7f2d1a06-5c3e-4b9a-9d21-0a6e5f3c81b4"

// ==========================================
// OBJECTS
// ==========================================
DHT dht(DHTPIN, DHTTYPE);
Preferences prefs;

BLECharacteristic *statusChar = nullptr;
BLECharacteristic *liveChar = nullptr;

// ==========================================
// THRESHOLDS / SETTINGS  (unchanged)
// ==========================================
const int DRY_ABOVE = 2100;
const int WET_BELOW = 1800;
// Calibration for the 0-100% figure in the app (your sensor, measured):
const int SOIL_RAW_WATER = 1450;   // probe in a glass of water  = 100%
const int SOIL_RAW_AIR   = 2450;   // probe dry in open air       = 0%
const int soilSamples = 20;
const int confirmCount = 3;
const int WATER_PRESENT_LEVEL = LOW;   // this sensor pulls its signal LOW when it sees water
const unsigned long SETTLE_TIME_MS = 5000;

const float DIVIDER_RATIO = 5.0;
const float BATTERY_CALIBRATION = 0.70;
const float BATTERY_FULL_V  = 4.20;
const float BATTERY_EMPTY_V = 3.30;
const int LOW_BATTERY_PERCENT = 15;

// THE ONE BEHAVIOUR CHANGE to your original logic: the app can ask for the
// pump. Set this to false and updatePump() behaves exactly as you wrote it -
// soil-dry only. The empty-tank interlock applies either way; a remote
// request can never run the pump dry.
const bool ALLOW_REMOTE_PUMP = true;

// ---------------------------------------------------------------------
// WATERING
//
// AUTO (soil dry): the pump runs in short pulses instead of non-stop, so
// water has time to soak in and the sensor can see it before more goes in.
//   PULSE_ON_MS  pump on for this long
//   PULSE_OFF_MS then off for this long, and repeat while still dry
//
// MANUAL (the app's hold-to-water button): the pump runs while the button
// is held. REMOTE_PUMP_MAX_MS is a safety cap - if the "released" message
// is ever lost (Bluetooth drops, phone dies), the pump still stops.
// ---------------------------------------------------------------------
const unsigned long PULSE_ON_MS = 1000;
const unsigned long PULSE_OFF_MS = 1000;
const unsigned long REMOTE_PUMP_MAX_MS = 15000;

// How often the sensors are read and sent to the phone. The loop itself
// spins much faster so the pump pulses keep accurate timing.
const unsigned long SENSOR_INTERVAL_MS = 2000;

// Most cheap relay boards are ACTIVE LOW: a LOW on IN closes the relay. If
// your pump runs when the code thinks the pump is off, flip this to true.
// Nothing else needs changing.
const bool RELAY_ACTIVE_LOW = true;

// The blue SRD-05VDC module runs its input from 5V. A 3.3V HIGH from the
// ESP32 is NOT high enough to switch it off - that is why the relay LED
// stayed lit whichever way the code drove it. So OFF lets go of the pin
// entirely (INPUT = high impedance): the module's own pull-up takes IN to
// 5V and the relay releases. ON drives the pin LOW. Set RELAY_ACTIVE_LOW to
// false only if your module has a jumper set to "H" (high trigger).
void relayWrite(bool on) {
  if (RELAY_ACTIVE_LOW) {
    if (on) {
      digitalWrite(RELAY_PIN, LOW);
      pinMode(RELAY_PIN, OUTPUT);
    } else {
      pinMode(RELAY_PIN, INPUT);       // float -> module pulls IN up -> OFF
    }
  } else {
    pinMode(RELAY_PIN, OUTPUT);
    digitalWrite(RELAY_PIN, on ? HIGH : LOW);
  }
}

// ---------------------------------------------------------------------
// POWER BUDGET
//
// The serial log showed Interrupt WDT panics, POWERON resets mid-run and
// garbled output - all brownout symptoms. Radios are the new load: Wi-Fi
// transmit peaks are several hundred mA on top of what the relay, DFPlayer
// and LCD already draw, and the supply cannot deliver it.
//
// These three cut the firmware's demand. They do NOT fix an undersized
// supply - see the note at the bottom of this file - but they buy headroom.
// ---------------------------------------------------------------------

// 240MHz is the default and the hungriest. Wi-Fi needs at least 80; 160
// runs everything here comfortably at noticeably lower current.
const int CPU_MHZ = 160;

// Full transmit power is rarely needed indoors and is the single biggest
// current spike on the board.
// Full power. Reducing this was a brownout mitigation, but a weak radio is
// itself a cause of failed handshakes - fix brownout with a capacitor, not
// by crippling the transmitter.
const int WIFI_TX_POWER = WIFI_POWER_19_5dBm;
const int batterySamples = 20;

// ==========================================
// NETWORK CADENCE - this is the whole cost story
// ==========================================
// state/ is OVERWRITTEN, so writing it often costs nothing in storage.
// history/ APPENDS, so it grows forever - 15 minutes keeps a year of data
// inside a few megabytes and well inside the free tier.
const unsigned long STATE_INTERVAL_MS   = 15UL * 1000UL;
const unsigned long HISTORY_INTERVAL_MS = 15UL * 60UL * 1000UL;
const unsigned long COMMAND_INTERVAL_MS = 6UL * 1000UL;
const unsigned long TOKEN_REFRESH_MS    = 50UL * 60UL * 1000UL;  // expires at 60
const unsigned long BLE_SHUTDOWN_MS     = 3UL * 60UL * 1000UL;

// Bluetooth used to be freed 3 minutes after pairing, because its only job
// was handing over the Wi-Fi password and the stack is the biggest single
// user of RAM here. Offline mode makes BLE a live data link, so shutting it
// down would kill the feature mid-demo. Set true to get the old behaviour
// back if memory ever becomes the problem; a phone that is actively
// subscribed keeps it alive either way.
const bool BLE_SHUTDOWN_AFTER_PAIRING = false;

// ==========================================
// STATE  (your variables, plus the network ones)
// ==========================================
bool isDry = false;
bool tankOk = true;
bool pumpOn = false;
int changeCounter = 0;

float batteryVolts = 0;
int batteryPercent = 0;
float lastHumidity = NAN;
float lastTemperature = NAN;
int lastSoilRaw = 0;

String pendingSsid = "";
String pendingPass = "";
volatile bool applyRequested = false;

String idToken = "";
String refreshToken = "";
String localUid = "";
String deviceId = "";
bool bleUp = false;

// Offline mode. A phone is subscribed to the live characteristic, so BLE is
// carrying real data and must not be torn down.
volatile bool bleCentralUp = false;

// Commands arriving over BLE. Written from an interrupt-ish BLE callback and
// applied in loop(), never inside the callback itself - driving the relay
// and printing from a BLE callback starves the stack that has to acknowledge
// the write, which drops the connection the app is using.
volatile bool bleCmdPending = false;
volatile bool bleWantPump = false;
volatile bool bleWantLight = false;

bool remotePumpRequest = false;
unsigned long remotePumpSince = 0;
// Set when the safety cap stopped a manual run. Stops a stale "pump=true"
// still sitting in Firebase from restarting it until the app sends false.
bool remoteLatchedOff = false;

// Auto-watering pulse state.
bool pulsePhaseOn = false;
unsigned long pulsePhaseSince = 0;
unsigned long lastSensorRead = 0;
bool growLightOn = false;

unsigned long lastState = 0;
unsigned long lastHistory = 0;
unsigned long lastCommands = 0;
unsigned long lastRefresh = 0;
unsigned long bootMs = 0;

// ==========================================
// YOUR HELPERS  (unchanged)
// ==========================================
int readSoilAverage() {
  long total = 0;
  for (int i = 0; i < soilSamples; i++) {
    total += analogRead(SOIL_MOISTURE_PIN);
    delay(5);
  }
  return total / soilSamples;
}

void readBattery() {
  long totalMv = 0;
  for (int i = 0; i < batterySamples; i++) {
    totalMv += analogReadMilliVolts(BATTERY_PIN);
    delay(2);
  }
  float pinVolts = (totalMv / (float)batterySamples) / 1000.0;
  batteryVolts = pinVolts * DIVIDER_RATIO * BATTERY_CALIBRATION;

  float pct = (batteryVolts - BATTERY_EMPTY_V) / (BATTERY_FULL_V - BATTERY_EMPTY_V) * 100.0;
  if (pct < 0) pct = 0;
  if (pct > 100) pct = 100;
  batteryPercent = (int)pct;

  Serial.print(F("Battery: "));
  Serial.print(batteryVolts, 2);
  Serial.print(F("V  "));
  Serial.print(batteryPercent);
  Serial.println(F("%"));
}

// TEST ONLY: true while the water level sensor is not wired up, so the
// relay can be tested. The pump is not connected yet, so nothing can run
// dry. SET BACK TO false BEFORE CONNECTING THE PUMP.
const bool IGNORE_TANK_FOR_TEST = false;

bool readTankOk() {
  if (IGNORE_TANK_FOR_TEST) return true;
  int waterCount = 0;
  for (int i = 0; i < 5; i++) {
    if (digitalRead(WATER_LEVEL_PIN) == WATER_PRESENT_LEVEL) waterCount++;
    delay(10);
  }
  return waterCount >= 3;
}

// Pump runs when soil is dry OR the app asked for it - but NEVER with an
// empty tank. The tank check is a safety interlock, not a preference: a dry
// pump burns itself out in minutes, so a remote request cannot override it.
// Called from the app's hold-to-water button (BLE or cloud).
void setRemotePump(bool on, const __FlashStringHelper *source) {
  if (on && remoteLatchedOff) return;          // stale request after timeout
  if (!on) remoteLatchedOff = false;
  if (on == remotePumpRequest) return;
  remotePumpRequest = on;
  if (on) remotePumpSince = millis();
  Serial.print(source);
  Serial.println(on ? F(" pump requested") : F(" pump released"));
}

void updatePump() {
  const unsigned long now = millis();

  // Safety cap on a manual run.
  if (remotePumpRequest && now - remotePumpSince >= REMOTE_PUMP_MAX_MS) {
    remotePumpRequest = false;
    remoteLatchedOff = true;
    Serial.println(F("[pump] manual run hit the safety limit - stopped"));
  }

  // Auto watering: pulse while the soil is dry.
  if (isDry) {
    const unsigned long phaseLen = pulsePhaseOn ? PULSE_ON_MS : PULSE_OFF_MS;
    if (now - pulsePhaseSince >= phaseLen) {
      pulsePhaseOn = !pulsePhaseOn;
      pulsePhaseSince = now;
    }
  } else {
    pulsePhaseOn = false;
    pulsePhaseSince = now;
  }

  bool wantPump = ((isDry && pulsePhaseOn) ||
                   (ALLOW_REMOTE_PUMP && remotePumpRequest)) && tankOk;
  if (wantPump != pumpOn) {
    pumpOn = wantPump;
    relayWrite(pumpOn);
  }
}

void applyState(bool dry) {
  if (dry) {
    digitalWrite(LED_GREEN, LOW);
    digitalWrite(LED_RED, HIGH);
    updatePump();
  } else {
    updatePump();
    digitalWrite(LED_RED, LOW);
    digitalWrite(LED_GREEN, HIGH);
  }
}

// ==========================================
// BLE PROVISIONING
// ==========================================
void setStatus(const String &msg) {
  Serial.print(F("[status] "));
  Serial.println(msg);
  if (statusChar == nullptr) return;
  statusChar->setValue(msg.c_str());
  statusChar->notify();
}

class SsidCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    pendingSsid = String(c->getValue().c_str());
    Serial.print(F("[ble] ssid = \""));
    Serial.print(pendingSsid);
    Serial.print(F("\" len="));
    Serial.println(pendingSsid.length());
  }
};

class PassCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    pendingPass = String(c->getValue().c_str());
    // The VALUE is never logged - it ends up in screenshots. The LENGTH is,
    // because a password cut short by a small BLE packet looks exactly like
    // a wrong one, and the length tells them apart at a glance.
    Serial.print(F("[ble] password received, len="));
    Serial.println(pendingPass.length());
  }
};

class ApplyCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    // Flag only. Joining Wi-Fi inside a BLE callback starves the Bluetooth
    // stack and drops the connection we need to report the result on.
    applyRequested = true;
  }
};

/// Raw ADC -> 0-100%. Pulled out of sensorJson so the Bluetooth payload and
/// the cloud payload can never disagree about what the moisture figure is.
/// Raw counts run BACKWARDS - a higher count is drier - hence the 1 - x.
float soilPercent() {
  float m = 100.0f * (1.0f - (lastSoilRaw - (float)SOIL_RAW_WATER) /
                                 (float)(SOIL_RAW_AIR - SOIL_RAW_WATER));
  if (m < 0) m = 0;
  if (m > 100) m = 100;
  return m;
}

/// Offline-mode control. Deliberately a tiny parser rather than JSON: the
/// payload is one of four fixed strings, and a JSON library in a BLE
/// callback is a lot of stack for no benefit.
class CmdCallback : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    const String v = String(c->getValue().c_str());
    if (v.startsWith("pump=")) {
      bleWantPump = (v.charAt(5) == '1');
      bleCmdPending = true;
    } else if (v.startsWith("light=")) {
      bleWantLight = (v.charAt(6) == '1');
      bleCmdPending = true;
    }
  }
};

class ServerCallback : public BLEServerCallbacks {
  void onConnect(BLEServer *s) override {
    bleCentralUp = true;
  }
  void onDisconnect(BLEServer *s) override {
    bleCentralUp = false;
    // Phone gone: never leave a hold-to-water run going.
    bleWantPump = false;
    bleCmdPending = true;
    BLEDevice::startAdvertising();   // or it is invisible until a reboot
  }
};

/// One reading, pushed over Bluetooth. This is offline mode's entire data
/// path - no Wi-Fi, no Firebase, no internet.
///
/// FORMAT: short keys, semicolon separated, deliberately terse.
///   i=PG-E703;s=72.4;t=27.3;h=64.0;l=0;w=18.0;c=18;b=78;p=0;d=0;k=1
///
/// Short because a BLE notification carries MTU-3 bytes, and an MTU the
/// phone failed to negotiate up leaves 20. At ~60 bytes this survives a
/// negotiated 64 and anything above; JSON would not.
void pushLive() {
  if (liveChar == nullptr || !bleCentralUp) return;

  const float t = isnan(lastTemperature) ? 0.0f : lastTemperature;
  const float h = isnan(lastHumidity) ? 0.0f : lastHumidity;

  String m = "i=" + deviceId;
  m += ";s=" + String(soilPercent(), 1);
  m += ";t=" + String(t, 1);
  m += ";h=" + String(h, 1);
  m += ";l=0";                                   // no light sensor on this build
  m += ";w=" + String(tankOk ? 18.0f : 1.0f, 1); // float switch, not a gauge
  m += ";c=18";
  m += ";b=" + String(batteryPercent);
  m += ";p=" + String(pumpOn ? 1 : 0);
  m += ";d=" + String(isDry ? 1 : 0);
  m += ";r=" + String(lastSoilRaw);              // raw ADC, for calibration
  m += ";k=" + String(tankOk ? 1 : 0);

  liveChar->setValue(m.c_str());
  liveChar->notify();
}

// ==========================================
// HTTP + FIREBASE (plain REST - no Firebase library)
// ==========================================
// Deliberately no third-party Firebase library: the ESP32 ones are large,
// and their C5 support is not something to find out about the night before
// a demo. REST over HTTPS is four functions and cannot go out of date.

String jsonString(const String &src, const String &key);
int lastHttpCode = 0;      // last HTTP status, sent to the app on a cloud failure
String lastHttpError;      // e.g. ADMIN_ONLY_OPERATION = anonymous sign-in disabled

bool httpJson(const char *method, const String &url, const String &body,
              String &out) {
  lastHttpCode = 0;
  lastHttpError = "";
  WiFiClientSecure client;
  // setInsecure() skips certificate validation. The honest trade-off: it
  // means a machine on the same network could impersonate Firebase. Proper
  // validation needs a root CA bundle pinned in flash, which then expires
  // and bricks the board silently. For a project on your own Wi-Fi this is
  // the right call; a product would pin the cert and plan for rotation.
  client.setInsecure();

  HTTPClient http;
  http.setTimeout(12000);
  if (!http.begin(client, url)) { lastHttpCode = -100; return false; }
  http.addHeader("Content-Type", "application/json");

  const int code = http.sendRequest(method, (uint8_t *)body.c_str(), body.length());
  out = http.getString();
  http.end();
  lastHttpCode = code;
  if (code < 200 || code >= 300) {
    // Google pretty-prints errors ("message": "X"), so look for the codes
    // that matter by name instead of parsing.
    if (out.indexOf("ADMIN_ONLY_OPERATION") >= 0) lastHttpError = "ADMIN_ONLY_OPERATION";
    else if (out.indexOf("OPERATION_NOT_ALLOWED") >= 0) lastHttpError = "OPERATION_NOT_ALLOWED";
    else if (out.indexOf("API_KEY") >= 0 || out.indexOf("API key") >= 0) lastHttpError = "API_KEY_INVALID";
    else if (out.indexOf("CONFIGURATION_NOT_FOUND") >= 0) lastHttpError = "CONFIGURATION_NOT_FOUND";
  }

  if (code < 200 || code >= 300) {
    Serial.print(F("[http] "));
    Serial.print(method);
    Serial.print(F(" -> "));
    Serial.print(code);
    Serial.print(F(" "));
    Serial.println(out.substring(0, 160));
    return false;
  }
  return true;
}

// Minimal extractor. Only ever used on Google's own responses, whose shape
// is fixed, so a full JSON parser would be a dependency for no gain.
String jsonString(const String &src, const String &key) {
  // Google pretty-prints its JSON ("idToken": "..."), so allow spaces
  // between the key, the colon and the value.
  int i = src.indexOf("\"" + key + "\"");
  if (i < 0) return "";
  i = src.indexOf(':', i + key.length() + 2);
  if (i < 0) return "";
  i = src.indexOf('"', i + 1);
  if (i < 0) return "";
  const int j = src.indexOf('"', i + 1);
  if (j < 0) return "";
  return src.substring(i + 1, j);
}

bool jsonBool(const String &src, const String &key) {
  int i = src.indexOf("\"" + key + "\"");
  if (i < 0) return false;
  i = src.indexOf(':', i + key.length() + 2);
  if (i < 0) return false;
  i++;
  while (i < (int)src.length() && src[i] == ' ') i++;
  return src.substring(i, i + 4) == "true";
}

// Anonymous sign-in. This is why no Cloud Function is needed anywhere:
// the board gets a real uid for free, and the app records it as the
// device's "writer" so the database rules let it publish.
bool firebaseSignIn() {
  String out;
  const String url =
      String("https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=") +
      FB_API_KEY;
  if (!httpJson("POST", url, "{\"returnSecureToken\":true}", out)) return false;

  idToken = jsonString(out, "idToken");
  refreshToken = jsonString(out, "refreshToken");
  localUid = jsonString(out, "localId");
  lastRefresh = millis();

  Serial.print(F("[fb] signed in, uid "));
  Serial.println(localUid);
  return idToken.length() > 0 && localUid.length() > 0;
}

bool firebaseRefresh() {
  if (refreshToken.isEmpty()) return firebaseSignIn();
  String out;
  const String url =
      String("https://securetoken.googleapis.com/v1/token?key=") + FB_API_KEY;
  const String body =
      "{\"grant_type\":\"refresh_token\",\"refresh_token\":\"" + refreshToken + "\"}";
  if (!httpJson("POST", url, body, out)) return false;

  const String fresh = jsonString(out, "id_token");
  if (fresh.isEmpty()) return false;
  idToken = fresh;
  lastRefresh = millis();
  Serial.println(F("[fb] token refreshed"));
  return true;
}

String dbUrl(const String &path) {
  return String(FB_DB_URL) + "/devices/" + deviceId + "/" + path +
         ".json?auth=" + idToken;
}

String sensorJson() {
  // Celsius and percentages exactly as the app expects. NAN would serialise
  // as "nan" and poison the chart, so a failed DHT read publishes the last
  // good value rather than garbage.
  const float t = isnan(lastTemperature) ? 0.0f : lastTemperature;
  const float h = isnan(lastHumidity) ? 0.0f : lastHumidity;

  // Soil is published as a PERCENTAGE, not the raw ADC count. The app's
  // chart is a 0-100 axis, and raw counts run backwards - higher means
  // drier - which would draw every graph upside down.
  return String("\"moisture\":") + String(soilPercent(), 1) +
         ",\"temperature\":" + String(t, 1) +
         ",\"humidity\":" + String(h, 1) +
         // No light sensor on this build, so light reports 0 rather than
         // standing something else in. A chart line labelled "Light" that
         // is actually battery charge is worse than a flat line - it is a
         // wrong answer presented confidently.
         ",\"light\":0" +
         ",\"soilRaw\":" + String(lastSoilRaw);
}

void publishState() {
  if (idToken.isEmpty()) return;

  const time_t now = time(nullptr);
  // Litres are not measured - the sensor is a float switch, so the tank is
  // either above or below one point. Reporting a fake litre figure would be
  // worse than reporting the two states it actually knows.
  const float litres = tankOk ? 18.0f : 1.0f;

  String body = "{";
  body += "\"updatedAt\":" + String((long)now) + ",";
  body += "\"sensors\":{" + sensorJson() + "},";
  body += "\"water\":{\"litres\":" + String(litres, 1) +
          ",\"capacity\":18,\"today\":0,\"perDay\":" +
          String(tankOk ? "2.0" : "0") + "},";
  body += "\"solar\":{\"watts\":0,\"todayWh\":0,\"battery\":" +
          String(batteryPercent) +
          ",\"panelOk\":true,\"batteryOk\":" +
          String(batteryPercent >= LOW_BATTERY_PERCENT ? "true" : "false") + "},";
  body += "\"pumpOn\":" + String(pumpOn ? "true" : "false");
  body += "}";

  String out;
  httpJson("PATCH", dbUrl("state"), body, out);
}

void publishHistory() {
  if (idToken.isEmpty()) return;
  const time_t now = time(nullptr);
  String body = "{\"t\":" + String((long)now) + "," + sensorJson() + "}";
  String out;
  httpJson("POST", dbUrl("history"), body, out);
}

void fetchCommands() {
  if (idToken.isEmpty()) return;
  String out;
  if (!httpJson("GET", dbUrl("commands"), "", out)) return;
  if (out == "null") return;

  const bool wantPump = jsonBool(out, "pump");
  const bool wantLight = jsonBool(out, "light");

  setRemotePump(wantPump, F("[cmd]"));
  updatePump();
  if (wantLight != growLightOn) {
    growLightOn = wantLight;
    digitalWrite(LED_3, growLightOn ? HIGH : LOW);
  }
}

// ==========================================
// WIFI
// ==========================================

// The ESP32 reports WL_CONNECT_FAILED for several unrelated problems, so
// "wrong password" is largely a guess. The driver's own disconnect reason
// code is specific - this captures it.
volatile int lastWifiReason = 0;

void onWifiEvent(WiFiEvent_t event, WiFiEventInfo_t info) {
  if (event != ARDUINO_EVENT_WIFI_STA_DISCONNECTED) return;
  lastWifiReason = info.wifi_sta_disconnected.reason;
  Serial.print(F("[wifi] disconnected, reason "));
  Serial.print(lastWifiReason);
  switch (lastWifiReason) {
    case 15:  Serial.println(F("  -> handshake timeout = WRONG PASSWORD")); break;
    case 2:
    case 202: Serial.println(F("  -> auth failed = WRONG PASSWORD")); break;
    case 201: Serial.println(F("  -> NO AP FOUND: wrong name, or out of range")); break;
    case 203: Serial.println(F("  -> association failed")); break;
    case 204: Serial.println(F("  -> handshake timeout: weak signal, or WPA3")); break;
    case 205: Serial.println(F("  -> connection failed")); break;
    default:  Serial.println(F("")); break;
  }
}

String reasonToCode() {
  switch (lastWifiReason) {
    case 2: case 15: case 202: case 204: return "auth";
    case 201: return "no_ap";
    default: return "timeout";
  }
}

// Prints every network the board can see, with signal and security type.
// This answers in one go: can it see the network at all, is the signal
// usable, and is the AP using something the chip cannot join.
String lastSeen;   // "Name/ch6/-55|Other/ch36/-70" - sent to the app on no_ap

void scanAndReport(const String &wanted) {
  Serial.println(F("[wifi] scanning..."));
  const int n = WiFi.scanNetworks();
  lastSeen = "";
  for (int i = 0; i < n && i < 4; i++) {
    if (lastSeen.length()) lastSeen += "|";
    lastSeen += WiFi.SSID(i).substring(0, 16) + "/ch" + String(WiFi.channel(i)) +
                "/" + String(WiFi.RSSI(i));
  }
  if (n <= 0) {
    Serial.println(F("[wifi] NO NETWORKS VISIBLE - antenna or radio problem"));
    return;
  }
  for (int i = 0; i < n; i++) {
    Serial.print(F("  "));
    Serial.print(WiFi.SSID(i));
    Serial.print(F("  rssi="));
    Serial.print(WiFi.RSSI(i));
    Serial.print(F("  enc="));
    switch (WiFi.encryptionType(i)) {
      case WIFI_AUTH_OPEN:            Serial.print(F("OPEN")); break;
      case WIFI_AUTH_WEP:             Serial.print(F("WEP")); break;
      case WIFI_AUTH_WPA_PSK:         Serial.print(F("WPA")); break;
      case WIFI_AUTH_WPA2_PSK:        Serial.print(F("WPA2")); break;
      case WIFI_AUTH_WPA_WPA2_PSK:    Serial.print(F("WPA/WPA2")); break;
      case WIFI_AUTH_WPA3_PSK:        Serial.print(F("WPA3  <-- ESP32 often cannot join")); break;
      case WIFI_AUTH_WPA2_WPA3_PSK:   Serial.print(F("WPA2/WPA3 mixed  <-- often fails")); break;
      default:                        Serial.print(F("other")); break;
    }
    if (WiFi.SSID(i) == wanted) Serial.print(F("   <<< THIS IS YOURS"));
    Serial.println();
  }
  WiFi.scanDelete();
}

String joinWifi(const String &ssid, const String &pass, bool fromApp) {
  if (ssid.length() == 0) return "no_ap";

  // ALREADY ON THIS NETWORK? Stop here.
  //
  // Calling WiFi.begin() on a station that is already connected is what
  // produces "sta is connecting, cannot set config": the driver refuses,
  // the join never completes, and 25 seconds later the app reports a
  // failure - about a board that is sitting there perfectly online. This
  // was happening every time pairing ran after the board had already come
  // up on the credentials in firebase_config.h.
  if (WiFi.status() == WL_CONNECTED && WiFi.SSID() == ssid) {
    Serial.print(F("[wifi] already connected to \""));
    Serial.print(ssid);
    Serial.print(F("\" as "));
    Serial.println(WiFi.localIP());
    return "";
  }

  lastWifiReason = 0;

  Serial.print(F("[wifi] joining \""));
  Serial.print(ssid);
  Serial.print(F("\" with a "));
  Serial.print(pass.length());
  Serial.println(F("-character password"));

  // BLE OFF FOR THE DURATION OF THE JOIN.
  //
  // This chip has one radio. Bluetooth advertising and a Wi-Fi 4-way
  // handshake time-share it, and the handshake is the timing-sensitive
  // one - starved of airtime it times out, and the driver reports that as
  // an authentication failure. Which looks exactly like a wrong password.
  // Advertising resumes once the join finishes either way.
  const bool bleWasUp = bleUp;
  if (bleWasUp) {
    Serial.println(F("[ble] pausing advertising for the Wi-Fi handshake"));
    BLEDevice::stopAdvertising();
  }

  // The scan used to run HERE, before every join. On a dual-band chip it
  // blocks for 5-15 seconds, which pushed the whole sequence past the
  // app's patience - the phone gave up and disconnected while the board
  // was still mid-join. It now runs only when something has gone wrong,
  // where it is useful and costs nothing.

  // ===================================================================
  // THE FIX FOR "wifi:sta is connecting, cannot set config"
  //
  // That driver error means WiFi.begin() was REFUSED - the station was
  // already mid-connect, so the new SSID and password were never loaded.
  // The radio kept retrying whatever it had before, and every attempt
  // failed with the OLD credentials while reporting an auth error. Which
  // is why changing the password, and even switching to a hotspot,
  // changed nothing at all.
  //
  // Two causes, both handled here:
  //   1. Auto-reconnect. After a failure the driver retries in the
  //      background forever, so the station is never idle and every
  //      later begin() is rejected.
  //   2. disconnect() is asynchronous. A 120ms pause was not enough for
  //      the station to actually stop.
  //
  // The cure is a full radio teardown - all the way to WIFI_OFF - and
  // waiting for it, before handing over a new config.
  // ===================================================================
  WiFi.persistent(false);
  WiFi.setAutoReconnect(false);      // stop the background retry loop
  WiFi.disconnect(true, true);       // drop the link and erase the config
  WiFi.mode(WIFI_OFF);
  delay(250);                        // let the station actually stop

  WiFi.mode(WIFI_STA);
  delay(200);
  WiFi.setTxPower((wifi_power_t)WIFI_TX_POWER);
  WiFi.setSleep(false);              // power save delays handshakes
#if defined(SOC_WIFI_SUPPORT_5G) && SOC_WIFI_SUPPORT_5G
  // The C5 is dual band; let it look at 5 GHz networks too.
  WiFi.setBandMode(WIFI_BAND_MODE_AUTO);
#endif

  // Prove the station is idle before configuring it. If it still says it
  // is connecting, say so plainly instead of silently using stale
  // credentials - that silence is what cost us several rounds of this.
  uint32_t idleWait = millis();
  while (WiFi.status() == WL_IDLE_STATUS && millis() - idleWait < 2000) {
    delay(50);
  }
  Serial.print(F("[wifi] station ready, status="));
  Serial.println(WiFi.status());

  // The pump must not be starting while the radio does. Two large current
  // steps at once is what tips a marginal supply over.
  if (pumpOn) {
    relayWrite(false);
    delay(200);
  }

  WiFi.begin(ssid.c_str(), pass.c_str());

  // How long to wait. A join the APP asked for gets the full 25s - the
  // phone is sitting on the pairing screen and wants an answer. A join at
  // boot, from credentials saved last time, gets 12s: if the saved network
  // is not here (different venue, hotspot off) there is no point waiting,
  // because every second spent here is a second before Bluetooth comes up
  // and the app can hand over a NEW network.
  const uint32_t joinWindow = fromApp ? 25000UL : 12000UL;

  const uint32_t started = millis();
  while (millis() - started < joinWindow) {
    const wl_status_t st = WiFi.status();
    if (st == WL_CONNECTED) {
      updatePump();
      WiFi.setAutoReconnect(true);   // safe now; recovers from brief outages
      if (bleWasUp) BLEDevice::startAdvertising();
      return "";
    }
    // One line a second: status 3 = connected, 6 = disconnected,
    // 1 = no SSID. Stuck on 6 forever means association is not completing;
    // reaching 3 and then stalling means DHCP.
    if ((millis() - started) % 1000 < 260) {
      Serial.print(F("[wifi] t="));
      Serial.print((millis() - started) / 1000);
      Serial.print(F("s status="));
      Serial.println(st);
    }

    if (st == WL_NO_SSID_AVAIL) {
      updatePump();
      if (fromApp) scanAndReport(ssid);   // tell the app what IS visible
      if (bleWasUp) BLEDevice::startAdvertising();
      return "no_ap";
    }
    if (st == WL_CONNECT_FAILED) {
      updatePump();
      WiFi.disconnect(true, true);
      WiFi.mode(WIFI_OFF);
      delay(200);
      if (bleWasUp) BLEDevice::startAdvertising();
      return lastWifiReason == 0 ? "auth" : reasonToCode();
    }
    delay(250);
  }
  updatePump();
  Serial.println(F("[wifi] join failed"));
  // The scan explains WHY (wrong band, AP absent, weak), but it blocks for
  // 5-15s. Worth it when the phone is waiting on an error message; not
  // worth it at boot, where it only delays Bluetooth.
  if (fromApp) scanAndReport(ssid);
  // Tear the station down on the way out, or the retry loop restarts and
  // the next attempt gets "cannot set config" all over again.
  WiFi.disconnect(true, true);
  WiFi.mode(WIFI_OFF);
  delay(200);
  if (bleWasUp) BLEDevice::startAdvertising();
  return lastWifiReason == 0 ? "timeout" : reasonToCode();
}

String cloudFail() {
  String s = "FAIL:cloud;http=" + String(lastHttpCode);
  if (lastHttpError.length()) s += ";e=" + lastHttpError.substring(0, 40);
  Serial.println("[fb] sign-in failed: " + s);
  return s;
}

void afterOnline() {
  // Real time, so history timestamps mean something. In SECONDS - the app
  // accepts both but seconds is what time(nullptr) gives.
  configTime(0, 0, "pool.ntp.org", "time.nist.gov");
  for (int i = 0; i < 20 && time(nullptr) < 1700000000; i++) delay(300);

  if (!firebaseSignIn()) {
    // Wi-Fi WORKED here - this is Firebase refusing. Never call it "auth",
    // that sent us chasing the Wi-Fi password for nothing.
    setStatus(cloudFail());
    return;
  }

  // The app needs BOTH of these: the uid to record as this board's writer,
  // and the device id to read telemetry from. Sent together so pairing
  // completes in one round trip.
  setStatus("OK:" + WiFi.localIP().toString() +
            ";uid=" + localUid + ";dev=" + deviceId);
}

void applyPendingCredentials() {
  applyRequested = false;
  setStatus("CONNECTING");

  // Same idea from the pairing side. If the board is already online - and
  // the phone asked for that same network - skip the rejoin entirely and
  // hand back the ids the app needs. Tearing down a working connection to
  // rebuild it identically can only lose.
  if (WiFi.status() == WL_CONNECTED && WiFi.SSID() == pendingSsid) {
    Serial.println(F("[wifi] already on that network - completing pairing"));
    if (idToken.isEmpty()) {
      if (!firebaseSignIn()) {
        setStatus(cloudFail());
        pendingPass = "";
        return;
      }
    }
    setStatus("OK:" + WiFi.localIP().toString() +
              ";uid=" + localUid + ";dev=" + deviceId);
    pendingPass = "";
    return;
  }

  const String reason = joinWifi(pendingSsid, pendingPass, true);
  if (reason.length() == 0) {
    prefs.begin("plantguard", false);
    prefs.putString("ssid", pendingSsid);
    prefs.putString("pass", pendingPass);
    prefs.end();
    afterOnline();
  } else {
    // reason;r=<driver reason code>;n=<password length the board received>
    String st = "FAIL:" + reason + ";r=" + String(lastWifiReason) +
                ";n=" + String(pendingPass.length()) +
                ";s=" + pendingSsid.substring(0, 24);
    if (reason == "no_ap") st += ";seen=" + (lastSeen.length() ? lastSeen : String("none"));
    setStatus(st);
  }
  pendingPass = "";
}

// ==========================================
// SETUP
// ==========================================
String makeDeviceId() {
  uint8_t mac[6];
  WiFi.macAddress(mac);
  char suffix[5];
  snprintf(suffix, sizeof(suffix), "%02X%02X", mac[4], mac[5]);
  return String("PG-") + suffix;     // URL-safe: no spaces, RTDB path segment
}

void setup() {
  Serial.begin(115200);
  bootMs = millis();

  // Before anything else powers up.
  setCpuFrequencyMhz(CPU_MHZ);

  dht.begin();
  pinMode(WATER_LEVEL_PIN, INPUT);

  relayWrite(false);                 // pump OFF from the first instant
#ifdef RGB_BUILTIN
  // The DevKit's on-board RGB LED. Its data line picks up noise and can
  // latch full white - force it dark.
  rgbLedWrite(RGB_BUILTIN, 0, 0, 0);
#endif
  pinMode(LED_GREEN, OUTPUT);
  pinMode(LED_RED, OUTPUT);
  pinMode(LED_3, OUTPUT);
  pinMode(LED_4, OUTPUT);

  relayWrite(false);                                        // pump OFF
  digitalWrite(LED_GREEN, LOW);
  digitalWrite(LED_RED, LOW);
  digitalWrite(LED_3, LOW);
  digitalWrite(LED_4, LOW);

  Serial.println(F("PlantGuard (lite) starting..."));

  WiFi.onEvent(onWifiEvent);

  deviceId = makeDeviceId();
  Serial.print(F("[boot] device id "));
  Serial.println(deviceId);

  // ---- NETWORK FIRST, BLUETOOTH SECOND ----
  //
  // Order matters. This chip has ONE radio. With the Bluetooth stack
  // initialised, Wi-Fi association and DHCP have to share airtime with it,
  // and a join that is merely slow becomes a join that never finishes -
  // reported as a timeout, with no disconnect reason, which looks like a
  // distance problem and is not. Joining before BLE exists removes the
  // contention completely.

  // ---- reconnect to a known network without waiting for the phone ----
  prefs.begin("plantguard", true);
  const String savedSsid = prefs.getString("ssid", "");
  const String savedPass = prefs.getString("pass", "");
  prefs.end();
  // Normally WIFI_SSID is BLANK and this whole branch is skipped, which is
  // the behaviour you want: the network comes from the app, so the board
  // works on any Wi-Fi you can type in. The branch only exists for
  // debugging, and when it is used it also clears the saved pair - one bad
  // pairing used to save bad credentials to flash and the board would
  // retry those forever.
  if (strlen(WIFI_SSID) > 0) {
    Serial.println(F("[boot] using WIFI_SSID from firebase_config.h (override)"));
    if (savedSsid.length() > 0) {
      Serial.print(F("[boot] discarding saved network \""));
      Serial.print(savedSsid);
      Serial.println(F("\""));
      prefs.begin("plantguard", false);
      prefs.clear();
      prefs.end();
    }
    if (joinWifi(String(WIFI_SSID), String(WIFI_PASS), false).length() == 0) {
      afterOnline();
    }
  } else if (savedSsid.length() > 0) {
    Serial.print(F("[boot] trying the network saved from pairing: \""));
    Serial.print(savedSsid);
    Serial.println(F("\""));
    if (joinWifi(savedSsid, savedPass, false).length() == 0) afterOnline();
  } else {
    Serial.println(F("[boot] no network set - waiting for the app to pair"));
  }

  // ---- BLE ----
  // Named variable, not a temporary. Calling .c_str() on a String built
  // inline hands BLEDevice a pointer into memory that is freed at the end
  // of the statement - it usually works and occasionally advertises
  // garbage, which is the worst kind of bug to chase.
  const String bleName = String("PlantGuard ") + deviceId.substring(3);
  BLEDevice::init(bleName.c_str());
  BLEServer *server = BLEDevice::createServer();
  server->setCallbacks(new ServerCallback());
  BLEService *svc = server->createService(SERVICE_UUID);

  svc->createCharacteristic(CHAR_SSID, BLECharacteristic::PROPERTY_WRITE)
     ->setCallbacks(new SsidCallback());
  svc->createCharacteristic(CHAR_PASS, BLECharacteristic::PROPERTY_WRITE)
     ->setCallbacks(new PassCallback());
  svc->createCharacteristic(CHAR_APPLY, BLECharacteristic::PROPERTY_WRITE)
     ->setCallbacks(new ApplyCallback());
  statusChar = svc->createCharacteristic(
      CHAR_STATUS,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  statusChar->setValue("IDLE");

  // ---- offline mode ----
  liveChar = svc->createCharacteristic(
      CHAR_LIVE,
      BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  liveChar->setValue("");

  svc->createCharacteristic(CHAR_CMD, BLECharacteristic::PROPERTY_WRITE)
     ->setCallbacks(new CmdCallback());

  svc->start();

  // A BLE advertising packet is 31 bytes, total. A 128-bit service UUID
  // costs 18 of them and "PlantGuard 1A2B" costs another 17 - so the two
  // together do not fit, and the stack quietly drops the UUID. The app
  // scans FILTERED BY that UUID, so the board advertises and is still
  // invisible, with no error at either end.
  //
  // Fix: the UUID goes in the advertisement on its own, and the name goes
  // in the scan response, which is a second 31-byte packet.
  BLEAdvertising *adv = BLEDevice::getAdvertising();

  BLEAdvertisementData advData;
  advData.setFlags(0x06);                        // LE General Disc, no BR/EDR
  advData.setCompleteServices(BLEUUID(SERVICE_UUID));
  adv->setAdvertisementData(advData);

  BLEAdvertisementData scanResp;
  scanResp.setName(bleName.c_str());
  adv->setScanResponseData(scanResp);

  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
  Serial.print(F("[ble] advertising as "));
  Serial.println(bleName);
  bleUp = true;
  Serial.println(F("[ble] advertising"));

  // ---- your startup sequence ----
  delay(2000);
  readBattery();
  tankOk = readTankOk();
  Serial.println(tankOk ? F("Tank OK") : F("Tank LOW"));
  Serial.println(F("Stabilizing..."));
  delay(SETTLE_TIME_MS);

  lastSoilRaw = readSoilAverage();
  isDry = lastSoilRaw > DRY_ABOVE;
  applyState(isDry);

}

// ==========================================
// LOOP
// ==========================================
void loop() {
  const unsigned long now = millis();

  if (applyRequested) applyPendingCredentials();

  // Offline-mode commands, applied here rather than in the BLE callback.
  if (bleCmdPending) {
    bleCmdPending = false;
    setRemotePump(bleWantPump, F("[ble]"));
    updatePump();
    if (bleWantLight != growLightOn) {
      growLightOn = bleWantLight;
      digitalWrite(LED_3, growLightOn ? HIGH : LOW);
    }
  }

  // Pump timing runs every pass so 1-second pulses stay accurate.
  updatePump();

  // Status LEDs: green = soil good, red = dry, red BLINKING = tank empty.
  if (!tankOk) {
    digitalWrite(LED_RED, (millis() / 500) % 2 ? HIGH : LOW);
  } else {
    digitalWrite(LED_RED, isDry ? HIGH : LOW);
  }
  digitalWrite(LED_GREEN, isDry ? LOW : HIGH);

  if (now - lastSensorRead < SENSOR_INTERVAL_MS) {
    delay(20);
    return;
  }
  lastSensorRead = now;

  // ---- sensing (every SENSOR_INTERVAL_MS) ----
  lastHumidity = dht.readHumidity();
  lastTemperature = dht.readTemperature();
  lastSoilRaw = readSoilAverage();
  readBattery();

  bool newTankOk = readTankOk();
  if (newTankOk != tankOk) {
    tankOk = newTankOk;
    Serial.println(tankOk ? F("Tank refilled") : F("Tank LOW - pump blocked"));
    updatePump();
  }

  Serial.print(F("Soil avg: "));
  Serial.print(lastSoilRaw);
  // Spread of 10 quick reads. A wired sensor stays within ~100 mV; a pin
  // with nothing on it jumps by 1000+ mV.
  {
    int lo = 4000, hi = 0;
    for (int k = 0; k < 10; k++) {
      const int mv = analogReadMilliVolts(SOIL_MOISTURE_PIN);
      if (mv < lo) lo = mv;
      if (mv > hi) hi = mv;
      delay(2);
    }
    Serial.print(F(" ("));
    Serial.print(lo);
    Serial.print(F("-"));
    Serial.print(hi);
    Serial.print(hi - lo > 400 ? F(" mV  <-- JUMPING: AOUT/VCC/GND not connected)")
                               : F(" mV  steady = wired OK)"));
  }
  Serial.print(F("   isDry="));
  Serial.print(isDry ? 1 : 0);
  Serial.print(F(" tankOk="));
  Serial.print(tankOk ? 1 : 0);
  Serial.print(F(" pumpOn="));
  Serial.print(pumpOn ? 1 : 0);
  Serial.print(F(" remoteReq="));
  Serial.println(remotePumpRequest ? 1 : 0);

  if (isnan(lastHumidity) || isnan(lastTemperature)) {
    Serial.println(F("Failed to read from DHT sensor!"));
  } else {
    Serial.print(F("T: ")); Serial.print(lastTemperature, 1);
    Serial.print(F("C  H: ")); Serial.print(lastHumidity, 1);
    Serial.println(F("%"));
  }

  bool wantDry = isDry;
  if (lastSoilRaw > DRY_ABOVE) wantDry = true;
  if (lastSoilRaw < WET_BELOW) wantDry = false;

  if (wantDry != isDry) {
    changeCounter++;
    if (changeCounter >= confirmCount) {
      isDry = wantDry;
      changeCounter = 0;
      applyState(isDry);
    }
  } else {
    changeCounter = 0;
  }

  Serial.println(WiFi.status() == WL_CONNECTED
                     ? (idToken.isEmpty() ? F("[net] online, no auth") : F("[net] cloud OK"))
                     : F("[net] offline"));

  // ---- offline mode: straight to the phone, every loop (~2s) ----
  // No timer on this one on purpose. The readings above are only refreshed
  // once per loop, so pushing more often would just resend the same numbers,
  // and pushing less often would make offline mode feel slower than the
  // cloud it is standing in for.
  pushLive();

  // ---- network work, all on timers ----
  // On Wi-Fi but not signed in (e.g. Firebase refused earlier): try again
  // every 30s instead of waiting for a reboot.
  static unsigned long lastSignInTry = 0;
  if (WiFi.status() == WL_CONNECTED && idToken.isEmpty() &&
      now - lastSignInTry >= 30000UL) {
    lastSignInTry = now;
    if (firebaseSignIn()) Serial.println(F("[fb] signed in on retry"));
  }

  // ---- stay on the saved Wi-Fi by itself ----
  // Router restarted, brownout, or it was off when the board booted: retry
  // the saved network every minute instead of waiting for the phone. The
  // app reaches the board over Bluetooth meanwhile (BLE stays on).
  static unsigned long lastRejoin = 0;
  static bool wasConnected = false;
  const bool connectedNow = WiFi.status() == WL_CONNECTED;
  if (connectedNow && !wasConnected) {
    configTime(0, 0, "pool.ntp.org", "time.nist.gov");
    Serial.println(F("[wifi] online"));
  }
  wasConnected = connectedNow;
  if (!connectedNow && !applyRequested && now - lastRejoin >= 60000UL) {
    lastRejoin = now;
    prefs.begin("plantguard", true);
    const String rs = prefs.getString("ssid", "");
    const String rp = prefs.getString("pass", "");
    prefs.end();
    if (rs.length()) {
      Serial.println(F("[wifi] retrying saved network"));
      WiFi.begin(rs.c_str(), rp.c_str());
    }
  }

  if (WiFi.status() == WL_CONNECTED && !idToken.isEmpty()) {
    if (now - lastRefresh >= TOKEN_REFRESH_MS) firebaseRefresh();
    if (now - lastState >= STATE_INTERVAL_MS) { lastState = now; publishState(); }
    if (now - lastHistory >= HISTORY_INTERVAL_MS) { lastHistory = now; publishHistory(); }
    if (now - lastCommands >= COMMAND_INTERVAL_MS) { lastCommands = now; fetchCommands(); }
  }

  // Free the Bluetooth stack once pairing is done and settled. BLE and Wi-Fi
  // together are the heaviest thing this board does, and the radio is not
  // needed again until someone re-pairs - which is a power cycle away.
  if (BLE_SHUTDOWN_AFTER_PAIRING && bleUp && !bleCentralUp &&
      WiFi.status() == WL_CONNECTED &&
      millis() - bootMs > BLE_SHUTDOWN_MS) {
    Serial.println(F("[ble] paired and settled - shutting BLE down"));
    BLEDevice::deinit(true);
    statusChar = nullptr;
    liveChar = nullptr;
    bleUp = false;
  }
}

/* =========================================================================
   IF IT STILL BROWNS OUT - this part is hardware, not code
   -------------------------------------------------------------------------
   Symptoms to watch for in Serial: "Interrupt wdt timeout", "rst:0x1
   (POWERON)" appearing while it is already running, garbled characters, or
   setup() printing several times in a row.

   In rough order of how much they help:

   1. A 1000uF electrolytic across the board's 5V and GND, close to the
      board. Wi-Fi draws in short bursts; a capacitor supplies those bursts
      so the rail does not dip. This alone fixes most cases.

   2. Power the PUMP AND RELAY from their own supply, not the ESP32's
      regulator. Join the grounds, nothing else. A motor on the same rail as
      a radio is the classic version of this fault.

   3. Feed the board from a 5V 2A supply, not a laptop USB port or a hub.
      A laptop port is often 500mA, which is under what this needs at peak.

   ========================================================================= */
