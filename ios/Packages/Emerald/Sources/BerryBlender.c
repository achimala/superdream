#include "Edition.h"
#include "BerryBlender.h"
#include "Bag.h"
#include "BagText.h"
#include "PartyName.h"

// English Emerald. The pre-game and final callbacks are shared with cable play.
// Require the NPC lobby, local player count and no connected link players.
enum {
  openGame = 0x0807fa81,
  intro = 0x0807fac9,
  runBag = 0x081aad5d,
  loadBag = 0x081aad8d,
  returnBag = 0x081ad40d,
  openTag = 0x08177c15,
  loadTag = 0x08177c85,
  bag = 0x0203ce54,
  fromBag = 0x0807ffa5,
  setup = 0x080808d5,
  play = 0x08081899,
  results = 0x08081fc9,
  exitGame = 0x08082925,
  printer = 0x020201b0 + 36 * 4,
  sprites = 0x02020630
};

static void animation(const GameReadPort *c, unsigned p, BlendFrame *f) {
  // Only the active toss and countdown sprites. The ROM moves both
  // independently of the main callback's state counter.
  for (unsigned s = sprites; s < sprites + 68 * 64; s += 68) {
    if ((c->byte(s + 62) & 5) != 1)
      continue;
    unsigned fn = c->word(s + 28);
    if (fn == emeraldAddress(0x0807fd09) && c->byte(p) == 12) {
      int n = c->byte(p + 0x114);
      if (n > 0 && n <= f->count)
        f->drop = n;
    } else if (fn == emeraldAddress(0x08083011) && c->byte(p) == 17 && c->half(s + 52) < 3) {
      f->countdown = 3 - c->half(s + 52);
    } else if (fn == emeraldAddress(0x080830c1) && c->byte(p) == 17) {
      f->countdown = 4;
    } else
      continue;
    f->x = (int16_t)c->half(s + 32) + (int16_t)c->half(s + 36);
    f->y = (int16_t)c->half(s + 34) + (int16_t)c->half(s + 38);
    return;
  }
}

// The award printer starts with the same ROM name used by the Case.
// Match the complete name. The last occupied slot need not be this award.
static unsigned awardColor(const GameReadPort *c, unsigned message) {
  for (unsigned color = 1; color <= 14; color++) {
    unsigned name = c->word(emeraldAddress(0x085b262c) + 4 * color);
    if (name < 0x08000000 || name > 0x08ffffe0)
      continue;
    for (unsigned i = 0; i < 24; i++) {
      unsigned ch = c->byte(name + i);
      if (ch == 0xff) {
        if (i && !c->byte(message + i))
          return color;
        break;
      }
      if (ch != c->byte(message + i))
        break;
    }
  }
  return 0;
}

bool berryBlenderRead(BlendFrame *out, BlendSeat seats[4]) {
  const GameReadPort *c = gameReadFrame();
  if (!out || !seats || !c || !c->advanced)
    return false;
  unsigned cb = c->word(0x030022c4);
  // The Bag route survives both directions of Check Tag. Only bridge the
  // loaders. The published list and tag own their own controls and art.
  bool loading = cb == emeraldAddress(loadBag) || cb == emeraldAddress(returnBag) || cb == emeraldAddress(openTag) ||
                 cb == emeraldAddress(loadTag) || cb == emeraldAddress(runBag);
  if (loading && (c->word(bag + 4) != emeraldAddress(fromBag) || c->byte(bag + 8) != 5 ||
                  c->byte(bag + 9) != 3))
    return false;
  if (!loading && cb != emeraldAddress(openGame) && cb != emeraldAddress(intro) && cb != emeraldAddress(fromBag) &&
      cb != emeraldAddress(setup) && cb != emeraldAddress(play) && cb != emeraldAddress(results) && cb != emeraldAddress(exitGame))
    return false;
  // Both entry points pass this script variable to 0807fe54. Zero selects
  // the link game, including before any remote player has joined.
  unsigned opponents = c->half(0x020375e0);
  if (opponents < 1 || opponents > 3 || c->byte(0x03003124))
    return false;
  unsigned p = c->word(0x020322a4), save = c->word(0x03005d8c);
  if (save < 0x02000000 || save > 0x0203fff8 || (save & 3) ||
      c->half(save + 4) != 0x040d)
    return false;
  unsigned count = opponents + 1;
  *out = (BlendFrame){.count = count, .held = c->half(0x030022ec)};
  memset(seats, 0, 4 * sizeof(*seats));
  if (loading) {
    if (cb == emeraldAddress(runBag)) {
      // The list task starts before the stock digits reach VRAM. Hand
      // off on the first readable row, even during the remaining fade.
      BagMenuState state;
      uint8_t actions[6];
      char name[72];
      int quantity;
      if (c->word(0x03005e00) != emeraldAddress(0x081abd29) || !bagMenuRead(&state, actions) ||
          state.ready || !state.visible ||
          bagEntryRead(state.first, name, &quantity))
        return false;
    }
    out->phase = BlendIntro;
    return menuTextUntil(c, 0x08339759, 80, out->text, sizeof(out->text), 0xfb);
  }
  if (cb == emeraldAddress(openGame) || cb == emeraldAddress(fromBag)) {
    out->phase = cb == emeraldAddress(openGame) ? BlendIntro : BlendLoad;
    return true; // The entry callback has yet to allocate or reset the work
                 // area.
  }
  if (p < 0x02000000 || p > 0x02040000 - 0x11e0 || (p & 3) ||
      c->byte(p + 0x7c) != count)
    return false;
  unsigned step = c->byte(p), stage = c->byte(p + 0x63);
  unsigned cursor = c->word(printer);
  bool waiting = c->byte(printer + 27) && c->byte(printer + 28) == 2;
  if (cb == emeraldAddress(intro)) {
    if (step > 6)
      return false;
    out->phase = BlendIntro;
    unsigned page = step >= 4 && cursor > 0x08339759 && cursor <= emeraldAddress(0x0833979b)
                        ? 0x08339759
                        : emeraldAddress(0x0833973a);
    out->ready =
        step == 4 && waiting && (cursor == 0x08339759 || cursor == 0x0833979a);
    return menuTextUntil(c, page, 80, out->text, sizeof(out->text), 0xfb);
  }
  out->angle = c->half(p + 0x4a);
  if (cb == emeraldAddress(setup)) {
    if (step > 21)
      return false;
    out->phase = step < 17 ? BlendLoad : BlendCount;
    if (step < 3)
      return true;
    animation(c, p, out);
  } else if (cb == emeraldAddress(play)) {
    if (stage || step != 21)
      return false;
    out->phase = BlendSpin;
    // Only a rising A edge scores. A second touch must allow key-up.
    out->ready = !(out->held & 1);
  } else if (cb == emeraldAddress(results)) {
    if (stage < 1 || stage > 12)
      return false;
    if (stage < 5 || (stage == 5 && step < 4))
      out->phase = BlendBrake;
    else if (stage == 5) {
      out->phase = BlendRank;
      out->ready = step == 5;
    } else if (stage == 6 && step < 6) {
      out->phase = BlendResults;
      out->ready = step == 4;
    } else if (stage == 6) {
      out->phase = BlendAward;
      out->blockColor = awardColor(c, p + 0x9f);
      out->ready = waiting && cursor > p + 0x9f && cursor <= p + 0x103;
      if (!menuTextUntil(c, p + 0x9f, 100, out->text, sizeof(out->text), 0xfb))
        return false;
    } else {
      out->phase = BlendAgain;
      out->ready = stage == 10;
      out->choice = c->byte(0x0203cd92);
      if (out->ready && out->choice > 1)
        return false;
      if (!menuText(c, emeraldAddress(0x08339831), 64, out->text, sizeof(out->text)))
        return false;
    }
  } else {
    out->phase = BlendLeave;
    if (stage == 3 && cursor >= 0x02021fc4 && cursor < 0x02022084) {
      out->phase = BlendEmpty;
      out->ready = waiting;
      if (!menuTextUntil(c, 0x02021fc4, 192, out->text, sizeof(out->text),
                         0xfb))
        return false;
    }
  }

  // 08081898 advances angle by speed before polling newKeys. 08080624
  // compares the high byte against a per-corner centre from the ROM.
  // 08083210 returns hundredths of an RPM. Peak and standings are stored.
  out->speed = c->half(p + 0x4c);
  out->rpm = (out->speed * c->word(emeraldAddress(0x08083228))) >> 16;
  out->peak = c->half(p + 0x4e);
  out->frames = c->word(p + 0x104);
  // 08083140 eases the displayed fill toward the score, which can exceed 1000.
  out->progress = c->half(p + 0x118);
  if (out->progress > 1000)
    return false;
  unsigned used = 0;
  for (unsigned i = 0; i < count; i++) {
    unsigned berry = p + 0x158 + 16 * i, score = p + 0x124 + 6 * i;
    BlendSeat *a = seats + i;
    if (!readPartyName(c, 0x020229f0 + i * 28, 8, a->name) ||
        c->half(berry) != c->half(p + 0x74 + i * 2) ||
        !menuText(c, berry + 2, 7, a->berry, sizeof(a->berry)))
      return false;
    a->perfect = c->half(score);
    a->good = c->half(score + 2);
    a->miss = c->half(score + 4);
    if (cb == emeraldAddress(setup) && step < 14)
      continue;
    unsigned corner = c->half(p + 0x96 + i * 2);
    if (corner >= 4 || c->half(p + 0x8e + 2 * corner) != i)
      return false;
    a->target = c->byte(emeraldAddress(0x083399e7) + corner);
    if (out->phase == BlendRank || out->phase == BlendResults) {
      unsigned id = c->byte(p + 0x13c + i);
      if (id >= count || (used & (1u << id)))
        return false;
      used |= 1u << id;
      seats[id].rank = i + 1;
    }
  }
  return true;
}
