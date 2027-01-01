#pragma once
#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <vector>

// Paths cross the C boundary as UTF-8. mGBA converts them on Windows itself.
namespace files {
using Path = std::filesystem::path;

Path fromUtf8(const std::string &text);
std::string utf8(const Path &path);

// A regular file that is not a link, within the given size range.
std::optional<std::vector<uint8_t>> read(const Path &path, uint64_t least, uint64_t most);
std::optional<std::string> readText(const Path &path, uint64_t most);

// Write beside the destination, then rename over it.
bool writeAtomic(const Path &path, const void *data, size_t size);
bool writeAtomic(const Path &path, const std::string &text);

std::string randomName();
bool isHex(const std::string &text, size_t digits);
}  // namespace files
