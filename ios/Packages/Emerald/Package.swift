import CartridgeUI
import UIKit

/// The only public interface of the title. All HUD, input and scene types stay internal.
public enum EmeraldPackage: GamePackage {
  public static var cartridgeDigests: Set<String> { EmeraldLayout.digests }
  public static var revision: String { Profiles.emerald }
  public static var label: String { Profiles.registry[revision]!.label }

  public static var canImportModels: Bool { true }

  public static var artworkAssembly: ArtworkAssembly? {
    { try PersonalLayers.prepare($0, into: $1) }
  }

  public nonisolated static func personalArtwork(rom: URL, root: URL) throws
    -> (any PersonalArtwork)?
  {
    try EmeraldPersonal(rom: rom, root: root)
  }

  public static func projectionURL(in content: URL) -> URL? {
    let url = content.appendingPathComponent("shelf/island.bin")
    guard FileManager.default.isReadableFile(atPath: url.path) else { return nil }
    return url
  }

  nonisolated static var root: URL { EmeraldGeneration.root }

  public nonisolated static func validate(_ directory: URL) throws {
    guard ["scene.json", "sun.bin", "rescue/scene.json", "dex/manifest.json"].allSatisfy({
        FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
      }) else { throw CocoaError(.fileReadCorruptFile) }
    try ArtworkCheck.validate(directory)
    try Materials.validate(directory)
  }

  public static func makeController(for game: Cartridge, content: URL, openShelf: @escaping () -> Void)
    -> UIViewController & GameSession
  {
    precondition(cartridgeDigests.contains(game.digest))
    EmeraldGeneration.beginSession(in: content)
    let controller = GameController()
    controller.launchItem = game
    controller.openShelf = openShelf
    return controller
  }
}

extension GameController: GameSession {}
