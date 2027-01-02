#include "Edition.h"
// Private to Bag.c. The Pyramid uses its own ListMenu and SaveBlock2 stacks,
// but hands medicine and gifts to the same party tasks as the field Bag.
#pragma once

enum {
  pyramidRun = 0x081c501d,
  pyramidMenu = 0x0203cf2c,
  pyramidPosition = 0x0203cf30,
  pyramidChoose = 0x081c5bc9,
  pyramidMove = 0x081c68b1,
  pyramidClose = 0x081c5b4d,
  pyramidGrid = 0x081c5fe5,
  pyramidShort = 0x081c5f69,
  pyramidAmount = 0x081c64b5,
  pyramidResult = 0x081c65cd
};

// BPEE 1c4efc..1c4fb8. Reopening preserves both location and exit callback.
// The script special can open outside the floor and summit layouts.
static int pyramidRoute(const GameReadPort *c) {
  unsigned dest = word(c, pyramidPosition), layout = half(c, 0x0203732a);
  unsigned mode = byte(c, pyramidPosition + 4);
  if (mode == 3)
    return dest == emeraldAddress(0x080860c9) && word(c, 0x03005db0) == emeraldAddress(0x081b93c9)
               ? PyramidScript
               : 0;
  if (layout != 361 && layout != 378)
    return 0;
  if (mode == 0 && dest == emeraldAddress(fieldReturn))
    return PyramidField;
  if (mode == 2 && dest == emeraldAddress(0x081b41f1))
    return PyramidGive;
  if (mode == 1 && dest == emeraldAddress(0x08059d51) && word(c, 0x03005d60) == emeraldAddress(0x080598e1) &&
      word(c, 0x02024068) == 1 && byte(c, 0x0202406c) == 2 &&
      !(word(c, 0x02022fec) & 3) &&
      (byte(c, 0x02023064) == BattleChooseItem || !byte(c, 0x02023064)))
    return PyramidBattle;
  return 0;
}

static bool pyramidTeam(const GameReadPort *c) {
  if (word(c, callback) != emeraldAddress(runTeam))
    return false;
  int route = pyramidRoute(c);
  if (route != PyramidField && route != PyramidBattle)
    return false;
  unsigned id = half(c, bag + 40);
  if (!id || id >= 377 || half(c, emeraldAddress(itemTable) + id * 44 + 14) != id)
    return false;
  if (route == PyramidField && word(c, team + 4) == emeraldAddress(0x081c4f85))
    return !byte(c, team + 12) && byte(c, team + 15) == 5 &&
           half(c, team + 16) == id;
  bool battle = route == PyramidBattle;
  return word(c, team + 4) == emeraldAddress(returnBag) && byte(c, team + 12) == battle &&
         byte(c, team + 15) == 3 &&
         (battle ? word(c, emeraldAddress(itemTable) + 44 * id + 36) == emeraldAddress(0x080fe591)
                 : word(c, emeraldAddress(itemTable) + 44 * id + 28) == emeraldAddress(0x080fdea1));
}

// 1c5314 builds the list, 1c5562 draws quantities. Unlike normal pockets
// these are two parallel arrays indexed by the active challenge level.
static unsigned pyramidItem(const GameReadPort *c, unsigned index,
                            int *quantity) {
  unsigned save = word(c, 0x03005d90);
  if (index >= 10 || save < 0x02000000 || save > 0x0203f000)
    return 0;
  unsigned level = byte(c, save + 0xca9) & 3;
  if (level > 1)
    return 0;
  unsigned slot = level * 10 + index;
  unsigned id = half(c, save + 0xe2c + 2 * slot),
           stock = byte(c, save + 0xe54 + slot);
  if (!stock || stock > 99 || !id || id >= 377 ||
      half(c, emeraldAddress(itemTable) + 44 * id + 14) != id)
    return 0;
  if (quantity)
    *quantity = stock;
  return id;
}

// Giving away the last item in a stack leaves a hole until the list
// setup compacts the inventory. Preview the occupied stacks in that same
// order without ever modifying the save data.
static unsigned pyramidPreview(const GameReadPort *c, unsigned index,
                               int *quantity) {
  for (unsigned slot = 0; slot < 10; ++slot) {
    int amount;
    unsigned id = pyramidItem(c, slot, &amount);
    if (!id)
      continue;
    if (!index) {
      if (quantity)
        *quantity = amount;
      return id;
    }
    --index;
  }
  return 0;
}

// Only a live challenge controller may hand the battle off to the
// Pyramid inventory. The location record can outlive the entire fight.
typedef struct {
  PyramidRoute route;
  bool opening;
} PyramidTransfer;

static bool pyramidChallenge(const GameReadPort *c) {
  unsigned flags = word(c, 0x02022fec);
  if (!pyramidBattle(flags) || word(c, 0x02024068) != 1 ||
      byte(c, 0x0202406c) != 2)
    return false;
  unsigned save = word(c, 0x03005d8c);
  return save >= 0x02000000 && save <= 0x0203c000 && !(save & 3) &&
         pyramidRoster(c, flags, half(c, save + 4), word(c, 0x03000e48));
}

static PyramidTransfer pyramidTransfer(const GameReadPort *c, unsigned cb) {
  // A full Battle Bag in the lobby can open a toss-only list. The
  // script remains suspended through the final field callback reset.
  if ((cb == emeraldAddress(0x081c504d) || cb == emeraldAddress(0x080860c9) || cb == emeraldAddress(0x080860f5)) &&
      word(c, 0x03000e48) == emeraldAddress(0x08250e44) && byte(c, 0x03000f2c) &&
      byte(c, pyramidPosition + 4) == 3 &&
      word(c, pyramidPosition) == emeraldAddress(0x080860c9) &&
      (word(c, 0x03005db0) == emeraldAddress(0x081b93c9) ||
       (cb == emeraldAddress(0x080860f5) && !word(c, 0x03005db0))))
    return (PyramidTransfer){PyramidScript, cb == emeraldAddress(0x081c504d)};

  unsigned start = word(c, 0x03005df4);
  // Party > Item > Give opens the same stacks in a single-pick list.
  if (start == emeraldAddress(0x0809fbf1) && (cb == emeraldAddress(0x081c504d) || cb == emeraldAddress(0x081b41f1)) &&
      pyramidRoute(c) == PyramidGive && word(c, team + 4) == emeraldAddress(fieldReturn) &&
      !byte(c, team + 12))
    return (PyramidTransfer){PyramidGive, cb == emeraldAddress(0x081c504d)};

  if (start == emeraldAddress(0x0809fdf5) &&
      (half(c, 0x0203732a) == 361 || half(c, 0x0203732a) == 378)) {
    // The Start handler runs before the first position record is set.
    if (cb == emeraldAddress(0x081c4efd))
      return (PyramidTransfer){PyramidField, true};
    if (pyramidRoute(c) == PyramidField) {
      if (cb == emeraldAddress(0x081c504d) || cb == emeraldAddress(returnBag) ||
          (cb == emeraldAddress(0x081c4f85) && word(c, team + 4) == cb &&
           word(c, task) == emeraldAddress(closeTeam)))
        return (PyramidTransfer){PyramidField, true};
      if (cb == emeraldAddress(openUse) || cb == emeraldAddress(openTeam) ||
          (cb == emeraldAddress(openGive) && word(c, task) == emeraldAddress(pyramidClose)) ||
          (cb == emeraldAddress(fieldReturn) && word(c, task) == emeraldAddress(pyramidClose)) ||
          (cb == emeraldAddress(0x080860f5) &&
           (word(c, 0x03005db0) == emeraldAddress(0x080af6a5) ||
            word(c, 0x03005db0) == emeraldAddress(0x0809fa01) || word(c, task) == emeraldAddress(0x080ab161))))
        return (PyramidTransfer){PyramidField, false};
    }
  }
  if (!pyramidChallenge(c))
    return (PyramidTransfer){0};
  // For the first fade the destination and list task do not yet exist.
  if (cb == emeraldAddress(0x08038421) && word(c, 0x03005d60) == emeraldAddress(0x080598a5) &&
      byte(c, 0x02023064) == BattleChooseItem)
    return (PyramidTransfer){PyramidBattle, true};
  if (pyramidRoute(c) != PyramidBattle)
    return (PyramidTransfer){0};
  switch (emeraldKey(cb)) {
  case 0x081c504d:
  case returnBag:
    return (PyramidTransfer){PyramidBattle, true};
  case 0x081b89f1:
  case openTeam:
  case 0x08059d51:
  case 0x081b9141:
  case 0x08059d41:
  case 0x080a92f9:
  case 0x080a933d:
  case 0x08038421:
    return (PyramidTransfer){PyramidBattle, false};
  default:
    return (PyramidTransfer){0};
  }
}

// The saved row and scroll position are kept separately. Resolve the same
// ten stacks as the list while its windows and sprites are being created.
static bool pyramidEntering(const GameReadPort *c, BagMenuState *s) {
  s->count = 1;
  for (int i = 0; i < 10; ++i)
    if (pyramidItem(c, i, NULL))
      ++s->count;
  s->visible = s->count < 8 ? s->count : 8;
  s->first = half(c, pyramidPosition + 8);
  if (s->first > s->count - s->visible)
    s->first = s->count - s->visible;
  unsigned row = half(c, pyramidPosition + 6);
  s->cursor = s->first + (row < s->visible ? row : s->visible - 1);
  s->entry = s->pyramid == PyramidBattle ? BagEnteringBattle : BagEnteringField;
  s->ready = false;
  if (word(c, callback) == emeraldAddress(0x08038421)) {
    unsigned fade = (half(c, 0x02037fd8) >> 6) & 31;
    if (fade <= 16)
      s->lift = 16 - fade;
  }
  return true;
}

static bool pyramidActions(const GameReadPort *c, unsigned p, unsigned fn,
                           BagMenuState *s, uint8_t *actions) {
  unsigned table = word(c, p + 0x818), n = byte(c, p + 0x820);
  if (s->pyramid == PyramidField) {
    if (fn != emeraldAddress(pyramidGrid) || table != emeraldAddress(0x0861f308) || n != 4)
      return false;
  } else {
    if (fn != emeraldAddress(pyramidShort))
      return false;
    if (s->pyramid == PyramidScript) {
      if (table != emeraldAddress(0x0861f30c) || n != 2)
        return false;
    } else if (s->pyramid != PyramidBattle ||
               !((table == emeraldAddress(0x0861f30e) && n == 2) ||
                 (table == emeraldAddress(0x0861f310) && n == 1)))
      return false;
  }
  s->actionCount = n;
  s->actionCursor = byte(c, menu + 2);
  if ((unsigned)s->actionCursor >= n || byte(c, menu + 4) != n - 1 ||
      byte(c, menu + 5) != 4)
    return false;
  for (unsigned i = 0; i < n; i++) {
    // Translate the live action index to the existing Bag button vocabulary.
    switch (byte(c, table + i)) {
    case 0:
      actions[i] = 0;
      break;
    case 1:
      actions[i] = 1;
      break;
    case 2:
      actions[i] = 3;
      break;
    case 3:
      actions[i] = 4;
      break;
    case 4:
      actions[i] = 5;
      break;
    default:
      return false;
    }
  }
  return true;
}

static bool pyramidRead(const GameReadPort *c, BagMenuState *s,
                        uint8_t *actions) {
  unsigned p = word(c, pyramidMenu), fn = word(c, task);
  if (!s->pyramid || p < 0x02000000 || p > 0x02040000 - 0x98c ||
      !byte(c, task + 4))
    return false;
  if (fn == emeraldAddress(pyramidClose)) {
    s->departing = true;
    s->ready = false;
    return true;
  }
  unsigned list = listData(c);
  if (!list || word(c, list) != p + 0x824 || word(c, list + 4) != emeraldAddress(0x081c5461) ||
      word(c, list + 8) != emeraldAddress(0x081c5519) || word(c, 0x02020004) != 0x0f020e00)
    return false;
  // Rebuilding the rows after a commit spans several VBlanks. The old
  // task still runs while the game reuses string4 to format quantities.
  if ((fn == emeraldAddress(pyramidMove) && byte(c, p + 0x814) == 255) ||
      (fn == emeraldAddress(pyramidResult) && byte(c, string4) != byte(c, emeraldAddress(0x085e8ef9)))) {
    s->changing = true;
    s->ready = false;
    return true;
  }
  s->first = half(c, list + 24);
  s->cursor = s->first + half(c, list + 26);
  s->count = half(c, list + 12);
  s->visible = half(c, list + 14);
  if (s->count < 1 || s->count > 11 || s->count != byte(c, p + 0x821) ||
      s->visible != (s->count < 8 ? s->count : 8) ||
      s->first + s->visible > s->count || s->cursor >= s->first + s->visible)
    return false;
  if (fn == emeraldAddress(pyramidChoose))
    return byte(c, p + 0x814) == 255;
  if (fn == emeraldAddress(pyramidMove)) {
    unsigned from = byte(c, p + 0x814);
    unsigned id = pyramidItem(c, from, NULL);
    // Scrolling overwrites string4 with quantities. Expand the same ROM
    // prompt as 1c6834 using the source stack, even when it is offscreen.
    char prefix[32], suffix[32];
    if (s->pyramid == PyramidGive || from + 1 >= (unsigned)s->count || !id ||
        !menuTextUntil(c, emeraldAddress(0x085e8dfe), 10, prefix, sizeof(prefix), 0xfd) ||
        !menuText(c, emeraldAddress(itemTable) + 44 * id, 14, s->itemName,
                  sizeof(s->itemName)) ||
        !menuText(c, 0x085e8e09, 8, suffix, sizeof(suffix)))
      return false;
    snprintf(s->message, sizeof(s->message), "%s%s%s", prefix, s->itemName,
             suffix);
    s->moving = true;
    return true;
  }
  s->item = half(c, bag + 40);
  if (!s->item || s->item >= 377 ||
      !menuText(c, emeraldAddress(itemTable) + 44 * s->item, 14, s->itemName,
                sizeof(s->itemName)))
    return false;
  if (fn == emeraldAddress(printing) || fn == emeraldAddress(0x080fe441)) {
    // Battle boosts can already have consumed the final unit.
    if (s->pyramid == PyramidBattle &&
        word(c, emeraldAddress(itemTable) + 44 * s->item + 36) == emeraldAddress(0x080fe4b9)) {
      if (fn != emeraldAddress(printing)) {
        s->prompt = BagUsing;
        s->ready = false;
        return true;
      }
      if (word(c, afterPrint) != emeraldAddress(0x080fe409))
        return false;
    } else if (fn != emeraldAddress(printing) || (word(c, afterPrint) != emeraldAddress(0x081c6715) &&
                                  word(c, afterPrint) != emeraldAddress(0x081c66ed)))
      return false;
    bool ready = s->ready;
    if (word(c, 0x0202001c) != 0x1b0f0201 || !bagPrinted(c, s, false, 2))
      return false;
    if (!byte(c, 0x020201b0 + 36 * 2 + 27)) {
      s->waiting = true;
      s->ready = ready;
    }
    return true;
  }
  if (s->cursor != half(c, task + 10) || s->cursor + 1 >= s->count ||
      pyramidItem(c, s->cursor, &s->selectedQuantity) != s->item ||
      s->selectedQuantity != half(c, task + 12))
    return false;
  if (fn == emeraldAddress(pyramidGrid) || fn == emeraldAddress(pyramidShort))
    return pyramidActions(c, p, fn, s, actions);
  if (s->pyramid != PyramidField && s->pyramid != PyramidScript)
    return false;
  s->quantity = half(c, task + 24);
  if (s->quantity < 1 || s->quantity > s->selectedQuantity)
    return false;
  if (fn == emeraldAddress(pyramidAmount))
    return word(c, 0x02020028) == 0x05111801 && tossAmount(c, s);
  if (fn == emeraldAddress(yesNo) && word(c, 0x0203a138) == emeraldAddress(0x081c654d) &&
      word(c, 0x0203a13c) == emeraldAddress(0x081c63d1) && byte(c, menu + 4) == 1 &&
      byte(c, menu + 5) == 4 && byte(c, menu + 2) < 2) {
    s->choice = byte(c, menu + 2);
    s->prompt = BagTossConfirm;
  } else if (fn == emeraldAddress(pyramidResult)) {
    s->prompt = BagTossResult;
    s->waiting = true;
  } else
    return false;
  return menuText(c, string4, 96, s->message, sizeof(s->message));
}
