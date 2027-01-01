#pragma once
#include <string>

#include "Files.h"

// Buttons in GBA key-mask order: bit 0 is A, bit 9 is L.
enum { ButtonCount = 10 };
extern const char *const buttonNames[ButtonCount];

struct Settings {
  float volume = 0.8f;
  bool muted = false;
  bool smooth = false;      // soften the Classic picture
  bool wholeSteps = false;  // scale the Classic picture by whole numbers only
  bool fullscreen = false;
  bool handheld = true;     // frame the picture in the photographed handheld
  int fastSpeed = 4;
  int keys[ButtonCount];    // SDL scancodes
  int fastKey;

  Settings();
  void resetKeys();
  void load(const files::Path &file);
  void save(const files::Path &file) const;
};
