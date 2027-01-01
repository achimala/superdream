import Foundation

/// Display names only. Keep the cartridge strings for script matching and identifiers.
enum EmeraldNames {
  enum Key: Hashable {
    case species(Int32)  // National Pokédex
    case move(Int32)     // Emerald move index
    case item(Int32)     // Emerald item index
  }

  static func display(_ key: Key, original: String, nickname: String = "") -> String {
    if case .species = key, !nickname.isEmpty { return nickname }
    return original
  }

  // The initial rescue runs before the full BattleFrame reader takes over.
  static func rescue(_ species: Int32, original: String) -> String {
    let national: Int32
    switch species {
    case 277: national = 252
    case 280: national = 255
    case 283: national = 258
    case 288: national = 263
    default: return original
    }
    return display(.species(national), original: original)
  }
}
