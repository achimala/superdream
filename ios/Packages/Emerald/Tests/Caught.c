#include "GameRead.h"
#include "IndexBook.h"
#include <assert.h>

static unsigned a = 0x02001000, b = 0x02008000;
static unsigned offset, seen, copy, caught;
static unsigned read(unsigned address) {
    if (address == 0x03005d8c) return a;
    if (address == 0x03005d90) return b;
    if (address == b + 0x28 + offset) return caught;
    if (address == b + 0x5c + offset || address == a + 0x988 + offset) return seen;
    if (address == a + 0x3b24 + offset) return copy;
    return 0;
}
static GameReadPort port = {.advanced = true, .crc32 = 0x1f1c08fb, .word = read, .byte = read};
const GameReadPort *gameReadFrame(void) { return &port; }

int main(void) {
    for (int number = 1; number <= 386; ++number) {
        offset = (number - 1) / 8;
        seen = copy = 1u << ((number - 1) % 8);
        caught = 0;
        assert(!indexBookCaught(number));
        caught = seen;
        assert(indexBookCaught(number));
        assert(!indexBookCaught(number - 1));
        assert(!indexBookCaught(number + 1));
        copy = 0;
        assert(!indexBookCaught(number));
        seen = 0;
        assert(!indexBookCaught(number));
    }
    seen = copy = caught = 2;
    assert(indexBookCaught(386));
    a++;
    assert(!indexBookCaught(386));
    a--;
    b = 0x0203fffc;
    assert(!indexBookCaught(386));
    b = 0x02008000;
    port.crc32 = 0;
    assert(!indexBookCaught(386));
}
