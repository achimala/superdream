#pragma once
#include <functional>
#include <optional>
#include <string>

#include "Files.h"

// Installed graphics for one cartridge revision. The layout follows the iOS
// console: Packs/<revision>/generations/<generation>/ holds an immutable,
// validated folder and active.json names the one in use.
//
// Plain PRSMN001 and compact SDREAM02 archives are both read. Compact .bin
// members are expanded while installing.
class PackStore {
 public:
  using Validator = std::function<void(const files::Path &)>;

  struct State {
    std::string generation, base;
    bool overlay = false;   // a personal pack is applied on top of the base
    bool disabled = false;  // installed, but the player chose Classic
  };

  PackStore(const files::Path &root, std::string revision);

  std::optional<State> state() const;
  // The folder a game package may read, when graphics are installed and on.
  std::optional<files::Path> content() const;
  // Verifies every byte, builds the complete candidate folder, runs the
  // title's validator and only then replaces the pointer. Throws ImportError.
  State install(const files::Path &archive, const Validator &validate);
  void setDisabled(bool disabled);
  // Drops a personal pack and returns to the base it was made for.
  void removeOverlay();
  void removeAll();

 private:
  files::Path store;
  std::string revision;
  files::Path folder(const std::string &generation) const;
  void publish(const State &state) const;
};
