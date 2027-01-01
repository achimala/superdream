#include "Hash.h"

#include <cstring>

namespace {
inline uint32_t rol(uint32_t v, int n) { return (v << n) | (v >> (32 - n)); }
inline uint32_t ror(uint32_t v, int n) { return (v >> n) | (v << (32 - n)); }
inline uint32_t big(const uint8_t *p) {
  return uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3];
}

std::string toHex(const uint32_t *words, int count) {
  static const char digits[] = "0123456789abcdef";
  std::string out;
  for (int i = 0; i < count; i++)
    for (int shift = 28; shift >= 0; shift -= 4) out += digits[(words[i] >> shift) & 15];
  return out;
}

// Both digests share the same 64-byte block framing and big-endian length.
template <class H>
void feed(H &self, void (H::*step)(const uint8_t *), uint8_t *pending, size_t &held,
          uint64_t &length, const void *data, size_t size) {
  auto p = static_cast<const uint8_t *>(data);
  length += size;
  while (size) {
    if (!held && size >= 64) {
      (self.*step)(p);
      p += 64;
      size -= 64;
      continue;
    }
    size_t n = 64 - held < size ? 64 - held : size;
    memcpy(pending + held, p, n);
    held += n;
    p += n;
    size -= n;
    if (held == 64) {
      (self.*step)(pending);
      held = 0;
    }
  }
}

template <class H>
void finish(H &self, void (H::*step)(const uint8_t *), uint8_t *pending, size_t &held,
            uint64_t length) {
  uint64_t bits = length * 8;
  pending[held++] = 0x80;
  if (held > 56) {
    memset(pending + held, 0, 64 - held);
    (self.*step)(pending);
    held = 0;
  }
  memset(pending + held, 0, 56 - held);
  for (int i = 0; i < 8; i++) pending[56 + i] = uint8_t(bits >> (56 - 8 * i));
  (self.*step)(pending);
  held = 0;
}
}  // namespace

Sha1::Sha1() : h{0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0xc3d2e1f0} {}

void Sha1::block(const uint8_t *p) {
  uint32_t w[80];
  for (int i = 0; i < 16; i++) w[i] = big(p + 4 * i);
  for (int i = 16; i < 80; i++) w[i] = rol(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
  uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
  for (int i = 0; i < 80; i++) {
    uint32_t f, k;
    if (i < 20) f = (b & c) | (~b & d), k = 0x5a827999;
    else if (i < 40) f = b ^ c ^ d, k = 0x6ed9eba1;
    else if (i < 60) f = (b & c) | (b & d) | (c & d), k = 0x8f1bbcdc;
    else f = b ^ c ^ d, k = 0xca62c1d6;
    uint32_t t = rol(a, 5) + f + e + k + w[i];
    e = d, d = c, c = rol(b, 30), b = a, a = t;
  }
  h[0] += a, h[1] += b, h[2] += c, h[3] += d, h[4] += e;
}

void Sha1::update(const void *data, size_t size) {
  feed(*this, &Sha1::block, pending, held, length, data, size);
}

std::string Sha1::hex() {
  finish(*this, &Sha1::block, pending, held, length);
  return toHex(h, 5);
}

Sha256::Sha256()
    : h{0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19} {}

void Sha256::block(const uint8_t *p) {
  static const uint32_t k[64] = {
      0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4,
      0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe,
      0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f,
      0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
      0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc,
      0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
      0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116,
      0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
      0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7,
      0xc67178f2};
  uint32_t w[64];
  for (int i = 0; i < 16; i++) w[i] = big(p + 4 * i);
  for (int i = 16; i < 64; i++) {
    uint32_t s0 = ror(w[i - 15], 7) ^ ror(w[i - 15], 18) ^ (w[i - 15] >> 3);
    uint32_t s1 = ror(w[i - 2], 17) ^ ror(w[i - 2], 19) ^ (w[i - 2] >> 10);
    w[i] = w[i - 16] + s0 + w[i - 7] + s1;
  }
  uint32_t v[8];
  memcpy(v, h, sizeof v);
  for (int i = 0; i < 64; i++) {
    uint32_t s1 = ror(v[4], 6) ^ ror(v[4], 11) ^ ror(v[4], 25);
    uint32_t ch = (v[4] & v[5]) ^ (~v[4] & v[6]);
    uint32_t t1 = v[7] + s1 + ch + k[i] + w[i];
    uint32_t s0 = ror(v[0], 2) ^ ror(v[0], 13) ^ ror(v[0], 22);
    uint32_t maj = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]);
    uint32_t t2 = s0 + maj;
    v[7] = v[6], v[6] = v[5], v[5] = v[4], v[4] = v[3] + t1;
    v[3] = v[2], v[2] = v[1], v[1] = v[0], v[0] = t1 + t2;
  }
  for (int i = 0; i < 8; i++) h[i] += v[i];
}

void Sha256::update(const void *data, size_t size) {
  feed(*this, &Sha256::block, pending, held, length, data, size);
}

std::string Sha256::hex() {
  finish(*this, &Sha256::block, pending, held, length);
  return toHex(h, 8);
}

std::string sha1Hex(const void *data, size_t size) {
  Sha1 h;
  h.update(data, size);
  return h.hex();
}

std::string sha256Hex(const void *data, size_t size) {
  Sha256 h;
  h.update(data, size);
  return h.hex();
}
