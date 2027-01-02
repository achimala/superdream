#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

// One core, one owner on the display thread.
void gameAudio(float *left,float *right,uint32_t frames);
void gameClearAudio(void);
void gameClose(void);
int gameWidth(void);
int gameHeight(void);
double gameRate(void);
bool gameRecognizes(const char *path);
int gameBoot(const char *rom, const char *save);
bool gameRestore(const void *data, size_t length);
bool gameSave(void *data);
size_t gameAutosaveSize(const char *save);
#if defined(__APPLE__)
#include <TargetConditionals.h>
#if TARGET_OS_MACCATALYST || defined(STUDIO_CHECKPOINT_TEST)
// Mac reference host only. The core owns the size of its flat state.
size_t macCheckpointSize(void);
#endif
#endif
void gameStep(int buttons);
const uint32_t *gameVideo(void);
// Host clock override for deterministic replays. Does not change save data.
void gameSetClock(bool fixed, int64_t milliseconds);
// Emulation speed multiplier (1..4) for audio resampling.
void gameSetSpeed(int multiplier);

typedef enum {
  GameCheatAuto = 0,
  GameCheatGameShark = 1,
  GameCheatActionReplay = 2,
  GameCheatCodeBreaker = 3,
  GameCheatGameGenie = 4,
  GameCheatRaw = 5,
} GameCheatFormat;

typedef struct {
  const char *const *lines;
  size_t lineCount;
  GameCheatFormat format;
} GameCheatSpec;

// Cheat controls for the active core on the display thread.
void gameCheatsClear(void);
bool gameCheatAdd(const char *name, const char *const *lines, size_t lineCount,
                  GameCheatFormat format, bool enabled);
// Validates `target` against mGBA's parser without touching the live core.
// Optional `prior` entries provide preceding master-code state when applicable.
// Returns -1 when all lines are valid, or the 0-based index of the first invalid line.
int gameCheatValidate(bool gba, const GameCheatSpec *prior, size_t priorCount,
                      const GameCheatSpec *target);
