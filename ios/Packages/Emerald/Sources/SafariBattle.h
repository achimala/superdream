#include "Edition.h"
// Private to BattleReader.c. English Emerald's Safari trainer has a controller
// and execution bit but no battle mon. Never borrow a party member for it.
static bool safariPlayer(Core *c, BattleFrame *f) {
  if (!battleSafariMap(f->origin))
    return false;
  if (byte(c, absent) || byte(c, positions) || half(c, battleMons))
    return false;
  // Decremented by the ball action (literal 0803f03c), tested by the
  // failure script at 082dbdea. Zero is live during the last throw.
  f->safariBalls = byte(c, 0x0203a04c);
  if (f->safariBalls > 30)
    return false;
  BattleBattler *b = &f->battlers[0];
  b->slot = b->partyIndex = b->stringID = b->animation = b->shownHP = -1;
  b->command = BattleIdle;
  unsigned fn = b->controller = word(c, controllers);
  if (!(f->executing & 1))
    return fn == emeraldAddress(0x08159389);
  int cmd = b->command = byte(c, bufferA);
  switch (emeraldKey(fn)) {
  case 0x0815955d:
    return cmd == BattleTrainerIntro && f->mainFunction == emeraldAddress(0x0803af81);
  case 0x081595ad:
    return cmd == BattleThrowMon && f->mainFunction == emeraldAddress(0x0803b629);
  case 0x08159595:
    // A full party and PC reject the throw inside action selection.
    // BPEE dispatches the selection printer and waits for A/B before
    // restoring the grid. There is no capture or ball deduction.
    b->stringID = half(c, bufferA + 2);
    if (cmd == BattlePrintSelection) {
      if (f->mainFunction != emeraldAddress(0x0803be75) || f->outcome || f->executing != 1 ||
          word(c, scriptPC) != emeraldAddress(0x082dab14) || b->stringID != 344 ||
          byte(c, playerCount) != 6)
        return false;
    } else if (cmd != BattlePrint)
      return false;
    f->printerOwner = 0;
    return true;
  case 0x08159a55: // drawing the grid, not yet accepting keys
  case 0x081593d9:
    return cmd == BattleChooseAction && f->mainFunction == emeraldAddress(0x0803be75) &&
           !f->outcome && f->safariBalls &&
           (fn == emeraldAddress(0x08159a55) ||
            cursor(f, BattleActionCursor, 0, byte(c, actions), 4));
  case 0x08159661:
  case 0x08159699: // fades around the separate case callback
    return cmd == BattleChooseItem && f->mainFunction == emeraldAddress(0x0803be75);
  case 0x08159625:
    b->argument = byte(c, bufferA + 1);
    return cmd == BattleThrowBall && b->argument <= 4 &&
           f->script == (b->argument == 4 ? emeraldAddress(0x082dbd84) : emeraldAddress(0x082dbdd4));
  case 0x081596d5:
    b->animation = byte(c, bufferA + 1);
    return cmd == BattleAnimation && b->animation == 4 &&
           f->script == emeraldAddress(0x082dbeda);
  default:
    return false;
  }
}

#include "BagText.h"

// 08159a94 draws this ROM string in two columns (CLEAR_TO 56).
static bool safariMenu(Core *c, BattleFrame *f) {
  const unsigned size = sizeof(f->safariActions[0]);
  return menuTextUntil(c, emeraldAddress(0x085cca54), 5, f->safariActions[0], size, 0xfc) &&
         menuTextUntil(c, 0x085cca5b, 6, f->safariActions[1], size, 0xfe) &&
         menuTextUntil(c, 0x085cca61, 8, f->safariActions[2], size, 0xfc) &&
         menuText(c, 0x085cca6b, 4, f->safariActions[3], size);
}

// The case name occupies five glyphs, also present in the ROM action grid.
static bool safariBlock(Core *c, unsigned end, BattleFrame *f, size_t *used) {
  if (end < displayed + 5)
    return false;
  for (unsigned i = 0; i < 5; ++i)
    if (byte(c, end - 5 + i) != byte(c, 0x085cca5b + i))
      return false;
  if (!menuTextUntil(c, 0x085cca5b, 6, f->text + *used, sizeof(f->text) - *used,
                     0xfe))
    return false;
  *used += strlen(f->text + *used);
  return true;
}
