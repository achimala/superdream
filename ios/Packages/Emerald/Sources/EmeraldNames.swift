import Foundation

/// Display names only. Keep the cartridge strings for script matching and identifiers.
enum EmeraldNames {
  enum Key: Hashable {
    case species(Int32)  // National Pokédex
    case move(Int32)     // Emerald move index
    case item(Int32)     // Emerald item index
  }

  private static let labels: [String: String] = {
    guard let catalogs = try? JSONDecoder().decode(
      [String: [String: String]].self, from: Data(EmeraldCatalog.json.utf8))
    else { return [:] }
    return select(catalogs, preferences: Locale.preferredLanguages)
  }()

  static func select(_ catalogs: [String: [String: String]], preferences: [String])
    -> [String: String]
  {
    for tag in preferences {
      let language = Locale.Language(identifier: tag)
      guard let code = language.languageCode?.identifier else { continue }
      if code == "en" { return [:] }
      let key = code == "zh" ? "zh-" + (language.script?.identifier.lowercased() ?? "") : code
      if let names = catalogs[key] { return names }
    }
    return [:]
  }

  static func display(_ key: Key, original: String, nickname: String = "") -> String {
    if case .species = key, !nickname.isEmpty { return nickname }
    let index: String
    switch key {
    case .species(let id): index = "species" + String(id)
    case .move(let id): index = "move" + String(id)
    case .item(let id): index = "item" + String(id)
    }
    return labels[index] ?? original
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
