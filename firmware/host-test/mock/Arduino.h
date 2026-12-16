// Minimal host-side Arduino mock used only to test HomeGuardFirmware.ino logic.
#pragma once
#include <cstdint>
#include <cstring>
#include <cstdio>
#include <string>
#include <deque>

#define HIGH 1
#define LOW 0
#define INPUT 0
#define OUTPUT 1

extern uint32_t g_mockMillis;
extern int g_mockPins[32];
inline uint32_t millis() { return g_mockMillis; }
inline void pinMode(uint8_t, uint8_t) {}
inline void digitalWrite(uint8_t p, int v) { g_mockPins[p] = v; }
inline int digitalRead(uint8_t p) { return g_mockPins[p]; }

class MockSerial {
 public:
  std::deque<char> rx;
  void (*sink)(const char*, size_t) = nullptr;
  void begin(unsigned long) {}
  int available() { return (int)rx.size(); }
  int read() { if (rx.empty()) return -1; char c = rx.front(); rx.pop_front(); return (unsigned char)c; }
  size_t write(uint8_t c) { char ch = (char)c; sink(&ch, 1); return 1; }
  size_t write(const uint8_t* b, size_t n) { sink((const char*)b, n); return n; }
  size_t print(char c) { return write((uint8_t)c); }
};
extern MockSerial Serial;
