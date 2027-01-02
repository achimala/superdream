// Shared implementation. Include in exactly one translation unit per host.
#pragma once
#include "GameCore.h"
#include "GameRead.h"
#include <string.h>
#include <mgba/core/core.h>
#include <mgba/core/cheats.h>
#include <mgba/core/log.h>
#include <mgba/internal/gb/cheats.h>
#include <mgba/internal/gb/gb.h>
#include <mgba/internal/gba/cheats.h>
#include <mgba-util/string.h>
static struct mCore *core;
static bool cheatsAttached;
static int audioSpeed = 1;

typedef struct {
    uint16_t address;
    uint8_t bank;
    uint8_t value;
} GBBankedCheat;

static GBBankedCheat *gbBankedCheats;
static size_t gbBankedCount;
static size_t gbBankedCapacity;

static void applyGBBankedCheats(void) {
    if (!core || gbBankedCount == 0 || core->platform(core) != mPLATFORM_GB) return;
    struct GB *gb = (struct GB *)core->board;
    bool cgb = gb && gb->model >= GB_MODEL_CGB;
    for (size_t i = 0; i < gbBankedCount; ++i) {
        uint8_t bank = cgb ? gbBankedCheats[i].bank : 1;
        core->rawWrite8(core, gbBankedCheats[i].address, bank, gbBankedCheats[i].value);
    }
}

static bool appendGBBankedCheat(uint16_t address, uint8_t bank, uint8_t value) {
    if (gbBankedCount == gbBankedCapacity) {
        size_t next = gbBankedCapacity ? gbBankedCapacity * 2 : 16;
        GBBankedCheat *grown = realloc(gbBankedCheats, next * sizeof(*grown));
        if (!grown) return false;
        gbBankedCheats = grown;
        gbBankedCapacity = next;
    }
    gbBankedCheats[gbBankedCount++] = (GBBankedCheat){ address, bank, value };
    return true;
}

static void clearGBBankedCheats(void) {
    free(gbBankedCheats);
    gbBankedCheats = NULL;
    gbBankedCount = 0;
    gbBankedCapacity = 0;
}
#include <mgba/core/blip_buf.h>
#include <stdatomic.h>
#include "GameReadImpl.h"

// Single producer on the emulation thread, single consumer in AVAudioEngine.
// Indices wrap as unsigned counters. Reset only with the engine stopped.
enum { Capacity = 8192 };
static int16_t pcm[2][Capacity];
static atomic_uint produced, consumed;
static bool primed;
void gameClearAudio(void){
    produced=consumed=0;
    primed=false;
}
void gameAudio(float *left,float *right,uint32_t frames){
    unsigned read=atomic_load_explicit(&consumed,memory_order_relaxed);
    unsigned available=atomic_load_explicit(&produced,memory_order_acquire)-read;
    if(!primed && available>=1600)primed=true;
    unsigned count=primed?(frames<available?frames:available):0;
    for(unsigned i=0;i<count;i++){
        unsigned slot=(read+i)%Capacity;
        left[i]=pcm[0][slot]/32768.f;
        right[i]=pcm[1][slot]/32768.f;
    }
    if(count<frames){
        primed=false;
        memset(left+count,0,(frames-count)*sizeof(float));
        memset(right+count,0,(frames-count)*sizeof(float));
    }
    atomic_store_explicit(&consumed,read+count,memory_order_release);
}
// Drain every sample from this cartridge frame, before accepting the next
// input.
static void collectAudio(void) {
  unsigned write = atomic_load_explicit(&produced, memory_order_relaxed);
  unsigned used = write - atomic_load_explicit(&consumed, memory_order_acquire);
  blip_t *l = core->getAudioChannel(core, 0),
         *r = core->getAudioChannel(core, 1);
  int16_t temp[2][4096];
  while (blip_samples_avail(l) > 0 && blip_samples_avail(r) > 0) {
    int count = blip_samples_avail(l);
    if (count > blip_samples_avail(r))
      count = blip_samples_avail(r);
    if (count > 4096)
      count = 4096;
    blip_read_samples(l, temp[0], count, 0);
    blip_read_samples(r, temp[1], count, 0);
    // Keep latency bounded if the audio device is interrupted.
    if (used + count > 4096)
      continue;
    for (int i = 0; i < count; i++, write++) {
      pcm[0][write % Capacity] = temp[0][i];
      pcm[1][write % Capacity] = temp[1][i];
    }
    used += count;
  }
  atomic_store_explicit(&produced, write, memory_order_release);
}
static color_t video[256*224];
static unsigned width,height;
int gameWidth(void){return width;}
int gameHeight(void){return height;}
double gameRate(void){return (double)core->frequency(core)/core->frameCycles(core);}
// Only snapshot the mounted cartridge, once per distinct frame.
static char *activeSave;
static uint32_t lastAutosaveFrame;
size_t gameAutosaveSize(const char *save) {
    if (!core || !activeSave || strcmp(activeSave, save)) return 0;
    uint32_t frame = core->frameCounter(core);
    if (frame == lastAutosaveFrame) return 0;
    lastAutosaveFrame = frame;
    return core->stateSize(core);
}
void gameClose(void){
    if(!core)return;
    gameCheatsClear();
    cheatsAttached=false;
    audioSpeed=1;
    free(activeSave);
    activeSave = NULL;
    releaseImage();
    mCoreConfigDeinit(&core->config);
    core->deinit(core);
    core=NULL;
}
bool gameRecognizes(const char *path){
    struct mCore *candidate=mCoreFind(path);
    if(!candidate)return false;
    free(candidate);
    return true;
}
_Static_assert(sizeof(color_t)==4,"expected RGBA8");
static void quiet(struct mLogger*l,int c,enum mLogLevel v,const char*f,va_list args){}
static struct mLogger logger={quiet,0};
int gameBoot(const char *rom,const char *save){
    mLogSetDefaultLogger(&logger);
    gameClose();
    core=mCoreFind(rom);
    if(!core)return 0;
    if(!core->init(core)){free(core);core=NULL;return 0;}
    mCoreInitConfig(core,"field");

    if(!mCoreLoadFile(core,rom)||!mCoreLoadSaveFile(core,save,false)){gameClose();return 0;}
    core->desiredVideoDimensions(core,&width,&height);
    if(!width||!height||width>256||height>224){gameClose();return 0;}
    memset(video,0,sizeof(video));
    core->setVideoBuffer(core,video,width);
    core->reset(core);
    gameClearAudio();
    core->setAudioBufferSize(core,4096);
    audioSpeed=1;
    for(int i=0;i<2;i++)blip_set_rates(core->getAudioChannel(core,i),core->frequency(core),48000);
    // GB selects its model during reset, which can turn off the SGB border.
    core->desiredVideoDimensions(core,&width,&height);
    core->setVideoBuffer(core,video,width);
    activeSave = strdup(save);
    lastAutosaveFrame = core->frameCounter(core);
    return (int)core->stateSize(core);
}
bool gameRestore(const void *data,size_t length){
    return length==core->stateSize(core)&&core->loadState(core,data);
}
bool gameSave(void *data){return core->saveState(core,data);}
void gameStep(int buttons) {
  core->setKeys(core, buttons & (width == 240 ? 1023 : 255));
  core->runFrame(core);
  applyGBBankedCheats();
  collectAudio();
}
const uint32_t *gameVideo(void){return video;}

void gameSetSpeed(int multiplier) {
    int m = multiplier < 1 ? 1 : (multiplier > 4 ? 4 : multiplier);
    audioSpeed = m;
    if (!core) return;
    for (int i = 0; i < 2; i++) {
        blip_set_rates(core->getAudioChannel(core, i),
                       (double)core->frequency(core) * m, 48000);
    }
}

static int mapCheatType(bool gba, GameCheatFormat format) {
    if (gba) {
        switch (format) {
        case GameCheatAuto: return GBA_CHEAT_AUTODETECT;
        case GameCheatCodeBreaker: return GBA_CHEAT_CODEBREAKER;
        case GameCheatGameShark: return GBA_CHEAT_GAMESHARK;
        case GameCheatActionReplay: return GBA_CHEAT_PRO_ACTION_REPLAY;
        case GameCheatRaw: return GBA_CHEAT_VBA;
        default: return -1;
        }
    }
    switch (format) {
    case GameCheatAuto: return GB_CHEAT_AUTODETECT;
    case GameCheatGameShark: return GB_CHEAT_GAMESHARK;
    case GameCheatGameGenie: return GB_CHEAT_GAME_GENIE;
    default: return -1;
    }
}

static bool gbaSetHasCustomGSASeeds(const struct GBACheatSet *gba) {
    static const uint32_t defaultGSA[4] = { 0x09F4FBBD, 0x9681884A, 0x352027E9, 0xF3DEE5A7 };
    static const uint32_t defaultPAR[4] = { 0x7AA9648F, 0x7FAE6994, 0xC0EFAAD5, 0x42712C57 };
    if ((gba->gsaVersion == 1 || gba->gsaVersion == 2) &&
        memcmp(gba->gsaSeeds, defaultGSA, sizeof(defaultGSA)) != 0) return true;
    if ((gba->gsaVersion == 3 || gba->gsaVersion == 4) &&
        memcmp(gba->gsaSeeds, defaultPAR, sizeof(defaultPAR)) != 0) return true;
    return false;
}

static const struct GBACheatSet *latestCBMaster(struct mCheatDevice *device) {
    for (size_t i = mCheatSetsSize(&device->cheats); i > 0; --i) {
        const struct GBACheatSet *candidate =
            (const struct GBACheatSet *)*mCheatSetsGetPointer(&device->cheats, i - 1);
        if (candidate->cbMaster != 0) return candidate;
    }
    return NULL;
}

static const struct GBACheatSet *latestCustomGSASet(struct mCheatDevice *device, int wantFamily) {
    // wantFamily: 0 = any, 1 = GSAv1/v2, 3 = PARv3
    for (size_t i = mCheatSetsSize(&device->cheats); i > 0; --i) {
        const struct GBACheatSet *candidate =
            (const struct GBACheatSet *)*mCheatSetsGetPointer(&device->cheats, i - 1);
        if (!gbaSetHasCustomGSASeeds(candidate)) continue;
        if (wantFamily == 1 && candidate->gsaVersion != 1 && candidate->gsaVersion != 2) continue;
        if (wantFamily == 3 && candidate->gsaVersion != 3 && candidate->gsaVersion != 4) continue;
        return candidate;
    }
    return NULL;
}

static void copyCBStateOnly(struct GBACheatSet *dst, const struct GBACheatSet *src) {
    dst->cbRngState = src->cbRngState;
    dst->cbMaster = src->cbMaster;
    memcpy(dst->cbSeeds, src->cbSeeds, sizeof(dst->cbSeeds));
    memcpy(dst->cbTable, src->cbTable, sizeof(dst->cbTable));
}

static void copyGSAStateOnly(struct GBACheatSet *dst, const struct GBACheatSet *src) {
    dst->gsaVersion = src->gsaVersion;
    memcpy(dst->gsaSeeds, src->gsaSeeds, sizeof(dst->gsaSeeds));
}

static void stripGBAHook(struct mCheatSet *set) {
    struct GBACheatSet *gbaSet = (struct GBACheatSet *)set;
    if (!gbaSet->hook) return;
    --gbaSet->hook->refs;
    if (gbaSet->hook->refs == 0) free(gbaSet->hook);
    gbaSet->hook = NULL;
}

static int scoreGBACheatSet(const struct mCheatSet *set) {
    const struct GBACheatSet *gba = (const struct GBACheatSet *)set;
    int score = 0;
    size_t nCheats = mCheatListSize(&set->list);
    for (size_t i = 0; i < nCheats; ++i) {
        const struct mCheat *c = mCheatListGetConstPointer(&set->list, i);
        if (c->type == CHEAT_NEVER) {
            score -= 128;
            continue;
        }
        if (c->type == CHEAT_IF_BUTTON) {
            score += 8;
            continue;
        }
        score += GBACheatAddressIsReal(c->address);
        if (c->type == CHEAT_IF_NAND && c->address == 0x04000130) score += 16;
        if (c->repeat > 0x2000) score -= 64;
    }
    size_t nPatches = mCheatPatchListSize(&set->romPatches);
    for (size_t i = 0; i < nPatches; ++i) {
        const struct mCheatPatch *p = mCheatPatchListGetConstPointer(&set->romPatches, i);
        if (p->address >= 0x08000000 && p->address < 0x0A000000) {
            score += 24;
        } else {
            score -= 64;
        }
    }
    if (gba->hook) {
        if (gba->hook->address >= 0x08000000 && gba->hook->address < 0x0A000000) {
            score += 8;
        } else {
            score -= 64;
        }
    }
    if (gba->cbMaster != 0 || gbaSetHasCustomGSASeeds(gba)) score += 16;
    if (gba->incompleteCheat != COMPLETE || gba->incompletePatch != NULL) score -= 256;
    return score;
}

static bool isHexChar(char c) {
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'F') || (c >= 'a' && c <= 'f');
}

static bool lineMatchesHexPair(const char *line, size_t secondLen) {
    if (!line) return false;
    for (size_t i = 0; i < 8; ++i) if (!isHexChar(line[i])) return false;
    if (line[8] != ' ') return false;
    for (size_t i = 0; i < secondLen; ++i) if (!isHexChar(line[9 + i])) return false;
    return line[9 + secondLen] == '\0';
}

static bool parseGBBankedGameSharkLine(const char *line, uint16_t *addrOut,
                                       uint8_t *bankOut, uint8_t *valOut) {
    if (!line) return false;
    uint32_t op = 0;
    const char *end = hex32(line, &op);
    if (!end || *end != '\0') return false;
    uint8_t top = (uint8_t)(op >> 24);
    uint8_t val = (uint8_t)((op >> 16) & 0xFF);
    uint16_t addr = (uint16_t)(((op & 0xFF) << 8) | ((op >> 8) & 0xFF));
    // GBC banked WRAM (0xD000-0xDFFF): 01..07 or 91..97 (plus 00/90 -> bank 1).
    if (addr < 0xD000 || addr >= 0xE000) return false;
    uint8_t hi = top & 0xF0;
    uint8_t lo = top & 0x0F;
    if ((hi != 0x00 && hi != 0x90) || lo > 0x07) return false;
    *addrOut = addr;
    *bankOut = lo == 0 ? 1 : lo;
    *valOut = val;
    return true;
}

static int populateCheatSet(struct mCheatSet *set, const char *const *lines,
                            size_t lineCount, int type) {
    for (size_t i = 0; i < lineCount; ++i) {
        if (!lines[i] || !mCheatAddLine(set, lines[i], type)) return (int)i;
    }
    return -1;
}

static struct mCheatSet *tryGBACandidate(struct mCheatDevice *device, const char *name,
                                         const char *const *lines, size_t lineCount,
                                         int type, int presetGSAVersion,
                                         const struct GBACheatSet *cbFrom,
                                         const struct GBACheatSet *gsaFrom,
                                         int *failedLine) {
    struct mCheatSet *set = device->createSet(device, name);
    if (!set) return NULL;
    struct GBACheatSet *gbaSet = (struct GBACheatSet *)set;
    if (cbFrom) copyCBStateOnly(gbaSet, cbFrom);
    if (gsaFrom) copyGSAStateOnly(gbaSet, gsaFrom);
    if (presetGSAVersion > 0) gbaSet->gsaVersion = presetGSAVersion;
    int bad = populateCheatSet(set, lines, lineCount, type);
    if (bad >= 0) {
        mCheatSetDeinit(set);
        if (failedLine) *failedLine = bad;
        return NULL;
    }
    if (failedLine) *failedLine = -1;
    return set;
}

static void adoptBetterCandidate(struct mCheatSet **best, int *bestScore,
                                 struct mCheatSet *candidate, int bonus) {
    if (!candidate) return;
    int score = scoreGBACheatSet(candidate) + bonus;
    if (!*best || score > *bestScore) {
        if (*best) mCheatSetDeinit(*best);
        *best = candidate;
        *bestScore = score;
    } else {
        mCheatSetDeinit(candidate);
    }
}

static struct mCheatSet *buildCheatSet(struct mCheatDevice *device, bool gba,
                                       const char *name, const char *const *lines,
                                       size_t lineCount, GameCheatFormat format,
                                       int *failedLine) {
    if (failedLine) *failedLine = 0;
    if (!lines || lineCount == 0) return NULL;
    int type = mapCheatType(gba, format);
    if (type < 0) return NULL;

    if (!gba) {
        struct mCheatSet *set = device->createSet(device, name);
        if (!set) return NULL;
        int bad = populateCheatSet(set, lines, lineCount, type);
        if (bad >= 0) {
            mCheatSetDeinit(set);
            if (failedLine) *failedLine = bad;
            return NULL;
        }
        if (failedLine) *failedLine = -1;
        return set;
    }

    if (format == GameCheatRaw) {
        return tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_VBA, 0, NULL, NULL, failedLine);
    }

    bool allCB = true;
    bool allGS = true;
    bool allRaw = true;
    for (size_t i = 0; i < lineCount; ++i) {
        if (!lineMatchesHexPair(lines[i], 4)) allCB = false;
        if (!lineMatchesHexPair(lines[i], 8)) allGS = false;
        if (!lines[i] || !strchr(lines[i], ':')) allRaw = false;
    }

    if (format == GameCheatAuto && allRaw) {
        return tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_VBA, 0, NULL, NULL, failedLine);
    }

    struct mCheatSet *best = NULL;
    int bestScore = INT32_MIN;
    int firstFailure = 0;

    if (format == GameCheatCodeBreaker || (format == GameCheatAuto && allCB)) {
        // Score clean unencrypted CodeBreaker against inherited cbMaster so an encrypted
        // master code never corrupts subsequent unencrypted CodeBreaker codes.
        adoptBetterCandidate(&best, &bestScore,
            tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_CODEBREAKER, 0, NULL, NULL, &firstFailure), 0);
        const struct GBACheatSet *cb = latestCBMaster(device);
        if (cb) {
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_CODEBREAKER, 0, cb, NULL, NULL), 0);
        }
    } else if (format == GameCheatGameShark) {
        adoptBetterCandidate(&best, &bestScore,
            tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_GAMESHARK, 0, NULL, NULL, &firstFailure), 0);
        const struct GBACheatSet *gsa = latestCustomGSASet(device, 1);
        if (gsa) {
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_GAMESHARK, 0, NULL, gsa, NULL), 0);
        }
    } else if (format == GameCheatActionReplay) {
        adoptBetterCandidate(&best, &bestScore,
            tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_PRO_ACTION_REPLAY, 0, NULL, NULL, &firstFailure), 0);
        const struct GBACheatSet *par = latestCustomGSASet(device, 3);
        if (par) {
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_PRO_ACTION_REPLAY, 0, NULL, par, NULL), 0);
        }
    } else {
        // GameCheatAuto (8+8 or mixed): evaluate mGBA autodetect (+1 tie-breaker) plus
        // every GBA 8+8 variant across ALL lines so multi-line cheats never mis-detect on line 0.
        adoptBetterCandidate(&best, &bestScore,
            tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_AUTODETECT, 0, NULL, NULL, &firstFailure), 1);
        if (allGS) {
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_PRO_ACTION_REPLAY, 0, NULL, NULL, NULL), 0);
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_GAMESHARK, 0, NULL, NULL, NULL), 0);
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_PRO_ACTION_REPLAY, 4, NULL, NULL, NULL), 0);
            adoptBetterCandidate(&best, &bestScore,
                tryGBACandidate(device, name, lines, lineCount, GBA_CHEAT_GAMESHARK, 2, NULL, NULL, NULL), 0);
            const struct GBACheatSet *custom = latestCustomGSASet(device, 0);
            if (custom) {
                int customType = custom->gsaVersion <= 2 ? GBA_CHEAT_GAMESHARK : GBA_CHEAT_PRO_ACTION_REPLAY;
                adoptBetterCandidate(&best, &bestScore,
                    tryGBACandidate(device, name, lines, lineCount, customType, 0, NULL, custom, NULL), 0);
            }
        }
    }

    if (!best) {
        if (failedLine) *failedLine = firstFailure;
        return NULL;
    }
    if (failedLine) *failedLine = -1;
    return best;
}

void gameCheatsClear(void) {
    clearGBBankedCheats();
    if (!core || !cheatsAttached) return;
    struct mCheatDevice *device = core->cheatDevice ? core->cheatDevice(core) : NULL;
    if (!device) return;
    for (size_t i = mCheatSetsSize(&device->cheats); i > 0; --i) {
        struct mCheatSet *set = *mCheatSetsGetPointer(&device->cheats, i - 1);
        set->enabled = false;
        mCheatRefresh(device, set);
        mCheatRemoveSet(device, set);
        mCheatSetDeinit(set);
    }
}

bool gameCheatAdd(const char *name, const char *const *lines, size_t lineCount,
                  GameCheatFormat format, bool enabled) {
    if (!core || !core->cheatDevice || !lines || lineCount == 0) return false;
    bool gba = core->platform(core) == mPLATFORM_GBA;

    if (!gba && (format == GameCheatAuto || format == GameCheatGameShark)) {
        // Route GB/GBC GameShark codes targeting banked WRAM (0xD000-0xDFFF) through rawWrite8
        // with their explicit WRAM bank so GBC games don't lose bank selection at VBlank.
        const char **regularLines = malloc(lineCount * sizeof(*regularLines));
        GBBankedCheat *staged = malloc(lineCount * sizeof(*staged));
        if (!regularLines || !staged) {
            free(regularLines);
            free(staged);
            return false;
        }
        size_t regularCount = 0;
        size_t stagedCount = 0;
        for (size_t i = 0; i < lineCount; ++i) {
            uint16_t addr = 0;
            uint8_t bank = 1;
            uint8_t val = 0;
            if (parseGBBankedGameSharkLine(lines[i], &addr, &bank, &val)) {
                staged[stagedCount++] = (GBBankedCheat){ addr, bank, val };
            } else {
                regularLines[regularCount++] = lines[i];
            }
        }
        if (stagedCount > 0) {
            struct mCheatSet *set = NULL;
            struct mCheatDevice *device = NULL;
            if (regularCount > 0) {
                device = core->cheatDevice(core);
                if (!device) {
                    free(regularLines);
                    free(staged);
                    return false;
                }
                cheatsAttached = true;
                set = buildCheatSet(device, false, name ? name : "", regularLines, regularCount, format, NULL);
                if (!set) {
                    free(regularLines);
                    free(staged);
                    return false;
                }
            }
            if (enabled) {
                for (size_t i = 0; i < stagedCount; ++i) {
                    if (!appendGBBankedCheat(staged[i].address, staged[i].bank, staged[i].value)) {
                        if (set) mCheatSetDeinit(set);
                        free(regularLines);
                        free(staged);
                        return false;
                    }
                }
                applyGBBankedCheats();
            }
            if (set && device) {
                set->enabled = enabled;
                mCheatAddSet(device, set);
                if (enabled) mCheatRefresh(device, set);
            }
            free(regularLines);
            free(staged);
            return true;
        }
        free(regularLines);
        free(staged);
    }

    struct mCheatDevice *device = core->cheatDevice(core);
    if (!device) return false;
    cheatsAttached = true;

    struct mCheatSet *set = buildCheatSet(device, gba, name ? name : "", lines, lineCount, format, NULL);
    if (!set) return false;

    if (gba) {
        // Run all GBA cheats on mGBA's reliable per-frame VBlank refresh instead of
        // ROM-revision-specific hardware breakpoint hooks that can miss or patch wrong code.
        stripGBAHook(set);
    }

    set->enabled = enabled;
    mCheatAddSet(device, set);
    if (enabled) mCheatRefresh(device, set);
    return true;
}

int gameCheatValidate(bool gba, const GameCheatSpec *prior, size_t priorCount,
                      const GameCheatSpec *target) {
    if (!target || !target->lines || target->lineCount == 0) return 0;
    struct mCheatDevice *device = gba ? GBACheatDeviceCreate() : GBCheatDeviceCreate();
    if (!device) return 0;
    for (size_t i = 0; i < priorCount; ++i) {
        struct mCheatSet *set = buildCheatSet(
            device, gba, NULL, prior[i].lines, prior[i].lineCount, prior[i].format, NULL);
        if (set) {
            // Append directly without calling set->add (device has no live mCore).
            *mCheatSetsAppend(&device->cheats) = set;
        }
    }
    int failed = 0;
    struct mCheatSet *candidate = buildCheatSet(
        device, gba, NULL, target->lines, target->lineCount, target->format, &failed);
    if (candidate) mCheatSetDeinit(candidate);
    mCheatDeviceDestroy(device);
    return failed;
}
