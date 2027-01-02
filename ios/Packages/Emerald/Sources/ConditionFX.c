#include "Edition.h"
#include "GameRead.h"
#include "ConditionFX.h"
#include "BattleReader.h"
#include "BagText.h"

// English BPEE rev 0. battleRead owns the cartridge, callback, script,
// controller, party identity and printer checks. Read supplementary fields
// only after that gate. All string addresses below are on the cartridge.
enum {
    bufferA = 0x02023064, effectBattler = 0x0202420e, chooser = 0x02024337,
    weather = 0x020243cc, moveNames = 0x0831977c, abilities = 0x0831b6db,
    items = 0x085839a0, stats = 0x085cbe00, tables = 0x085cc834, tablesEnd = 0x085cc980
};

static unsigned byte(const GameReadPort *c, unsigned p) { return c->byte(p); }
static unsigned packed16(const GameReadPort *c, unsigned p) { return byte(c, p) | byte(c, p+1) << 8; }

// The print controller releases the buffer for waitmessage. Recover the
// exact string ID from the preceding printstring / printfromtable opcode,
// and require the attacker's packet to agree. Never reuse an idle packet
// during a pause, a new script, or a different battler's command.
static int heldMessage(const GameReadPort *c, const BattleFrame *f) {
    unsigned pc = f->script;
    if (f->executing || f->opcode != 0x12 || pc < 0x08000005 || f->printing ||
        f->waitDuration <= 0 || f->waitElapsed >= f->waitDuration) return -1;
    if (byte(c, pc-5) == 0x13) {
        unsigned p = packed16(c, pc-4) | packed16(c, pc-2) << 16;
        unsigned index = byte(c, chooser);
        if (p >= emeraldAddress(tables) && p < emeraldAddress(tablesEnd) && !(p & 1) && p+2*index < emeraldAddress(tablesEnd))
            return c->half(p+2*index);
    }
    return byte(c, pc-3) == 0x10 ? (int)packed16(c, pc-2) : -1;
}

static bool identify(const GameReadPort *c, const BattleFrame *f, ConditionFXState *s) {
    if (f->count != 2 || f->outcome || f->menu || f->levelBox.slot >= 0 ||
        f->opcode < 0 || !f->text[0] || !f->textOffset) return false;
    for (int i = 0; i < 2; ++i) {
        const BattleBattler *b = &f->battlers[i];
        if (b->absent || b->slot != b->partyIndex) return false;
    }
    // A contact ability can still fire after its owner has fainted.
    if (f->printerOwner >= 0) {
        s->owner = f->printerOwner;
        const BattleBattler *b = &f->battlers[s->owner];
        if (b->command != BattlePrint || f->executing != (1u << s->owner)) return false;
        s->message = b->stringID;
    } else {
        s->owner = f->attacker;
        s->message = heldMessage(c, f);
        if (s->owner < 0 || s->message < 0) return false;
        unsigned p = bufferA + 512*s->owner;
        if (byte(c, p) != BattlePrint || (int)packed16(c, p+2) != s->message) return false;
    }
    s->frame = f->frame;
    s->script = f->script;
    s->player = f->battlers[0].mon.personality;
    s->opponent = f->battlers[1].mon.personality;
    s->printing = f->printing;
    s->waiting = f->waiting;
    s->step = f->printerStep;
    s->offset = f->textOffset;
    s->waitElapsed = f->waitElapsed;
    s->waitDuration = f->waitDuration;
    memcpy(s->text, f->text, sizeof(s->text));
    return true;
}

static bool subject(const BattleFrame *f, ConditionFXState *s, int id, int kind) {
    if (id < 0 || id > 1) return false;
    const BattleBattler *b = &f->battlers[id];
    s->kind = kind;
    s->source = s->subject = id;
    s->status = b->mon.status;
    s->status2 = b->status2;
    s->status3 = b->status3;
    memcpy(s->name, b->mon.nickname, sizeof(s->name));
    return true;
}

static bool label(const GameReadPort *c, ConditionFXState *s, unsigned address) {
    return address >= 0x08000000 && address <= 0x08fffff0 &&
           menuText(c, address, 16, s->label, sizeof(s->label));
}

// STATUS1 sleep and toxic counters are not additional events. Likewise
// confusion and attraction are independent of a concurrent major ailment.
static bool ailment(const GameReadPort *c, const BattleFrame *f, ConditionFXState *s,
                     int who, int kind, int condition) {
    static const unsigned names[] = {
        [ConditionSleep] = 0x085ccb4a, [ConditionPoison] = 0x085ccb50,
        [ConditionBurn] = 0x085ccb57, [ConditionParalysis] = 0x085ccb5c,
        [ConditionFreeze] = 0x085ccb66, [ConditionConfusion] = 0x085ccb6a,
        [ConditionLove] = 0x085ccb74, [ConditionToxic] = 0x085eae45
    };
    if (!subject(f, s, who, kind)) return false;
    s->ailment = condition;
    bool present;
    switch (condition) {
        case ConditionSleep: present = s->status & 7; break;
        case ConditionPoison: present = s->status & 8; break;
        case ConditionToxic: present = s->status & 128; break;
        case ConditionBurn: present = s->status & 16; break;
        case ConditionFreeze: present = s->status & 32; break;
        case ConditionParalysis: present = s->status & 64; break;
        case ConditionConfusion: present = s->status2 & 7; break;
        case ConditionLove: present = s->status2 & 0xf0000; break;
        default: return false;
    }
    return present == (kind != ConditionRecovery) && label(c, s, emeraldAddress(names[condition]));
}

static bool ability(const GameReadPort *c, const BattleFrame *f, ConditionFXState *s, unsigned p, int source) {
    if (source < 0 || source > 1) return false;
    // The packet embeds the ability list used by the printer. Its last
    // ability register can instead name a prior action or a different mon.
    int id = byte(c, p+16+source);
    if (!id || id > 77 || id != f->battlers[source].ability) return false;
    s->source = source;
    s->ability = id;
    return menuText(c, emeraldAddress(abilities)+13*id, 13, s->cause, sizeof(s->cause));
}

static bool stage(const GameReadPort *c, const BattleFrame *f, ConditionFXState *s, int stat, int sign) {
    if (stat < 1 || stat > 7) return false;
    s->stat = stat;
    s->direction = sign;
    s->stage = (int)f->battlers[s->subject].stages[stat] - 6;
    return label(c, s, c->word(emeraldAddress(stats)+4*stat));
}

static bool moveCondition(const GameReadPort *c, const BattleFrame *f, ConditionFXState *s,
                          int who, int kind, int move) {
    return move >= 1 && move <= 354 && subject(f, s, who, kind) &&
           label(c, s, emeraldAddress(moveNames)+13*move);
}

// BPEE string IDs, not keyword matches. The actors are the substitutions
// in the corresponding ROM templates. Do not infer any effect from HP,
// bar requests, hit markers, stale move results or ability/item possession.
static bool decode(const GameReadPort *c, const BattleFrame *f, ConditionFXState *s) {
    unsigned p = bufferA + 512*s->owner;
    int a = f->attacker, t = f->target, effect = byte(c, effectBattler), script = byte(c, p+11);
    if (a < 0 || t < 0) return false;
    const BattleBattler *user = &f->battlers[a], *target = &f->battlers[t];
    // Distinguish the plain infliction from the template that names a
    // specific ability. Both can occur with the same ability in the packet.
    static const struct { int condition; bool triggered; } inflict[] = {
        [35] = {ConditionSleep, false},     [36] = {ConditionSleep, true},
        [40] = {ConditionPoison, false},    [41] = {ConditionPoison, true},
        [44] = {ConditionToxic, false},
        [46] = {ConditionBurn, false},      [47] = {ConditionBurn, true},
        [49] = {ConditionFreeze, false},    [50] = {ConditionFreeze, true},
        [55] = {ConditionParalysis, false}, [56] = {ConditionParalysis, true},
        [67] = {ConditionConfusion, false}
    };
    unsigned id = s->message;
    if (id < sizeof(inflict)/sizeof(*inflict) && inflict[id].condition)
        return ailment(c, f, s, effect, ConditionAilment, inflict[id].condition) &&
               (!inflict[id].triggered || ability(c, f, s, p, script));
    // On a blocked or redirected hit the script battler can still be
    // the attacker. These replies name the target's ability. Confirm the
    // live skill as well as the printer packet before placing a badge.
    static const uint8_t reacted[] = {
        [195] = 5,  [196] = 6,  [207] = 24, [306] = 43,
        [310] = 56, [311] = 60, [313] = 64, [332] = 26,
    };
    if (id < sizeof(reacted) && reacted[id])
      return target->ability == reacted[id] &&
             subject(f, s, t, ConditionAbility) && ability(c, f, s, p, t);
    switch (s->message) {
        case 213: case 214: case 215: case 216: { // attacker's / target's stat rose / fell
            int who = id == 213 || id == 215 ? a : t;
            // gBattleTextBuff1 = B_BUFF_PLACEHOLDER_BEGIN, B_BUFF_STAT, index, EOS.
            return byte(c, p+20) == 0xfd && byte(c, p+21) == 5 && byte(c, p+23) == 0xff &&
                   subject(f, s, who, ConditionStage) &&
                   stage(c, f, s, byte(c, p+22), s->message <= 214 ? 1 : -1);
        }
        case 42: return ailment(c, f, s, a, ConditionResidual,
                                user->mon.status & 128 ? ConditionToxic : ConditionPoison);
        case 48: return ailment(c, f, s, a, ConditionResidual, ConditionBurn);
        case 51: return ailment(c, f, s, a, ConditionAilment, ConditionFreeze);
        case 52: return ailment(c, f, s, t, ConditionRecovery, ConditionFreeze);
        case 53: case 54: return ailment(c, f, s, a, ConditionRecovery, ConditionFreeze);
        case 57: return ailment(c, f, s, a, ConditionAilment, ConditionParalysis);
        case 59: return ailment(c, f, s, t, ConditionRecovery, ConditionParalysis);
        case 65: case 122: return ailment(c, f, s, a, ConditionAilment, ConditionConfusion);
        case 66: return ailment(c, f, s, a, ConditionRecovery, ConditionConfusion);
        case 69: return ailment(c, f, s, t, ConditionAilment, ConditionLove);
        case 70: case 71: return ailment(c, f, s, a, ConditionAilment, ConditionLove);
        case 82: case 83: case 107: return ailment(c, f, s, a, ConditionAilment, ConditionSleep);
        case 108: case 110: return ailment(c, f, s, a, ConditionRecovery, ConditionSleep);
        case 310: return ailment(c, f, s, a, ConditionAilment, ConditionLove) &&
                         ability(c, f, s, p, t);

        // Only the named effect, never the size of a tick. Use the binding
        // move embedded in this line, not the most recently selected attack.
        case 94: case 95:
            return byte(c, p+20) == 0xfd && byte(c, p+21) == 2 && byte(c, p+24) == 0xff &&
                   moveCondition(c, f, s, a, s->message == 94 ? ConditionResidual : ConditionRecovery,
                                 packed16(c, p+22));
        case 102: return (c->half(weather) & 0x18) &&
                         moveCondition(c, f, s, a, ConditionResidual, 201); // Sandstorm
        case 103: return (c->half(weather) & 0x80) &&
                         moveCondition(c, f, s, a, ConditionResidual, 258); // Hail
        case 104: return (target->status3 & 4) && moveCondition(c, f, s, t, ConditionVolatile, 73);
        case 106: return (user->status3 & 4) && moveCondition(c, f, s, a, ConditionResidual, 73);
        case 158: return !(user->status3 & 4) && moveCondition(c, f, s, a, ConditionRecovery, 73);
        case 145: return (user->status2 & 0x08000000) && moveCondition(c, f, s, a, ConditionResidual, 171);
        case 147: return (user->status2 & 0x10000000) && moveCondition(c, f, s, a, ConditionResidual, 174);
        case 149: return moveCondition(c, f, s, script, ConditionResidual, 191); // Spikes
        case 151: return moveCondition(c, f, s, a, ConditionResidual, 195); // Perish Song
        case 178: return moveCondition(c, f, s, t, ConditionResidual, 273); // Wish
        case 180: return (user->status3 & 0x400) && moveCondition(c, f, s, a, ConditionResidual, 275);
        case 182: return (target->status3 & 0x1800) && moveCondition(c, f, s, t, ConditionVolatile, 281);
        case 99: return (user->status2 & 0x100000) && moveCondition(c, f, s, a, ConditionVolatile, 116);
        case 143: return (target->status2 & 0x4000000) &&
                         (f->move == 169 || f->move == 212 || f->move == 335) &&
                         moveCondition(c, f, s, t, ConditionVolatile, f->move);
        case 315: return (user->status3 & (1u<<16)) && moveCondition(c, f, s, a, ConditionVolatile, 300);
        case 316: return (user->status3 & (1u<<17)) && moveCondition(c, f, s, a, ConditionVolatile, 346);

        case 194: case 205: // Speed Boost / Intimidate
            return subject(f, s, s->message == 194 ? script : t, ConditionStage) &&
                   ability(c, f, s, p, script) &&
                   (s->message == 194 ? stage(c, f, s, 3, 1) : stage(c, f, s, 1, -1));
        case 193:
        case 206:
        case 208:
        case 308:
        case 309:
        case 312:
        case 331:
        case 356:
          return subject(f, s, script, ConditionAbility) &&
                 ability(c, f, s, p, script);
        case 197: case 198: case 199: case 200: case 201: case 202: case 203: case 204:
            return subject(f, s, t, ConditionAbility) && ability(c, f, s, p, t);
        case 305: case 347:
            return subject(f, s, effect, ConditionAbility) && ability(c, f, s, p, effect);
        case 307:
            return subject(f, s, a, ConditionAbility) && ability(c, f, s, p, a);

        // Both held consumables and trainer medicines use these result
        // strings. The packet survives consumption. Ignore "used" preambles,
        // balls and choice locks, which belong to other presentations.
        case 291: case 292: case 293: case 294: case 295: case 296: case 297:
        case 298: case 299: case 300: case 301: case 324: case 325: case 326: case 342:
            s->item = packed16(c, p+8);
            return s->item > 0 && s->item < 377 && subject(f, s, script, ConditionItem) &&
                   menuText(c, emeraldAddress(items)+44*s->item, 14, s->label, sizeof(s->label));
        default: return false;
    }
}

bool conditionFXRead(ConditionFXState *out) {
    if (!out) return false;
    *out = (ConditionFXState){0};
    BattleFrame f;
    if (!battleRead(&f)) return false;
    const GameReadPort *c = gameReadFrame();
    ConditionFXState s = {0};
    if (!identify(c, &f, &s) || !decode(c, &f, &s)) return false;
    *out = s;
    return true;
}

bool conditionFXVisible(void) {
    ConditionFXState s;
    return conditionFXRead(&s);
}
