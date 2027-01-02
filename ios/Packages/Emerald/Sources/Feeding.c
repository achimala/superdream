#include "Edition.h"
#include "Feeding.h"
#include "BagText.h"
#include "PartyName.h"
#include "PartyRoster.h"

enum {
  party = 0x020244ec,
  control = 0x0203bc90,
  graph = 0x0203bcac,
  returnCase = 0x08136aa1,
  expanded = 0x02021fc4,
  task = 0x03005e00
};

static bool allocated(unsigned p, unsigned size) {
  return !(p & 3) && p >= 0x02000000 && p <= 0x02040000 - size;
}

// The graph omits Eggs and caches only adjacent pages. Use the same
// checksum gate as Party before reading the committed condition bytes.
static bool member(const GameReadPort *c, unsigned slot, FeedingMember *out) {
  unsigned p = party + 100 * slot, species;
  if (growthData(c, p, &species) < 0 || !species || species > 411 ||
      (species > 251 && species < 277) ||
      !readPartyName(c, p + 8, 10, out->name))
    return false;
  out->species = species;
  out->level = c->byte(p + 84);

  // The 24 permutations are lexicographic. Locate substructure 2
  // (EVs and condition) by its rank among the remaining substructures.
  unsigned personality = c->word(p), order = personality % 24, rank = 2,
           offset = 0;
  for (unsigned stride = 6; offset < 3;) {
    unsigned index = order / stride;
    if (index == rank)
      break;
    if (index < rank)
      --rank;
    order %= stride;
    offset++;
    stride /= 4 - offset;
  }
  unsigned key = personality ^ c->word(p + 4);
  // Graph order from 08167024 differs from storage order.
  const unsigned positions[] = {6, 10, 9, 8, 7, 11};
  for (int i = 0; i < 6; i++) {
    unsigned j = positions[i];
    out->stats[i] =
        c->byte(p + 32 + 12 * offset + j) ^ ((key >> (8 * (j % 4))) & 255);
  }
  return true;
}

static unsigned sprite(const GameReadPort *c, unsigned id) {
  unsigned p = 0x02020630 + id * 68;
  return id < 64 && (c->byte(p + 62) & 1) ? p : 0;
}

// 0817A030 advances the nature-dependent animation, then launches an
// independent projectile. Its task counter jumps, so follow both OBJs.
static bool animation(const GameReadPort *c, FeedingState *out,
                      FeedingMember *mon) {
  unsigned scene = c->word(0x0203bd18), fn = c->word(task);
  unsigned slot = c->byte(control + 12);
  if (c->word(control + 4) != emeraldAddress(returnCase) || !allocated(scene, 0x1060) ||
      !c->byte(task + 4) || slot >= c->byte(party - 3) || slot >= 6 ||
      !member(c, slot, mon))
    return false;
  if (fn != emeraldAddress(0x0817a031) && fn != emeraldAddress(0x0817a1c5) && fn != emeraldAddress(0x0817a195) &&
      fn != emeraldAddress(0x0817a321) && fn != emeraldAddress(0x0817a2c1))
    return false;
  unsigned actor = sprite(c, c->byte(scene + 0x105d));
  if (!actor)
    return false;
  out->count = 1;
  out->throwing = true;
  out->monX = (int16_t)c->half(actor + 32) + (int16_t)c->half(actor + 36);
  out->monY = (int16_t)c->half(actor + 34) + (int16_t)c->half(actor + 38);
  unsigned ball = sprite(c, c->byte(scene + 0x105f));
  out->held = fn == emeraldAddress(0x0817a031) && c->half(task + 8) <= 269;
  if (ball && c->word(ball + 28) == emeraldAddress(0x0817a5a1)) {
    out->airborne = true;
    out->blockX = (int16_t)c->half(ball + 32);
    out->blockY = (int16_t)c->half(ball + 34);
  }
  if (fn == emeraldAddress(0x0817a195)) {
    unsigned next = c->word(0x020201b0);
    // The expanded reaction ends with FC 09 (wait for input).
    if (next >= expanded && next <= expanded + 128) {
      unsigned end = expanded;
      while (end < next && c->byte(end) != 0xfc && c->byte(end) != 255)
        end++;
      out->advance =
          next >= end + 2 && c->byte(end) == 0xfc && c->byte(end + 1) == 9;
      // Each printed block glyph spans five codes (POKéBLOCK).
      if (end > expanded) {
        if (!menuTextUntil(c, expanded, 129, out->message, sizeof(out->message),
                           0xfc))
          return false;
        out->printed = end - expanded;
        for (unsigned i = expanded; i < end; i++)
          if (c->byte(i) == 0x55)
            out->printed += 4;
      }
    }
  }
  return true;
}

bool feedingRead(FeedingState *out, FeedingMember members[6]) {
  const GameReadPort *c = gameReadFrame();
  if (!c || !out || !members)
    return false;
  unsigned cb = c->word(0x030022c4);
  if (cb != emeraldAddress(0x0816631d) && cb != emeraldAddress(0x08166305) && cb != emeraldAddress(0x08179b69))
    return false;
  unsigned save = c->word(0x03005d8c), index = c->byte(0x0203ce7c);
  if (!allocated(save, 0x988) || index >= 40)
    return false;
  unsigned block = save + 0x848 + 8 * index, scene = c->word(control);
  bool feeding = cb == emeraldAddress(0x08179b69);
  if (feeding) {
    if (c->word(control + 8) != block)
      return false;
  } else if (!allocated(scene, 112) || c->word(scene + 4) != emeraldAddress(returnCase) ||
             c->word(scene + 8) != block)
    return false;
  if (!feeding && c->word(scene) == emeraldAddress(0x08166bed)) {
    // The last acknowledgement has already compacted the Case.
    *out = (FeedingState){.closing = true};
    return true;
  }
  *out = (FeedingState){.focus = -1, .color = c->byte(block)};
  if (!out->color || out->color > 14 ||
      !menuText(c, c->word(emeraldAddress(0x085b262c) + 4 * out->color), 24, out->block,
                sizeof(out->block)))
    return false;
  if (feeding)
    return animation(c, out, members);

  // 08166720 compares the cursor with the trailing Cancel row.
  // 08166A70 maps each displayed row back to its party slot.
  unsigned list = c->word(graph), fn = c->word(scene),
           step = c->byte(scene + 80);
  if (!allocated(list, 0x8048))
    return false;
  out->count = (int)c->byte(list + 0x8040) - 1;
  out->cursor = c->byte(list + 0x8041);
  if (out->count < 0 || out->count > 6 || out->cursor > out->count)
    return false;
  for (int i = 0; i < out->count; i++) {
    unsigned slot = c->byte(list + 0x7fb9 + 4 * i);
    if (slot >= 6 || slot >= c->byte(party - 3) ||
        !member(c, slot, &members[i]))
      return false;
  }
  for (int i = 0; i < 5; i++)
    if (!menuText(c, c->word(emeraldAddress(0x085dfd04) + 4 * i), 24, out->labels[i], 32))
      return false;
  if (fn == emeraldAddress(0x08166635)) {
    out->picking = step == 0;
    out->confirm = step == 6;
    out->refused = step == 7;
    if (out->confirm) {
      out->choice = c->byte(0x0203cd92);
      return out->choice <= 1 &&
             menuText(c, expanded, 96, out->message, sizeof(out->message));
    }
    if (out->refused)
      return menuText(c, emeraldAddress(0x085ec800), 64, out->message, sizeof(out->message));
    return step <= 5;
  }
  if (fn == emeraldAddress(0x081668fd) || fn == emeraldAddress(0x0816681d) || fn == emeraldAddress(0x08166565))
    return true;
  if (fn != emeraldAddress(0x08166a35) || step > 5 || out->cursor >= out->count)
    return false;
  out->updating = true;
  out->advance = step == 1 || step == 5;
  // 08167104 stores actual (capped) deltas. 08166EDC skips zeros.
  out->applied = step >= 3;
  // 081D2074 advances ten graph frames at graph + 0x352.
  out->progress = step == 3 ? c->half(list + 0x7c58 + 0x352) : 10;
  if (out->applied)
    for (int i = 0; i < 5; i++)
      out->changes[i] = c->byte(scene + 97 + i);
  if (step == 5) {
    out->focus = c->byte(scene + 83);
    return out->focus <= 5 &&
           menuText(c, expanded, 96, out->message, sizeof(out->message));
  }
  return true;
}
