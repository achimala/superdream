#include "Edition.h"
#pragma once
#include <stdbool.h>
#include "Verdanturf.h"

// BPEE local singles and doubles. The Palace shares the Frontier trainer pool
// and three-entry menu with the Tower, but has its own scripts and controller.
enum {
  BattlePalaceSingle = 0x2000c,
  BattlePalaceDouble = 0x2000d,
  BattlePalaceRoom = 0x181a
};
enum { PalaceMaven = 0x3fe, PalaceMavenTrainer = 807 };

static inline bool palaceBattle(unsigned flags) {
  return flags == BattlePalaceSingle || flags == BattlePalaceDouble;
}

// The same command that opens a move list elsewhere remains pending while
// the Palace controller decides. The selection byte belongs to this battler.
static inline bool palaceDecision(unsigned controller, unsigned main,
                                  unsigned state) {
  return controller == emeraldAddress(0x0805c159) && main == emeraldAddress(0x0803be75) && state == 3;
}

static inline bool palaceRoster(unsigned flags, int origin, unsigned trainer,
                                unsigned size, unsigned pool) {
  if (origin == VerdanturfCourt)
    return flags == BattlePalaceSingle && size == 3 && trainer < 30 &&
           pool == emeraldAddress(VerdanturfTrainers);
  if (!palaceBattle(flags) || origin != BattlePalaceRoom || size != 3)
    return false;
  return trainer < 300 ||
         (flags == BattlePalaceSingle && trainer == PalaceMaven);
}

static inline bool palaceDesk(unsigned map, unsigned pc, unsigned back,
                              unsigned mode, unsigned facility, unsigned level,
                              unsigned limit) {
  return map == 0x161a && pc == emeraldAddress(0x0824da4e) && back == emeraldAddress(0x080f94b9) && mode <= 1 &&
         facility == 2 && level <= 1 && limit == 3;
}
