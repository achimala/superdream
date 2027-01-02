#ifndef FIELD_BERRY_H
#define FIELD_BERRY_H
#include <stdint.h>
#include <stdbool.h>

typedef struct {
    int id, index, count, hours, minimum, maximum, smoothness;
    int spicy, dry, sweet, bitter, sour;
    bool ready, moving;
    char name[16], size[16], firmness[16], first[128], second[128];
} BerryState;

typedef struct {
    int id, stage, minutes, duration, fruit;
    bool watered;
    char name[16];
} BerryPlot;

// Read-only. The game owns the berry pocket, clock, watering and harvest.
bool berryRead(BerryState *state);
bool berryIcon(uint32_t pixels[4096]);
bool berryPlotRead(BerryPlot *plot);

typedef struct {
  uint64_t raw;
  char name[24];
} BerryCaseBlock;

typedef struct {
  int count, cursor, action, source, mode, options;
  bool ready, moving, closing;
  char commands[3][16];
  int actionIDs[3];
  char message[128];
} BerryCaseState;
bool berryCaseRead(BerryCaseState *state, BerryCaseBlock blocks[40]);
#endif
