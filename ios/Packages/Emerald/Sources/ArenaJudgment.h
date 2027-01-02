#include "Edition.h"
// Private to BattleReader.c, BPEE. Cmd_various (0804facc) passes
// gBattleCommunication to 081a5258. Only read its marks during this script.
static bool arenaCaption(Core *c, BattleFrame *f) {
  unsigned pc = f->script;
  // The ruling sends command 10 before it clears HP. Follow the live
  // sprite displacement until destruction, including both halves of a tie.
  int side = pc == emeraldAddress(0x082db98c) || pc == emeraldAddress(0x082db9ab)   ? 0
             : pc == emeraldAddress(0x082db96d) || pc == emeraldAddress(0x082db9b4) ? 1
                                                    : -1;
  if (side >= 0) {
    unsigned id = byte(c, 0x020241e4 + side);
    if (id >= 64)
      return false;
    unsigned sprite = 0x02020630 + 68 * id;
    unsigned y = half(c, sprite + 38);
    if (f->battlers[side].command != BattleFaintAnimation ||
        !(byte(c, sprite + 62) & 1))
      f->judgment.fall[side] = 1;
    else if (side && word(c, sprite + 28) == emeraldAddress(0x08039a49)) {
      // Enemy drops eight pixels per remaining strip.
      unsigned remaining = half(c, sprite + 52);
      if (y <= 64 && remaining <= 8)
        f->judgment.fall[side] = (float)y / (y + 8 * (remaining + 1));
    } else if (!side && word(c, sprite + 28) == emeraldAddress(0x08039c01) && y <= 160) {
      // Player slides below the bottom edge.
      unsigned top = half(c, sprite + 34);
      if (top < 160)
        f->judgment.fall[side] = (float)y / (160 - top);
    }
  }
  // The referee uses printer 22 (0804fc38), sharing the expanded string
  // with window 21's totals. Never interpret that scratch as dialogue.
  switch (emeraldKey(pc)) {
  case 0x082db8d3:
  case 0x082db8d6:
  case 0x082db8d9:
  case 0x082db8e9:
  case 0x082db8ec:
  case 0x082db8ef:
  case 0x082db90e:
  case 0x082db911:
  case 0x082db914:
    return windowCaption(c, f, 22);
  }

  ArenaJudgment *j = &f->judgment;
  unsigned step = byte(c, communication);
  bool speaking = false;
  switch (emeraldKey(pc)) {
  case 0x082db91a:
    if (step < 3)
      return true;
    if (step != 3)
      return false;
    break;
  case 0x082db91d:
  case 0x082db920:
    if (step != 4)
      return false;
    break;
  case 0x082db926:
  case 0x082db929:
  case 0x082db92f:
  case 0x082db932:
  case 0x082db938:
  case 0x082db93b:
    speaking = true;
    // fall through
  case 0x082db923:
  case 0x082db92c:
  case 0x082db935:
    j->rows = 1 + (pc - emeraldAddress(0x082db923)) / 9;
    if (step != 4u + j->rows)
      return false;
    break;
  case 0x082db957:
  case 0x082db95a:
  case 0x082db976:
  case 0x082db979:
  case 0x082db995:
  case 0x082db998:
    speaking = true;
    // fall through
  case 0x082db93e:
  case 0x082db949:
  case 0x082db954:
  case 0x082db973:
  case 0x082db992:
    if (step < 8 || step > 10)
      return false;
    j->rows = 3;
    j->verdict = true;
    break;
  default:
    return windowCaption(c, f, 0);
  }

  unsigned data = word(c, battleStruct);
  if ((data & 3) || data < 0x02000000 || data > 0x02040000 - 0x2a0)
    return false;
  static const unsigned names[] = {0x085ccdbb, 0x085ccdc0, 0x085ccdc6};
  for (int i = 0; i < 3; ++i) {
    if (!label(c, emeraldAddress(names[i]), 8, j->categories[i], sizeof(j->categories[i])))
      return false;
    if (i >= j->rows)
      continue;
    // 081a5558 compares signed Mind/Skill counters, then integer
    // percentages of HP at the start of this pairing (not max HP).
    int values[2];
    for (int side = 0; side < 2; ++side) {
      if (i < 2)
        values[side] = (int8_t)byte(c, data + 0x298 + 2 * i + side);
      else {
        unsigned initial = half(c, data + 0x29c + 2 * side);
        if (!initial || initial > 714)
          return false;
        values[side] = 100 * f->battlers[side].mon.hp / initial;
      }
    }
    j->points[i] = 1 + (values[0] > values[1]) - (values[0] < values[1]);
    j->total[0] += j->points[i];
    j->total[1] += 2 - j->points[i];
  }
  // Validate against both encoded score digits and the actual verdict branch.
  if (byte(c, 0x02022f58) != 0xa1u + j->total[0] ||
      byte(c, 0x02022f68) != 0xa1u + j->total[1])
    return false;
  if (j->verdict) {
    unsigned result = j->total[0] > 3 ? 2 : j->total[0] < 3 ? 3 : 4;
    if (byte(c, communication + 1) != result)
      return false;
    if (pc >= emeraldAddress(0x082db954) && result != 2 + (pc - emeraldAddress(0x082db954)) / 31)
      return false;
  }
  j->visible = true;
  return !speaking || windowCaption(c, f, 22);
}
