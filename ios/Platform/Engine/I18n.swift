import Foundation

/// Text of the app itself in the player's language. The English text is the key, so a
/// label without a translation stays in English.
///
/// Packs are JSON files. The app contains `Localization/*.json`. Players can add their
/// own, kept in `Application Support/Languages`, which replace a built-in pack with the
/// same code.
public final class I18n: @unchecked Sendable {
  public static let shared = I18n()
  public static let didChangeNotification = Notification.Name("superdream.i18n.didChange")

  public struct PackInfo: Identifiable, Equatable, Sendable {
    public let code: String
    public let nativeName: String
    public let isExternal: Bool
    public var id: String { code }
  }

  public enum ImportError: LocalizedError {
    case unreadable, format, code

    public var errorDescription: String? {
      switch self {
      case .unreadable: "Couldn’t read this language file."
      case .format: "This isn’t a language file for this app."
      case .code: "This language file has no valid language code."
      }
    }
  }

  private struct Pack: Decodable {
    let schema: Int
    let code: String
    let nativeName: String
    let ui: [String: String]

    /// Keys this version doesn't know, such as text for a game, are ignored.
    init(_ data: Data) throws {
      guard let pack = try? JSONDecoder().decode(Pack.self, from: data), pack.schema == 1,
        !pack.nativeName.isEmpty
      else { throw ImportError.format }
      // The code becomes a file name.
      guard (1...24).contains(pack.code.count), !["auto", "en", "template"].contains(pack.code),
        pack.code.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil
      else { throw ImportError.code }
      self = pack
    }
  }

  private static let fileLimit = 4 << 20
  /// Read a file once, and never more of it than a language file may hold.
  private static func read(_ file: URL) throws -> Data {
    var data = Data()
    do {
      let handle = try FileHandle(forReadingFrom: file)
      defer { try? handle.close() }
      while data.count <= fileLimit,
        let part = try handle.read(upToCount: fileLimit + 1 - data.count), !part.isEmpty
      { data.append(part) }
    } catch { throw ImportError.unreadable }
    guard data.count <= fileLimit else { throw ImportError.unreadable }
    return data
  }

  private static let preference = "appLanguage"
  private static var directory: URL {
    URL.applicationSupportDirectory.appendingPathComponent("Languages", isDirectory: true)
  }

  private let lock = NSLock()
  private var builtIn = [String: Pack]()
  private var added = [String: Pack]()
  private var selected: String
  private var active: Pack?

  private init() {
    selected = UserDefaults.standard.string(forKey: Self.preference) ?? "auto"
    if let folder = Bundle.main.url(forResource: "Localization", withExtension: nil) {
      builtIn = Self.load(folder)
    }
    added = Self.load(Self.directory)
    resolve()
  }

  /// "auto" follows the device. "en" is the text in the source.
  public var selectedCode: String { lock.withLock { selected } }

  public var availablePacks: [PackInfo] {
    lock.withLock {
      [PackInfo(code: "en", nativeName: "English", isExternal: false)]
        + builtIn.merging(added) { $1 }.values.sorted { $0.code < $1.code }.map {
          PackInfo(code: $0.code, nativeName: $0.nativeName, isExternal: added[$0.code] != nil)
        }
    }
  }

  public func setLanguage(_ code: String) {
    lock.withLock { select(code) }
    announce()
  }

  @discardableResult
  public func importPack(from file: URL) throws -> PackInfo {
    let scoped = file.startAccessingSecurityScopedResource()
    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
    // Keep the bytes that passed the checks. The file could change in between.
    let data = try Self.read(file)
    let pack = try Pack(data)
    try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
    try data.write(
      to: Self.directory.appendingPathComponent(pack.code + ".json"), options: .atomic)
    lock.withLock {
      added[pack.code] = pack
      select(pack.code)
    }
    announce()
    return PackInfo(code: pack.code, nativeName: pack.nativeName, isExternal: true)
  }

  public func removePack(_ code: String) throws {
    guard lock.withLock({ added[code] != nil }) else { return }
    try FileManager.default.removeItem(at: Self.directory.appendingPathComponent(code + ".json"))
    lock.withLock {
      added[code] = nil
      // A built-in pack with this code takes over again.
      select(selected == code && builtIn[code] == nil ? "auto" : selected)
    }
    announce()
  }

  /// Translate one label.
  public static func ui(_ key: String) -> String {
    shared.lock.withLock { shared.active?.ui[key] } ?? key
  }

  /// Translate a label with `%@` slots, then fill them in order. Players can supply packs,
  /// so their text never reaches `String(format:)`. A translation with a different number
  /// of slots falls back to English.
  public static func format(_ key: String, _ values: String...) -> String {
    var parts = ui(key).components(separatedBy: "%@")
    if parts.count != values.count + 1 { parts = key.components(separatedBy: "%@") }
    return zip(parts, values + [""]).map { $0 + $1 }.joined()
  }

  private static func load(_ folder: URL) -> [String: Pack] {
    let files = try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    var packs = [String: Pack]()
    for file in files ?? [] where file.pathExtension == "json" {
      if let data = try? read(file), let pack = try? Pack(data) { packs[pack.code] = pack }
    }
    return packs
  }

  private func select(_ code: String) {
    selected = code
    UserDefaults.standard.set(code, forKey: Self.preference)
    resolve()
  }

  private func resolve() {
    let packs = builtIn.merging(added) { $1 }
    active = selected == "auto" ? Self.match(Locale.preferredLanguages, in: packs) : packs[selected]
  }

  /// The first language on the device that the app knows, English included.
  private static func match(_ languages: [String], in packs: [String: Pack]) -> Pack? {
    for identifier in languages {
      let language = Locale.Language(identifier: identifier)
      guard let code = language.languageCode?.identifier else { continue }
      if code == "en" { return nil }
      let script = language.script?.identifier ?? ""
      if let pack = packs[identifier] ?? packs[code + "-" + script] ?? packs[code] { return pack }
    }
    return nil
  }

  private func announce() {
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
  }
}
