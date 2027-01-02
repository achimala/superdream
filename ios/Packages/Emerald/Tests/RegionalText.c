// A translated string can begin at an odd address. Simulate a completed
// save with a substituted player name and a two-byte UTF-8 accent.
#include <assert.h>
#include <string.h>
#include "SavePrompt.c"
#include "PartyName.h"

static unsigned sourceText;
enum { player = 0x02000200 };
static unsigned char expanded[] = {0xbb, 0, 0x1b, 0xff};

static unsigned readByte(unsigned p) {
    static const unsigned char format[] = {0xfd, 1, 0, 0x1b, 0xff};
    static const unsigned char letters[] = {0xf3, 0x15, 0x29, 0x1a, 0x22, 0xff};
    if (p - sourceText < sizeof format) return format[p - sourceText];
    if (p - string4 < sizeof expanded) return expanded[p - string4];
    if (p - player < 2) return p == player ? 0xbb : 0xff;
    if (p - 0x02000100 < sizeof letters) return letters[p - 0x02000100];
    return 0;
}

static unsigned readHalf(unsigned p) {
    assert(!(p & 1));
    return p == printer + 4 ? 0x100 : 0;
}

static unsigned readWord(unsigned p) {
    assert(p == printer || p == 0x03005d90);
    return p == printer ? string4 + sizeof expanded : player;
}

int main(void) {
    static unsigned char cartridge[1 << 24];
    memcpy(cartridge + 0xac, "BPEF", 4);
    assert(emeraldBind(cartridge, sizeof cartridge, 0x486cc0));
    sourceText = emeraldAddress(saved);
    assert(sourceText & 1);
    GameReadPort port = {.byte = readByte, .half = readHalf, .word = readWord};
    char text[32];
    assert(menuText(&port, 0x02000100, 6, text, sizeof text));
    assert(!strcmp(text, "Üßñèò"));
    assert(!menuText(&port, 0x02000100, 6, text, 10));
    assert(readPartyName(&port, 0x02000100, 6, text));
    assert(!strcmp(text, "Üßñèò"));

    SavePromptState state = {.mode = SavePromptSaved, .trainer = "A"};
    assert(message(&port, sourceText, &state));
    assert(!strcmp(state.message, "A é") && state.revealed == 3);
    expanded[2] = 0x1a;
    assert(!message(&port, sourceText, &state));
}
