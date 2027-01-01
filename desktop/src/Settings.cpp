#include "Settings.h"

#include <SDL3/SDL.h>
#include <nlohmann/json.hpp>

using json = nlohmann::json;

const char *const buttonNames[ButtonCount] = {"A",  "B",    "Select", "Start", "Right",
                                              "Left", "Up", "Down",   "R",     "L"};

Settings::Settings() { resetKeys(); }

void Settings::resetKeys() {
  const int defaults[ButtonCount] = {SDL_SCANCODE_X,     SDL_SCANCODE_Z,    SDL_SCANCODE_BACKSPACE,
                                     SDL_SCANCODE_RETURN, SDL_SCANCODE_RIGHT, SDL_SCANCODE_LEFT,
                                     SDL_SCANCODE_UP,    SDL_SCANCODE_DOWN, SDL_SCANCODE_S,
                                     SDL_SCANCODE_A};
  for (int i = 0; i < ButtonCount; i++) keys[i] = defaults[i];
  fastKey = SDL_SCANCODE_TAB;
}

void Settings::load(const files::Path &file) {
  auto text = files::readText(file, 65536);
  if (!text) return;
  try {
    auto obj = json::parse(*text);
    volume = obj.value("volume", volume);
    if (!(volume >= 0 && volume <= 1)) volume = 0.8f;
    muted = obj.value("muted", muted);
    smooth = obj.value("smooth", smooth);
    wholeSteps = obj.value("wholeSteps", wholeSteps);
    fullscreen = obj.value("fullscreen", fullscreen);
    handheld = obj.value("handheld", handheld);
    fastSpeed = obj.value("fastSpeed", fastSpeed);
    if (fastSpeed < 2 || fastSpeed > 16) fastSpeed = 4;
    auto valid = [](int code) { return code > 0 && code < SDL_SCANCODE_COUNT; };
    if (obj.contains("keys") && obj["keys"].is_object())
      for (int i = 0; i < ButtonCount; i++) {
        int code = obj["keys"].value(buttonNames[i], keys[i]);
        if (valid(code)) keys[i] = code;
      }
    int fast = obj.value("fastKey", fastKey);
    if (valid(fast)) fastKey = fast;
  } catch (const json::exception &) {
    // A damaged file falls back to the defaults already in place.
  }
}

void Settings::save(const files::Path &file) const {
  json bindings = json::object();
  for (int i = 0; i < ButtonCount; i++) bindings[buttonNames[i]] = keys[i];
  json obj = {{"volume", volume},         {"muted", muted},
              {"smooth", smooth},         {"wholeSteps", wholeSteps},
              {"fullscreen", fullscreen}, {"fastSpeed", fastSpeed},
              {"handheld", handheld},
              {"keys", bindings},         {"fastKey", fastKey}};
  files::writeAtomic(file, obj.dump(2));
}
