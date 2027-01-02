#include "Edition.h"
// English Emerald. The tree cursor indexes screen rows, not seed order.
// BPEE 193bdc walks a different graph after each round. Follow one edge
// at a time so even a diagonal tap goes through the cartridge's own input.
#include "Dome.h"
#include "BagText.h"
#include "PartyName.h"

enum {
  tasks = 0x03005e00,
  treeTask = 0x0819395d,
  cardTask = 0x08190cd5,
  order = 0x0860d080,
  trainers = 0x085d5acc,
  sets = 0x085d97bc,
  player = 1023,
  leader = 1022
};

unsigned domeDirection(unsigned from, unsigned to, unsigned round) {
  const GameReadPort *c = gameReadFrame();
  if (!c || from >= 32 || to >= 32 || round > 4 || from == to)
    return 0;
  unsigned queue[32] = {from}, first[32] = {0}, end = 1;
  const unsigned keys[] = {64, 128, 32, 16};
  for (unsigned i = 0; i < end; ++i) {
    unsigned row = queue[i];
    for (unsigned d = 0; d < 4; ++d) {
      unsigned next = c->byte(emeraldAddress(0x0860cbf1) + row * 20 + round * 4 + d);
      if (next >= 32 || next == from || first[next])
        continue;
      first[next] = i ? first[row] : keys[d];
      if (next == to)
        return first[next];
      queue[end++] = next;
    }
  }
  return 0;
}

static bool label(const GameReadPort *c, unsigned slot, char *out,
                  unsigned size) {
  unsigned p = c->word(slot);
  return p >= 0x08000000 && p <= 0x09000000 - size &&
         menuText(c, p, size, out, size);
}

// 1924e0 scores all twelve moves against sixteen attributes. The first
// satisfied ROM threshold row selects the scouting line. The last line
// uses the share of nature-adjusted training in each of six stats.
static bool scout(const GameReadPort *c, unsigned slot, unsigned id,
                  const unsigned data[3], DomeState *s) {
  unsigned score[16] = {0}, stats[6] = {0}, reduced[6] = {0}, total = 0;
  for (unsigned i = 0; i < 3; ++i) {
    unsigned p = data[i], moves, nature, mask = 0;
    if (id == player) {
      moves = p;
      nature = c->byte(p + 14);
    } else if (id == leader) {
      moves = p + 12;
      nature = c->byte(p + 5);
    } else {
      moves = p + 2;
      nature = c->byte(p + 12);
      mask = c->byte(p + 11);
      if (!(mask & 63))
        return false;
    }
    if (nature >= 25)
      return false;
    for (unsigned j = 0; j < 4; ++j) {
      unsigned move = c->half(moves + 2 * j);
      if (move > 354)
        return false;
      for (unsigned k = 0; k < 16; ++k)
        score[k] += c->byte(emeraldAddress(0x0860b358) + move * 16 + k);
    }
    for (unsigned j = 0; j < 6; ++j) {
      unsigned ev =
          mask ? (mask & (1u << j) ? 510 / __builtin_popcount(mask & 63) : 0)
               : c->byte(p + (id == player ? 8 : 6) + j);
      int change = j ? (int8_t)c->byte(emeraldAddress(0x0831e818) + nature * 5 + j - 1) : 0;
      if (change < 0)
        reduced[j]++;
      unsigned amount = ev * (change < 0 ? 90 : change > 0 ? 110 : 100) / 100;
      stats[j] += amount;
      total += amount;
    }
  }
  unsigned style = 0;
  for (; style < 31; ++style) {
    unsigned k = 0;
    while (k < 16 && score[k] >= c->byte(emeraldAddress(0x0860c988) + style * 16 + k))
      ++k;
    if (k == 16)
      break;
  }
  unsigned high[2], low[2], nh = 0, nl = 0;
  for (unsigned j = 0; j < 6; ++j) {
    unsigned share = total ? stats[j] * 100 / total : 0;
    if (share >= 30) {
      if (nh < 2)
        high[nh++] = j;
      else {
        // 192d88 compares the stored indices (0..5) with the new
        // percentage (>=30), so a third qualifying stat rolls the pair.
        high[0] = high[1];
        high[1] = j;
      }
    } else if (!share) {
      if (nl < 2)
        low[nl++] = j;
      else if (reduced[j] > 1 || (reduced[j] && !reduced[low[0]])) {
        low[0] = low[1];
        low[1] = j;
      } else if (reduced[j] && !reduced[low[1]])
        low[1] = j;
    }
  }
  unsigned line = 42;
  if (nh || nl) {
    unsigned *pair = nh ? high : low;
    line = (nh ? 0 : 21) +
           ((nh ? nh : nl) == 1
                ? 15 + pair[0]
                : c->byte(emeraldAddress(0x0860d349) + pair[0]) + pair[1] - pair[0] - 1);
  }
  return label(c, emeraldAddress(0x0860d1d0) + 4 * (id == leader ? 16 : slot), s->heading,
               sizeof s->heading) &&
         label(c, emeraldAddress(0x0860d214) + 4 * style, s->style, sizeof s->style) &&
         label(c, emeraldAddress(0x0860d294) + 4 * line, s->training, sizeof s->training);
}

static bool team(const GameReadPort *c, unsigned save, unsigned slot,
                 DomeTeam *t, DomeState *s) {
  if (slot >= 16)
    return false;
  t->row = c->byte(emeraldAddress(0x0860d1c0) + slot);
  if (t->row >= 16)
    return false;
  unsigned id = c->half(save + 0xd24 + slot * 4) & 1023;
  unsigned role =
      id == leader ? c->byte(0x08317e21)
                   : c->byte(emeraldAddress(0x0831f5ca) +
                             (id == player ? 60 : c->byte(emeraldAddress(trainers) + id * 52)));
  if (role > 65 ||
      !menuText(c, emeraldAddress(0x0830fcd4) + role * 13, 13, t->role, sizeof t->role))
    return false;
  unsigned data[3];
  char *names[] = {t->first, t->second, t->third};
  for (unsigned i = 0; i < 3; ++i) {
    unsigned species = c->half(save + 0xd64 + slot * 6 + i * 2);
    if (id == player)
      data[i] = save + 0xefc + i * 16;
    else if (id == leader) {
      // Tucker's two teams have distinct leads (1a5060..1a513c).
      unsigned lead = c->half(save + 0xd64 + slot * 6);
      data[i] = 0x086115e4 + (lead == c->half(0x086115e4) ? 0 : 60) + i * 20;
      if (c->half(data[i]) != species)
        return false;
    } else {
      if (species >= 882)
        return false;
      data[i] = emeraldAddress(sets) + species * 16;
      species = c->half(data[i]);
    }
    if (!species || species > 411 ||
        !menuText(c, emeraldAddress(0x083185c8) + species * 11, 11, names[i], sizeof t->first))
      return false;
  }
  return s->match || scout(c, slot, id, data, s);
}

static bool work(unsigned p) {
  return p >= 0x02000000 && p <= 0x02040000 - 24 && !(p & 3);
}

bool domeRead(DomeState *out) {
  const GameReadPort *c = gameReadFrame();
  if (!out || !c || c->word(0x030022c4) != emeraldAddress(0x08194b55))
    return false;
  unsigned tree = 0, card = 0, setup = 0, results = 0;
  for (unsigned p = tasks; p < tasks + 16 * 40; p += 40) {
    if (c->byte(p + 4) != 1)
      continue;
    if (c->word(p) == emeraldAddress(0x08190401) || c->word(p) == emeraldAddress(0x08194221))
      setup = p;
    if (c->word(p) == emeraldAddress(0x08194951))
      results = p;
    if (c->word(p) == emeraldAddress(treeTask))
      tree = p;
    if (c->word(p) == emeraldAddress(cardTask))
      card = p;
  }
  // Between fades the parent is suspended and its allocation freed.
  // Keep the outgoing panel only while a known Dome loader owns the frame.
  if (!card && setup && c->half(setup + 8) <= 5) {
    *out = (DomeState){.loading = true, .frame = c->frame};
    return true;
  }
  if (!tree && !card && !results)
    return false;
  unsigned save = c->word(0x03005d90);
  if (!work(save) || save > 0x0203f000 || c->word(0x0203bc88) != emeraldAddress(trainers) ||
      c->word(0x0203bc8c) != emeraldAddress(sets))
    return false;
  unsigned round = c->half(save + 0xcb2),
           cursor = tree ? c->half(tree + 10) : 0;
  unsigned phase = c->half((results ? results : card ? card : tree) + 8);
  if (round > 4 || cursor > 31)
    return false;
  DomeState s = {.frame = c->frame,
                 .round = round,
                 .cursor = cursor,
                 .ready = phase == 2,
                 .card = card != 0};
  unsigned me = 16, survivors = 0;
  for (unsigned row = 0; row < 16; ++row) {
    DomeSeed *seed = &s.seeds[row];
    unsigned slot = c->byte(emeraldAddress(order) + row);
    if (slot >= 16)
      return false;
    unsigned record = c->half(save + 0xd24 + slot * 4), id = record & 1023;
    seed->out = (record & 1024) != 0;
    if (!seed->out)
      ++survivors;
    seed->wins = seed->out ? (record >> 11) & 3 : round;
    if (id == player) {
      if (me != 16 || !readPartyName(c, save, 7, seed->name))
        return false;
      seed->player = true;
      me = row;
    } else {
      if (id >= 300 && id != leader)
        return false;
      unsigned name = id == leader ? 0x08317e24 : emeraldAddress(trainers) + id * 52 + 4;
      if (!menuText(c, name, 8, seed->name, sizeof seed->name))
        return false;
    }
  }
  if (me == 16 || !survivors)
    return false;
  // The lobby replay still has round index three after the final.
  if (survivors == 1)
    for (unsigned i = 0; i < 16; ++i)
      if (!s.seeds[i].out)
        s.seeds[i].wins = 4;
  if (results) {
    // 194950 has no cursor. After fade-in, 194ad4 counts down 64
    // frames before 194aee accepts a fresh A or B edge.
    unsigned remaining = c->half(results + 14);
    if (tree || card || !round || phase > 4 || remaining > 64 ||
        survivors != (16u >> round))
      return false;
    s.results = true;
    s.tick = phase < 2 ? 0 : 64 - remaining;
    s.ready = phase == 3;
    s.closing = phase == 4;
  } else if (!card) {
    if (phase > 7 || phase == 4 || phase == 6 || !work(c->word(0x0203cd7c)))
      return false;
    s.closing = phase >= 3;
  } else {
    unsigned p = c->word(0x0203cd78), mode = c->half(card + 14);
    if (phase > 8 || !work(p) || mode > 2 || (mode != 0) != (tree != 0))
      return false;
    if (tree && (tasks + c->half(card + 16) * 40 != tree ||
                 c->half(tree + 8) != 2 + 2 * mode))
      return false;
    unsigned depth = c->byte(p + 16);
    s.closing = phase == 8;
    // The loader and phase three build the next page across multiple frames. In
    // particular the pair indices precede the expanded result string.
    // On exit the parent cursor already points at the return node.
    if (phase == 0 || phase == 3 || phase == 8) {
      s.loading = true;
      *out = s;
      return true;
    }
    if (phase >= 4 && phase <= 7) {
      s.slide = phase;
      s.tick = c->half(card + 18);
    }
    unsigned row = cursor;
    if (!mode) {
      // 1902ac finds the survivor in the opposite half of our current match.
      if (round >= 4)
        return false;
      unsigned start = ((me >> round) ^ 1) << round;
      row = start;
      while (row < start + (1u << round) && s.seeds[row].out)
        ++row;
      if (row == start + (1u << round))
        return false;
    } else if (mode == 1) {
      if (row >= 16 || depth > s.seeds[row].wins + 1 || depth > 4)
        return false;
      s.arrows = (!depth ? 64 | 128 : 32) |
                 (depth <= s.seeds[row].wins && depth < 4 ? 16 : 0);
      s.match = depth != 0;
      if (depth)
        s.cursor = c->byte(emeraldAddress(0x0860d1a0) + row / 2 * 4 + depth - 1);
    } else {
      if (cursor < 16 || cursor > 30 || depth > 2)
        return false;
      s.match = depth == 1;
      s.arrows = s.match ? 240 : depth ? 32 : 16;
      if (!s.match) {
        unsigned slot = c->byte(p + 17 + depth / 2);
        if (slot >= 16)
          return false;
        row = c->byte(emeraldAddress(0x0860d1c0) + slot);
      }
    }
    if (s.match) {
      if (s.cursor < 16 || s.cursor > 30 ||
          !team(c, save, c->byte(p + 17), &s.left, &s) ||
          !team(c, save, c->byte(p + 18), &s.right, &s) ||
          !label(c, emeraldAddress(0x0860d350) + 4 * (s.cursor - 16), s.heading,
                 sizeof s.heading) ||
          !menuText(c, 0x02021fc4, 160, s.commentary, sizeof s.commentary))
        return false;
    } else if (row >= 16 || !team(c, save, c->byte(emeraldAddress(order) + row), &s.left, &s))
      return false;
  }
  *out = s;
  return true;
}
