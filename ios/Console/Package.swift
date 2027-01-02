import Combine
import PlatformKit
import UIKit

/// The host selects a controller, never a scene graph or a menu description.
@MainActor public protocol GamePackage: SendableMetatype {
  /// Signed graphics identity. Several cartridge digests can share a pack.
  static var revision: String { get }
  static var cartridgeDigests: Set<String> { get }
  static var label: String { get }
  /// Optional shelf model in the currently mounted local content generation.
  static func projectionURL(in content: URL) -> URL?
  /// A game may offer a native converter for local, user-supplied artwork.
  static var canImportModels: Bool { get }
  static var artworkAssembly: ArtworkAssembly? { get }
  nonisolated static func personalArtwork(rom: URL, root: URL) throws -> (any PersonalArtwork)?
  nonisolated static func validate(_ directory: URL) throws
  static func makeController(for game: Cartridge, content: URL, openShelf: @escaping () -> Void)
    -> UIViewController & GameSession
}

public extension GamePackage {
  static var cartridgeDigests: Set<String> { [revision] }
  static var canImportModels: Bool { false }
  static var artworkAssembly: ArtworkAssembly? { nil }
  nonisolated static func personalArtwork(rom: URL, root: URL) throws -> (any PersonalArtwork)? {
    nil
  }
  static func projectionURL(in content: URL) -> URL? { nil }
}

@MainActor public protocol GameSession: AnyObject {
  func resume()
  func endSession() throws
}

extension Library {
  public static func recover(_ item: Cartridge) throws { try SaveBackup.recover(item) }
  @MainActor public static func applyCheats(for item: Cartridge) {
    guard !item.study && !item.rescuePreview else { return }
    guard let store = try? CheatStore(directory: directory, digest: item.digest) else { return }
    store.applyToActiveCore()
  }
}

/// Keeps title modules decoupled from PlatformKit's identically named Cartridge/Session types.
@MainActor public enum PlaybackControl {
  public static var speedMultiplier: Int { GamePlaybackSettings.shared.speed.rawValue }
  public static func toggleFastForward() { GamePlaybackSettings.shared.toggleFastForward() }
  public static func syncSpeedToActiveCore() { GamePlaybackSettings.shared.syncToActiveCore() }
  public static func observeSpeed(_ handler: @escaping (Int) -> Void) -> AnyCancellable {
    GamePlaybackSettings.shared.$speed.sink { handler($0.rawValue) }
  }
  public static func hasActiveCheats(for item: Cartridge) -> Bool {
    guard !item.study && !item.rescuePreview else { return false }
    return CheatStore.hasActiveCheats(directory: Library.directory, digest: item.digest)
  }
  public static func observeCheats(_ handler: @escaping @MainActor () -> Void) -> NSObjectProtocol {
    NotificationCenter.default.addObserver(
      forName: CheatStore.didChangeNotification, object: nil, queue: .main
    ) { _ in
      Task { @MainActor in handler() }
    }
  }
}
