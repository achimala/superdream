#include "Edition.h"
#include <stdlib.h>
#include <string.h>

typedef struct { uint32_t key, pointer; } Address;
#include "EditionData.h"

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))
enum { base = 0x08000000, capacity = COUNT(BPEF) };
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

bool emeraldBind(const uint8_t *rom, uint32_t size, uint32_t layouts) {
    if (!rom || size != 0x1000000 || rom[0xbc]) return false;
    Edition next = {.code = word(rom + 0xac)};
    const Address *symbols = NULL;
    switch (next.code) {
    case 0x45455042: next.crc = 0x1f1c08fb; active = next; return true;
    case 0x46455042: next.crc = 0xa3fdccb1; symbols = BPEF; next.count = COUNT(BPEF); break;
    default: return false;
    }
    if (resolve(symbols, next.count, 0x08481dd4) != base + layouts) return false;
    memcpy(next.forward, symbols, next.count * sizeof(Address));
    for (unsigned i = 0; i < next.count; ++i) {
        Address a = next.forward[i];
        next.reverse[i] = (Address){a.pointer, a.key};
    }
    qsort(next.reverse, next.count, sizeof(Address), compare);
    active = next;
    return true;
}
