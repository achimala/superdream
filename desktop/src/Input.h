#pragma once
#include <SDL3/SDL.h>

#include "Settings.h"

// Keyboard and every connected gamepad, merged into one GBA key mask.
namespace input {
void handle(const SDL_Event &event);  // gamepads come and go
int keys(const Settings &settings);
bool fast(const Settings &settings);  // the fast-forward key or right trigger is held
void shutdown();
}  // namespace input
