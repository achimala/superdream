#include "Edition.h"
#pragma once

// Included by Emerald.c beside choiceWindow. The post-crossing Slateport
// clerk switches to multichoicedefault 52. Lilycove calls special 1f4 in
// two modes, then 1f5 translates the selected index through the route vector.
static const ScriptChoice *tidalWindow(unsigned pc) {
  static const ScriptChoice slate = {0x0820cb56, 0x0909, menuSlateport, 52, 15,
                                     6,          13};
  if (pc == emeraldAddress(slate.pc)) {
    if (half(saveBlock() + 4) == slate.map && half(0x020375f2) == 1 &&
        byte(pc - 6) == 0x70 && byte(pc - 3) == slate.list &&
        half(bg0 + 6 * 64 + 30) == (short)0xe214 &&
        half(bg0 + 13 * 64 + 58) == (short)0xe21c)
      return &slate;
    return NULL;
  }

  bool first = pc == emeraldAddress(0x0821e46a);
  if ((!first && pc != emeraldAddress(0x0821e0a8)) || half(saveBlock() + 4) != 0x0a0d ||
      half(0x020375f2) != 1 || half(pc - 4) != (short)0xf425 ||
      half(pc - 2) != 0x2701 || half(pc) != (short)0xf525 ||
      half(pc + 2) != 0x1901 || byte(pc - 6) != first)
    return NULL;

  unsigned n = 0;
  for (; n < 7; ++n) {
    unsigned id = byte(0x03001124 + n);
    if (id > 6 || (n && id <= byte(0x03001124 + n - 1)) || (first && id < 2))
      return NULL;
    if (id == 6)
      break;
  }
  if (n >= 7 || (n < 6 && byte(0x03001125 + n) != 0xff))
    return NULL;

  // First presentation can omit both mainland routes. The Navel/Birth
  // pair uses a narrower window. Six and seven entries share a border.
  static const ScriptChoice windows[] = {
      {0x0821e46a, 0x0a0d, menuLilycove, 8, 18, 6, 10},
      {0x0821e46a, 0x0a0d, menuLilycove, 8, 15, 6, 13},
      {0x0821e46a, 0x0a0d, menuLilycove, 8, 15, 4, 13},
      {0x0821e0a8, 0x0a0d, menuLilycove, 8, 15, 4, 13},
      {0x0821e0a8, 0x0a0d, menuLilycove, 8, 15, 2, 13},
      {0x0821e0a8, 0x0a0d, menuLilycove, 8, 15, 0, 13},
      {0x0821e0a8, 0x0a0d, menuTidalScroll, 11, 15, 0, 13},
  };
  for (unsigned i = 0; i < sizeof windows / sizeof windows[0]; ++i) {
    const ScriptChoice *w = &windows[i];
    if (emeraldAddress(w->pc) == pc &&
        n + 1 == (w->kind == menuTidalScroll ? 7 : (12 - w->top) / 2) &&
        half(bg0 + 64 * w->top + 2 * w->left) == (short)0xe214 &&
        half(bg0 + 13 * 64 + 58) == (short)0xe21c)
      return w;
  }
  return NULL;
}

// At 080e2770 special 1f4 compares the count to seven. The equal branch
// stores 11 and calls 0813a128 (special 1be) directly at 080e277a.
// Follow its ListMenu child, including scroll offset. Reject stale borders
// on teardown and unrelated lists sharing the callbacks.
static int tidalCursor(void) {
  unsigned owner = activeTask(emeraldAddress(0x0813a4ed));
  if (!owner || half(owner + 30) != 11 || half(owner + 34) != 1 ||
      word(0x02020010) != 0x0d011000 || word(0x02020014) != 0x00640f0c)
    return -1;
  unsigned id = (unsigned short)half(owner + 8), list = 0x03005e00 + 40 * id;
  if (id >= 16 || byte(list + 4) != 1 || word(list) != emeraldAddress(0x081ae459) ||
      word(list + 12) != emeraldAddress(0x0813a46d) || word(list + 20) != 0x00060007 ||
      byte(list + 24) != 1)
    return -1;
  unsigned items = word(list + 8), first = half(list + 32),
           row = half(list + 34);
  if (items < 0x02000000 || items > 0x02040000 - 56 || (items & 3) ||
      first > 1 || row >= 6)
    return -1;
  for (unsigned i = 0; i < 7; ++i)
    if (word(items + 8 * i) != word(emeraldAddress(0x0858bb80) + 4 * i) ||
        word(items + 8 * i + 4) != i)
      return -1;
  return first + row;
}
