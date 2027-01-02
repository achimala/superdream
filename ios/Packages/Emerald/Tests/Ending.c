// Synthetic BG0 data. The French wordmark uses tile indices below the
// English range, with a reflected tile and blank tile zero.
#include "Edition.h"
#include "GameRead.h"
#include "HallOfFame.h"
#include <assert.h>
#include <string.h>

static unsigned tile;
static unsigned readByte(unsigned p) {
    if (p == 0x03005e04 || p == 0x020244e9) return 1;
    if (p == 0x020244ec + 19) return 2;
    return 0;
}
static unsigned readHalf(unsigned p) {
    if (p == 0x06003800 + 2 * (7 * 32 + 3)) return tile;
    return 0;
}
static unsigned readWord(unsigned p) {
    if (p == 0x080000ac) return emeraldCode();
    if (p == 0x030022c4) return emeraldAddress(0x081754dd);
    if (p == 0x03005e00) return emeraldAddress(0x08175c35);
    if (p == 0x06000000 + 32 * (tile & 1023)) return 0x9f;
    return 0;
}
const GameReadPort *gameReadFrame(void) {
    static const GameReadPort port = {.byte=readByte, .half=readHalf, .word=readWord};
    return &port;
}

int main(void) {
    static uint8_t rom[1 << 24];
    HallEnding state;
    memcpy(rom + 0xac, "BPEF", 4);
    assert(emeraldBind(rom, sizeof rom, 0x486cc0));
    assert(emeraldAddress(0x08176ee9) == 0x08176b21);
    tile = 3 | 0x400;
    assert(hallEnding(&state) && state.title && state.ink[0] == 0x80);
    tile = 3 | 0x800;
    assert(hallEnding(&state) && state.ink[7*24] == 1);
    tile = 0x3800 / 32;
    assert(!hallEnding(&state));
    memcpy(rom + 0xac, "BPEE", 4);
    assert(emeraldBind(rom, sizeof rom, 0x481dd4));
    tile = 80;
    assert(hallEnding(&state) && state.title && state.ink[0] == 1);
}
