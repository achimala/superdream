#include "Edition.h"
// BPEE's registration task retires before the nickname printer runs.
// Sprite zero keeps its slide callback and stays in hardware OAM at
// (120,80) through the question and the no-nickname PC transfer. An
// already-owned catch can run the very same script without this portrait.
static bool captureReturn(Core *c, const BattleFrame *f) {
  if (f->count != 2 ||
      (!battleWildSingle(f->flags) && f->flags != BattleSafari))
    return false;

  // BattleReader deliberately has no script during battle teardown.
  // The final OAM image outlives the software sprite by one frame.
  bool exiting = f->outcome == BattleCaught && (f->mainFunction == emeraldAddress(0x0803de41) ||
                                                f->mainFunction == emeraldAddress(0x0803df71));
  if (!exiting && (f->script < emeraldAddress(0x082dbda5) || f->script > emeraldAddress(0x082dbdc9)))
    return false;

  enum { task = 0x03005e00, sprite = 0x02020630, oam = 0x07000000 };
  const BattleMon *mon = &f->battlers[1].mon;
  if (word(c, task) != emeraldAddress(0x080c012d) || byte(c, task + 4) ||
      half(c, task + 10) != (unsigned)mon->national ||
      word(c, task + 32) != mon->trainerID ||
      word(c, task + 36) != mon->personality || half(c, 0x04000000) != 0xb940 ||
      word(c, oam) != 0xc0580030 || half(c, oam + 4))
    return false;
  if (exiting && f->mainFunction == emeraldAddress(0x0803df71))
    return true;
  return word(c, sprite + 28) == emeraldAddress(0x080c01cd) &&
         (byte(c, sprite + 62) & 5) == 1 && word(c, sprite + 32) == 0x00500078;
}
