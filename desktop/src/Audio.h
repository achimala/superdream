#pragma once

// One 48 kHz stereo stream fed from the driver's ring buffer.
namespace audio {
bool start();
void stop();
void setVolume(float gain);  // 0...1, applied on the audio thread

// Hold while the cartridge boots or closes. The driver resets its ring
// buffer there and expects the consumer to be stopped.
struct Gate {
  Gate();
  ~Gate();
};
}  // namespace audio
