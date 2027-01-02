#ifndef FIELD_INDEX_BOOK_H
#define FIELD_INDEX_BOOK_H
#include <stdbool.h>
#include <stdint.h>

// All indices are zero-based positions in the game's current ordering.
typedef struct {
    int count, cursor, seen, caught, order; // count == 0 while rebuilding
    int menu; // -1 or the selected Start shortcut
    bool national, detail, ready, leaving;
} IndexBookState;

typedef struct {
    int number;  // displayed regional or national number
    int species; // internal pack key, zero for an undiscovered row
    bool caught;
    char name[24];
} IndexBookRow;

typedef struct {
    uint8_t footprint[32]; // four 8x8 tiles, low bit first
    // Only the footprint is public until caught.
    int inches, tenthsLb;
    char category[16], text[256];
} IndexBookEntry;

int indexBookTab(void);
bool indexBookVisible(void);
bool indexBookRead(IndexBookState *out);
bool indexBookCaught(int nationalNumber);
int indexBookSurvey(uint8_t marks[386], uint32_t *frame);
bool indexBookList(IndexBookRow *rows, int count);
bool indexBookEntry(int row, int species, IndexBookEntry *out);
bool indexBookSprite(int row, int species, uint32_t pixels[4096]);
#endif
