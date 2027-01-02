import CartridgeUI
import CryptoKit
import Meadow
import PlatformKit
import UIKit

public enum GrovePackage: GamePackage {
  public static let revision = "a3a4f2622911c92a6205336ffcbb578005060fe7"
  public static let label = "Sunseed Grove"
  public nonisolated static func validate(_ directory: URL) throws {
    _ = try read(directory)
  }

  private nonisolated static func read(_ directory: URL) throws -> Blossom {
    let url = directory.appendingPathComponent("flowers.json")
    let info = try url.resourceValues(forKeys: [
      .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
    ])
    guard info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? .max) <= 1024
    else { throw CocoaError(.fileReadCorruptFile) }
    let bytes = try Data(contentsOf: url)
    let stamp = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    let flower = try JSONDecoder().decode(Blossom.self, from: bytes)
    guard directory.lastPathComponent == stamp && flower.version == MeadowStyle.version,
      (0...0xffffff).contains(flower.petals), (0...0xffffff).contains(flower.heart)
    else { throw CocoaError(.fileReadCorruptFile) }
    return flower
  }

  public static func makeController(
    for game: CartridgeUI.Cartridge, content: URL, openShelf: @escaping () -> Void
  )
    -> UIViewController & GameSession
  {
    let scene = GroveController()
    scene.openShelf = openShelf
    do {
      let appearance = try read(content)
      guard game.digest == revision else { throw CocoaError(.fileReadCorruptFile) }
      try CartridgeUI.Library.recover(game)
      let library = PlatformKit.Library(directory: CartridgeUI.Library.directory, adapters: [])
      guard let item = try library.entries().first(where: { $0.id == game.digest }) else {
        throw CocoaError(.fileNoSuchFile)
      }
      let session = try library.open(item, classic: true, saveDirectory: game.saveDirectory())
      scene.flower = appearance
      scene.cartridge = { keys in
        session.step(keys)
        return readGarden(session.display)
      }
      scene.save = { try session.save() }
      scene.finish = { try session.close() }
    } catch { scene.failure = error }
    return scene
  }

  // The pixel sprites carry five-pixel color accents. Sampling the 91×75
  // active area avoids game-specific memory access in the shared modules.
  private static func readGarden(_ frame: Data) -> GardenState? {
    guard frame.count == 240 * 160 * 4 else { return nil }
    return frame.withUnsafeBytes { bytes -> GardenState? in
      let rgb = bytes.bindMemory(to: UInt32.self)
      var bee = SIMD2<Int>.zero
      var flower = SIMD2<Int>.zero
      var bees = 0
      var flowers = 0
      for y in -37...37 {
        let row = (80 + y) * 240 + 120
        for x in -45...45 {
          let point = rgb[row + x]
          if point & 0xffff == 0xffff {
            bee &+= SIMD2(x, y)
            bees += 1
          } else if point & 0xffff == 0x00ff {
            flower &+= SIMD2(x, y)
            flowers += 1
          }
        }
      }
      guard bees == 5, flowers == 5 else { return nil }
      return GardenState(bee: bee / 5, flower: flower / 5)
    }
  }
}

extension GroveController: GameSession {
  public func resume() { play() }
  public func endSession() throws { try close() }
}
