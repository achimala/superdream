#include "Shell.h"

#include <cmath>

#include <nlohmann/json.hpp>
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_NO_STDIO
#include <stb_image.h>

using json = nlohmann::json;

namespace {
bool box(const json &value, float out[4], float width, float height) {
  if (!value.is_array() || value.size() != 4) return false;
  for (int i = 0; i < 4; i++) out[i] = value[i].get<float>();
  return out[0] >= 0 && out[1] >= 0 && out[2] > 0 && out[3] > 0 && out[0] + out[2] <= width &&
         out[1] + out[3] <= height;
}

const char *padPlate(int keys) {
  bool right = keys & 16, left = keys & 32, up = keys & 64, down = keys & 128;
  if (up) return left ? "pad-upleft" : right ? "pad-upright" : "pad-up";
  if (down) return left ? "pad-downleft" : right ? "pad-downright" : "pad-down";
  return left ? "pad-left" : right ? "pad-right" : nullptr;
}
}  // namespace

Shell::~Shell() {
  for (auto &[name, item] : forms)
    for (auto &[key, texture] : item.photos) glDeleteTextures(1, &texture);
}

bool Shell::load(const files::Path &folder) {
  root = folder;
  forms.clear();
  auto text = files::readText(folder / "deck.json", 64 * 1024);
  if (!text) return false;
  try {
    auto all = json::parse(*text);
    for (const char *name : {"wide", "short", "duo"}) {
      if (!all.contains(name)) continue;
      auto &source = all[name];
      Form item;
      item.width = source.at("width").get<float>();
      item.height = source.at("height").get<float>();
      if (item.width < 200 || item.width > 2048 || item.height < 200 || item.height > 4096) continue;
      if (!box(source.at("screen"), item.screen, item.width, item.height) ||
          !box(source.at("window"), item.window, item.width, item.height))
        continue;
      for (auto &[key, value] : source.at("keys").items()) {
        Key spot;
        spot.x = value.at("at")[0].get<float>();
        spot.y = value.at("at")[1].get<float>();
        spot.w = value.at("touch")[0].get<float>();
        spot.h = value.at("touch")[1].get<float>();
        spot.round = value.at("round").get<bool>();
        item.keys[key] = spot;
      }
      for (auto &[key, value] : source.at("patches").items()) {
        float rect[4];
        if (key.find('/') != std::string::npos || !box(value, rect, item.width, item.height)) continue;
        item.patches[key] = {rect[0], rect[1], rect[2], rect[3], false};
      }
      std::error_code ec;
      if (std::filesystem::exists(folder / name / "rest.png", ec)) forms[name] = std::move(item);
    }
  } catch (const json::exception &) {
    forms.clear();
  }
  return available();
}

GLuint Shell::photo(const std::string &name) {
  auto found = form->photos.find(name);
  if (found != form->photos.end()) return found->second;
  GLuint texture = 0;
  auto file = files::read(root / files::fromUtf8(formName) / files::fromUtf8(name + ".png"), 8,
                          64u << 20);
  int width = 0, height = 0, channels = 0;
  stbi_uc *pixels = file ? stbi_load_from_memory(file->data(), int(file->size()), &width, &height,
                                                 &channels, 4)
                         : nullptr;
  if (pixels && width > 0 && height > 0 && width <= 8192 && height <= 8192) {
    glGenTextures(1, &texture);
    glBindTexture(GL_TEXTURE_2D, texture);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    // The photographs are three times the layout size. Mipmaps keep them
    // clean in a small window.
    glGenerateMipmap(GL_TEXTURE_2D);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, 0);
  }
  stbi_image_free(pixels);
  form->photos[name] = texture;
  return texture;
}

bool Shell::arrange(float width, float height) {
  form = nullptr;
  if (forms.empty() || width < 270 || height < 270 || width < height * 1.1f) return false;
  // The same thresholds DeckPlan uses for a device held sideways.
  float aspect = width / height;
  const char *wanted = aspect > 1.94f ? "wide" : aspect > 1.59f ? "short" : "duo";
  auto found = forms.find(wanted);
  if (found == forms.end()) found = forms.begin();
  formName = found->first;
  form = &found->second;
  if (!photo("rest")) {
    form = nullptr;
    return false;
  }
  scale = std::fmin(width / form->width, height / form->height);
  origin = ImVec2((width - scale * form->width) / 2, (height - scale * form->height) / 2);
  ImVec2 a = place(form->screen[0], form->screen[1]);
  ImVec2 b = place(form->screen[0] + form->screen[2], form->screen[1] + form->screen[3]);
  pictureA = ImVec2(std::round(a.x), std::round(a.y));
  pictureB = ImVec2(std::round(b.x), std::round(b.y));
  return pictureB.x - pictureA.x >= 120 && pictureB.y - pictureA.y >= 80;
}

void Shell::draw(ImDrawList *list, int keys, bool library, bool flip, bool hasFlip) {
  if (!form) return;
  ImVec2 a = origin, b = place(form->width, form->height);
  ImTextureRef rest{ImTextureID(photo("rest"))};
  // Everything but the LCD, so a picture drawn earlier shows through.
  auto strip = [&](float x0, float y0, float x1, float y1) {
    if (x1 <= x0 || y1 <= y0) return;
    ImVec2 uv0((x0 - a.x) / (b.x - a.x), (y0 - a.y) / (b.y - a.y));
    ImVec2 uv1((x1 - a.x) / (b.x - a.x), (y1 - a.y) / (b.y - a.y));
    list->AddImage(rest, ImVec2(x0, y0), ImVec2(x1, y1), uv0, uv1);
  };
  strip(a.x, a.y, b.x, pictureA.y);
  strip(a.x, pictureB.y, b.x, b.y);
  strip(a.x, pictureA.y, pictureA.x, pictureB.y);
  strip(pictureB.x, pictureA.y, b.x, pictureB.y);

  // The lid's edge shades the picture, and the lens lies over its opening.
  if (GLuint shade = photo("shade")) list->AddImage(ImTextureRef{ImTextureID(shade)}, pictureA, pictureB);
  if (GLuint glass = photo("glass"))
    list->AddImage(ImTextureRef{ImTextureID(glass)}, place(form->window[0], form->window[1]),
                   place(form->window[0] + form->window[2], form->window[1] + form->window[3]));

  auto plate = [&](const std::string &name) {
    auto patch = form->patches.find(name);
    if (patch == form->patches.end()) return;
    if (GLuint texture = photo(name))
      list->AddImage(ImTextureRef{ImTextureID(texture)}, place(patch->second.x, patch->second.y),
                     place(patch->second.x + patch->second.w, patch->second.y + patch->second.h));
  };
  // A game without a 3D side has hardware without that key.
  if (!hasFlip) plate("no-flip");
  else if (flip) plate("flip");
  if (library) plate("library");
  const char *const buttons[][2] = {{"a", "1"},    {"b", "2"},     {"select", "4"},
                                    {"start", "8"}, {"r", "256"}, {"l", "512"}};
  for (auto &button : buttons)
    if (keys & atoi(button[1])) plate(button[0]);
  if (const char *pad = padPlate(keys)) plate(pad);
}

Shell::Touch Shell::touch(ImVec2 mouse) const {
  Touch out;
  if (!form) return out;
  float x = (mouse.x - origin.x) / scale, y = (mouse.y - origin.y) / scale;
  auto inside = [&](const char *name) {
    auto key = form->keys.find(name);
    if (key == form->keys.end()) return false;
    float dx = x - key->second.x, dy = y - key->second.y;
    if (key->second.round) return dx * dx + dy * dy <= key->second.w * key->second.w / 4;
    return std::fabs(dx) <= key->second.w / 2 && std::fabs(dy) <= key->second.h / 2;
  };
  if (inside("a")) out.keys |= 1;
  if (inside("b")) out.keys |= 2;
  if (inside("select")) out.keys |= 4;
  if (inside("start")) out.keys |= 8;
  if (inside("r")) out.keys |= 256;
  if (inside("l")) out.keys |= 512;
  out.library = inside("library");
  out.flip = inside("flip");
  auto pad = form->keys.find("pad");
  if (pad != form->keys.end()) {
    // The photographed cross is a little larger than its touch target.
    float dx = x - pad->second.x, dy = y - pad->second.y, reach = pad->second.w * 0.62f;
    float away = std::sqrt(dx * dx + dy * dy);
    if (away <= reach && away >= reach * 0.16f) {
      // Eight directions, each 45 degrees wide.
      int sector = int(std::floor((std::atan2(dy, dx) + 3.14159265f / 8) / (3.14159265f / 4)));
      sector = (sector % 8 + 8) % 8;  // 0 is right, then clockwise on screen
      const int masks[8] = {16, 16 | 128, 128, 32 | 128, 32, 32 | 64, 64, 16 | 64};
      out.keys |= masks[sector];
    }
  }
  return out;
}
