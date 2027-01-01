#pragma once
#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "Library.h"

// What the console tells a running game once per displayed frame.
struct FrameInfo {
  int width = 0, height = 0;  // drawable size in pixels
  // Where the game's picture goes, in pixels from the top left. The whole
  // window, or the handheld's screen when the shell is showing.
  float viewX = 0, viewY = 0, viewWidth = 0, viewHeight = 0;
  float scale = 1;            // pixels per layout point
  double elapsed = 0;         // seconds since the previous frame
  int keys = 0;               // physical buttons, as a GBA key mask
  bool paused = false;        // draw, but do not advance the cartridge
  int speed = 1;              // cartridge frames per tick while fast-forwarding
  bool smooth = false, wholeSteps = false;  // Classic picture options
};

// The host selects a controller, never a scene graph or a menu description.
// A controller owns its session, draws into the window's framebuffer and may
// add its own heads-up display with Dear ImGui.
class GameController {
 public:
  virtual ~GameController() = default;
  virtual void frame(const FrameInfo &info) = 0;
  // The window lost focus or the menu opened. Persist progress. May throw.
  virtual void suspend() {}
  // Save and release the cartridge. May throw.
  virtual void endSession() = 0;
  // A short note for the player, shown once when the session opens.
  virtual std::string notice() const { return {}; }
};

// Desktop counterpart of ios/Console/Package.swift.
struct GamePackage {
  std::string revision;  // SHA-1 of the supported cartridge
  std::string label;
  std::string style;     // the render style its graphics are made for
  // Checks an installed content folder. Throws when it is not usable.
  std::function<void(const files::Path &content)> validate;
  std::function<std::unique_ptr<GameController>(
      const Library &library, const Cartridge &game, const files::Path &content,
      std::function<void()> openShelf)>
      makeController;
};

// Every package compiled into this build.
const std::vector<GamePackage> &installedPackages();
const GamePackage *packageFor(const std::string &revision);

// Advances the cartridge at its own rate, whatever the display's.
class Pacer {
 public:
  int ticks(double elapsed, double rate, int speed) {
    remainder += (elapsed < 0.1 ? elapsed : 0.1) * rate * speed;
    int count = int(remainder);
    remainder -= count;
    int most = 4 * speed;
    return count < most ? count : most;
  }
  void reset() { remainder = 0; }

 private:
  double remainder = 0;
};

// The Classic player every cartridge can use.
std::unique_ptr<GameController> makeClassicController(const Library &library,
                                                      const Cartridge &game);
