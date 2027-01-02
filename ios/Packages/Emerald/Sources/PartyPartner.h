#include "Edition.h"
#ifndef EMERALD_PARTY_PARTNER_H
#define EMERALD_PARTY_PARTNER_H

#include "GameRead.h"
#include "BattleReader.h"

// Emerald puts the two leads first, then each trainer's reserves. Both
// controller packets carry the permutation before gPlayerParty is reordered.
// Never deduce ownership from a species, nickname, trainer ID or active slot.
enum { StevenRows = (1 << 1) | (1 << 4) | (1 << 5) };

static inline bool stevenRequest(const GameReadPort *c, unsigned command) {
    if (c->word(0x02022fec) != BattleStevenTeam ||
        c->byte(0x0202406c) != 4 || c->byte(0x020244e9) != 6 ||
        c->half(0x02038bca) != 734 || c->half(0x02038bcc) != 514 ||
        c->half(0x02038bce) != 3075 || c->byte(0x02023064) != command)
        return false;
    unsigned save = c->word(0x03005d8c);
    if ((save & 3) || save < 0x02000000 || save > 0x02040000-6 ||
        c->half(save+4) != 0x0a0e) return false;
    unsigned active = c->word(0x02024068);
    // Healing Steven's active ally briefly requests its updated attributes.
    // Only the player's existing item screen owns this acknowledgement.
    if (active != 1 && !(command == BattleChooseItem && active == 5 &&
        c->word(0x030022c4) == emeraldAddress(0x081b01b1) && c->word(0x03005e00) == emeraldAddress(0x081b1e61) &&
        c->byte(0x02023464) == 0)) return false;
    unsigned packet = 0x02023064 + (command == BattleChooseParty ? 4 : 1);
    unsigned seen = 0, partners = 0;
    for (unsigned row = 0; row < 6; ++row) {
        unsigned slots = c->byte(packet+row/2);
        unsigned slot = row & 1 ? slots & 15 : slots >> 4;
        if (slot >= 6 || (seen & (1 << slot))) return false;
        seen |= 1 << slot;
        if (slot >= 3) partners |= 1 << row;
    }
    return partners == StevenRows;
}
#endif
