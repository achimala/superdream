#include "Edition.h"
#pragma once
#include "BagText.h"
#include "Berry.h"
#include "BattleReader.h"

// 081357FC allocates the Case, remembers its return callback and selects
// the ROM action vector. The field callback alone also matches Give.
static bool caseOwner(const GameReadPort *c, unsigned box,
                      BerryCaseState *out) {
  if (box < 0x02000000 || box > 0x02040000 - 0xe88 || (box & 3))
    return false;
  unsigned resume = c->word(0x0203ab48);
  unsigned actions = c->word(box + 0x804);
  out->options = c->byte(box + 0x808);
  out->mode = c->byte(box + 0x809);
  switch (out->mode) {
  case 0: // Bag or field shortcut
    return (resume == emeraldAddress(0x081ad40d) || resume == emeraldAddress(0x080860c9)) &&
           actions == emeraldAddress(0x085b2698) && out->options == 3;
  case 1: // 081358F4: Safari battle
    return resume == emeraldAddress(0x08059d51) && actions == emeraldAddress(0x085b269b) && out->options == 2;
  case 2: // 08135908: Safari feeder
    return resume == emeraldAddress(0x080860c9) && actions == emeraldAddress(0x085b269d) && out->options == 2;
  case 3: // 0818E92C: field Give picker
    return resume == emeraldAddress(0x080860c9) && actions == emeraldAddress(0x085b269f) && out->options == 2;
  default:
    return false;
  }
}

// 08136938 builds the menu from these action indices, not the list rows.
static bool caseCommands(const GameReadPort *c, unsigned box,
                         BerryCaseState *out) {
  unsigned actions = c->word(box + 0x804);
  for (int i = 0; i < out->options; i++) {
    unsigned id = c->byte(actions + i);
    if (id >= 6)
      return false;
    out->actionIDs[i] = (int)id;
    unsigned text = c->word(emeraldAddress(0x085b2668) + 8 * id);
    if (text < 0x08000000 || text > 0x08fffff0 ||
        !menuText(c, text, 16, out->commands[i], sizeof(out->commands[i])))
      return false;
  }
  return true;
}

// Same name pointer used by the list formatter at 08135F04, before it
// appends spacing and level codes. Avoid maintaining a second name table.
static bool caseBlock(const GameReadPort *c, unsigned p,
                      BerryCaseBlock *block) {
  unsigned color = c->byte(p);
  if (!color || color > 14)
    return false;
  unsigned name = c->word(emeraldAddress(0x085b262c) + 4 * color);
  block->raw = c->word(p) | ((uint64_t)c->word(p + 4) << 32);
  return name >= 0x08000000 && name <= 0x08ffffe0 &&
         menuText(c, name, 24, block->name, sizeof(block->name));
}

// The Safari controller owns the Case from allocation through battle
// reconstruction. The final callbacks also run for the ordinary Bag and
// tutorial. Check the live controller and script before claiming them.
static bool safariCaseTransfer(const GameReadPort *c, unsigned cb,
                               BerryCaseState *out, BerryCaseBlock blocks[40]) {
  bool opening = cb == emeraldAddress(0x0813594d);
  if (!opening && cb != emeraldAddress(0x08059d51) && cb != emeraldAddress(0x080a92f9) && cb != emeraldAddress(0x080a933d))
    return false;
  if (c->word(0x02022fec) != BattleSafari ||
      c->word(0x03005d04) != emeraldAddress(0x0803be75) || c->word(0x03005d60) != emeraldAddress(0x08159699) ||
      c->word(0x02024068) != 1 || c->byte(0x02023064) != BattleChooseItem ||
      c->word(0x0203ab48) != emeraldAddress(0x08059d51))
    return false;
  unsigned save = c->word(0x03005d8c);
  if ((save & 3) || save < 0x02000000 || save > 0x02040000 - 0x988 ||
      !battleSafariMap(c->half(save + 4)))
    return false;
  // The list allocation is already freed on return. Keep its last
  // presentation and discard pending touches while the arena reloads.
  *out = (BerryCaseState){
      .mode = 1, .action = -1, .source = -1, .closing = !opening};
  if (!opening)
    return true;
  if (!caseOwner(c, c->word(0x0203ab50), out) || out->mode != 1)
    return false;
  // Before the first list task, read the same inventory the game is
  // compacting. Keep it read-only until the live list exposes its cursor.
  for (unsigned i = 0; i < 40; ++i) {
    unsigned slot = save + 0x848 + 8 * i;
    if (!c->byte(slot))
      continue;
    if (!caseBlock(c, slot, &blocks[out->count]))
      return false;
    ++out->count;
  }
  return true;
}
