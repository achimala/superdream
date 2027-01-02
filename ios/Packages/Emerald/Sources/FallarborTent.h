#include "Edition.h"
#pragma once

// BPEE. The tent calls the Frontier Arena's battle special, but switches
// facility tables. The 30 52-byte records end at the start of its mon pool.
enum {
  FallarborLobby = 0x0105,
  FallarborCorridor = 0x0205,
  FallarborRing = 0x0305,
  FallarborTrainers = 0x085df084,
  FallarborPool = 0x085df69c,
  FallarborCount = (FallarborPool - FallarborTrainers) / 52
};

static inline bool fallarborDesk(unsigned map, unsigned pc, unsigned back,
                                 unsigned mode, unsigned facility,
                                 unsigned level, unsigned limit) {
  return map == FallarborLobby && pc == emeraldAddress(0x082000a9) && back == emeraldAddress(0x080f94b9) &&
         mode == 0 && facility == 3 && level == 2 && limit == 3;
}

// Nested scripts observed during replacement and end-of-turn processing.
// Only their instruction boundaries, never an address range.
static inline bool fallarborNested(unsigned flags, unsigned map, unsigned pc) {
  if (flags != 0x4000c || map != FallarborRing)
    return false;
  switch (emeraldKey(pc)) {
  case 0x082db444:
  case 0x082db44b:
  case 0x082db44e:
  case 0x082db451:
  case 0x082db45c:
  case 0x082db45f:
  case 0x082db462:
  case 0x082db46b:
  case 0x082db46d:
  case 0x082db46f:
    return true;
  default:
    return false;
  }
}
