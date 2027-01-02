#include "Edition.h"
#include "GameRead.h"
#include "Props.h"

// English BPEE. Only the berry movement callback owns these sprite data
// fields. An empty plot can retain its last tree sprite after picking.
static unsigned sprite(const GameReadPort *c, unsigned event, unsigned index) {
  unsigned slot = c->byte(event + 4);
  if (slot >= 64)
    return 0;
  unsigned p = 0x02020630 + 68 * slot;
  return (c->byte(p + 62) & 1) && c->half(p + 46) == index ? p : 0;
}

BerryMotion berryMotion(int mapID, FieldProp plot) {
  BerryMotion motion = {.stage = plot.stage};
  const GameReadPort *c = gameReadFrame();
  if (!c || plot.graphic != 60 || plot.stage < 1 || plot.stage > 5 ||
      c->word(0x030022c4) != emeraldAddress(0x08085e5d))
    return motion;

  unsigned tree = 0, player = 0, hero = 0;
  for (unsigned i = 0; i < 16; ++i) {
    unsigned event = 0x02037350 + 36 * i;
    if (!(c->byte(event) & 1))
      continue;
    int id = c->byte(event + 8);
    if (id == 255) {
      hero = event;
      player = sprite(c, event, i);
    } else if (id == plot.id && c->byte(event + 9) == (unsigned)mapID >> 8 &&
               c->byte(event + 10) == (mapID & 255) &&
               c->byte(event + 6) == 12 && c->half(event + 16) == plot.x + 7 &&
               c->half(event + 18) == plot.z + 7) {
      tree = sprite(c, event, i);
    }
  }
  if (!tree || c->word(tree + 28) != emeraldAddress(0x0808fe2d))
    return motion;

  // The save advances before the sprite finishes its current animation.
  // animNum is zero-based. data[1] and data[2] count the two blink phases.
  unsigned anim = c->byte(tree + 42);
  unsigned phase = c->half(tree + 48), tick = c->half(tree + 50);
  if (anim >= 5)
    return motion;
  if (phase == 1 || phase == 3 || phase == 4)
    motion.stage = anim + 1;
  if ((phase == 3 || phase == 4) && tick >= 1 && tick <= 64)
    motion.sparkle = (phase - 3) * 64 + tick;

  // The wet bit remains set long after the watering task releases the
  // player. Match its target and sample the held movement countdown.
  if (!player || motion.sparkle || plot.stage == 5 || !plot.watered ||
      c->half(0x020375f2) != plot.id)
    return motion;
  int dx = plot.x + 7 - (int)c->half(hero + 16);
  int dz = plot.z + 7 - (int)c->half(hero + 18);
  unsigned face = c->byte(hero + 24) & 15;
  if (face < 1 || face > 4 || dx != (face == 4) - (face == 3) ||
      dz != (face == 1) - (face == 2))
    return motion;
  for (unsigned i = 0; i < 16; ++i) {
    unsigned task = 0x03005e00 + 40 * i;
    if (!c->byte(task + 4) || c->word(task) != emeraldAddress(0x080faf65))
      continue;
    unsigned cycle = c->half(task + 10), left = c->half(player + 52);
    if (cycle <= 10 && left < 16) {
      motion.pour = cycle * 16 + 16 - left;
      motion.dx = dx;
      motion.dz = dz;
    }
    break;
  }
  return motion;
}
