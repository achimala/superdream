#include "Edition.h"
#pragma once
#include <stdbool.h>

// English rev 0. The tent runs the Palace single controller, but selects a
// different array of 30 facility records. Check the live pool as well as
// the room before admitting an overlapping trainer ID.
enum {
  VerdanturfLobby = 0x0006,
  VerdanturfCorridor = 0x0106,
  VerdanturfCourt = 0x0206,
  VerdanturfTrainers = 0x085de610,
  FacilityTrainerPool = 0x0203bc88,
  VerdanturfPlace = 0x085a0b57
};

static inline bool verdanturfDesk(unsigned map, unsigned pc, unsigned back,
                                  unsigned mode, unsigned facility,
                                  unsigned level, unsigned limit) {
  return map == VerdanturfLobby && pc == emeraldAddress(0x0820191b) && back == emeraldAddress(0x080f94b9) &&
         mode == 0 && facility == 2 && level == 1 && limit == 3;
}

// Returns the absolute row, or -1 outside the active seven-entry board.
int verdanturfRules(char *labels);
