#include "Edition.h"
// Private to Storage.c. BPEE's box input dispatcher (080CF0CC) uses
// pc+21ff to choose normal, extend (A held), or move rectangle input.
#include "PartyRoster.h"

enum { groupState = 0x02039d80, boxInput = 0x21ff };

static bool groupTask(const GameReadPort *c, unsigned p, unsigned stage) {
  if (byte(c, p + 1) != 2 || byte(c, position) || byte(c, position + 5) != 1)
    return false;
  unsigned g = word(c, groupState);
  if (!ram(g, 20 + 30 * 80))
    return false;
  unsigned input = byte(c, p + boxInput), op = byte(c, g);
  // 080D01D0 sets the animation command. BG0 is temporarily disabled
  // while opening or removing the selection, including single pickup.
  if (stage == 9)
    return (input == 1 && op == 2) || (input == 2 && op == 4);
  if (stage == 8)
    return input == 0 && op == 1;
  if (stage == 7 && input == 0)
    return op == 5;
  return (stage == 7 || stage == 0) && input == 1 && op == 0;
}

static bool groupBounds(const GameReadPort *c, unsigned p, StorageState *s) {
  unsigned input = byte(c, p + boxInput);
  if (!input)
    return true;
  unsigned g = word(c, groupState);
  if (s->option != 2 || !s->quick || s->area || input > 2 ||
      (input == 1 && s->carrying) || !ram(g, 20 + 30 * 80))
    return false;
  unsigned op = byte(c, g);
  if (input == 1 ? (op != 0 && op != 2) : (op != 3 && op != 4))
    return false;
  unsigned x = byte(c, g + 2), y = byte(c, g + 3);
  unsigned u = byte(c, g + 4), v = byte(c, g + 5);
  if (x >= 6 || u >= 6 || y >= 5 || v >= 5)
    return false;
  unsigned w = (x > u ? x - u : u - x) + 1, h = (y > v ? y - v : v - y) + 1;
  unsigned left = x < u ? x : u, top = y < v ? y : v;
  if (input == 2) {
    // 080CF448 sets the single carry bit only for an occupied corner.
    // The rectangle handler still owns the entire clipboard.
    s->carrying = true;
    // 080D08D0 normalizes the rectangle before copying the records.
    left = byte(c, g + 8);
    top = byte(c, g + 9);
    if (w * h == 1 || left + w > 6 || top + h > 5 || byte(c, g + 10) != w ||
        byte(c, g + 11) != h)
      return false;
    u = left + (u > x ? w - 1 : 0);
    v = top + (v > y ? h - 1 : 0);
  } else {
    // Only A-held navigation is valid while extending the selection.
    s->ready = false;
  }
  if (u + 6 * v != s->slot)
    return false;
  s->groupStart = left + 6 * top;
  s->groupWidth = w;
  s->groupHeight = h;
  return true;
}

// The group loses its individual OBJ sprites at pickup. Read only the
// packed BoxPokemon records copied by 080D095E, including gaps.
static bool groupCells(const GameReadPort *c, unsigned p, StorageCell *cells) {
  StorageState s = {.option = byte(c, p + 1),
                    .area = byte(c, position),
                    .slot = byte(c, position + 1),
                    .quick = byte(c, position + 5),
                    .carrying = byte(c, position + 2)};
  if (!groupBounds(c, p, &s))
    return false;
  bool occupied = false;
  unsigned record = word(c, groupState) + 20;
  for (int y = 0; y < s.groupHeight; ++y) {
    for (int x = 0; x < s.groupWidth; ++x, record += 80) {
      if (!(byte(c, record + 19) & 2))
        continue;
      StorageCell *cell = cells + s.groupStart + y * 6 + x;
      unsigned species = 412;
      if (byte(c, record + 19) & 4) {
        if (!label(c, emeraldAddress(textEgg), cell->movingName, sizeof(cell->movingName)))
          return false;
      } else if (growthData(c, record, &species) < 0 || !species ||
                 species > 411 || !monName(c, record, cell->movingName))
        return false;
      occupied = true;
      cell->movingSpecies = species;
      cell->movingMarks = byte(c, record + 27) & 15;
    }
  }
  return occupied;
}
