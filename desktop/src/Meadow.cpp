#include "Meadow.h"

#include <stdexcept>
#include <string>

namespace meadow {
namespace {

// Ported from ios/Rendering/MetalCore/Mesh.h and ios/Rendering/Meadow/*.metal.
// Differences from Metal are confined to three places: vertex streams arrive
// as attributes instead of pulled buffers, the shadow lookup does not flip V
// because a GL texture's origin is at the bottom, and the outdoor materials
// 41...47 from NatureSurface.metal are not ported yet.
const char *const blocks = R"GLSL(#version 450 core
layout(std140, binding = 0) uniform FrameBlock {
  mat4 clip;
  mat4 sun;
  vec4 player; // x,z,time,aspect
  vec4 eye;
  vec4 contacts[4];
  vec4 source, impulse, tint;
  vec4 tracks[8], fronts[3], direction;
} f;
layout(std140, binding = 1) uniform DrawBlock {
  vec4 pose;   // x,z,yaw,pose blend
  uvec4 flags; // material, textured, actor, shadow pass
  vec4 motion;
  vec4 action;
  vec4 expression;
} d;
)GLSL";

const char *const vertexSource = R"GLSL(
layout(location = 0) in vec3 aPosition;
layout(location = 1) in vec2 aUV;
layout(location = 2) in vec4 aNormal;  // nx,ny,nz,wind
layout(location = 3) in vec4 aColor;   // r,g,b,tree
layout(location = 4) in float aBase;   // blades: height of the raised ground
layout(location = 5) in vec3 bPosition;
layout(location = 6) in vec4 bNormal;
layout(location = 7) in uvec4 aJoints;
layout(location = 8) in vec4 aWeights;
layout(std140, binding = 2) uniform PaletteBlock { mat4 palette[64]; };

out vec3 vWorld;
centroid out vec3 vNormal;
centroid out vec3 vColor;
out vec2 vUV;
out float vTree;

void deform(inout vec3 p, inout vec3 n) {
  vec4 w = aWeights;
  w /= dot(w, vec4(1));
  mat4 m = palette[aJoints.x] * w.x + palette[aJoints.y] * w.y
         + palette[aJoints.z] * w.z + palette[aJoints.w] * w.w;
  p = (m * vec4(p, 1)).xyz;
  n = (m * vec4(n, 0)).xyz;
}

void place(inout vec3 p, inout vec3 n) {
  p *= d.motion.y;
  float co = cos(d.motion.z), si = sin(d.motion.z);
  p.yz = mat2(co, si, -si, co) * p.yz;
  n.yz = mat2(co, si, -si, co) * n.yz;
  p.y += d.motion.x;
  float c = cos(d.pose.z), s = sin(d.pose.z);
  mat2 rotation = mat2(c, -s, s, c);
  p.xz = rotation * p.xz + d.pose.xy;
  p.y += .012;
  n.xz = rotation * n.xz;
}

void bendGrass(inout vec3 p, bool raised) {
  // Short and tall blades share the same rooted bend. Work only
  // within reach of a foot or an actual encounter, never a global gust.
  vec2 push = vec2(0);
  float pressure = 0;
  int nTracks = min(8, int(-f.direction.w));
  for (int i = 0; i < nTracks; i++) {
    vec4 t = f.tracks[i];
    vec2 v = p.xz - t.xy;
    float r2 = dot(v, v);
    if (r2 >= t.w * t.w) continue;
    float dist = sqrt(r2);
    float strength = t.z * (1 - smoothstep(.046, t.w, dist));
    float weight = max(0., strength - pressure);
    push += v * (weight / max(.065, dist));
    pressure = max(pressure, strength);
  }
  vec4 pulse = f.fronts[0];
  if (pulse.w > 0) {
    vec2 v = p.xz - pulse.xy;
    float r = length(v);
    float strip = pulse.w * (1 - smoothstep(.01, .36, abs(r - pulse.z)));
    push += v / max(.06, r) * strip;
    pressure = max(pressure, strip);
  }
  float flex = raised ? aNormal.w / 255 : smoothstep(.004, .13, p.y);
  float base = raised ? aBase * (1. / 768) : 0.;
  p.xz += clamp(push, vec2(-1), vec2(1)) * min(.32, (p.y - base) * .88) * flex;
  p.y = base + (p.y - base) * (1 - .68 * clamp(pressure, 0., 1.) * flex);
}

void gust(inout vec3 p) {
  vec2 push = vec2(0);
  float flatten = 0;
  for (int i = 0; i < 8; i++) {
    vec4 track = f.tracks[i];
    vec2 diff = p.xz - track.xy;
    float r = length(diff);
    float force = track.z * (1 - smoothstep(.04, max(.05, track.w), r));
    push += diff / max(.02, r) * max(0., force - flatten);
    flatten = max(force, flatten);
  }
  if (f.direction.w > 0) {
    for (int i = 0; i < 3; i++) {
      vec2 diff = p.xz - f.fronts[i].xz;
      float x = dot(diff, f.direction.xz);
      vec2 side = diff - x * f.direction.xz;
      float phase = x + .32 * dot(side, side);
      float burst = f.fronts[i].w * exp2(-10 * phase * phase - dot(side, side));
      push += burst * (1.85 * f.direction.xz + side);
      flatten = max(flatten, .78 * burst);
    }
  }
  p.xz += p.y * push;
  p.y *= 1 - .84 * flatten;
}

void kick(inout vec3 p) {
  vec2 outwards = p.xz - f.source.xz;
  float r = length(outwards);
  float t = f.source.w - 1 - 7 * r;
  float jolt = smoothstep(0., 3., t) * exp2(-max(t, 0.) * .18);
  float bend = jolt * (1 - smoothstep(.38, 1.67, r)) * f.impulse.w;
  p.xz += outwards / max(.06, r) * p.y * bend * 1.34;
  p.y *= 1 - .58 * bend;
}

void main() {
  uint kind = d.flags.x;
  vec3 p = aPosition * (1. / 768);
  vec3 n = aNormal.xyz - 128;
  if (d.flags.z != 0u) {
    p = mix(p, bPosition * (1. / 768), d.pose.w);
    n = mix(n, bNormal.xyz - 128, d.pose.w);
    if (d.action.w > 0) deform(p, n);
    place(p, n);
  } else if (kind >= 41u && kind < 48u) {
    // Outdoor surfaces are displaced in NatureSurface.metal. Not ported yet.
  } else if (d.flags.w == 0u) {
    if (kind == 6u && aNormal.w != 0 && f.direction.w < 0
        && all(lessThan(abs(p.xz - f.player.xy), vec2(11))))
      bendGrass(p, d.action.z == 1);
    if (kind == 10u && p.y > .001) gust(p);
    if ((kind == 10u || kind == 1u) && f.source.w > 0 && p.y > .001) kick(p);
  }
  vWorld = p;
  gl_Position = (d.flags.w != 0u ? f.sun : f.clip) * vec4(p, 1);
  if (kind == 41u) gl_Position.z = gl_Position.w * .99999;
  vNormal = normalize(n + vec3(0, .0001, 0));
  vec3 pigment = aColor.rgb / 160.;
  vColor = pigment * pigment;
  vec2 coord = aUV / 1024 + d.expression.xy;
  if (d.action.w > 0) coord += d.action.xy;
  vUV = coord;
  vTree = aColor.a;
}
)GLSL";

const char *const shadowSource = R"GLSL(
void main() {}
)GLSL";

const char *const normalsSource = R"GLSL(
centroid in vec3 vNormal;
out vec4 color;
void main() { color = vec4(normalize(vNormal) * .5 + .5, 1); }
)GLSL";

const char *const shadeSource = R"GLSL(
in vec3 vWorld;
centroid in vec3 vNormal;
centroid in vec3 vColor;
in vec2 vUV;
in float vTree;
layout(binding = 0) uniform sampler2D paint;
layout(binding = 2) uniform sampler2DShadow depth;
out vec4 color;

float saturate(float x) { return clamp(x, 0., 1.); }

// A tent of constant width on the ground, whatever area the map covers.
float softSun(vec2 st, float z) {
  float texel = 1. / float(textureSize(depth, 0).x);
  vec2 span = .5 * vec2(length(vec3(f.sun[0].x, f.sun[1].x, f.sun[2].x)),
                        length(vec3(f.sun[0].y, f.sun[1].y, f.sun[2].y)));
  vec2 o = clamp(span * .017, texel, 2. * texel);
  float s = 4. * texture(depth, vec3(st, z));
  s += 2. * (texture(depth, vec3(st + vec2(o.x, 0), z)) + texture(depth, vec3(st - vec2(o.x, 0), z))
           + texture(depth, vec3(st + vec2(0, o.y), z)) + texture(depth, vec3(st - vec2(0, o.y), z)));
  s += texture(depth, vec3(st + o, z)) + texture(depth, vec3(st - o, z))
     + texture(depth, vec3(st + vec2(o.x, -o.y), z)) + texture(depth, vec3(st + vec2(-o.x, o.y), z));
  return s * (1. / 16.);
}

float sunlight(vec3 p, bool person) {
  // People take the sun test from a point half a unit toward the light, so a nose or cap never shadows its own face.
  vec3 lift = person && f.eye.w <= 1 ? normalize(vec3(1.62, 1, .43)) * .5 : vec3(0, .017, 0);
  vec3 sc = (f.sun * vec4(p + lift, 1)).xyz;
  vec2 st = sc.xy * .5 + .5;
  float sun = softSun(st, sc.z - .00048);
  if (any(lessThan(st, vec2(0))) || any(greaterThan(st, vec2(1)))) sun = 1;
  return sun;
}

float standing(vec2 p) {
  float o = 0.;
  for (int i = 0; i < 4; ++i) {
    vec2 q = p - f.contacts[i].xy;
    o = max(o, f.contacts[i].w * exp(-dot(q, q) * f.contacts[i].z));
  }
  return o;
}

// Integrate an emissive core up to the visible surface on this camera ray.
// Nearby skin, fur and soil also receive a separate normal-dependent light.
vec3 impactLight(vec3 base, vec3 p, vec3 n) {
  float age = f.source.w - 1;
  vec3 delta = f.source.xyz - p;
  vec3 ray = normalize(f.eye.xyz - p);
  float along = dot(delta, ray);
  vec3 lateral = delta - ray * along;
  float d2 = dot(lateral, lateral);
  float radius2 = dot(delta, delta);
  vec3 amber = f.tint.rgb;
  float flash = .86 * exp2(-age * .39) * min(f.impulse.w, 1.25);
  float light = 0.21 + 0.79 * saturate(dot(n, delta * inversesqrt(.0001 + radius2)));
  vec3 bounce = amber * (.21 + base) * light * flash * (1.64 / (.29 + radius2 * 4.7));
  vec3 c = base + bounce;
  // Grazing rays cross a longer section of the expanding pressure shell.
  float u = saturate(age / 13);
  float radius = (.165 + .68 * u * (2 - u)) * f.impulse.w;
  float r = sqrt(d2 + .000001);
  float shell = r - radius;
  float fade = (1 - u) * (1 - u) * smoothstep(-.15, .03, along);
  float facing = dot(lateral / r, f.impulse.xyz);
  float arc = smoothstep(.13, .91, abs(facing));
  float rim = exp2(-abs(shell) * 84) * .83 + exp2(-abs(shell + .033) * 21) * .21;
  c += vec3(1, .87, .49) * fade * rim * arc;
  float glow = flash * smoothstep(-.36, -.025, along);
  c += glow * (amber * (.49 * exp2(-d2 * 12) + 2.21 * exp2(-d2 * 58))
             + vec3(2.6, 2.1, 1.34) * exp2(-d2 * 112));
  return c;
}

void brush(inout vec3 c, out vec3 light, out float fade, vec3 p) {
  // Match the meadow's stepped sunlight and keep a broad pigment
  // variation on soil. Finer waves read as woven cloth.
  float stroke = sin(p.x * 9 + p.z * 5) * cos(p.z * 13 - p.x * 4);
  c *= 1 + .032 * stroke;
  light = vec3(.91, .91, 0);
  fade = 1;
}

vec3 ground(vec3 c, vec3 p, vec3 n, vec3 light, float fade, float sun,
            vec4 gi, float skyLight, uint kind) {
  if (f.eye.w == 1) {
    float speckle = sin(p.x * 2.84 + p.z) * cos(p.z * 3.9) + .37 * sin(p.z * 9.0 + p.x * 7.8);
    c *= .93 + .07 * speckle;
    light.x *= .78 + .22 * smoothstep(-1., .6, speckle);
  }
  vec2 delta = p.xz - f.player.xy;
  delta -= vec2(-1.62, -.43) * clamp(dot(delta, vec2(-1.62, -.43)) / 2.8093, 0., 1.6);
  float foot = f.eye.w > 0 ? 0. : 1. - smoothstep(.009, .056, dot(delta, delta));
  float visibility = mix(light.x, min(light.x, sun), mix(.42, .93, fade)) * (1 - .79 * foot);
  float lit = .83 * smoothstep(.381, .606, visibility) + .17 * visibility;
  // Shade keeps the hue of the ground: skylight from above, plus warm
  // light bounced back off sunlit soil and grass. No lifted blue floor.
  vec3 cool = c * (vec3(.30, .41, .50) + vec3(.12, .045, .01) * light.x) + c * c * vec3(.05, .04, .02);
  vec3 gold = c * vec3(1.113, 1.031, .778) + vec3(.04, .03, .012);
  if (kind == 10u) {
    lit = sun;
    cool = c * vec3(.19, .45, .69) * skyLight + vec3(.005, .017, .039) + gi.g * c * vec3(.12, .12, .03);
    gold = c * vec3(1.39, 1.14, .69) * (.78 + .31 * saturate(n.y)) + cool * .27;
  }
  c = mix(cool * (.675 + .36 * light.y), gold, lit);
  float occlusion = standing(p.xz);
  c *= 1 - occlusion * vec3(1, .92, .73);
  return c;
}

vec3 actorLight(vec3 c, vec3 p, vec3 n, float sun, vec4 gi, float skyLight) {
  // Soft diffuse wrap preserves the face in canopy shadow. The lower hemisphere
  // picks up the meadow, while the silhouette catches the warm key light.
  vec3 V = normalize(f.eye.xyz - p);
  vec3 L = normalize(f.eye.w > 1 ? vec3(9, 19, -10) : vec3(1.62, 1, .43));
  float NdotL = dot(n, L);
  float wrap = smoothstep(-.52, .78, NdotL);
  float sky = n.y * .5 + .5;
  vec3 ambient = mix(vec3(.22, .24, .23), vec3(.50, .65, .94) * skyLight, sky);
  ambient += gi.g * vec3(.39, .46, .13) * (1 - sky);
  float direct = sun * (.12 + .88 * wrap);
  vec3 key = vec3(1.38, 1.10, .68) * direct;
  vec3 diffuse = c * (ambient + key);
  if (d.action.w > 0) diffuse *= .81 + .22 * smoothstep(-.15, .29, NdotL);
  float edge = pow(saturate(1 - dot(n, V)), 3.);
  float rim = edge * smoothstep(-.31, .74, NdotL) * (.46 + .54 * sun);
  float sheen = pow(saturate(dot(n, normalize(V + L))), 22.) * sun;
  float localY = max(0., (p.y - d.motion.x) / max(.001, d.motion.y));
  float low = 1 - smoothstep(.01, .38, localY);
  return diffuse * (1 - .34 * low) + vec3(.035, .058, .017) * low
       + vec3(.44, .33, .15) * rim + vec3(.09, .074, .049) * sheen;
}

vec3 litSurface(vec3 c, vec3 p, vec3 n, float sun, vec4 gi, float skyLight,
                vec3 unshaded, uint kind) {
  float l = dot(n, f.eye.w > 1 ? normalize(vec3(9, 19, -10)) : normalize(vec3(1.62, 1, .43)));
  float lit = smoothstep(.04, .16, l * sun);
  float top = smoothstep(.56, .99, l);
  float rim = smoothstep(.64, .81, 1 - abs(dot(n, normalize(f.eye.xyz - p))));
  vec3 fill = c * vec3(.50, .55, .68) + vec3(.006, .008, .016);
  vec3 bright = c * mix(vec3(1.17, .95, .75), vec3(1.56, 1.28, .98), top);
  vec3 shaded = mix(fill, bright, lit);
  if (kind == 2u || kind == 5u) shaded = mix(shaded, c, .39);
  else shaded += rim * lit * vec3(.25, .145, .074);
  c = shaded;
  if (f.eye.w > 1) {
    vec3 ambient = vec3(.37, .46, .66) * skyLight * (.73 + .27 * n.y);
    ambient += vec3(.24, .32, .09) * gi.g * (.5 - .5 * n.y);
    vec3 key = vec3(1.56, 1.24, .83) * sun * smoothstep(-.35, .75, l);
    c = unshaded * (ambient + key) + vec3(.013, .017, .027);
    c += vec3(.29, .21, .11) * rim * sun * saturate(l + .41);
  }
  return c;
}

vec3 pressureWave(vec3 c, vec3 p) {
  for (int i = 0; i < 3; i++) {
    vec3 delta = p - f.fronts[i].xyz;
    float axial = dot(delta, f.direction.xyz);
    float lateral = max(0., dot(delta, delta) - axial * axial);
    float band = axial + .32 * lateral;
    float energy = f.fronts[i].w * exp2(-16 * band * band - 1.7 * lateral);
    c += energy * (f.tint.w > 0 ? f.tint.rgb : vec3(.12, .42, .64));
  }
  return c;
}

// Air over open land, measured along the ground from the hero.
vec3 farAir(vec3 c, vec3 p) {
  vec2 from = f.eye.w >= 1 ? f.eye.xz : f.player.xy;
  float away = distance(p.xz, from);
  float wash = .20 * smoothstep(24., 46., away) + .32 * smoothstep(52., 120., away);
  return mix(c, vec3(.40, .66, .95), wash);
}

vec3 grade(vec3 c) {
  return min(c, .68) + .32 * (1 - exp(-max(c - .68, 0.) / .32));
}

void main() {
  uint kind = d.flags.x;
  vec3 p = vWorld, n = normalize(vNormal);
  bool actor = kind == 8u;
  vec3 pigment = vColor;
  if (d.flags.y != 0u) pigment *= texture(paint, vUV).rgb;
  vec3 c = pigment;
  float sun = sunlight(p, false);
  const vec4 gi = vec4(1, 0, 1, 0);
  const float skyLight = 1.36;
  if (kind == 1u || kind == 6u || kind == 7u || kind == 10u) {
    vec3 light;
    float fade;
    brush(c, light, fade, p);
    c = ground(c, p, n, light, fade, sun, gi, skyLight, kind);
  } else if (actor) {
    c = actorLight(c, p, n, sun, gi, skyLight);
  } else {
    c = litSurface(c, p, n, sun, gi, skyLight, pigment, kind);
  }
  if (f.direction.w > 0 && (kind == 10u || actor)) c = pressureWave(c, p);
  if (f.source.w > 0 && f.source.w < 15) c = impactLight(c, p, n);
  if (kind < 41u) c = farAir(c, p);
  color = vec4(grade(c), actor ? 1. : 0.);
}
)GLSL";

GLuint compile(GLenum stage, const char *body) {
  GLuint shader = glCreateShader(stage);
  const char *parts[2] = {blocks, body};
  glShaderSource(shader, 2, parts, nullptr);
  glCompileShader(shader);
  GLint ok = 0;
  glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
  if (!ok) {
    char log[4096];
    glGetShaderInfoLog(shader, sizeof log, nullptr, log);
    throw std::runtime_error(std::string("Meadow shader failed to compile.\n") + log);
  }
  return shader;
}

GLuint link(const char *vertex, const char *fragment) {
  GLuint program = glCreateProgram();
  GLuint a = compile(GL_VERTEX_SHADER, vertex), b = compile(GL_FRAGMENT_SHADER, fragment);
  glAttachShader(program, a);
  glAttachShader(program, b);
  glLinkProgram(program);
  glDeleteShader(a);
  glDeleteShader(b);
  GLint ok = 0;
  glGetProgramiv(program, GL_LINK_STATUS, &ok);
  if (!ok) {
    char log[4096];
    glGetProgramInfoLog(program, sizeof log, nullptr, log);
    throw std::runtime_error(std::string("Meadow pipeline failed to link.\n") + log);
  }
  return program;
}
}  // namespace

GLuint upload(GLenum target, const void *data, size_t size) {
  GLuint buffer = 0;
  glGenBuffers(1, &buffer);
  glBindBuffer(target, buffer);
  glBufferData(target, GLsizeiptr(size), data, GL_STATIC_DRAW);
  glBindBuffer(target, 0);
  return buffer;
}

ShadowMap::ShadowMap(int side) : size(side) {
  glGenTextures(1, &texture);
  glBindTexture(GL_TEXTURE_2D, texture);
  glTexStorage2D(GL_TEXTURE_2D, 1, GL_DEPTH_COMPONENT32F, size, size);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_REF_TO_TEXTURE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL);
  glGenFramebuffers(1, &target);
  glBindFramebuffer(GL_FRAMEBUFFER, target);
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, texture, 0);
  glDrawBuffer(GL_NONE);
  glReadBuffer(GL_NONE);
  bool complete = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
  glBindFramebuffer(GL_FRAMEBUFFER, 0);
  glBindTexture(GL_TEXTURE_2D, 0);
  if (!complete) throw std::runtime_error("The shadow map could not be created.");
}

ShadowMap::~ShadowMap() {
  glDeleteFramebuffers(1, &target);
  glDeleteTextures(1, &texture);
}

Canvas::~Canvas() {
  glDeleteFramebuffers(1, &target);
  glDeleteRenderbuffers(1, &color);
  glDeleteRenderbuffers(1, &depth);
}

void Canvas::begin(int width, int height) {
  if (width != w || height != h || !target) {
    glDeleteFramebuffers(1, &target);
    glDeleteRenderbuffers(1, &color);
    glDeleteRenderbuffers(1, &depth);
    w = width;
    h = height;
    GLint most = 1;
    glGetIntegerv(GL_MAX_SAMPLES, &most);
    int samples = most >= 4 ? 4 : 1;
    glGenRenderbuffers(1, &color);
    glBindRenderbuffer(GL_RENDERBUFFER, color);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_SRGB8_ALPHA8, w, h);
    glGenRenderbuffers(1, &depth);
    glBindRenderbuffer(GL_RENDERBUFFER, depth);
    glRenderbufferStorageMultisample(GL_RENDERBUFFER, samples, GL_DEPTH_COMPONENT32F, w, h);
    glBindRenderbuffer(GL_RENDERBUFFER, 0);
    glGenFramebuffers(1, &target);
    glBindFramebuffer(GL_FRAMEBUFFER, target);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, color);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, depth);
  }
  glBindFramebuffer(GL_FRAMEBUFFER, target);
  glViewport(0, 0, w, h);
  glEnable(GL_FRAMEBUFFER_SRGB);
  glDisable(GL_SCISSOR_TEST);
  glDepthMask(GL_TRUE);
  glClearColor(0, 0, 0, 1);
  glClearDepth(1);
  glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
}

void Canvas::present(int x, int y) {
  // Copy the encoded values as they are. The window is an ordinary 8-bit
  // surface, so no second transfer curve is applied.
  glDisable(GL_FRAMEBUFFER_SRGB);
  glBindFramebuffer(GL_READ_FRAMEBUFFER, target);
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);
  glBlitFramebuffer(0, 0, w, h, x, y, x + w, y + h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
  glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

Renderer::Renderer() {
  programs[int(Pass::surface)] = link(vertexSource, shadeSource);
  programs[int(Pass::normals)] = link(vertexSource, normalsSource);
  programs[int(Pass::shadow)] = link(vertexSource, shadowSource);

  glGenVertexArrays(1, &layout);
  glBindVertexArray(layout);
  // Binding 0 is the current frame, 1 the next frame, 2 the skin stream.
  auto real = [](GLuint index, int size, GLenum type, GLuint offset, GLuint binding) {
    glEnableVertexAttribArray(index);
    glVertexAttribFormat(index, size, type, GL_FALSE, offset);
    glVertexAttribBinding(index, binding);
  };
  real(0, 3, GL_SHORT, 0, 0);
  real(1, 2, GL_SHORT, 6, 0);
  real(2, 4, GL_UNSIGNED_BYTE, 10, 0);
  real(3, 4, GL_UNSIGNED_BYTE, 14, 0);
  real(4, 1, GL_UNSIGNED_SHORT, 18, 0);
  real(5, 3, GL_SHORT, 0, 1);
  real(6, 4, GL_UNSIGNED_BYTE, 10, 1);
  glVertexAttribIFormat(7, 4, GL_UNSIGNED_BYTE, 0);
  glVertexAttribBinding(7, 2);
  glVertexAttribFormat(8, 4, GL_UNSIGNED_BYTE, GL_FALSE, 4);
  glVertexAttribBinding(8, 2);
  glBindVertexArray(0);

  auto block = [](GLuint &buffer, size_t size) {
    glGenBuffers(1, &buffer);
    glBindBuffer(GL_UNIFORM_BUFFER, buffer);
    glBufferData(GL_UNIFORM_BUFFER, GLsizeiptr(size), nullptr, GL_DYNAMIC_DRAW);
  };
  block(frameBlock, sizeof(Frame));
  block(drawBlock, sizeof(Draw));
  block(paletteBlock, 64 * sizeof(Mat4));
  glBindBuffer(GL_UNIFORM_BUFFER, 0);

  const uint32_t pixel = 0xffffffff;
  glGenTextures(1, &white);
  glBindTexture(GL_TEXTURE_2D, white);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, &pixel);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  glBindTexture(GL_TEXTURE_2D, 0);
}

Renderer::~Renderer() {
  for (GLuint program : programs) glDeleteProgram(program);
  glDeleteVertexArrays(1, &layout);
  glDeleteBuffers(1, &frameBlock);
  glDeleteBuffers(1, &drawBlock);
  glDeleteBuffers(1, &paletteBlock);
  glDeleteTextures(1, &white);
}

void Renderer::begin(Pass pass, const Frame &frame, const ShadowMap &shadows) {
  bool casting = pass == Pass::shadow;
  if (casting) {
    glBindFramebuffer(GL_FRAMEBUFFER, shadows.target);
    glViewport(0, 0, shadows.size, shadows.size);
    glDepthMask(GL_TRUE);
    glClearDepth(1);
    glClear(GL_DEPTH_BUFFER_BIT);
    glEnable(GL_POLYGON_OFFSET_FILL);
    glPolygonOffset(1.4f, 1.0f);
  } else {
    glDisable(GL_POLYGON_OFFSET_FILL);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, white);
    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_2D, shadows.texture);
    glActiveTexture(GL_TEXTURE0);
  }
  glEnable(GL_DEPTH_TEST);
  glDepthFunc(GL_LESS);
  glDepthMask(GL_TRUE);
  glDisable(GL_CULL_FACE);
  glDisable(GL_BLEND);
  // Metal's depth range, so the shared projection matrices need no change.
  glClipControl(GL_LOWER_LEFT, GL_ZERO_TO_ONE);
  glUseProgram(programs[int(pass)]);
  glBindVertexArray(layout);
  glBindBuffer(GL_UNIFORM_BUFFER, frameBlock);
  glBufferSubData(GL_UNIFORM_BUFFER, 0, sizeof(Frame), &frame);
  glBindBufferBase(GL_UNIFORM_BUFFER, 0, frameBlock);
  glBindBufferBase(GL_UNIFORM_BUFFER, 1, drawBlock);
  glBindBufferBase(GL_UNIFORM_BUFFER, 2, paletteBlock);
}

void Renderer::bindSkin(GLuint buffer, int offset, const std::vector<Mat4> &joints) {
  if (joints.empty() || joints.size() > 64) throw std::invalid_argument("1...64 joints");
  glBindVertexBuffer(2, buffer, offset, sizeof(Skin));
  glBindBuffer(GL_UNIFORM_BUFFER, paletteBlock);
  glBufferSubData(GL_UNIFORM_BUFFER, 0, GLsizeiptr(joints.size() * sizeof(Mat4)), joints.data());
}

void Renderer::draw(const Draw &draw, const MeshSlice &mesh, bool skinned) {
  glBindBuffer(GL_UNIFORM_BUFFER, drawBlock);
  glBufferSubData(GL_UNIFORM_BUFFER, 0, sizeof(Draw), &draw);
  glBindVertexBuffer(0, mesh.vertices, mesh.offset, sizeof(Vertex));
  glBindVertexBuffer(1, mesh.vertices, mesh.nextOffset, sizeof(Vertex));
  if (skinned) {
    glEnableVertexAttribArray(7);
    glEnableVertexAttribArray(8);
  } else {
    glDisableVertexAttribArray(7);
    glDisableVertexAttribArray(8);
  }
  glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mesh.indices);
  glDrawElements(GL_TRIANGLES, mesh.count, GL_UNSIGNED_INT,
                 reinterpret_cast<const void *>(intptr_t(mesh.indexOffset)));
}

void Renderer::end() {
  glBindVertexArray(0);
  glUseProgram(0);
  glDisable(GL_POLYGON_OFFSET_FILL);
  glDisable(GL_DEPTH_TEST);
  glClipControl(GL_LOWER_LEFT, GL_NEGATIVE_ONE_TO_ONE);
  glBindBuffer(GL_UNIFORM_BUFFER, 0);
}
}  // namespace meadow
