#pragma once
#include <cstdint>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

#include "Files.h"

// The same messages the iOS console shows for these failures.
struct ImportError : std::runtime_error {
  using std::runtime_error::runtime_error;
  static ImportError unsupported() {
    return ImportError("Choose a supported cartridge or a matching .prismpack.");
  }
  static ImportError invalidPack() {
    return ImportError("This pack is incomplete, damaged or incompatible.");
  }
  static ImportError needsBase() {
    return ImportError("Install the complete base pack before replacements.");
  }
  static ImportError snapshot() {
    return ImportError("Cannot restore this session. The original save is intact.");
  }
  static ImportError occupied() { return ImportError("Close the active cartridge first."); }
};

struct Cartridge {
  std::string id;      // SHA-1 of the ROM, 40 lowercase hex digits
  files::Path file;    // <root>/Games/<id>.<gb|gbc|gba>
  std::string title;
  std::string system;  // "GB", "GBC" or "GBA"
};

class Session;

// Mirrors PlatformKit.Library. One directory holds the cartridges, their
// battery saves, the resume snapshots and any installed graphics.
class Library {
 public:
  explicit Library(files::Path directory);
  const files::Path &root() const { return directory; }
  std::vector<Cartridge> entries() const;
  Cartridge add(const files::Path &source);
  void rename(const Cartridge &item, const std::string &title) const;
  // Removes the cartridge and its resume snapshot. The battery save stays.
  void remove(const Cartridge &item) const;
  bool hasResume(const Cartridge &item) const;
  void discardResume(const Cartridge &item) const;
  std::unique_ptr<Session> open(const Cartridge &item) const;

 private:
  files::Path directory;
  files::Path games() const { return directory / "Games"; }
};

// One running cartridge. The emulator core is a process-wide singleton, so at
// most one session exists at a time.
//
// Quick resume never outranks the battery save. A snapshot holds the game's
// memory but not the save file, so restoring one from before the last in-game
// save would put the player back and let the next save overwrite the newer
// one. Each snapshot is therefore paired with the digest of the battery save
// it was taken beside, and is only restored while that save is unchanged.
class Session {
 public:
  ~Session();
  Session(const Session &) = delete;
  Session &operator=(const Session &) = delete;

  int width() const { return w; }
  int height() const { return h; }
  double rate() const { return hz; }
  // RGBA8, width * height pixels, rows packed without padding.
  const uint32_t *display();
  void step(int keys);
  void save();
  void close();
  // A note for the player when the resume snapshot was not used.
  const std::string &warning() const { return note; }

 private:
  friend class Library;
  Session(const Cartridge &item, const files::Path &directory);
  // The snapshot, the battery save it belongs with, and a record of that
  // save's digest at the moment the snapshot was written.
  files::Path resume, battery, paired;
  void record() const;
  size_t size = 0;
  int w = 0, h = 0;
  double hz = 60;
  bool open = false;
  std::string note;
};
