#include "Edition.h"
#pragma once

enum { recoveryReceipt = 0x08161725 };

// Field party action 10 shares the secondary cursor with Switch, but
// never exchanges party records. Both recovery moves use these same tasks.
static int recoveryPanel(const GameReadPort *c, PartyMenuState *out, int count,
                         int donor, unsigned fn, char *prompt) {
  int target = byte(c, menu + 14);
  if (donor >= count || (target >= count && target != 7))
    return hidden;

  *out = (PartyMenuState){.count = count, .selected = donor, .cursor = target};
  // The receipt resets the action and commits the cursor one frame
  // before handing control back to the ordinary roster.
  if (byte(c, menu + 15) != 10)
    return byte(c, menu + 15) == 0 && donor == target ? changing : hidden;
  if (fn == emeraldAddress(handleActions) || fn == emeraldAddress(handleRoster)) {
    // The action sheet is retired one frame before roster input resumes.
    out->ready = fn == emeraldAddress(handleRoster) && canPress(c);
    return menuText(c, text, 96, prompt, 256) ? targetingHP : hidden;
  }
  if (target >= count)
    return hidden;
  if (fn == emeraldAddress(0x08161785) || fn == emeraldAddress(recoveryReceipt)) {
    // Refusal returns to targeting. The receipt returns to normal browsing.
    out->selected = target;
    out->ready = canPress(c);
    return message(c, false, false, prompt);
  }

  // The common HP task also runs for medicine. Its continuation identifies
  // the leg, including the single frame before it starts the next task.
  // Read the actual changing HP through partyEntryRead on every frame.
  unsigned next = word(c, task + 36);
  if (donor == target || (fn != emeraldAddress(0x081b1e61) && fn != next))
    return hidden;
  if (next == emeraldAddress(0x0816166d) && half(c, task + 16) == donor)
    return donatingHP;
  if (next == emeraldAddress(0x081616c1) && half(c, task + 16) == target)
    return receivingHP;
  return hidden;
}
