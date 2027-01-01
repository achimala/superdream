#include "Content.h"

#include <cstring>
#include <fstream>
#include <map>
#include <set>

#include <brotli/decode.h>
#include <nlohmann/json.hpp>

#include "Hash.h"
#include "Library.h"

namespace fs = std::filesystem;
using json = nlohmann::json;

namespace {
// Limits from ios/Tools/prism_pack.py.
constexpr uint64_t maxIndex = 8ull << 20;
constexpr size_t maxCount = 32768;
constexpr uint64_t maxFile = 512ull << 20;
constexpr uint64_t maxContent = 16ull << 30;

struct Entry {
  uint64_t bytes = 0;
  std::string sha256;
};
using Files = std::map<std::string, Entry>;  // ordered by path, as the tool sorts

bool segment(const std::string &part) {
  if (part.empty() || part.size() > 80 || part.back() == '.') return false;
  if (part.find("..") != std::string::npos) return false;
  for (size_t i = 0; i < part.size(); i++) {
    char c = part[i];
    bool word = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9');
    if (!(word || (i > 0 && (c == '.' || c == '_' || c == '-')))) return false;
  }
  return true;
}

bool endsWith(const std::string &text, const char *suffix) {
  size_t n = strlen(suffix);
  return text.size() >= n && text.compare(text.size() - n, n, suffix) == 0;
}

bool validPath(const std::string &path, bool directory = false) {
  if (path.empty() || path.size() > 240) return false;
  size_t start = 0, parts = 0;
  while (true) {
    size_t slash = path.find('/', start);
    auto part = path.substr(start, slash == std::string::npos ? slash : slash - start);
    if (!segment(part) || ++parts > 8) return false;
    if (slash == std::string::npos) break;
    start = slash + 1;
  }
  return directory || endsWith(path, ".json") || endsWith(path, ".png") || endsWith(path, ".bin");
}

std::string lower(std::string text) {
  for (auto &c : text) c = char(tolower(static_cast<unsigned char>(c)));
  return text;
}

void require(bool ok) {
  if (!ok) throw ImportError::invalidPack();
}

void validate(const Files &entries) {
  require(!entries.empty() && entries.size() <= maxCount);
  uint64_t total = 0;
  std::map<std::string, std::string> names;
  for (auto &[name, entry] : entries) {
    require(validPath(name) && entry.bytes > 0 && entry.bytes <= maxFile &&
            files::isHex(entry.sha256, 64));
    total += entry.bytes;
    // No case collisions, and no file that is also another file's folder.
    std::string path;
    size_t start = 0;
    while (true) {
      size_t slash = name.find('/', start);
      path = name.substr(0, slash);
      auto [seen, fresh] = names.emplace(lower(path), path);
      require(seen->second == path && (path == name || !entries.count(path)));
      if (slash == std::string::npos) break;
      start = slash + 1;
    }
  }
  require(total <= maxContent);
}

// Canonical JSON as Python writes it: sorted keys, compact, ASCII. Every
// string here is already restricted to a safe ASCII alphabet.
std::string identity(const std::string &revision, const Files &entries) {
  validate(entries);
  if (entries.size() == 1) return entries.begin()->second.sha256;
  std::string text = "{\"files\":{";
  bool first = true;
  for (auto &[name, entry] : entries) {
    if (!first) text += ',';
    first = false;
    text += '"' + name + "\":{\"bytes\":" + std::to_string(entry.bytes) + ",\"sha256\":\"" +
            entry.sha256 + "\"}";
  }
  text += "},\"revision\":\"" + revision + "\",\"version\":1}";
  return sha256Hex(text.data(), text.size());
}

std::string digest(const files::Path &file, uint64_t &size) {
  std::ifstream in(file, std::ios::binary);
  require(bool(in));
  Sha256 hash;
  std::vector<char> block(1 << 20);
  size = 0;
  while (in) {
    in.read(block.data(), std::streamsize(block.size()));
    auto n = in.gcount();
    if (n <= 0) break;
    hash.update(block.data(), size_t(n));
    size += uint64_t(n);
  }
  return hash.hex();
}

Files scan(const files::Path &folder) {
  Files out;
  std::error_code ec;
  require(fs::is_directory(folder, ec));
  for (auto &entry : fs::recursive_directory_iterator(folder, ec)) {
    if (entry.is_directory()) continue;
    require(entry.is_regular_file() && !entry.is_symlink());
    auto name = files::utf8(fs::relative(entry.path(), folder, ec));
    Entry item;
    item.sha256 = digest(entry.path(), item.bytes);
    out[name] = item;
  }
  return out;
}

struct Header {
  std::string kind, generation, base;
  Files entries;
  std::vector<std::string> remove, replace;
};

Header parse(const std::string &index, const std::string &revision) {
  Header out;
  try {
    auto obj = json::parse(index);
    require(obj.at("version") == 1 && obj.at("revision") == revision);
    out.kind = obj.at("kind").get<std::string>();
    out.generation = obj.at("generation").get<std::string>();
    require(files::isHex(out.generation, 64));
    std::string previous;
    for (auto &item : obj.at("files")) {
      auto path = item.at("path").get<std::string>();
      require(path > previous);
      previous = path;
      out.entries[path] = {item.at("bytes").get<uint64_t>(), item.at("sha256").get<std::string>()};
    }
    for (auto &item : obj.at("remove")) out.remove.push_back(item.get<std::string>());
    for (auto &item : obj.at("replace")) out.replace.push_back(item.get<std::string>());
    if (out.kind == "base") {
      require(!obj.contains("base") && out.remove.empty() && out.replace.empty());
    } else {
      require(out.kind == "overlay" && !obj.contains("rights"));
      out.base = obj.at("base").get<std::string>();
      require(files::isHex(out.base, 64) && out.remove.size() <= maxCount &&
              out.replace.size() <= 256);
      for (auto &path : out.remove) require(validPath(path) && !out.entries.count(path));
      for (auto &path : out.replace) require(validPath(path, true));
    }
  } catch (const json::exception &) {
    throw ImportError::invalidPack();
  }
  validate(out.entries);
  return out;
}

uint32_t little(const char *p) {
  return uint8_t(p[0]) | uint8_t(p[1]) << 8 | uint8_t(p[2]) << 16 | uint32_t(uint8_t(p[3])) << 24;
}

// One block of a compact .bin member, as prism_pack.decode_frame reads it.
// Mode 0 is stored as is, 1 is Brotli, and 20 is Brotli over byte lanes of
// 20-byte vertices that hold each row's difference from the one before.
void decodeFrame(int mode, const std::vector<char> &body, std::vector<char> &out) {
  if (mode == 0) {
    require(body.size() == out.size());
    out = body;
    return;
  }
  require(mode == 1 || mode == 20);
  std::vector<char> raw(out.size());
  size_t produced = raw.size();
  auto result = BrotliDecoderDecompress(body.size(), reinterpret_cast<const uint8_t *>(body.data()),
                                        &produced, reinterpret_cast<uint8_t *>(raw.data()));
  require(result == BROTLI_DECODER_RESULT_SUCCESS && produced == raw.size());
  if (mode == 1) {
    out.swap(raw);
    return;
  }
  size_t rows = raw.size() / size_t(mode), end = rows * size_t(mode);
  for (size_t lane = 0; lane < size_t(mode); lane++) {
    uint8_t sum = 0;
    for (size_t row = 0; row < rows; row++) {
      sum = uint8_t(sum + uint8_t(raw[lane * rows + row]));
      out[row * size_t(mode) + lane] = char(sum);
    }
  }
  std::copy(raw.begin() + end, raw.end(), out.begin() + end);
}

struct Staging {
  files::Path path;
  ~Staging() {
    std::error_code ec;
    fs::remove_all(path, ec);
  }
};
}  // namespace

PackStore::PackStore(const files::Path &root, std::string rev)
    : store(root / "Packs" / files::fromUtf8(rev)), revision(std::move(rev)) {}

files::Path PackStore::folder(const std::string &generation) const {
  return store / "generations" / files::fromUtf8(generation);
}

std::optional<PackStore::State> PackStore::state() const {
  auto text = files::readText(store / "active.json", 65536);
  if (!text) return std::nullopt;
  try {
    auto obj = json::parse(*text);
    State out;
    out.generation = obj.at("generation").get<std::string>();
    if (obj.at("revision") != revision || !files::isHex(out.generation, 64)) return std::nullopt;
    out.base = obj.value("base", out.generation);
    out.overlay = out.base != out.generation;
    out.disabled = obj.value("disabled", false);
    std::error_code ec;
    if (!files::isHex(out.base, 64) || !fs::is_directory(folder(out.generation), ec))
      return std::nullopt;
    return out;
  } catch (const json::exception &) {
    return std::nullopt;
  }
}

std::optional<files::Path> PackStore::content() const {
  auto current = state();
  if (!current || current->disabled) return std::nullopt;
  return folder(current->generation);
}

void PackStore::publish(const State &next) const {
  json obj = {{"version", 1},
              {"revision", revision},
              {"generation", next.generation},
              {"base", next.base},
              {"disabled", next.disabled}};
  if (!files::writeAtomic(store / "active.json", obj.dump())) throw ImportError::invalidPack();
}

PackStore::State PackStore::install(const files::Path &archive, const Validator &check) {
  std::error_code ec;
  require(fs::is_regular_file(fs::symlink_status(archive, ec)));
  std::ifstream in(archive, std::ios::binary);
  char prefix[12];
  require(bool(in.read(prefix, 12)));
  bool compact = !memcmp(prefix, "SDREAM02", 8);
  require(compact || !memcmp(prefix, "PRSMN001", 8));
  uint32_t length = little(prefix + 8);
  require(length > 0 && length <= maxIndex);
  std::string index(length, '\0');
  require(bool(in.read(index.data(), length)));
  auto header = parse(index, revision);

  auto current = state();
  Files result = header.entries;
  if (header.kind == "overlay") {
    if (!current) throw ImportError::needsBase();
    require(current->base == header.base);
    auto original = scan(folder(current->base));
    require(identity(revision, original) == header.base);
    for (auto &path : header.remove) require(original.count(path) > 0);
    result.clear();
    for (auto &[name, entry] : original) {
      bool replaced = false;
      for (auto &dir : header.replace) replaced |= name.compare(0, dir.size() + 1, dir + "/") == 0;
      if (!replaced) result[name] = entry;
    }
    for (auto &path : header.remove) result.erase(path);
    for (auto &[name, entry] : header.entries) result[name] = entry;
  }
  require(identity(revision, result) == header.generation);

  // Build the whole candidate under its final name, so a validator that
  // checks the folder name sees exactly what a session will be given.
  Staging staging{store / "staging" / files::fromUtf8(files::randomName())};
  auto candidate = staging.path / files::fromUtf8(header.generation);
  fs::create_directories(candidate, ec);
  require(!ec);
  // A compact archive lists each member's stored length before the payloads.
  // Files are expanded as they are installed, so a game reads plain data.
  std::vector<char> table(compact ? 4 * header.entries.size() : 0);
  require(table.empty() || bool(in.read(table.data(), std::streamsize(table.size()))));
  std::vector<char> block, body;
  size_t member = 0;
  for (auto &[name, entry] : header.entries) {
    uint64_t stored = compact ? little(table.data() + 4 * member) : entry.bytes;
    member++;
    require(stored > 0 && stored <= entry.bytes);
    bool compressed = stored < entry.bytes;
    require(!compressed || (endsWith(name, ".bin") && stored >= 18));
    uint64_t left = stored;
    auto take = [&](char *to, size_t n) {
      require(n <= left && bool(in.read(to, std::streamsize(n))));
      left -= n;
    };
    if (compressed) {
      char mark[12];
      take(mark, 12);
      require(!memcmp(mark, "SDBLOCK1", 8) && little(mark + 8) == entry.bytes);
    }
    auto target = candidate / files::fromUtf8(name);
    fs::create_directories(target.parent_path(), ec);
    std::ofstream out(target, std::ios::binary | std::ios::trunc);
    require(bool(out));
    Sha256 hash;
    for (uint64_t remaining = entry.bytes; remaining;) {
      size_t limit = compressed ? 4u << 20 : 1u << 20;
      size_t count = remaining < limit ? size_t(remaining) : limit;
      block.resize(count);
      if (compressed) {
        char frame[5];
        take(frame, 5);
        uint32_t size = little(frame + 1);
        require(size > 0 && size <= count);
        body.resize(size);
        take(body.data(), size);
        decodeFrame(uint8_t(frame[0]), body, block);
      } else {
        take(block.data(), count);
      }
      hash.update(block.data(), count);
      out.write(block.data(), std::streamsize(count));
      remaining -= count;
    }
    out.flush();
    require(left == 0 && bool(out) && hash.hex() == entry.sha256);
  }
  require(in.peek() == std::ifstream::traits_type::eof());
  if (header.kind == "overlay") {
    for (auto &[name, entry] : result) {
      if (header.entries.count(name)) continue;
      auto target = candidate / files::fromUtf8(name);
      fs::create_directories(target.parent_path(), ec);
      fs::copy_file(folder(current->base) / files::fromUtf8(name), target, ec);
      require(!ec);
    }
  }
  try {
    if (check) check(candidate);
  } catch (const std::exception &) {
    throw ImportError::invalidPack();
  }

  auto destination = folder(header.generation);
  fs::create_directories(destination.parent_path(), ec);
  if (!fs::exists(destination, ec)) {
    fs::rename(candidate, destination, ec);
    require(!ec);
  }
  State next;
  next.generation = header.generation;
  next.base = header.kind == "base" ? header.generation : header.base;
  next.overlay = header.kind == "overlay";
  publish(next);
  return next;
}

void PackStore::setDisabled(bool disabled) {
  auto current = state();
  if (!current) return;
  current->disabled = disabled;
  publish(*current);
}

void PackStore::removeOverlay() {
  auto current = state();
  if (!current || !current->overlay) return;
  auto old = current->generation;
  current->generation = current->base;
  current->overlay = false;
  publish(*current);
  std::error_code ec;
  fs::remove_all(folder(old), ec);
}

void PackStore::removeAll() {
  std::error_code ec;
  fs::remove(store / "active.json", ec);
  fs::remove_all(store / "generations", ec);
  fs::remove_all(store / "staging", ec);
}
