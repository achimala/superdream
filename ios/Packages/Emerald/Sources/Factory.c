#include "Edition.h"
#include "Factory.h"
#include "BagText.h"
#include "PartyRoster.h"

enum {
  rentalMain = 0x0819a4c9,
  swapMain = 0x0819c7e1,
  rentPick = 0x0819b379,
  rentMenu = 0x0819b125,
  rentConfirm = 0x0819b02d,
  swapPick = 0x0819ce41,
  swapMenu = 0x0819cd35,
  swapConfirm = 0x0819cb1d,
  player = 0x020244ec,
  enemy = 0x02024744
};

static bool member(const GameReadPort *c, unsigned mon, int order,
                   FactoryMember *m) {
  unsigned id;
  // Both rental halls refresh portraits inside GetMonData. Use the same
  // verified full-record read as the Tent if VBlank splits a row update.
  if (growthData(c, mon, &id) < 0 && !slateportMemberSpecies(c, mon, &id))
    return false;
  if (!id || id > 411 || (id > 251 && id < 277))
    return false;
  unsigned types = emeraldAddress(0x083203cc) + 28 * id + 6;
  unsigned a = c->byte(types), b = c->byte(types + 1);
  *m = (FactoryMember){.identity = c->word(mon),
                       .species = id,
                       .order = order,
                       .level = c->byte(mon + 84),
                       .hp = c->half(mon + 86),
                       .maxHP = c->half(mon + 88),
                       .attack = c->half(mon + 90),
                       .defense = c->half(mon + 92),
                       .speed = c->half(mon + 94),
                       .specialAttack = c->half(mon + 96),
                       .specialDefense = c->half(mon + 98)};
  return m->level && m->level <= 100 && m->maxHP && m->hp <= m->maxHP &&
         a < 18 && b < 18 &&
         menuText(c, emeraldAddress(0x083185c8) + 11 * id, 11, m->name, 32) &&
         menuText(c, emeraldAddress(0x0831ae38) + 7 * a, 7, m->primary, 16) &&
         menuText(c, emeraldAddress(0x0831ae38) + 7 * b, 7, m->secondary, 16);
}

bool factoryBoardExit(bool rental) {
  const GameReadPort *c = gameReadFrame();
  if (!c || !factoryCorridor(c, rental))
    return false;
  unsigned cb = c->word(0x030022c4);
  // Summary takes over across two callbacks. Inspect only the live
  // task and phase, never the freed list of six boxed records.
  if (cb == (rental ? emeraldAddress(rentalMain) : emeraldAddress(swapMain)) || cb == emeraldAddress(0x081bfae5))
    return c->word(0x03005e28) == (rental ? emeraldAddress(0x0819ae09) : emeraldAddress(0x0819c90d)) &&
           c->byte(0x030026f8) <= 23;
  if (cb == emeraldAddress(0x080861b1))
    return c->word(0x030022cc) == (rental ? emeraldAddress(0x0819a4e5) : emeraldAddress(0x0819c7fd));
  return cb == emeraldAddress(0x080860f5) && !c->word(0x030022cc) && c->byte(0x030026f8) <= 3;
}

bool factoryRead(FactoryState *s, FactoryMember *members) {
  const GameReadPort *c = gameReadFrame();
  if (!c || !s || !members)
    return false;
  unsigned cb = c->word(0x030022c4);
  if ((cb != emeraldAddress(rentalMain) && cb != emeraldAddress(swapMain)) ||
      !factoryLocalChallenge(c, cb == emeraldAddress(rentalMain)))
    return false;
  bool rent = cb == emeraldAddress(rentalMain);
  unsigned p = c->word(rent ? 0x0300127c : 0x03001284);
  unsigned task = 0x03005e28, fn = c->word(task), phase = c->half(task + 8);
  unsigned animation = c->word(task - 40);
  bool crossing = !rent && fn == emeraldAddress(0x0819d9ed) && animation == emeraldAddress(0x0819d065);
  if (p < 0x02000000 || p > 0x02040000 - (rent ? 0x2b0 : 52) || (p & 3) ||
      !c->byte(task + 4) || !c->byte(task - 36) ||
      (!crossing && animation != (rent ? emeraldAddress(0x0819c69d) : emeraldAddress(0x0819cf55))))
    return false;

  bool pick = fn == (rent ? emeraldAddress(rentPick) : emeraldAddress(swapPick));
  bool actions = fn == (rent ? emeraldAddress(rentMenu) : emeraldAddress(swapMenu));
  bool confirm = fn == (rent ? emeraldAddress(rentConfirm) : emeraldAddress(swapConfirm));
  // The swap task closes the shutters before opening a menu or changing sides.
  // Never route touches while these tasks, the portrait or the fade are active.
  bool moving =
      rent ? fn == emeraldAddress(0x0819af69) || fn == emeraldAddress(0x0819ae09)
           : fn == emeraldAddress(0x0819d589) || fn == emeraldAddress(0x0819d9ed) || fn == emeraldAddress(0x0819d771) ||
                 fn == emeraldAddress(0x0819cc25) || fn == emeraldAddress(0x0819ccd5) || fn == emeraldAddress(0x0819c90d) ||
                 fn == emeraldAddress(0x0819cbdd) || fn == emeraldAddress(0x0819cc75) || fn == emeraldAddress(0x0819ca09);
  if (!pick && !actions && !confirm && !moving)
    return false;
  unsigned side = rent ? 0 : c->byte(p + 20), slot = c->byte(p + 3);
  unsigned limit = rent ? 6 : 4 + side;
  if (side > 1 || slot >= limit || c->byte(p + (rent ? 4 : 23)) != limit)
    return false;
  unsigned cursor = actions   ? c->byte(p)
                    : confirm ? c->byte(p + (rent ? 7 : 22))
                              : slot;
  if ((actions && (cursor > 2 || side || slot >= (rent ? 6 : 3))) ||
      (confirm && cursor > 1))
    return false;
  bool ready = ((pick && phase == 1) || (actions && phase == 3) ||
                (confirm && phase == 5)) &&
               !c->byte(p + (rent ? 0x2a0 : 48)) &&
               !(c->byte(0x02037fdb) & 128);
  *s = (FactoryState){.rental = rent,
                      .tent = c->half(c->word(0x03005d8c) + 4) ==
                              SlateportTentCorridor,
                      .opponent = side,
                      .actions = actions,
                      .confirm = confirm,
                      .quit = confirm && !rent && !c->byte(p + 32),
                      .ready = ready,
                      .slot = slot,
                      .cursor = cursor,
                      .outgoing = side ? (int)c->byte(p + 18) : -1};
  if (s->outgoing >= 3 ||
      (confirm && !rent && !s->quit && (!side || slot >= 3)))
    return false;

  // The side change runs across both tasks. During the name refresh in
  // phase 7, GetMonData can straddle a frame with the record unpacked.
  // Keep the last checked page inert until the new records are complete.
  if (crossing || (!rent && fn == emeraldAddress(0x0819d771) && phase == 7)) {
    s->changing = true;
    return true;
  }

  // Rental rows contain a one-based pick number and a full party record.
  // The swap commit at 0819c810 indexes the two live parties directly.
  unsigned orders = 0;
  for (unsigned i = 0; i < 6; ++i) {
    unsigned row = p + 16 + 108 * i, order = rent ? c->byte(row) : 0;
    if (order > 3 || (order && (orders & (1u << order))))
      return false;
    if (order)
      orders |= 1u << order;
    unsigned mon = rent    ? row + 4
                   : i < 3 ? player + 100 * i
                           : enemy + 100 * (i - 3);
    if (!member(c, mon, order, &members[i]))
      return false;
  }
  return !rent || (orders == 0 || orders == 2 || orders == 6 || orders == 14);
}
