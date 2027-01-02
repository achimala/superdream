#if canImport(CartridgeCore)
  @_implementationOnly import CartridgeCore
#endif
import Foundation

public enum CheatPlatform: String, Codable, Equatable, Sendable {
  case gba
  case gb
  case gbc

  public init(fileExtension: String) {
    switch fileExtension.lowercased() {
    case "gba": self = .gba
    case "gbc": self = .gbc
    default: self = .gb
    }
  }

  public var isGBA: Bool { self == .gba }

  public var displayName: String {
    switch self {
    case .gba: "GBA"
    case .gbc: "GBC"
    case .gb: "GB"
    }
  }

  public var supportedFormats: [CheatFormat] {
    isGBA
      ? [.auto, .gameShark, .actionReplay, .codeBreaker, .raw]
      : [.auto, .gameShark, .gameGenie]
  }
}

public enum CheatFormat: String, Codable, CaseIterable, Equatable, Identifiable, Sendable {
  case auto
  case gameShark
  case actionReplay
  case codeBreaker
  case gameGenie
  case raw

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .auto: "Auto"
    case .gameShark: "GameShark"
    case .actionReplay: "Action Replay"
    case .codeBreaker: "CodeBreaker"
    case .gameGenie: "Game Genie"
    case .raw: "Raw"
    }
  }

  public func title(for platform: CheatPlatform) -> String {
    if platform.isGBA {
      switch self {
      case .auto: return "Auto"
      case .gameShark: return "GameShark v1/v2"
      case .actionReplay: return "Action Replay / GS v3"
      case .codeBreaker: return "CodeBreaker"
      case .raw: return "Raw"
      case .gameGenie: return title
      }
    }
    return title
  }

  public var coreValue: UInt32 {
    switch self {
    case .auto: 0
    case .gameShark: 1
    case .actionReplay: 2
    case .codeBreaker: 3
    case .gameGenie: 4
    case .raw: 5
    }
  }

  public func example(for platform: CheatPlatform) -> String {
    if platform.isGBA {
      switch self {
      case .auto: "D8BAE4D9 4864DCE5"
      case .gameShark, .actionReplay: "XXXXXXXX YYYYYYYY"
      case .codeBreaker: "82025840 0044"
      case .raw: "02025840:0044"
      case .gameGenie: ""
      }
    } else {
      switch self {
      case .auto: "01FF12C3 or 001-01F-E6A"
      case .gameShark: "01FF12C3"
      case .gameGenie: "001-01F-E6A"
      case .actionReplay, .codeBreaker, .raw: ""
      }
    }
  }
}

public struct CheatEntry: Codable, Equatable, Identifiable, Sendable {
  public let id: UUID
  public var name: String
  public var format: CheatFormat
  public var code: String
  public var enabled: Bool

  public init(
    id: UUID = UUID(), name: String, format: CheatFormat = .auto, code: String,
    enabled: Bool = true
  ) {
    self.id = id
    self.name = name
    self.format = format
    self.code = code
    self.enabled = enabled
  }

  public var lines: [String] {
    code.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }
}

public struct CheatLibrary: Codable, Equatable, Sendable {
  public var version: Int
  public var enabled: Bool
  public var entries: [CheatEntry]

  public init(version: Int = 1, enabled: Bool = true, entries: [CheatEntry] = []) {
    self.version = version
    self.enabled = enabled
    self.entries = entries
  }

  public var enabledEntryCount: Int {
    entries.filter(\.enabled).count
  }

  public var activeCount: Int {
    enabled ? enabledEntryCount : 0
  }
}

public enum CheatValidationError: LocalizedError, Equatable, Sendable {
  case emptyCode
  case unsupportedFormat(CheatFormat, CheatPlatform)
  case invalidLine(index: Int, line: String)

  public var errorDescription: String? {
    switch self {
    case .emptyCode:
      return "Enter at least one cheat code line."
    case .unsupportedFormat(let format, let platform):
      return "\(format.title) codes aren’t supported on \(platform.displayName)."
    case .invalidLine(let index, let line):
      let preview = line.count > 24 ? String(line.prefix(24)) + "…" : line
      return "Line \(index + 1) isn’t a valid code (“\(preview)”). Check the code or try another format."
    }
  }
}

public enum CheatCodeParser {
  private static func isHex(_ s: Substring) -> Bool {
    !s.isEmpty && s.unicodeScalars.allSatisfy {
      (48...57).contains($0.value) || (65...70).contains($0.value)
    }
  }

  private static func isHex(_ s: String) -> Bool { isHex(s[...]) }

  /// Splits pasted cheat text into canonical uppercase lines accepted by mGBA.
  public static func normalize(
    _ raw: String, platform: CheatPlatform, format: CheatFormat
  ) throws -> [String] {
    guard platform.supportedFormats.contains(format) else {
      throw CheatValidationError.unsupportedFormat(format, platform)
    }
    var lines: [String] = []
    let cleaned = raw
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")

    for rawLine in cleaned.split(separator: "\n", omittingEmptySubsequences: true) {
      let base = rawLine
        .replacingOccurrences(of: "+", with: " ")
        .uppercased()
      let prepared = platform.isGBA ? base.replacingOccurrences(of: "-", with: " ") : base
      let tokens = prepared.split(whereSeparator: \.isWhitespace).map(String.init)
      guard !tokens.isEmpty else { continue }
      var i = 0
      while i < tokens.count {
        let token = tokens[i]
        if platform.isGBA {
          if token.contains(":") {
            lines.append(token)
            i += 1
          } else if token.count == 16 && isHex(token) {
            let mid = token.index(token.startIndex, offsetBy: 8)
            lines.append("\(token[..<mid]) \(token[mid...])")
            i += 1
          } else if token.count == 12 && isHex(token) {
            let mid = token.index(token.startIndex, offsetBy: 8)
            lines.append("\(token[..<mid]) \(token[mid...])")
            i += 1
          } else if token.count == 8 && isHex(token), i + 1 < tokens.count,
            (tokens[i + 1].count == 8 || tokens[i + 1].count == 4), isHex(tokens[i + 1])
          {
            lines.append("\(token) \(tokens[i + 1])")
            i += 2
          } else {
            lines.append(tokens[i...].joined(separator: " "))
            break
          }
        } else {
          if token.contains("-") {
            lines.append(token)
            i += 1
          } else if token.count == 8 && isHex(token) {
            lines.append(token)
            i += 1
          } else if token.count == 9 && isHex(token) {
            let a = token.index(token.startIndex, offsetBy: 3)
            let b = token.index(a, offsetBy: 3)
            lines.append("\(token[..<a])-\(token[a..<b])-\(token[b...])")
            i += 1
          } else if token.count == 6 && isHex(token) {
            let a = token.index(token.startIndex, offsetBy: 3)
            lines.append("\(token[..<a])-\(token[a...])")
            i += 1
          } else if token.count == 4 && isHex(token), i + 1 < tokens.count,
            tokens[i + 1].count == 4 && isHex(tokens[i + 1])
          {
            lines.append(token + tokens[i + 1])
            i += 2
          } else {
            lines.append(tokens[i...].joined(separator: " "))
            break
          }
        }
      }
    }

    guard !lines.isEmpty else { throw CheatValidationError.emptyCode }
    for (index, line) in lines.enumerated() {
      guard isValidSyntax(line, platform: platform, format: format) else {
        throw CheatValidationError.invalidLine(index: index, line: line)
      }
    }
    return lines
  }

  public static func isValidSyntax(
    _ line: String, platform: CheatPlatform, format: CheatFormat
  ) -> Bool {
    if platform.isGBA {
      func isPair(_ secondLength: Int) -> Bool {
        let parts = line.split(separator: " ", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[0].count == 8 && parts[1].count == secondLength
          && isHex(parts[0]) && isHex(parts[1])
      }
      func isRaw() -> Bool {
        let parts = line.split(separator: ":", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[0].count == 8
          && (parts[1].count == 2 || parts[1].count == 4 || parts[1].count == 8)
          && isHex(parts[0]) && isHex(parts[1])
      }
      switch format {
      case .auto: return isPair(8) || isPair(4) || isRaw()
      case .gameShark, .actionReplay: return isPair(8)
      case .codeBreaker: return isPair(4)
      case .raw: return isRaw()
      case .gameGenie: return false
      }
    } else {
      func isGameShark() -> Bool { line.count == 8 && isHex(line) }
      func isGameGenie() -> Bool {
        let parts = line.split(separator: "-", omittingEmptySubsequences: false)
        return (parts.count == 2 || parts.count == 3)
          && parts.allSatisfy { $0.count == 3 && isHex($0) }
      }
      func isGBCodeBreaker() -> Bool {
        let parts = line.split(separator: "-", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[0].count == 6 && parts[1].count == 2
          && isHex(parts[0]) && isHex(parts[1])
      }
      switch format {
      case .auto: return isGameShark() || isGameGenie() || isGBCodeBreaker()
      case .gameShark: return isGameShark()
      case .gameGenie: return isGameGenie()
      case .actionReplay, .codeBreaker, .raw: return false
      }
    }
  }
}

public struct CheatStore: Sendable {
  public static let didChangeNotification = Notification.Name("CheatStore.didChange")

  public enum Failure: LocalizedError, Equatable, Sendable {
    case invalidDigest
    case unsafePath
    case corrupted

    public var errorDescription: String? {
      switch self {
      case .invalidDigest: "Couldn’t match cheats to this cartridge."
      case .unsafePath: "This cheats location isn’t a regular local folder or file."
      case .corrupted: "Saved cheats couldn’t be read."
      }
    }
  }

  public let directory: URL
  public let digest: String

  private var folder: URL { directory.appendingPathComponent("Cheats", isDirectory: true) }
  public var file: URL { folder.appendingPathComponent(digest + ".json") }

  public init(directory: URL, digest: String) throws {
    guard Self.isDigest(digest) else { throw Failure.invalidDigest }
    self.directory = directory
    self.digest = digest
  }

  private static func isDigest(_ value: String) -> Bool {
    value.utf8.count == 40
      && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
  }

  private static func verifyRegularOrMissing(_ url: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: url.path) else { return }
    let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
    guard values.isSymbolicLink != true, values.isRegularFile == true else {
      throw Failure.unsafePath
    }
  }

  private static func verifyDirectoryOrMissing(_ url: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: url.path) else { return }
    let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
    guard values.isSymbolicLink != true, values.isDirectory == true else {
      throw Failure.unsafePath
    }
  }

  public func load() throws -> CheatLibrary {
    try Self.verifyDirectoryOrMissing(folder)
    guard FileManager.default.fileExists(atPath: file.path) else { return CheatLibrary() }
    try Self.verifyRegularOrMissing(file)
    let data = try Data(contentsOf: file)
    guard let decoded = try? JSONDecoder().decode(CheatLibrary.self, from: data),
      decoded.version == 1
    else { throw Failure.corrupted }
    return decoded
  }

  public func save(_ library: CheatLibrary) throws {
    let fm = FileManager.default
    try Self.verifyDirectoryOrMissing(folder)
    if library.entries.isEmpty && library.enabled {
      if fm.fileExists(atPath: file.path) {
        try Self.verifyRegularOrMissing(file)
        try fm.removeItem(at: file)
      }
      NotificationCenter.default.post(name: Self.didChangeNotification, object: digest)
      return
    }
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try Self.verifyRegularOrMissing(file)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(library)
    try data.write(to: file, options: .atomic)
    NotificationCenter.default.post(name: Self.didChangeNotification, object: digest)
  }

  public static func hasActiveCheats(directory: URL, digest: String) -> Bool {
    guard let store = try? CheatStore(directory: directory, digest: digest),
      let library = try? store.load()
    else { return false }
    return library.activeCount > 0
  }

  /// Normalizes and validates code lines against both strict syntax and mGBA's cheat parser.
  public static func validate(
    rawCode: String, platform: CheatPlatform, format: CheatFormat,
    priorEntries: [CheatEntry] = []
  ) throws -> [String] {
    let lines = try CheatCodeParser.normalize(rawCode, platform: platform, format: format)
    #if canImport(CartridgeCore)
      let rejected = validateWithCore(
        lines: lines, platform: platform, format: format, priorEntries: priorEntries)
      if rejected >= 0 {
        let index = min(Int(rejected), lines.count - 1)
        throw CheatValidationError.invalidLine(index: index, line: lines[index])
      }
    #endif
    return lines
  }

  #if canImport(CartridgeCore)
    private static func withCStrings<R>(
      _ strings: [String], _ body: (UnsafePointer<UnsafePointer<CChar>?>, Int) -> R
    ) -> R {
      let copies = strings.map { strdup($0) }
      defer { for copy in copies { free(copy) } }
      let pointers = copies.map { UnsafePointer<CChar>($0) }
      return pointers.withUnsafeBufferPointer { buffer in
        body(buffer.baseAddress!, buffer.count)
      }
    }

    private static func validateWithCore(
      lines: [String], platform: CheatPlatform, format: CheatFormat,
      priorEntries: [CheatEntry]
    ) -> Int32 {
      var priorBuffers: [[UnsafeMutablePointer<CChar>?]] = []
      var priorPointerArrays: [[UnsafePointer<CChar>?]] = []
      for entry in priorEntries where entry.enabled {
        let entryLines = entry.lines
        guard !entryLines.isEmpty else { continue }
        let copies = entryLines.map { strdup($0) }
        priorBuffers.append(copies)
        priorPointerArrays.append(copies.map { UnsafePointer<CChar>($0) })
      }
      defer {
        for group in priorBuffers {
          for ptr in group { free(ptr) }
        }
      }

      let enabledPrior = priorEntries.filter { $0.enabled && !$0.lines.isEmpty }
      return withCStrings(lines) { targetPtr, targetCount in
        var target = GameCheatSpec(
          lines: targetPtr, lineCount: targetCount,
          format: GameCheatFormat(rawValue: format.coreValue))

        // Pin all prior pointer buffers while calling into C.
        var specs: [GameCheatSpec] = []
        specs.reserveCapacity(priorPointerArrays.count)
        var rawArrays: [UnsafeMutableBufferPointer<UnsafePointer<CChar>?>] = []
        rawArrays.reserveCapacity(priorPointerArrays.count)
        defer { for array in rawArrays { array.deallocate() } }

        for (index, pointers) in priorPointerArrays.enumerated() {
          let buf = UnsafeMutableBufferPointer<UnsafePointer<CChar>?>.allocate(
            capacity: pointers.count)
          _ = buf.initialize(from: pointers)
          rawArrays.append(buf)
          specs.append(
            GameCheatSpec(
              lines: UnsafePointer(buf.baseAddress), lineCount: buf.count,
              format: GameCheatFormat(rawValue: enabledPrior[index].format.coreValue)))
        }

        if specs.isEmpty {
          return gameCheatValidate(platform.isGBA, nil, 0, &target)
        }
        return specs.withUnsafeBufferPointer { priorBuf in
          gameCheatValidate(platform.isGBA, priorBuf.baseAddress, priorBuf.count, &target)
        }
      }
    }

    public struct ApplyReport: Equatable, Sendable {
      public let appliedCount: Int
      public let failedIDs: [UUID]

      public init(appliedCount: Int, failedIDs: [UUID]) {
        self.appliedCount = appliedCount
        self.failedIDs = failedIDs
      }
    }

    /// Replaces all cheats on the currently booted mCore with the given library and
    /// reports any enabled entries rejected by the core.
    @MainActor @discardableResult
    public static func applyToActiveCoreDetailed(_ library: CheatLibrary) -> ApplyReport {
      gameCheatsClear()
      guard library.enabled else { return ApplyReport(appliedCount: 0, failedIDs: []) }
      var applied = 0
      var failed: [UUID] = []
      for entry in library.entries where entry.enabled {
        let lines = entry.lines
        guard !lines.isEmpty else { continue }
        let ok = entry.name.withCString { namePtr in
          withCStrings(lines) { linePtrs, count in
            gameCheatAdd(
              namePtr, linePtrs, count, GameCheatFormat(rawValue: entry.format.coreValue), true)
          }
        }
        if ok {
          applied += 1
        } else {
          failed.append(entry.id)
        }
      }
      return ApplyReport(appliedCount: applied, failedIDs: failed)
    }

    /// Replaces all cheats on the currently booted mCore with the given library.
    @MainActor @discardableResult
    public static func applyToActiveCore(_ library: CheatLibrary) -> Int {
      applyToActiveCoreDetailed(library).appliedCount
    }

    /// Loads this cartridge's saved cheats and applies them to the active mCore.
    /// Never prevents a cartridge from booting if the cheats file is missing or unreadable.
    @MainActor @discardableResult
    public func applyToActiveCore() -> Int {
      do {
        return Self.applyToActiveCore(try load())
      } catch {
        NSLog("Couldn’t load cheats for %@: %@", digest, error.localizedDescription)
        gameCheatsClear()
        return 0
      }
    }
  #endif
}
