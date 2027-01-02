#include "Edition.h"
#include "DexSize.h"

// 080bf982 and 080bfa34 build two separate affine objects. Measure their
// occupied rows only. Portrait pack framing is unrelated to the 64px cells
// the cartridge calibrated its inverse scales and vertical offsets against.
static bool measure(const GameReadPort *c, unsigned slot, unsigned entry,
                    unsigned x, DexFigure *f) {
  if (slot >= 64)
    return false;
  unsigned sprite = 0x02020630 + 68 * slot;
  f->scale = c->half(entry);
  f->offset = (int16_t)c->half(entry + 2);
  if (!f->scale || !(c->byte(sprite + 62) & 1) || c->half(sprite + 32) != x ||
      c->half(sprite + 34) != 56 || (int16_t)c->half(sprite + 38) != f->offset)
    return false;
  unsigned tile = c->half(sprite + 4) & 1023;
  if (tile > 960)
    return false;
  unsigned base = 0x06010000 + 32 * tile;
  f->top = 64;
  for (int y = 0; y < 64; ++y) {
    unsigned row = base + (y / 8) * 256 + (y % 8) * 4;
    for (int col = 0; col < 8; ++col) {
      if (!c->word(row + 32 * col))
        continue;
      if (y < f->top)
        f->top = y;
      f->bottom = y + 1;
      break;
    }
  }
  return f->bottom > f->top;
}

bool dexSizeFigures(const GameReadPort *c, unsigned task, unsigned number,
                    DexSizeState *out) {
  unsigned save = c->word(0x03005d90);
  if ((save & 3) || save < 0x02000000 || save > 0x02040000 - 0x20 ||
      c->byte(save + 8) > 1)
    return false;
  // 080c0e68 selects the stored Unown personality for the dex picture.
  if (number == 201)
    out->personality = c->word(save + 0x1c);
  out->female = c->byte(save + 8);
  unsigned entry = emeraldAddress(0x0856b5b0) + 32 * number;
  out->inches = (c->half(entry + 12) * 10000 / 254 + 5) / 10;
  return measure(c, c->half(task + 16), entry + 22, 88, &out->subject) &&
         measure(c, c->half(task + 18), entry + 26, 152, &out->trainer);
}
