import CryptoKit
import Darwin
import Foundation

/// Save states, kept apart from the cartridge's battery save and quick resume.
/// Saving always adds a state and never replaces an older one. The record is
/// written last, so an interrupted save is not listed.
public struct SaveStateStore: Sendable {
  private static let maxStateBytes = 16 * 1024 * 1024
  private static let maxThumbnailBytes = 4 * 1024 * 1024

  public enum Failure: LocalizedError, Equatable {
    case missing
    case damaged
    case unsafe
    case tooLarge

    public var errorDescription: String? {
      switch self {
      case .missing: "This save state is no longer on this device."
      case .damaged: "The file is incomplete or damaged."
      case .unsafe: "The save states folder isn’t a local folder."
      case .tooLarge: "This save state is too large to store."
      }
    }
  }

  public struct Item: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let savedAt: Date
    public let stateBytes: Int
    public let sha256: String
    public let hasThumbnail: Bool

    public init(id: Int, savedAt: Date, stateBytes: Int, sha256: String, hasThumbnail: Bool) {
      self.id = id
      self.savedAt = savedAt
      self.stateBytes = stateBytes
      self.sha256 = sha256
      self.hasThumbnail = hasThumbnail
    }
  }

  private let folder: URL

  public init(directory: URL, slotKey: String) throws {
    let clean = slotKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty, clean.count <= 64,
      clean.unicodeScalars.allSatisfy({
        ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "z") || ($0 >= "A" && $0 <= "Z")
          || $0 == "-" || $0 == "_"
      })
    else { throw Failure.unsafe }
    let statesRoot = directory.appendingPathComponent("States", isDirectory: true)
    folder = statesRoot.appendingPathComponent(clean, isDirectory: true)
  }

  private func stateURL(_ slot: Int) -> URL {
    folder.appendingPathComponent("slot-\(slot).state")
  }

  private func metaURL(_ slot: Int) -> URL {
    folder.appendingPathComponent("slot-\(slot).json")
  }

  public func thumbnailURL(for slot: Int) -> URL? {
    let url = folder.appendingPathComponent("slot-\(slot).png")
    guard isRegularFile(url) else { return nil }
    return url
  }

  /// Newest first.
  public func list() -> [Item] {
    numbers().compactMap { readMetadata(for: $0) }.sorted { $0.id > $1.id }
  }

  /// Every number in use, including one left behind by an interrupted save.
  private func numbers() -> Set<Int> {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    return Set(
      names.compactMap { name in
        guard name.hasPrefix("slot-") else { return nil }
        return Int(name.dropFirst(5).prefix { $0 != "." })
      })
  }

  @discardableResult
  public func save(_ state: Data, thumbnail: Data?) throws -> Item {
    guard !state.isEmpty, state.count <= Self.maxStateBytes else { throw Failure.tooLarge }
    let slot = (numbers().max() ?? 0) + 1
    try ensureFolder()
    let digest = Self.hex(SHA256.hash(data: state))
    let thumbURL = folder.appendingPathComponent("slot-\(slot).png")
    var storedThumb = false
    if let thumbnail, !thumbnail.isEmpty, thumbnail.count <= Self.maxThumbnailBytes {
      try atomicWrite(thumbnail, to: thumbURL)
      storedThumb = true
    }
    try atomicWrite(state, to: stateURL(slot))
    let record = Item(
      id: slot, savedAt: Date(), stateBytes: state.count, sha256: digest, hasThumbnail: storedThumb)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let payload = try encoder.encode(record)
    try atomicWrite(payload, to: metaURL(slot))
    return record
  }

  public func load(slot: Int) throws -> Data {
    guard let record = readMetadata(for: slot) else { throw Failure.missing }
    let url = stateURL(slot)
    guard isRegularFile(url) else { throw Failure.missing }
    let info = try url.resourceValues(forKeys: [.fileSizeKey])
    guard let size = info.fileSize, size > 0, size <= Self.maxStateBytes else {
      throw Failure.damaged
    }
    let data = try Data(contentsOf: url)
    guard data.count == record.stateBytes, Self.hex(SHA256.hash(data: data)) == record.sha256 else {
      throw Failure.damaged
    }
    return data
  }

  public func delete(slot: Int) throws {
    let fm = FileManager.default
    for url in [metaURL(slot), stateURL(slot), folder.appendingPathComponent("slot-\(slot).png")] {
      if fm.fileExists(atPath: url.path) {
        guard isRegularFile(url) else { throw Failure.unsafe }
        try fm.removeItem(at: url)
      }
    }
  }

  private func readMetadata(for slot: Int) -> Item? {
    let url = metaURL(slot)
    guard isRegularFile(url), isRegularFile(stateURL(slot)),
      let data = try? Data(contentsOf: url)
    else { return nil }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let record = try? decoder.decode(Item.self, from: data), record.id == slot,
      record.stateBytes > 0, record.stateBytes <= Self.maxStateBytes,
      record.sha256.count == 64
    else { return nil }
    return record
  }

  private func ensureFolder() throws {
    let fm = FileManager.default
    let parent = folder.deletingLastPathComponent()
    for dir in [parent, folder] {
      if fm.fileExists(atPath: dir.path) {
        let info = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw Failure.unsafe }
      } else {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
      }
    }
  }

  private func isRegularFile(_ url: URL) -> Bool {
    guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
      return false
    }
    return info.isRegularFile == true && info.isSymbolicLink != true
  }

  private func atomicWrite(_ data: Data, to destination: URL) throws {
    let draft = destination.deletingLastPathComponent()
      .appendingPathComponent("." + destination.lastPathComponent + "." + UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: draft) }
    try data.write(to: draft, options: .atomic)
    guard rename(draft.path, destination.path) == 0 else {
      throw CocoaError(.fileWriteUnknown)
    }
  }

  private static func hex(_ bytes: some Sequence<UInt8>) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
  }
}
