// Verify emeraldPrinterIsPrintingFrom() stops before sound/pause commands,
// holds off quiet catch-up while a long SE or fanfare is actively playing, and
// resumes cleanly up to page or choice prompts without truncating audio cues.
#include "InstantDialogue.h"
#include <assert.h>
#include <string.h>

static uint8_t textBuf[128];
static unsigned bufBase = 0x02021fc4u;  // gStringVar4
static unsigned cursorAddr = 0x02021fc4u;
static unsigned active = 1;
static unsigned state = 0;  // RENDER_STATE_HANDLE_CHAR
static unsigned winId = 0;
static unsigned fontId = 1;
static unsigned callback2 = 0x08085e5du;
static unsigned se1Status = 0;
static unsigned se2Status = 0;
static unsigned se3Status = 0;
static unsigned fanfareCounter = 0;

static unsigned readByte(unsigned address) {
  if (address == 0x020201b0u + 4) return winId;
  if (address == 0x020201b0u + 5) return fontId;
  if (address == 0x020201b0u + 27) return active;
  if (address == 0x020201b0u + 28) return state;
  if (address >= bufBase && address < bufBase + sizeof(textBuf)) {
    return textBuf[address - bufBase];
  }
  return 0;
}

static unsigned readHalf(unsigned address) {
  if (address == 0x03000f4eu) return fanfareCounter;
  return readByte(address);
}

static unsigned readWord(unsigned address) {
  if (address == 0x020201b0u) return cursorAddr;
  if (address == 0x030022c4u) return callback2;
  if (address == 0x030075f4u) return se1Status;
  if (address == 0x03007634u) return se2Status;
  if (address == 0x03007804u) return se3Status;
  return 0;
}

static GameReadPort mockPort = {
    .advanced = true,
    .crc32 = 0x1f1c08fbu,
    .byte = readByte,
    .half = readHalf,
    .word = readWord,
};

static unsigned emeraldPrinterCursor(void) { return emeraldPrinterCursorFrom(&mockPort); }
static bool emeraldPrinterIsPrinting(void) { return emeraldPrinterIsPrintingFrom(&mockPort); }

static int quietSoundCues = 0;
static int normalSoundCues = 0;
static int quietFramesDuringSE = 0;
static int normalFramesDuringSE = 0;
static int seFramesRemaining = 0;
static bool pagePromptShown = false;
static bool choicePromptShown = false;

static void resetPrinter(const uint8_t *script, size_t len, unsigned base, unsigned cb2) {
  memset(textBuf, 0xff, sizeof(textBuf));
  memcpy(textBuf, script, len);
  bufBase = base;
  cursorAddr = base;
  active = 1;
  state = 0;
  winId = 0;
  fontId = 1;
  callback2 = cb2;
  se1Status = 0;
  se2Status = 0;
  se3Status = 0;
  fanfareCounter = 0;
  quietSoundCues = 0;
  normalSoundCues = 0;
  quietFramesDuringSE = 0;
  normalFramesDuringSE = 0;
  seFramesRemaining = 0;
  pagePromptShown = false;
  choicePromptShown = false;
}

// Simulate one GBA frame; `quiet` mirrors gameStepQuiet vs normal gameStep.
static void stepPrinter(bool quiet, int seDuration) {
  if (seFramesRemaining > 0) {
    if (quiet) quietFramesDuringSE++;
    else normalFramesDuringSE++;
    seFramesRemaining--;
    if (seFramesRemaining == 0) se1Status = 0;
  }
  if (!active || state != 0) return;
  uint8_t b = readByte(cursorAddr);
  if (b == 0xfc) {
    uint8_t cmd = readByte(cursorAddr + 1);
    if (cmd == 8 || cmd == 9 || cmd == 10 || cmd == 11 || cmd == 16 || cmd == 23 || cmd == 24) {
      if (quiet) quietSoundCues++;
      else normalSoundCues++;
      if (cmd == 16 && seDuration > 0) {
        se1Status = 0x00000001u;  // active SE1 track
        seFramesRemaining = seDuration;
      }
      cursorAddr += (cmd == 11 || cmd == 16) ? 4u : 2u;
      return;
    }
    cursorAddr += 2u;
    return;
  }
  if (b == 0xfa || b == 0xfb) {
    state = 1;  // RENDER_STATE_WAIT (page prompt)
    pagePromptShown = true;
    cursorAddr += 1u;
    return;
  }
  if (b == 0xff) {
    state = 5;  // Finished string -> choice prompt
    choicePromptShown = true;
    return;
  }
  cursorAddr += 1u;
}

// Mirror InstantDialogue.catchUp without any unconditional trailing quiet step.
static int runCatchUp(int seDuration) {
  int steps = 0;
  unsigned prev = emeraldPrinterCursor();
  int stalled = 0;
  while (steps < 96 && emeraldPrinterIsPrinting()) {
    stepPrinter(true, seDuration);
    steps++;
    unsigned cur = emeraldPrinterCursor();
    if (cur == prev) {
      stalled++;
      if (stalled >= 12) break;
    } else {
      prev = cur;
      stalled = 0;
    }
  }
  return steps;
}

int main(void) {
  // 1. Long PLAY_SE (0xFC 0x10) immediately followed by 10 chars of text (no WAIT_SE)
  //    and a page prompt (0xFA). None of the 6-frame effect may be truncated by quiet steps.
  const uint8_t longSeThenTextPage[] = {
      0xbb, 0xbc,              // "AB"
      0xfc, 0x10, 0x34, 0x00,  // EXT_CTRL_CODE_PLAY_SE (16)
      0xbd, 0xbe, 0xbf, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6,  // 10 chars immediately after SE
      0xfa,                    // CHAR_PROMPT_SCROLL (page prompt)
      0xff,
  };
  resetPrinter(longSeThenTextPage, sizeof(longSeThenTextPage), 0x02021fc4u, 0x08085e5du);
  assert(emeraldPrinterIsPrinting());
  assert(runCatchUp(6) == 2);
  assert(emeraldPrinterCursor() == 0x02021fc4u + 2);
  assert(!emeraldPrinterIsPrinting());
  assert(quietSoundCues == 0);

  // Normal frame triggers the 6-frame SE and advances cursor to the text right after it.
  stepPrinter(false, 6);
  assert(normalSoundCues == 1);
  assert(se1Status == 1 && seFramesRemaining == 6);
  assert(emeraldPrinterCursor() == 0x02021fc4u + 6);
  // Active SE must hold off quiet catch-up so the effect is never cut short!
  assert(!emeraldPrinterIsPrinting());
  assert(runCatchUp(6) == 0);
  assert(quietFramesDuringSE == 0);

  // Advance the 6 normal frames until the long effect finishes playing in real time.
  for (int f = 0; f < 6; ++f) {
    stepPrinter(false, 6);
    if (seFramesRemaining > 0) {
      assert(!emeraldPrinterIsPrinting());
      assert(runCatchUp(6) == 0);
    }
  }
  assert(normalFramesDuringSE == 6);
  assert(quietFramesDuringSE == 0);
  assert(se1Status == 0);
  assert(!pagePromptShown);
  // Once the effect completes, catch-up immediately finishes the remaining text to 0xFA.
  assert(emeraldPrinterIsPrinting());
  int remainder = runCatchUp(6);
  assert(remainder == 5);  // 4 remaining chars + 0xFA -> state=1
  assert(pagePromptShown);
  assert(state == 1);
  assert(quietSoundCues == 0 && quietFramesDuringSE == 0);

  // 2. Sound command (PLAY_BGM: 0xFC 0x0B) followed by choice prompt (0xFF).
  const uint8_t soundThenChoice[] = {
      0xc2, 0xc3,              // "HI"
      0xfc, 0x0b, 0x12, 0x00,  // EXT_CTRL_CODE_PLAY_BGM (11)
      0xac,                    // "?"
      0xff,                    // EOS -> choice prompt
  };
  resetPrinter(soundThenChoice, sizeof(soundThenChoice), 0x02021fc4u, 0x08085e5du);
  assert(runCatchUp(0) == 2);
  assert(quietSoundCues == 0 && !choicePromptShown && !emeraldPrinterIsPrinting());

  stepPrinter(false, 0);
  assert(normalSoundCues == 1);
  assert(emeraldPrinterIsPrinting());

  assert(runCatchUp(0) == 2);  // '?', 0xFF -> choice prompt
  assert(choicePromptShown && state == 5 && quietSoundCues == 0);

  // 3. SE2, SE3, and sFanfareCounter hold off quiet catch-up; paused channels do not.
  const uint8_t plainText[] = {0xbb, 0xbc, 0xbd, 0xff};
  resetPrinter(plainText, sizeof(plainText), 0x02021fc4u, 0x08085e5du);
  assert(emeraldPrinterIsPrinting());
  se2Status = 0x00000004u;
  assert(!emeraldPrinterIsPrinting());
  se2Status = 0x80000004u;  // paused SE2 track must not block
  assert(emeraldPrinterIsPrinting());
  se2Status = 0;
  se3Status = 0x00000001u;
  assert(!emeraldPrinterIsPrinting());
  se3Status = 0;
  fanfareCounter = 45;
  assert(!emeraldPrinterIsPrinting());
  fanfareCounter = 0;
  assert(emeraldPrinterIsPrinting());

  // 4. Battle buffer requires battle callback2; wrong callback returns false.
  const uint8_t battleText[] = {0xbb, 0xbc, 0xff};
  resetPrinter(battleText, sizeof(battleText), 0x02022e2cu, 0x08085e5du);
  assert(!emeraldPrinterIsPrinting());
  callback2 = 0x08038421u;
  assert(emeraldPrinterIsPrinting());

  // 5. All guarded pause/sound control codes halt quiet catch-up immediately;
  //    SHIFT_RIGHT (0x0D) and FILL_WINDOW (0x0F) remain unguarded layout codes.
  const uint8_t guarded[] = {8, 9, 10, 11, 16, 23, 24};
  for (size_t i = 0; i < sizeof(guarded); ++i) {
    uint8_t cmdBuf[4] = {0xfc, guarded[i], 0x01, 0x00};
    resetPrinter(cmdBuf, sizeof(cmdBuf), 0x02021fc4u, 0x08085e5du);
    assert(!emeraldPrinterIsPrinting());
  }
  const uint8_t layout[] = {0x0d, 0x0f};
  for (size_t i = 0; i < sizeof(layout); ++i) {
    uint8_t cmdBuf[4] = {0xfc, layout[i], 0x01, 0x00};
    resetPrinter(cmdBuf, sizeof(cmdBuf), 0x02021fc4u, 0x08085e5du);
    assert(emeraldPrinterIsPrinting());
  }

  // 6. Wrong ROM CRC disables catch-up.
  resetPrinter(plainText, sizeof(plainText), 0x02021fc4u, 0x08085e5du);
  mockPort.crc32 = 0;
  assert(!emeraldPrinterIsPrinting());
  assert(emeraldPrinterCursor() == 0);
  return 0;
}
