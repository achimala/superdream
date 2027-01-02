#include "Edition.h"
#include "GameRead.h"
#include "HitResult.h"
#include "BattleReader.h"
#include <string.h>

// BPEE battle string IDs. In particular, failed moves and successful blocks
// can both set MISSED. A critical and effectiveness have separate printers.
static int resultKind(int id) {
    switch (id) {
        case 217: return HitCritical;
        case 221: return HitResisted;
        case 222: return HitStrong;
        case 23: case 105: case 345: return HitMissed;
        case 24: case 101: case 153: case 195: return HitProtected;
        case 26: case 27: case 39: case 124: // avoided damage, no effect
        case 197: case 203: case 306: case 311: case 327: case 332: // ability immunities
            return HitImmune;
        case 96: case 100: return HitRecoil; // crash, ordinary recoil
        case 34: return HitTotal;
        default: return 0;
    }
}

static int message(const GameReadPort *c, const BattleFrame *f) {
    // waitmessage, or the explicit pause following the protection string.
    if ((f->opcode != 0x12 && f->script != emeraldAddress(0x082db558)) ||
        !f->text[0] || f->waitDuration <= f->waitElapsed) return 0;
    if (f->printerOwner >= 0) {
        const BattleBattler *b = &f->battlers[f->printerOwner];
        return b->command == BattlePrint ? b->stringID : 0;
    }
    // The controller yields on the terminator. Its packet remains in A
    // during the script's timed hold. Outside this wait the packet is stale,
    // even when the display buffer still contains the entire previous line.
    if (f->executing || f->printing || f->textOffset <= 0) return 0;
    unsigned packet = 0x02023064 + 512 * f->attacker;
    return c->byte(packet) == BattlePrint ? c->half(packet + 2) : 0;
}

static int strikes(const GameReadPort *c, unsigned pc) {
    // The script builds the number for "Hit ... time(s)!" at 0202447c.
    // Both loops update HP before criticalmessage. The common loop adds
    // one AFTER clearing the message, the three-kick loop BEFORE damage.
    // Never expose gMultiHitCounter (the planned hits remaining).
    bool common = pc >= emeraldAddress(0x082d8dfd) && pc <= emeraldAddress(0x082d8e90);
    bool triple = pc >= emeraldAddress(0x082d9718) && pc <= emeraldAddress(0x082d97d4);
    if ((!common && !triple) || c->word(0x0202447c) != 0x010101fd ||
        c->byte(0x02024481) != 0xff) return 0;
    int n = c->byte(0x02024480);
    if (common && pc >= emeraldAddress(0x082d8e43) && pc <= emeraldAddress(0x082d8e4d)) ++n;
    if (triple && pc >= emeraldAddress(0x082d974e) && pc < emeraldAddress(0x082d9771)) --n;
    return n > 0 && n <= (common ? 5 : 3) ? n : 0;
}

bool hitResultRead(HitResultState *out) {
    if (!out) return false;
    *out = (HitResultState){0};
    BattleFrame f;
    // battleRead validates the ROM revision, callback, script, controllers,
    // roster and the printer cursor, including pages interrupted by VBlank.
    if (!battleRead(&f) || f.menu || f.outcome || f.opcode < 0 ||
        f.move < 1 || f.move > 354 || f.attacker < 0 || f.target < 0) return false;
    const GameReadPort *c = gameReadFrame();
    int id = message(c, &f);
    int kind = resultKind(id);
    // On an immune target the three-kick loop branches straight out of
    // typecalc with its tentative increment still in the number buffer.
    int hits = (f.resultFlags & 8) ? 0 : strikes(c, f.script);
    // Confirm the final number copied into the printer's text buffer.
    if (kind == HitTotal && (!hits || c->byte(0x02022f5c) != (unsigned)hits)) return false;
    if (!kind && !hits) return false;

    out->frame = f.frame;
    out->move = f.move;
    out->attacker = f.attacker;
    out->target = f.target;
    // The missed attack, self-protection and recoil lines name the user.
    out->subject = id == 23 || id == 101 || kind == HitRecoil ? f.attacker : f.target;
    out->hits = hits;
    out->kind = kind ? kind : HitCounter;
    if (kind) {
        out->stringID = id;
        out->printing = f.printing;
        out->waiting = f.waiting;
        out->remaining = f.waitDuration - f.waitElapsed;
        memcpy(out->text, f.text, sizeof(out->text));
    }
    return true;
}

bool hitResultVisible(void) {
    HitResultState state;
    return hitResultRead(&state);
}
