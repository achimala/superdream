#pragma once
#include <map>
#include <string>

#include <imgui.h>

#include "Files.h"
#include "Gl.h"

// The hardware itself: photographs of the clear purple handheld from
// ios/Console/Hardware/deck, composited around the game picture. A key that
// goes down lays a second photograph over its own place, as DeckShell does.
// The desktop uses the three landscape forms: wide, short and duo.
class Shell {
 public:
  struct Touch {
    int keys = 0;          // GBA key mask held with the mouse
    bool library = false;  // the library key is down
    bool flip = false;     // the 3D key is down
  };

  ~Shell();
  // Reads deck.json from a folder of converted photographs. False when the
  // artwork was not installed beside the program.
  bool load(const files::Path &folder);
  bool available() const { return !forms.empty(); }

  // Chooses and places a form for this window. False when the window is too
  // small or too tall for a landscape handheld.
  bool arrange(float width, float height);
  // Where the LCD is, in window pixels from the top left.
  ImVec2 pictureMin() const { return pictureA; }
  ImVec2 pictureMax() const { return pictureB; }

  // The case around the picture, then the lens, and a plate for every key held.
  void draw(ImDrawList *list, int keys, bool library, bool flip, bool hasFlip);
  Touch touch(ImVec2 mouse) const;

 private:
  struct Key {
    float x = 0, y = 0, w = 0, h = 0;
    bool round = false;
  };
  struct Form {
    float width = 0, height = 0;
    float screen[4] = {0, 0, 0, 0}, window[4] = {0, 0, 0, 0};
    std::map<std::string, Key> keys;
    std::map<std::string, Key> patches;
    std::map<std::string, GLuint> photos;  // loaded on first use, 0 when missing
  };
  files::Path root;
  std::map<std::string, Form> forms;
  Form *form = nullptr;
  std::string formName;
  float scale = 1;
  ImVec2 origin, pictureA, pictureB;

  GLuint photo(const std::string &name);
  ImVec2 place(float x, float y) const { return ImVec2(origin.x + x * scale, origin.y + y * scale); }
};
