// Internal to the driver. Runs one frame of the game with its sound stopped in
// place, so fast-forward can skip the sound of the extra frames and the rest
// joins up as if they never ran.
#pragma once
#include <string.h>
#include <mgba/core/core.h>
#include <mgba/internal/gba/gba.h>

// The standard GBA sound driver keeps a pointer to its state at the top of
// internal RAM. Its interrupt handlers do nothing unless the first word is
// this mark, and the driver's own pause adds 10 to it. Requests from the game,
// such as a new song, are kept in other structures and still go through.
enum { SoundDriver = 0x03007ff0, SoundMark = 0x68736d53, SoundPaused = SoundMark + 10 };

typedef struct {
  struct GBAAudio audio;
  uint32_t driver;
  int32_t start, mix, tone;
  unsigned fanfare, cry;
} SoundHold;

// Both games count some sounds in frames: how long a fanfare lasts before the
// map's music returns, and how long a cry gets to start before the game checks
// whether it is over. Count only the frames that sound.
typedef struct { uint32_t fanfare, cry; } SoundCounters;
static SoundCounters soundCounters(const struct GBA *gba) {
  switch (gba->romCrc32) {
    case 0x1f1c08fb:                                                  // Emerald
    case 0xa3fdccb1: return (SoundCounters){0x03000f4e, 0x020383ec};  // French, with the same RAM
    case 0x84ee4776: return (SoundCounters){0x03000fc6, 0x02037ed0};  // FireRed 1.1
    default: return (SoundCounters){0};
  }
}

// The address of the driver's state. Zero means another driver, or this one in
// the middle of its work.
static uint32_t soundDriver(void) {
  if (core->platform(core) != mPLATFORM_GBA) return 0;
  uint32_t driver = core->busRead32(core, SoundDriver);
  bool inside = (driver >= 0x02000000 && driver < 0x02040000) ||
    (driver >= 0x03000000 && driver < 0x03008000);
  return inside && !(driver & 3) && core->busRead32(core, driver) == SoundMark ? driver : 0;
}

// False leaves the frame untouched, to run with its sound.
static bool soundHoldBegin(SoundHold *hold) {
  uint32_t driver = soundDriver();
  if (!driver) return false;
  struct GBA *gba = core->board;
  struct GBAAudio *audio = &gba->audio;
  core->busWrite32(core, driver, SoundPaused);
  hold->driver = driver;
  SoundCounters at = soundCounters(gba);
  hold->fanfare = at.fanfare ? core->busRead16(core, at.fanfare) : 0;
  hold->cry = at.cry ? core->busRead8(core, at.cry) : 0;

  // Stop the mixer and the tone clock, and keep the timers from asking for
  // more sampled sound. Nothing reads the driver's buffer until the end.
  struct mTiming *timing = &gba->timing;
  hold->start = mTimingCurrentTime(timing);
  GBAAudioSample(audio, hold->start);
  hold->audio = *audio;
  hold->mix = mTimingUntil(timing, &audio->sampleEvent);
  hold->tone = mTimingUntil(timing, &audio->psg.frameEvent);
  mTimingDeschedule(timing, &audio->sampleEvent);
  mTimingDeschedule(timing, &audio->psg.frameEvent);
  audio->chALeft = audio->chARight = audio->chBLeft = audio->chBRight = false;
  return true;
}

static void soundHoldEnd(SoundHold *hold) {
  struct GBA *gba = core->board;
  struct GBAAudio *audio = &gba->audio;
  struct GBAudio *psg = &audio->psg;
  struct mTiming *timing = &gba->timing;
  const struct GBAAudio *was = &hold->audio;

  // Frames end on the first instruction after the last line, a few cycles
  // early or late. The timers that feed the sound count whole frames.
  int32_t passed = mTimingCurrentTime(timing) - hold->start, whole = VIDEO_TOTAL_LENGTH;
  int32_t late = passed - whole;
  if (late > -1024 && late < 1024) passed = whole;
  else late = 0;
  mTimingDeschedule(timing, &audio->sampleEvent);
  mTimingSchedule(timing, &audio->sampleEvent, hold->mix - late);
  mTimingDeschedule(timing, &psg->frameEvent);
  mTimingSchedule(timing, &psg->frameEvent, hold->tone - late);
  audio->lastSample = was->lastSample + passed;
  audio->sampleIndex = was->sampleIndex;
  memcpy(audio->currentSamples, was->currentSamples, sizeof(audio->currentSamples));

  // The game can set up its sound again during the frame. Keep what it set.
  if (!audio->chALeft && !audio->chARight)
    audio->chALeft = was->chALeft, audio->chARight = was->chARight;
  if (!audio->chBLeft && !audio->chBRight)
    audio->chBLeft = was->chBLeft, audio->chBRight = was->chBRight;
  psg->ch1.lastUpdate += passed;
  psg->ch2.lastUpdate += passed;
  psg->ch3.nextUpdate += passed;
  psg->ch4.lastEvent += passed;
  if (core->busRead32(core, hold->driver) == SoundPaused)
    core->busWrite32(core, hold->driver, SoundMark);

  SoundCounters at = soundCounters(gba);
  if (hold->fanfare && core->busRead16(core, at.fanfare) == hold->fanfare - 1)
    core->busWrite16(core, at.fanfare, hold->fanfare);
  if (hold->cry && core->busRead8(core, at.cry) == hold->cry - 1)
    core->busWrite8(core, at.cry, hold->cry);
}
