// Classic: the cartridge's own picture, for every Game Boy, Game Boy Color
// and Game Boy Advance game.
#include <imgui.h>

#include "Gl.h"
#include "Package.h"

GamePackage grovePackage();

namespace {
class ClassicController : public GameController {
 public:
  explicit ClassicController(std::unique_ptr<Session> cartridge) : session(std::move(cartridge)) {
    glGenTextures(1, &picture);
    glBindTexture(GL_TEXTURE_2D, picture);
    // The core leaves the fourth byte unused, so store three channels.
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, session->width(), session->height(), 0, GL_RGBA,
                 GL_UNSIGNED_BYTE, nullptr);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_2D, 0);
  }

  ~ClassicController() override { glDeleteTextures(1, &picture); }

  std::string notice() const override { return session ? session->warning() : std::string(); }

  void frame(const FrameInfo &info) override {
    if (!session) return;
    if (!info.paused) {
      int count = pacer.ticks(info.elapsed, session->rate(), info.speed);
      for (int i = 0; i < count; i++) session->step(info.keys);
    } else {
      pacer.reset();
    }
    int w = session->width(), h = session->height();
    glBindTexture(GL_TEXTURE_2D, picture);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 4);
    glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, session->display());
    GLint filter = info.smooth ? GL_LINEAR : GL_NEAREST;
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, filter);
    glBindTexture(GL_TEXTURE_2D, 0);

    // Fit the view and keep square pixels. Whole steps avoid uneven rows.
    ImVec2 corner(info.viewX, info.viewY), view(info.viewWidth, info.viewHeight);
    float zoom = view.x / w < view.y / h ? view.x / w : view.y / h;
    if (info.wholeSteps && zoom >= 1) zoom = float(int(zoom));
    ImVec2 size(w * zoom, h * zoom);
    ImVec2 origin(corner.x + float(int((view.x - size.x) / 2)),
                  corner.y + float(int((view.y - size.y) / 2)));
    auto list = ImGui::GetBackgroundDrawList();
    list->AddRectFilled(corner, ImVec2(corner.x + view.x, corner.y + view.y), IM_COL32_BLACK);
    list->AddImage(ImTextureRef(ImTextureID(picture)), origin,
                   ImVec2(origin.x + size.x, origin.y + size.y));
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
  GLuint picture = 0;
  Pacer pacer;
};
}  // namespace

std::unique_ptr<GameController> makeClassicController(const Library &library,
                                                      const Cartridge &game) {
  return std::make_unique<ClassicController>(library.open(game));
}

const std::vector<GamePackage> &installedPackages() {
  static const std::vector<GamePackage> packages = {grovePackage()};
  return packages;
}

const GamePackage *packageFor(const std::string &revision) {
  for (auto &package : installedPackages())
    if (package.revision == revision) return &package;
  return nullptr;
}
