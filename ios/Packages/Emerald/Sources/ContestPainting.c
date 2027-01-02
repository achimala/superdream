#include "Edition.h"
#include "ContestPainting.h"
#include "BagText.h"

// BPEE: showcontestpainting (0809ae48) either copies a saved winner
// (0812fda8) or keeps the artist's temporary record (080def50).
// Wait for the display callback, after 0813010c expands the inscription.
// The record and string buffers both survive the return to the field.
bool contestPaintingRead(ContestPaintingState *out) {
  const GameReadPort *c = gameReadFrame();
  if (!c || !out || c->word(0x030022c4) != emeraldAddress(0x0812fdf9) ||
      c->word(0x030022c8) != emeraldAddress(0x080f8acd))
    return false;
  unsigned winner = c->word(0x030061c0);
  if (winner != 0x02039f3c)
    return false;

  unsigned preview = c->byte(winner + 32), slot = c->byte(winner + 33);
  unsigned species = c->half(winner + 8), style = c->byte(winner + 10);
  unsigned phase = c->byte(0x030011f0);
  if (preview > 1 || slot > 12 || (preview && slot < 8) || phase > 2 ||
      !species || (species > 251 && species < 277) || species > 411 ||
      style >= (slot < 8 ? 5 : 15))
    return false;

  // 081306cc: lobby records have a direct category. The museum and
  // artist use three title variants per category. 0812ffc8 accepts
  // fresh A/B edges only in state 1, after the palette fade completes.
  // The opening uses a fast fade from 31. Closing calls the normal
  // palette fade to 16 (0813003a). Normalize both to full darkness.
  unsigned level = (c->half(0x02037fd8) >> 6) & 31;
  *out =
      (ContestPaintingState){.species = species,
                             .personality = c->word(winner),
                             .trainer = c->word(winner + 4),
                             .category = slot < 8 ? style : style / 3,
                             .fade = phase == 0 ? (level + 1) / 2 : level,
                             .ready = phase == 1 && !(c->half(0x030022ec) & 3)};
  if (preview)
    return true;

  unsigned text = 0x02021fc4;
  for (unsigned i = 0; i < 96; ++i) {
    unsigned b = c->byte(text + i);
    if (b == 0xff)
      return menuText(c, text, i + 1, out->first, sizeof(out->first));
    if (b == 0xfe)
      return menuTextUntil(c, text, i + 1, out->first, sizeof(out->first), b) &&
             menuText(c, text + i + 1, 95 - i, out->second,
                      sizeof(out->second));
  }
  return false;
}
