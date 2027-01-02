// Exercise reader binding independently of the Swift digest gate. No game bytes.
#include "Edition.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>

int main(void) {
    const unsigned size = 1 << 24;
    uint8_t *data = calloc(size, 1);
    assert(data);
    for (unsigned i = 0x128; i <= 0x1d4; i += 4) {
        unsigned pointer = 0x08300000 + i;
        memcpy(data + i, &pointer, sizeof pointer);
    }
    const struct { char code[5]; unsigned field, dialogue, groups, layouts, crc; } cases[] = {
        {"BPED", 0x08085e79, 0x08098171, 0x084982a8, 0x08493b04, 885645193},
        {"BPEI", 0x08085e71, 0x08098169, 0x084832bc, 0x08410000, 2695809034u},
        {"BPEF", 0x08085e6d, 0x08098165, 0x0848b464, 0x08486cc0, 0xa3fdccb1},
        {"BPES", 0x08085e71, 0x08098169, 0x08489bd4, 0x08420000, 2353869064u},
        {"BPEE", 0x08085e5d, 0x08098155, 0x08486578, 0x08481dd4, 0x1f1c08fb}
    };
    for (unsigned i = 0; i < sizeof cases / sizeof *cases; ++i) {
        memcpy(data + 0xac, cases[i].code, 4);
        assert(emeraldBind(data, size, cases[i].layouts - 0x08000000));
        assert(emeraldAddress(0x08085e5d) == cases[i].field);
        assert(emeraldAddress(0x08098155) == cases[i].dialogue);
        assert(emeraldKey(cases[i].field) == 0x08085e5d);
        if (data[0xaf] == 'F') assert(emeraldAddress(0x083203cc) == 0x08327f3c);
        if (data[0xaf] == 'I' || data[0xaf] == 'S')
            assert(emeraldAddress(0x083203cc) == 0x083001bc);
        assert(emeraldCRC() == cases[i].crc);
        assert(emeraldAddress(0x08486578) == cases[i].groups);
        assert(emeraldAddress(0x08481dd4) == cases[i].layouts);
    }
    assert(emeraldAddress(0x085e9b96) == 0x085e9b96);
    assert(!emeraldBind(data, 128, 0));
    data[0xbc] = 1;
    assert(!emeraldBind(data, size, 0));
    data[0xbc] = 0;
    data[0xaf] = 'J';
    assert(!emeraldBind(data, size, 0));
    free(data);
}
