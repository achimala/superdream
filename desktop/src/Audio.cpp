#include "Audio.h"

#include <atomic>
#include <vector>

#include <SDL3/SDL.h>

extern "C" {
#include "../../ios/Platform/Core/GameCore.h"
}

namespace audio {
namespace {
SDL_AudioStream *stream = nullptr;
std::atomic<float> gain{0.8f};

void SDLCALL feed(void *, SDL_AudioStream *out, int additional, int) {
  static std::vector<float> left, right, mixed;
  int frames = additional / int(2 * sizeof(float));
  if (frames <= 0) return;
  if (int(left.size()) < frames) {
    left.resize(frames);
    right.resize(frames);
    mixed.resize(size_t(frames) * 2);
  }
  gameAudio(left.data(), right.data(), uint32_t(frames));
  float level = gain.load(std::memory_order_relaxed);
  for (int i = 0; i < frames; i++) {
    mixed[2 * i] = left[i] * level;
    mixed[2 * i + 1] = right[i] * level;
  }
  SDL_PutAudioStreamData(out, mixed.data(), frames * int(2 * sizeof(float)));
}
}  // namespace

bool start() {
  if (stream) return true;
  SDL_AudioSpec spec{SDL_AUDIO_F32, 2, 48000};
  stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, feed, nullptr);
  if (!stream) return false;
  SDL_ResumeAudioStreamDevice(stream);
  return true;
}

void stop() {
  if (stream) SDL_DestroyAudioStream(stream);
  stream = nullptr;
}

void setVolume(float value) { gain.store(value, std::memory_order_relaxed); }

Gate::Gate() {
  if (stream) SDL_LockAudioStream(stream);
}
Gate::~Gate() {
  if (stream) SDL_UnlockAudioStream(stream);
}
}  // namespace audio
