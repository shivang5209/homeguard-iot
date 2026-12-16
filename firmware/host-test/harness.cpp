// Host harness: runs HomeGuardFirmware.ino against mocked hardware.
//   ./fwsim script   - deterministic: stdin lines "@t <ms>", "@pir 0|1", "@eeprom-reboot" or JSON
//   ./fwsim rt       - real time on stdin/stdout (used as a virtual serial device)
#include <chrono>
#include <iostream>
#include <thread>
#include <unistd.h>
#include <sys/select.h>
#include "Arduino.h"
#include "EEPROM.h"

uint32_t g_mockMillis = 0;
int g_mockPins[32] = {0};
MockSerial Serial;
MockEEPROM EEPROM;

static void outSink(const char* b, size_t n) { fwrite(b, 1, n, stdout); fflush(stdout); }

#include "../HomeGuardFirmware/HomeGuardFirmware.ino"

static void runFor(uint32_t untilMs) {
  // advance in 10 ms steps so timers/debounce behave like the real loop
  while (g_mockMillis < untilMs) { g_mockMillis += 10; if (g_mockMillis > untilMs) g_mockMillis = untilMs; loop(); }
  loop();
}

int main(int argc, char** argv) {
  Serial.sink = outSink;
  std::string modeArg = argc > 1 ? argv[1] : "script";
  setup();
  if (modeArg == "rt") {
    auto start = std::chrono::steady_clock::now();
    char buf[256];
    for (;;) {
      fd_set fds; FD_ZERO(&fds); FD_SET(0, &fds);
      timeval tv{0, 5000};
      if (select(1, &fds, nullptr, nullptr, &tv) > 0) {
        ssize_t n = read(0, buf, sizeof(buf));
        if (n <= 0) return 0;
        for (ssize_t i = 0; i < n; i++) Serial.rx.push_back(buf[i]);
      }
      g_mockMillis = (uint32_t)std::chrono::duration_cast<std::chrono::milliseconds>(
          std::chrono::steady_clock::now() - start).count();
      loop();
    }
  }
  std::string line;
  while (std::getline(std::cin, line)) {
    if (line.rfind("@t ", 0) == 0) { runFor((uint32_t)std::stoul(line.substr(3))); }
    else if (line.rfind("@pir ", 0) == 0) { g_mockPins[PIR_PIN] = line[5] == '1' ? 1 : 0; loop(); }
    else if (line == "@reboot") {  // keep EEPROM, reset RAM state
      g_mode = MODE_MANUAL; g_offDelayMs = DEFAULT_AUTO_OFF_DELAY_MS; g_alertCooldownMs = DEFAULT_ALERT_COOLDOWN_MS;
      for (auto& l : g_lights) l = false;
      g_pirReady = false; g_motion = false;
      printf("#reboot\n"); setup();
    }
    else if (line == "@leds") { printf("#leds %d %d\n", g_mockPins[5], g_mockPins[4]); }
    else if (line == "@commits") { printf("#commits %d\n", EEPROM.commits); }
    else { for (char c : line) Serial.rx.push_back(c); Serial.rx.push_back('\n'); loop(); }
    fflush(stdout);
  }
  return 0;
}
