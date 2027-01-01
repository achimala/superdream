#pragma once
#include <cstddef>
#include <cstdint>
#include <string>

// Small streaming digests. SHA-1 names a cartridge, as on iOS. SHA-256 names
// pack generations and checks every installed file.
class Sha1 {
 public:
  Sha1();
  void update(const void *data, size_t size);
  std::string hex();

 private:
  void block(const uint8_t *p);
  uint32_t h[5];
  uint64_t length = 0;
  uint8_t pending[64];
  size_t held = 0;
};

class Sha256 {
 public:
  Sha256();
  void update(const void *data, size_t size);
  std::string hex();

 private:
  void block(const uint8_t *p);
  uint32_t h[8];
  uint64_t length = 0;
  uint8_t pending[64];
  size_t held = 0;
};

std::string sha1Hex(const void *data, size_t size);
std::string sha256Hex(const void *data, size_t size);
