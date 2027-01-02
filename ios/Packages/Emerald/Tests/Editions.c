// Exercise reader binding independently of the Swift digest gate. No game bytes.
#include "Edition.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>

int main(void) {
    const unsigned size = 1 << 24;
    uint8_t *data = calloc(size, 1);
    assert(data);
    const struct { char code[5]; unsigned field, dialogue, groups, layouts, crc; } cases[] = {
        {"BPEF", 0x08085e6d, 0x08098165, 0x0848b464, 0x08486cc0, 0xa3fdccb1},
        {"BPEE", 0x08085e5d, 0x08098155, 0x08486578, 0x08481dd4, 0x1f1c08fb}
    };
    for (unsigned i = 0; i < sizeof cases / sizeof *cases; ++i) {
        memcpy(data + 0xac, cases[i].code, 4);
        assert(emeraldBind(data, size, cases[i].layouts - 0x08000000));
        assert(emeraldAddress(0x08085e5d) == cases[i].field);
        assert(emeraldAddress(0x08098155) == cases[i].dialogue);
        assert(emeraldKey(cases[i].field) == 0x08085e5d);
        if (data[0xaf] == 'F') assert(emeraldAddress(0x083203cc) == 0x08327f3c);
        assert(emeraldCRC() == cases[i].crc);
        assert(emeraldAddress(0x08486578) == cases[i].groups);
        assert(emeraldAddress(0x08481dd4) == cases[i].layouts);
    }
    assert(emeraldAddress(0x085e9b96) == 0x085e9b96);
    assert(!emeraldBind(data, 128, 0));
    data[0xbc] = 1;
    assert(!emeraldBind(data, size, 0));
    data[0xbc] = 0;
    for (const char *code = "DISJ"; *code; ++code) {
        data[0xaf] = *code;
        assert(!emeraldBind(data, size, 0));
        assert(emeraldCRC() == 0x1f1c08fb);
    }
    free(data);
}
