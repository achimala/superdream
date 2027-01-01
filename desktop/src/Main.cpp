// The desktop console: a window, the library shelf and whichever game is
// running. Counterpart of ios/Console for desktop computers with OpenGL 4.5.
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <imgui.h>
#include <imgui_impl_opengl3.h>
#include <imgui_impl_sdl3.h>

#include "Audio.h"
#include "Content.h"
#include "Gl.h"
#include "Input.h"
#include "Package.h"
#include "Settings.h"
#include "Shell.h"

#ifndef APP_NAME
#define APP_NAME "Console"
#endif

namespace {
namespace fs = std::filesystem;

// ---- files chosen in a system dialog arrive on another thread -------------
struct Picked {
  enum Purpose { game, pack } purpose;
  std::string revision;
  std::vector<std::string> paths;
};
std::mutex pickedLock;
std::vector<Picked> picked;

void SDLCALL onPicked(void *context, const char *const *list, int) {
  std::unique_ptr<Picked> request(static_cast<Picked *>(context));
  if (!list) return;
  for (; *list; list++) request->paths.emplace_back(*list);
  if (request->paths.empty()) return;
  std::lock_guard<std::mutex> hold(pickedLock);
  picked.push_back(*request);
}

// ---- palette ---------------------------------------------------------------
const ImU32 ink = IM_COL32(244, 240, 255, 255);
const ImU32 quiet = IM_COL32(176, 164, 208, 255);
const ImVec4 violet(0.49f, 0.36f, 0.93f, 1);

ImU32 hue(const std::string &id, float saturation, float value) {
  unsigned seed = 0;
  for (size_t i = 0; i < 6 && i < id.size(); i++) seed = seed * 31 + unsigned(id[i]);
  float r, g, b;
  ImGui::ColorConvertHSVtoRGB(float(seed % 360) / 360, saturation, value, r, g, b);
  return IM_COL32(int(r * 255), int(g * 255), int(b * 255), 255);
}

const char *systemTitle(const std::string &system) {
  return system == "GBA" ? "Game Boy Advance" : system == "GBC" ? "Game Boy Color" : "Game Boy";
}

struct App {
  SDL_Window *window = nullptr;
  files::Path root;
  std::unique_ptr<Library> library;
  Settings settings;
  std::vector<Cartridge> games;
  int selected = 0;
  ImFont *regular = nullptr, *bold = nullptr;
  float unit = 1;

  std::unique_ptr<GameController> playing;
  Cartridge current;
  bool enhanced = false, menuOpen = false, leave = false, running = true;
  int rebinding = -1;  // a button waiting for its new key, or ButtonCount for fast-forward
  bool openSettings = false, openGraphics = false, openRename = false, openRemove = false;
  char renameText[128] = "";

  Shell shell;
  bool framed = false;                       // the handheld is around the picture this frame
  bool mouseLibrary = false, mouseFlip = false;

  std::string toast;
  Uint64 toastUntil = 0;

  files::Path settingsFile() const { return root / "settings.json"; }
  void say(const std::string &text) {
    toast = text;
    toastUntil = SDL_GetTicks() + 5000;
  }
  void refresh() {
    games = library->entries();
    selected = games.empty() ? 0 : std::clamp(selected, 0, int(games.size()) - 1);
  }
  void select(const std::string &id) {
    for (size_t i = 0; i < games.size(); i++)
      if (games[i].id == id) selected = int(i);
  }

  // ---- sessions ------------------------------------------------------------
  void play(const Cartridge &game, bool classic) {
    stop();
    try {
      auto package = packageFor(game.id);
      auto content = package ? PackStore(root, game.id).content() : std::nullopt;
      enhanced = false;
      if (package && content && !classic) {
        try {
          playing = package->makeController(*library, game, *content, [this] { leave = true; });
          enhanced = true;
        } catch (const std::exception &error) {
          say(std::string("Using original video. ") + error.what());
        }
      }
      if (!playing) playing = makeClassicController(*library, game);
      current = game;
      menuOpen = false;
      auto note = playing->notice();
      if (!note.empty()) say(note);
    } catch (const std::exception &error) {
      playing.reset();
      say(error.what());
    }
  }

  void stop() {
    if (!playing) return;
    try {
      playing->endSession();
    } catch (const std::exception &error) {
      say(error.what());
    }
    playing.reset();
    menuOpen = leave = false;
    refresh();
  }

  // The 3D key: the same cartridge, the other picture.
  bool canFlip() const {
    return playing && packageFor(current.id) && PackStore(root, current.id).content();
  }
  void flip() {
    if (!canFlip()) return;
    Cartridge game = current;
    bool classic = enhanced;
    stop();
    play(game, classic);
  }

  void suspend() {
    if (!playing) return;
    try {
      playing->suspend();
    } catch (const std::exception &error) {
      say(error.what());
    }
  }

  // ---- imports -------------------------------------------------------------
  void importGame(const files::Path &file) {
    try {
      auto game = library->add(file);
      refresh();
      select(game.id);
      say("Added " + game.title + ".");
    } catch (const std::exception &error) {
      say(error.what());
    }
  }

  void importPack(const files::Path &file, const std::string &revision) {
    // A dropped pack names no cartridge, so offer it to each supported one.
    std::string failure = ImportError::invalidPack().what();
    for (auto &package : installedPackages()) {
      if (!revision.empty() && package.revision != revision) continue;
      try {
        auto state = PackStore(root, package.revision).install(file, package.validate);
        say(state.overlay ? "Personal pack installed for " + package.label + "."
                          : "Enhanced graphics installed for " + package.label + ".");
        return;
      } catch (const std::exception &error) {
        failure = error.what();
      }
    }
    say(failure);
  }

  void importAny(const files::Path &file) {
    auto kind = files::utf8(file.extension());
    if (kind == ".prismpack" || kind == ".dreampack") {
      if (playing) return say("Return to the library to install a pack.");
      importPack(file, "");
    } else {
      if (playing) return say("Return to the library to add a game.");
      importGame(file);
    }
  }

  void chooseGame() {
    static const SDL_DialogFileFilter filters[] = {{"Game Boy games", "gb;gbc;gba"}};
    SDL_ShowOpenFileDialog(onPicked, new Picked{Picked::game, "", {}}, window, filters, 1, nullptr,
                           true);
  }
  void choosePack(const std::string &revision) {
    static const SDL_DialogFileFilter filters[] = {{"Graphics packs", "prismpack;dreampack"}};
    SDL_ShowOpenFileDialog(onPicked, new Picked{Picked::pack, revision, {}}, window, filters, 1,
                           nullptr, false);
  }
  void drainPicked() {
    std::vector<Picked> batch;
    {
      std::lock_guard<std::mutex> hold(pickedLock);
      batch.swap(picked);
    }
    for (auto &item : batch)
      for (auto &path : item.paths) {
        if (item.purpose == Picked::game) importGame(files::fromUtf8(path));
        else importPack(files::fromUtf8(path), item.revision);
      }
  }

  // ---- shared widgets ------------------------------------------------------
  bool primary(const char *label, ImVec2 size = ImVec2(0, 0)) {
    ImGui::PushStyleColor(ImGuiCol_Button, violet);
    ImGui::PushStyleColor(ImGuiCol_ButtonHovered, ImVec4(0.58f, 0.46f, 0.98f, 1));
    ImGui::PushStyleColor(ImGuiCol_ButtonActive, ImVec4(0.42f, 0.30f, 0.84f, 1));
    bool pressed = ImGui::Button(label, size);
    ImGui::PopStyleColor(3);
    return pressed;
  }

  void settingsBody() {
    ImGui::SeparatorText("Sound");
    ImGui::SetNextItemWidth(220 * unit);
    ImGui::SliderFloat("Volume", &settings.volume, 0, 1, "");
    ImGui::SameLine();
    ImGui::Checkbox("Mute", &settings.muted);
    ImGui::SeparatorText("Classic picture");
    ImGui::Checkbox("Soften pixels", &settings.smooth);
    ImGui::Checkbox("Scale by whole numbers only", &settings.wholeSteps);
    ImGui::SeparatorText("Window");
    if (shell.available()) ImGui::Checkbox("Show the handheld around the game", &settings.handheld);
    if (ImGui::Checkbox("Full screen (F11)", &settings.fullscreen))
      SDL_SetWindowFullscreen(window, settings.fullscreen);
    ImGui::SetNextItemWidth(220 * unit);
    ImGui::SliderInt("Fast-forward speed", &settings.fastSpeed, 2, 16, "%dx");
    if (!ImGui::CollapsingHeader("Keyboard keys")) return;
    ImGui::TextDisabled("Choose a button, then press its new key. Gamepads work as they are.");
    auto bind = [&](const char *name, int index, int code) {
      ImGui::PushID(index);
      const char *key = SDL_GetScancodeName(SDL_Scancode(code));
      std::string label =
          rebinding == index ? "Press a key..." : (key && *key ? key : "Unassigned");
      if (ImGui::Button(label.c_str(), ImVec2(132 * unit, 0))) rebinding = index;
      ImGui::SameLine();
      ImGui::TextUnformatted(name);
      ImGui::PopID();
    };
    if (ImGui::BeginTable("keys", 2)) {
      for (int i = 0; i < ButtonCount; i++) {
        ImGui::TableNextColumn();
        bind(buttonNames[i], i, settings.keys[i]);
      }
      ImGui::TableNextColumn();
      bind("Fast-forward (hold)", ButtonCount, settings.fastKey);
      ImGui::EndTable();
    }
    if (ImGui::Button("Restore default keys")) settings.resetKeys();
  }

  // ---- the library shelf ---------------------------------------------------
  void drawCartridge(ImDrawList *draw, ImVec2 at, ImVec2 size, const Cartridge &game, bool chosen,
                     bool graphics) {
    const float u = unit;
    if (chosen) at.y -= 5 * u;
    ImVec2 end(at.x + size.x, at.y + size.y);
    draw->AddRectFilled(ImVec2(at.x + 3 * u, at.y + 8 * u), ImVec2(end.x + 3 * u, end.y + 8 * u),
                        IM_COL32(0, 0, 0, 70), 14 * u);
    draw->AddRectFilled(at, end, IM_COL32(58, 50, 84, 255), 14 * u);
    draw->AddRectFilled(at, ImVec2(end.x, at.y + 26 * u), IM_COL32(70, 61, 100, 255), 14 * u,
                        ImDrawFlags_RoundCornersTop);
    for (int i = 0; i < 5; i++) {
      float x = at.x + size.x / 2 + (i - 2) * 12 * u;
      draw->AddRectFilled(ImVec2(x - 3 * u, at.y + 8 * u), ImVec2(x + 3 * u, at.y + 18 * u),
                          IM_COL32(44, 38, 66, 255), 2 * u);
    }
    ImVec2 a(at.x + 12 * u, at.y + 36 * u), b(end.x - 12 * u, end.y - 34 * u);
    draw->AddRectFilledMultiColor(a, b, hue(game.id, 0.55f, 0.92f), hue(game.id, 0.55f, 0.92f),
                                  hue(game.id, 0.72f, 0.58f), hue(game.id, 0.72f, 0.58f));
    draw->AddRect(a, b, IM_COL32(255, 255, 255, 50), 0, 0, u);
    draw->PushClipRect(a, b, true);
    draw->AddText(bold, 17 * u, ImVec2(a.x + 10 * u, a.y + 9 * u), IM_COL32(255, 255, 255, 245),
                  game.title.c_str(), nullptr, b.x - a.x - 20 * u);
    draw->PopClipRect();
    draw->AddText(bold, 12 * u, ImVec2(at.x + 14 * u, end.y - 25 * u), quiet, game.system.c_str());
    if (graphics) {
      ImVec2 tag(end.x - 40 * u, end.y - 27 * u);
      draw->AddRectFilled(tag, ImVec2(tag.x + 28 * u, tag.y + 18 * u),
                          ImGui::GetColorU32(violet), 9 * u);
      draw->AddText(bold, 11 * u, ImVec2(tag.x + 7 * u, tag.y + 2 * u), ink, "3D");
    }
    if (chosen) draw->AddRect(at, end, IM_COL32(196, 176, 255, 255), 14 * u, 0, 2 * u);
  }

  void shelf() {
    const float u = unit;
    auto &io = ImGui::GetIO();
    auto back = ImGui::GetBackgroundDrawList();
    back->AddRectFilledMultiColor(ImVec2(0, 0), io.DisplaySize, IM_COL32(38, 24, 66, 255),
                                  IM_COL32(30, 20, 56, 255), IM_COL32(12, 9, 24, 255),
                                  IM_COL32(16, 11, 30, 255));

    ImGui::SetNextWindowPos(ImVec2(0, 0));
    ImGui::SetNextWindowSize(io.DisplaySize);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(32 * u, 22 * u));
    ImGui::Begin("##shelf", nullptr,
                 ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoBackground |
                     ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoBringToFrontOnFocus);
    ImGui::PopStyleVar();

    ImGui::PushFont(bold, 26);
    ImGui::TextUnformatted(APP_NAME);
    ImGui::PopFont();
    ImGui::SameLine();
    ImGui::SetCursorPosY(ImGui::GetCursorPosY() + 10 * u);
    ImGui::TextColored(ImGui::ColorConvertU32ToFloat4(quiet), "%d %s", int(games.size()),
                       games.size() == 1 ? "game" : "games");
    float right = ImGui::GetWindowWidth() - 32 * u;
    ImGui::SameLine(right - 236 * u);
    ImGui::SetCursorPosY(22 * u);
    if (primary("Add game", ImVec2(112 * u, 36 * u))) chooseGame();
    ImGui::SameLine(right - 112 * u);
    if (ImGui::Button("Settings", ImVec2(112 * u, 36 * u))) openSettings = true;
    ImGui::Dummy(ImVec2(0, 10 * u));

    const float footer = games.empty() ? 0 : 92 * u;
    ImGui::BeginChild("##grid", ImVec2(0, -footer), 0, ImGuiWindowFlags_NoBackground);
    if (games.empty()) {
      ImVec2 area = ImGui::GetContentRegionAvail();
      const char *title = "Your shelf is empty";
      const char *body = "Drop a .gb, .gbc or .gba file here, or choose Add game.";
      ImGui::PushFont(bold, 22);
      ImGui::SetCursorPos(ImVec2((area.x - ImGui::CalcTextSize(title).x) / 2, area.y / 2 - 40 * u));
      ImGui::TextUnformatted(title);
      ImGui::PopFont();
      ImGui::SetCursorPosX((area.x - ImGui::CalcTextSize(body).x) / 2);
      ImGui::TextColored(ImGui::ColorConvertU32ToFloat4(quiet), "%s", body);
    } else {
      const ImVec2 card(168 * u, 204 * u);
      const float gap = 22 * u;
      int columns = std::max(1, int((ImGui::GetContentRegionAvail().x + gap) / (card.x + gap)));
      auto draw = ImGui::GetWindowDrawList();
      int start = -1;
      for (int i = 0; i < int(games.size()); i++) {
        if (i % columns) ImGui::SameLine(0, gap);
        else ImGui::Dummy(ImVec2(0, 6 * u));
        ImGui::PushID(i);
        ImVec2 at = ImGui::GetCursorScreenPos();
        bool pressed = ImGui::InvisibleButton("card", card);
        bool viaMouse = ImGui::IsItemHovered() && io.MouseReleased[0];
        if (ImGui::IsItemFocused()) selected = i;
        if (pressed && viaMouse) selected = i;
        if ((pressed && !viaMouse) || (ImGui::IsItemHovered() && ImGui::IsMouseDoubleClicked(0)))
          start = i;
        bool graphics = packageFor(games[i].id) && PackStore(root, games[i].id).content();
        drawCartridge(draw, at, card, games[i], i == selected, bool(graphics));
        ImGui::PopID();
      }
      ImGui::Dummy(ImVec2(0, 12 * u));
      if (start >= 0) play(games[start], false);
    }
    ImGui::EndChild();

    if (!games.empty() && !playing) {
      const Cartridge &game = games[selected];
      auto package = packageFor(game.id);
      PackStore store(root, game.id);
      auto state = package ? store.state() : std::nullopt;
      bool ready = state && !state->disabled;
      ImGui::Separator();
      ImGui::Dummy(ImVec2(0, 6 * u));
      ImGui::BeginGroup();
      ImGui::PushFont(bold, 20);
      ImGui::TextUnformatted(game.title.c_str());
      ImGui::PopFont();
      std::string line = systemTitle(game.system);
      if (library->hasResume(game)) line += "  \xc2\xb7  Resumes where you left off";
      if (package)
        line += ready ? "  \xc2\xb7  Enhanced graphics on"
                      : state ? "  \xc2\xb7  Enhanced graphics off"
                              : "  \xc2\xb7  Enhanced graphics available";
      ImGui::TextColored(ImGui::ColorConvertU32ToFloat4(quiet), "%s", line.c_str());
      ImGui::EndGroup();

      float x = right;
      auto place = [&](float width) {
        x -= width;
        ImGui::SameLine(x);
        x -= 10 * u;
      };
      const ImVec2 tall(0, 40 * u);
      place(76 * u);
      if (ImGui::Button("More", ImVec2(76 * u, tall.y))) ImGui::OpenPopup("more");
      if (ImGui::BeginPopup("more")) {
        if (ImGui::MenuItem("Rename")) {
          SDL_strlcpy(renameText, game.title.c_str(), sizeof renameText);
          openRename = true;
        }
        if (ImGui::MenuItem("Start over", nullptr, false, library->hasResume(game))) {
          library->discardResume(game);
          say("Next time this game starts from its last in-game save.");
        }
        if (ImGui::MenuItem("Remove from library")) openRemove = true;
        ImGui::EndPopup();
      }
      if (package) {
        place(100 * u);
        if (ImGui::Button("Graphics", ImVec2(100 * u, tall.y))) openGraphics = true;
      }
      if (ready) {
        place(124 * u);
        if (ImGui::Button("Play Classic", ImVec2(124 * u, tall.y))) play(game, true);
      }
      place(ready ? 150 * u : 112 * u);
      if (primary(ready ? "Play Enhanced" : "Play", ImVec2(ready ? 150 * u : 112 * u, tall.y)))
        play(game, false);

      dialogs(game, package, store, state);
    }
    if (openSettings) {
      ImGui::OpenPopup("Settings");
      openSettings = false;
    }
    ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x / 2, io.DisplaySize.y / 2), ImGuiCond_Appearing,
                            ImVec2(0.5f, 0.5f));
    ImGui::SetNextWindowSizeConstraints(ImVec2(0, 0),
                                        ImVec2(io.DisplaySize.x, io.DisplaySize.y - 40 * u));
    if (ImGui::BeginPopupModal("Settings", nullptr, ImGuiWindowFlags_AlwaysAutoResize)) {
      settingsBody();
      ImGui::SeparatorText("Files");
      ImGui::TextDisabled("Games, saves and graphics are kept in");
      ImGui::TextWrapped("%s", files::utf8(root).c_str());
      if (ImGui::Button("Open this folder")) {
        std::string url = "file:///" + files::utf8(root);
        SDL_OpenURL(url.c_str());
      }
      ImGui::Dummy(ImVec2(0, 6 * u));
      if (primary("Done", ImVec2(120 * u, 36 * u))) {
        rebinding = -1;
        settings.save(settingsFile());
        ImGui::CloseCurrentPopup();
      }
      ImGui::EndPopup();
    }
    ImGui::End();
  }

  void dialogs(const Cartridge &game, const GamePackage *package, PackStore &store,
               const std::optional<PackStore::State> &state) {
    const float u = unit;
    auto &io = ImGui::GetIO();
    auto center = [&] {
      ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x / 2, io.DisplaySize.y / 2),
                              ImGuiCond_Appearing, ImVec2(0.5f, 0.5f));
    };
    if (openGraphics) ImGui::OpenPopup("Enhanced graphics");
    if (openRename) ImGui::OpenPopup("Rename");
    if (openRemove) ImGui::OpenPopup("Remove this game?");
    openGraphics = openRename = openRemove = false;

    center();
    if (ImGui::BeginPopupModal("Enhanced graphics", nullptr, ImGuiWindowFlags_AlwaysAutoResize)) {
      ImGui::PushTextWrapPos(ImGui::GetCursorPosX() + 420 * u);
      if (package) {
        ImGui::PushFont(bold, 18);
        ImGui::TextUnformatted(package->label.c_str());
        ImGui::PopFont();
        if (!state) {
          ImGui::TextWrapped("This game has a 3D presentation. It needs a matching graphics "
                             "pack, a .prismpack file made for this exact cartridge.");
        } else {
          ImGui::TextWrapped(state->disabled ? "Graphics are installed and switched off. The game "
                                               "opens in Classic."
                                             : state->overlay
                                                   ? "Graphics and a personal pack are installed."
                                                   : "Graphics are installed.");
          ImGui::TextDisabled("Version %s", state->generation.substr(0, 12).c_str());
        }
        ImGui::Dummy(ImVec2(0, 6 * u));
        if (primary(state ? "Open a pack..." : "Import a pack...", ImVec2(180 * u, 36 * u)))
          choosePack(package->revision);
        if (state) {
          ImGui::SameLine();
          if (ImGui::Button(state->disabled ? "Use enhanced graphics" : "Use Classic",
                            ImVec2(200 * u, 36 * u)))
            store.setDisabled(!state->disabled);
          if (state->overlay && ImGui::Button("Remove personal pack", ImVec2(180 * u, 36 * u)))
            store.removeOverlay();
          if (state->overlay) ImGui::SameLine();
          if (ImGui::Button("Remove graphics", ImVec2(state->overlay ? 200 * u : 180 * u, 36 * u)))
            store.removeAll();
        }
      }
      ImGui::PopTextWrapPos();
      ImGui::Dummy(ImVec2(0, 6 * u));
      if (ImGui::Button("Close", ImVec2(120 * u, 36 * u))) ImGui::CloseCurrentPopup();
      ImGui::EndPopup();
    }

    center();
    if (ImGui::BeginPopupModal("Rename", nullptr, ImGuiWindowFlags_AlwaysAutoResize)) {
      ImGui::SetNextItemWidth(340 * u);
      if (ImGui::IsWindowAppearing()) ImGui::SetKeyboardFocusHere();
      bool enter = ImGui::InputText("##title", renameText, sizeof renameText,
                                    ImGuiInputTextFlags_EnterReturnsTrue);
      if (primary("Save", ImVec2(120 * u, 36 * u)) || enter) {
        library->rename(game, renameText);
        refresh();
        select(game.id);
        ImGui::CloseCurrentPopup();
      }
      ImGui::SameLine();
      if (ImGui::Button("Cancel", ImVec2(120 * u, 36 * u))) ImGui::CloseCurrentPopup();
      ImGui::EndPopup();
    }

    center();
    if (ImGui::BeginPopupModal("Remove this game?", nullptr, ImGuiWindowFlags_AlwaysAutoResize)) {
      ImGui::PushTextWrapPos(ImGui::GetCursorPosX() + 380 * u);
      ImGui::TextWrapped("%s leaves the shelf. Its in-game save file stays in the data folder, "
                         "so adding the game again picks it up.",
                         game.title.c_str());
      ImGui::PopTextWrapPos();
      ImGui::Dummy(ImVec2(0, 6 * u));
      bool removed = ImGui::Button("Remove", ImVec2(120 * u, 36 * u));
      ImGui::SameLine();
      if (primary("Keep", ImVec2(120 * u, 36 * u))) ImGui::CloseCurrentPopup();
      if (removed) {
        library->remove(game);
        ImGui::CloseCurrentPopup();
      }
      ImGui::EndPopup();
      if (removed) refresh();
    }
  }

  // ---- while a game is running --------------------------------------------
  void pauseMenu() {
    const float u = unit;
    auto &io = ImGui::GetIO();
    ImGui::GetBackgroundDrawList()->AddRectFilled(ImVec2(0, 0), io.DisplaySize,
                                                  IM_COL32(8, 5, 18, 150));
    ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x / 2, io.DisplaySize.y / 2), ImGuiCond_Always,
                            ImVec2(0.5f, 0.5f));
    ImGui::Begin("##pause", nullptr,
                 ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_AlwaysAutoResize |
                     ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoMove);
    ImGui::PushFont(bold, 20);
    ImGui::TextUnformatted(current.title.c_str());
    ImGui::PopFont();
    ImGui::TextDisabled(enhanced ? "Enhanced graphics" : "Classic");
    ImGui::Dummy(ImVec2(0, 4 * u));
    const ImVec2 wide(300 * u, 38 * u);
    if (ImGui::IsWindowAppearing()) ImGui::SetKeyboardFocusHere();
    if (primary("Resume", wide)) menuOpen = false;
    if (ImGui::Button("Save progress now", wide)) {
      suspend();
      if (toastUntil < SDL_GetTicks()) say("Saved. The game resumes here next time.");
    }
    if (canFlip() && ImGui::Button(enhanced ? "Switch to Classic" : "Switch to enhanced", wide)) {
      flip();
      return ImGui::End();
    }
    if (ImGui::Button("Restart the game", wide)) {
      Cartridge game = current;
      bool classic = !enhanced;
      stop();
      library->discardResume(game);
      play(game, classic);
    }
    if (ImGui::Button("Back to the library", wide)) leave = true;
    if (ImGui::TreeNode("Settings")) {
      settingsBody();
      ImGui::TreePop();
    }
    ImGui::Dummy(ImVec2(0, 2 * u));
    ImGui::TextDisabled("Esc closes this menu. Hold %s to fast-forward.",
                        SDL_GetScancodeName(SDL_Scancode(settings.fastKey)));
    ImGui::End();
  }

  void drawToast() {
    if (toast.empty() || SDL_GetTicks() > toastUntil) return;
    const float u = unit;
    auto &io = ImGui::GetIO();
    ImGui::SetNextWindowPos(ImVec2(io.DisplaySize.x / 2, io.DisplaySize.y - 108 * u), 0,
                            ImVec2(0.5f, 1));
    ImGui::PushStyleColor(ImGuiCol_WindowBg, ImVec4(0.09f, 0.07f, 0.16f, 0.94f));
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(18 * u, 12 * u));
    ImGui::Begin("##toast", nullptr,
                 ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_AlwaysAutoResize |
                     ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoInputs |
                     ImGuiWindowFlags_NoFocusOnAppearing | ImGuiWindowFlags_NoNav);
    ImGui::PushTextWrapPos(ImGui::GetCursorPosX() + 520 * u);
    ImGui::TextUnformatted(toast.c_str());
    ImGui::PopTextWrapPos();
    ImGui::End();
    ImGui::PopStyleVar();
    ImGui::PopStyleColor();
  }
};

void applyStyle(float unit) {
  ImGuiStyle style;
  ImGui::StyleColorsDark(&style);
  style.WindowRounding = 14;
  style.PopupRounding = 12;
  style.ChildRounding = 12;
  style.FrameRounding = 9;
  style.GrabRounding = 9;
  style.WindowPadding = ImVec2(20, 18);
  style.FramePadding = ImVec2(12, 8);
  style.ItemSpacing = ImVec2(10, 9);
  style.WindowBorderSize = 0;
  style.PopupBorderSize = 1;
  style.ScaleAllSizes(unit);
  style.FontScaleDpi = unit;
  style.FontSizeBase = 16;
  auto &c = style.Colors;
  c[ImGuiCol_Text] = ImVec4(0.96f, 0.94f, 1, 1);
  c[ImGuiCol_TextDisabled] = ImVec4(0.69f, 0.64f, 0.82f, 1);
  c[ImGuiCol_WindowBg] = ImVec4(0.10f, 0.08f, 0.18f, 0.98f);
  c[ImGuiCol_PopupBg] = ImVec4(0.11f, 0.09f, 0.20f, 0.99f);
  c[ImGuiCol_Border] = ImVec4(1, 1, 1, 0.10f);
  c[ImGuiCol_Separator] = ImVec4(1, 1, 1, 0.10f);
  c[ImGuiCol_Button] = ImVec4(1, 1, 1, 0.09f);
  c[ImGuiCol_ButtonHovered] = ImVec4(1, 1, 1, 0.16f);
  c[ImGuiCol_ButtonActive] = ImVec4(1, 1, 1, 0.22f);
  c[ImGuiCol_FrameBg] = ImVec4(1, 1, 1, 0.08f);
  c[ImGuiCol_FrameBgHovered] = ImVec4(1, 1, 1, 0.13f);
  c[ImGuiCol_FrameBgActive] = ImVec4(1, 1, 1, 0.18f);
  c[ImGuiCol_Header] = ImVec4(1, 1, 1, 0.08f);
  c[ImGuiCol_HeaderHovered] = ImVec4(1, 1, 1, 0.14f);
  c[ImGuiCol_HeaderActive] = ImVec4(1, 1, 1, 0.20f);
  c[ImGuiCol_TitleBg] = c[ImGuiCol_TitleBgActive] = ImVec4(0.14f, 0.11f, 0.25f, 1);
  c[ImGuiCol_CheckMark] = c[ImGuiCol_SliderGrab] = ImVec4(0.72f, 0.62f, 1, 1);
  c[ImGuiCol_SliderGrabActive] = ImVec4(0.82f, 0.74f, 1, 1);
  c[ImGuiCol_NavCursor] = ImVec4(0.77f, 0.69f, 1, 1);
  c[ImGuiCol_ModalWindowDimBg] = ImVec4(0.03f, 0.02f, 0.07f, 0.62f);
  ImGui::GetStyle() = style;
}

void loadFonts(App &app) {
  auto &io = ImGui::GetIO();
  const char *const faces[][2] = {
      {"C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/seguisb.ttf"},
      {"/System/Library/Fonts/Supplemental/Arial.ttf",
       "/System/Library/Fonts/Supplemental/Arial Bold.ttf"},
      {"/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
       "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"},
  };
  for (auto &face : faces) {
    std::error_code ec;
    if (!fs::exists(face[0], ec)) continue;
    app.regular = io.Fonts->AddFontFromFileTTF(face[0]);
    app.bold = fs::exists(face[1], ec) ? io.Fonts->AddFontFromFileTTF(face[1]) : nullptr;
    break;
  }
  if (!app.regular) app.regular = io.Fonts->AddFontDefault();
  if (!app.bold) app.bold = app.regular;
}

struct Options {
  std::string data, play, screenshot, open;
  std::vector<std::string> imports;
  bool classic = false;
  int frames = 0, hold = 0, width = 1200, height = 800;
};

Options parse(int argc, char **argv) {
  Options out;
  for (int i = 1; i < argc; i++) {
    std::string arg = argv[i];
    auto value = [&]() -> std::string { return i + 1 < argc ? argv[++i] : ""; };
    if (arg == "--data") out.data = value();
    else if (arg == "--import") out.imports.push_back(value());
    else if (arg == "--play") out.play = value();
    else if (arg == "--classic") out.classic = true;
    else if (arg == "--frames") out.frames = atoi(value().c_str());
    else if (arg == "--hold") out.hold = atoi(value().c_str());
    else if (arg == "--screenshot") out.screenshot = value();
    else if (arg == "--open") out.open = value();
    else if (arg == "--size") sscanf(value().c_str(), "%dx%d", &out.width, &out.height);
    else if (!arg.empty() && arg[0] != '-') out.imports.push_back(arg);
  }
  return out;
}

// An uncompressed PNG, enough for a check screenshot without another library.
void writePng(const std::string &file, int width, int height, const std::vector<uint8_t> &rgba) {
  std::vector<uint8_t> raw;
  for (int y = height - 1; y >= 0; y--) {  // the framebuffer's first row is the bottom one
    raw.push_back(0);
    raw.insert(raw.end(), rgba.begin() + size_t(y) * width * 4,
               rgba.begin() + size_t(y + 1) * width * 4);
  }
  std::vector<uint8_t> out = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};
  auto word = [](std::vector<uint8_t> &to, uint32_t v) {
    for (int shift = 24; shift >= 0; shift -= 8) to.push_back(uint8_t(v >> shift));
  };
  auto chunk = [&](const char *kind, const std::vector<uint8_t> &body) {
    std::vector<uint8_t> part(kind, kind + 4);
    part.insert(part.end(), body.begin(), body.end());
    uint32_t crc = 0xffffffff;
    for (uint8_t byte : part) {
      crc ^= byte;
      for (int bit = 0; bit < 8; bit++) crc = crc >> 1 ^ (crc & 1 ? 0xedb88320 : 0);
    }
    word(out, uint32_t(body.size()));
    out.insert(out.end(), part.begin(), part.end());
    word(out, ~crc);
  };
  std::vector<uint8_t> header;
  word(header, uint32_t(width));
  word(header, uint32_t(height));
  header.insert(header.end(), {8, 6, 0, 0, 0});
  chunk("IHDR", header);
  std::vector<uint8_t> data = {0x78, 0x01};
  uint32_t a = 1, b = 0;
  for (size_t at = 0; at < raw.size(); at += 65535) {
    size_t n = std::min<size_t>(65535, raw.size() - at);
    data.push_back(at + n == raw.size());
    data.insert(data.end(), {uint8_t(n), uint8_t(n >> 8), uint8_t(~n), uint8_t(~n >> 8)});
    data.insert(data.end(), raw.begin() + at, raw.begin() + at + n);
    for (size_t i = at; i < at + n; i++) {
      a = (a + raw[i]) % 65521;
      b = (b + a) % 65521;
    }
  }
  word(data, b << 16 | a);
  chunk("IDAT", data);
  chunk("IEND", {});
  if (FILE *f = fopen(file.c_str(), "wb")) {
    fwrite(out.data(), 1, out.size(), f);
    fclose(f);
  }
}

void capture(const std::string &file, int width, int height) {
  std::vector<uint8_t> pixels(size_t(width) * height * 4);
  glBindFramebuffer(GL_FRAMEBUFFER, 0);
  glReadBuffer(GL_BACK);
  glPixelStorei(GL_PACK_ALIGNMENT, 1);
  glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, pixels.data());
  for (size_t i = 3; i < pixels.size(); i += 4) pixels[i] = 255;
  writePng(file, width, height, pixels);
}
}  // namespace

int main(int argc, char **argv) {
  Options options = parse(argc, argv);
  if (!SDL_Init(SDL_INIT_VIDEO | SDL_INIT_AUDIO | SDL_INIT_GAMEPAD)) {
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, APP_NAME, SDL_GetError(), nullptr);
    return 1;
  }
  App app;
  if (!options.data.empty()) {
    app.root = files::fromUtf8(options.data);
  } else {
    char *pref = SDL_GetPrefPath(nullptr, APP_NAME);
    app.root = files::fromUtf8(pref ? pref : "data");
    SDL_free(pref);
  }
  std::error_code ec;
  fs::create_directories(app.root, ec);
  app.library = std::make_unique<Library>(app.root);
  app.settings.load(app.settingsFile());

  SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 4);
  SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 5);
  SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);
  SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 0);
  app.window = SDL_CreateWindow(APP_NAME, std::clamp(options.width, 480, 7680),
                                std::clamp(options.height, 360, 4320),
                                SDL_WINDOW_OPENGL | SDL_WINDOW_RESIZABLE |
                                    SDL_WINDOW_HIGH_PIXEL_DENSITY | SDL_WINDOW_HIDDEN);
  SDL_GLContext context = app.window ? SDL_GL_CreateContext(app.window) : nullptr;
  if (!context || !gl::load()) {
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, APP_NAME,
                             "This computer's graphics driver does not offer OpenGL 4.5, which "
                             "the console needs.",
                             app.window);
    return 1;
  }
  SDL_GL_SetSwapInterval(1);
  SDL_SetWindowMinimumSize(app.window, 480, 360);
  if (app.settings.fullscreen) SDL_SetWindowFullscreen(app.window, true);
  SDL_ShowWindow(app.window);

  IMGUI_CHECKVERSION();
  ImGui::CreateContext();
  auto &io = ImGui::GetIO();
  io.IniFilename = nullptr;
  io.ConfigFlags |= ImGuiConfigFlags_NavEnableKeyboard | ImGuiConfigFlags_NavEnableGamepad;
  app.unit = SDL_GetWindowDisplayScale(app.window);
  if (!(app.unit >= 0.5f && app.unit <= 4)) app.unit = 1;
  applyStyle(app.unit);
  loadFonts(app);
  ImGui_ImplSDL3_InitForOpenGL(app.window, context);
  ImGui_ImplOpenGL3_Init("#version 450");

  if (char *base = const_cast<char *>(SDL_GetBasePath()))
    app.shell.load(files::fromUtf8(base) / "shell");
  audio::start();
  for (auto &file : options.imports) app.importAny(files::fromUtf8(file));
  app.refresh();
  if (!options.play.empty()) {
    for (auto &game : app.games)
      if (options.play == "first" || game.id == options.play) {
        app.play(game, options.classic);
        break;
      }
  }

  // For checks and screenshots: start with one of the panels showing.
  app.menuOpen = options.open == "menu" && app.playing;
  app.openSettings = options.open == "settings";
  app.openGraphics = options.open == "graphics";

  Uint64 last = SDL_GetPerformanceCounter();
  int shown = 0;
  while (app.running) {
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
      ImGui_ImplSDL3_ProcessEvent(&event);
      input::handle(event);
      switch (event.type) {
        case SDL_EVENT_QUIT:
          app.running = false;
          break;
        case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
          if (event.window.windowID == SDL_GetWindowID(app.window)) app.running = false;
          break;
        case SDL_EVENT_WINDOW_FOCUS_LOST:
          app.suspend();
          break;
        case SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED: {
          float unit = SDL_GetWindowDisplayScale(app.window);
          if (unit >= 0.5f && unit <= 4) applyStyle(app.unit = unit);
          break;
        }
        case SDL_EVENT_DROP_FILE:
          if (event.drop.data) app.importAny(files::fromUtf8(event.drop.data));
          break;
        case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
          if (event.gbutton.button == SDL_GAMEPAD_BUTTON_GUIDE && app.playing) {
            app.menuOpen = !app.menuOpen;
            if (app.menuOpen) app.suspend();
          }
          break;
        case SDL_EVENT_KEY_DOWN:
          if (event.key.repeat) break;
          if (app.rebinding >= 0) {
            if (event.key.scancode != SDL_SCANCODE_ESCAPE) {
              if (app.rebinding < ButtonCount) app.settings.keys[app.rebinding] = event.key.scancode;
              else app.settings.fastKey = event.key.scancode;
            }
            app.rebinding = -1;
          } else if (event.key.scancode == SDL_SCANCODE_F11) {
            app.settings.fullscreen = !app.settings.fullscreen;
            SDL_SetWindowFullscreen(app.window, app.settings.fullscreen);
          } else if (event.key.scancode == SDL_SCANCODE_ESCAPE && app.playing) {
            app.menuOpen = !app.menuOpen;
            if (app.menuOpen) app.suspend();
            else app.settings.save(app.settingsFile());
          }
          break;
      }
    }
    app.drainPicked();
    audio::setVolume(app.settings.muted ? 0 : app.settings.volume * app.settings.volume);

    Uint64 now = SDL_GetPerformanceCounter();
    double elapsed = double(now - last) / double(SDL_GetPerformanceFrequency());
    last = now;
    int width = 0, height = 0;
    SDL_GetWindowSizeInPixels(app.window, &width, &height);
    if (SDL_GetWindowFlags(app.window) & SDL_WINDOW_MINIMIZED || width <= 0 || height <= 0) {
      SDL_Delay(16);
      continue;
    }

    ImGui_ImplOpenGL3_NewFrame();
    ImGui_ImplSDL3_NewFrame();
    ImGui::NewFrame();
    ImGui::PushFont(app.regular, 16);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, width, height);
    glDisable(GL_SCISSOR_TEST);
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);

    if (app.playing) {
      FrameInfo info;
      info.width = width;
      info.height = height;
      info.scale = app.unit;
      info.elapsed = elapsed;
      info.paused = app.menuOpen;
      bool typing = app.menuOpen || app.rebinding >= 0;
      info.keys = typing ? 0 : (input::keys(app.settings) | options.hold);
      // The handheld frames the picture when its photographs are installed
      // and the window is wide enough. Its keys answer the mouse.
      app.framed = app.settings.handheld && app.shell.arrange(float(width), float(height));
      info.viewWidth = float(width);
      info.viewHeight = float(height);
      bool library = false, flip = false;
      if (app.framed) {
        ImVec2 a = app.shell.pictureMin(), b = app.shell.pictureMax();
        info.viewX = a.x;
        info.viewY = a.y;
        info.viewWidth = b.x - a.x;
        info.viewHeight = b.y - a.y;
        glClearColor(0.055f, 0.043f, 0.10f, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        if (!typing && io.MouseDown[0] && !io.WantCaptureMouse) {
          auto touch = app.shell.touch(io.MousePos);
          info.keys |= touch.keys;
          library = touch.library;
          flip = touch.flip;
        }
      }
      bool pressedLibrary = library && !app.mouseLibrary, pressedFlip = flip && !app.mouseFlip;
      app.mouseLibrary = library;
      app.mouseFlip = flip;
      info.speed = !typing && input::fast(app.settings) ? app.settings.fastSpeed : 1;
      info.smooth = app.settings.smooth;
      info.wholeSteps = app.settings.wholeSteps;
      try {
        app.playing->frame(info);
      } catch (const std::exception &error) {
        app.say(error.what());
        app.leave = true;
      }
      if (app.framed)
        app.shell.draw(ImGui::GetBackgroundDrawList(), info.keys, library, flip, app.canFlip());
      if (pressedLibrary) {
        app.menuOpen = true;
        app.suspend();
      } else if (pressedFlip) {
        app.flip();
      }
      if (app.menuOpen && app.playing) app.pauseMenu();
    } else {
      app.shelf();
    }
    app.drawToast();
    ImGui::PopFont();
    ImGui::Render();
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, width, height);
    ImGui_ImplOpenGL3_RenderDrawData(ImGui::GetDrawData());

    if (options.frames > 0 && ++shown >= options.frames) {
      if (!options.screenshot.empty()) capture(options.screenshot, width, height);
      app.running = false;
    }
    SDL_GL_SwapWindow(app.window);
    if (app.leave) app.stop();
  }

  app.stop();
  app.settings.save(app.settingsFile());
  audio::stop();
  input::shutdown();
  ImGui_ImplOpenGL3_Shutdown();
  ImGui_ImplSDL3_Shutdown();
  ImGui::DestroyContext();
  SDL_GL_DestroyContext(context);
  SDL_DestroyWindow(app.window);
  SDL_Quit();
  return 0;
}
