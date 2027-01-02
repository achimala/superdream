#include "Edition.h"
#include "GameRead.h"
// Local to LearnMove.c. The field machine sequence uses Bag's text task,
// Party's printer and its own return address on the shared move picker.
// gMoveToLearn belongs to battles and is stale throughout this sequence.
enum {
    fieldBag = 0x081aad5d, reloadBag = 0x081aad8d, bagState = 0x0203ce54, currentItem = 0x0203ce7c,
    teachParty = 0x081b01b1, partyState = 0x0203cec4, returnBag = 0x081b6255,
    openTeaching = 0x081b617d, openParty = 0x081b01e1,
    openPicker = 0x081b70b9, returnTeaching = 0x081b70f1,
    str4 = 0x02021fc4, afterPrint = 0x0300117c, fieldMenu = 0x0203cd90,
    fieldWindows = 0x02020004, memberBoxes = 0x0203cedc, partyInput = 0x081b1371,
    fieldPrinter = printer + 6*36
};

enum {
    reminderMenu = 0x0816082d, reminderData = 0x0203bc34, reminderParty = 0x081b9589,
    returnReminder = 0x08160741, reminderSlot = 0x020375e0
};

// This party menu and Summary are used by many scripts. Verify Fallarbor's
// paused script independently of the menu callbacks before offering input.
static bool atReminder(const GameReadPort *c, unsigned pc) {
    unsigned save = word(c, 0x03005d8c);
    return save >= 0x02000000 && save <= 0x0203fffa && !(save & 3) &&
           half(c, save+4) == 0x0705 && byte(c, 0x03000f2c) && word(c, 0x03000e48) == pc;
}

static bool reminderTeam(const GameReadPort *c) {
    return word(c, partyState+4) == emeraldAddress(reminderParty) && byte(c, partyState+12) == 7 &&
           byte(c, partyState+15) == 11 && atReminder(c, emeraldAddress(0x082013e2));
}

// One-time tutors share a script but each map object supplies its own
// tutor index. Read the caller's operand, not the special variable: Party
// overwrites that variable with the chosen move slot on the return trip.
static unsigned townOffer(const GameReadPort *c) {
  unsigned caller = word(c, 0x03000e4c), id = half(c, 0x020375f2);
  if (caller < emeraldAddress(0x082c7f56) || caller > emeraldAddress(0x082c82fe) ||
      (caller - emeraldAddress(0x082c7f56)) % 0x68 || !id)
    return 0;
  unsigned events = word(c, 0x0203731c);
  if (events < 0x08000000 || events > 0x08fffff0 || (events & 3) ||
      byte(c, events) < id)
    return 0;
  unsigned objects = word(c, events + 4);
  if (objects < 0x08000000 || objects > 0x09000000 - id * 24 || (objects & 3))
    return 0;
  unsigned actor = objects + (id - 1) * 24;
  if (byte(c, actor) != id || word(c, actor + 16) != caller - 0x40)
    return 0;
  unsigned index = byte(c, caller - 7);
  if (index >= 30 || byte(c, caller - 6))
    return 0;
  return half(c, emeraldAddress(0x0861500c) + index * 2);
}

// Both Frontier tutors leave the same script suspended while Party and
// Summary run. The script keeps the row and desk through the rewrite, even
// when the move slot overwrites the tutor index in the special variables.
static unsigned tutorOffer(const GameReadPort *c) {
  if (word(c, partyState + 4) != emeraldAddress(0x080861cd) || !byte(c, 0x03000f2c))
    return 0;
  unsigned pc = word(c, 0x03000e48);
  if (pc == emeraldAddress(0x082c832a))
    return townOffer(c);
  if (pc != emeraldAddress(0x082656ad))
    return 0;
  unsigned save = word(c, 0x03005d8c);
  if (save < 0x02000000 || save > 0x02040000 - 0x13ba || (save & 3) ||
      half(c, save + 4) != 0x311a)
    return 0;
  unsigned row = half(c, save + 0x13b6), desk = half(c, save + 0x13b8);
  if (row >= 10 || desk > 1 || half(c, 0x020375f2) != 2 + desk ||
      half(c, save + 0x13b4) != 9 + desk || half(c, 0x020375e0) != 9 + desk)
    return 0;
  return half(c, emeraldAddress(0x085b31f8) + 2 * (10 * desk + row));
}

static unsigned teamSprite(const GameReadPort *c, int i) {
    unsigned boxes = word(c, memberBoxes);
    if (boxes < 0x02000000 || boxes > 0x0203ffa0 || i < 0 || i >= 6) return 0;
    unsigned id = byte(c, boxes + 16*i+9);
    unsigned p = 0x02020630 + 68*id;
    return id < 64 && (byte(c, p+62)&5) == 1 ? p : 0;
}

bool learnMemberIcon(int i, uint32_t pixels[1024]) {
    const GameReadPort *c = gameReadFrame();
    if (!pixels || !c || word(c, callback) != emeraldAddress(teachParty) ||
        word(c, tasks) != emeraldAddress(partyInput) ||
        (word(c, partyState + 4) != emeraldAddress(returnBag) && !reminderTeam(c) &&
         !tutorOffer(c)) ||
        i >= (int)byte(c, partyCount))
      return false;
    unsigned sprite = teamSprite(c, i);
    return sprite && menuIcon(c, sprite, pixels);
}

// Read the compatibility line directly from the party card. English
// ABLE!, NOT ABLE! and LEARNED have distinct widths and ink counts.
// Don't try to infer the member's previous moves from species.
static bool teamCard(const GameReadPort *c, unsigned i, LearnMember *out) {
    unsigned slot = playerParty + 100*i, window = fieldWindows + 12*i;
    unsigned pixels = word(c, window+8), width = byte(c, window+3), sprite = teamSprite(c, i);
    if (byte(c, slot+18) != 2 || !readPartyName(c, slot+8, 10, out->name) ||
        !sprite || pixels < 0x02000000 || pixels > 0x0203f740 ||
        width != (i ? 18 : 10) || byte(c, window+4) != (i ? 3 : 7)) return false;
    out->level = byte(c, slot+84);
    unsigned sheet = word(c, sprite+12);
    for (int id = 1; id <= 439; id++)
        if (word(c, emeraldAddress(0x0857bca8)+id*4) == sheet) { out->species = id; break; }
    if (!out->level || out->level > 100 || !out->species || out->species == 412) return false;
    unsigned left = i ? 77 : 12, top = i ? 6 : 36;
    int span = 0, ink = 0;
    for (unsigned y = top; y < top+10; y++) {
        for (unsigned x = left; x < left+52; x++) {
            unsigned offset = ((y/8)*width + x/8)*32 + y%8*4 + x%8/2;
            if (((byte(c, pixels+offset) >> (x%2*4)) & 15) == 3) {
                if ((int)(x-left+1) > span) span = x-left+1;
                ink++;
            }
        }
    }
    if (span == 26 && ink == 87) out->status = CanLearn;
    else if (span == 47 && ink == 144) out->status = CannotLearn;
    else if (span == 41 && ink == 143) out->status = AlreadyLearned;
    else return false;
    return true;
}

static bool teachText(const GameReadPort *c, LearnMoveState *s, unsigned task) {
    unsigned window = s->reminder ? 3 : 6, source = printer+36*window;
    unsigned end = word(c, source), active = byte(c, source+27);
    unsigned step = byte(c, source+28);
    if (byte(c, source+4) != window || byte(c, source+5) != 1 ||
        active > 1 || step > 6) return false;
    if (!s->reminder && task == emeraldAddress(0x081b7089)) {
      // The sole non-expanded string is printed straight from ROM.
      // One byte per glyph, then WAIT_BUTTON and EOS. Do not reveal
      // another glyph while the printer advances through those controls.
      enum { start = 0x085e9b96, wait = 0x085e9bb5 };
      char question[128];
      if (end < emeraldAddress(start) || end > emeraldAddress(wait) + 3 || byte(c, emeraldAddress(wait) + 1) != 9 ||
          byte(c, emeraldAddress(wait) + 2) != 255 ||
          !menuTextUntil(c, emeraldAddress(start), sizeof(question), question, sizeof(question),
                         0xfc) ||
          strlen(question) != emeraldAddress(wait) - emeraldAddress(start))
        return false;
      size_t used = end < emeraldAddress(wait) ? end - emeraldAddress(start) : emeraldAddress(wait) - emeraldAddress(start);
      memcpy(s->message, question, used);
      s->message[used] = 0;
    } else {
        if (end < str4 || end > str4+256) return false;
        size_t used = 0;
        for (unsigned p = str4; p < end;) {
            unsigned ch = byte(c, p++);
            if (ch == 255) {
                if (active || p != end) return false;
                break;
            }
            if (ch == 0xfb) {
                if (p < end || step != 2) used = 0;
                continue;
            }
            if (ch == 0xfc) {
                if (p == end) return false;
                switch (byte(c, p++)) {
                    case 8: p++; break;
                    case 9: break;
                    case 16: p += 2; break;
                    default: return false;
                }
                if (p > end) return false;
                continue;
            }
            char glyph[32] = " ";
            if (ch != 0xfe && !readPartyName(c, p-1, 1, glyph)) return false;
            size_t length = strlen(glyph);
            if (used+length >= sizeof(s->message)) return false;
            memcpy(s->message+used, glyph, length);
            used += length;
        }
        s->message[used] = 0;
        if (!active && (!used || byte(c, end-1) != 255)) return false;
    }
    if (s->mode != LearnMessage) {
        s->cursor = byte(c, fieldMenu+2);
        if (active || s->cursor > 1 || byte(c, fieldMenu+4) != 1 ||
            byte(c, fieldMenu+5) != (s->reminder ? 5 : s->mode == LearnTeach ? 7 : 8)) return false;
        s->ready = true;
    } else {
        // The "learned" page becomes interactive only after the fanfare.
        bool fanfare = s->reminder ? s->step == 33 : task == emeraldAddress(0x081b6f99) && !activeTask(c, emeraldAddress(0x080a3141));
        s->waiting = (active && (step == 1 || step == 2)) || task == emeraldAddress(0x080fdfbd) || fanfare;
        s->ready = active || s->waiting;
    }
    return true;
}

static bool recipients(const GameReadPort *c, LearnMoveState *s) {
    s->mode = LearnTeam;
    s->teamCount = byte(c, partyCount);
    s->cursor = byte(c, partyState+13);
    if (!s->teamCount || s->teamCount > 6 ||
        (!s->reminder && byte(c, partyState + 15) != (s->tutor ? 12 : 3)) ||
        (s->cursor >= s->teamCount && s->cursor != 7) ||
        !menuText(c, str4, 48, s->message, sizeof(s->message)))
      return false;
    for (int i = 0; i < s->teamCount; ++i)
        if (!teamCard(c, i, &s->team[i])) return false;
    s->ready = !(byte(c, fade)&128);
    if (s->tutor && !s->ready && word(c, fade - 7) == 0xffffffff) {
      unsigned mix = (half(c, fade - 3) >> 6) & 31;
      if (mix > 16)
        return false;
      unsigned lead = (byte(c, fade + 3) & 4) ? 1 : 2;
      s->dim = mix + lead > 16 ? 16 : mix + lead;
    }
    return true;
}

static bool machineOffer(const GameReadPort *c, unsigned cb,
                         LearnMoveState *s) {
  unsigned item = half(c, currentItem);
  if (item < 289 || item > 346 || word(c, bagState + 4) != emeraldAddress(0x08086195) ||
      byte(c, bagState + 8) != 0 || byte(c, bagState + 9) != 2)
    return false;
  s->machine = item - 288;
  s->candidate = half(c, 0x08615b94 + (item - 289) * 2);
  unsigned task = word(c, tasks);
  if (cb == emeraldAddress(fieldBag)) {
    unsigned after = word(c, afterPrint);
    if (task == emeraldAddress(0x081ab931) && after == emeraldAddress(0x080fe025))
      return true;
    if (!byte(c, tasks + 4) || (after != emeraldAddress(0x080fdf91) && after != emeraldAddress(0x080fe025)) ||
        word(c, fieldWindows + 72) != 0x1b0f0201)
      return false;
    switch (emeraldKey(task)) {
    case 0x08121f3d:
    case 0x080fdfbd:
      s->mode = LearnMessage;
      break;
    case 0x08121fdd:
      if (after != emeraldAddress(0x080fe025))
        return false;
      s->mode = LearnTeach;
      break;
    default:
      return false;
    }
    return teachText(c, s, task);
  }
  if (cb == emeraldAddress(openTeaching))
    return word(c, afterPrint) == emeraldAddress(0x080fe025);
  return true;
}

static bool teaching(const GameReadPort *c, unsigned cb, LearnMoveState *s) {
  unsigned task = word(c, tasks);
  s->step = task;
  s->candidate = tutorOffer(c);
  if (s->candidate) {
    if (cb == emeraldAddress(fieldBag) || cb == emeraldAddress(reloadBag) || cb == emeraldAddress(openTeaching) ||
        cb == emeraldAddress(returnBag))
      return false;
    s->tutor = true;
  } else {
    if (!machineOffer(c, cb, s))
      return false;
    if (cb == emeraldAddress(fieldBag) || cb == emeraldAddress(openTeaching))
      return true;
    if (word(c, partyState + 4) != emeraldAddress(returnBag))
      return false;
  }
  if (cb == emeraldAddress(openParty) || cb == emeraldAddress(returnBag) || cb == emeraldAddress(reloadBag))
    return true;
  if (cb != emeraldAddress(teachParty))
    return half(c, partyState + 18) == (unsigned)s->candidate;
  if (!byte(c, tasks + 4))
    return false;
  if (task == emeraldAddress(partyInput))
    return recipients(c, s);
  if (task == emeraldAddress(0x081b12f9))
    return true;
  if (half(c, partyState + 18) != (unsigned)s->candidate)
    return false;
  switch (emeraldKey(task)) {
  case 0x081b711d:
  case 0x081b6eb5:
    return true;
  case 0x081b7029:
    s->mode = LearnReplace;
    break;
  case 0x081b72c9:
    s->mode = LearnStop;
    break;
  case 0x081b6ff5:
  case 0x081b7089:
  case 0x081b71d5:
  case 0x081b7295:
  case 0x081b6795:
  case 0x081b6f61:
  case 0x081b6f99:
    s->mode = LearnMessage;
    break;
  default:
    return false;
  }
  return teachText(c, s, task);
}

// Read the live level-up list, including its separate Cancel sentinel. Never
// recompute which moves a particular species or level ought to remember.
static bool reminder(const GameReadPort *c, unsigned cb, LearnMoveState *s) {
    s->reminder = true;
    if (cb == emeraldAddress(teachParty)) {
        if (!reminderTeam(c) || !byte(c, tasks+4)) return false;
        if (word(c, tasks) == emeraldAddress(0x081b12f9)) return true;
        return word(c, tasks) == emeraldAddress(partyInput) && recipients(c, s);
    }
    if (!atReminder(c, emeraldAddress(0x08201418))) return false;
    if (cb == emeraldAddress(returnReminder)) return true;
    unsigned p = word(c, reminderData);
    if (p < 0x02000000 || p > 0x02040000-0x118 || (p&3)) return false;
    s->step = byte(c, p);
    // Once the cartridge applies a move or gives up, the script variable
    // changes from the party slot into a success boolean.
    unsigned slot = byte(c, p+0x44), count = byte(c, partyCount);
    bool done = s->step == 14 || s->step == 15 || s->step >= 30;
    if (slot >= count || count > 6 ||
        (done ? half(c, reminderSlot) > 1 : half(c, reminderSlot) != slot)) return false;
    unsigned member = playerParty+100*slot;
    s->slot = slot;
    s->level = byte(c, member+84);
    if (byte(c, member+18) != 2 || !s->level || s->level > 100 ||
        !readPartyName(c, member+8, 10, s->nickname)) return false;

    unsigned n = byte(c, p+0x110), visible = byte(c, p+0x111), id = byte(c, p+0x112);
    unsigned list = tasks+id*40, offset = half(c, reminderData+4), row = half(c, reminderData+6);
    unsigned tab = byte(c, reminderData+8);
    if (n < 2 || n > 25 || visible != (n < 6 ? n : 6) || offset+visible > n ||
        row >= visible || tab > 1 || id >= 16 || word(c, list) != emeraldAddress(0x081ae459) ||
        byte(c, list+4) != 1 || word(c, list+8) != p+0x48 ||
        half(c, list+20) != n || half(c, list+22) != visible ||
        half(c, list+32)+visible > n || half(c, list+34) >= visible) return false;
    // Redrawing a scrolled window can take several VBlanks. Expose the
    // list task's new cursor but wait for both copies before allowing input.
    bool synced = half(c, list+32) == offset && half(c, list+34) == row;
    s->recallCount = n-1;
    for (unsigned i = 0; i < n-1; ++i) {
        unsigned move = half(c, p+0x12+2*i);
        if (!move || move > 354 || word(c, p+0x4c+8*i) != move ||
            word(c, p+0x48+8*i) != emeraldAddress(0x0831977c)+13*move) return false;
        s->recall[i] = move;
    }
    if (word(c, p+0x4c+8*(n-1)) != 0xfffffffe) return false;
    s->cursor = half(c, list+32)+half(c, list+34);
    s->contest = tab != 0;
    if (s->cursor < s->recallCount) s->candidate = s->recall[s->cursor];
    switch (s->step) {
        case 0: case 1: case 3: case 4: case 5: case 6:
            s->mode = LearnRecall;
            s->ready = synced && s->step == (tab ? 6 : 4) && !(byte(c, fade)&128);
            return true;
        case 9: s->mode = LearnRecallOffer; break;
        case 13: s->mode = LearnRecallExit; break;
        case 18: s->mode = LearnReplace; break;
        case 26: s->mode = LearnStop; break;
        case 8: case 12: case 17: case 19: case 25: case 30: case 31: case 32: case 33:
            s->mode = LearnMessage;
            break;
        case 14: case 15: case 16: case 20: case 24: case 27: case 28: case 29:
            return true; // loading, printing setup and departures
        default: return false;
    }
    if (s->step == 12 || s->step == 13) s->candidate = 0;
    else if (!s->candidate) return false;
    return teachText(c, s, 0);
}
