#include "Latin.h"
#pragma once
#include "GameRead.h"
#include <string.h>

// Shared name encoding for trainer names and party nicknames.
// Ten UTF-8 symbols of at most three bytes fit the caller's 32-byte slot.
static bool readPartyName(const GameReadPort *c, unsigned address, unsigned length, char *out) {
    if (length > 10 || address < 0x02000000 || address > 0x02040000 - length) return false;
    for (unsigned i = 0; i < length; i++) {
        unsigned b = c->byte(address + i);
        if (b == 255) {
            *out = 0;
            return i > 0;
        }
        if (b >= 187 && b <= 212) *out++ = 'A' + b - 187;
        else if (b >= 213 && b <= 238) *out++ = 'a' + b - 213;
        else if (b >= 161 && b <= 170) *out++ = '0' + b - 161;
        else {
            const char *text;
            switch (b) {
                case 0: text = " "; break;
                case 0xab: text = "!"; break;
                case 0xac: text = "?"; break;
                case 0xad: text = "."; break;
                case 0xae: text = "-"; break;
                case 0xb0: text = "…"; break;
                case 0xb4: text = "’"; break;
                case 0xb5: text = "♂"; break;
                case 0xb6: text = "♀"; break;
                case 0xb8: text = ","; break;
                case 0xba: text = "/"; break;
                default:
                    text = latinGlyph(b);
                    if (!text) return false;
            }
            memcpy(out, text, strlen(text));
            out += strlen(text);
        }
    }
    *out = 0;
    return true;
}
