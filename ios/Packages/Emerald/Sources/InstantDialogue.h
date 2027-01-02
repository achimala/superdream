#pragma once
#include "GameRead.h"

// Inspect sTextPrinters[0] (0x020201b0) to detect pure character-printing state
// (RENDER_STATE_HANDLE_CHAR == 0) in field or battle without interfering with
// sound-effect waits, timed pauses, active SE/fanfare playback, or battle animations.
static inline unsigned emeraldPrinterCursorFrom(const GameReadPort *g) {
  if (!g || !g->advanced || g->crc32 != 0x1f1c08fbu) return 0;
  return g->word(0x020201b0u);
}

static inline bool emeraldTrackActive(unsigned status) {
  // MUSICPLAYER_STATUS_TRACK (0x0000FFFF) set and MUSICPLAYER_STATUS_PAUSE (0x80000000) clear.
  return (status & 0x0000ffffu) != 0 && (status & 0x80000000u) == 0;
}

// Mirror pokeemerald IsSEPlaying() / WaitFanfare() against BPEE IWRAM:
// gMPlayInfo_SE1 (0x030075f0), SE2 (0x03007630), SE3 (0x03007800), sFanfareCounter (0x03000f4e).
// Holding quiet catch-up while an SE or fanfare is actively playing prevents
// subsequent quiet frames from fast-forwarding and cutting short a cue that
// started on a normal frame when text immediately follows it.
static inline bool emeraldSoundEffectActiveFrom(const GameReadPort *g) {
  if (!g || !g->advanced || g->crc32 != 0x1f1c08fbu) return false;
  if (emeraldTrackActive(g->word(0x030075f4u))) return true;  // gMPlayInfo_SE1.status
  if (emeraldTrackActive(g->word(0x03007634u))) return true;  // gMPlayInfo_SE2.status
  if (emeraldTrackActive(g->word(0x03007804u))) return true;  // gMPlayInfo_SE3.status
  if (g->half && g->half(0x03000f4eu) != 0) return true;      // sFanfareCounter
  return false;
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
  if (emeraldSoundEffectActiveFrom(g)) return false;
  unsigned nextByte = g->byte(cur);
  if (nextByte == 0xfcu) {
    unsigned cmd = g->byte(cur + 1);
    if (cmd == 8 || cmd == 9 || cmd == 10 || cmd == 11 || cmd == 16 || cmd == 23 || cmd == 24)
      return false;
  }
  return true;
}
