#include "Input.h"

#include <algorithm>
#include <vector>

namespace input {
namespace {
std::vector<SDL_Gamepad *> pads;

// Face buttons by position, so the right button is A as on the handheld.
const SDL_GamepadButton padButtons[ButtonCount] = {
    SDL_GAMEPAD_BUTTON_EAST,       SDL_GAMEPAD_BUTTON_SOUTH,     SDL_GAMEPAD_BUTTON_BACK,
    SDL_GAMEPAD_BUTTON_START,      SDL_GAMEPAD_BUTTON_DPAD_RIGHT, SDL_GAMEPAD_BUTTON_DPAD_LEFT,
    SDL_GAMEPAD_BUTTON_DPAD_UP,    SDL_GAMEPAD_BUTTON_DPAD_DOWN, SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER,
    SDL_GAMEPAD_BUTTON_LEFT_SHOULDER};
}  // namespace

void handle(const SDL_Event &event) {
  if (event.type == SDL_EVENT_GAMEPAD_ADDED) {
    if (auto pad = SDL_OpenGamepad(event.gdevice.which)) pads.push_back(pad);
  } else if (event.type == SDL_EVENT_GAMEPAD_REMOVED) {
    auto pad = SDL_GetGamepadFromID(event.gdevice.which);
    auto found = std::find(pads.begin(), pads.end(), pad);
    if (found != pads.end()) {
      SDL_CloseGamepad(pad);
      pads.erase(found);
    }
  }
}

int keys(const Settings &settings) {
  int mask = 0, count = 0;
  const bool *held = SDL_GetKeyboardState(&count);
  for (int i = 0; i < ButtonCount; i++)
    if (settings.keys[i] < count && held[settings.keys[i]]) mask |= 1 << i;
  for (auto pad : pads) {
    for (int i = 0; i < ButtonCount; i++)
      if (SDL_GetGamepadButton(pad, padButtons[i])) mask |= 1 << i;
    const int dead = 16000;
    int x = SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTX);
    int y = SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTY);
    if (x > dead) mask |= 16;
    if (x < -dead) mask |= 32;
    if (y < -dead) mask |= 64;
    if (y > dead) mask |= 128;
  }
  // A real pad cannot press opposite directions at once.
  if ((mask & 48) == 48) mask &= ~48;
  if ((mask & 192) == 192) mask &= ~192;
  return mask;
}

bool fast(const Settings &settings) {
  int count = 0;
  const bool *held = SDL_GetKeyboardState(&count);
  if (settings.fastKey < count && held[settings.fastKey]) return true;
  for (auto pad : pads)
    if (SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER) > 16000) return true;
  return false;
}

void shutdown() {
  for (auto pad : pads) SDL_CloseGamepad(pad);
  pads.clear();
}
}  // namespace input
