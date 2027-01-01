import Foundation

/// Simulator executable driving the production session and emulator core.
/// Arguments: storage, cartridge, then the steps to play in order.
@main enum SessionProbe {
  @MainActor static func main() {
    do { try run() } catch {
      FileHandle.standardError.write(Data("Session failed: \(error)\n".utf8))
      exit(1)
    }
  }

  @MainActor static func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    let root = URL(fileURLWithPath: args[0], isDirectory: true)
    let library = Library(directory: root, adapters: [])
    let item = try library.add(URL(fileURLWithPath: args[1]))
    if args.dropFirst(2).first == "handover" {
      // The app does this before a packaged player opens the game.
      try library.discardOutdatedResume(item.id)
      return
    }
    let session = try library.open(item, classic: true)
    for warning in session.warnings { print("warning", warning) }
    for step in args.dropFirst(2) {
      switch step {
      case "press":
        for key: Int32 in [1, 1, 1, 1, 0, 0, 0, 0] { session.step(key) }
      case "change":
        for key: Int32 in [2, 2, 2, 2, 0, 0, 0, 0] { session.step(key) }
      case "save": try session.save()
      case "marked":
        try session.save()
        let resume = root.appendingPathComponent(item.id + "-v1.state")
        let save = root.appendingPathComponent(item.id + ".sav")
        try QuickResume.write(Data(contentsOf: resume), to: resume, save: save)
      case "packaged":
        // Legacy packaged players wrote the same file, without recording the battery save.
        let resume = root.appendingPathComponent(item.id + "-v1.state")
        let previous = resume.appendingPathExtension("previous")
        try FileManager.default.moveItem(at: resume, to: previous)
        try session.save()
        let data = try Data(contentsOf: resume)
        rename(previous.path, resume.path)
        try data.write(to: resume, options: .atomic)
      case "close": try session.close()
      case "crash": _exit(0)
      default:
        if step == "state-save" {
          let store = try SaveStateStore(directory: root, slotKey: item.id)
          let data = try session.captureState()
          try store.save(data, thumbnail: nil)
        } else if step.hasPrefix("state-load:"), let slot = Int(step.dropFirst("state-load:".count)) {
          let store = try SaveStateStore(directory: root, slotKey: item.id)
          let data = try store.load(slot: slot)
          try session.restoreState(data)
        } else if step.hasPrefix("state-delete:"), let slot = Int(step.dropFirst("state-delete:".count)) {
          let store = try SaveStateStore(directory: root, slotKey: item.id)
          try store.delete(slot: slot)
        } else if step.hasPrefix("speed-mute:"), let rate = Int(step.dropFirst("speed-mute:".count)) {
          session.setSpeed(rate, mute: true)
        } else if step.hasPrefix("speed:"), let rate = Int(step.dropFirst("speed:".count)) {
          session.setSpeed(rate, mute: false)
        } else {
          for _ in 0..<(Int(step) ?? 0) { session.step(0) }
        }
      }
    }
  }
}
