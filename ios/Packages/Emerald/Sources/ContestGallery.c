#include "Edition.h"
#include "Game.h"
#include "BagText.h"
#include <stdlib.h>

enum {
  script = 0x03000e40,
  field = 0x08085e5d,
  resume = 0x080f8acd,
  lobby = 0x040d,
  museum = 0x030d,
  temporary = 0x02039f3c
};

// BPEE 0821973a installs both halves of each occupied frame. Match
// the inspected script, the live metatiles and the signed slot together.
static bool exhibit(const GameReadPort *c, unsigned save, unsigned pc,
                    unsigned depth, unsigned caller, ContestGalleryState *s) {
  static const struct {
    unsigned lock, empty, x, y, tile;
  } frames[] = {
      {0x08219952, 0x08219963, 10, 6, 0x25e},
      {0x08219965, 0x08219976, 18, 6, 0x25c},
      {0x0821992c, 0x0821993d, 14, 10, 0x260},
      {0x08219978, 0x08219989, 6, 10, 0x25a},
      {0x0821993f, 0x08219950, 2, 6, 0x262},
  };
  for (unsigned i = 0; i < 5; ++i) {
    unsigned title = emeraldAddress(0x082199ad) + 14 * i;
    bool message = depth == 1 &&
                   (pc == emeraldAddress(0x08271321) || pc == emeraldAddress(0x08271327) || pc == emeraldAddress(0x08271328));
    if (!(message && (caller == title || caller == frames[i].empty)) &&
        !(depth == 0 &&
          (pc == frames[i].lock || pc == title + 2 || pc == title + 4)))
      continue;
    unsigned grid = 0x02032318 + 2 * ((frames[i].y + 7) * 37 + frames[i].x + 7);
    unsigned left = c->half(grid) & 1023, right = c->half(grid + 2) & 1023;
    s->category = i;
    if (left == 0x258 && right == 0x259)
      return message ? caller == frames[i].empty : pc == frames[i].lock;
    if (left != frames[i].tile || right != left + 1 ||
        (message && caller != title))
      return false;
    unsigned record = save + 0x2e90 + 32 * (8 + i);
    s->species = c->half(record + 8);
    s->personality = c->word(record);
    s->trainer = c->word(record + 4);
    return s->species && c->byte(record + 10) / 3 == i;
  }
  return false;
}

// Two lobby entrances use different local artists. Follow the script stack
// through the offer, reconsideration, and optional ribbon subroutine.
static bool offer(const GameReadPort *c, unsigned pc, unsigned depth,
                  unsigned caller, ContestGalleryState *s) {
  unsigned origin = depth ? caller : pc;
  bool east = origin >= emeraldAddress(0x0821a436) && origin < emeraldAddress(0x0821a533);
  unsigned awardReturn = east ? emeraldAddress(0x0821a49b) : emeraldAddress(0x0821a2cb);
  if (depth && depth <= 2 && caller == awardReturn) {
    // After the east script's extra setflag, the two award sequences
    // have identical offsets from the start of the walk.
    s->award = true;
    unsigned ribbon =
        (depth == 2 ? c->word(script + 16) : pc) - (east ? 0x1d3 : 0);
    if (depth == 2) {
      if ((pc != emeraldAddress(0x08271330) && pc != emeraldAddress(0x08271331)) ||
          (ribbon != emeraldAddress(0x0821a342) && ribbon != emeraldAddress(0x0821a34d) &&
           ribbon != emeraldAddress(0x0821a356) && ribbon != emeraldAddress(0x0821a35e)))
        return false;
    } else if (ribbon != emeraldAddress(0x0821a323) && ribbon != emeraldAddress(0x0821a330) &&
               ribbon != emeraldAddress(0x0821a33a) && ribbon != emeraldAddress(0x0821a34e))
      return false;
  } else if (depth == 1) {
    bool question = caller == emeraldAddress(0x0821a292) || caller == emeraldAddress(0x0821a2ec) ||
                    caller == emeraldAddress(0x0821a463) || caller == emeraldAddress(0x0821a4bc);
    if (question) {
      if (pc != emeraldAddress(0x08271338) && pc != emeraldAddress(0x0827133b))
        return false;
    } else if ((pc != emeraldAddress(0x08271330) && pc != emeraldAddress(0x08271331)) ||
               (caller != emeraldAddress(0x0821a284) && caller != emeraldAddress(0x0821a2b2) &&
                caller != emeraldAddress(0x0821a2ff) && caller != emeraldAddress(0x0821a456) &&
                caller != emeraldAddress(0x0821a482) && caller != emeraldAddress(0x0821a4cf)))
      return false;
  } else if (!depth) {
    switch (emeraldKey(pc)) {
    case 0x0821a265:
    case 0x0821a272:
    case 0x0821a27c:
    case 0x0821a285:
    case 0x0821a287:
    case 0x0821a289:
    case 0x0821a28a:
    case 0x0821a2c0:
    case 0x0821a2d5:
    case 0x0821a30a:
    case 0x0821a437:
    case 0x0821a444:
    case 0x0821a44e:
    case 0x0821a457:
    case 0x0821a459:
    case 0x0821a45b:
    case 0x0821a490:
    case 0x0821a4a5:
    case 0x0821a4da:
      break;
    default:
      return false;
    }
  } else
    return false;

  s->artist = true;
  s->category = c->byte(temporary + 10) / 3;
  if (c->byte(temporary + 32) != 1 || s->category >= 5 ||
      c->byte(temporary + 33) != 8u + s->category)
    return false;
  // The artist approaches with the back of the canvas facing us.
  s->covered = origin <= (east ? emeraldAddress(0x0821a459) : emeraldAddress(0x0821a287));
  s->species = c->half(temporary + 8);
  s->trainer = c->word(temporary + 4);
  s->personality = c->word(temporary);
  if (!s->species)
    return false;
  // Active local artist and player OBJ centres, including sub-tile steps.
  int x[2], y[2];
  unsigned seen = 0;
  for (unsigned o = 0x02037350; o < 0x02037590; o += 36) {
    if (!(c->byte(o) & 1) || c->byte(o + 4) >= 64)
      continue;
    unsigned id = c->byte(o + 8);
    if (id != 255 && id != (east ? 11 : 4))
      continue;
    unsigned sprite = 0x02020630 + 68 * c->byte(o + 4);
    unsigned j = id == 255;
    x[j] = (int16_t)c->half(sprite + 32);
    y[j] = (int16_t)c->half(sprite + 34);
    seen |= 1 << j;
  }
  if (seen == 3)
    s->distance = (abs(x[0] - x[1]) + abs(y[0] - y[1])) / 16.f;
  return true;
}

bool contestGalleryRead(ContestGalleryState *out) {
  const GameReadPort *c = gameReadFrame();
  if (!c || !out || !c->advanced || c->crc32 != emeraldCRC())
    return false;
  unsigned cb = c->word(0x030022c4);
  if (cb != emeraldAddress(field) && cb != emeraldAddress(0x0812fded) && cb != emeraldAddress(0x0812fe0d) && cb != emeraldAddress(resume) &&
      cb != emeraldAddress(0x080861cd) && cb != emeraldAddress(0x080860f5))
    return false;
  unsigned save = c->word(0x03005d8c);
  if ((save & 3) || save < 0x02000000 || save > 0x0203c000 || !gameLocked())
    return false;
  unsigned map = c->half(save + 4), layout = c->word(0x02037318);
  if (!((map == museum && layout == emeraldAddress(0x0842b484)) ||
        (map == lobby && layout == emeraldAddress(0x0842b78c))))
    return false;
  unsigned pc = c->word(script + 8), depth = c->byte(script);
  unsigned caller = c->word(script + 12);
  ContestGalleryState s = {.choice = -1, .held = c->half(0x030022ec)};
  if (map == museum ? !exhibit(c, save, pc, depth, caller, &s)
                    : !offer(c, pc, depth, caller, &s))
    return false;
  if (s.species > 411 || (s.species > 251 && s.species < 277))
    return false;

  // Only the suspended showcontestpainting command may own the black
  // setup/teardown callbacks. The resume pointer survives in the field.
  bool viewer =
      !depth && (map == museum ? pc == emeraldAddress(0x082199b1u) + 14 * s.category
                               : pc == emeraldAddress(0x0821a289) || pc == emeraldAddress(0x0821a45b));
  if (cb != emeraldAddress(field) || viewer) {
    if (!viewer || c->word(0x030022c8) != emeraldAddress(resume) ||
        c->word(script + 4) != emeraldAddress(0x08099ca9) || c->byte(script + 1) != 1)
      return false;
  } else if (c->byte(script + 1) != 2 && c->byte(script + 1) != 1) {
    return false;
  }

  s.fade = cb == emeraldAddress(field) ? (c->half(0x02037fd8) >> 6) & 31 : 16;
  if (s.fade > 16)
    return false;
  FieldDialogue d;
  if (depth && cb == emeraldAddress(field) && fieldDialogueRead(&d, s.text, sizeof s.text)) {
    s.speaking = d.choice == -1;
    s.waiting = d.waiting;
    s.ready = d.ready;
    s.choice = d.choice;
    if (d.choice >= 0 &&
        (pc != emeraldAddress(0x0827133b) || d.choice > 1 ||
         !menuText(c, emeraldAddress(0x085ee491), 7, s.answers, sizeof s.answers)))
      return false;
  } else {
    if (!viewer && !fieldDialogueVisible())
      return false;
    s.text[0] = 0;
  }
  *out = s;
  return true;
}
