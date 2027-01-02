#include "Edition.h"
// English Emerald (BPEE). Observe the local card constructed by the game,
// including its own capped statistics and its independent badge slots.
#include "GameRead.h"
#include "TrainerCard.h"
#include "PartyName.h"
#include "StartReturn.h"

static unsigned byte(const GameReadPort *c, unsigned a) { return c->byte(a); }
static unsigned half(const GameReadPort *c, unsigned a) { return c->half(a); }
static unsigned word(const GameReadPort *c, unsigned a) { return c->word(a); }

enum {
    mainCallback = 0x030022c4, cardInit = 0x080c2c81, cardMain = 0x080c2711,
    cardWindow = 0x02039ce8, returnToStart = 0x08086195,
    tasks = 0x03005e00, cardTask = 0x080c2761, flipTask = 0x080c4961,
    fadeIn = 8, front = 10, reverse = 11, toBack = 12, toFront = 13, fadeOut = 14
};

static unsigned localCard(const GameReadPort *c) {
    if (!c) return 0;
    unsigned callback = word(c, mainCallback);
    if (callback != emeraldAddress(cardMain) && callback != emeraldAddress(cardInit)) return 0;
    unsigned p = word(c, cardWindow);
    // The same callbacks also show another player's card in link modes.
    if (p < 0x02000000 || p > 0x02040000 - 0x7ca8 || (p & 3) ||
        word(c, p + 0x530) != emeraldAddress(returnToStart) || byte(c, p + 5)) return 0;
    return p;
}

bool trainerCardReturning(void) {
  const GameReadPort *c = gameReadFrame();
  return c && !word(c, cardWindow) && rebuildingStart(c, 4, emeraldAddress(cardTask));
}

bool trainerCardVisible(void) {
  return localCard(gameReadFrame()) != 0 || trainerCardReturning();
}

bool trainerCardRead(TrainerCardState *out, char trainer[32]) {
    const GameReadPort *c = gameReadFrame();
    unsigned p = localCard(c);
    if (!p || !out || !trainer)
      return false;
    // The complete local trainer record is already allocated before
    // the first tile uploads. Its badge flags are copied one tick later.
    bool loading = word(c, mainCallback) == emeraldAddress(cardInit);
    unsigned step = byte(c, 0x030026f8);
    if (loading && (step > 11 || !selectedStartAction(c, 4) || byte(c, p)))
      return false;
    if ((!loading || step) &&
        (word(c, tasks) != emeraldAddress(cardTask) || !byte(c, tasks + 4)))
      return false;

    unsigned card = p + 0x534, phase = byte(c, p), save = word(c, 0x03005d90);
    if (phase > fadeOut || phase == 9 || byte(c, card + 0x38) != 3 ||
        byte(c, card) > 1 || byte(c, card + 1) > 4 || byte(c, p + 8) > 1 ||
        save < 0x02000000 || save > 0x02040000 - 0x14 || (save & 3) ||
        !readPartyName(c, card + 0x30, 7, trainer)) return false;

    // Local play time keeps running while the card is open. The snapshot
    // at card+0x10 is the one the game would send to a link partner.
    unsigned hours = half(c, save + 14), minutes = byte(c, save + 16);
    TrainerCardState s = {
        .money = word(c, card + 0x24), .frame = word(c, 0x030022e0),
        .trainerID = half(c, card + 14), .caught = half(c, card + 12),
        .hours = hours > 999 ? 999 : hours, .minutes = minutes > 59 ? 59 : minutes,
        .debutHours = half(c, card + 6), .debutMinutes = half(c, card + 8),
        .debutSeconds = half(c, card + 10), .wins = half(c, card + 0x14),
        .losses = half(c, card + 0x16), .trades = half(c, card + 0x20),
        .blocks = half(c, card + 0x1e), .contests = half(c, card + 0x1c),
        .points = half(c, card + 0x62), .stars = byte(c, card + 1),
        .female = byte(c, card), .hasDex = byte(c, p + 10), .colon = !byte(c, p + 7),
        .back = byte(c, p + 8), .ready = phase == front || phase == reverse,
        .turning = phase == toBack || phase == toFront, .closing = phase == fadeOut
    };
    unsigned flags = 0;
    if (loading && !step) {
      unsigned world = word(c, 0x03005d8c);
      if ((world & 3) || world < 0x02000000 || world > 0x0203c000)
        return false;
      flags = world + 0x1270;
      s.hasDex = byte(c, flags + 0x861 / 8) & 2;
    }
    for (unsigned i = 0; i < 8; i++) {
      unsigned earned =
          flags ? (byte(c, flags + (0x867 + i) / 8) >> ((0x867 + i) % 8)) & 1
                : byte(c, p + 0x11 + i);
      if (earned > 1)
        return false;
      s.badges |= earned << i;
    }
    // The badge palette has the same white in all five ranks. The paper
    // palette changes with rank, even at full brightness.
    s.light = phase < fadeIn ? 0 : half(c, 0x05000062) & 31;
    if (s.turning) {
        // The scanline task holds at 77 while the other page is printed.
        // It is destroyed one frame before the main task accepts keys.
        for (unsigned i = 1; i < 16; i++) {
            unsigned task = tasks + 40 * i;
            if (!byte(c, task + 4) || word(c, task) != emeraldAddress(flipTask)) continue;
            unsigned height = half(c, task + 10);
            if (height > 77) return false;
            s.fold = height;
            break;
        }
    }
    *out = s;
    return true;
}
