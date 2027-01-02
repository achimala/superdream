#include "Edition.h"
#pragma once
#include "TrainerHill.h"

// Private to BattleReader.c. These IDs are local template numbers, not
// indices into gTrainers. Match the battle's allocated 24-byte name/class
// pair (081d5530, 081d5554) to the loaded course (081d56b0).
static bool hillTrainer(Core *c, unsigned save, unsigned id, BattleTrainer *t,
                        unsigned *record) {
  unsigned p = hillTrainerRecord(c, save, id);
  if (!p)
    return false;
  unsigned facility = byte(c, p + 11);
  *record = p;
  t->id = id;
  t->partySize = 3;
  t->portrait = byte(c, emeraldAddress(facilityPortraits) + facility);
  t->trainerClass = byte(c, emeraldAddress(facilityClasses) + facility);
  for (unsigned i = 0; i < 20; ++i)
    if (byte(c, emeraldAddress(femaleFacilities) + i) == facility)
      t->female = true;
  return t->trainerClass <= 65 && t->portrait <= 92 &&
         label(c, p, 11, t->name, sizeof t->name) &&
         label(c, emeraldAddress(classNames) + 13 * t->trainerClass, 13, t->className,
               sizeof t->className);
}

// 081d62cc selects three 44-byte entries per trainer. The level is scaled
// by the cartridge, so compare species and retain the live stats and moves.
static bool hillMember(Core *c, unsigned record, unsigned id, int slot,
                       int species) {
  unsigned index = byte(c, emeraldAddress(0x0862a698) + 3 * (id - 1) + slot);
  return index < 6 && half(c, record + 64 + index * 44) == (unsigned)species;
}
