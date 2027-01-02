#include "Edition.h"
#pragma once
#include "GameRead.h"
#include "MatchCall.h"
#include "BagText.h"

// The two popups need only the selected record. Do not truncate a long
// directory to the eight rows understood by the directory view. English
// Emerald routes the remote Dex assessment through Match Call contact #1.
static bool birchRating(const GameReadPort *c, unsigned entry,
                        MatchCallState *s) {
  if (c->byte(entry) != 1 || c->half(entry + 2) != 1)
    return false;
  unsigned profile = c->word(emeraldAddress(0x086252a8) + 4);
  if (profile != emeraldAddress(0x08624df0) || c->half(profile + 2) != 0x119)
    return false;
  unsigned role = c->word(profile + 4), name = c->word(profile + 8);
  return role >= 0x08000000 && role <= 0x08ffffe0 && name >= 0x08000000 &&
         name <= 0x08ffffe0 && menuText(c, role, 32, s->role, sizeof s->role) &&
         menuText(c, name, 32, s->name, sizeof s->name);
}
