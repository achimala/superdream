#ifndef FIELD_BAG_H
#define FIELD_BAG_H
#include <stdbool.h>
#include <stdint.h>
typedef enum {
    BagNormal, BagTossAmount, BagTossConfirm, BagTossResult,
    BagUsing, BagTarget, BagRestoreHP, BagMessage, BagSwapConfirm
} BagPrompt;
typedef enum { BagPublished, BagEnteringField, BagEnteringBattle } BagEntry;

typedef enum {
  PyramidNone,
  PyramidField,
  PyramidBattle,
  PyramidGive,
  PyramidScript
} PyramidRoute;

typedef struct {
    int pocket, first, count, visible, cursor;
    int actionCount, actionCursor, selectedQuantity;
    bool ready, changing, departing;
    BagEntry entry;
    int lift; // remaining battle palette fade, 0...16
    // Prompts own input exclusively. The inventory can already have changed
    // or been freed, so a prompt doesn't require a published list.
    BagPrompt prompt;
    int item, quantity, choice, memberCount, memberCursor;
    bool neutral, waiting, giving;
    bool trainerBattle, blending;
    PyramidRoute pyramid;
    bool moving;
    char itemName[72], message[256];
} BagMenuState;

typedef struct {
    char name[32];
    int level, hp, maxHP, targetHP;
    unsigned species, status;
    bool held, partner;
} BagMember;
bool bagMenuVisible(void);
bool bagMoveTarget(void);
bool bagPlanting(void);
bool bagMenuRead(BagMenuState *state, uint8_t actions[6]);
bool bagEntryWithID(int index, char label[72], int *quantity, int *item);
bool bagEntryRead(int index, char label[72], int *quantity);
bool bagDescriptionRead(char text[256]);
bool bagIconRead(uint32_t pixels[1024]);
bool bagMemberRead(int index, BagMember *member, uint32_t pixels[1024]);
#endif
