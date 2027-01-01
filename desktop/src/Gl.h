#pragma once
// The handful of modern OpenGL entry points the console uses. OpenGL 1.1
// comes from the system library. Everything newer is looked up through SDL
// once the context exists, using the typedefs SDL ships with its headers.
#include <SDL3/SDL_opengl.h>

#define GL_ENTRY_POINTS(X) \
  X(PFNGLCREATESHADERPROC, CreateShader) \
  X(PFNGLSHADERSOURCEPROC, ShaderSource) \
  X(PFNGLCOMPILESHADERPROC, CompileShader) \
  X(PFNGLGETSHADERIVPROC, GetShaderiv) \
  X(PFNGLGETSHADERINFOLOGPROC, GetShaderInfoLog) \
  X(PFNGLDELETESHADERPROC, DeleteShader) \
  X(PFNGLCREATEPROGRAMPROC, CreateProgram) \
  X(PFNGLATTACHSHADERPROC, AttachShader) \
  X(PFNGLLINKPROGRAMPROC, LinkProgram) \
  X(PFNGLGETPROGRAMIVPROC, GetProgramiv) \
  X(PFNGLGETPROGRAMINFOLOGPROC, GetProgramInfoLog) \
  X(PFNGLUSEPROGRAMPROC, UseProgram) \
  X(PFNGLDELETEPROGRAMPROC, DeleteProgram) \
  X(PFNGLGENBUFFERSPROC, GenBuffers) \
  X(PFNGLBINDBUFFERPROC, BindBuffer) \
  X(PFNGLBUFFERDATAPROC, BufferData) \
  X(PFNGLBUFFERSUBDATAPROC, BufferSubData) \
  X(PFNGLDELETEBUFFERSPROC, DeleteBuffers) \
  X(PFNGLBINDBUFFERBASEPROC, BindBufferBase) \
  X(PFNGLGENVERTEXARRAYSPROC, GenVertexArrays) \
  X(PFNGLBINDVERTEXARRAYPROC, BindVertexArray) \
  X(PFNGLDELETEVERTEXARRAYSPROC, DeleteVertexArrays) \
  X(PFNGLENABLEVERTEXATTRIBARRAYPROC, EnableVertexAttribArray) \
  X(PFNGLDISABLEVERTEXATTRIBARRAYPROC, DisableVertexAttribArray) \
  X(PFNGLVERTEXATTRIBFORMATPROC, VertexAttribFormat) \
  X(PFNGLVERTEXATTRIBIFORMATPROC, VertexAttribIFormat) \
  X(PFNGLVERTEXATTRIBBINDINGPROC, VertexAttribBinding) \
  X(PFNGLBINDVERTEXBUFFERPROC, BindVertexBuffer) \
  X(PFNGLGENFRAMEBUFFERSPROC, GenFramebuffers) \
  X(PFNGLBINDFRAMEBUFFERPROC, BindFramebuffer) \
  X(PFNGLFRAMEBUFFERTEXTURE2DPROC, FramebufferTexture2D) \
  X(PFNGLFRAMEBUFFERRENDERBUFFERPROC, FramebufferRenderbuffer) \
  X(PFNGLCHECKFRAMEBUFFERSTATUSPROC, CheckFramebufferStatus) \
  X(PFNGLDELETEFRAMEBUFFERSPROC, DeleteFramebuffers) \
  X(PFNGLBLITFRAMEBUFFERPROC, BlitFramebuffer) \
  X(PFNGLGENRENDERBUFFERSPROC, GenRenderbuffers) \
  X(PFNGLBINDRENDERBUFFERPROC, BindRenderbuffer) \
  X(PFNGLRENDERBUFFERSTORAGEMULTISAMPLEPROC, RenderbufferStorageMultisample) \
  X(PFNGLDELETERENDERBUFFERSPROC, DeleteRenderbuffers) \
  X(PFNGLTEXSTORAGE2DPROC, TexStorage2D) \
  X(PFNGLACTIVETEXTUREPROC, ActiveTexture) \
  X(PFNGLCLIPCONTROLPROC, ClipControl) \
  X(PFNGLGENERATEMIPMAPPROC, GenerateMipmap)

namespace gl {
#define X(type, name) extern type name;
GL_ENTRY_POINTS(X)
#undef X
// False when the driver lacks one of them, which means no OpenGL 4.5.
bool load();
}  // namespace gl

#define glCreateShader gl::CreateShader
#define glShaderSource gl::ShaderSource
#define glCompileShader gl::CompileShader
#define glGetShaderiv gl::GetShaderiv
#define glGetShaderInfoLog gl::GetShaderInfoLog
#define glDeleteShader gl::DeleteShader
#define glCreateProgram gl::CreateProgram
#define glAttachShader gl::AttachShader
#define glLinkProgram gl::LinkProgram
#define glGetProgramiv gl::GetProgramiv
#define glGetProgramInfoLog gl::GetProgramInfoLog
#define glUseProgram gl::UseProgram
#define glDeleteProgram gl::DeleteProgram
#define glGenBuffers gl::GenBuffers
#define glBindBuffer gl::BindBuffer
#define glBufferData gl::BufferData
#define glBufferSubData gl::BufferSubData
#define glDeleteBuffers gl::DeleteBuffers
#define glBindBufferBase gl::BindBufferBase
#define glGenVertexArrays gl::GenVertexArrays
#define glBindVertexArray gl::BindVertexArray
#define glDeleteVertexArrays gl::DeleteVertexArrays
#define glEnableVertexAttribArray gl::EnableVertexAttribArray
#define glDisableVertexAttribArray gl::DisableVertexAttribArray
#define glVertexAttribFormat gl::VertexAttribFormat
#define glVertexAttribIFormat gl::VertexAttribIFormat
#define glVertexAttribBinding gl::VertexAttribBinding
#define glBindVertexBuffer gl::BindVertexBuffer
#define glGenFramebuffers gl::GenFramebuffers
#define glBindFramebuffer gl::BindFramebuffer
#define glFramebufferTexture2D gl::FramebufferTexture2D
#define glFramebufferRenderbuffer gl::FramebufferRenderbuffer
#define glCheckFramebufferStatus gl::CheckFramebufferStatus
#define glDeleteFramebuffers gl::DeleteFramebuffers
#define glBlitFramebuffer gl::BlitFramebuffer
#define glGenRenderbuffers gl::GenRenderbuffers
#define glBindRenderbuffer gl::BindRenderbuffer
#define glRenderbufferStorageMultisample gl::RenderbufferStorageMultisample
#define glDeleteRenderbuffers gl::DeleteRenderbuffers
#define glTexStorage2D gl::TexStorage2D
#define glActiveTexture gl::ActiveTexture
#define glClipControl gl::ClipControl
#define glGenerateMipmap gl::GenerateMipmap
