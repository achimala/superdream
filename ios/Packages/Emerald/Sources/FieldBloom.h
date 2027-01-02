#include "Edition.h"
#pragma once
#include "GameRead.h"

enum { BloomUseScent = 0x08159f11, BloomUseTeleport = 0x0817c8fd };

typedef enum {
  BloomIdle,
  BloomReturn,
  BloomCall,
  BloomPartner,
  BloomScent,
  BloomClear,
  BloomSpin,
  BloomRise,
  BloomLoad,
  BloomLand,
  BloomSettle
} BloomPhase;

typedef struct {
  BloomPhase phase;
  bool teleport;
  int species, x, z, face, graphic;
  float progress, height, opacity;
} BloomFrame;

bool fieldBloomRead(BloomFrame *out);

// Party's windows are already gone when the field loader runs. Retain
// the last noninteractive page only for the pending move callback or
// its first live task. The same loader also serves ordinary menu exits.
static inline bool bloomLeaving(const GameReadPort *c, unsigned cb) {
  if ((cb != emeraldAddress(0x080860c9) && cb != emeraldAddress(0x080860f5)) ||
      c->word(0x0203cec8) != emeraldAddress(0x080860c9) || c->byte(0x0203ced0))
    return false;
  unsigned move = c->word(0x0203ceec);
  if (move != emeraldAddress(BloomUseScent) && move != emeraldAddress(BloomUseTeleport))
    return false;
  if (c->word(0x03005db0) == emeraldAddress(0x081b5739))
    return true;
  for (unsigned t = 0x03005e00; t < 0x03006080; t += 40)
    if (c->byte(t + 4) == 1 && c->word(t) == emeraldAddress(0x081b5751))
      return true;
  return false;
}
