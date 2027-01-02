// From ios/Packages/Emerald on macOS:
// clang -ISources -I../../Platform/Core Tests/Decorations.c Sources/Decorations.c Sources/Edition.c -o /tmp/decorations && /tmp/decorations
#include "Decorations.h"
#include "GameRead.h"
#include <assert.h>

static unsigned taskFn, selectedAction, menuCursor, menuMax;
static const unsigned saveBlock1 = 0x02025734;
static const unsigned saveBlock2 = 0x02024a54;
static const unsigned bedroomMap = 0x0101;
static const unsigned bedroomRecord = saveBlock1 + 0x271c;
static const unsigned bedroomSlotsCount = 12;

int regionMap(void) { return (int)bedroomMap; }
bool fieldDialogueVisible(void) { return false; }

static unsigned readValue(unsigned address) {
    switch (address) {
        case 0x03005d8c: return saveBlock1;
        case 0x03005d90: return saveBlock2;
        case saveBlock1 + 4: return bedroomMap;
        case saveBlock2 + 8: return 0; // Brendan (matches 0x0101)
        case 0x03000f2c: return 1;     // script locked
        case 0x03005e00: return taskFn;
        case 0x03005e04: return 1;     // task active
        case 0x0203a150: return selectedAction;
        case 0x0203a17c: return bedroomRecord;
        case 0x0203a180: return bedroomRecord + bedroomSlotsCount;
        case 0x0203a184: return bedroomSlotsCount;
        case 0x0203a185: return 1;     // bedroom flag
        case 0x0203cd92: return menuCursor;
        case 0x0203cd94: return menuMax;
        case 0x02037fdb: return 0;     // fade inactive (ready)
        // Synthetic single-letter GBA string ("A\xff")
        case 0x08001000: return 0xbb;
        case 0x08001001: return 0xff;
    }
    if (address >= 0x085a6b48 && address < 0x085a6b88) return 0x08001000;
    if (address >= 0x085a6b28 && address < 0x085a6b48) return 0x08001000;
    if (address == 0x085e8cf0) return 0xbb;
    if (address == 0x085e8cf1) return 0xff;
    if (address >= 0x0203bc40 && address < 0x0203bc80) {
        unsigned off = (address - 0x0203bc40) % 8;
        if (off == 0) return 0x02028000;
        if (off == 4) return 10;
    }
    return 0;
}

static GameReadPort port = {
    .advanced = true,
    .crc32 = 0x1f1c08fb,
    .byte = readValue,
    .half = readValue,
    .word = readValue,
};
const GameReadPort *gameReadFrame(void) { return &port; }

int main(void) {
    DecorMenu state;
    DecorRow rows[9];

    // 1. DecorActions accepts action index 3 (CANCEL)
    taskFn = 0x08126b81;
    selectedAction = 3;
    menuCursor = 3;
    menuMax = 3;
    assert(decorationsRead(&state, rows));
    assert(state.mode == DecorActions && state.count == 4 && state.cursor == 3);

    // 2. DecorActions rejects out-of-range action index 4
    selectedAction = 4;
    assert(!decorationsRead(&state, rows));

    // 3. DecorGroups accepts index 2 and rejects index 3
    taskFn = 0x08127089;
    selectedAction = 2;
    menuCursor = 0;
    menuMax = 8;
    assert(decorationsRead(&state, rows));
    assert(state.mode == DecorGroups && state.count == 9);

    selectedAction = 3;
    assert(!decorationsRead(&state, rows));

    return 0;
}
