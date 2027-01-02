import Foundation

/// Universal localization engine shared across the console shell and all game packages.
///
/// Language packs are JSON files loaded from:
/// 1. Bundled `Localization/*.json` inside the app bundle (built-in packs).
/// 2. User-imported `Library/Application Support/Languages/*.json` (external packs,
///    which can add new languages or override bundled translations).
///
/// All hot-path lookups (`ui`, `term`, `text`, `paragraph`) are O(1) hash/cache-backed
/// so 60fps HUD updates incur negligible overhead even with 20,000+ game dialogue entries.
public final class I18n: @unchecked Sendable {
  public static let shared = I18n()
  public static let didChangeNotification = Notification.Name("superdream.i18n.didChange")

  public struct PackInfo: Identifiable, Equatable, Sendable {
    public let code: String
    public let nativeName: String
    public let englishName: String
    public let isCJK: Bool
    public let isExternal: Bool
    public var id: String { code }
  }

  public enum ImportError: LocalizedError {
    case unreadable
    case invalidSchema
    case unsupportedCode

    public var errorDescription: String? {
      switch self {
      case .unreadable: return I18n.ui("Could not read the selected language file.")
      case .invalidSchema: return I18n.ui("Invalid language pack JSON format (expected schema 1).")
      case .unsupportedCode: return I18n.ui("Language pack is missing a valid language code.")
      }
    }
  }

  private struct RawTemplate: Decodable {
    let pattern: String
    let replace: String
    let args: [String]?
    let prefix: String?
    let anchor: String?
  }

  private struct RawGamePack: Decodable {
    let ui: [String: String]?
    let species: [String: String]?
    let moves: [String: String]?
    let items: [String: String]?
    let abilities: [String: String]?
    let types: [String: String]?
    let natures: [String: String]?
    let places: [String: String]?
    let trainers: [String: String]?
    let stats: [String: String]?
    let statuses: [String: String]?
    let opening: [String: String]?
    let exact: [String: String]?
    let hashes: [String: String]?
    let templates: [RawTemplate]?
  }

  private struct RawPack: Decodable {
    let schema: Int
    let code: String
    let nativeName: String
    let englishName: String?
    let isCJK: Bool?
    let ui: [String: String]?
    let games: [String: RawGamePack]?
  }

  private final class CompiledTemplate {
    let regex: NSRegularExpression
    let replace: String
    let args: [String]
    let bucket: String
    let anchor: String?
    let specificity: Int
    init?(raw: RawTemplate) {
      guard let regex = try? NSRegularExpression(pattern: raw.pattern, options: [.caseInsensitive])
      else { return nil }
      self.regex = regex
      self.replace = raw.replace
      self.args = raw.args ?? []
      // Measure literal specificity (non-whitespace literal chars minus wildcard penalty)
      // so specific sentences ("used X to get pumped!") ALWAYS beat shorter generic ones
      // ("used X!"), while split-wildcard duplicates ("(.+?) (.+?) used (.+?)!") never
      // shadow clean single-capture patterns ("(.+?) used (.+?)!").
      let captureCount = raw.pattern.components(separatedBy: "(").count - 1
      let stripped = raw.pattern
        .replacingOccurrences(of: "(.+?)", with: "")
        .replacingOccurrences(of: "(.+)", with: "")
        .replacingOccurrences(of: "(.*?)", with: "")
        .replacingOccurrences(of: "(\\d+)", with: "")
        .replacingOccurrences(of: "\\", with: "")
        .replacingOccurrences(of: "^", with: "")
        .replacingOccurrences(of: "$", with: "")
      let nonSpaceLiterals = stripped.filter { !$0.isWhitespace }.count
      self.specificity = nonSpaceLiterals * 3 - captureCount * 2 + (raw.pattern.contains("{PLAYER}") ? 40 : 0)
      if let p = raw.prefix, !p.isEmpty {
        if p == "*" {
          self.bucket = "*"
        } else {
          let norm = CompiledGamePack.normSentence(p)
          self.bucket = norm.count >= 3 ? String(norm.prefix(4)) : "*"
        }
      } else {
        self.bucket = Self.deriveBucket(from: raw.pattern)
      }
      if let a = raw.anchor, !a.isEmpty {
        let cleaned = CompiledGamePack.normSentence(a.replacingOccurrences(of: "\\", with: ""))
        self.anchor = cleaned.isEmpty ? nil : cleaned
      } else {
        self.anchor = nil
      }
    }

    private static func deriveBucket(from pattern: String) -> String {
      guard pattern.hasPrefix("^") else { return "*" }
      var literal = ""
      var escaped = false
      for ch in pattern.dropFirst() {
        if escaped {
          literal.append(ch)
          escaped = false
          continue
        }
        if ch == "\\" {
          escaped = true
          continue
        }
        if "(.+*?[]{}|^$".contains(ch) { break }
        literal.append(ch)
        if literal.count >= 4 { break }
      }
      let norm = CompiledGamePack.normSentence(literal)
      return norm.count >= 3 ? String(norm.prefix(4)) : "*"
    }
  }

  private final class CompiledGamePack {
    let uiExact: [String: String]
    let uiLower: [String: String]
    let terms: [String: [String: String]]
    let exact: [String: String]
    let exactNorm: [String: String]
    let hashes: [String: String]
    let indexedTemplates: [String: [CompiledTemplate]]
    let wildcardTemplates: [CompiledTemplate]

    init(_ raw: RawGamePack) {
      var uExact = [String: String]()
      var uLower = [String: String]()
      for (k, v) in raw.ui ?? [:] {
        uExact[k] = v
        uLower[Self.normKey(k)] = v
      }
      uiExact = uExact
      uiLower = uLower

      var t = [String: [String: String]]()
      func loadCategory(_ name: String, _ dict: [String: String]?) {
        guard let dict else { return }
        var map = [String: String](minimumCapacity: dict.count)
        for (k, v) in dict {
          map[Self.normKey(k)] = v
        }
        t[name] = map
      }
      loadCategory("species", raw.species)
      loadCategory("moves", raw.moves)
      loadCategory("items", raw.items)
      loadCategory("abilities", raw.abilities)
      loadCategory("types", raw.types)
      loadCategory("natures", raw.natures)
      loadCategory("places", raw.places)
      loadCategory("trainers", raw.trainers)
      loadCategory("stats", raw.stats)
      loadCategory("statuses", raw.statuses)
      terms = t

      var ex = [String: String]()
      var exNorm = [String: String]()
      for source in [raw.opening, raw.exact] {
        for (k, v) in source ?? [:] {
          ex[k] = v
          exNorm[Self.normSentence(k)] = v
        }
      }
      exact = ex
      exactNorm = exNorm
      hashes = raw.hashes ?? [:]

      var idx = [String: [CompiledTemplate]]()
      var wild = [CompiledTemplate]()
      for rawTpl in raw.templates ?? [] {
        guard let tpl = CompiledTemplate(raw: rawTpl) else { continue }
        if tpl.bucket == "*" {
          wild.append(tpl)
        } else {
          idx[tpl.bucket, default: []].append(tpl)
        }
      }
      // Sort every bucket by descending literal specificity so specific patterns
      // always match before generic wildcards (preserving relative order on ties).
      for (k, list) in idx {
        idx[k] = list.sorted { $0.specificity > $1.specificity }
      }
      indexedTemplates = idx
      wildcardTemplates = wild.sorted { $0.specificity > $1.specificity }
    }

    static func normKey(_ s: String) -> String {
      s.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "‘", with: "'")
        .replacingOccurrences(of: "POKé", with: "POKE")
        .replacingOccurrences(of: "Poké", with: "Poke")
        .replacingOccurrences(of: "POKÉ", with: "POKE")
        .replacingOccurrences(of: "é", with: "e")
        .replacingOccurrences(of: "É", with: "E")
        .replacingOccurrences(of: "₽", with: "¥")
        .replacingOccurrences(of: "$", with: "¥")
        .lowercased()
    }

    static func normSentence(_ s: String) -> String {
      let cleaned = s
        .replacingOccurrences(of: "\r\n", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "‘", with: "'")
        .replacingOccurrences(of: "“", with: "\"")
        .replacingOccurrences(of: "”", with: "\"")
        .replacingOccurrences(of: "…", with: "...")
        .replacingOccurrences(of: "POKé", with: "POKE")
        .replacingOccurrences(of: "Poké", with: "Poke")
        .replacingOccurrences(of: "POKÉ", with: "POKE")
        .replacingOccurrences(of: "é", with: "e")
        .replacingOccurrences(of: "É", with: "E")
        .replacingOccurrences(of: "₽", with: "¥")
        .replacingOccurrences(of: "$", with: "¥")
      let collapsed = cleaned.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
      return collapsed.lowercased()
    }

    static func fnv1a64Hex(_ s: String) -> String {
      var hash: UInt64 = 14_695_981_039_346_656_037
      for byte in s.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 1_099_511_628_211
      }
      return String(format: "%016llx", hash)
    }
  }

  private final class CompiledPack {
    let info: PackInfo
    let ui: [String: String]
    let uiLower: [String: String]
    let games: [String: CompiledGamePack]

    init(raw: RawPack, isExternal: Bool) {
      info = PackInfo(
        code: raw.code,
        nativeName: raw.nativeName,
        englishName: raw.englishName ?? raw.nativeName,
        isCJK: raw.isCJK ?? (raw.code.hasPrefix("zh") || raw.code.hasPrefix("ja") || raw.code.hasPrefix("ko")),
        isExternal: isExternal
      )
      ui = raw.ui ?? [:]
      var lower = [String: String]()
      for (k, v) in ui {
        lower[CompiledGamePack.normKey(k)] = v
      }
      uiLower = lower
      var g = [String: CompiledGamePack]()
      for (name, gamePack) in raw.games ?? [:] {
        g[name.lowercased()] = CompiledGamePack(gamePack)
      }
      games = g
    }
  }

  private let lock = NSLock()
  private static let preferenceKey = "appLanguage"
  private var packs: [String: CompiledPack] = [:]
  private var selected: String = "auto"
  private var activePack: CompiledPack?
  private var textCache: [String: String] = [:]
  private let maxCacheEntries = 4096

  public static var externalDirectory: URL {
    URL.applicationSupportDirectory.appendingPathComponent("Languages", isDirectory: true)
  }

  private init() {
    selected = UserDefaults.standard.string(forKey: Self.preferenceKey) ?? "auto"
    reloadLocked()
  }

  public var selectedCode: String {
    lock.lock()
    defer { lock.unlock() }
    return selected
  }

  public var activeCode: String {
    lock.lock()
    defer { lock.unlock() }
    return activePack?.info.code ?? "en"
  }

  public var isEnglish: Bool {
    activeCode == "en"
  }

  public var isCJK: Bool {
    lock.lock()
    defer { lock.unlock() }
    return activePack?.info.isCJK ?? false
  }

  public var availablePacks: [PackInfo] {
    lock.lock()
    defer { lock.unlock() }
    var list: [PackInfo] = [
      PackInfo(code: "en", nativeName: "English", englishName: "English", isCJK: false, isExternal: false)
    ]
    let others = packs.values.map(\.info).sorted {
      if $0.code == "zh-Hans" { return true }
      if $1.code == "zh-Hans" { return false }
      return $0.code < $1.code
    }
    list.append(contentsOf: others)
    return list
  }

  public func setLanguage(_ code: String) {
    lock.lock()
    selected = code
    UserDefaults.standard.set(code, forKey: Self.preferenceKey)
    resolveActiveLocked()
    textCache.removeAll(keepingCapacity: true)
    lock.unlock()
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
  }

  public func reload() {
    lock.lock()
    reloadLocked()
    lock.unlock()
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
  }

  private static let maxImportBytes = 32 << 20

  @discardableResult
  public func importPack(from url: URL) throws -> PackInfo {
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
    if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
      let fileSize = values.fileSize, fileSize > Self.maxImportBytes
    {
      throw ImportError.unreadable
    }
    guard let handle = try? FileHandle(forReadingFrom: url) else {
      throw ImportError.unreadable
    }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: Self.maxImportBytes + 1),
      !data.isEmpty, data.count <= Self.maxImportBytes
    else {
      throw ImportError.unreadable
    }
    guard let raw = try? JSONDecoder().decode(RawPack.self, from: data), raw.schema == 1 else {
      throw ImportError.invalidSchema
    }
    let code = raw.code.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !code.isEmpty, code.count <= 24,
      code.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
      code != "auto", code != "en"
    else {
      throw ImportError.unsupportedCode
    }
    let dir = Self.externalDirectory
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let dest = dir.appendingPathComponent(code + ".json")
    try data.write(to: dest, options: .atomic)

    lock.lock()
    let compiled = CompiledPack(raw: raw, isExternal: true)
    packs[code] = compiled
    selected = code
    UserDefaults.standard.set(code, forKey: Self.preferenceKey)
    resolveActiveLocked()
    textCache.removeAll(keepingCapacity: true)
    let info = compiled.info
    lock.unlock()

    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
    return info
  }

  public func removeExternalPack(_ code: String) {
    let file = Self.externalDirectory.appendingPathComponent(code + ".json")
    try? FileManager.default.removeItem(at: file)
    lock.lock()
    if selected == code {
      selected = "auto"
      UserDefaults.standard.set("auto", forKey: Self.preferenceKey)
    }
    reloadLocked()
    lock.unlock()
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
  }

  private func reloadLocked() {
    packs.removeAll()
    textCache.removeAll(keepingCapacity: true)
    if let bundledDir = Bundle.main.url(forResource: "Localization", withExtension: nil) {
      loadDirectoryLocked(bundledDir, isExternal: false)
    }
    loadDirectoryLocked(Self.externalDirectory, isExternal: true)
    resolveActiveLocked()
  }

  private func loadDirectoryLocked(_ dir: URL, isExternal: Bool) {
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    else { return }
    let decoder = JSONDecoder()
    for file in files where file.pathExtension.lowercased() == "json" {
      let base = file.deletingPathExtension().lastPathComponent
      if base == "template" { continue }
      guard let data = try? Data(contentsOf: file),
        let raw = try? decoder.decode(RawPack.self, from: data),
        raw.schema == 1, !raw.code.isEmpty, raw.code != "en", raw.code != "auto"
      else { continue }
      packs[raw.code] = CompiledPack(raw: raw, isExternal: isExternal)
    }
  }

  private func resolveActiveLocked() {
    if selected == "en" {
      activePack = nil
      return
    }
    if selected != "auto" {
      activePack = packs[selected]
      return
    }
    for pref in Locale.preferredLanguages {
      if let exact = packs[pref] {
        activePack = exact
        return
      }
      let lower = pref.lowercased()
      if lower.hasPrefix("zh-hans") || lower.hasPrefix("zh-cn") || lower.hasPrefix("zh-sg") {
        if let p = packs["zh-Hans"] { activePack = p; return }
      }
      if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") {
        if let p = packs["zh-Hant"] ?? packs["zh-Hans"] { activePack = p; return }
      }
      if let primary = lower.split(separator: "-").first.map(String.init) {
        if let p = packs[primary] { activePack = p; return }
        if primary == "zh", let p = packs["zh-Hans"] { activePack = p; return }
      }
    }
    activePack = nil
  }

  // MARK: - Translation APIs

  public static func ui(_ key: String) -> String {
    shared.translateUI(key)
  }

  public static func game(_ game: String, ui key: String) -> String {
    shared.translateGameUI(game, key)
  }

  public static func game(_ game: String, term category: String, _ value: String) -> String {
    shared.translateTerm(game, category: category, value: value)
  }

  public static func game(_ game: String, text value: String) -> String {
    shared.translateText(game, raw: value, playerName: "", isGirl: false)
  }

  public static func game(
    _ game: String, paragraph value: String, playerName: String, isGirl: Bool
  ) -> String {
    shared.translateText(game, raw: value, playerName: playerName, isGirl: isGirl)
  }

  private func translateUI(_ key: String) -> String {
    lock.lock()
    defer { lock.unlock() }
    guard let pack = activePack else { return key }
    if let direct = pack.ui[key] { return direct }
    if let lower = pack.uiLower[CompiledGamePack.normKey(key)] { return lower }
    return key
  }

  private func translateGameUI(_ game: String, _ key: String) -> String {
    lock.lock()
    defer { lock.unlock() }
    guard let pack = activePack else { return key }
    if let gp = pack.games[game.lowercased()] {
      if let direct = gp.uiExact[key] { return direct }
      if let lower = gp.uiLower[CompiledGamePack.normKey(key)] { return lower }
      if let ex = gp.exact[key] { return ex }
      let norm = CompiledGamePack.normSentence(key)
      if let exN = gp.exactNorm[norm] { return exN }
      if let h = gp.hashes[CompiledGamePack.fnv1a64Hex(norm)] { return h }
    }
    if let direct = pack.ui[key] { return direct }
    if let lower = pack.uiLower[CompiledGamePack.normKey(key)] { return lower }
    return key
  }

  private func translateTerm(_ game: String, category: String, value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return value }
    lock.lock()
    defer { lock.unlock() }
    guard let gp = activePack?.games[game.lowercased()] else { return value }
    return lookupTermLocked(gp, category: category, value: trimmed)
  }

  private func lookupTermLocked(_ gp: CompiledGamePack, category: String, value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return value }
    var core = trimmed
    var suffix = ""
    if core.hasSuffix(" ♂") || core.hasSuffix(" ♀") {
      suffix = String(core.suffix(2))
      core = String(core.dropLast(2))
    }
    if let dict = gp.terms[category], let hit = dict[CompiledGamePack.normKey(core)] {
      return hit + suffix
    }
    if category == "any" {
      for cat in ["species", "moves", "items", "abilities", "places", "types", "natures", "trainers", "stats", "statuses"] {
        if let dict = gp.terms[cat], let hit = dict[CompiledGamePack.normKey(core)] {
          return hit + suffix
        }
      }
      if let uiHit = gp.uiLower[CompiledGamePack.normKey(core)] {
        return uiHit + suffix
      }
      // Route N inside generic placeholders
      let upper = core.uppercased()
      if upper.hasPrefix("ROUTE "), let num = Int(upper.dropFirst(6).trimmingCharacters(in: .whitespaces)) {
        if let fmt = gp.uiLower["route_format"] {
          return fmt.replacingOccurrences(of: "{1}", with: String(num)) + suffix
        }
      }
      // Plural items (e.g. "POTIONs", "POKé BALLs")
      if core.count > 3 && (core.hasSuffix("s") || core.hasSuffix("S")) {
        let singular = String(core.dropLast())
        if let hit = gp.terms["items"]?[CompiledGamePack.normKey(singular)] {
          return hit + suffix
        }
      }
      // Enemy / wild Pokémon prefixes inside generic "any" templates (e.g. battle messages)
      let lowerAny = core.lowercased()
      if lowerAny.hasPrefix("foe ") {
        let sub = String(core.dropFirst(4))
        let translated = lookupTermLocked(gp, category: "species", value: sub)
        let prefix = gp.uiLower["foe_prefix"] ?? "敌方的"
        return prefix + translated + suffix
      } else if lowerAny.hasPrefix("the wild ") {
        let sub = String(core.dropFirst(9))
        let translated = lookupTermLocked(gp, category: "species", value: sub)
        if translated != sub {
          let prefix = gp.uiLower["wild_prefix"] ?? "野生的"
          return prefix + translated + suffix
        }
      } else if lowerAny.hasPrefix("wild ") {
        let sub = String(core.dropFirst(5))
        let translated = lookupTermLocked(gp, category: "species", value: sub)
        if translated != sub {
          let prefix = gp.uiLower["wild_prefix"] ?? "野生的"
          return prefix + translated + suffix
        }
      }
      // Compound "<TRAINER_CLASS> <TRAINER_NAME>" (e.g. "YOUNGSTER CALVIN", "PKMN TRAINER MAY")
      if let trainers = gp.terms["trainers"], core.contains(" "), !core.contains("."), !core.contains("!"), !core.contains("?") {
        let words = core.split(separator: " ").map(String.init)
        if words.count >= 2 && words.count <= 4 {
          for split in stride(from: words.count - 1, through: 1, by: -1) {
            let lhs = words[..<split].joined(separator: " ")
            let rhs = words[split...].joined(separator: " ")
            if let lHit = trainers[CompiledGamePack.normKey(lhs)],
               let rHit = trainers[CompiledGamePack.normKey(rhs)] {
              return lHit + " " + rHit + suffix
            }
          }
        }
      }
    }
    if category == "species" {
      let lower = core.lowercased()
      if lower.hasPrefix("foe ") {
        let sub = String(core.dropFirst(4))
        let translated = lookupTermLocked(gp, category: "species", value: sub)
        if translated != sub {
          let prefix = gp.uiLower["foe_prefix"] ?? "敌方的"
          return prefix + translated + suffix
        }
      } else if lower.hasPrefix("the wild ") {
        let sub = String(core.dropFirst(9))
        let translated = lookupTermLocked(gp, category: "species", value: sub)
        if translated != sub {
          let prefix = gp.uiLower["wild_prefix"] ?? "野生的"
          return prefix + translated + suffix
        }
      } else if lower.hasPrefix("wild ") {
        let sub = String(core.dropFirst(5))
        let translated = lookupTermLocked(gp, category: "species", value: sub)
        if translated != sub {
          let prefix = gp.uiLower["wild_prefix"] ?? "野生的"
          return prefix + translated + suffix
        }
      }
      if let tr = gp.terms["trainers"]?[CompiledGamePack.normKey(core)] {
        return tr + suffix
      }
      if let trainers = gp.terms["trainers"], core.contains(" "), !core.contains("."), !core.contains("!"), !core.contains("?") {
        let words = core.split(separator: " ").map(String.init)
        if words.count >= 2 && words.count <= 4 {
          for split in stride(from: words.count - 1, through: 1, by: -1) {
            let lhs = words[..<split].joined(separator: " ")
            let rhs = words[split...].joined(separator: " ")
            if let lHit = trainers[CompiledGamePack.normKey(lhs)],
               let rHit = trainers[CompiledGamePack.normKey(rhs)] {
              return lHit + " " + rHit + suffix
            }
          }
        }
      }
    }
    if category == "trainers", let trainers = gp.terms["trainers"], core.contains(" "), !core.contains("."), !core.contains("!"), !core.contains("?") {
      let words = core.split(separator: " ").map(String.init)
      if words.count >= 2 && words.count <= 4 {
        for split in stride(from: words.count - 1, through: 1, by: -1) {
          let lhs = words[..<split].joined(separator: " ")
          let rhs = words[split...].joined(separator: " ")
          if let lHit = trainers[CompiledGamePack.normKey(lhs)] {
            if let rHit = trainers[CompiledGamePack.normKey(rhs)] {
              return lHit + " " + rHit + suffix
            }
            // Allow single capitalized name after known trainer class (e.g. "YOUNGSTER JOEY")
            if words.count - split == 1 {
              return lHit + " " + rhs + suffix
            }
          }
        }
      }
    }
    if category == "places" {
      let upper = core.uppercased()
      if upper.hasPrefix("ROUTE "), let num = Int(upper.dropFirst(6).trimmingCharacters(in: .whitespaces)) {
        if let fmt = gp.uiLower["route_format"] {
          return fmt.replacingOccurrences(of: "{1}", with: String(num))
        }
      }
    }
    if category == "items" {
      let upper = core.uppercased()
      if (upper.hasPrefix("TM") || upper.hasPrefix("HM")), upper.count >= 4 {
        let prefix = String(upper.prefix(2))
        let rest = String(upper.dropFirst(2))
        if rest.allSatisfy(\.isNumber) {
          let label = prefix == "TM" ? (gp.uiLower["tm_prefix"] ?? "招式学习器") : (gp.uiLower["hm_prefix"] ?? "秘传学习器")
          return label + rest
        }
      }
    }
    return value
  }

  private func translateText(
    _ game: String, raw: String, playerName: String, isGirl: Bool
  ) -> String {
    guard !raw.isEmpty else { return raw }
    lock.lock()
    defer { lock.unlock() }
    guard let gp = activePack?.games[game.lowercased()] else { return raw }
    let cacheKey = game + "\u{1f}" + playerName + "\u{1f}" + (isGirl ? "1" : "0") + "\u{1f}" + raw
    if let cached = textCache[cacheKey] { return cached }
    let translated = translateWithPlaceholdersLocked(
      gp, raw: raw, playerName: playerName, isGirl: isGirl)
    let finalized = finalizePlaceholdersLocked(
      gp, text: translated, playerName: playerName, isGirl: isGirl)
    if textCache.count >= maxCacheEntries { textCache.removeAll(keepingCapacity: true) }
    textCache[cacheKey] = finalized
    return finalized
  }

  private func finalizePlaceholdersLocked(
    _ gp: CompiledGamePack, text: String, playerName: String, isGirl: Bool
  ) -> String {
    guard text.contains("{") else { return text }
    let pName = playerName.isEmpty ? (gp.uiLower["player"] ?? "玩家") : playerName
    let rivalKey = isGirl ? "brendan" : "may"
    let rName = gp.terms["trainers"]?[rivalKey] ?? (isGirl ? "BRENDAN" : "MAY")
    return text
      .replacingOccurrences(of: "{PLAYER}", with: pName)
      .replacingOccurrences(of: "{RIVAL}", with: rName)
      .replacingOccurrences(of: "{KUN}", with: "")
  }

  private static func replaceWordBoundary(_ text: String, word: String, with token: String) -> String {
    guard !word.isEmpty else { return text }
    let escaped = NSRegularExpression.escapedPattern(for: word)
    let opts: NSRegularExpression.Options = word.count >= 2 ? [.caseInsensitive] : []
    guard let re = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9])" + escaped + "(?![A-Za-z0-9])", options: opts) else {
      return text
    }
    let ns = text as NSString
    return re.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: token)
  }

  private static func replaceSingleWordOccurrences(_ text: String, word: String, with token: String) -> [String] {
    guard !word.isEmpty else { return [] }
    let escaped = NSRegularExpression.escapedPattern(for: word)
    guard let re = try? NSRegularExpression(pattern: "(?<![A-Za-z0-9])" + escaped + "(?![A-Za-z0-9])") else {
      return []
    }
    let ns = text as NSString
    let matches = re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
    guard matches.count > 1, matches.count <= 4 else { return [] }
    return matches.map { m in
      ns.replacingCharacters(in: m.range, with: token)
    }
  }

  private func translateWithPlaceholdersLocked(
    _ gp: CompiledGamePack, raw: String, playerName: String, isGirl: Bool
  ) -> String {
    // 1. Direct lookup without placeholder substitution (fastest and safe for short player names like "A")
    if let hit = directLookupLocked(gp, raw: raw) { return hit }

    // 2. Build candidate placeholder variants ({PLAYER}, {RIVAL})
    var candidates = [String]()
    let pTrim = playerName.trimmingCharacters(in: .whitespacesAndNewlines)
    let rivalWords = isGirl ? ["BRENDAN", "Brendan"] : ["MAY", "May"]

    if !pTrim.isEmpty {
      let withP = Self.replaceWordBoundary(raw, word: pTrim, with: "{PLAYER}")
      if withP != raw { candidates.append(withP) }
      if pTrim.count <= 2 {
        for single in Self.replaceSingleWordOccurrences(raw, word: pTrim, with: "{PLAYER}") {
          candidates.append(single)
        }
      }
    }

    for rw in rivalWords {
      let withR = Self.replaceWordBoundary(raw, word: rw, with: "{RIVAL}")
      if withR != raw {
        candidates.append(withR)
        if !pTrim.isEmpty {
          let withBoth = Self.replaceWordBoundary(withR, word: pTrim, with: "{PLAYER}")
          if withBoth != withR { candidates.append(withBoth) }
        }
      }
    }

    for cand in candidates {
      if let hit = directLookupLocked(gp, raw: cand) { return hit }
    }

    // 3. Try template matching across raw and placeholder candidates, picking the highest specificity match
    var bestMatch: (output: String, specificity: Int)? = templateLookupLocked(gp, raw: raw)
    for cand in candidates {
      if let m = templateLookupLocked(gp, raw: cand) {
        if bestMatch == nil || m.specificity > bestMatch!.specificity {
          bestMatch = m
        }
      }
    }
    if let bestMatch { return bestMatch.output }

    // 4. Speaker prefix split ("MOM: ..." / "PROF. BIRCH: ...")
    if let colon = raw.prefix(28).firstIndex(of: ":") {
      let speakerRaw = String(raw[..<colon]).trimmingCharacters(in: .whitespaces)
      let bodyStart = raw.index(after: colon)
      let bodyRaw = String(raw[bodyStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
      if !speakerRaw.isEmpty, !bodyRaw.isEmpty {
        let translatedBody = translateWithPlaceholdersLocked(
          gp, raw: bodyRaw, playerName: playerName, isGirl: isGirl)
        let translatedSpeaker = lookupTermLocked(gp, category: "trainers", value: speakerRaw)
        if translatedBody != bodyRaw || translatedSpeaker != speakerRaw {
          let sep = activePack?.info.isCJK == true ? "：" : ": "
          return translatedSpeaker + sep + translatedBody
        }
      }
    }

    // 5. Line-by-line fallback for multi-line messages (e.g., menus, mixed notices)
    if raw.contains("\n") {
      let lines = raw.components(separatedBy: "\n")
      var changed = false
      let mapped = lines.map { line -> String in
        let t = line.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return line }
        if let h = directLookupLocked(gp, raw: t) ?? templateLookupLocked(gp, raw: t)?.output {
          changed = true; return h
        }
        if !pTrim.isEmpty {
          let wp = Self.replaceWordBoundary(t, word: pTrim, with: "{PLAYER}")
          if wp != t, let h = directLookupLocked(gp, raw: wp) ?? templateLookupLocked(gp, raw: wp)?.output {
            changed = true; return h
          }
        }
        return line
      }
      if changed { return mapped.joined(separator: "\n") }
    }

    return raw
  }

  private func directLookupLocked(_ gp: CompiledGamePack, raw: String) -> String? {
    if let hit = gp.exact[raw] { return hit }
    let norm = CompiledGamePack.normSentence(raw)
    if let hit = gp.exactNorm[norm] { return hit }
    if let uiHit = gp.uiLower[CompiledGamePack.normKey(raw)] { return uiHit }
    if let hit = gp.hashes[CompiledGamePack.fnv1a64Hex(norm)] { return hit }
    if raw.count <= 32 && !raw.contains(".") && !raw.contains("!") && !raw.contains("?") {
      let single = lookupTermLocked(gp, category: "any", value: raw)
      if single != raw { return single }
    }
    return nil
  }

  private func templateLookupLocked(_ gp: CompiledGamePack, raw: String) -> (output: String, specificity: Int)? {
    let singleLine = raw
      .replacingOccurrences(of: "\r\n", with: " ")
      .replacingOccurrences(of: "\n", with: " ")
      .replacingOccurrences(of: "’", with: "'")
      .replacingOccurrences(of: "‘", with: "'")
      .replacingOccurrences(of: "“", with: "\"")
      .replacingOccurrences(of: "”", with: "\"")
      .replacingOccurrences(of: "…", with: "...")
      .replacingOccurrences(of: "₽", with: "¥")
      .replacingOccurrences(of: "$", with: "¥")
      .split(whereSeparator: { $0.isWhitespace })
      .joined(separator: " ")
    guard !singleLine.isEmpty else { return nil }

    let norm = CompiledGamePack.normSentence(singleLine)
    var best: (output: String, specificity: Int)? = nil
    if norm.count >= 3 {
      let key4 = String(norm.prefix(4))
      if let bucket = gp.indexedTemplates[key4],
        let hit = matchTemplatesLocked(gp, bucket, line: singleLine, norm: norm)
      {
        best = hit
      }
      let key3 = String(norm.prefix(3))
      if key3 != key4, let bucket = gp.indexedTemplates[key3],
        let hit = matchTemplatesLocked(gp, bucket, line: singleLine, norm: norm)
      {
        if best == nil || hit.specificity > best!.specificity { best = hit }
      }
    }
    if let hit = matchTemplatesLocked(gp, gp.wildcardTemplates, line: singleLine, norm: norm) {
      if best == nil || hit.specificity > best!.specificity { best = hit }
    }
    return best
  }

  private func matchTemplatesLocked(
    _ gp: CompiledGamePack, _ list: [CompiledTemplate], line: String, norm: String
  ) -> (output: String, specificity: Int)? {
    guard !list.isEmpty else { return nil }
    let ns = line as NSString
    let fullRange = NSRange(location: 0, length: ns.length)
    for tpl in list {
      if let anchor = tpl.anchor, !norm.contains(anchor) { continue }
      guard let match = tpl.regex.firstMatch(in: line, options: [], range: fullRange) else {
        continue
      }
      var output = tpl.replace
      for idx in 1..<match.numberOfRanges {
        let range = match.range(at: idx)
        let captured = range.location != NSNotFound ? ns.substring(with: range) : ""
        let kind = (idx - 1) < tpl.args.count ? tpl.args[idx - 1] : "raw"
        let value: String
        switch kind {
        case "raw":
          value = captured
        case "text":
          value = directLookupLocked(gp, raw: captured) ?? captured
        case "moves_or_items":
          let mv = lookupTermLocked(gp, category: "moves", value: captured)
          value = mv != captured ? mv : lookupTermLocked(gp, category: "items", value: captured)
        default:
          value = lookupTermLocked(gp, category: kind, value: captured)
        }
        output = output.replacingOccurrences(of: "{\(idx)}", with: value)
      }
      return (output, tpl.specificity)
    }
    return nil
  }
}
