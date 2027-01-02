#if canImport(CartridgeCore)
  @_implementationOnly import CartridgeCore
#endif
import Combine
import Foundation

public enum PlaybackSpeed: Int, CaseIterable, Codable, Equatable, Identifiable, Sendable {
  case normal = 1
  case double = 2
  case triple = 3
  case quadruple = 4

  public static let fastForwardChoices: [PlaybackSpeed] = [.double, .triple, .quadruple]

  public var id: Int { rawValue }
  public var multiplier: Double { Double(rawValue) }
  public var isFastForward: Bool { self != .normal }
  public var badge: String { "\(rawValue)×" }
  public var title: String { self == .normal ? "1× (Normal)" : "\(rawValue)×" }
}

/// Shared emulation speed state for both Classic and Enhanced sessions.
/// The preferred fast-forward multiplier persists across launches, while
/// live playback starts at 1× on cold launch so audio and controls stay predictable.
@MainActor public final class GamePlaybackSettings: ObservableObject {
  public static let shared = GamePlaybackSettings()

  private static let fastForwardKey = "playback.fastForwardSpeed"

  @Published public private(set) var speed: PlaybackSpeed = .normal
  @Published public private(set) var fastForwardSpeed: PlaybackSpeed

  public var isFastForward: Bool { speed.isFastForward }

  public init(defaults: UserDefaults = .standard) {
    let saved = defaults.integer(forKey: Self.fastForwardKey)
    if let parsed = PlaybackSpeed(rawValue: saved), parsed.isFastForward {
      fastForwardSpeed = parsed
    } else {
      fastForwardSpeed = .double
    }
  }

  public func setSpeed(_ next: PlaybackSpeed, defaults: UserDefaults = .standard) {
    if next.isFastForward {
      fastForwardSpeed = next
      defaults.set(next.rawValue, forKey: Self.fastForwardKey)
    }
    guard speed != next else { return }
    speed = next
    syncToActiveCore()
  }

  public func setFastForwardEnabled(_ enabled: Bool) {
    let next: PlaybackSpeed = enabled ? fastForwardSpeed : .normal
    guard speed != next else { return }
    speed = next
    syncToActiveCore()
  }

  public func toggleFastForward() {
    setFastForwardEnabled(!isFastForward)
  }

  public func setPreferredFastForwardSpeed(
    _ next: PlaybackSpeed, defaults: UserDefaults = .standard
  ) {
    guard next.isFastForward else { return }
    fastForwardSpeed = next
    defaults.set(next.rawValue, forKey: Self.fastForwardKey)
    if isFastForward && speed != next {
      speed = next
      syncToActiveCore()
    }
  }

  public func syncToActiveCore() {
    #if canImport(CartridgeCore)
      gameSetSpeed(Int32(speed.rawValue))
    #endif
  }
}
