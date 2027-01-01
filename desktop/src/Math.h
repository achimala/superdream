#pragma once
#include <cmath>

// Just enough of simd for the shared renderer. Matrices are column-major and
// laid out exactly like simd_float4x4, so uniform blocks match the iOS ones.
struct Vec2 {
  float x = 0, y = 0;
};
inline Vec2 operator+(Vec2 a, Vec2 b) { return {a.x + b.x, a.y + b.y}; }
inline Vec2 operator-(Vec2 a, Vec2 b) { return {a.x - b.x, a.y - b.y}; }
inline Vec2 operator*(Vec2 a, Vec2 b) { return {a.x * b.x, a.y * b.y}; }
inline Vec2 operator*(Vec2 a, float s) { return {a.x * s, a.y * s}; }
inline bool operator==(Vec2 a, Vec2 b) { return a.x == b.x && a.y == b.y; }

struct Vec3 {
  float x = 0, y = 0, z = 0;
};
inline Vec3 operator+(Vec3 a, Vec3 b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline Vec3 operator-(Vec3 a, Vec3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline Vec3 operator-(Vec3 a) { return {-a.x, -a.y, -a.z}; }
inline Vec3 operator*(Vec3 a, Vec3 b) { return {a.x * b.x, a.y * b.y, a.z * b.z}; }
inline Vec3 operator/(Vec3 a, Vec3 b) { return {a.x / b.x, a.y / b.y, a.z / b.z}; }
inline Vec3 operator*(Vec3 a, float s) { return {a.x * s, a.y * s, a.z * s}; }
inline float dot(Vec3 a, Vec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec3 cross(Vec3 a, Vec3 b) {
  return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x};
}
inline Vec3 normalize(Vec3 a) { return a * (1 / std::sqrt(dot(a, a))); }

struct Vec4 {
  float x = 0, y = 0, z = 0, w = 0;
};

struct Mat4 {
  float m[16] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1};  // m[column * 4 + row]
  float &at(int row, int column) { return m[column * 4 + row]; }
  float at(int row, int column) const { return m[column * 4 + row]; }
};

inline Mat4 operator*(const Mat4 &a, const Mat4 &b) {
  Mat4 out;
  for (int c = 0; c < 4; c++)
    for (int r = 0; r < 4; r++) {
      float sum = 0;
      for (int k = 0; k < 4; k++) sum += a.at(r, k) * b.at(k, c);
      out.at(r, c) = sum;
    }
  return out;
}

// Right-handed rotations, as simd_quatf(angle:axis:) acts on a vector.
inline Vec3 turnY(Vec3 v, float angle) {
  float c = std::cos(angle), s = std::sin(angle);
  return {v.x * c + v.z * s, v.y, -v.x * s + v.z * c};
}
inline Vec3 turnZ(Vec3 v, float angle) {
  float c = std::cos(angle), s = std::sin(angle);
  return {v.x * c - v.y * s, v.x * s + v.y * c, v.z};
}

// Orthographic view of `center` from `eye`, `width` world units across, with
// forty units of depth mapped to 0...1.
inline Mat4 projection(Vec3 eye, Vec3 center, float width, float aspect) {
  Vec3 z = normalize(eye - center);
  Vec3 x = normalize(cross(Vec3{0, 1, 0}, z));
  Vec3 y = cross(z, x);
  Mat4 view;
  const Vec3 rows[3] = {x, y, z};
  for (int r = 0; r < 3; r++) {
    view.at(r, 0) = rows[r].x;
    view.at(r, 1) = rows[r].y;
    view.at(r, 2) = rows[r].z;
    view.at(r, 3) = -dot(rows[r], eye);
  }
  Mat4 ortho;
  ortho.at(0, 0) = 2 / width;
  ortho.at(1, 1) = 2 * aspect / width;
  ortho.at(2, 2) = -1.0f / 40;
  return ortho * view;
}

// Rotation about the Z axis through `center`.
inline Mat4 hinge(Vec3 center, float angle) {
  float c = std::cos(angle), s = std::sin(angle);
  Mat4 out;
  out.at(0, 0) = c;
  out.at(0, 1) = -s;
  out.at(1, 0) = s;
  out.at(1, 1) = c;
  out.at(0, 3) = center.x - (c * center.x - s * center.y);
  out.at(1, 3) = center.y - (s * center.x + c * center.y);
  out.at(2, 3) = 0;
  return out;
}
