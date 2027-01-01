#include "Gl.h"

#include <SDL3/SDL.h>

namespace gl {
#define X(type, name) type name = nullptr;
GL_ENTRY_POINTS(X)
#undef X

bool load() {
  bool complete = true;
#define X(type, name)                                              \
  name = reinterpret_cast<type>(SDL_GL_GetProcAddress("gl" #name)); \
  complete = complete && name;
  GL_ENTRY_POINTS(X)
#undef X
  return complete;
}
}  // namespace gl
