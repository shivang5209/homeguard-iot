#pragma once
#include <cstring>
#include <cstdint>
#include <cstddef>

class MockEEPROM {
 public:
  uint8_t data[64];
  int commits = 0;
  MockEEPROM() { memset(data, 0xFF, sizeof(data)); }
  void begin(size_t) {}
  template <typename T> T& get(int addr, T& t) { memcpy(&t, data + addr, sizeof(T)); return t; }
  template <typename T> const T& put(int addr, const T& t) { memcpy(data + addr, &t, sizeof(T)); return t; }
  bool commit() { commits++; return true; }
};
extern MockEEPROM EEPROM;
