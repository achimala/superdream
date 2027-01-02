import Foundation

/// Host executable exercising the exact cheat, playback, and AudioSync source files compiled into superdream.
@main enum CheatStoreProbe {
  static func main() async {
    do { try await run() } catch {
      FileHandle.standardError.write(Data("Probe failed: \(error)\n".utf8))
      exit(1)
    }
  }

  private static func require(_ condition: Bool, _ message: String) throws {
    if !condition {
      throw NSError(domain: "CheatStoreProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
  }

  @MainActor
  static func run() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let mode = args.first else { throw NSError(domain: "CheatStoreProbe", code: 2) }

    switch mode {
    case "parser":
      // GBA Action Replay / GameShark normalization (spacing, +, glued 16-hex, lowercase, multi-pair)
      let gbaAR = try CheatCodeParser.normalize(
        "d8bae4d9 4864dce5\na86cdba5+19ba49b3\n7881a409e2026e0c 8e883eff 92e9660d",
        platform: .gba, format: .auto)
      try require(
        gbaAR == [
          "D8BAE4D9 4864DCE5",
          "A86CDBA5 19BA49B3",
          "7881A409 E2026E0C",
          "8E883EFF 92E9660D",
        ], "Unexpected GBA AR normalization: \(gbaAR)")

      // GBA CodeBreaker (spaced, glued 12-hex, + separated, hyphen separated)
      let gbaCB = try CheatCodeParser.normalize(
        "82025840 0044+82025842-0001\n820052740044",
        platform: .gba, format: .codeBreaker)
      try require(
        gbaCB == ["82025840 0044", "82025842 0001", "82005274 0044"],
        "Unexpected GBA CB normalization: \(gbaCB)")
      try require(
        CheatFormat.gameShark.title(for: .gba) == "GameShark v1/v2"
          && CheatFormat.actionReplay.title(for: .gba) == "Action Replay / GS v3"
          && CheatFormat.gameShark.title(for: .gbc) == "GameShark",
        "Unexpected platform format titles")

      // GBA Raw / VBA (1, 2, 4 byte widths)
      let gbaRaw = try CheatCodeParser.normalize(
        "02025840:44\n02025840:0044\n02025840:12345678",
        platform: .gba, format: .raw)
      try require(
        gbaRaw == ["02025840:44", "02025840:0044", "02025840:12345678"],
        "Unexpected GBA Raw normalization: \(gbaRaw)")

      // GB/GBC GameShark & Game Genie & CodeBreaker
      let gbGS = try CheatCodeParser.normalize(
        "01ff12c3\n0100 13c3", platform: .gbc, format: .gameShark)
      try require(gbGS == ["01FF12C3", "010013C3"], "Unexpected GB GS normalization: \(gbGS)")

      let gbGG = try CheatCodeParser.normalize(
        "001-01f-e6a\n00101fe6a\n00101f\n001-01F", platform: .gb, format: .gameGenie)
      try require(
        gbGG == ["001-01F-E6A", "001-01F-E6A", "001-01F", "001-01F"],
        "Unexpected GB GG normalization: \(gbGG)")

      let gbAutoCB = try CheatCodeParser.normalize("012345-67", platform: .gb, format: .auto)
      try require(gbAutoCB == ["012345-67"], "Unexpected GB CB auto normalization: \(gbAutoCB)")

      // Rejections: empty, trailing junk, wrong format for platform, mismatched format
      let invalidCases: [(String, CheatPlatform, CheatFormat)] = [
        ("   \n\t ", .gba, .auto),
        ("82025840 0044ZZ", .gba, .auto),
        ("D8BAE4D9 4864DCE5", .gba, .codeBreaker),
        ("82025840 0044", .gba, .actionReplay),
        ("02025840:123456", .gba, .raw),
        ("001-01F-E6A", .gba, .gameGenie),
        ("D8BAE4D9 4864DCE5", .gb, .actionReplay),
        ("01FF12C3", .gb, .gameGenie),
        ("001-01F-E6A", .gb, .gameShark),
        ("ZZZZZZZZ", .gb, .auto),
      ]
      for (raw, platform, format) in invalidCases {
        var threw = false
        do { _ = try CheatCodeParser.normalize(raw, platform: platform, format: format) }
        catch { threw = true }
        try require(threw, "Expected rejection for \(raw) on \(platform)/\(format)")
      }
      print("parser-ok")

    case "store":
      let root = URL(fileURLWithPath: args[1], isDirectory: true)
      let digest = args[2]

      // Reject invalid digests (path traversal, wrong length, uppercase)
      for bad in ["../escape", "short", String(repeating: "A", count: 40), String(repeating: "g", count: 40)] {
        var threw = false
        do { _ = try CheatStore(directory: root, digest: bad) } catch { threw = true }
        try require(threw, "Expected invalidDigest for \(bad)")
      }

      let store = try CheatStore(directory: root, digest: digest)
      let empty = try store.load()
      try require(empty.enabled && empty.entries.isEmpty && empty.activeCount == 0, "Bad default library")
      try require(!CheatStore.hasActiveCheats(directory: root, digest: digest), "Expected inactive")

      let first = CheatEntry(name: "Master Code", format: .actionReplay, code: "D8BAE4D9 4864DCE5\nA86CDBA5 19BA49B3", enabled: true)
      let second = CheatEntry(name: "Rare Candy", format: .codeBreaker, code: "82025840 0044", enabled: false)
      var lib = CheatLibrary(enabled: true, entries: [first, second])
      try store.save(lib)

      let reloaded = try store.load()
      try require(reloaded == lib, "Round-trip mismatch")
      try require(reloaded.activeCount == 1 && reloaded.enabledEntryCount == 1, "Bad counts")
      try require(CheatStore.hasActiveCheats(directory: root, digest: digest), "Expected active")

      // Master toggle OFF preserves individual toggles while setting activeCount == 0
      lib.enabled = false
      try store.save(lib)
      let paused = try store.load()
      try require(!paused.enabled && paused.enabledEntryCount == 1 && paused.activeCount == 0, "Master toggle mismatch")
      try require(!CheatStore.hasActiveCheats(directory: root, digest: digest), "Expected inactive when master off")

      // Re-enabling master toggle restores active state
      lib.enabled = true
      lib.entries[1].enabled = true
      try store.save(lib)
      let bothOn = try store.load()
      try require(bothOn.activeCount == 2, "Expected 2 active")

      // Deleting all cheats with master ON removes file
      lib.entries.removeAll()
      try store.save(lib)
      try require(!FileManager.default.fileExists(atPath: store.file.path), "Expected empty file cleanup")

      // Corrupted JSON throws Failure.corrupted
      try FileManager.default.createDirectory(at: store.file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data("{not json".utf8).write(to: store.file)
      var corruptError: CheatStore.Failure?
      do { _ = try store.load() } catch let error as CheatStore.Failure { corruptError = error }
      try require(corruptError == .corrupted, "Expected corrupted error")

      // Symlink file throws Failure.unsafePath
      let target = root.appendingPathComponent("other.json")
      try Data("{}".utf8).write(to: target)
      try FileManager.default.removeItem(at: store.file)
      try FileManager.default.createSymbolicLink(at: store.file, withDestinationURL: target)
      var unsafeError: CheatStore.Failure?
      do { _ = try store.load() } catch let error as CheatStore.Failure { unsafeError = error }
      try require(unsafeError == .unsafePath, "Expected unsafePath error")
      print("store-ok")

    case "playback":
      let suiteName = "superdream.test.\(UUID().uuidString)"
      guard let defaults = UserDefaults(suiteName: suiteName) else {
        throw NSError(domain: "CheatStoreProbe", code: 3)
      }
      defer { defaults.removePersistentDomain(forName: suiteName) }

      let settings = GamePlaybackSettings(defaults: defaults)
      try require(settings.speed == .normal && settings.fastForwardSpeed == .double, "Bad initial speed")

      settings.toggleFastForward()
      try require(settings.speed == .double && settings.isFastForward, "Toggle ON failed")

      settings.setSpeed(.triple, defaults: defaults)
      try require(settings.speed == .triple && settings.fastForwardSpeed == .triple, "Set 3x failed")

      settings.toggleFastForward()
      try require(settings.speed == .normal && !settings.isFastForward, "Toggle OFF failed")

      settings.toggleFastForward()
      try require(settings.speed == .triple, "Toggle back to remembered 3x failed")

      settings.setPreferredFastForwardSpeed(.quadruple, defaults: defaults)
      try require(settings.speed == .quadruple && settings.fastForwardSpeed == .quadruple, "Live preference update failed")

      // Cold launch resets live speed to 1x while remembering preferred 4x
      let relaunched = GamePlaybackSettings(defaults: defaults)
      try require(relaunched.speed == .normal && relaunched.fastForwardSpeed == .quadruple, "Cold relaunch speed mismatch")

      // AudioSync speed scaling & clamping
      let sync = AudioSync()
      let rate = 60.0
      try require(sync.ticks(at: 1.0, rate: rate, speed: 1) == 1, "First tick 1x")
      try require(sync.ticks(at: 1.0 + 1.0 / 60.0, rate: rate, speed: 1) == 1, "Normal 1x tick")
      try require(sync.ticks(at: 1.0 + 2.0 / 60.0, rate: rate, speed: 2) == 2, "2x tick")
      try require(sync.ticks(at: 1.0 + 3.0 / 60.0, rate: rate, speed: 3) == 3, "3x tick")
      try require(sync.ticks(at: 1.0 + 4.0 / 60.0, rate: rate, speed: 4) == 4, "4x tick")
      // Large stall is clamped to maxTicks * speed (4 * 4 = 16)
      try require(sync.ticks(at: 10.0, rate: rate, speed: 4) == 16, "4x clamp failed")
      print("playback-ok")

    default:
      throw NSError(domain: "CheatStoreProbe", code: 4)
    }
  }
}
