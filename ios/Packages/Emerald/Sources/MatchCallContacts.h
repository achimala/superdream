#include "Edition.h"
#pragma once
#include "MatchCall.h"
#include "BagText.h"
#include "BirchRating.h"

enum { contactTable = 0x086252a8 };

static bool matchLabel(const GameReadPort *c, unsigned p, char out[48]) {
  return p >= 0x08000000 && p <= 0x08ffffe0 && menuText(c, p, 32, out, 48);
}

static unsigned trainerRecord(const GameReadPort *c, unsigned rematch) {
  if (rematch >= 78)
    return 0;
  unsigned trainer = c->half(emeraldAddress(0x085500a4) + 16 * rematch);
  return trainer && trainer < 855 ? emeraldAddress(0x08310030) + 40 * trainer : 0;
}

// BPEE's Match Call list mixes rematch indices and special profiles.
// Profile types 2 and 5 reference a rematch trainer. Only type 5 has
// a name override, which can be null (e.g. gym leaders).
static bool matchContact(const GameReadPort *c, unsigned save, unsigned entry,
                         MatchCallRow *row) {
  unsigned id = c->half(entry + 2), rematch = id;
  if (c->byte(entry) == 1) {
    if (id >= 21)
      return false;
    row->id = id;
    if (id == 1) {
      MatchCallState birch = {0};
      if (!birchRating(c, entry, &birch))
        return false;
      strcpy(row->label, birch.name);
      strcpy(row->role, birch.role);
      return true;
    }
    unsigned p = c->word(emeraldAddress(contactTable) + 4 * id);
    if (p < emeraldAddress(0x08624d7c) || p > emeraldAddress(contactTable) - 16 || (p & 3))
      return false;
    unsigned type = c->byte(p);
    if (type == 0 || type == 4)
      return matchLabel(c, c->word(p + 4), row->role) &&
             matchLabel(c, c->word(p + 8), row->label);
    if ((type != 2 && type != 5) || !matchLabel(c, c->word(p + 8), row->role))
      return false;
    rematch = c->half(p + 4);
    if (type == 5 && c->word(p + 12) &&
        !matchLabel(c, c->word(p + 12), row->label))
      return false;
  } else {
    if (c->byte(entry))
      return false;
    row->id = 100 + id;
  }
  unsigned trainer = trainerRecord(c, rematch);
  if (!trainer)
    return false;
  // BPEE 081cbd0e draws the two-tile rematch marker via 081caebc.
  // Only rematch-backed profiles reach here, including name overrides.
  // The index is into SaveBlock1, independent of contact order and flags.
  row->rematch = c->byte(save + 0x9ca + rematch) != 0;
  if (!row->label[0] &&
      !menuText(c, trainer + 4, 12, row->label, sizeof(row->label)))
    return false;
  if (row->role[0])
    return true;
  unsigned cls = c->byte(trainer + 1);
  return cls <= 65 &&
         menuText(c, emeraldAddress(0x0830fcd4) + 13 * cls, 13, row->role, sizeof(row->role));
}
