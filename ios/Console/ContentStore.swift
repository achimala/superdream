import Compression
import CryptoKit
import Foundation
#if canImport(PlatformKit)
import PlatformKit
#endif
import os

@inline(__always)
private func tr(_ key: String) -> String {
  #if canImport(PlatformKit)
  return I18n.ui(key)
  #else
  return key
  #endif
}

/// A title may rebuild linked files when several independent layers share
/// an index or a scene. Input paths have passed archive checks. They still
/// require title validation before use. Output is an empty scratch directory.
/// Only the final, validated combination can become a playable generation.
public struct ArtworkFiles: Sendable {
  public let base: URL
  public let sources: [String: URL]
}

public typealias ArtworkAssembly = @Sendable (ArtworkFiles, URL) throws -> Set<String>

/// Data-only library shared by all native titles. Run mutations off the main actor.
/// The title validates the assembled directory before it can be discovered at launch.
struct ContentStore: Sendable {
  enum Kind: String, Codable, Sendable { case base, overlay }
  // Keep in sync with prism_pack.validate_rights. Preserve the original scalar sequence.
  struct Rights: Codable, Sendable, Equatable {
    private let fields: [String: String]

    init(from decoder: Decoder) throws {
      fields = try decoder.singleValueContainer().decode([String: String].self)
      let limits = [
        "license": 128, "attribution": 4096, "source": 2048, "scope": 1024, "notice": 16384,
      ]
      guard Set(limits.keys).subtracting(["notice"]).isSubset(of: fields.keys) else {
        throw Failure.invalid
      }
      for (key, text) in fields {
        guard let limit = limits[key], text.utf8.count <= limit,
          text.unicodeScalars.contains(where: { !$0.properties.isWhitespace }),
          text.range(of: #"[\x00-\x08\x0b-\x1f\x7f-\x9f]"#, options: .regularExpression) == nil
        else { throw Failure.invalid }
      }
      let label = #"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"#
      let urlText = #"(?:[A-Za-z0-9._~:/?@!$&'()*+,;=-]|%[a-fA-F0-9]{2})*"#
      let source = #"\Ahttps?://\#(label)(?:\.\#(label))+(?:[/?]\#(urlText))?(?:#\#(urlText))?\z"#
      guard let license = fields["license"] else { throw Failure.invalid }
      let prefix = "LicenseRef-"
      let identifier = license.hasPrefix(prefix) ? String(license.dropFirst(prefix.count)) : license
      guard
        identifier.range(of: #"\A[A-Za-z0-9][A-Za-z0-9.-]*\z"#, options: .regularExpression) != nil,
        fields["source"]?.range(of: source, options: .regularExpression) != nil
      else { throw Failure.invalid }
    }

    func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      try container.encode(fields)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.fields.count == rhs.fields.count
        && lhs.fields.allSatisfy { key, value in
          rhs.fields[key].map { value.utf8.elementsEqual($0.utf8) } == true
        }
    }
  }

  struct Info: Sendable {
    let revision: String
    let kind: Kind
    let generation: String
    let layerID: String?
    let base: String?
    let rights: ContentStore.Rights?
    /// Bytes on disk including the transport directory.
    let bytes: Int64
  }
  struct Status: Sendable {
    let generation, base: String
    let overlays: [String]
    var graphicsVersion: Int = 0
    let canRollback, isDisabled: Bool
    var hasOverlay: Bool { !overlays.isEmpty }
  }
  /// Local display metadata only. It stays outside the signed index and the
  /// playable tree, and retires with this layer after its last rollback.
  struct LayerLabel: Codable, Sendable {
    let filename: String
    let archiveBytes: Int64
  }
  struct ArtworkLayer: Identifiable, Sendable {
    let id: String
    let label: LayerLabel?
    let paths, removed: Set<String>
    let origin: String?
    let filenames: [String: String]
  }

  /// Display hints only. Never used to resolve a file or determine membership.
  struct ArtworkSource: Codable, Sendable {
    let id: String
    let origin: String?
    let filenames: [String: String]

    private static let forbidden = CharacterSet.controlCharacters.union(.newlines)
      .union(CharacterSet(charactersIn: "\\:?%@="))

    static func safe(_ text: String, parts: Int = 1) -> Bool {
      guard text.utf8.count <= 2048, !text.hasPrefix("~"),
        text.rangeOfCharacter(from: forbidden) == nil
      else { return false }
      let names = text.split(separator: "/", omittingEmptySubsequences: false)
      return names.count <= parts && names.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    // Filter on both write and read, including metadata from older versions.
    var sanitized: Self {
      let files = filenames.filter { slot, path in
        Self.safe(slot) && Self.safe(path, parts: 64) && path.lowercased().hasSuffix(".glb")
      }
      return Self(
        id: id, origin: origin.flatMap { Self.safe($0, parts: 2) ? $0 : nil }, filenames: files)
    }
  }

  enum Failure: LocalizedError {
    case invalid, damaged, revision, base, conflict, limit, missing, unsupported
    case expectedPersonal, alreadyInstalled, selectionChanged
    var errorDescription: String? {
      switch self {
      case .selectionChanged: return tr("The installed graphics changed. Select your models again.")
      case .expectedPersonal: return tr("That’s a public pack. Choose a personal pack to add your artwork.")
      case .alreadyInstalled: return tr("A public pack is already installed. You can check for updates manually.")
      case .invalid: return tr("Choose a valid .dreampack or .prismpack file.")
      case .damaged: return tr("The files do not match the pack inventory.")
      case .revision: return tr("This pack is for another cartridge revision.")
      case .base: return tr("Install the matching public pack before adding this personal pack.")
      case .conflict:
        return tr("This update conflicts with your personal artwork. Your current graphics are still installed.")
      case .limit: return tr("Four personal packs are installed. Remove one before adding another.")
      case .missing: return tr("The selected installation is unavailable.")
      case .unsupported: return tr("This pack exceeds the supported limits.")
      }
    }
  }

  let storage: URL
  private let assemble: ArtworkAssembly?
  // Only signed downloads can opt into rebasing, never a local archive.
  struct Update: Sendable {
    let from: Status
    let deferred: Bool
    let version: Int
  }
  private var update: Update?
  private var initialVersion = 0

  func installing(version: Int) -> Self {
    var result = self
    result.initialVersion = version
    return result
  }

  func updating(_ plan: Update) -> Self {
    var result = self
    result.update = plan
    return result
  }

  private struct Pending: Codable {
    let selection, original: Selection
    let version: Int
  }

  /// Called before the first session starts. A newer local selection wins.
  func applyPending(for revision: String, enabled: Bool, validate: (URL) throws -> Void) throws {
    try transaction(revision) { store, _, old in
      let url = store.appendingPathComponent("pending.json")
      try InstalledContent.checkPath(url)
      guard Self.fm.fileExists(atPath: url.path) else { return }
      defer { try? Self.fm.removeItem(at: url) }
      guard enabled, let old, old.disabled != true else { return }
      let pending = try JSONDecoder().decode(
        Pending.self,
        from:
          NativeArchive.metadata("pending.json", in: store, limit: 4096))
      guard old.current == pending.original, pending.version > (old.graphicsVersion ?? 0) else {
        return
      }
      _ = try activate(
        pending.selection, incoming: nil, revision: revision, store: store,
        old: old, version: pending.version, validate: validate)
    }
  }

  init(storage: URL, assemble: ArtworkAssembly? = nil) {
    self.storage = storage
    self.assemble = assemble
  }

  func publicRoot(for revision: String, generation: String) throws -> URL {
    let store = try InstalledContent.store(revision, storage: storage)
    guard let pointer = try InstalledContent.pointer(revision, in: store),
      pointer.generation == generation, pointer.disabled != true
    else { throw Failure.selectionChanged }
    return try InstalledContent.folder(pointer.current.base, in: store)
  }

  fileprivate typealias Pointer = InstalledContent.Pointer
  fileprivate typealias Selection = InstalledContent.Selection
  private static let writer = NSLock()
  private static var fm: FileManager { .default }

  static func inspect(_ archive: URL) throws -> Info {
    let file = try NativeArchive(archive)
    defer { try? file.handle.close() }
    let m = file.index
    return Info(
      revision: m.revision, kind: m.kind, generation: m.generation,
      layerID: m.kind == .overlay ? file.layerID : nil, base: m.base,
      rights: m.rights, bytes: file.length)
  }

  func status(for revision: String) throws -> Status? {
    let store = try InstalledContent.store(revision, storage: storage)
    guard let record = try InstalledContent.pointer(revision, in: store) else { return nil }
    return Status(
      generation: record.generation, base: record.current.base, overlays: record.current.layers,
      graphicsVersion: record.graphicsVersion ?? 0,
                  canRollback: record.previous != nil, isDisabled: record.disabled == true)
  }

  private static func layer(_ id: String, in store: URL) throws -> URL {
    guard InstalledContent.digest(id) else { throw Failure.invalid }
    let layers = store.appendingPathComponent("layers", isDirectory: true)
    try InstalledContent.checkPath(layers)
    let folder = layers.appendingPathComponent(id, isDirectory: true)
    try InstalledContent.checkPath(folder)
    return folder
  }

  private static func label(in folder: URL) -> LayerLabel? {
    guard let bytes = try? NativeArchive.metadata("label.json", in: folder, limit: 2048),
      let label = try? JSONDecoder().decode(LayerLabel.self, from: bytes),
      label.archiveBytes > 0, ArtworkSource.safe(label.filename)
    else { return nil }
    return label
  }

  func label(for id: String, revision: String) -> LayerLabel? {
    guard let store = try? InstalledContent.store(revision, storage: storage),
      let folder = try? Self.layer(id, in: store)
    else { return nil }
    return Self.label(in: folder)
  }

  /// Read the selected layers oldest first, even while the pack is disabled.
  /// Membership comes only from their checked indexes, never from local hints.
  func artworkLayers(for revision: String, generation: String) throws -> [ArtworkLayer] {
    let store = try InstalledContent.store(revision, storage: storage)
    guard let selection = try InstalledContent.pointer(revision, in: store)?.current,
      selection.generation == generation
    else { throw Failure.selectionChanged }
    var active = [String: NativeArchive.Entry]()
    var result = [ArtworkLayer]()
    for id in selection.layers {
      try Task.checkCancellation()
      let folder = try Self.layer(id, in: store)
      let index = try NativeArchive.overlay(
        id, in: folder, revision: revision, base: selection.base)
      var source: ArtworkSource?
      if let bytes = try? NativeArchive.metadata("source.json", in: folder),
        let local = try? JSONDecoder().decode(ArtworkSource.self, from: bytes), local.id == id,
        local.filenames.count <= 20_000
      {
        source = local.sanitized
      }
      // Replacing an entire directory can also hide earlier personal additions
      // that were never part of the base and thus aren't in index.remove.
      let next = index.applying(to: active)
      let removed = Set(index.remove).union(active.keys.filter { next[$0] == nil })
      active = next
      result.append(
        ArtworkLayer(
          id: id, label: Self.label(in: folder), paths: Set(index.files.map(\.path)),
          removed: removed, origin: source?.origin, filenames: source?.filenames ?? [:]))
    }
    guard try InstalledContent.pointer(revision, in: store)?.current == selection else {
      throw Failure.selectionChanged
    }
    return result
  }

  private static func record(_ source: ArtworkSource, in store: URL) throws {
    let folder = try layer(source.id, in: store)
    let path = folder.appendingPathComponent("source.json")
    try InstalledContent.checkPath(path)
    let bytes = try JSONEncoder().encode(source.sanitized)
    guard bytes.count <= NativeArchive.indexLimit else { return }
    try bytes.write(to: path, options: .atomic)
  }

  /// Export a portable personal layer, without installing it or copying earlier
  /// personal artwork into it. The source contains only the intended changes.
  @discardableResult
  func makePersonal(
    _ folder: URL, for revision: String, expectedGeneration: String,
    to output: URL, progress: (Int, Int) -> Void = { _, _ in }
  ) throws -> Info {
    try Task.checkCancellation()
    let store = try InstalledContent.store(revision, storage: storage)
    func selection() throws -> Selection {
      guard let pointer = try InstalledContent.pointer(revision, in: store),
        pointer.disabled != true, pointer.generation == expectedGeneration
      else { throw Failure.selectionChanged }
      let active = try InstalledContent.folder(pointer.generation, in: store)
      guard try active.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
      else { throw Failure.missing }
      return pointer.current
    }
    let input = try NativeArchive.directory(folder)
    let parent = try NativeArchive.directory(output.deletingLastPathComponent())
    let destination = parent.appendingPathComponent(output.lastPathComponent)
    guard output.isFileURL, output.pathExtension.lowercased() == "dreampack",
      !Self.fm.fileExists(atPath: destination.path)
    else { throw Failure.invalid }
    try InstalledContent.checkPath(destination)
    let packs = try NativeArchive.directory(store.deletingLastPathComponent())
    for excluded in [input, packs] {
      guard !(parent.path.lowercased() + "/").hasPrefix(excluded.path.lowercased() + "/")
      else { throw Failure.invalid }
    }

    // Each archive describes its changes relative to the original public base.
    // Existing personal layers are applied in order by install, never flattened.
    let (selected, base) = try Self.writer.withLock {
      let current = try selection()
      let root = try InstalledContent.folder(current.base, in: store)
      return (current, try NativeArchive.installed(root, revision, current.base, baseIn: store))
    }
    let partial = parent.appendingPathComponent(".personal-" + UUID().uuidString)
    let fd = open(partial.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW_ANY, 0o600)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer {
      try? stream.close()
      unlink(partial.path)
    }
    let info = try NativeArchive.writePersonal(
      input, revision: revision, base: selected.base,
      original: base, to: stream, progress: progress)
    try stream.synchronize()
    try stream.close()
    try Self.writer.withLock {
      guard try selection() == selected else { throw Failure.selectionChanged }
      try Task.checkCancellation()
      // Publish only a complete file. A concurrent export must never be replaced.
      guard renamex_np(partial.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    }
    return info
  }

  @discardableResult
  func install(_ archive: URL, for revision: String, expectedSHA256: String? = nil,
    download: Bool = false, expectedRights: Rights? = nil, firstInstallOnly: Bool = false,
    expectedKind: Kind? = nil, expectedGeneration: String? = nil,
    artwork: ArtworkSource? = nil, validate: (URL) throws -> Void
  ) throws -> URL {
    let file = try NativeArchive(archive)
    defer { try? file.handle.close() }
    let manifest = file.index
    guard manifest.revision == revision else { throw Failure.revision }
    if let artwork, manifest.kind != .overlay || artwork.id != file.layerID {
      throw Failure.damaged
    }
    if let expectedKind, manifest.kind != expectedKind {
      throw expectedKind == .base ? Failure.base : Failure.expectedPersonal
    }
    if download {
      guard expectedSHA256 != nil, manifest.kind == .base, let rights = manifest.rights,
        expectedRights == nil || expectedRights == rights
      else { throw Failure.damaged }
    }
    return try transaction(revision) { store, stage, old in
      if let expectedGeneration {
        guard old?.generation == expectedGeneration, old?.disabled != true else {
          throw Failure.selectionChanged
        }
      }
      guard !firstInstallOnly || old == nil else { throw Failure.alreadyInstalled }
      let incoming = stage.appendingPathComponent("incoming", isDirectory: true)
      if manifest.kind == .base {
        return try installBase(manifest, at: incoming, in: store, old: old, validate: validate) {
          try file.extract(to: incoming, expected: expectedSHA256)
        }
      }
      guard let current = old?.current, current.base == manifest.base else { throw Failure.base }
      let id = file.layerID
      let layers = current.layers.filter { $0 != id } + [id]
      guard layers.count <= 4 else { throw Failure.limit }
      try file.extract(to: incoming.appendingPathComponent("files"), expected: expectedSHA256)
      try file.header.write(to: incoming.appendingPathComponent("index.json"))
      let label = LayerLabel(filename: archive.lastPathComponent, archiveBytes: file.length)
      try? JSONEncoder().encode(label).write(to: incoming.appendingPathComponent("label.json"))
      let root = try compose(
        current.base, layers: layers, newLayer: incoming, revision: revision,
        store: store, stage: stage, old: old, validate: validate)
      // Only a successful native install can annotate the exact selected layer.
      // This also handles reimporting a layer whose bytes are already cached.
      if let artwork { try? Self.record(artwork, in: store) }
      return root
    }
  }

  private func installBase(
    _ manifest: NativeArchive.Index, at incoming: URL, in store: URL, old: Pointer?,
    validate: (URL) throws -> Void, extract: () throws -> NativeArchive.Writer
  ) throws -> URL {
    if let update {
      guard let old, old.disabled != true, old.current.base == update.from.base,
        old.current.layers == update.from.overlays, old.generation == update.from.generation,
        !update.deferred || update.version > (old.graphicsVersion ?? 0)
      else { throw Failure.selectionChanged }
      if old.current.base != manifest.generation, !old.current.layers.isEmpty {
        let writer = try extract()
        let base = manifest.generation
        let revision = manifest.revision
        let root = try InstalledContent.folder(base, in: store)
        if !Self.fm.fileExists(atPath: root.path) {
          let candidate = incoming.deletingLastPathComponent().appendingPathComponent(base)
          try Self.fm.moveItem(at: incoming, to: candidate)
          try validate(candidate)
          try publish(candidate, to: root, store: store)
          writer.rememberBase(at: root, in: store)
        } else {
          try validate(root)
        }
        let stage = incoming.deletingLastPathComponent()
        let layers = try rebase(
          old.current, onto: base, revision: revision, store: store, stage: stage)
        if let rights = manifest.rights {
          let metadata = store.appendingPathComponent("rights." + base + ".json")
          try InstalledContent.checkPath(metadata)
          try JSONEncoder().encode(rights).write(to: metadata, options: .atomic)
        }
        return try compose(
          base, layers: layers, newLayer: nil, revision: revision,
          store: store, stage: stage, old: old, validate: validate)
      }
    }
    if let current = old?.current, !current.layers.isEmpty {
      guard current.base == manifest.generation else { throw Failure.conflict }
      _ = try extract()
      // An idempotent redownload must not disable personal artwork.
      return try activate(
        current, incoming: nil, rights: manifest.rights, revision: manifest.revision,
        store: store, old: old, validate: validate)
    }
    let writer = try extract()
    let selection = Selection(
      generation: manifest.generation, base: manifest.generation, layers: [])
    let root = try activate(
      selection, incoming: incoming, expected: manifest.files, rights: manifest.rights,
      revision: manifest.revision, store: store, old: old, validate: validate)
    writer.rememberBase(at: root, in: store)
    return root
  }

  /// The downloader authenticates each part before handing us any frames.
  /// The folder stays outside the live store until the entire signed archive
  /// and every logical member have passed their independent checks.
  final class IncomingBase {
    private let folder: URL
    private let revision, generation, digest: String
    private let rights: Rights
    private let length: Int64
    private var received: Int64 = 0
    private var archive = SHA256()
    private var pending = Data()
    private var writer: NativeArchive.Writer?

    init(
      folder: URL, revision: String, generation: String, rights: Rights, length: Int64,
      digest: String
    ) {
      self.folder = folder
      self.revision = revision
      self.generation = generation
      self.rights = rights
      self.length = length
      self.digest = digest
    }

    func append(_ bytes: Data) throws {
      guard bytes.count <= length - received else { throw Failure.damaged }
      received += Int64(bytes.count)
      archive.update(data: bytes)
      if let writer { return try writer.append(bytes) }
      pending.append(bytes)
      guard pending.count >= 12 else { return }
      let prefix = pending.prefix(12)
      let end = 12 + (try NativeArchive.headerLength(prefix))
      guard pending.count >= end else { return }
      let index = try NativeArchive.decode(pending.subdata(in: 12..<end))
      guard index.revision == revision, index.kind == .base, index.generation == generation,
        index.rights == rights
      else { throw Failure.damaged }
      let start = end + NativeArchive.tableSize(prefix, index)
      guard pending.count >= start else { return }
      let sizes = try NativeArchive.sizes(
        index, table: pending[end..<start], remaining: length - Int64(start))
      let sink = NativeArchive.Writer(index, sizes, folder)
      try sink.append(pending.dropFirst(start))
      writer = sink
      pending = Data()
    }

    func finish(in store: ContentStore, automatic: Bool, validate: (URL) throws -> Void) throws
      -> URL
    {
      guard let writer, received == length, NativeArchive.hex(archive.finalize()) == digest else {
        throw Failure.damaged
      }
      try writer.finish()
      return try store.transaction(revision) { directory, stage, old in
        guard !automatic || old == nil || store.update != nil else {
          throw Failure.alreadyInstalled
        }
        let incoming = stage.appendingPathComponent("incoming", isDirectory: true)
        return try store.installBase(
          writer.index, at: incoming, in: directory, old: old, validate: validate
        ) {
          try FileManager.default.moveItem(at: folder, to: incoming)
          return writer
        }
      }
    }
  }

  @discardableResult
  func removeOverlay(for revision: String, id: String? = nil,
                     validate: (URL) throws -> Void) throws -> URL {
    try transaction(revision) { store, stage, old in
      guard let current = old?.current, !current.layers.isEmpty,
        id == nil || current.layers.contains(where: { $0 == id }) else { throw Failure.missing }
      let layers = current.layers.filter { id != nil && $0 != id }
      return try compose(current.base, layers: layers, newLayer: nil, revision: revision,
                         store: store, stage: stage, old: old, validate: validate)
    }
  }

  @discardableResult
  func rollback(for revision: String, validate: (URL) throws -> Void) throws -> URL {
    try transaction(revision) { store, _, old in
      guard let previous = old?.previous else { throw Failure.missing }
      return try activate(previous, incoming: nil, revision: revision,
                          store: store, old: old, validate: validate)
    }
  }

  /// Disabling a pack must never delete a folder still used by a session.
  func deactivate(for revision: String) throws {
    try transaction(revision) { store, _, old in
      guard var record = old, record.disabled != true else { return }
      record.disabled = true
      try JSONEncoder().encode(record).write(to: store.appendingPathComponent("active.json"), options: .atomic)
    }
  }

  @discardableResult
  func reactivate(for revision: String, validate: (URL) throws -> Void) throws -> URL {
    try transaction(revision) { store, _, old in
      guard let current = old?.current else { throw Failure.missing }
      return try activate(current, incoming: nil, revision: revision, store: store, old: old, validate: validate)
    }
  }

  /// Use only with the affected session stopped. The current and rollback
  /// selections keep their generations, bases and all contributing layers.
  /// Leave preexisting offline roots alone. Never enumerate the cartridge or save directories.
  func pruneRetired(for revision: String) throws {
    try transaction(revision) { store, _, active in
      let keep = [active?.current, active?.previous].compactMap { $0 }
      let generations = Set(keep.flatMap { [$0.generation, $0.base] })
      let layers = Set(keep.flatMap(\.layers))
      let managed = store.appendingPathComponent("managed", isDirectory: true)
      try InstalledContent.checkPath(managed)
      guard Self.fm.fileExists(atPath: managed.path) else { return }
      for name in try Self.fm.contentsOfDirectory(atPath: managed.path) {
        let parts = name.components(separatedBy: ".")
        guard parts.count == 2, InstalledContent.digest(parts[1]),
          (parts[0] == "generations" && !generations.contains(parts[1])) ||
          (parts[0] == "layers" && !layers.contains(parts[1])) else { continue }
        let record = store.appendingPathComponent(parts[0]).appendingPathComponent(parts[1])
        try InstalledContent.checkPath(record.deletingLastPathComponent())
        try InstalledContent.checkPath(record)
        if Self.fm.fileExists(atPath: record.path) { try Self.fm.removeItem(at: record) }
        try Self.fm.removeItem(at: managed.appendingPathComponent(name))
      }
    }
  }
}

private extension ContentStore {
  func publish(_ source: URL, to target: URL, store: URL) throws {
    let parent = target.deletingLastPathComponent()
    let markers = store.appendingPathComponent("managed", isDirectory: true)
    try InstalledContent.checkPath(markers)
    try Self.fm.createDirectory(at: markers, withIntermediateDirectories: true)
    try Self.fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let marker = markers.appendingPathComponent(parent.lastPathComponent + "." + target.lastPathComponent)
    try Data().write(to: marker, options: .atomic)
    try Self.fm.moveItem(at: source, to: target)
  }

  func transaction<T>(_ revision: String, _ run: (URL, URL, Pointer?) throws -> T) throws -> T {
    Self.writer.lock()
    defer { Self.writer.unlock() }
    try Task.checkCancellation()
    let directory = try InstalledContent.store(revision, storage: storage)
    try Self.fm.createDirectory(at: directory, withIntermediateDirectories: true)
    let staging = directory.appendingPathComponent("staging", isDirectory: true)
    try InstalledContent.checkPath(staging)
    // Staging is never referenced by an active pointer. Reclaim interrupted work.
    if Self.fm.fileExists(atPath: staging.path) { try Self.fm.removeItem(at: staging) }
    try Self.fm.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? Self.fm.removeItem(at: staging) }
    return try run(directory, staging, InstalledContent.pointer(revision, in: directory))
  }

  func activate(_ selection: Selection, incoming: URL?, expected: [NativeArchive.Entry]? = nil,
    rights: Rights? = nil, revision: String, store: URL, old: Pointer?, version: Int? = nil,
                validate: (URL) throws -> Void) throws -> URL {
    try selection.check()
    let root = try InstalledContent.folder(selection.generation, in: store)
    if let incoming, !Self.fm.fileExists(atPath: root.path) {
      let candidate = incoming.deletingLastPathComponent().appendingPathComponent(selection.generation,
                                                                                 isDirectory: true)
      try Self.fm.moveItem(at: incoming, to: candidate)
      try validate(candidate)
      try Task.checkCancellation()
      try publish(candidate, to: root, store: store)
    } else {
      var receipt: URL?
      if selection.layers.isEmpty {
        receipt = store
      } else if version != nil || update?.deferred == true {
        let pending = store.appendingPathComponent("pendingInventory")
        try InstalledContent.checkPath(pending)
        try Self.fm.createDirectory(at: pending, withIntermediateDirectories: true)
        receipt = pending
      }
      let existing = try NativeArchive.installed(
        root, revision, selection.generation, baseIn: receipt)
      // A single-file generation's digest doesn't include the filename.
      if let expected, expected.count != existing.count || expected.contains(where: { existing[$0.path] != $0 }) {
        throw Failure.damaged
      }
      try validate(root)
    }
    if let rights {
      let metadata = store.appendingPathComponent("rights." + selection.base + ".json")
      try InstalledContent.checkPath(metadata)
      try JSONEncoder().encode(rights).write(to: metadata, options: .atomic)
    }
    if old?.current != selection || old?.disabled == true {
      if let update, update.deferred, let old {
        // Hash the final assembled tree while downloading. At launch, reuse
        // the inventory only if the installer can verify every file stamp.
        if !selection.layers.isEmpty {
          let receipt = store.appendingPathComponent("pendingInventory")
          try InstalledContent.checkPath(receipt)
          try Self.fm.createDirectory(at: receipt, withIntermediateDirectories: true)
          _ = try NativeArchive.installed(root, revision, selection.generation, baseIn: receipt)
        }
        let pending = Pending(selection: selection, original: old.current, version: update.version)
        let path = store.appendingPathComponent("pending.json")
        try InstalledContent.checkPath(path)
        try Task.checkCancellation()
        try JSONEncoder().encode(pending).write(to: path, options: .atomic)
        return root
      }
      var pointer = Pointer(
        version: 1, revision: revision, generation: selection.generation,
                            base: selection.base, layers: selection.layers,
                            previous: old?.current == selection ? old?.previous : old?.current)
      pointer.graphicsVersion = max(
        old?.graphicsVersion ?? 0, version ?? update?.version ?? initialVersion)
      try Task.checkCancellation()
      try JSONEncoder().encode(pointer).write(to: store.appendingPathComponent("active.json"), options: .atomic)
    }
    return root
  }

  /// Reissue layer headers against the new base. A changed public file inside a
  /// replacement is a conflict. Preserve the old layers for rollback and verify
  /// the payload and assembled result again in compose before activation.
  func rebase(_ current: Selection, onto base: String, revision: String, store: URL, stage: URL)
    throws -> [String]
  {
    func inventory(_ id: String) throws -> [String: NativeArchive.Entry] {
      try NativeArchive.installed(
        InstalledContent.folder(id, in: store), revision, id, baseIn: store)
    }
    let before = try inventory(current.base)
    let after = try inventory(base)
    let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
    return try current.layers.map { id in
      try Task.checkCancellation()
      let source = try Self.layer(id, in: store)
      let patch = try NativeArchive.overlay(id, in: source, revision: revision, base: current.base)
      guard try NativeArchive.identity(patch.applying(to: before), revision) == patch.generation
      else {
        throw Failure.damaged
      }
      let overwritten = Set(patch.files.map(\.path)).union(patch.remove)
      guard changed.isDisjoint(with: overwritten),
        !changed.contains(where: { name in patch.replace.contains { name.hasPrefix($0 + "/") } })
      else { throw Failure.conflict }
      let index = NativeArchive.Index(
        version: 1, revision: revision,
        generation: try NativeArchive.identity(patch.applying(to: after), revision),
        base: base, rights: nil, kind: .overlay, files: patch.files, remove: patch.remove,
        replace: patch.replace)
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      let header = try encoder.encode(index)
      let newID = NativeArchive.sha(header)
      let target = try Self.layer(newID, in: store)
      if !Self.fm.fileExists(atPath: target.path) {
        let copy = stage.appendingPathComponent("layer-" + newID)
        let payload = source.appendingPathComponent("files")
        let entries = Dictionary(uniqueKeysWithValues: patch.files.map { ($0.path, $0) })
        guard try NativeArchive.inventory(payload, revision, nil) == entries else {
          throw Failure.damaged
        }
        try Self.fm.createDirectory(at: copy, withIntermediateDirectories: false)
        try Self.fm.copyItem(at: payload, to: copy.appendingPathComponent("files"))
        try header.write(to: copy.appendingPathComponent("index.json"))
        if let label = Self.label(in: source) {
          try encoder.encode(label).write(to: copy.appendingPathComponent("label.json"))
        }
        if let data = try? NativeArchive.metadata("source.json", in: source),
          let info = try? JSONDecoder().decode(ArtworkSource.self, from: data), info.id == id
        {
          let updated = ArtworkSource(id: newID, origin: info.origin, filenames: info.filenames)
          try encoder.encode(updated.sanitized).write(
            to: copy.appendingPathComponent("source.json"))
        }
        try publish(copy, to: target, store: store)
      }
      return newID
    }
  }

  /// Each personal archive describes independent changes against its exact base.
  /// Recompose in installation order, so removing a layer reveals the one below it.
  func compose(_ base: String, layers: [String], newLayer: URL?, revision: String,
               store: URL, stage: URL, old: Pointer?, validate: (URL) throws -> Void) throws -> URL {
    if layers.isEmpty {
      let selection = Selection(generation: base, base: base, layers: [])
      return try activate(selection, incoming: nil, revision: revision, store: store, old: old, validate: validate)
    }
    let directory = try InstalledContent.folder(base, in: store)
    let original = try NativeArchive.installed(directory, revision, base, baseIn: store)
    var files = original
    var sources = Dictionary(uniqueKeysWithValues: original.keys.map { ($0, directory) })
    var pending: (URL, URL)?
    for id in layers {
      let cached = try Self.layer(id, in: store)
      let folder: URL
      if let newLayer, id == layers.last, !Self.fm.fileExists(atPath: cached.path) {
        folder = newLayer
        pending = (newLayer, cached)
      } else {
        folder = cached
      }
      let changes = try NativeArchive.overlay(id, in: folder, revision: revision, base: base)
      let payload = folder.appendingPathComponent("files", isDirectory: true)
      guard
        changes.remove.allSatisfy({ original[$0] != nil }),
        try NativeArchive.identity(changes.applying(to: original), revision) == changes.generation
      else { throw Failure.damaged }
      if folder == cached {
        let expected = Dictionary(uniqueKeysWithValues: changes.files.map { ($0.path, $0) })
        guard try NativeArchive.inventory(payload, revision, nil) == expected else { throw Failure.damaged }
      }
      files = changes.applying(to: files)
      for file in changes.files { sources[file.path] = payload }
    }
    if let assemble {
      let derived = stage.appendingPathComponent("assembled", isDirectory: true)
      try Self.fm.createDirectory(at: derived, withIntermediateDirectories: false)
      let places = try Dictionary(
        uniqueKeysWithValues: files.keys.map { path in
          guard let input = sources[path] else { throw Failure.damaged }
          return (path, input.appendingPathComponent(path))
        })
      let consumed = try assemble(ArtworkFiles(base: directory, sources: places), derived)
      guard consumed.isSubset(of: files.keys) else { throw Failure.damaged }
      for path in consumed { files[path] = nil }
      if !(try Self.fm.contentsOfDirectory(atPath: derived.path)).isEmpty {
        for (path, entry) in try NativeArchive.inventory(derived, revision, nil) {
          files[path] = entry
          sources[path] = derived
        }
      }
    }
    let generation = try NativeArchive.identity(files, revision)
    let selection = Selection(generation: generation, base: base, layers: layers)
    let destination = try InstalledContent.folder(generation, in: store)
    let output = stage.appendingPathComponent("composed", isDirectory: true)
    if !Self.fm.fileExists(atPath: destination.path) {
      var directories = Set<URL>()
      for path in files.keys {
        try Task.checkCancellation()
        guard let input = sources[path] else { throw Failure.damaged }
        let url = output.appendingPathComponent(path)
        let parent = url.deletingLastPathComponent()
        if directories.insert(parent).inserted {
          try Self.fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let source = input.appendingPathComponent(path)
        // Clone on APFS. Never hard-link two generations.
        if clonefile(source.path, url.path, 0) != 0 { try Self.fm.copyItem(at: source, to: url) }
      }
    }
    return try activate(selection, incoming: output, expected: Array(files.values),
                        revision: revision, store: store, old: old) { root in
      try validate(root)
      if let (layer, target) = pending {
        try publish(layer, to: target, store: store)
      }
    }
  }
}

private struct NativeArchive {
  typealias Failure = ContentStore.Failure
  struct Entry: Codable, Equatable, Sendable {
    let path, sha256: String
    let bytes: Int64
  }
  struct Index: Codable {
    let version: Int
    let revision, generation: String
    let base: String?
    let rights: ContentStore.Rights?
    let kind: ContentStore.Kind
    let files: [Entry]
    let remove, replace: [String]

    func applying(to existing: [String: Entry]) -> [String: Entry] {
      var result =
        replace.isEmpty
        ? existing
        : existing.filter { name, _ in
        !replace.contains(where: { name.hasPrefix($0+"/") })
      }
      for path in remove { result.removeValue(forKey: path) }
      for file in files { result[file.path] = file }
      return result
    }
  }
  static let indexLimit = 8 << 20
  private static let countLimit = 32768
  private static let fileLimit: Int64 = 512 << 20
  private static let byteLimit: Int64 = 16 << 30
  private static let magic = Data("PRSMN001".utf8)
  private static let compact = Data("SDREAM02".utf8)
  let table: Data, sizes: [Int]
  static func headerLength(_ prefix: Data) throws -> Int {
    guard prefix.count == 12, prefix.prefix(8) == magic || prefix.prefix(8) == compact else {
      throw Failure.invalid
    }
    let length = prefix.withUnsafeBytes {
      Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt32.self)))
    }
    guard (1...indexLimit).contains(length) else { throw Failure.unsupported }
    return length
  }
  static func tableSize(_ prefix: Data, _ index: Index) -> Int {
    prefix.prefix(8) == compact ? 4 * index.files.count : 0
  }
  static func sizes(_ index: Index, table: Data, remaining: Int64) throws -> [Int] {
    var lengths = [Int]()
    var left = remaining
    for (i, entry) in index.files.enumerated() {
      let n =
        table.isEmpty
        ? Int(entry.bytes)
        : table.withUnsafeBytes {
          Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)))
        }
      guard n == entry.bytes || (n >= 18 && n < entry.bytes && entry.path.hasSuffix(".bin")),
        n <= left
      else { throw Failure.damaged }
      lengths.append(n)
      left -= Int64(n)
    }
    guard left == 0 else { throw Failure.damaged }
    return lengths
  }
  let handle: FileHandle, index: Index, header: Data, prefix: Data, length: Int64
  var layerID: String { Self.sha(header) }

  private static let digits = Array("0123456789abcdef".utf8)

  static func hex(_ hash: SHA256.Digest) -> String {
    var result = [UInt8]()
    result.reserveCapacity(64)
    for byte in hash {
      result.append(digits[Int(byte >> 4)])
      result.append(digits[Int(byte & 15)])
    }
    return String(decoding: result, as: UTF8.self)
  }

  static func sha(_ data: Data) -> String { hex(SHA256.hash(data: data)) }

  private static func path(_ value: String, file: Bool = true) throws {
    let parts = value.split(separator: "/", omittingEmptySubsequences: false)
    guard value.utf8.count <= 240, parts.count <= 8, !value.contains(".."),
          !file || [".bin",".png",".json"].contains(where: value.hasSuffix)
    else { throw Failure.invalid }
    func alnum(_ c: UInt8) -> Bool {
      (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c)
    }
    for part in parts {
      guard let c = part.utf8.first, alnum(c), part.utf8.count <= 80, part.last != ".",
            part.utf8.allSatisfy({ alnum($0) || $0 == 45 || $0 == 46 || $0 == 95 })
      else { throw Failure.invalid }
    }
  }

  private static func checkFiles(_ files: [Entry]) throws {
    guard (1...countLimit).contains(files.count) else { throw Failure.unsupported }
    var names = [String: String]()
    var previous = ""
    var size: Int64 = 0
    for entry in files {
      guard entry.path > previous, InstalledContent.digest(entry.sha256) else { throw Failure.invalid }
      previous = entry.path
      try path(entry.path)
      var full = ""
      for part in entry.path.split(separator: "/") {
        full += full.isEmpty ? String(part) : "/" + part
        let value = full == entry.path ? full : full + "/"
        let key = full.lowercased()
        if let seen = names[key], seen != value { throw Failure.invalid }
        names[key] = value
      }
      guard (1...fileLimit).contains(entry.bytes), entry.bytes <= byteLimit - size else {
        throw Failure.unsupported
      }
      size += entry.bytes
    }
  }

  static func metadata(_ name: String, in folder: URL, limit: Int = indexLimit) throws -> Data {
    let url = try directory(folder).appendingPathComponent(name)
    let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
    guard fd >= 0 else { throw Failure.damaged }
    let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? stream.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_size > 0, info.st_size <= limit
    else { throw Failure.damaged }
    return try read(stream, Int(info.st_size))
  }

  static func overlay(_ id: String, in folder: URL, revision: String, base: String) throws -> Index
  {
    let header = try metadata("index.json", in: folder)
    guard sha(header) == id else { throw Failure.damaged }
    let index = try decode(header)
    guard index.revision == revision, index.kind == .overlay, index.base == base else {
      throw Failure.damaged
    }
    return index
  }

  static func decode(_ header: Data) throws -> Index {
    let index = try JSONDecoder().decode(Index.self, from: header)
    guard index.version == 1, InstalledContent.digest(index.revision, length: 40),
      InstalledContent.digest(index.generation), index.remove.count <= countLimit, index.replace.count <= 256
    else { throw Failure.invalid }
    try checkFiles(index.files)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    // Exact encoding excludes duplicate keys, ignored fields and ambiguous lengths.
    var canonical = try encoder.encode(index)
    // Python's canonical JSON escapes non-ASCII UTF-16 units, including surrogate pairs.
    if index.rights != nil && canonical.contains(where: { $0 >= 128 }) {
      var ascii = Data()
      for unit in String(decoding: canonical, as: UTF8.self).utf16 {
        if unit < 128 {
          ascii.append(UInt8(unit))
        } else {
          ascii.append(contentsOf: String(format: "\\u%04x", unit).utf8)
        }
      }
      canonical = ascii
    }
    guard canonical == header else { throw Failure.invalid }
    switch index.kind {
    case .base:
      guard index.base == nil, index.remove.isEmpty, index.replace.isEmpty,
        generation(index.files,index.revision) == index.generation else { throw Failure.damaged }
    case .overlay:
      guard index.rights == nil, let base = index.base, InstalledContent.digest(base),
        Set(index.remove).sorted() == index.remove, Set(index.replace).sorted() == index.replace,
        Set(index.remove).isDisjoint(with: index.files.map(\.path)) else { throw Failure.invalid }
      for name in index.remove { try path(name) }
      for name in index.replace {
        try path(name, file: false)
        guard index.files.contains(where: { $0.path.hasPrefix(name+"/") }) else { throw Failure.invalid }
      }
    }
    return index
  }

  static func identity(_ files: [String: Entry], _ revision: String) throws -> String {
    let sorted = files.values.sorted { $0.path < $1.path }
    try checkFiles(sorted)
    return generation(sorted, revision)
  }

  // Same canonical identities as the native offline installers. The one-file
  // convention uses the digest of the single payload instead of a directory.
  private static func generation(_ sorted: [Entry], _ revision: String) -> String {
    if sorted.count == 1 { return sorted[0].sha256 }
    var json = "{\"files\":{"
    for (n, file) in sorted.enumerated() {
      if n != 0 { json += "," }
      json += "\"\(file.path)\":{\"bytes\":\(file.bytes),\"sha256\":\"\(file.sha256)\"}"
    }
    json += "},\"revision\":\"\(revision)\",\"version\":1}"
    return sha(Data(json.utf8))
  }

  init(_ url: URL) throws {
    guard url.isFileURL else { throw Failure.invalid }
    // A picker URL can cache resource values across a file replacement. Check the
    // same open file we read, without following a link or blocking on a FIFO.
    let stream = try url.withUnsafeFileSystemRepresentation { path in
      guard let path else { throw Failure.invalid }
      let fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
      guard fd >= 0 else {
        if errno == ELOOP { throw Failure.invalid }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
    var info = stat()
    guard fstat(stream.fileDescriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_size >= 12, info.st_size <= Self.byteLimit + Int64(Self.indexLimit + 12) else { throw Failure.invalid }
    let size = info.st_size
    let start = try Self.read(stream, 12)
    let n = try Self.headerLength(start)
    guard Int64(n) <= size - 12 else { throw Failure.unsupported }
    let header = try Self.read(stream, n)
    let index = try Self.decode(header)
    let table = try Self.read(stream, Self.tableSize(start, index))
    sizes = try Self.sizes(index, table: table, remaining: size - Int64(12 + n + table.count))
    self.table = table
    self.prefix = start
    self.handle = stream
    self.header = header
    self.index = index
    self.length = size
  }

  private static func read(_ stream: FileHandle, _ count: Int) throws -> Data {
    var result = Data()
    while result.count < count {
      guard let data = try stream.read(upToCount: count - result.count), !data.isEmpty else { throw Failure.damaged }
      if result.isEmpty { result = data } else { result.append(data) }
    }
    return result
  }

  /// Use one validation path for the bytes just written and for later
  /// composition. A compact entry has the same identity as its literal twin.
  private static func inspect(_ url: URL, name: String, limit: Int64, stored: Int) throws -> Entry {
    try Task.checkCancellation()
    let data = try Data(contentsOf: url, options: .alwaysMapped)
    guard data.count == stored else { throw Failure.damaged }
    if name.hasSuffix(".bin"), let asset = try CompactAsset(data, limit: Int(limit)) {
      var hash = SHA256()
      try asset.each { hash.update(data: $0) }
      return Entry(path: name, sha256: hex(hash.finalize()), bytes: Int64(asset.count))
    }
    return Entry(path: name, sha256: sha(data), bytes: Int64(stored))
  }

  /// A part, a codec frame and a file can all end at different offsets.
  /// Keep only the current output descriptor. Files stay compressed on disk.
  final class Writer {
    let folder: URL
    let index: Index
    private let lengths: [Int]
    private var item = 0, offset = 0
    private var output: FileHandle?
    private var lastDirectory: URL?
    private var checked = [String: Loose]()

    init(_ index: Index, _ lengths: [Int], _ folder: URL) {
      self.index = index
      self.lengths = lengths
      self.folder = folder
    }

    func append(_ part: Data) throws {
      var cursor = part.startIndex
      while cursor < part.endIndex {
        try Task.checkCancellation()
        guard item < lengths.count else { throw Failure.damaged }
        try autoreleasepool {
          let file = index.files[item]
          let url = folder.appendingPathComponent(file.path)
          if output == nil {
            let parent = url.deletingLastPathComponent()
            if parent != lastDirectory {
              try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
              lastDirectory = parent
            }
            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
          }
          let count = min(lengths[item] - offset, part.endIndex - cursor)
          guard let stream = output else { throw Failure.damaged }
          try stream.write(contentsOf: part[cursor..<cursor + count])
          cursor += count
          offset += count
          if offset == lengths[item] {
            try stream.close()
            output = nil
            if index.kind == .base {
              var info = stat()
              guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                info.st_nlink == 1
              else { throw Failure.damaged }
              checked[file.path] = Loose(file.path, info)
            }
            guard try inspect(url, name: file.path, limit: file.bytes, stored: offset) == file
            else {
              throw Failure.damaged
            }
            item += 1
            offset = 0
          }
        }
      }
    }

    func finish() throws {
      guard item == index.files.count, output == nil else { throw Failure.damaged }
    }

    // Only the files we actually inspected can seed a receipt. A staged file
    // changed during validation or an existing destination cannot qualify.
    func rememberBase(at root: URL, in store: URL) {
      guard index.kind == .base, item == index.files.count else { return }
      var count = 0
      let stamp = try? InstalledContent.inventoryStamp(root, revision: index.revision) {
        name, info in
        guard info.st_nlink == 1, self.checked[name] == Loose(name, info) else {
          throw Failure.damaged
        }
        count += 1
      }
      guard let stamp, count == item else { return }
      save(index.files, stamp: stamp, in: store)
    }
  }

  @discardableResult
  func extract(to folder: URL, expected: String?) throws -> Writer {
    var archive = SHA256()
    if expected != nil {
      archive.update(data: prefix)
      archive.update(data: header)
      archive.update(data: table)
    }
    let writer = Writer(index, sizes, folder)
    // FileHandle can autorelease each chunk until the entire import ends.
    while let part = try autoreleasepool(invoking: { try handle.read(upToCount: 1 << 20) }),
      !part.isEmpty
    {
      if expected != nil { archive.update(data: part) }
      try writer.append(part)
    }
    try writer.finish()
    if let expected, Self.hex(archive.finalize()) != expected { throw Failure.damaged }
    return writer
  }

  // One app-owned receipt per revision, outside generations and imported
  // layers. Any missing, stale or unreadable receipt costs a full scan.
  private static func save(_ files: [Entry], stamp: Data, in store: URL) {
    let url = store.appendingPathComponent("base-inventory.stamp")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    guard let payload = try? encoder.encode(files), payload.count <= indexLimit,
      let receipt = InstalledContent.inventoryReceipt(payload, stamp: stamp)
    else { return }
    do {
      try InstalledContent.checkPath(url)
      try (receipt + payload).write(to: url, options: .atomic)
    } catch {
      // Low space or a blocked receipt path only disables this optimization.
      return
    }
  }

  private static func load(
    _ store: URL, stamp: Data, revision: String, expected: String
  ) throws -> [String: Entry] {
    // Foundation may shorten /private/var to /var. Resolve the checked
    // store first so O_NOFOLLOW_ANY never needs to follow that system link.
    let url = try directory(store).appendingPathComponent("base-inventory.stamp")
    let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
    guard fd >= 0 else { throw Failure.missing }
    let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? stream.close() }
    var info = stat()
    let count = SHA256.Digest.byteCount
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
      info.st_size > count, info.st_size <= indexLimit + count
    else { throw Failure.damaged }
    let receipt = try read(stream, count)
    let payload = try read(stream, Int(info.st_size) - count)
    guard InstalledContent.inventoryReceipt(payload, stamp: stamp) == receipt else {
      throw Failure.damaged
    }
    let files = try JSONDecoder().decode([Entry].self, from: payload)
    try checkFiles(files)
    guard generation(files, revision) == expected else { throw Failure.damaged }
    return Dictionary(uniqueKeysWithValues: files.map { ($0.path, $0) })
  }

  // Building and installing a personal pack use exactly the same public
  // files. Reuse one verified inventory only while that tree is unchanged.
  private struct CheckedFiles: Sendable {
    let root: URL
    let revision, generation: String
    let stamp: Data
    let entries: [String: Entry]
  }

  private static let last = OSAllocatedUnfairLock<CheckedFiles?>(initialState: nil)

  static func installed(
    _ root: URL, _ revision: String, _ generation: String, baseIn store: URL?
  ) throws -> [String: Entry] {
    let before = try InstalledContent.inventoryStamp(root, revision: revision)
    if let hit = last.withLock({ $0 }), hit.root == root, hit.revision == revision,
      hit.generation == generation, hit.stamp == before
    {
      return hit.entries
    }
    let saved = store.flatMap {
      try? load($0, stamp: before, revision: revision, expected: generation)
    }
    let files = try saved ?? inventory(root, revision, generation)
    guard try InstalledContent.inventoryStamp(root, revision: revision) == before else {
      throw Failure.damaged
    }
    if saved == nil, let store {
      save(files.values.sorted { $0.path < $1.path }, stamp: before, in: store)
    }
    last.withLock {
      $0 = CheckedFiles(
        root: root, revision: revision, generation: generation,
        stamp: before, entries: files)
    }
    return files
  }

  static func inventory(_ folder: URL, _ revision: String, _ expected: String?) throws -> [String: Entry] {
    try InstalledContent.checkPath(folder)
    var failure: Error?
    let keys: Set<URLResourceKey> = [
      .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey,
    ]
    guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
        errorHandler: { _, error in
          failure = error
          return false
        })
    else { throw Failure.missing }
    var files = [String: Entry]()
    var size: Int64 = 0
    for case let url as URL in enumerator {
      try autoreleasepool {
        let info = try url.resourceValues(forKeys: keys)
        let depth = enumerator.level
        guard (1...8).contains(depth), info.isSymbolicLink != true else { throw Failure.invalid }
        if info.isDirectory == true { return }
        guard info.isRegularFile == true, let n = info.fileSize, n > 0,
          files.count < countLimit, Int64(n) <= fileLimit, Int64(n) <= byteLimit-size
        else { throw Failure.unsupported }
        // Enumeration may canonicalize /var to /private/var on Apple platforms.
        let name = url.pathComponents.suffix(depth).joined(separator: "/")
        try path(name)
        let member = try inspect(
          url, name: name, limit: min(fileLimit, byteLimit - size), stored: n)
        size += member.bytes
        files[name] = member
      }
    }
    if let failure { throw failure }
    let digest = try identity(files, revision)
    if let expected, digest != expected { throw Failure.damaged }
    return files
  }
}

extension NativeArchive {
  /// Hold only a sorted inventory and one frame of input and output. Open each
  /// file without following links and reject a changed source before publishing.
  struct Loose: Equatable {
    let name: String
    let bytes: Int64
    let device: dev_t
    let inode: ino_t
    let mode: mode_t
    let modified, modifiedNanoseconds, changed, changedNanoseconds: Int

    init(_ name: String, _ info: stat) {
      self.name = name
      bytes = info.st_size
      device = info.st_dev
      inode = info.st_ino
      mode = info.st_mode
      modified = info.st_mtimespec.tv_sec
      modifiedNanoseconds = info.st_mtimespec.tv_nsec
      changed = info.st_ctimespec.tv_sec
      changedNanoseconds = info.st_ctimespec.tv_nsec
    }
  }

  static func directory(_ url: URL) throws -> URL {
    var info = stat()
    guard url.isFileURL, lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
      let canonical = realpath(url.path, nil)
    else { throw Failure.invalid }
    defer { free(canonical) }
    return URL(fileURLWithPath: String(cString: canonical), isDirectory: true)
  }

  static func looseFiles(_ folder: URL) throws -> [Loose] {
    var failure: Error?
    guard
      let scan = FileManager.default.enumerator(
        at: folder, includingPropertiesForKeys: [],
        errorHandler: { _, error in
          failure = error
          return false
        })
    else { throw Failure.missing }
    var result = [Loose]()
    var total: Int64 = 0
    for case let file as URL in scan {
      try Task.checkCancellation()
      guard (1...8).contains(scan.level) else { throw Failure.invalid }
      let name = file.pathComponents.suffix(scan.level).joined(separator: "/")
      var info = stat()
      guard lstat(file.path, &info) == 0 else { throw Failure.damaged }
      let type = info.st_mode & S_IFMT
      try path(name, file: type != S_IFDIR)
      if type == S_IFDIR { continue }
      guard type == S_IFREG, info.st_nlink == 1 else { throw Failure.invalid }
      guard result.count < countLimit, (1...fileLimit).contains(info.st_size),
        info.st_size <= byteLimit - total
      else { throw Failure.unsupported }
      total += info.st_size
      result.append(Loose(name, info))
    }
    if let failure { throw failure }
    return result.sorted { $0.name < $1.name }
  }

  static func word(_ value: Int) -> Data {
    var number = UInt32(value).littleEndian
    return withUnsafeBytes(of: &number) { Data($0) }
  }

  static func encoded(_ data: Data) -> Data? {
    var output = Data(count: data.count)
    let length = output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
      data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
        compression_encode_buffer(
          dst.bindMemory(to: UInt8.self).baseAddress!, dst.count,
          src.bindMemory(to: UInt8.self).baseAddress!, src.count, nil, COMPRESSION_BROTLI)
      }
    }
    guard length > 0, length < data.count else { return nil }
    output.count = length
    return output
  }

  static func append(_ item: Loose, from folder: URL, to output: FileHandle) throws -> (Entry, Int)
  {
    let url = folder.appendingPathComponent(item.name)
    let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
    guard fd >= 0 else { throw Failure.damaged }
    let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? input.close() }
    func unchanged() throws {
      var info = stat()
      guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
        Loose(item.name, info) == item
      else { throw Failure.damaged }
    }
    try unchanged()
    var hash = SHA256()
    let frame = 4 << 20
    let size = Int(item.bytes)
    var compact = item.name.hasSuffix(".bin") && size >= 4096
    var stored = 0
    for start in stride(from: 0, to: size, by: frame) {
      try Task.checkCancellation()
      try autoreleasepool {
        let bytes = try read(input, min(frame, size - start))
        hash.update(data: bytes)
        if start == 0 && item.name.hasSuffix(".bin") && bytes.starts(with: "SDBLOCK1".utf8) {
          throw Failure.invalid  // the compiler must supply loose binary data
        }
        let compressed = compact ? encoded(bytes) : nil
        if start == 0 && compact {
          // The first block must pay for the entire frame table. All later
          // frames may be literals and the stored file will still be smaller.
          let overhead = 12 + 5 * ((size + frame - 1) / frame)
          compact = (compressed?.count ?? bytes.count) + overhead < bytes.count
          if compact {
            try output.write(contentsOf: Data("SDBLOCK1".utf8) + word(size))
            stored += 12
          }
        }
        let payload = compact ? (compressed ?? bytes) : bytes
        if compact {
          try output.write(contentsOf: Data([compressed == nil ? 0 : 1]) + word(payload.count))
          stored += 5
        }
        try output.write(contentsOf: payload)
        stored += payload.count
      }
    }
    try unchanged()
    return (Entry(path: item.name, sha256: hex(hash.finalize()), bytes: item.bytes), stored)
  }

  static func writePersonal(
    _ folder: URL, revision: String, base: String,
    original: [String: Entry], to output: FileHandle,
    progress: (Int, Int) -> Void
  ) throws -> ContentStore.Info {
    let inputs = try looseFiles(folder)
    let zero = String(repeating: "0", count: 64)
    var entries = inputs.map { Entry(path: $0.name, sha256: zero, bytes: $0.bytes) }
    try checkFiles(entries)
    func header(_ generation: String) throws -> Data {
      let index = Index(
        version: 1, revision: revision, generation: generation, base: base,
        rights: nil, kind: .overlay, files: entries, remove: [], replace: [])
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      return try encoder.encode(index)
    }

    // Hashes are fixed width. Reserve the header and lengths, then fill them
    // from the exact data streamed to the archive in a single pass.
    let length = try header(zero).count
    guard length <= indexLimit else { throw Failure.unsupported }
    try output.seek(toOffset: UInt64(12 + length + 4 * entries.count))
    var table = Data()
    var combined = original
    for (i, item) in inputs.enumerated() {
      let (entry, stored) = try append(item, from: folder, to: output)
      entries[i] = entry
      combined[entry.path] = entry
      table.append(word(stored))
      progress(i + 1, inputs.count)
      try Task.checkCancellation()
    }
    let bytes = try output.offset()
    let generation = try identity(combined, revision)
    let index = try header(generation)
    guard index.count == length, bytes <= byteLimit + Int64(indexLimit + 12) else {
      throw Failure.unsupported
    }
    _ = try decode(index)
    try output.seek(toOffset: 0)
    try output.write(contentsOf: compact + word(length) + index + table)
    guard try looseFiles(folder) == inputs else { throw Failure.damaged }
    return ContentStore.Info(
      revision: revision, kind: .overlay, generation: generation,
      layerID: sha(index), base: base, rights: nil, bytes: Int64(bytes))
  }
}
