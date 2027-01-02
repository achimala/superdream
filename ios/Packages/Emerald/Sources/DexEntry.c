#include "Edition.h"
#include "GameRead.h"
#include "DexEntry.h"
#include "BagText.h"

enum {
    callback = 0x030022c4, script = 0x02024214, task = 0x03005e00,
    wild = 0x02024744, foe = 0x020240dc, speciesInfo = 0x083203cc,
    types = 0x0831ae38, prints = 0x0856e694
};

static bool readStat(const GameReadPort *c, DexEntryStat *s, unsigned offset, unsigned label) {
    s->value = c->half(wild + offset);
    return s->value > 0 && s->value <= 714 &&
        menuText(c, label, sizeof(s->label), s->label, sizeof(s->label));
}

bool dexEntryRead(DexEntryState *out) {
    if (!out) return false;
    *out = (DexEntryState){0};
    const GameReadPort *c = gameReadFrame();
    // Avoid running the intro reader on unrelated frames. Opening owns the
    // revision, task/window, owned bit, dex text and F2 sprite lifetime checks.
    if (!c || !c->advanced ||
        c->word(callback) != emeraldAddress(0x08038421) || c->word(script) != emeraldAddress(0x082dbda4))
        return false;
    DexEntryState s = {0};
    char keys[128];
    if (!openingRead(&s.registration, s.text, keys) || s.registration.mode != OpeningRegistration)
        return false;

    // GiveCaughtMonToPlayer hasn't run yet. Read the unmodified stats from
    // the wild party record, not a battle copy affected by moves or stages.
    s.personality = c->word(wild);
    s.trainerID = c->word(wild + 4);
    s.level = c->byte(wild + 84);
    s.hp = c->half(wild + 86);
    if ((c->byte(wild + 19) & 7) != 2 ||
        s.personality != c->word(foe + 72) || s.trainerID != c->word(foe + 84) ||
        s.level < 1 || s.level > 100 || (unsigned)s.level != c->byte(foe + 42) ||
        !readStat(c, &s.health, 88, emeraldAddress(0x085ea361)) || !s.hp || s.hp > s.health.value ||
        !readStat(c, &s.attack, 90, emeraldAddress(0x085ea33c)) || !readStat(c, &s.defense, 92, emeraldAddress(0x085ea343)) ||
        !readStat(c, &s.specialAttack, 96, emeraldAddress(0x085ea34b)) || !readStat(c, &s.specialDefense, 98, emeraldAddress(0x085ea353)) ||
        !readStat(c, &s.speed, 94, emeraldAddress(0x085ea35b))) return false;

    unsigned id = s.registration.species, info = emeraldAddress(speciesInfo) + 28 * id;
    unsigned a = c->byte(info + 6), b = c->byte(info + 7);
    unsigned foot = c->word(emeraldAddress(prints) + 4 * id);
    if (foot < 0x08000000 || foot > 0x08ffffe0 || a > 17 || b > 17 ||
        !menuText(c, emeraldAddress(types) + 7*a, 7, s.primary, sizeof(s.primary)) ||
        (b != a && !menuText(c, emeraldAddress(types) + 7*b, 7, s.secondary, sizeof(s.secondary))) ||
        !menuText(c, emeraldAddress(0x085e8735), 32, s.heading, sizeof(s.heading)) ||
        !menuText(c, emeraldAddress(0x085e86f3), 8, s.suffix, sizeof(s.suffix)) ||
        !menuText(c, emeraldAddress(0x085e8755), 3, s.ht, sizeof(s.ht)) ||
        !menuText(c, emeraldAddress(0x085e8758), 3, s.wt, sizeof(s.wt)) ||
        !menuText(c, 0x085e8715, 5, s.pounds, sizeof(s.pounds))) return false;
    for (unsigned i = 0; i < sizeof(s.footprint); ++i)
        s.footprint[i] = c->byte(foot + i);
    s.frame = c->frame;
    s.leaving = c->word(task) == emeraldAddress(0x080c012d);
    *out = s;
    return true;
}

bool dexEntryVisible(void) {
    DexEntryState s;
    return dexEntryRead(&s);
}
