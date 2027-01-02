#include "Edition.h"
#include "Factory.h"
#include "GameRead.h"
#include "PartySummary.h"
#include "PartyName.h"
#include "PartyPartner.h"
#include "TowerMultiParty.h"
#include "BagText.h"
#include "BagIcon.h"

static unsigned byte(const GameReadPort *c, unsigned a) { return c->byte(a); }
static unsigned half(const GameReadPort *c, unsigned a) { return c->half(a); }
static unsigned word(const GameReadPort *c, unsigned a) { return c->word(a); }
enum {
    screen = 0x0203cf1c, task = 0x03005e00, playerParty = 0x020244ec,
    page = 0x081c0511, pageTurn = 0x081c0b8d, pageFinish = 0x081c0c69,
    nextMon = 0x081c0705, detail = 0x081c0f45, swapping = 0x081c12e5, fade = 0x081c0485,
    speciesInfo = 0x083203cc, speciesNames = 0x083185c8, hoennDex = 0x0831d94c,
    moveNames = 0x0831977c, moveStats = 0x0831c898, moveText = 0x0861c524,
    typeNames = 0x0831ae38, abilityNames = 0x0831b6db, abilityText = 0x0831bad4,
    natures = 0x0861cb50, regions = 0x085a147c, items = 0x085839a0,
    contestMoves = 0x0858c2b4, effects = 0x0858cdcc, effectText = 0x08587c50,
    xpTable = 0x0831f72c
};

static bool towerSwitchSummary(const GameReadPort *c) {
  return towerSwitchRequest(c) && word(c, 0x03005d60) == emeraldAddress(0x08059829) &&
         word(c, 0x0203cec8) == emeraldAddress(0x08059d41) && byte(c, 0x0203ced0) == 0x21;
}

// Party, battle and Factory summaries use the same display copy.
// Teaching moves, PC boxes and eggs have separate inputs or different data.
bool partySummaryVisible(void) {
    const GameReadPort *c = gameReadFrame();
    if (!c) return false;
    if (word(c,0x030022c4) == emeraldAddress(0x081b3895))
      return word(c, task) == emeraldAddress(fade) && word(c, 0x03005d60) == emeraldAddress(0x08059829) &&
             (stevenRequest(c, BattleChooseParty) || towerSwitchSummary(c));
    // Summary no longer owns its display copy while either rental
    // board rebuilds. Retain the inspected card without reading freed data.
    if (factoryBoardSetup(c, word(c, 0x030022c4))) {
      unsigned p = word(c, screen);
      return p >= 0x02000000 && p <= 0x0203be00 && !(p & 3);
    }
    if (word(c,0x030022c4) != emeraldAddress(0x081bfab5)) return false;
    if (word(c, 0x02022fec) == TowerPartyBattle && !towerSwitchSummary(c))
      return false;
    unsigned p = word(c,screen);
    return p >= 0x02000000 && p <= 0x0203be00 &&
           (factorySummary(c, p) ||
            (word(c, p) == playerParty && word(c, p + 4) == emeraldAddress(0x081b3895) &&
             byte(c, p + 0x40bc) < 2));
}

bool partySummaryRead(PartySummaryState *s) {
    if (!s || !partySummaryVisible()) return false;
    const GameReadPort *c = gameReadFrame();
    // One callback runs after the summary releases its display copy,
    // before the partner picker is rebuilt with the last inspected member.
    if (word(c, 0x030022c4) == emeraldAddress(0x081b3895) ||
        factoryBoardSetup(c, word(c, 0x030022c4))) {
      *s = (PartySummaryState){.changing = true};
      return true;
    }
    unsigned p = word(c,screen), fn = word(c,task);
    if (!byte(c,task+4)) return false;
    if (fn == emeraldAddress(nextMon) || fn == emeraldAddress(pageTurn) || fn == emeraldAddress(pageFinish) || fn == emeraldAddress(fade)) {
        *s = (PartySummaryState){.changing=true};
        return true;
    }
    if (fn != emeraldAddress(page) && fn != emeraldAddress(detail) && fn != emeraldAddress(swapping)) return false;
    unsigned tab = byte(c,p+0x40c0), row = byte(c,p+0x40be), count = byte(c,p+0x40bf)+1;
    // Multi sets maxMonIndex from the contiguous prefix, but Down visits 0, 2,
    // 1, 4.
    bool tower = towerSwitchSummary(c);
    if (tower) {
      if (count != byte(c, playerParty - 3) || byte(c, p + 0x40bc) != 1 ||
          towerPartyRow(row) >= 4)
        return false;
      static const unsigned position[] = {0, 2, 1, 3};
      row = position[towerPartyRow(row)];
      count = 4;
    }
    if (row >= count || count > 6 ||
        (!tower && !factorySummary(c, p) &&
         count != byte(c, playerParty - 3)) ||
        tab > 3 || (tab < 2 && fn != emeraldAddress(page)) ||
        half(c, p + 0x70) != half(c, p + 0x72))
      return false;
    // Summary advances through all three of yours before all three of
    // Steven's. Expose that linear position to the previous/next arrows.
    if (byte(c,p+0x40bc) == 1 && word(c,0x02022fec) == BattleStevenTeam) {
        if (!stevenRequest(c,BattleChooseParty) || word(c,0x03005d60) != emeraldAddress(0x08059829))
            return false;
        static const unsigned position[] = {0,3,1,2,4,5};
        row = position[row];
    }
    int first = byte(c,p+0x40c6), cursor = fn == emeraldAddress(swapping) ? byte(c,p+0x40c7) : first;
    if ((fn != emeraldAddress(page) && cursor > 4) || (fn == emeraldAddress(swapping) && first > 3)) return false;
    *s = (PartySummaryState){
        tab, row, count, fn == emeraldAddress(page) ? -1 : cursor, fn == emeraldAddress(swapping) ? first : -1,
        fn != emeraldAddress(page), fn == emeraldAddress(swapping), false, byte(c,p+0x40bc) == 1, !(byte(c,0x02037fdb) & 128)
    };
    return true;
}

static bool label(const GameReadPort *c, unsigned ptr, char *dst, unsigned n) {
    return ptr >= 0x08000000 && ptr <= 0x09000000-n && menuText(c,ptr,n,dst,n);
}

// Read the display copy (offset 0x70 onwards) built by the cartridge itself.
// Its stat order differs from the party roster record.
bool partySummaryProfile(PartyProfile *out) {
    PartySummaryState s;
    if (!out || !partySummaryRead(&s) || s.changing) return false;
    const GameReadPort *c = gameReadFrame();
    unsigned p = word(c,screen), id = half(c,p+0x70);
    if (!id || id > 411 || (id > 251 && id < 277) || byte(c,p+0x1e) != 2) return false;
    unsigned species = emeraldAddress(speciesInfo) + 28*id, nature = word(c,p+0x7c)%25;
    unsigned ability = byte(c,species+22+(byte(c,p+0x77)&1)), item = half(c,p+0x9e);
    unsigned location = byte(c,p+0x79), threshold = byte(c,species+16), level = byte(c,p+0x75);
    unsigned growth = byte(c,species+19), exp = word(c,p+0x80);
    if (!level || level > 100 || !ability || ability > 77 || growth > 5 || item >= 377 ||
        location >= 212 || byte(c,species+6) > 17 || byte(c,species+7) > 17) return false;
    unsigned next = level == 100 ? exp : word(c,emeraldAddress(xpTable)+4*(101*growth+level+1));
    if (next < exp || next > 1640000) return false;
    *out = (PartyProfile){
        .species = id,
        .level = level,
        .hp = half(c, p + 0x90),
        .maxHP = half(c, p + 0x92),
        .dex = half(c, emeraldAddress(hoennDex) + 2 * (id - 1)),
        .metLevel = byte(c, p + 0x7a),
        .trainerID = half(c, p + 0xb8),
        .gender = threshold == 255                                    ? 0
                  : threshold == 254 || byte(c, p + 0x7c) < threshold ? 2
                                                                      : 1,
        .attack = half(c, p + 0x94),
        .defense = half(c, p + 0x96),
        .specialAttack = half(c, p + 0x98),
        .specialDefense = half(c, p + 0x9a),
        .speed = half(c, p + 0x9c),
        .experience = exp,
        .toNext = next - exp,
        .status = word(c, p + 0x5c),
        .rental = factorySummary(c, p)};
    return out->maxHP && out->hp <= out->maxHP && readPartyName(c,p+0x14,10,out->name) &&
        readPartyName(c,p+0xa6,7,out->trainer) && label(c,emeraldAddress(speciesNames)+11*id,out->speciesName,32) &&
        label(c,emeraldAddress(typeNames)+7*byte(c,species+6),out->type1,16) &&
        label(c,emeraldAddress(typeNames)+7*byte(c,species+7),out->type2,16) &&
        label(c,word(c,emeraldAddress(natures)+4*nature),out->nature,24) &&
        label(c,word(c,emeraldAddress(regions)+8*location+4),out->place,64) &&
        label(c,emeraldAddress(abilityNames)+13*ability,out->ability,32) &&
        label(c,word(c,emeraldAddress(abilityText)+4*ability),out->effect,160) &&
        (!item || label(c,emeraldAddress(items)+44*item,out->item,48));
}

bool partySummaryMove(int index, PartyMove *out) {
    PartySummaryState s;
    if (!out || index < 0 || index >= 4 || !partySummaryRead(&s) || s.changing) return false;
    const GameReadPort *c = gameReadFrame();
    unsigned p = word(c,screen), id = half(c,p+0x84+2*index);
    *out = (PartyMove){0};
    if (!id) return true;
    if (id > 354) return false;
    unsigned data = emeraldAddress(moveStats)+12*id, contest = emeraldAddress(contestMoves)+8*id, effect = byte(c,contest);
    unsigned type = byte(c,data+2), base = byte(c,data+4);
    if (type > 17 || effect > 47) return false;
    unsigned boosts = (byte(c,p+0x78) >> (2*index)) & 3;
    *out = (PartyMove){
        .id=id, .pp=byte(c,p+0x8c+index), .maxPP=base+base*boosts/5,
        .accuracy=byte(c,data+3), .power=byte(c,data+1), .category=byte(c,contest+1)&7,
        .appeal=byte(c,emeraldAddress(effects)+4*effect+1)/10, .jam=byte(c,emeraldAddress(effects)+4*effect+2)/10
    };
    return out->category < 5 && out->pp <= out->maxPP &&
        label(c,emeraldAddress(moveNames)+13*id,out->name,32) && label(c,emeraldAddress(typeNames)+7*type,out->type,16) &&
        label(c,word(c,emeraldAddress(moveText)+4*(id-1)),out->description,192) &&
        label(c,word(c,emeraldAddress(effectText)+4*effect),out->effect,192);
}

bool partySummaryPortrait(uint32_t pixels[4096]) {
    PartySummaryState s;
    if (!pixels || !partySummaryRead(&s) || s.changing) return false;
    const GameReadPort *c = gameReadFrame();
    unsigned index = byte(c,word(c,screen)+0x40d3);
    unsigned sprite = 0x02020630+68*index;
    return index < 64 && (byte(c,sprite+62)&5)==1 && menuPortrait(c,sprite,3,pixels);
}
