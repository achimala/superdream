#pragma once
#include <cstdint>
#include <vector>

#include "Gl.h"

#include "Math.h"

// OpenGL port of ios/Rendering/MetalCore and the Meadow style's base material
// set. Uniform blocks keep the Metal layouts byte for byte, so a title's frame
// and draw code ports across without reordering fields.
namespace meadow {

constexpr const char *identifier = "Meadow";
constexpr int version = 1;

struct Frame {
  Mat4 clip, light;
  Vec4 player;  // x, z, time, aspect
  Vec4 eye;
  Vec4 contacts[4];
  Vec4 source, impulse, tint;
  Vec4 tracks[8], fronts[3], direction;
};
static_assert(sizeof(Frame) == 464, "Meadow frame layout mismatch");

struct Draw {
  Vec4 pose;  // x, z, yaw, pose blend
  uint32_t flags[4] = {0, 0, 0, 0};  // material, textured, actor, shadow pass
  Vec4 motion{0, 1, 0, 0};
  Vec4 action;
  Vec4 expression;
};
static_assert(sizeof(Draw) == 80, "Draw format mismatch");

// 20-byte vertex shared with every Meadow mesh. Positions are in 1/768 world
// units, texture coordinates in 1/1024 UVs and colors are square-root encoded.
#pragma pack(push, 1)
struct Vertex {
  int16_t x, y, z;
  int16_t u, v;
  uint8_t nx, ny, nz, wind;
  uint8_t r, g, b, tag;
  uint16_t floor;
};
struct Skin {
  uint8_t joints[4], weights[4];
};
#pragma pack(pop)
static_assert(sizeof(Vertex) == 20 && sizeof(Skin) == 8, "Mesh format mismatch");

// One indexed range with two vertex streams for interpolation. Offsets are
// in bytes, as in MeshSlice.swift.
struct MeshSlice {
  GLuint vertices = 0, indices = 0;
  int offset = 0, nextOffset = 0, indexOffset = 0, count = 0;
};

enum class Pass { surface, normals, shadow };

class ShadowMap {
 public:
  explicit ShadowMap(int size);
  ~ShadowMap();
  ShadowMap(const ShadowMap &) = delete;
  GLuint texture = 0, target = 0;
  int size;
};

// Multisampled sRGB target the size of the window. Scenes are lit in linear
// light, exactly as on the bgra8Unorm_srgb drawable.
class Canvas {
 public:
  ~Canvas();
  void begin(int width, int height);
  // Resolve into the window's framebuffer, at this corner counted from the
  // bottom left as OpenGL does.
  void present(int x = 0, int y = 0);
 private:
  GLuint target = 0, color = 0, depth = 0;
  int w = 0, h = 0;
};

class Renderer {
 public:
  Renderer();
  ~Renderer();
  Renderer(const Renderer &) = delete;

  // Shadow passes draw into the map. Other passes draw into the bound target.
  void begin(Pass pass, const Frame &frame, const ShadowMap &shadows);
  void bindSkin(GLuint buffer, int offset, const std::vector<Mat4> &joints);
  void draw(const Draw &draw, const MeshSlice &mesh, bool skinned);
  void end();

 private:
  GLuint programs[3] = {0, 0, 0};
  GLuint layout = 0, frameBlock = 0, drawBlock = 0, paletteBlock = 0, white = 0;
};

GLuint upload(GLenum target, const void *data, size_t size);
}  // namespace meadow
