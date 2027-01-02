#include "Edition.h"
#include <CommonCrypto/CommonDigest.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint32_t key, pointer; } Address;
typedef struct { uint8_t digest[16]; uint32_t key; } Signature;
#include "EditionData.h"

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))
enum { base = 0x08000000, capacity = 4096 };
typedef struct {
    unsigned count;
    uint32_t code, crc;
    Address forward[capacity], reverse[capacity];
} Edition;

// The core exposes a single borrowed read port. No ROM pointer survives bind.
static Edition active = {.code = 0x45455042, .crc = 0x1f1c08fb};
uint32_t emeraldCRC(void) { return active.crc; }
uint32_t emeraldCode(void) { return active.code; }

static int compare(const void *a, const void *b) {
    uint32_t x = ((const Address *)a)->key, y = ((const Address *)b)->key;
    return (x > y) - (x < y);
}

static uint32_t resolve(const Address *map, unsigned count, uint32_t key) {
    unsigned lo = 0, hi = count;
    while (lo < hi) {
        unsigned mid = lo + (hi - lo) / 2;
        if (map[mid].key == key) return map[mid].pointer;
        if (map[mid].key < key) lo = mid + 1;
        else hi = mid;
    }
    return key;
}

uint32_t emeraldAddress(uint32_t key) { return resolve(active.forward, active.count, key); }
uint32_t emeraldKey(uint32_t ptr) { return resolve(active.reverse, active.count, ptr); }

static uint32_t word(const uint8_t *p) {
    return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24;
}

static int compareDigest(const void *key, const void *entry) {
    return memcmp(key, ((const Signature *)entry)->digest, 16);
}

// Match the offline checker's unique masked Thumb entry signatures. Visit
// each referenced target once, even if many tables point to the same code.
static bool callbacks(Edition *edition, const uint8_t *rom, unsigned size) {
    const unsigned limit = 0x1db000;
    uint8_t *seen = calloc(limit / 16, 1);
    if (!seen) return false;
    uint32_t hits[COUNT(signatures)] = {0};
    for (unsigned i = 0; i < size; i += 4) {
        unsigned ptr = word(rom + i);
        unsigned start = ptr - base - 1;
        if (start >= limit || start < 0x204 || start & 1 || rom[start+1] != 0xb5) continue;
        unsigned mask = 1u << ((start >> 1) & 7);
        if (seen[start >> 4] & mask) continue;
        seen[start >> 4] |= mask;
        uint16_t ins[16];
        memcpy(ins, rom + start, sizeof ins);
        for (unsigned j = 0; j < 15; ++j) {
            if ((ins[j] & 0xf800) == 0xf000 && (ins[j+1] & 0xf800) == 0xf800) {
                ins[j] = 0xf000;
                ins[j+1] = 0xf800;
            } else if (!((start + 2*j) % 4) && ins[j+1] >= 0x800 && ins[j+1] < 0x900) {
                ins[j] = 0;
                ins[j+1] = 0x800;
            }
        }
        uint8_t hash[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(ins, sizeof ins, hash);
        const Signature *hit = bsearch(hash, signatures, COUNT(signatures), sizeof *hit, compareDigest);
        if (!hit) continue;
        unsigned slot = (unsigned)(hit - signatures);
        hits[slot] = hits[slot] ? UINT32_MAX : ptr;
    }
    free(seen);
    unsigned fixed = edition->count;
    for (unsigned i = 0; i < COUNT(signatures); ++i) {
        unsigned key = signatures[i].key, ptr = hits[i];
        if (!ptr || ptr == UINT32_MAX || key >= base + limit || abs((int)ptr - (int)key) >= 0x4000) continue;
        Address lookup = {key, 0};
        if (bsearch(&lookup, edition->forward, fixed, sizeof lookup, compare)) continue;
        if (edition->count == capacity) return false;
        edition->forward[edition->count++] = (Address){key, ptr};
    }
    return true;
}

bool emeraldBind(const uint8_t *rom, uint32_t size, uint32_t layouts) {
    if (!rom || size != 0x1000000 || rom[0xbc]) return false;
    Edition next = {.code = word(rom + 0xac)};
    const Address *symbols = NULL;
    switch (next.code) {
    case 0x45455042: next.crc = 0x1f1c08fb; active = next; return true;
    case 0x44455042: next.crc = 885645193; symbols = BPED; next.count = COUNT(BPED); break;
    case 0x46455042: next.crc = 0xa3fdccb1; symbols = BPEF; next.count = COUNT(BPEF); break;
    case 0x49455042: next.crc = 2695809034u; symbols = BPEI; next.count = COUNT(BPEI); break;
    case 0x53455042: next.crc = 2353869064u; symbols = BPES; next.count = COUNT(BPES); break;
    default: return false;
    }
    if (next.count > capacity) return false;
    if ((symbols == BPEF || symbols == BPED) &&
        resolve(symbols, next.count, 0x08481dd4) != base + layouts) return false;
    memcpy(next.forward, symbols, next.count * sizeof(Address));
    if (symbols == BPEI || symbols == BPES) {
        // Game Freak's header exposes these tables directly in each edition.
        const Address tables[] = {
            {0x08481dd4, base + layouts}, {0x085839a0, word(rom + 0x1c8)},
            {0x083203cc, word(rom + 0x1bc)}, {0x0831b6db, word(rom + 0x1c0)},
            {0x0831bad4, word(rom + 0x1c4)}, {0x0831c898, word(rom + 0x1cc)},
            {0x0830a18c, word(rom + 0x128)}, {0x083028b8, word(rom + 0x12c)},
            {0x08303678, word(rom + 0x130)}, {0x08304438, word(rom + 0x134)},
            {0x0857bca8, word(rom + 0x138)}, {0x0857c388, word(rom + 0x13c)},
            {0x0857c540, word(rom + 0x140)}, {0x085a5c08, word(rom + 0x14c)},
            {0x0832c400, word(rom + 0x1d0)}, {0x0832c460, word(rom + 0x1d4)}
        };
        for (unsigned i = 0; i < COUNT(tables); ++i) {
            if (tables[i].pointer - base >= size || next.count == capacity) return false;
            next.forward[next.count++] = tables[i];
        }
        qsort(next.forward, next.count, sizeof(Address), compare);
        if (!callbacks(&next, rom, size)) return false;
    }
    qsort(next.forward, next.count, sizeof(Address), compare);
    for (unsigned i = 0; i < next.count; ++i) {
        Address a = next.forward[i];
        next.reverse[i] = (Address){a.pointer, a.key};
    }
    qsort(next.reverse, next.count, sizeof(Address), compare);
    active = next;
    return true;
}
