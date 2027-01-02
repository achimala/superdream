import Foundation

/// Simulator executable driving the production Library, Session, CheatStore, and mGBA core.
/// Verifies live mid-game cheat toggling, cartridge switching with zero residual effects,
/// and Quick Resume restoration on both GB/GBC and GBA cartridges.
@main enum CheatCoreProbe {
  @MainActor static func main() {
    do { try run() } catch {
      FileHandle.standardError.write(Data("CheatCoreProbe failed: \(error)\n".utf8))
      exit(1)
    }
  }

  private static func require(_ condition: Bool, _ message: String) throws {
    if !condition {
      throw NSError(
        domain: "CheatCoreProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
  }

  private static func readSaveByte(_ root: URL, _ id: String) throws -> UInt8 {
    let url = root.appendingPathComponent(id + ".sav")
    let data = try Data(contentsOf: url)
    try require(!data.isEmpty, "Save file \(url.lastPathComponent) is empty")
    return data[0]
  }

  @MainActor private static func pressA(_ session: Session) {
    for key: Int32 in [1, 1, 1, 1, 0, 0, 0, 0] { session.step(key) }
  }

  @MainActor private static func pressB(_ session: Session) {
    for key: Int32 in [2, 2, 2, 2, 0, 0, 0, 0] { session.step(key) }
  }

  @MainActor static func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    try require(args.count >= 4, "Usage: CheatCoreProbe <mode> <storage> <romA> <romB>")
    let mode = args[0]
    let root = URL(fileURLWithPath: args[1], isDirectory: true)
    let romA = URL(fileURLWithPath: args[2])
    let romB = URL(fileURLWithPath: args[3])

    let library = Library(directory: root, adapters: [])
    let itemA = try library.add(romA)
    let itemB = try library.add(romB)
    try require(itemA.id != itemB.id, "Expected distinct digests for Cartridge A and B")

    switch mode {
    case "gb-lifecycle":
      // 1. Open Cartridge A and verify normal counter increment (255 -> 0).
      let sessionA1 = try library.open(itemA, classic: true)
      for _ in 0..<20 { sessionA1.step(0) }
      pressA(sessionA1)
      for _ in 0..<10 { sessionA1.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 0,
        "Expected initial counter 0, got \(try readSaveByte(root, itemA.id))")

      // 2. Toggle a GameShark cheat ON live mid-game (pins 0xC000 = 0x2A = 42).
      let storeA = try CheatStore(directory: root, digest: itemA.id)
      let entry = CheatEntry(
        name: "Pin Counter 42", format: .gameShark, code: "012A00C0", enabled: true)
      var libA = CheatLibrary(enabled: true, entries: [entry])
      try storeA.save(libA)
      let onReport = CheatStore.applyToActiveCoreDetailed(libA)
      try require(
        onReport.appliedCount == 1 && onReport.failedIDs.isEmpty,
        "Expected live cheat ON to apply cleanly")
      for _ in 0..<10 { sessionA1.step(0) }
      pressA(sessionA1)  // 42 -> 43 saved to 0xA000
      for _ in 0..<10 { sessionA1.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 43,
        "Expected cheated counter 43, got \(try readSaveByte(root, itemA.id))")

      // 3. Toggle the cheat OFF live mid-game and verify normal incrementing resumes.
      //    While the cheat was ON, 0xC000 was pinned back to 42 after pressA; now it increments freely.
      libA.entries[0].enabled = false
      try storeA.save(libA)
      let offReport = CheatStore.applyToActiveCoreDetailed(libA)
      try require(
        offReport.appliedCount == 0 && offReport.failedIDs.isEmpty,
        "Expected live cheat OFF to clear cleanly")
      for _ in 0..<10 { sessionA1.step(0) }
      pressA(sessionA1)  // 42 -> 43
      pressA(sessionA1)  // 43 -> 44 (would stay 43 if cheat were still active)
      for _ in 0..<10 { sessionA1.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 44,
        "Expected uncheated counter 44 after toggle OFF, got \(try readSaveByte(root, itemA.id))")

      // 4. Re-enable cheat ON before closing Cartridge A (writes Quick Resume while cheat is active).
      libA.entries[0].enabled = true
      try storeA.save(libA)
      let reOnReport = CheatStore.applyToActiveCoreDetailed(libA)
      try require(reOnReport.appliedCount == 1, "Expected re-enable ON to apply")
      for _ in 0..<10 { sessionA1.step(0) }
      try sessionA1.close()

      // 5. Switch to Cartridge B (no cheats) and verify ZERO residual cheat effects.
      let sessionB = try library.open(itemB, classic: true)
      for _ in 0..<20 { sessionB.step(0) }
      pressA(sessionB)
      for _ in 0..<10 { sessionB.step(0) }
      let bFirst = try readSaveByte(root, itemB.id)
      try require(bFirst == 0, "Residual cheat leaked into Cartridge B: got \(bFirst), expected 0")
      pressA(sessionB)
      for _ in 0..<10 { sessionB.step(0) }
      let bSecond = try readSaveByte(root, itemB.id)
      try require(bSecond == 1, "Expected Cartridge B counter 1, got \(bSecond)")
      try sessionB.close()

      // 6. Switch back to Cartridge A and restore Quick Resume.
      let sessionA2 = try library.open(itemA, classic: true)
      try require(
        sessionA2.warnings.isEmpty,
        "Expected clean Quick Resume restore on Cartridge A, got \(sessionA2.warnings)")
      for _ in 0..<10 { sessionA2.step(0) }
      pressA(sessionA2)  // Cheat auto-applied on open -> 42 + 1 = 43 (not 45 + 1 = 46)
      for _ in 0..<10 { sessionA2.step(0) }
      let aResumedCheated = try readSaveByte(root, itemA.id)
      try require(
        aResumedCheated == 43,
        "Expected Quick Resume + active cheat to produce 43, got \(aResumedCheated)")

      // 7. Toggle cheat OFF, advance unsaved RAM via B twice (42 -> 44 while .sav stays 43),
      //    close (saves Quick Resume), reopen Cartridge A, and verify Quick Resume restored
      //    unsaved RAM 44 without cheat (pressA -> 45, not 43 -> 44 or 42 -> 43).
      libA.enabled = false
      try storeA.save(libA)
      _ = CheatStore.applyToActiveCoreDetailed(libA)
      for _ in 0..<10 { sessionA2.step(0) }
      pressB(sessionA2)  // RAM 42 -> 43, .sav stays 43
      pressB(sessionA2)  // RAM 43 -> 44, .sav stays 43
      for _ in 0..<10 { sessionA2.step(0) }
      try require(try readSaveByte(root, itemA.id) == 43, "Pressing B should not overwrite .sav")
      try sessionA2.close()

      let sessionA3 = try library.open(itemA, classic: true)
      try require(
        sessionA3.warnings.isEmpty,
        "Expected clean Quick Resume restore after disabling cheats, got \(sessionA3.warnings)")
      pressA(sessionA3)  // Restored RAM 44 -> 45 saved to .sav
      for _ in 0..<10 { sessionA3.step(0) }
      let aResumedClean = try readSaveByte(root, itemA.id)
      try require(
        aResumedClean == 45,
        "Expected Quick Resume without cheats to increment 44 -> 45, got \(aResumedClean)")
      try sessionA3.close()
      print("gb-lifecycle-ok")

    case "gba-lifecycle":
      // 1. Boot GBA Cartridge A: EWRAM 0x02000000 starts at 0x11 and mirrors to SRAM 0x0E000000.
      let sessionA1 = try library.open(itemA, classic: true)
      for _ in 0..<10 { sessionA1.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 0x11,
        "Expected initial GBA SRAM 0x11, got \(try readSaveByte(root, itemA.id))")

      // 2. Toggle CodeBreaker 8-bit RAM write ON mid-game (0x02000000 = 0x77).
      let storeA = try CheatStore(directory: root, digest: itemA.id)
      var libA = CheatLibrary(
        enabled: true,
        entries: [
          CheatEntry(name: "EWRAM 0x77", format: .codeBreaker, code: "32000000 0077", enabled: true)
        ])
      try storeA.save(libA)
      let onReport = CheatStore.applyToActiveCoreDetailed(libA)
      try require(
        onReport.appliedCount == 1 && onReport.failedIDs.isEmpty,
        "Expected GBA live cheat ON to apply cleanly")
      for _ in 0..<10 { sessionA1.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 0x77,
        "Expected GBA cheated SRAM 0x77, got \(try readSaveByte(root, itemA.id))")

      // 3. Toggle cheat OFF mid-game and press A (ROM writes 0x22 to EWRAM -> SRAM).
      libA.entries[0].enabled = false
      try storeA.save(libA)
      _ = CheatStore.applyToActiveCoreDetailed(libA)
      pressA(sessionA1)
      for _ in 0..<10 { sessionA1.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 0x22,
        "Expected GBA SRAM 0x22 after toggle OFF, got \(try readSaveByte(root, itemA.id))")

      // 4. Re-enable cheat ON and close Cartridge A (saves Quick Resume).
      libA.entries[0].enabled = true
      try storeA.save(libA)
      _ = CheatStore.applyToActiveCoreDetailed(libA)
      for _ in 0..<10 { sessionA1.step(0) }
      try require(try readSaveByte(root, itemA.id) == 0x77, "Expected GBA SRAM 0x77 before close")
      try sessionA1.close()

      // 5. Switch to GBA Cartridge B (no cheats) and verify ZERO residual cheat effects.
      let sessionB = try library.open(itemB, classic: true)
      for _ in 0..<10 { sessionB.step(0) }
      let bVal = try readSaveByte(root, itemB.id)
      try require(
        bVal == 0x11,
        "Residual GBA cheat leaked into Cartridge B: got \(bVal), expected 0x11")
      try sessionB.close()

      // 6. Switch back to GBA Cartridge A and restore Quick Resume.
      let sessionA2 = try library.open(itemA, classic: true)
      try require(
        sessionA2.warnings.isEmpty,
        "Expected clean GBA Quick Resume restore, got \(sessionA2.warnings)")
      for _ in 0..<10 { sessionA2.step(0) }
      try require(
        try readSaveByte(root, itemA.id) == 0x77,
        "Expected GBA Quick Resume + active cheat SRAM 0x77")
      try sessionA2.close()
      print("gba-lifecycle-ok")

    default:
      throw NSError(domain: "CheatCoreProbe", code: 2)
    }
  }
}
