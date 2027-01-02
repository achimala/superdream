#pragma once
#include "GameRead.h"

// Inspect sTextPrinters[0] (0x020201b0) to detect pure character-printing state
// (RENDER_STATE_HANDLE_CHAR == 0) in field or battle without interfering with
// sound-effect waits, timed pauses, or battle animations.
static inline unsigned emeraldPrinterCursorFrom(const GameReadPort *g) {
  if (!g || !g->advanced || g->crc32 != 0x1f1c08fbu) return 0;
  return g->word(0x020201b0u);
}

static inline bool emeraldPrinterIsPrintingFrom(const GameReadPort *g) {
  if (!g || !g->advanced || g->crc32 != 0x1f1c08fbu) return false;
  enum { kPrinter = 0x020201b0u, kStringVar4 = 0x02021fc4u };
  if (g->byte(kPrinter + 27) != 1) return false;
  if (g->byte(kPrinter + 28) != 0) return false;
  if (g->byte(kPrinter + 4) != 0 || g->byte(kPrinter + 5) != 1) return false;
  unsigned cur = g->word(kPrinter);
  bool inFieldBuf = (cur >= kStringVar4 && cur < kStringVar4 + 1000u);
  bool inBattleBuf = (cur >= 0x02022e2cu && cur < 0x02022e2cu + 360u &&
                      g->word(0x030022c4u) == 0x08038421u);
  if (!inFieldBuf && !inBattleBuf) return false;
  unsigned nextByte = g->byte(cur);
  if (nextByte == 0xfcu) {
    unsigned cmd = g->byte(cur + 1);
    if (cmd == 8 || cmd == 9 || cmd == 10 || cmd == 11 || cmd == 16 || cmd == 23 || cmd == 24)
      return false;
  }
  return true;
}
