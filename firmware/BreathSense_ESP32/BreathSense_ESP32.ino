/*
 * BreathSense — ESP32 firmware (controlled breath test)
 * ---------------------------------------------------------------------------
 * Works with the Flutter app and breathsense_backend.py:
 *
 *   App writes   /test_control  {command:"start", status:"calibrating", test_id, uid}
 *   ESP32        warms up -> waits for a STABLE clean-air baseline -> "ready"
 *                (exhale) -> "reading" (captures the peak) -> uploads
 *                /sensor_readings/latest -> status "processing"
 *   Backend      computes the response, writes the result, sets status "done"
 *   App RESET    /test_control {command:"reset", status:"idle"} stops a test.
 *
 * Two modes (chosen in the app):
 *   live     -> backend on a laptop classifies the test (status "processing")
 *   collect  -> NO backend needed. The ESP32 saves the test, marks it
 *               "Recorded" in the app and finishes the test itself. Used for
 *               hospital data collection.
 *   Every test (both modes) is also saved permanently to /collection/{test_id}
 *   so no data is lost if the laptop/backend is off.
 *
 * Why this version handles drift
 *   MOS sensors (MQ-135, MQ-7, TGS-822) drift with time, temperature and
 *   humidity even after burn-in. So we never use absolute readings. Every test
 *   measures its own clean-air resistance R0 seconds before the breath, waits
 *   until that baseline is actually stable, and reports Rs/R0. Rs/R0 does not
 *   depend on the load resistor and cancels most slow drift.
 *
 * Library: "Firebase Arduino Client Library for ESP8266 and ESP32" (Mobizt)
 * Board:   ESP32 Dev Module
 */

#include <WiFi.h>
#include <time.h>
#include <Firebase_ESP_Client.h>
#include <addons/TokenHelper.h>

// ─── Network / Firebase ─────────────────────────────────────────────────────
// Fill these in before uploading to the ESP32 (2.4 GHz Wi-Fi only).
// The device account is a normal Firebase Authentication e-mail/password user.
#define WIFI_SSID     "YOUR_WIFI_SSID"
#define WIFI_PASSWORD "YOUR_WIFI_PASSWORD"
#define API_KEY       "YOUR_FIREBASE_WEB_API_KEY"
#define DATABASE_URL  "https://YOUR-PROJECT-default-rtdb.firebaseio.com"
#define USER_EMAIL    "YOUR_DEVICE_ACCOUNT_EMAIL"
#define USER_PASSWORD "YOUR_DEVICE_ACCOUNT_PASSWORD"

// ─── Pins (ADC1 only — ADC2 does not work while Wi-Fi is on) ────────────────
// These match the wiring in the current sketch. Check them against the board.
#define TGS822_PIN  34
#define MQ7_PIN     35
#define MQ135_PIN   32

// ─── Electrical setup — CHECK THESE ON THE HARDWARE ─────────────────────────
// VC: voltage across sensor + load resistor (module VCC). Usually 5.0 V.
const float VC_VOLTS = 5.0;
// If the analog output goes through a voltage divider before the ESP32 pin,
// put the ratio here (e.g. 10k over 20k divider -> 1.5). No divider -> 1.0.
// A 5 V module WITHOUT a divider can exceed 3.3 V on the pin: readings clip
// and the ESP32 can be damaged. Add a divider if you do not have one.
const float DIVIDER_RATIO = 1.0;
// Load resistor on each module, in kilo-ohms (only used to log Rs; Rs/R0
// itself does not depend on it). Blue MQ boards are often 1k ("102") or
// 10k ("103") — read the SMD resistor marked RL on each board.
const float RL_MQ135_K  = 10.0;
const float RL_TGS822_K = 10.0;
const float RL_MQ7_K    = 10.0;

// ─── Test timing ────────────────────────────────────────────────────────────
const unsigned long WARMUP_MS          = 180000;  // 3 min heater warm-up after power-on
const unsigned long SAMPLE_EVERY_MS    = 250;     // one averaged sample every 250 ms
const unsigned long BASELINE_MIN_MS    = 12000;   // calibrate at least 12 s
const unsigned long BASELINE_MAX_MS    = 45000;   // give up waiting for stability after 45 s
const float         STABLE_BAND        = 0.02;    // baseline stable if last 8 s vary < 2 %
const unsigned long EXHALE_PROMPT_MS   = 2000;    // "Exhale now" before capture starts
const unsigned long CAPTURE_MS         = 8000;    // capture the breath peak for 8 s
const unsigned long POLL_EVERY_MS      = 500;     // check /test_control every 0.5 s

// ─── Firebase objects ───────────────────────────────────────────────────────
FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;

// ─── State machine ──────────────────────────────────────────────────────────
enum State { IDLE, CALIBRATING, READY, READING };
State state = IDLE;

String testId = "";
String testMode = "live";     // "live" or "collect" (from /test_control/mode)
String testUid  = "";         // app user who started the test
unsigned long stateStart = 0, lastSample = 0, lastPoll = 0;

// Rolling window of sensor voltages for the stability check (8 s @ 250 ms)
const int WIN = 32;
float win[3][WIN];
int winCount = 0, winPos = 0;

// Baseline and peak
float baseV[3];      // mean clean-air voltage per sensor (V)
float peakV[3];      // highest voltage during the exhale (V) = lowest Rs
bool  baselineStable = false;

// Sensor order used everywhere: 0 = MQ-135, 1 = TGS-822, 2 = MQ-7
const int   PINS[3] = { MQ135_PIN, TGS822_PIN, MQ7_PIN };
const float RL_K[3] = { RL_MQ135_K, RL_TGS822_K, RL_MQ7_K };
const char* NAMES[3] = { "mq135", "tgs822", "mq7" };

// ─── Helpers ────────────────────────────────────────────────────────────────

// Calibrated sensor-side voltage (V), averaged over 10 reads
float readVolts(int pin) {
  uint32_t sum = 0;
  for (int i = 0; i < 10; i++) {
    sum += analogReadMilliVolts(pin);   // uses the ESP32's factory ADC calibration
    delayMicroseconds(400);
  }
  return (sum / 10.0f) / 1000.0f * DIVIDER_RATIO;
}

// Sensor resistance in kilo-ohms from the voltage across the load resistor
float rsFromV(float v, float rlK) {
  if (v < 0.01f) v = 0.01f;                        // avoid divide-by-zero
  if (v > VC_VOLTS - 0.01f) v = VC_VOLTS - 0.01f;  // keep Rs above zero
  return rlK * (VC_VOLTS - v) / v;
}

String isoNow() {
  time_t now = time(nullptr);
  struct tm t;
  gmtime_r(&now, &t);
  char buf[25];
  strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &t);
  return String(buf);
}

bool setStatus(const char* s) {
  bool ok = Firebase.RTDB.setString(&fbdo, "/test_control/status", s);
  if (!ok) Serial.printf("setStatus(%s) failed: %s\n", s, fbdo.errorReason().c_str());
  return ok;
}

String readCommand() {
  if (Firebase.RTDB.getString(&fbdo, "/test_control/command")) return fbdo.stringData();
  return "";
}

void resetWindow() {
  winCount = 0; winPos = 0;
}

void pushWindow(const float v[3]) {
  for (int s = 0; s < 3; s++) win[s][winPos] = v[s];
  winPos = (winPos + 1) % WIN;
  if (winCount < WIN) winCount++;
}

// Fills meanOut with the mean of the samples collected so far (always, even
// before the window is full) and returns true only when the window is full
// and every sensor's last 8 s stay within STABLE_BAND of their mean.
bool windowStable(float meanOut[3]) {
  int n = winCount;                       // samples 0..n-1 are valid
  bool stable = (n >= WIN);
  for (int s = 0; s < 3; s++) {
    if (n == 0) { meanOut[s] = 0; stable = false; continue; }
    float lo = 1e9, hi = -1e9, sum = 0;
    for (int i = 0; i < n; i++) {
      lo = min(lo, win[s][i]); hi = max(hi, win[s][i]); sum += win[s][i];
    }
    float mean = sum / n;
    meanOut[s] = mean;
    if (mean <= 0.01f || (hi - lo) / mean > STABLE_BAND) stable = false;
  }
  return stable;
}

void goIdle(const char* reason) {
  Serial.printf("-> IDLE (%s)\n", reason);
  state = IDLE;
  testId = "";
}

String readString(const char* path) {
  if (Firebase.RTDB.getString(&fbdo, path)) return fbdo.stringData();
  return "";
}

// In collect mode the ESP32 finishes the test itself: it writes a "Recorded"
// result to the user's app (latest + history) and sets status "done".
void finishCollectTest(float ratio[3]) {
  if (testUid.length() == 0) { setStatus("done"); return; }
  FirebaseJson r;
  r.set("result", "Recorded");
  r.set("confidence", 0);
  for (int s = 0; s < 3; s++) {
    r.set(NAMES[s], peakV[s] * 1000.0);
  }
  r.set("r_alc", 1.0 - ratio[0]);
  r.set("r_ace", 1.0 - ratio[1]);
  r.set("r_co",  1.0 - ratio[2]);
  r.set("baseline_stable", baselineStable);
  r.set("timestamp", isoNow());
  r.set("test_id", testId);

  String latestPath  = String("/users/") + testUid + "/latest";
  String historyPath = String("/users/") + testUid + "/history";
  if (!Firebase.RTDB.setJSON(&fbdo, latestPath, &r))
    Serial.println(String("Result write failed (check database rules): ") + fbdo.errorReason());
  Firebase.RTDB.pushJSON(&fbdo, historyPath, &r);
  setStatus("done");
}

// ─── Upload the finished test ───────────────────────────────────────────────
void uploadResult() {
  FirebaseJson json;
  float ratio[3];
  for (int s = 0; s < 3; s++) {
    float r0 = rsFromV(baseV[s], RL_K[s]);
    float rs = rsFromV(peakV[s], RL_K[s]);
    String n = NAMES[s];
    String kBase  = String("baseline_") + n;
    String kR0    = String("r0_") + n;
    String kRs    = String("rs_") + n;
    String kRatio = String("ratio_") + n;
    ratio[s] = rs / r0;
    json.set(n, peakV[s] * 1000.0);        // peak voltage, mV (shown in app)
    json.set(kBase, baseV[s] * 1000.0);    // baseline voltage, mV
    json.set(kR0, r0);                     // clean-air resistance, kΩ
    json.set(kRs, rs);                     // resistance at peak, kΩ
    json.set(kRatio, ratio[s]);            // Rs/R0 (< 1 means gas detected)
    Serial.printf("%-7s base %.3f V  peak %.3f V  Rs/R0 %.3f\n",
                  n.c_str(), baseV[s], peakV[s], ratio[s]);
  }
  json.set("baseline_stable", baselineStable);
  json.set("test_id", testId);
  json.set("mode", testMode);
  json.set("timestamp", isoNow());

  // 1) Permanent copy for the dataset (never overwritten)
  String collectPath = String("/collection/") + testId + "/sensor";
  bool saved = Firebase.RTDB.setJSON(&fbdo, collectPath, &json);
  if (!saved) Serial.println(String("Collection save failed: ") + fbdo.errorReason());

  // 2) Latest reading for the app's live card and the backend
  bool latest = Firebase.RTDB.setJSON(&fbdo, "/sensor_readings/latest", &json);

  if (testMode == "collect") {
    if (saved) {
      finishCollectTest(ratio);
      Serial.println(String("Saved to ") + collectPath + " -> done (collect mode)");
    } else {
      setStatus("error");
    }
  } else if (latest) {
    setStatus("processing");
    Serial.println("Uploaded -> processing (backend classifies)");
  } else {
    Serial.println(String("Upload failed: ") + fbdo.errorReason());
    setStatus("error");
  }
}

// ─── Setup ──────────────────────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);

  analogReadResolution(12);
  for (int s = 0; s < 3; s++) {
    pinMode(PINS[s], INPUT);
    analogSetPinAttenuation(PINS[s], ADC_11db);   // full 0–3.3 V input range
  }

  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  Serial.print("Connecting to WiFi");
  while (WiFi.status() != WL_CONNECTED) { delay(300); Serial.print("."); }
  Serial.println("\nWiFi connected");

  configTime(0, 0, "pool.ntp.org", "time.nist.gov");
  Serial.print("Syncing time");
  while (time(nullptr) < 1700000000) { delay(500); Serial.print("."); }
  Serial.println("\nTime synced");

  config.api_key = API_KEY;
  config.database_url = DATABASE_URL;
  auth.user.email = USER_EMAIL;
  auth.user.password = USER_PASSWORD;
  config.token_status_callback = tokenStatusCallback;
  fbdo.setBSSLBufferSize(4096, 1024);
  Firebase.reconnectNetwork(true);
  Firebase.begin(&config, &auth);

  while (!Firebase.ready()) delay(200);
  Firebase.RTDB.setString(&fbdo, "/test_control/command", "idle");
  setStatus("idle");
  Serial.printf("Ready. Heater warm-up: tests will wait until %lu s after power-on.\n",
                WARMUP_MS / 1000);
}

// ─── Loop ───────────────────────────────────────────────────────────────────
void loop() {
  if (!Firebase.ready()) return;
  unsigned long now = millis();

  // 1) Poll the app's command (START / RESET)
  if (now - lastPoll >= POLL_EVERY_MS) {
    lastPoll = now;
    String cmd = readCommand();

    if (cmd == "reset") {
      Firebase.RTDB.setString(&fbdo, "/test_control/command", "idle");
      setStatus("idle");
      goIdle("reset by app");
      return;
    }

    if (cmd == "start" && state == IDLE) {
      testId   = readString("/test_control/test_id");
      testMode = readString("/test_control/mode");
      testUid  = readString("/test_control/uid");
      if (testMode != "collect") testMode = "live";
      if (testId.length() == 0) testId = String((uint32_t)time(nullptr));
      Firebase.RTDB.setString(&fbdo, "/test_control/command", "idle");
      setStatus("calibrating");
      state = CALIBRATING;
      stateStart = now;
      resetWindow();
      baselineStable = false;
      Serial.printf("START test %s (%s mode) -> CALIBRATING\n", testId.c_str(), testMode.c_str());
    }
  }

  // 2) Sample the sensors on a fixed clock
  if (state == IDLE || now - lastSample < SAMPLE_EVERY_MS) return;
  lastSample = now;

  float v[3];
  for (int s = 0; s < 3; s++) v[s] = readVolts(PINS[s]);

  switch (state) {
    case CALIBRATING: {
      pushWindow(v);
      bool warm = now >= WARMUP_MS;
      // Count calibration time from the later of: START press, end of warm-up
      unsigned long calStart = max(stateStart, WARMUP_MS);
      unsigned long elapsed = warm ? now - calStart : 0;
      float mean[3];
      bool stable = windowStable(mean);

      // Baseline is accepted when the heaters are warm, at least the minimum
      // time has passed, and the last 8 s are flat. If it never settles,
      // accept the mean after BASELINE_MAX_MS but mark it as not stable.
      // (needs at least 8 samples, in case a weak connection slowed sampling)
      bool timeUp = warm && elapsed >= BASELINE_MAX_MS && winCount >= 8;
      if ((warm && elapsed >= BASELINE_MIN_MS && stable) || timeUp) {
        for (int s = 0; s < 3; s++) { baseV[s] = mean[s]; peakV[s] = mean[s]; }
        baselineStable = stable;
        Serial.printf("Baseline %s after %lu s\n", stable ? "STABLE" : "NOT stable", elapsed / 1000);
        setStatus("ready");
        state = READY;
        stateStart = now;
      }
      break;
    }

    case READY:
      // Track the peak already, in case the person exhales early
      for (int s = 0; s < 3; s++) peakV[s] = max(peakV[s], v[s]);
      if (now - stateStart >= EXHALE_PROMPT_MS) {
        setStatus("reading");
        state = READING;
        stateStart = now;
      }
      break;

    case READING:
      // More gas -> lower Rs -> HIGHER voltage on the load resistor
      for (int s = 0; s < 3; s++) peakV[s] = max(peakV[s], v[s]);
      if (now - stateStart >= CAPTURE_MS) {
        uploadResult();
        goIdle("test uploaded");
      }
      break;

    default:
      break;
  }
}
