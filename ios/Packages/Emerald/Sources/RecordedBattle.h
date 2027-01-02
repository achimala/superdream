#include "Edition.h"
#pragma once
#include "BattleReader.h"

// BPEE 0. At 080c5970 the pass saves its Start return and pointer
// position outside its allocation before freeing it to load the record.
enum {
  recordPass = 0x02039cf8,
  recordReturn = 0x0203c7b0,
  recordResume = 0x080c58d5,
  recordRestore = 0x08185ab1,
  recordIdle = 0x08189949,
  recordDispatch = 0x08189969,
  recordPrint = 0x0818a221
};

// The field map belongs to the viewer. Both stages need the original
// court for lighting and effects. Size is per trainer (two each in Multi).
typedef struct {
  int row, court, size;
} RecordVenue;

static inline RecordVenue recordVenue(unsigned flags) {
  switch (flags) {
  case BattleRecorded | BattleTowerMulti:
    return (RecordVenue){0, BattleTowerMultiRoom, 2};
  case BattleRecorded | BattleTowerSingle | 1:
    return (RecordVenue){0, BattleTowerRoom, 4};
  case BattleRecorded | BattleTowerSingle:
    return (RecordVenue){0, BattleTowerRoom, 3};
  case BattleRecorded | BattleDomeSingle | 1:
  case BattleRecorded | BattleDomeSingle:
    return (RecordVenue){1, BattleDomeRoom, 2};
  case BattleRecorded | BattlePalaceDouble:
  case BattleRecorded | BattlePalaceSingle:
    return (RecordVenue){2, BattlePalaceRoom, 3};
  case BattleRecorded | BattleArenaSingle:
    return (RecordVenue){3, BattleArenaRoom, 3};
  case BattleRecorded | BattleFactorySingle | 1:
  case BattleRecorded | BattleFactorySingle:
    return (RecordVenue){4, BattleFactoryRoom, 3};
  default:
    return (RecordVenue){-1, -1, 0};
  }
}

// Nested ability message observed during a recorded rental switch-in.
// Pause, print, wait for the printer and end the nested script.
static inline bool recordMessage(unsigned flags, unsigned pc) {
  return (flags & BattleRecorded) && (pc == emeraldAddress(0x082db452) || pc == emeraldAddress(0x082db455) ||
                                      pc == emeraldAddress(0x082db458) || pc == emeraldAddress(0x082db45b));
}

// An opponent can run out of reserves before the other three battlers.
// It is still their trainer who comes back on screen for this speech.
static inline bool recordSpeech(const BattleFrame *f, int id, int cmd) {
  if (f->count != 4 || !(f->flags & BattleRecorded) ||
      f->mainFunction != emeraldAddress(0x0803dcd9) || !(id & 1))
    return false;
  if (f->outcome == BattleWon)
    return id == 1 && f->script == emeraldAddress(0x082daab0) && cmd == BattleTrainerIn;
  return f->outcome == BattleLost && battleSplitSide(f->flags, 1) &&
         ((f->script == emeraldAddress(0x082da9e1) && cmd == BattleTrainerIn) ||
          (f->script == emeraldAddress(0x082daa03) && cmd == BattleTrainerOut));
}

static inline bool recordFromPass(const GameReadPort *c) {
  return c->word(recordPass) == emeraldAddress(0x08086195) &&
         c->word(recordReturn) == emeraldAddress(recordResume);
}

// 08185054 reads the next byte of the battler's 0x298-byte stream.
// The playback controller advances the cursor itself. The saved party
// count still describes the field party, even after both teams are loaded.
static inline bool recordStream(const GameReadPort *c, unsigned id) {
  return c->half(0x0203c794 + 2 * id) <= 0x298 &&
         c->byte(0x0203bd34 + 0x298 * id) != 0xff;
}

static inline bool recordPlaying(const GameReadPort *c) {
  unsigned flags = c->word(0x02022fec);
  unsigned a = c->half(0x02038bca);
  if (flags == (BattleRecorded | BattleTowerMulti)) {
    unsigned b = c->half(0x02038bcc), partner = c->half(0x02038bce);
    if (a >= 300 || b >= 300 || partner >= 300 || a == b || a == partner ||
        b == partner)
      return false;
  } else if (a >= 300 && a != 1022) {
    return false;
  }
  return recordFromPass(c) && c->word(0x030022c8) == emeraldAddress(recordRestore) &&
         c->byte(0x0203c7ac) == 2 && recordStream(c, 0) &&
         (!(flags & 1) || battleSplitSide(flags, 0) || recordStream(c, 2)) &&
         c->word(FacilityTrainerPool) == emeraldAddress(0x085d5acc);
}

// The recorded player consumes ChooseAction/Move/Party in its dispatch
// routine. The Palace also waits for its automatic choice without a cursor.
static inline bool recordCommand(unsigned fn, int cmd) {
  switch (emeraldKey(fn)) {
  case 0x081899b9:
    return cmd == BattleTrainerIntro;
  case recordIdle:
  case 0x08189a59:
  case 0x08189aa1:
  case 0x08189d41:
    return cmd == BattleThrowMon;
  case 0x0818a0a5:
    return cmd == BattleHealthBar;
  // Return handler at 0818bbe8 installs these in sequence.
  case 0x0818bc79:
  case 0x0818a1b1:
    return cmd == BattleReturn;
  case 0x0818a115:
    return cmd == BattleFaintAnimation;
  case recordPrint:
    return cmd == BattlePrint || cmd == BattlePrintSelection;
  case 0x0818a239:
    return cmd == BattleHitAnimation;
  case 0x0818a2b5:
  case 0x0818a329:
  case 0x0818a37d:
  case 0x0818a471:
    return cmd == BattleSwitchIn;
  case 0x0818a58d:
    return cmd == BattleStatusIcon || cmd == BattleStatusAnimation;
  case 0x0818a5bd:
    return cmd == BattleAnimation;
  case 0x0818c49d:
    return cmd == BattleChooseAction;
  case 0x0818c2b9:
    return cmd == BattleAnimateMove;
  case 0x0818cdf5:
    return cmd == BattlePartySummary;
  default:
    return false;
  }
}

// The launch task counts down before installing the battle loader. Hand
// off as soon as the live copies exist, even if a later frame is unreadable.
enum { RecordOff, RecordLoading, RecordReturning, RecordOpening };
static inline int recordTransit(const GameReadPort *c, unsigned cb,
                                unsigned *remaining) {
  // One VBlank can interrupt the load after the pass frees its storage
  // but before the record callback has been installed.
  if (cb == emeraldAddress(0x080c5935) && !c->word(0x02039cec) &&
      c->word(recordPass) == emeraldAddress(0x08086195) && c->word(0x03005e00) == emeraldAddress(0x080a9179))
    return RecordOpening;
  if (cb == emeraldAddress(recordResume) && recordFromPass(c) && !c->word(0x02022fec))
    return RecordReturning;
  if (recordVenue(c->word(0x02022fec)).row < 0 || !recordFromPass(c))
    return RecordOff;
  if (cb == emeraldAddress(0x08185e8d) && c->word(0x03005e00) == emeraldAddress(0x08185b1d) &&
      c->byte(0x03005e04)) {
    unsigned ticks = c->half(0x03005e08);
    if (ticks && ticks <= 128) {
      *remaining = ticks;
      return RecordLoading;
    }
  }
  if (c->word(0x030022c8) != emeraldAddress(recordRestore))
    return RecordOff;
  if (cb == emeraldAddress(0x080384e5) || cb == emeraldAddress(recordRestore))
    return RecordReturning;
  if (cb == emeraldAddress(0x08036761) || cb == emeraldAddress(0x08036fad) ||
      (cb == emeraldAddress(0x08037459) &&
       c->word(0x02022fec) == (BattleRecorded | BattleTowerMulti)))
    return RecordLoading;
  if (cb == emeraldAddress(0x08038421) && recordPlaying(c)) {
    switch (emeraldKey(c->word(0x03005d04))) {
    case 0x08039ecd:
    case 0x0803abc1:
    case 0x0803ac35:
    case 0x0803ac85:
      return RecordLoading;
    }
  }
  return RecordOff;
}
