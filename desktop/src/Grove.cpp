// Sunseed Grove for the desktop console. A port of ios/Packages/Grove: the
// same generated meshes, the same controller and the same cartridge reader,
// drawn with the OpenGL Meadow renderer.
#include <cmath>
#include <cstdint>
#include <functional>
#include <optional>
#include <stdexcept>
#include <vector>

#include <imgui.h>
#include <nlohmann/json.hpp>

#include "Hash.h"
#include "Meadow.h"
#include "Package.h"

namespace {
using V = Vec3;
using Point = Vec2;
const float pi = 3.14159265358979323846f;

struct Blossom {
  int version = 1, petals = 0xff5ea8, heart = 0xffbb44;
};

struct Model {
  meadow::MeshSlice slice;
  GLuint skin = 0;
};

// Every vertex is generated from geometry, in the same order and with the
// same random sequence as Geometry.swift.
class Builder {
 public:
  Model finish() {
    Model model;
    model.slice.vertices =
        meadow::upload(GL_ARRAY_BUFFER, vertices.data(), vertices.size() * sizeof(meadow::Vertex));
    model.slice.indices =
        meadow::upload(GL_ELEMENT_ARRAY_BUFFER, indices.data(), indices.size() * sizeof(uint32_t));
    model.slice.count = int(indices.size());
    if (!skin.empty())
      model.skin = meadow::upload(GL_ARRAY_BUFFER, skin.data(), skin.size() * sizeof(meadow::Skin));
    vertices.clear();
    indices.clear();
    skin.clear();
    return model;
  }

  void ground() {
    const int width = 128;
    for (int i = 0; i <= width; i++) {
      for (int j = 0; j <= width; j++) {
        float x = float(j - width / 2) * 0.25f;
        float z = float(i - width / 2) * 0.25f;
        float patch = std::sin(z * 1.7f + x * 2) * 0.6f + std::sin(x * 0.84f - z * 1.25f) * 0.3f +
                      random() * 0.25f;
        int color = patch > 0.5f ? 0x9cc957 : patch < -0.3f ? 0x5a9e52 : 0x7cb851;
        uint32_t k = count();
        uint32_t stride = uint32_t(width + 1);
        vertex(V{x, -0.01f, z}, V{0, 1, 0}, color);
        if (i > 0 && j > 0) quad(k - stride - 1, k - 1, k, k - stride);
      }
    }
  }

  void turf() {
    // The extra strips are visible only in a tall window. Maintain the same
    // blade density as the central clearing without filling unseen corners.
    struct Strip {
      int count;
      float width, start, length;
    };
    const Strip patches[] = {{9500, 15, -7, 13}, {1200, 7, -11, 4}, {1600, 7, 6, 5}};
    for (auto &strip : patches) {
      for (int blade = 0; blade < strip.count; blade++) {
        float x = (random() - 0.5f) * strip.width;
        float z = random() * strip.length + strip.start;
        float patch = std::sin(z * 1.7f + x * 2) * 0.6f + std::sin(x * 0.84f - z * 1.25f) * 0.3f;
        int tip = patch > 0.45f ? 0xd9ed77 : patch < -0.35f ? 0x89ce78 : 0xb7dc5b;
        float height = 0.08f + random() * 0.21f;
        for (int leaf = 0; leaf < 4; leaf++) {
          uint32_t k = count();
          float angle = random() * 6.283f;
          V dir{std::cos(angle), 0, std::sin(angle)};
          V side{-dir.z, 0, dir.x};
          V root = V{x, 0, z} + dir * 0.035f;
          float h = height * (0.55f + 0.5f * random());
          V mid = root + dir * (h * 0.28f) + V{0, h * 0.64f, 0};
          V n{-dir.x * 0.55f, 1, -dir.z * 0.55f};
          vertex(root - side * 0.017f, n, 0x408655);
          vertex(root + side * 0.017f, n, 0x408655);
          vertex(mid - side * 0.014f, n, tip, 0.88f, -1, 156);
          vertex(mid + side * 0.014f, n, tip, 0.88f, -1, 156);
          vertex(root + dir * (h * 0.72f) + V{0, h, 0}, n, tip, 1, -1, 255);
          quad(k, k + 1, k + 3, k + 2);
          indices.insert(indices.end(), {k + 2, k + 3, k + 4});
        }
      }
    }
  }

  void flower(V base, float scale, int petals, int heart, int joint = -1) {
    V point = base + V{0, 0.42f * scale, 0};
    oval(base + V{0, 0.2f * scale, 0}, V{0.018f, 0.24f, 0.018f} * scale, 0x379365, 0, 0, 8, joint);
    for (int i = 0; i < 7; i++) {
      float angle = float(i) * 2 * pi / 7;
      V axis{std::cos(angle), 0, std::sin(angle)};
      oval(point + axis * (0.107f * scale), V{0.118f, 0.031f, 0.063f} * scale, petals, -angle,
           0.22f, 8, joint);
    }
    oval(point + V{0, 0.024f * scale, 0}, V{0.086f, 0.051f, 0.086f} * scale, heart, 0, 0, 12, joint);
  }

  void woodland() {
    for (int i = 0; i < 200; i++) {
      float r = random() * 0.36f + 0.09f;
      float x = random() * 15 - 7.5f;
      float z = random() * 18 - 9;
      if (std::fabs(x) < 2.5f && std::fabs(z) < 2.1f) continue;
      oval(V{x, 0, z}, V{r, r * 0.65f, r * 0.78f}, 0x72867c, 0, r - 0.19f, 10, -1,
           [](V n) { return n.y > 0.65f ? 0x7caa5d : 0x72867c; });
      if (i % 4 == 0) {
        V p{x + r * 0.8f, 0.23f, z};
        oval(p, V{0.061f, 0.23f, 0.065f}, 0xffdfa4, 0, 0.12f);
        oval(p + V{0, 0.14f, 0}, V{0.18f, 0.12f, 0.18f}, 0xe95331, 0, 0, 12);
        for (int dot = 0; dot < 4; dot++) {
          float ang = random() * 6.28f;
          oval(p + V{std::cos(ang) * 0.1f, 0.236f, std::sin(ang) * 0.1f},
               V{0.024f, 0.012f, 0.024f}, 0xfff6d4);
        }
      }
    }
    for (int i = 0; i < 206; i++) {
      float x = random() * 11 - 5.5f;
      float z = random() * 16 - 7.5f;
      if (std::fabs(x) < 1.9f && std::fabs(z) < 1.55f && random() < 0.8f) continue;
      float scale = 0.42f + 0.5f * random();
      int petals = random() < 0.50f ? 0xfffaf0 : 0xffad25;
      flower(V{x, 0, z}, scale, petals, 0xff901f);
    }
    // Arcing tree trunks with bark ridges, side shoots and overlapping leaf clusters.
    const V roots[] = {{-2.7f, 0, -3.1f}, {2.65f, 0, -2.8f}, {0.4f, 0, -5.4f}, {-5, 0, -1.3f},
                       {5, 0, -1.7f},     {-3.7f, 0, 4.7f},  {4.4f, 0, 5.2f},  {-2.58f, 0, 10.3f},
                       {2.6f, 0, 10.5f},  {-2.9f, 0, -7.4f}, {2.9f, 0, -7.2f}};
    int j = 0;
    for (V root : roots) {
      oval(root + V{0, 1.35f, 0}, V{0.39f, 2, 0.43f}, 0x835140, 0, 0.08f, 14);
      for (int i = 0; i < 9; i++) {
        float a = float(i) * 6.28f / 9;
        V dir{std::cos(a), 0, std::sin(a)};
        oval(root + dir * 0.43f, V{0.65f, 0.17f, 0.15f}, 0x835140, -a, -0.30f);
        oval(root + dir * 0.36f + V{0, 2, 0}, V{0.87f, 0.13f, 0.14f}, 0x764339, -a, 0.79f);
      }
      const int blossom[3] = {0xffc79c, 0xff8e93, 0xea6877}, leaf[3] = {0xc7e665, 0x8cc74f, 0x4f9951};
      const int *colors = j % 3 == 0 ? blossom : leaf;
      for (int cluster = 0; cluster < 64; cluster++) {
        float a = random() * 6.28f;
        float r = random() * 1.53f;
        float rise = 3.4f - r * 0.47f + random() * 0.26f;
        V c = root + V{std::cos(a) * r, rise, std::sin(a) * r};
        oval(c, V{0.72f, 0.52f, 0.7f}, colors[2], 0, 0, 12);
        for (int leafIndex = 0; leafIndex < 20; leafIndex++) {
          float theta = random() * 6.28f;
          float lift = random() * 0.63f - 0.1f;
          V p = c + V{std::cos(theta) * 0.62f, lift, std::sin(theta) * 0.63f};
          V axis{std::cos(theta), 0, std::sin(theta)};
          uint32_t k = count();
          V side = V{-axis.z, 0, axis.x} * 0.091f;
          V n = axis * 0.7f + V{0, 1, 0};
          int pigment = colors[int(random() * 2.999f)];
          vertex(p - side, n, pigment);
          vertex(p + axis * 0.28f - V{0, 0.11f, 0}, n, pigment);
          vertex(p + side, n, pigment);
          vertex(p - axis * 0.16f + V{0, 0.125f, 0}, n, pigment);
          quad(k, k + 1, k + 2, k + 3);
        }
      }
      j++;
    }
  }

  void bee() {
    const int ink = 0x302034;
    oval(V{0, 0, -0.10f}, V{0.34f, 0.32f, 0.48f}, 0xffbd32, 0, 0, 36, 0,
         [](V n) { return std::cos(n.z * 13 - 1.4f) > 0.34f ? ink : 0xffb32b; });
    oval(V{0, 0.08f, 0.21f}, V{0.36f, 0.32f, 0.29f}, 0xffc535, 0, 0, 28, 0);
    V gem{0, 0.16f, 0.482f};
    for (float side : {-1.0f, 1.0f}) {
      V eye = gem + V{side * 0.152f, -0.01f, -0.014f};
      oval(eye, V{0.067f, 0.11f, 0.056f}, ink, 0, 0, 16, 0);
      oval(eye + V{-0.019f, 0.042f, 0.04f}, V{0.025f, 0.025f, 0.025f}, 0xffffff, 0, 0, 10, 0);
      oval(eye + V{side * 0.066f, -0.11f, -0.033f}, V{0.058f, 0.029f, 0.022f}, 0xf36c46, 0, 0, 8, 0);
      oval(V{side * 0.16f, 0.4f, 0.2f}, V{0.013f, 0.148f, 0.013f}, ink, 0, -side * 0.48f, 8, 0);
      oval(V{side * 0.226f, 0.526f, 0.2f}, V{0.043f, 0.043f, 0.043f}, ink, 0, 0, 8, 0);
      for (int k = 0; k < 2; k++) {
        V point{side * (k == 0 ? 0.46f : 0.40f), 0.27f, k == 0 ? -0.11f : -0.32f};
        int bone = side < 0 ? 1 : 2;
        V size{k == 0 ? 0.32f : 0.26f, 0.041f, k == 0 ? 0.14f : 0.11f};
        float yaw = side * (k == 0 ? 0.18f : 0.50f);
        oval(point, size, 0x5b9ba9, yaw, side * 0.26f, 20, bone);
        oval(point + V{0, 0.012f, 0}, size * 0.94f, 0xd7fbff, yaw, side * 0.26f, 20, bone);
      }
      for (int k = 0; k < 3; k++)
        oval(V{side * 0.17f, -0.235f, float(k) * 0.17f - 0.24f}, V{0.05f, 0.11f, 0.058f}, ink, 0,
             side * 0.36f, 10, 0);
    }
    oval(V{0, 0.092f, 0.495f}, V{0.033f, 0.019f, 0.019f}, ink, 0, 0, 8, 0);
  }

 private:
  uint64_t seed = 0xe261;
  std::vector<meadow::Vertex> vertices;
  std::vector<uint32_t> indices;
  std::vector<meadow::Skin> skin;

  uint32_t count() const { return uint32_t(vertices.size()); }

  float random() {
    seed = seed * 6364136223846793005ull + 1;
    return float(seed >> 40) / 16777216;
  }

  void vertex(V p, V n, int c, float light = 1, int bone = -1, uint8_t wind = 0) {
    auto pigment = [&](int shift) {
      int value = int(float((c >> shift) & 255) * (160.0f / 255) * light);
      return uint8_t(value < 0 ? 0 : value > 255 ? 255 : value);
    };
    V normal = normalize(n) * 126 + V{128, 128, 128};
    vertices.push_back({int16_t(p.x * 768), int16_t(p.y * 768), int16_t(p.z * 768), 0, 0,
                        uint8_t(normal.x), uint8_t(normal.y), uint8_t(normal.z), wind,
                        pigment(16), pigment(8), pigment(0), 0, 0});
    if (bone >= 0) skin.push_back({{uint8_t(bone), 0, 0, 0}, {255, 0, 0, 0}});
  }

  void quad(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
    indices.insert(indices.end(), {a, b, c, c, d, a});
  }

  // Rotate a tapered ellipsoid about Z and Y. The high and low latitudes
  // blend separate pigments for leaves, stamens and the pollinator's fur.
  void oval(V p, V r, int color, float yaw = 0, float bend = 0, int detail = 8, int joint = -1,
            const std::function<int(V)> &pattern = nullptr) {
    auto rotate = [&](V v) { return turnY(turnZ(v, bend), yaw); };
    uint32_t sides = uint32_t(detail);
    for (int i = 0; i <= detail / 2; i++) {
      float pitch = pi * (float(i * 2) / float(detail) - 0.5f);
      for (int j = 0; j < detail; j++) {
        float theta = float(j * 2) * pi / float(detail);
        V n{std::cos(theta) * std::cos(pitch), std::sin(pitch), std::sin(theta) * std::cos(pitch)};
        uint32_t k = count();
        vertex(p + rotate(n * r), rotate(n / r), pattern ? pattern(n) : color, 0.92f + 0.09f * n.y,
               joint);
        if (i > 0) {
          uint32_t next = j == detail - 1 ? k + 1 - sides : k + 1;
          quad(k - sides, k, next, next - sides);
        }
      }
    }
  }
};

struct GroveMeshes {
  Model floor, grass, garden, pollinator, blossom;
  explicit GroveMeshes(const Blossom &flower) {
    Builder build;
    build.ground();
    floor = build.finish();
    build.turf();
    grass = build.finish();
    build.woodland();
    garden = build.finish();
    build.bee();
    pollinator = build.finish();
    build.flower(V{}, 1.8f, flower.petals, flower.heart, 0);
    blossom = build.finish();
  }
  ~GroveMeshes() {
    for (Model *model : {&floor, &grass, &garden, &pollinator, &blossom}) {
      glDeleteBuffers(1, &model->slice.vertices);
      glDeleteBuffers(1, &model->slice.indices);
      glDeleteBuffers(1, &model->skin);
    }
  }
};

// Pixel coordinates relative to the center of the cartridge display.
struct GardenState {
  int beeX = 0, beeY = 0, flowerX = 34, flowerY = 26;
  Point position() const { return {beeX / 24.0f, beeY / 24.0f}; }
  Point target() const { return {flowerX / 24.0f, flowerY / 24.0f}; }

  int keys(const std::optional<Point> &point) const {
    if (!point) return 0;
    float dx = point->x - float(beeX), dy = point->y - float(beeY);
    int h = dx > 0.5f ? 16 : dx < -0.5f ? 32 : 0;
    int v = dy > 0.5f ? 128 : dy < -0.5f ? 64 : 0;
    return h | v;
  }

  // Standalone graphics sample. With a cartridge this is replaced by an
  // actual frame of the independently assembled homebrew game.
  void step(int input) {
    if (input & 16) beeX = beeX + 1 < 44 ? beeX + 1 : 44;
    if (input & 32) beeX = beeX - 1 > -44 ? beeX - 1 : -44;
    if (input & 64) beeY = beeY - 1 > -36 ? beeY - 1 : -36;
    if (input & 128) beeY = beeY + 1 < 36 ? beeY + 1 : 36;
    if (std::abs(beeX - flowerX) <= 8 && std::abs(beeY - flowerY) <= 8) {
      int x = flowerY > 0 ? flowerX : -flowerX;
      flowerY = -flowerY;
      flowerX = x;
    }
  }
};

// The pixel sprites carry five-pixel color accents. Sampling the 91x75
// active area avoids game-specific memory access in the shared modules.
std::optional<GardenState> readGarden(const uint32_t *rgb, int width, int height) {
  if (width != 240 || height != 160 || !rgb) return std::nullopt;
  int bx = 0, by = 0, fx = 0, fy = 0, bees = 0, flowers = 0;
  for (int y = -37; y <= 37; y++) {
    int row = (80 + y) * 240 + 120;
    for (int x = -45; x <= 45; x++) {
      uint32_t point = rgb[row + x];
      if ((point & 0xffff) == 0xffff) {
        bx += x, by += y, bees++;
      } else if ((point & 0xffff) == 0x00ff) {
        fx += x, fy += y, flowers++;
      }
    }
  }
  if (bees != 5 || flowers != 5) return std::nullopt;
  GardenState state;
  state.beeX = bx / 5, state.beeY = by / 5, state.flowerX = fx / 5, state.flowerY = fy / 5;
  return state;
}

Blossom readBlossom(const files::Path &directory) {
  auto file = directory / "flowers.json";
  auto bytes = files::read(file, 1, 1024);
  if (!bytes) throw std::runtime_error("The garden colors are missing.");
  auto stamp = sha256Hex(bytes->data(), bytes->size());
  Blossom flower;
  try {
    auto obj = nlohmann::json::parse(bytes->begin(), bytes->end());
    flower.version = obj.at("version").get<int>();
    flower.petals = obj.at("petals").get<int>();
    flower.heart = obj.at("heart").get<int>();
  } catch (const nlohmann::json::exception &) {
    throw std::runtime_error("The garden colors are damaged.");
  }
  if (files::utf8(directory.filename()) != stamp || flower.version != meadow::version ||
      flower.petals < 0 || flower.petals > 0xffffff || flower.heart < 0 || flower.heart > 0xffffff)
    throw std::runtime_error("The garden colors are damaged.");
  return flower;
}

// The same controller is used with a real cartridge and, on iOS, by the
// ROM-free demo scene.
class GroveController : public GameController {
 public:
  GroveController(std::unique_ptr<Session> cartridge, const Blossom &flower,
                  std::function<void()> shelf)
      : session(std::move(cartridge)), models(flower), shadows(1536), openShelf(std::move(shelf)) {}

  std::string notice() const override { return session ? session->warning() : std::string(); }

  void frame(const FrameInfo &info) override {
    auto &io = ImGui::GetIO();
    float viewWidth = info.viewWidth > 1 ? info.viewWidth : 1;
    float viewHeight = info.viewHeight > 1 ? info.viewHeight : 1;
    float width = std::fmax(5.8f, 5.7f * viewWidth / viewHeight);

    // A click or drag on the picture asks for a destination. The pad steers directly.
    Point offset{io.MousePos.x - info.viewX - viewWidth / 2,
                 io.MousePos.y - info.viewY - viewHeight / 2};
    bool onPicture = std::fabs(offset.x) <= viewWidth / 2 && std::fabs(offset.y) <= viewHeight / 2;
    if (io.MouseDown[0] && !io.WantCaptureMouse && onPicture)
      destination = offset * Point{1, 1.5186f} * (width / viewWidth) * 24;
    int pad = info.keys & 0xf0;
    if (pad) destination.reset();

    if (!info.paused) {
      elapsed += info.elapsed < 0.1 ? info.elapsed : 0.1;
      int count = pacer.ticks(info.elapsed, session ? session->rate() : 59.7275, info.speed);
      for (int i = 0; i < count; i++) tick(pad ? pad : state.keys(destination));
    }
    draw(info, width);
    overlay(info);
  }

  void suspend() override {
    if (session) session->save();
  }

  void endSession() override {
    if (session) session->close();
    session.reset();
  }

 private:
  std::unique_ptr<Session> session;
  GroveMeshes models;
  meadow::Renderer renderer;
  meadow::ShadowMap shadows;
  meadow::Canvas canvas;
  std::function<void()> openShelf;
  Pacer pacer;
  GardenState state;
  std::optional<Point> destination;
  double elapsed = 0;
  Point trail;
  float yaw = 0.55f, pulse = 0;
  bool inspecting = false;
  int visits = 0;

  void tick(int keys) {
    GardenState previous = state;
    if (session) {
      session->step(keys);
      if (auto sample = readGarden(session->display(), session->width(), session->height()))
        state = *sample;
    } else {
      state.step(keys);
    }
    if (state.flowerX != previous.flowerX || state.flowerY != previous.flowerY) {
      visits++;
      pulse = 1;
    }
    pulse = std::fmax(0.0f, pulse - 0.025f);
    Point delta = state.position() - previous.position();
    float heading = delta == Point{} ? 0.55f + 0.28f * std::sin(float(elapsed) * 2)
                                     : std::atan2(delta.x, delta.y);
    yaw += std::atan2(std::sin(heading - yaw), std::cos(heading - yaw)) * 0.15f;
    trail = trail + (state.position() - trail) * 0.12f;
  }

  void draw(const FrameInfo &info, float width) {
    float time = float(elapsed);
    int viewWidth = int(info.viewWidth) > 1 ? int(info.viewWidth) : 1;
    int viewHeight = int(info.viewHeight) > 1 ? int(info.viewHeight) : 1;
    float aspect = float(viewWidth) / float(viewHeight);
    V eye{0, 7.65f, 8};
    meadow::Frame frame{};
    frame.eye = {eye.x, eye.y, eye.z, 1};
    frame.clip = projection(eye, V{0, 0.65f, 0}, width, aspect);
    frame.light = projection(V{7, 14, 5}, V{}, 15, 1);
    Point bee = state.position(), target = state.target();
    float lift = 0.74f + 0.085f * std::sin(time * 5) + 0.22f * pulse;
    frame.player = {bee.x, bee.y, time, aspect};
    frame.contacts[0] = {bee.x, bee.y, 4.2f, 0.48f - 0.17f * pulse};
    frame.contacts[1] = {target.x, target.y, 6.5f, 0.36f};
    frame.direction.w = -2;
    frame.tracks[0] = {bee.x, bee.y, 0.91f, 0.73f};
    frame.tracks[1] = {trail.x, trail.y, 0.46f, 0.68f};
    frame.fronts[0] = {bee.x, bee.y, (1 - pulse) * 2, pulse};
    float wing = 0.34f + std::sin(time * 34) * 0.75f;
    Mat4 roll = hinge(V{}, 0.058f * std::sin(time * 4));
    std::vector<Mat4> bones = {roll, roll * hinge(V{-0.17f, 0.20f, 0}, -wing),
                               roll * hinge(V{0.17f, 0.20f, 0}, wing)};
    std::vector<Mat4> sway = {hinge(V{}, std::sin(time * 2.5f) * 0.10f)};

    auto encode = [&](bool shadow) {
      renderer.begin(shadow ? meadow::Pass::shadow
                            : inspecting ? meadow::Pass::normals : meadow::Pass::surface,
                     frame, shadows);
      auto one = [&](const Model &model, uint32_t kind, Point at = {}, float heading = 0,
                     float rise = 0, const std::vector<Mat4> *joints = nullptr) {
        meadow::Draw item;
        item.flags[0] = kind;
        item.flags[2] = joints ? 1 : 0;
        item.flags[3] = shadow ? 1 : 0;
        item.pose = {at.x, at.y, heading, 0};
        item.motion.x = rise;
        if (kind == 6) item.action.z = 1;
        bool skinned = model.skin && joints;
        if (skinned) {
          renderer.bindSkin(model.skin, 0, *joints);
          item.action.w = 1;
        }
        renderer.draw(item, model.slice, skinned);
      };
      one(models.pollinator, 8, bee, yaw, lift, &bones);
      one(models.blossom, 8, target, 0, 0, &sway);
      one(models.garden, 1);
      if (!shadow) {
        one(models.floor, 1);
        one(models.grass, 6);
      }
      renderer.end();
    };
    encode(true);
    canvas.begin(viewWidth, viewHeight);
    encode(false);
    canvas.present(int(info.viewX), info.height - int(info.viewY) - viewHeight);
    glViewport(0, 0, info.width, info.height);
  }

  void overlay(const FrameInfo &info) {
    const float unit = info.scale;
    const ImGuiWindowFlags chrome =
        ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_AlwaysAutoResize |
        ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoFocusOnAppearing |
        ImGuiWindowFlags_NoNav | ImGuiWindowFlags_NoMove;
    ImGui::PushStyleColor(ImGuiCol_WindowBg, ImVec4(0.05f, 0.18f, 0.19f, 0.68f));
    ImGui::PushStyleColor(ImGuiCol_Button, ImVec4(0, 0, 0, 0));
    ImGui::PushStyleColor(ImGuiCol_ButtonHovered, ImVec4(1, 1, 1, 0.14f));
    ImGui::PushStyleColor(ImGuiCol_ButtonActive, ImVec4(1, 1, 1, 0.24f));
    ImGui::PushStyleVar(ImGuiStyleVar_WindowRounding, 18 * unit);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowBorderSize, 0);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(8 * unit, 6 * unit));

    const ImVec2 corner(info.viewX, info.viewY), view(info.viewWidth, info.viewHeight);
    ImGui::SetNextWindowPos(ImVec2(corner.x + 16 * unit, corner.y + 12 * unit));
    if (ImGui::Begin("##grove-library", nullptr, chrome)) {
      if (ImGui::Button("Library") && openShelf) openShelf();
    }
    ImGui::End();

    ImGui::SetNextWindowPos(ImVec2(corner.x + view.x - 16 * unit, corner.y + 12 * unit), 0,
                            ImVec2(1, 0));
    if (ImGui::Begin("##grove-mode", nullptr, chrome)) {
      if (ImGui::Button(inspecting ? "Sunlight" : "Normals")) inspecting = !inspecting;
      if (ImGui::IsItemHovered())
        ImGui::SetTooltip(inspecting ? "Restore the lit scene" : "Inspect the surface normals");
    }
    ImGui::End();

    ImGui::SetNextWindowPos(ImVec2(corner.x + view.x / 2, corner.y + view.y - 14 * unit), 0,
                            ImVec2(0.5f, 1));
    if (ImGui::Begin("##grove-counter", nullptr, chrome | ImGuiWindowFlags_NoInputs)) {
      if (visits)
        ImGui::Text("  Pollinated  \xc2\xb7  %d  ", visits);
      else
        ImGui::TextUnformatted("  Guide the bee to the flower  ");
    }
    ImGui::End();
    ImGui::PopStyleVar(3);
    ImGui::PopStyleColor(4);
  }
};
}  // namespace

GamePackage grovePackage() {
  GamePackage package;
  package.revision = "a3a4f2622911c92a6205336ffcbb578005060fe7";
  package.label = "Sunseed Grove";
  package.style = meadow::identifier;
  package.validate = [](const files::Path &directory) { readBlossom(directory); };
  package.makeController = [revision = package.revision](
                               const Library &library, const Cartridge &game,
                               const files::Path &content, std::function<void()> openShelf)
      -> std::unique_ptr<GameController> {
    auto appearance = readBlossom(content);
    if (game.id != revision) throw std::runtime_error("This cartridge is not Sunseed.");
    return std::make_unique<GroveController>(library.open(game), appearance, std::move(openShelf));
  };
  return package;
}
