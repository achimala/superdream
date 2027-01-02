// Verify emeraldPrinterIsPrintingFrom() stops before sound/pause commands and
// resumes cleanly up to page or choice prompts without consuming sound cues.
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

static unsigned readWord(unsigned address) {
  if (address == 0x020201b0u) return cursorAddr;
  if (address == 0x030022c4u) return callback2;
  return 0;
}

static GameReadPort mockPort = {
    .advanced = true,
    .crc32 = 0x1f1c08fbu,
    .byte = readByte,
    .half = readByte,
    .word = readWord,
};

static unsigned emeraldPrinterCursor(void) { return emeraldPrinterCursorFrom(&mockPort); }
static bool emeraldPrinterIsPrinting(void) { return emeraldPrinterIsPrintingFrom(&mockPort); }

static int quietSoundCues = 0;
static int normalSoundCues = 0;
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
  quietSoundCues = 0;
  normalSoundCues = 0;
  pagePromptShown = false;
  choicePromptShown = false;
}

// Simulate one GBA printer frame; `quiet` mirrors gameStepQuiet vs normal gameStep.
static void stepPrinter(bool quiet) {
  if (!active || state != 0) return;
  uint8_t b = readByte(cursorAddr);
  if (b == 0xfc) {
    uint8_t cmd = readByte(cursorAddr + 1);
    if (cmd == 8 || cmd == 9 || cmd == 10 || cmd == 11 || cmd == 16 || cmd == 23 || cmd == 24) {
      if (quiet) quietSoundCues++;
      else normalSoundCues++;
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
static int runCatchUp(void) {
  int steps = 0;
  unsigned prev = emeraldPrinterCursor();
  int stalled = 0;
  while (steps < 96 && emeraldPrinterIsPrinting()) {
    stepPrinter(true);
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
  // 1. Sound command (PLAY_SE: 0xFC 0x10 <se16>) followed by text and page prompt (0xFA).
  const uint8_t soundThenPage[] = {
      0xbb, 0xbc,              // "AB"
      0xfc, 0x10, 0x34, 0x00,  // EXT_CTRL_CODE_PLAY_SE
      0xbd, 0xbe,              // "CD"
      0xfa,                    // CHAR_PROMPT_SCROLL (page prompt)
      0xff,
  };
  resetPrinter(soundThenPage, sizeof(soundThenPage), 0x02021fc4u, 0x08085e5du);
  assert(emeraldPrinterIsPrinting());
  int firstBurst = runCatchUp();
  assert(firstBurst == 2);
  assert(emeraldPrinterCursor() == 0x02021fc4u + 2);
  assert(!emeraldPrinterIsPrinting());
  assert(quietSoundCues == 0);
  assert(!pagePromptShown);

  // Normal playback consumes the sound cue with audio intact.
  stepPrinter(false);
  assert(normalSoundCues == 1);
  assert(quietSoundCues == 0);
  assert(emeraldPrinterCursor() == 0x02021fc4u + 6);
  assert(emeraldPrinterIsPrinting());

  // Next catch-up prints remaining text and stops at the page prompt.
  int secondBurst = runCatchUp();
  assert(secondBurst == 3);  // 'C', 'D', 0xFA -> state=1
  assert(pagePromptShown);
  assert(state == 1);
  assert(!emeraldPrinterIsPrinting());
  assert(quietSoundCues == 0);

  // 2. Sound command (PLAY_BGM: 0xFC 0x0B <bgm16>) followed by choice prompt (0xFF).
  const uint8_t soundThenChoice[] = {
      0xc2, 0xc3,              // "HI"
      0xfc, 0x0b, 0x12, 0x00,  // EXT_CTRL_CODE_PLAY_BGM
      0xac,                    // "?"
      0xff,                    // EOS -> choice prompt
  };
  resetPrinter(soundThenChoice, sizeof(soundThenChoice), 0x02021fc4u, 0x08085e5du);
  assert(runCatchUp() == 2);
  assert(quietSoundCues == 0);
  assert(!choicePromptShown);
  assert(!emeraldPrinterIsPrinting());

  stepPrinter(false);
  assert(normalSoundCues == 1);
  assert(emeraldPrinterIsPrinting());

  assert(runCatchUp() == 2);  // '?', 0xFF -> choice prompt
  assert(choicePromptShown);
  assert(state == 5);
  assert(quietSoundCues == 0);

  // 3. Battle buffer requires battle callback2; wrong callback returns false.
  const uint8_t battleText[] = {0xbb, 0xbc, 0xff};
  resetPrinter(battleText, sizeof(battleText), 0x02022e2cu, 0x08085e5du);
  assert(!emeraldPrinterIsPrinting());
  callback2 = 0x08038421u;
  assert(emeraldPrinterIsPrinting());

  // 4. All guarded pause/sound control codes halt quiet catch-up immediately.
  const uint8_t guarded[] = {8, 9, 10, 11, 16, 23, 24};
  for (size_t i = 0; i < sizeof(guarded); ++i) {
    uint8_t cmdBuf[4] = {0xfc, guarded[i], 0x01, 0x00};
    resetPrinter(cmdBuf, sizeof(cmdBuf), 0x02021fc4u, 0x08085e5du);
    assert(!emeraldPrinterIsPrinting());
  }

  // 5. Wrong ROM CRC disables catch-up.
  resetPrinter(soundThenPage, sizeof(soundThenPage), 0x02021fc4u, 0x08085e5du);
  mockPort.crc32 = 0;
  assert(!emeraldPrinterIsPrinting());
  assert(emeraldPrinterCursor() == 0);
  return 0;
}
