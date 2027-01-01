// Headless checks for the parts that need no window: digests, the library,
// a running cartridge, resume snapshots and graphics pack installs.
// Run through `python desktop/setup.py check`, which prepares the inputs.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <string>
#include <vector>

#include "../src/Content.h"
#include "../src/Hash.h"
#include "../src/Library.h"

extern "C" {
#include "../../ios/Platform/Core/GameRead.h"
}

namespace fs = std::filesystem;

namespace {
int failures = 0;

void expect(bool ok, const char *what) {
  printf("%s  %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) failures++;
}

bool refuses(const std::function<void()> &action) {
  try {
    action();
  } catch (const std::exception &) {
    return true;
  }
  return false;
}

// Sunseed marks the bee with five pure yellow pixels. Their mean column is
// enough to tell that the cartridge ran and answered the pad.
bool beeColumn(Session &session, double &column) {
  const uint32_t *rgb = session.display();
  int count = 0, sum = 0;
  for (int y = 0; y < session.height(); y++)
    for (int x = 0; x < session.width(); x++)
      if ((rgb[y * session.width() + x] & 0xffff) == 0xffff) sum += x, count++;
  column = count ? double(sum) / count : 0;
  return count == 5;
}

std::vector<uint8_t> bytes(const files::Path &file) {
  return files::read(file, 0, 1u << 30).value_or(std::vector<uint8_t>{});
}

void digests() {
  expect(sha1Hex("abc", 3) == "a9993e364706816aba3e25717850c26c9cd0d89d", "SHA-1 of abc");
  expect(sha256Hex("abc", 3) ==
             "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
         "SHA-256 of abc");
  std::string long1(1000, 'a');
  Sha256 streamed;
  for (int i = 0; i < 1000; i++) streamed.update(long1.data(), long1.size());
  expect(streamed.hex() == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0",
         "SHA-256 of a million letters, streamed");
}

void cartridge(const files::Path &inputs, const files::Path &root) {
  const std::string revision = "a3a4f2622911c92a6205336ffcbb578005060fe7";
  Library library(root);
  expect(refuses([&] { library.add(inputs / "not-a-game.gba"); }), "a file that is no cartridge is refused");
  auto game = library.add(inputs / "Sunseed.gba");
  expect(game.id == revision && game.system == "GBA", "Sunseed is recognised by its revision");
  expect(library.add(inputs / "Sunseed.gba").id == game.id && library.entries().size() == 1,
         "adding it twice keeps one copy");

  double start = 0, moved = 0, resumed = 0;
  {
    auto session = library.open(game);
    expect(session->width() == 240 && session->height() == 160, "the picture is 240 by 160");
    expect(session->rate() > 59 && session->rate() < 61, "the cartridge runs near 59.73 Hz");
    expect(refuses([&] { library.open(game); }), "a second session is refused while one is open");
    for (int i = 0; i < 30; i++) session->step(0);
    expect(beeColumn(*session, start), "the bee's five marker pixels are on screen");
    for (int i = 0; i < 20; i++) session->step(16);
    expect(beeColumn(*session, moved) && moved > start + 10, "holding Right moves the bee right");
    session->close();
  }
  expect(library.hasResume(game), "closing writes a resume snapshot");
  {
    auto session = library.open(game);
    session->step(0);
    expect(session->warning().empty() && beeColumn(*session, resumed) && resumed > start + 10,
           "reopening resumes where the bee was");
    session->close();
  }
  library.discardResume(game);
  {
    auto session = library.open(game);
    for (int i = 0; i < 30; i++) session->step(0);
    double fresh = 0;
    expect(beeColumn(*session, fresh) && fresh < start + 1, "starting over puts the bee back");
    session->close();
  }
}

// The counter cartridge from setup.py: every press of A adds one to a count
// and writes it to battery RAM, so a press is an in-game save.
int count() {
  auto port = gameReadFrame();
  return port ? int(port->byte(0xC000)) : -1;
}

void press(Session &session) {
  for (int i = 0; i < 4; i++) session.step(1);
  for (int i = 0; i < 4; i++) session.step(0);
}

int saved(const files::Path &root, const Cartridge &game) {
  auto data = bytes(root / files::fromUtf8(game.id + ".sav"));
  return data.empty() ? -1 : data[0];
}

// A process that ends while the game is open, as a crash or a kill would.
// `presses` in-game saves are made first. With `pause`, the console also
// wrote a snapshot after them, as it does when the window loses focus.
int abandon(const files::Path &root, int presses, bool pause) {
  Library library(root);
  auto session = library.open(library.entries().at(0));
  for (int i = 0; i < 20; i++) session->step(0);
  for (int i = 0; i < presses; i++) press(*session);
  if (pause) session->save();
  fflush(stdout);
  std::_Exit(0);
}

bool runAbandon(const std::string &program, const files::Path &root, int presses, bool pause) {
  std::string command = "\"" + program + "\" --abandon \"" + files::utf8(root) + "\" " +
                        std::to_string(presses) + (pause ? " pause" : " leave");
#ifdef _WIN32
  command = "\"" + command + "\"";  // cmd.exe strips one outer pair of quotes
#endif
  return std::system(command.c_str()) == 0;
}

// The two quick-resume failures from issue 3, and that an honest resume
// still works.
void resume(const files::Path &inputs, const files::Path &root, const std::string &program) {
  Library library(root);
  auto game = library.add(inputs / "counter.gb");
  expect(game.system == "GB", "the counter cartridge is a Game Boy game");
  {
    auto session = library.open(game);
    expect(session->width() == 160 && session->height() == 144, "its picture is 160 by 144");
    for (int i = 0; i < 20; i++) session->step(0);
    expect(count() == 0, "the count starts at nothing");
    session->close();
  }
  expect(library.hasResume(game), "leaving writes a resume snapshot at a count of 0");

  expect(runAbandon(program, root, 2, false) && saved(root, game) == 2,
         "two in-game saves, then the process ends without closing: the save holds 2");
  {
    auto session = library.open(game);
    for (int i = 0; i < 20; i++) session->step(0);
    expect(!session->warning().empty() && count() == 2,
           "the older snapshot is not restored over the newer save");
    press(*session);
    session->close();
  }
  expect(saved(root, game) == 3, "saving once more holds 3, not 1");
  {
    auto session = library.open(game);
    for (int i = 0; i < 5; i++) session->step(0);
    expect(session->warning().empty() && count() == 3, "a snapshot that matches its save resumes");
    session->close();
  }

  expect(runAbandon(program, root, 1, true) && saved(root, game) == 4,
         "a save, a pause that snapshots, then the process ends: the save holds 4");
  {
    auto session = library.open(game);
    for (int i = 0; i < 5; i++) session->step(0);
    expect(session->warning().empty() && count() == 4, "the snapshot from that pause still resumes");
    session->close();
  }

  // A snapshot of the wrong size must not block the game.
  auto state = root / files::fromUtf8(game.id + "-v1.state");
  auto whole = bytes(state);
  whole.pop_back();
  files::writeAtomic(state, whole.data(), whole.size());
  {
    auto session = library.open(game);
    for (int i = 0; i < 20; i++) session->step(0);
    expect(!session->warning().empty() && count() == 4,
           "a truncated snapshot is set aside and the game opens from its save");
    press(*session);
    session->close();
  }
  expect(saved(root, game) == 5 && !library.open(game)->warning().size(),
         "and it saves and resumes normally afterwards");
}

void graphics(const files::Path &inputs, const files::Path &root, bool compact) {
  const std::string revision = "a3a4f2622911c92a6205336ffcbb578005060fe7";
  auto hasColors = [](const files::Path &folder) {
    if (!fs::exists(folder / "flowers.json")) throw std::runtime_error("missing");
  };
  PackStore store(root, revision);
  expect(!store.state() && !store.content(), "nothing is installed at first");
  expect(refuses([&] { store.install(inputs / "colors.prismpack", hasColors); }),
         "a personal pack needs its base first");
  auto base = store.install(inputs / "Garden.prismpack", hasColors);
  auto colors = bytes(inputs / "flowers.json");
  expect(!base.overlay && base.generation == sha256Hex(colors.data(), colors.size()),
         "the base installs under its generation");
  expect(store.content() && bytes(*store.content() / "flowers.json") == colors,
         "its file is the one that was packed");
  expect(refuses([&] { store.install(inputs / "damaged.prismpack", hasColors); }) &&
             store.state()->generation == base.generation,
         "a damaged pack is refused and the installation is untouched");
  expect(refuses([&] { store.install(inputs / "Garden.prismpack", [](const files::Path &) {
           throw std::runtime_error("no");
         }); }),
         "a pack the title rejects is refused");
  auto layer = store.install(inputs / "colors.prismpack", hasColors);
  expect(layer.overlay && layer.base == base.generation && layer.generation != base.generation,
         "the personal pack makes a new generation on that base");
  store.setDisabled(true);
  expect(!store.content() && store.state()->disabled, "Use Classic hides the graphics");
  store.setDisabled(false);
  store.removeOverlay();
  expect(store.state()->generation == base.generation, "removing the personal pack restores the base");
  store.removeAll();
  expect(!store.state(), "removing the graphics leaves nothing active");

  if (!compact) {
    printf("skip  compact packs (Python needs brotli and numpy to build the input)\n");
    return;
  }
  const std::string other = "00000000000000000000000000000000000000a1";
  for (const char *archive : {"scene.prismpack", "scene.dreampack"}) {
    PackStore scene(root, other);
    scene.removeAll();
    scene.install(inputs / archive, nullptr);
    auto folder = scene.content();
    bool same = folder && bytes(*folder / "world" / "scene.bin") == bytes(inputs / "scene" / "world" / "scene.bin") &&
                bytes(*folder / "world" / "notes.json") == bytes(inputs / "scene" / "world" / "notes.json");
    expect(same, strstr(archive, "dream") ? "a compact pack expands to the original files"
                                           : "the same pack installs from its plain form");
  }
}
}  // namespace

int main(int argc, char **argv) {
  if (argc == 5 && !strcmp(argv[1], "--abandon"))
    return abandon(files::fromUtf8(argv[2]), atoi(argv[3]), !strcmp(argv[4], "pause"));
  if (argc < 3) {
    fprintf(stderr, "usage: checks INPUTS SCRATCH [--compact]\n");
    return 2;
  }
  auto inputs = files::fromUtf8(argv[1]), scratch = files::fromUtf8(argv[2]);
  bool compact = argc > 3 && !strcmp(argv[3], "--compact");
  std::error_code ec;
  fs::remove_all(scratch, ec);
  fs::create_directories(scratch, ec);
  try {
    digests();
    cartridge(inputs, scratch / "library");
    resume(inputs, scratch / "resume", argv[0]);
    graphics(inputs, scratch / "graphics", compact);
  } catch (const std::exception &error) {
    printf("FAIL  stopped early: %s\n", error.what());
    failures++;
  }
  printf(failures ? "\n%d check(s) failed\n" : "\nall checks passed\n", failures);
  return failures ? 1 : 0;
}
