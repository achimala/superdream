#include "Latin.h"
#pragma once
#include "GameRead.h"
#include <string.h>

// Names and descriptions are cartridge strings. Skip only known typographic
// spacing, retain accented letters and keep the live TM / HM move label.
static bool menuTextUntil(const GameReadPort *c, unsigned p, unsigned max, char *out, size_t capacity,
                          unsigned stop) {
    size_t used = 0;
    for (unsigned i = 0; i < max; i++) {
        unsigned b = c->byte(p+i);
        if (b == stop) { out[used] = 0; return used != 0; }
        const char *s = NULL;
        char ch[2] = {0};
        if (b >= 187 && b <= 212) ch[0] = 'A' + b - 187;
        else if (b >= 213 && b <= 238) ch[0] = 'a' + b - 213;
        else if (b >= 161 && b <= 170) ch[0] = '0' + b - 161;
        else switch (b) {
            case 0: case 0xfe: case 0x77: s = " "; break;
            case 0x2d: s = "&"; break;
            case 0x2e: s = "+"; break;
            case 0x35: s = "="; break;
            case 0x36: s = ";"; break;
            case 0x53: s = "PK"; break;
            case 0x54: s = "MN"; break;
            case 0x55:
                if (i + 4 >= max) return false;
                for (unsigned j=1; j<=4; j++)
                    if (c->byte(p+i+j)!=0x55+j) return false;
                i += 4;
                s = "POKéBLOCK";
                break;
            case 0x5b: s = "%"; break;
            case 0x5c: s = "("; break;
            case 0x5d: s = ")"; break;
            case 0xab: s = "!"; break;
            case 0xac: s = "?"; break;
            case 0xad: s = "."; break;
            case 0xae: s = "-"; break;
            case 0xb0: s = "…"; break;
            case 0xb1: s = "“"; break;
            case 0xb2: s = "”"; break;
            case 0xb3: s = "‘"; break;
            case 0xb4: s = "’"; break;
            case 0xb5: s = "♂"; break;
            case 0xb6: s = "♀"; break;
            case 0xb8: s = ","; break;
            case 0xba: s = "/"; break;
            case 0xf0: s = ":"; break;
            case 0xf9:
                if (++i >= max || c->byte(p+i) != 8) return false;
                s = "№"; break;
            case 0xfc:
                if (i + 2 >= max || c->byte(p+i+1) != 0x11) return false;
                i += 2;
                s = " "; break;
            default:
                s = latinGlyph(b);
                if (!s) return false;
        }
        if (!s) s = ch;
        size_t n = strlen(s);
        if (used + n >= capacity) return false;
        memcpy(out + used, s, n);
        used += n;
    }
    return false;
}

static bool menuText(const GameReadPort *c, unsigned p, unsigned max, char *out, size_t capacity) {
    return menuTextUntil(c, p, max, out, capacity, 255);
}
