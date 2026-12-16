/*
  HomeGuard firmware - NodeMCU 1.0 (ESP-12E Module, ESP8266)
  ------------------------------------------------------------
  - 2 LEDs (living room, bedroom) + 1 PIR motion sensor.
  - Modes: manual / automatic / armed. Automatic and armed run locally,
    so they keep working when the laptop bridge or the cloud is offline.
  - USB serial, 115200 baud, newline-delimited JSON (one object per line).
  - Fully non-blocking: millis() timers only, no delay().

  Inbound (laptop -> board):
    {"cmdId":"<id>","type":"set_light","lightIndex":0|1,"on":true|false}
    {"cmdId":"<id>","type":"set_mode","mode":"manual"|"automatic"|"armed"}
    {"cmdId":"<id>","type":"ping"}
    {"cmdId":"<id>","type":"set_config","offDelayMs":30000,"alertCooldownMs":15000}

  Outbound (board -> laptop):
    {"type":"ack","cmdId":"<id>","ok":true|false,"error":"<code or empty>"}
    {"type":"state","mode":"...","lights":[bool,bool],"motion":bool, ...}
    {"type":"event","title":"...","detail":"...","level":"info|success|warning|danger"}

  This single file builds with both PlatformIO (see ../platformio.ini) and the
  Arduino IDE (open this .ino directly).
*/

#include <Arduino.h>
#include <ArduinoJson.h>   // ArduinoJson v7 by Benoit Blanchon
#include <EEPROM.h>

// ============================================================================
// Pin definitions (NodeMCU silk-screen label -> ESP8266 GPIO)
// ============================================================================
static const uint8_t LIGHT_COUNT = 2;
static const uint8_t LED_PINS[LIGHT_COUNT] = {
  5,   // D1 / GPIO5  -> LED 0: Living room light
  4    // D2 / GPIO4  -> LED 1: Bedroom light
};
static const uint8_t PIR_PIN = 14;            // D5 / GPIO14 -> PIR OUT
static const bool LED_ACTIVE_HIGH = true;     // GPIO -> resistor -> LED anode, cathode -> GND
static const char* const LIGHT_NAMES[LIGHT_COUNT] = {"Living room", "Bedroom"};

// ============================================================================
// Tunables (defaults; offDelay and cooldown can be changed with set_config and
// are saved to flash so they survive a reboot without the laptop)
// ============================================================================
static const char* const FW_VERSION = "1.0.0";
static const uint32_t SERIAL_BAUD = 115200;
static const uint32_t DEFAULT_AUTO_OFF_DELAY_MS = 30000;      // automatic: lights off after 30 s without motion
static const uint32_t DEFAULT_ALERT_COOLDOWN_MS = 15000;      // armed: at most one alert per 15 s
static const uint32_t MIN_TIMER_MS = 1000;
static const uint32_t MAX_TIMER_MS = 3600000UL;               // 1 hour
static const uint32_t PIR_DEBOUNCE_MS = 100;                  // raw PIR level must be stable this long
static const uint32_t PIR_WARMUP_MS = 30000;                  // HC-SR501 needs ~30-60 s after power-up
static const uint32_t STATE_HEARTBEAT_MS = 5000;              // periodic state telemetry
static const uint8_t  CMD_CACHE_SIZE = 16;                    // recent cmdIds kept for de-duplication
static const size_t   MAX_CMD_ID_LEN = 40;
static const size_t   LINE_BUF_SIZE = 256;

// ============================================================================
// Types and state
// ============================================================================
enum Mode : uint8_t { MODE_MANUAL = 0, MODE_AUTOMATIC = 1, MODE_ARMED = 2 };

struct PersistedConfig {
  uint8_t  magic;
  uint8_t  version;
  uint8_t  mode;
  uint8_t  reserved;
  uint32_t offDelayMs;
  uint32_t alertCooldownMs;
};
static const uint8_t CONFIG_MAGIC = 0xA7;
static const uint8_t CONFIG_VERSION = 1;

struct CachedAck {
  char id[MAX_CMD_ID_LEN + 1];
  bool ok;
  char error[24];
};

static Mode     g_mode = MODE_MANUAL;
static bool     g_lights[LIGHT_COUNT] = {false, false};
static uint32_t g_offDelayMs = DEFAULT_AUTO_OFF_DELAY_MS;
static uint32_t g_alertCooldownMs = DEFAULT_ALERT_COOLDOWN_MS;

// PIR (debounced)
static bool     g_pirRaw = false;
static uint32_t g_pirRawChangedAt = 0;
static bool     g_motion = false;
static bool     g_pirReady = false;
static uint32_t g_bootAt = 0;

// Automatic mode off-delay timer
static bool     g_autoOffTimerActive = false;
static uint32_t g_lastMotionAt = 0;

// Armed mode alert cooldown
static bool     g_alertSentSinceArmed = false;
static uint32_t g_lastAlertAt = 0;
static uint16_t g_suppressedAlerts = 0;

// Telemetry
static bool     g_stateDirty = true;
static uint32_t g_lastStateAt = 0;

// Serial line reader
static char     g_line[LINE_BUF_SIZE];
static size_t   g_lineLen = 0;
static bool     g_lineOverflow = false;

// cmdId de-duplication ring buffer
static CachedAck g_cmdCache[CMD_CACHE_SIZE];
static uint8_t   g_cmdCacheNext = 0;

// ============================================================================
// Forward declarations (keeps Arduino IDE and PlatformIO happy)
// ============================================================================
static const char* modeName(Mode m);
static bool parseMode(const char* s, Mode* out);
static void sendAck(const char* cmdId, bool ok, const char* error, bool duplicate);
static void sendEvent(const char* title, const char* detail, const char* level);
static void publishState();
static void setLight(uint8_t index, bool on);
static void setAllLights(bool on);
static bool anyLightOn();
static void applyMode(Mode m);
static void loadConfig();
static void saveConfig();
static void pollSerial();
static void handleLine(char* line);
static void pollPir(uint32_t now);
static void onMotionChanged(bool motion, uint32_t now);
static void runAutomaticTimer(uint32_t now);

// ============================================================================
// Helpers
// ============================================================================
static const char* modeName(Mode m) {
  switch (m) {
    case MODE_AUTOMATIC: return "automatic";
    case MODE_ARMED:     return "armed";
    default:             return "manual";
  }
}

static bool parseMode(const char* s, Mode* out) {
  if (s == nullptr) return false;
  if (strcmp(s, "manual") == 0)    { *out = MODE_MANUAL;    return true; }
  if (strcmp(s, "automatic") == 0) { *out = MODE_AUTOMATIC; return true; }
  if (strcmp(s, "armed") == 0)     { *out = MODE_ARMED;     return true; }
  return false;
}

static bool validCmdId(const char* id) {
  if (id == nullptr) return false;
  size_t n = strlen(id);
  if (n == 0 || n > MAX_CMD_ID_LEN) return false;
  for (size_t i = 0; i < n; i++) {
    char c = id[i];
    bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
              c == '-' || c == '_' || c == ':' || c == '.';
    if (!ok) return false;
  }
  return true;
}

static const CachedAck* findCachedAck(const char* id) {
  for (uint8_t i = 0; i < CMD_CACHE_SIZE; i++) {
    if (g_cmdCache[i].id[0] != '\0' && strcmp(g_cmdCache[i].id, id) == 0) return &g_cmdCache[i];
  }
  return nullptr;
}

static void rememberAck(const char* id, bool ok, const char* error) {
  CachedAck& slot = g_cmdCache[g_cmdCacheNext];
  strncpy(slot.id, id, MAX_CMD_ID_LEN);
  slot.id[MAX_CMD_ID_LEN] = '\0';
  slot.ok = ok;
  strncpy(slot.error, error ? error : "", sizeof(slot.error) - 1);
  slot.error[sizeof(slot.error) - 1] = '\0';
  g_cmdCacheNext = (g_cmdCacheNext + 1) % CMD_CACHE_SIZE;
}

static bool readTimerMs(JsonVariantConst v, uint32_t* out, bool* present, const char** err, const char* errCode) {
  if (v.isNull()) { *present = false; return true; }
  *present = true;
  if (!v.is<uint32_t>()) { *err = errCode; return false; }
  uint32_t ms = v.as<uint32_t>();
  if (ms < MIN_TIMER_MS || ms > MAX_TIMER_MS) { *err = errCode; return false; }
  *out = ms;
  return true;
}

// ============================================================================
// Output
// ============================================================================
static void sendAck(const char* cmdId, bool ok, const char* error, bool duplicate) {
  JsonDocument doc;
  doc["type"] = "ack";
  doc["cmdId"] = cmdId ? cmdId : "";
  doc["ok"] = ok;
  doc["error"] = (ok || error == nullptr) ? "" : error;
  if (duplicate) doc["duplicate"] = true;
  serializeJson(doc, Serial);
  Serial.print('\n');
}

static void sendEvent(const char* title, const char* detail, const char* level) {
  JsonDocument doc;
  doc["type"] = "event";
  doc["title"] = title;
  doc["detail"] = detail;
  doc["level"] = level;
  serializeJson(doc, Serial);
  Serial.print('\n');
}

static void publishState() {
  JsonDocument doc;
  doc["type"] = "state";
  doc["mode"] = modeName(g_mode);
  JsonArray lights = doc["lights"].to<JsonArray>();
  for (uint8_t i = 0; i < LIGHT_COUNT; i++) lights.add(g_lights[i]);
  doc["motion"] = g_motion;
  doc["pirReady"] = g_pirReady;
  doc["offDelayMs"] = g_offDelayMs;
  doc["alertCooldownMs"] = g_alertCooldownMs;
  doc["fw"] = FW_VERSION;
  doc["uptimeMs"] = millis();
  serializeJson(doc, Serial);
  Serial.print('\n');
  g_stateDirty = false;
  g_lastStateAt = millis();
}

// ============================================================================
// Outputs / mode
// ============================================================================
static void setLight(uint8_t index, bool on) {
  if (index >= LIGHT_COUNT) return;
  if (g_lights[index] == on) return;
  g_lights[index] = on;
  digitalWrite(LED_PINS[index], (on == LED_ACTIVE_HIGH) ? HIGH : LOW);
  g_stateDirty = true;
}

static void setAllLights(bool on) {
  for (uint8_t i = 0; i < LIGHT_COUNT; i++) setLight(i, on);
}

static bool anyLightOn() {
  for (uint8_t i = 0; i < LIGHT_COUNT; i++) if (g_lights[i]) return true;
  return false;
}

static void applyMode(Mode m) {
  if (m == g_mode) return;
  g_mode = m;
  uint32_t now = millis();
  // Lights keep their current state on every mode change.
  g_autoOffTimerActive = false;
  if (m == MODE_AUTOMATIC && anyLightOn() && !g_motion) {
    // Lights that are already on get switched off after the normal off-delay.
    g_lastMotionAt = now;
    g_autoOffTimerActive = true;
  }
  if (m == MODE_ARMED) {
    // First motion after arming always alerts.
    g_alertSentSinceArmed = false;
    g_suppressedAlerts = 0;
  }
  saveConfig();
  g_stateDirty = true;
}

// ============================================================================
// Persistence (ESP8266 EEPROM emulation in flash; written only on change)
// ============================================================================
static void loadConfig() {
  EEPROM.begin(sizeof(PersistedConfig));
  PersistedConfig cfg;
  EEPROM.get(0, cfg);
  if (cfg.magic == CONFIG_MAGIC && cfg.version == CONFIG_VERSION && cfg.mode <= MODE_ARMED) {
    g_mode = static_cast<Mode>(cfg.mode);
    if (cfg.offDelayMs >= MIN_TIMER_MS && cfg.offDelayMs <= MAX_TIMER_MS) g_offDelayMs = cfg.offDelayMs;
    if (cfg.alertCooldownMs >= MIN_TIMER_MS && cfg.alertCooldownMs <= MAX_TIMER_MS) g_alertCooldownMs = cfg.alertCooldownMs;
  }
}

static void saveConfig() {
  PersistedConfig cfg;
  EEPROM.get(0, cfg);
  if (cfg.magic == CONFIG_MAGIC && cfg.version == CONFIG_VERSION && cfg.mode == g_mode &&
      cfg.offDelayMs == g_offDelayMs && cfg.alertCooldownMs == g_alertCooldownMs) {
    return;  // unchanged: avoid needless flash wear
  }
  cfg.magic = CONFIG_MAGIC;
  cfg.version = CONFIG_VERSION;
  cfg.mode = g_mode;
  cfg.reserved = 0;
  cfg.offDelayMs = g_offDelayMs;
  cfg.alertCooldownMs = g_alertCooldownMs;
  EEPROM.put(0, cfg);
  EEPROM.commit();
}

// ============================================================================
// Serial command handling
// ============================================================================
static void pollSerial() {
  while (Serial.available() > 0) {
    char c = static_cast<char>(Serial.read());
    if (c == '\r') continue;
    if (c == '\n') {
      if (g_lineOverflow) {
        sendAck("", false, "line_too_long", false);
      } else if (g_lineLen > 0) {
        g_line[g_lineLen] = '\0';
        handleLine(g_line);
      }
      g_lineLen = 0;
      g_lineOverflow = false;
    } else if (g_lineLen < LINE_BUF_SIZE - 1) {
      g_line[g_lineLen++] = c;
    } else {
      g_lineOverflow = true;  // keep discarding until newline
    }
  }
}

static void handleLine(char* line) {
  JsonDocument doc;
  DeserializationError jsonErr = deserializeJson(doc, line);
  if (jsonErr || !doc.is<JsonObject>()) {
    sendAck("", false, "invalid_json", false);
    return;
  }

  const char* cmdId = doc["cmdId"] | "";
  if (!validCmdId(cmdId)) {
    sendAck("", false, "bad_cmd_id", false);
    return;
  }

  // Replayed / retried command: never execute twice, repeat the original result.
  const CachedAck* cached = findCachedAck(cmdId);
  if (cached != nullptr) {
    sendAck(cmdId, cached->ok, cached->error, true);
    return;
  }

  const char* type = doc["type"] | "";
  bool ok = false;
  const char* err = "unknown_type";

  if (strcmp(type, "ping") == 0) {
    ok = true;
    g_stateDirty = true;  // reply with fresh telemetry too

  } else if (strcmp(type, "set_light") == 0) {
    JsonVariantConst idx = doc["lightIndex"];
    JsonVariantConst on = doc["on"];
    if (!idx.is<int>() || idx.as<int>() < 0 || idx.as<int>() >= LIGHT_COUNT) {
      err = "bad_light_index";
    } else if (!on.is<bool>()) {
      err = "bad_on_value";
    } else if (g_mode != MODE_MANUAL) {
      err = "mode_not_manual";
    } else {
      setLight(static_cast<uint8_t>(idx.as<int>()), on.as<bool>());
      ok = true;
    }

  } else if (strcmp(type, "set_mode") == 0) {
    Mode m;
    if (!parseMode(doc["mode"] | static_cast<const char*>(nullptr), &m)) {
      err = "bad_mode";
    } else {
      applyMode(m);
      ok = true;
    }

  } else if (strcmp(type, "set_config") == 0) {
    uint32_t offDelay = g_offDelayMs, cooldown = g_alertCooldownMs;
    bool hasOff = false, hasCool = false;
    err = nullptr;
    if (readTimerMs(doc["offDelayMs"], &offDelay, &hasOff, &err, "bad_off_delay") &&
        readTimerMs(doc["alertCooldownMs"], &cooldown, &hasCool, &err, "bad_cooldown")) {
      if (!hasOff && !hasCool) {
        err = "empty_config";
      } else {
        g_offDelayMs = offDelay;
        g_alertCooldownMs = cooldown;
        saveConfig();
        g_stateDirty = true;
        ok = true;
      }
    }
  }

  rememberAck(cmdId, ok, ok ? "" : err);
  sendAck(cmdId, ok, err, false);
}

// ============================================================================
// PIR + automation (non-blocking)
// ============================================================================
static void pollPir(uint32_t now) {
  bool raw = digitalRead(PIR_PIN) == HIGH;
  if (raw != g_pirRaw) {
    g_pirRaw = raw;
    g_pirRawChangedAt = now;
  }

  if (!g_pirReady) {
    if (now - g_bootAt < PIR_WARMUP_MS) return;
    g_pirReady = true;
    g_stateDirty = true;
    sendEvent("Motion sensor ready", "PIR warm-up finished; motion detection is active.", "info");
  }

  if (g_pirRaw != g_motion && (now - g_pirRawChangedAt) >= PIR_DEBOUNCE_MS) {
    g_motion = g_pirRaw;
    g_stateDirty = true;
    onMotionChanged(g_motion, now);
  }
}

static void onMotionChanged(bool motion, uint32_t now) {
  if (g_mode == MODE_AUTOMATIC) {
    g_lastMotionAt = now;
    if (motion) {
      g_autoOffTimerActive = false;  // stay on while motion persists
      if (!(g_lights[0] && g_lights[1])) {
        setAllLights(true);
        sendEvent("Motion detected", "Automatic mode turned on the living room and bedroom lights.", "info");
      }
    } else if (anyLightOn()) {
      g_autoOffTimerActive = true;   // start the off-delay countdown
    }
  } else if (g_mode == MODE_ARMED && motion) {
    if (!g_alertSentSinceArmed || (now - g_lastAlertAt) >= g_alertCooldownMs) {
      char detail[128];
      if (g_suppressedAlerts > 0) {
        snprintf(detail, sizeof(detail),
                 "PIR detected motion while the home is armed (%u more triggers during cooldown).",
                 static_cast<unsigned>(g_suppressedAlerts));
      } else {
        snprintf(detail, sizeof(detail), "PIR detected motion while the home is armed.");
      }
      sendEvent("Motion while armed", detail, "danger");
      g_alertSentSinceArmed = true;
      g_lastAlertAt = now;
      g_suppressedAlerts = 0;
    } else if (g_suppressedAlerts < 0xFFFF) {
      g_suppressedAlerts++;
    }
  }
  // Manual mode: motion is reported in telemetry only.
}

static void runAutomaticTimer(uint32_t now) {
  if (g_mode != MODE_AUTOMATIC || !g_autoOffTimerActive || g_motion) return;
  if ((now - g_lastMotionAt) < g_offDelayMs) return;
  g_autoOffTimerActive = false;
  if (anyLightOn()) {
    setAllLights(false);
    char detail[96];
    snprintf(detail, sizeof(detail), "No motion for %lu s; automatic mode turned the lights off.",
             static_cast<unsigned long>(g_offDelayMs / 1000UL));
    sendEvent("Lights off", detail, "info");
  }
}

// ============================================================================
// Arduino entry points
// ============================================================================
void setup() {
  for (uint8_t i = 0; i < LIGHT_COUNT; i++) {
    pinMode(LED_PINS[i], OUTPUT);
    digitalWrite(LED_PINS[i], LED_ACTIVE_HIGH ? LOW : HIGH);  // start off
  }
  pinMode(PIR_PIN, INPUT);  // HC-SR501 drives its output; no pull-up needed

  Serial.begin(SERIAL_BAUD);
  Serial.print('\n');  // separate our JSON from the ESP8266 74880-baud boot banner

  memset(g_cmdCache, 0, sizeof(g_cmdCache));
  loadConfig();

  g_bootAt = millis();
  g_pirRaw = digitalRead(PIR_PIN) == HIGH;
  g_pirRawChangedAt = g_bootAt;

  char detail[128];
  snprintf(detail, sizeof(detail), "Firmware %s started in %s mode. PIR warming up for %lu s.",
           FW_VERSION, modeName(g_mode), static_cast<unsigned long>(PIR_WARMUP_MS / 1000UL));
  sendEvent("HomeGuard board started", detail, "info");
  publishState();
}

void loop() {
  uint32_t now = millis();
  pollSerial();
  pollPir(now);
  runAutomaticTimer(now);
  if (g_stateDirty || (now - g_lastStateAt) >= STATE_HEARTBEAT_MS) {
    publishState();
  }
}
