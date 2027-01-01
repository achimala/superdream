#include "Files.h"

#include <fstream>
#include <random>

namespace files {
namespace fs = std::filesystem;

Path fromUtf8(const std::string &text) {
  return Path(std::u8string(text.begin(), text.end()));
}

std::string utf8(const Path &path) {
  auto text = path.generic_u8string();
  return std::string(text.begin(), text.end());
}

std::optional<std::vector<uint8_t>> read(const Path &path, uint64_t least, uint64_t most) {
  std::error_code ec;
  auto status = fs::symlink_status(path, ec);
  if (ec || !fs::is_regular_file(status)) return std::nullopt;
  uint64_t size = fs::file_size(path, ec);
  if (ec || size < least || size > most) return std::nullopt;
  std::ifstream in(path, std::ios::binary);
  std::vector<uint8_t> bytes(size);
  if (!in || (size && !in.read(reinterpret_cast<char *>(bytes.data()), std::streamsize(size))))
    return std::nullopt;
  return bytes;
}

std::optional<std::string> readText(const Path &path, uint64_t most) {
  auto bytes = read(path, 0, most);
  if (!bytes) return std::nullopt;
  return std::string(bytes->begin(), bytes->end());
}

bool writeAtomic(const Path &path, const void *data, size_t size) {
  std::error_code ec;
  fs::create_directories(path.parent_path(), ec);
  Path temp = path;
  temp += fromUtf8("." + randomName() + ".part");
  {
    std::ofstream out(temp, std::ios::binary | std::ios::trunc);
    if (!out) return false;
    out.write(static_cast<const char *>(data), std::streamsize(size));
    out.flush();
    if (!out) {
      out.close();
      fs::remove(temp, ec);
      return false;
    }
  }
  fs::rename(temp, path, ec);
  if (ec) {
    fs::remove(temp, ec);
    return false;
  }
  return true;
}

bool writeAtomic(const Path &path, const std::string &text) {
  return writeAtomic(path, text.data(), text.size());
}

std::string randomName() {
  static std::mt19937_64 engine{std::random_device{}()};
  static const char digits[] = "0123456789abcdef";
  uint64_t value = engine();
  std::string out;
  for (int i = 0; i < 16; i++) out += digits[(value >> (4 * i)) & 15];
  return out;
}

bool isHex(const std::string &text, size_t digits) {
  if (text.size() != digits) return false;
  for (char c : text)
    if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
  return true;
}
}  // namespace files
