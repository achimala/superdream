// Exercise the real Start transition reader with a synthetic ROM/RAM packet.
// From ios/Packages/Emerald on macOS:
// clang -ISources -I../../Platform/Core Tests/StartHandoff.c Sources/Edition.c -o /tmp/start-handoff && /tmp/start-handoff
#include "GameRead.h"
#include "Start.c"
#include <assert.h>
#include <string.h>

static uint8_t ram[0x40000];
static unsigned mainCallback4, mainCallback0, locked, startCallback;
static unsigned taskFunction, taskActive, taskChild;
static unsigned savePtr, progressPtr;

static const unsigned actionCallback[13] = {
  0x0809fbb5, 0x0809fbf1, 0x0809fc25, 0x0809fc59,
  0x0809fc8d, 0x0809fcfd, 0x0809fd21, 0x0809fd65,
  0x0809fd75, 0x0809fd89, 0x0809fcfd, 0x0809fdc1,
  0x0809fdf5
};

static uint8_t *ramAt(unsigned address) {
  assert(address >= 0x02000000 && address < 0x02040000);
  return ram + (address - 0x02000000);
}
static void put8(unsigned address, unsigned value) { *ramAt(address) = (uint8_t)value; }
static void put16(unsigned address, unsigned value) {
  put8(address, value & 0xff);
  put8(address + 1, (value >> 8) & 0xff);
}
static void put32(unsigned address, unsigned value) {
  put16(address, value & 0xffff);
  put16(address + 2, (value >> 16) & 0xffff);
}

static unsigned readByte(unsigned address) {
  if (address >= 0x02000000 && address < 0x02040000) return *ramAt(address);
  switch (address) {
  case 0x030022c4: return mainCallback4;
  case 0x030022c0: return mainCallback0;
  case 0x03000f2c: return locked;
  case 0x03005df4: return startCallback;
  case 0x03005d8c: return savePtr;
  case 0x03005d90: return progressPtr;
  case 0x03005e00: return taskFunction & 0xff;
  case 0x03005e01: return (taskFunction >> 8) & 0xff;
  case 0x03005e02: return (taskFunction >> 16) & 0xff;
  case 0x03005e03: return (taskFunction >> 24) & 0xff;
  case 0x03005e04: return taskActive;
  case 0x03005e08: return taskChild;
  default: return 0;
  }
}

static unsigned readHalf(unsigned address) {
  if (address >= 0x02000000 && address + 1 < 0x02040000) {
    const uint8_t *p = ramAt(address);
    return (unsigned)p[0] | ((unsigned)p[1] << 8);
  }
  return readByte(address) | ((address == 0xffffffff ? 0 : 0) << 8);
}

static unsigned readWord(unsigned address) {
  if (address >= 0x02000000 && address + 3 < 0x02040000) {
    const uint8_t *p = ramAt(address);
    return (unsigned)p[0] | ((unsigned)p[1] << 8) |
           ((unsigned)p[2] << 16) | ((unsigned)p[3] << 24);
  }
  if (address >= 0x08510544 && address < 0x08510544 + 13 * 8 &&
      (address - 0x08510544) % 8 == 0)
    return actionCallback[(address - 0x08510544) / 8];
  switch (address) {
  case 0x0600f828: return 0xe2140000;
  case 0x0600f838: return 0xe216e215;
  case 0x03005e00: return taskFunction;
  case 0x03005df4: return startCallback;
  case 0x03005d8c: return savePtr;
  case 0x03005d90: return progressPtr;
  case 0x030022c4: return mainCallback4;
  case 0x030022c0: return mainCallback0;
  default: return 0;
  }
}

static GameReadPort port = {
  .advanced = true, .crc32 = 0x1f1c08fb,
  .byte = readByte, .half = readHalf, .word = readWord
};
const GameReadPort *gameReadFrame(void) { return &port; }
bool gameReadPort(GameReadPort *out) { (void)out; return false; }

static void resetWorld(void) {
  memset(ram, 0, sizeof ram);
  port.advanced = true;
  port.crc32 = 0x1f1c08fb;
  mainCallback4 = 0x08085e5d;
  mainCallback0 = 0x08085e05;
  locked = 1;
  taskFunction = 0x0809fa35;
  taskActive = 1;
  taskChild = 0;
  savePtr = 0x02010000;
  progressPtr = 0x02020000;
  // Trainer name at 0x03005d90: 'A' then end marker.
  put8(progressPtr, 187);
  put8(progressPtr + 1, 0xff);
  // Pyramid floor layout used by action 12.
  put16(savePtr + 4, 0x1a1a);
  put16(savePtr + 0x32, 361);
  put16(savePtr + 0x153a, 6);
  put16(0x0203732a, 361);
  put16(progressPtr + 0xcb2, 0);
}

static void setMenu(unsigned id) {
  static const uint8_t ordinary[] = {0, 1, 2, 4, 5, 6, 7};
  static const uint8_t pyramid[] = {1, 12, 4, 10, 11, 6, 7};
  const uint8_t *rows;
  unsigned count, cursor = 0;
  if (id == 12) {
    rows = pyramid;
    count = sizeof pyramid;
  } else {
    static const uint8_t trimmed[] = {1, 2, 4, 5, 6, 7};
    bool plain = id == 1 || id == 2 || id == 4 || id == 6;
    rows = plain ? trimmed : ordinary;
    count = plain ? sizeof trimmed : sizeof ordinary;
  }
  for (unsigned i = 0; i < count; ++i)
    if (rows[i] == id) cursor = i;
  put8(0x0203760f, count);
  put8(0x0203760e, cursor);
  put8(0x0203cd92, cursor);
  put8(0x0203cd94, count - 1);
  for (unsigned i = 0; i < count; ++i)
    put8(0x02037610 + i, rows[i]);
  startCallback = actionCallback[id];
}

static void expectReady(int ready) {
  StartMenuState state;
  uint8_t actions[8];
  char name[32];
  bool ok = startMenuRead(&state, actions, name);
  assert(ok);
  assert(state.count >= 5 && state.count <= 8);
  assert(state.departing == !ready);
  assert(strcmp(name, "A") == 0);
}

int main(void) {
  // Action IDs 0, 2 and 12 share the same field-fade handoff window as
  // Party, Trainer card and Options. The table is identical in both ROMs.
  const unsigned ids[] = {0, 1, 2, 4, 6, 12};
  for (unsigned k = 0; k < sizeof ids / sizeof *ids; ++k) {
    unsigned id = ids[k];
    resetWorld();
    setMenu(id);
    assert(selectedStartAction(&port, id));
    // Field fade task 0x080af661 is accepted as the Start menu.
    taskFunction = 0x080af661;
    expectReady(0);
    // The next frame changes the task before its callback is initialized.
    taskFunction = 0x0809fa35;
    taskChild = 0;
    expectReady(0);
    assert(startMenuVisible());
    // Once the task child and input callback are live, controls return.
    taskChild = 1;
    startCallback = 0x0809fac5;
    expectReady(1);
  }

  // Pyramid Bag keeps the floor detail while it is selected.
  resetWorld();
  setMenu(12);
  taskFunction = 0x0809fa35;
  taskChild = 0;
  StartMenuState pyramid;
  uint8_t rows[8];
  char trainer[32];
  assert(startMenuRead(&pyramid, rows, trainer));
  assert(pyramid.detail == 1);
  assert(pyramid.cursor == 1 && pyramid.count == 7);
  assert(rows[1] == 12 && rows[6] == 7);

  // selectedStartAction validates the live callback table, cursor row and
  // field window for every checked action ID.
  for (unsigned k = 0; k < sizeof ids / sizeof *ids; ++k) {
    unsigned id = ids[k];
    resetWorld();
    setMenu(id);
    assert(selectedStartAction(&port, id));

    startCallback = 0x0809fd21; // wrong callback for a non-Option row
    if (id != 6) {
      assert(!selectedStartAction(&port, id));
      StartMenuState state;
      uint8_t actions[8];
      char name[32];
      assert(!startMenuRead(&state, actions, name));
      assert(startTask(&port) == 0x0809f9b5);
    }

    setMenu(id);
    put8(0x0203760e, (id == 0 || id == 1) ? 1 : 0); // wrong row
    assert(!selectedStartAction(&port, id));

    resetWorld();
    setMenu(id);
    locked = 0;
    assert(!selectedStartAction(&port, id));
    assert(!startMenuVisible());

    resetWorld();
    setMenu(id);
    put8(0x0203760f, 9); // invalid count
    assert(!selectedStartAction(&port, id));
  }

  // Out-of-range/unknown IDs are never accepted.
  resetWorld();
  assert(!selectedStartAction(&port, 13));
  return 0;
}
