#pragma once
#include <stddef.h>

// Western cartridge text uses one byte per glyph. Keep control codes
// and context-specific punctuation in the individual readers.
static inline const char *latinGlyph(unsigned code) {
    static const char *const letters[256] = {
        [0x01] = "À", [0x02] = "Á", [0x03] = "Â", [0x04] = "Ç", [0x05] = "È",
        [0x06] = "É", [0x07] = "Ê", [0x08] = "Ë", [0x09] = "Ì", [0x0b] = "Î",
        [0x0c] = "Ï", [0x0d] = "Ò", [0x0e] = "Ó", [0x0f] = "Ô", [0x10] = "Œ",
        [0x11] = "Ù", [0x12] = "Ú", [0x13] = "Û", [0x14] = "Ñ", [0x15] = "ß",
        [0x16] = "à", [0x17] = "á", [0x19] = "ç", [0x1a] = "è", [0x1b] = "é",
        [0x1c] = "ê", [0x1d] = "ë", [0x1e] = "ì", [0x20] = "î", [0x21] = "ï",
        [0x22] = "ò", [0x23] = "ó", [0x24] = "ô", [0x25] = "œ", [0x26] = "ù",
        [0x27] = "ú", [0x28] = "û", [0x29] = "ñ", [0x2a] = "º", [0x2b] = "ª",
        [0x5a] = "Í", [0x51] = "¿", [0x52] = "¡", [0x68] = "â", [0x6f] = "í",
        [0xb9] = "×", [0xf1] = "Ä", [0xf2] = "Ö", [0xf3] = "Ü", [0xf4] = "ä",
        [0xf5] = "ö", [0xf6] = "ü",
    };
    return code < 256 ? letters[code] : NULL;
}
