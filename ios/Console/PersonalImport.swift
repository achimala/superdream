import CryptoKit
import Foundation
import Observation
import PlatformKit

/// A picked URL remains security scoped for the entire job, including work
/// still unwinding after cancellation. Nothing here reopens a source on launch.
struct PersonalInput: Sendable {
  enum Kind: String, Codable, Sendable { case files, folder, zip, github }
  struct Reference: Codable, Sendable {
    let kind: Kind
    let repository: URL?
    let bookmarks: [Data]

    func reopen() async throws -> PersonalInput {
      if kind == .github {
        guard let repository, ModelSource.isSnapshot(repository) else {
          throw ImportProblem.changed
        }
        return try await PersonalInput.open(kind, [repository])
      }
      guard !bookmarks.isEmpty else { throw ImportProblem.permission }
      let urls = try bookmarks.map { data in
        var stale = false
        let url = try URL(
          resolvingBookmarkData: data, options: [.withoutUI],
          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, url.isFileURL else { throw ImportProblem.permission }
        return url
      }
      return try await PersonalInput.open(kind, urls)
    }
  }

  private final class Access: Sendable {
    let opened: [URL]
    init(_ files: [URL]) { opened = files.filter { $0.startAccessingSecurityScopedResource() } }
    deinit { for url in opened { url.stopAccessingSecurityScopedResource() } }
  }

  let source: ModelSource
  let reference: Reference
  private let access: Access

  static func open(_ kind: Kind, _ urls: [URL]) async throws -> Self {
    guard let first = urls.first, kind == .files || urls.count == 1 else {
      throw ImportProblem.permission
    }
    let local = kind == .github ? [] : urls
    guard local.allSatisfy(\.isFileURL) else { throw ImportProblem.permission }
    let access = Access(local)
    let source: ModelSource
    switch kind {
    case .github: source = try await .github(first)
    case .files: source = try .files(local)
    case .folder: source = try .folder(first)
    case .zip: source = try .zip(first)
    }
    // A provider may offer only a one-time grant. Conversion still works,
    // and completed models can be resumed without the grant.
    let bookmarks = try? local.map { file in
      try Task.checkCancellation()
      return try file.bookmarkData(
        options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    }
    try Task.checkCancellation()
    return Self(
      source: source,
      reference: Reference(
        kind: kind, repository: source.repositorySnapshot,
        bookmarks: bookmarks ?? []), access: access)
  }

  func read(_ path: String, progress: @escaping ModelSource.Progress) async throws -> Data {
    defer { withExtendedLifetime(access) {} }
    return try await source.read(path: path, progress: progress)
  }
}

enum ImportProblem: LocalizedError {
  case permission, changed
  case unavailable(String)
  case invalid, empty
  var errorDescription: String? {
    switch self {
    case .permission: return "Choose the original files again to finish this import."
    case .changed: return "The source changed. Scan it again to review the new matches."
    case .unavailable: return "This model needs to be converted again."
    case .invalid: return "This conversion could not be verified."
    case .empty: return "Select at least one compatible model."
    }
  }
}

struct PersonalCandidate: Identifiable, Sendable {
  let path: String
  let size: Int
  let suggestions: [String]
  let conflict: Bool
  var id: String { path }
  var filename: String { String(path.split(separator: "/").last ?? "") }
  var supportedSize: Bool { (20...ModelSource.maximumModelBytes).contains(size) }

}

struct PersonalMatches: Sendable {
  var candidates: [PersonalCandidate] = []
  var conflicts = 0
  var unmatched = 0
  var sizes = [String: Int]()
  var targets = [String: String]()

  init() {}
  init(_ source: ModelSource, adapter: any PersonalArtwork) throws {
    let slots = Set(adapter.slots.map(\.id))
    var claims: [String: Int] = [:]
    let matches = try source.inventory.map { file -> [String] in
      try Task.checkCancellation()
      var found = Set<String>()
      let ids = adapter.propose(file.path).filter {
        slots.contains($0) && found.insert($0).inserted
      }
      for key in ids { claims[key, default: 0] += 1 }
      return ids
    }
    var unknown: [PersonalCandidate] = []
    for (entry, ids) in zip(source.inventory, matches) {
      try Task.checkCancellation()
      sizes[entry.path] = entry.size
      if ids.count == 1 { targets[entry.path] = ids[0] }
      let conflict = ids.count > 1 || ids.contains(where: { claims[$0, default: 0] > 1 })
      let row = PersonalCandidate(
        path: entry.path, size: entry.size, suggestions: ids, conflict: conflict)
      if conflict { conflicts += 1 }
      if ids.isEmpty { unknown.append(row) } else { candidates.append(row) }
    }
    unmatched = unknown.count
    candidates += unknown
  }
}

struct PersonalJob: Codable, Sendable {
  struct Choice: Codable, Sendable {
    let path: String
    let size: Int
    let slot: String
  }
  let id: UUID
  let name: String
  let reference: PersonalInput.Reference
  let choices: [Choice]

  // The plan survives a restart. Keep just the approved models and a display
  // name, never the snapshot URL, revision, security bookmarks or local path.
  func artworkSource(id: String, included: Set<String>) -> ContentStore.ArtworkSource {
    let origin: String?
    if reference.kind == .github {
      if let snapshot = reference.repository, ModelSource.isSnapshot(snapshot) {
        origin = snapshot.pathComponents.dropFirst().prefix(2).joined(separator: "/")
      } else {
        origin = nil
      }
    } else {
      origin = name.contains("/") ? nil : name
    }
    var filenames = [String: String]()
    for choice in choices where included.contains(choice.slot) {
      filenames[choice.slot] = choice.path
    }
    return ContentStore.ArtworkSource(id: id, origin: origin, filenames: filenames).sanitized
  }
}

struct ConvertedArtwork: Sendable {
  let slot: String
  let source: String
  let report: MotionReport
  let folder: URL
  let bytes: Int64
  var choiceKey: String { source + slot }
}

/// Private, evictable conversion cache. A checkpoint holds only the content
/// hash for one selected file. Model bytes never enter the plan or preferences.
struct PersonalCache: Sendable {
  private struct Record: Codable {
    let motion: MotionReport
    let digest: String
  }

  let folder: URL
  private let namespace: String
  private var draft: URL { folder.appendingPathComponent("plan.json") }

  init(revision: String, generation: String, version: String, root: URL = .cachesDirectory) {
    namespace = Self.hash([revision, generation, version])
    folder = root.appendingPathComponent("PersonalArtwork/" + namespace, isDirectory: true)
  }

  private static func hex(_ hash: SHA256.Digest) -> String {
    hash.map { String(format: "%02x", $0) }.joined()
  }

  private static func hash(_ parts: [String]) -> String {
    var hasher = SHA256()
    for part in parts {
      hasher.update(data: Data("\(part.utf8.count):".utf8))
      hasher.update(data: Data(part.utf8))
    }
    return hex(hasher.finalize())
  }

  func previous() throws -> PersonalJob? {
    guard FileManager.default.fileExists(atPath: draft.path) else { return nil }
    let job = try JSONDecoder().decode(PersonalJob.self, from: Data(contentsOf: draft))
    guard !job.choices.isEmpty, Set(job.choices.map(\.slot)).count == job.choices.count,
      Set(job.choices.map(\.path)).count == job.choices.count
    else { throw ImportProblem.invalid }
    return job
  }

  @discardableResult
  func begin(_ job: PersonalJob) throws -> [String: Bool] {
    let decisions = try review()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(job).write(to: draft, options: .atomic)
    return decisions
  }

  // Serialize tiny review writes and resume reads across sheet presentations.
  private static let reviews = DispatchQueue(label: "PersonalArtwork.Reviews")

  // Decisions apply only to an identical content digest and slot in this
  // revision, generation and adapter version, even after editing a plan.
  private var decisions: URL { folder.appendingPathComponent("review.json") }

  func review() throws -> [String: Bool] {
    try Self.reviews.sync {
      guard FileManager.default.fileExists(atPath: decisions.path) else { return [:] }
      return try JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: decisions))
    }
  }

  func remember(_ choices: [String: Bool], failure: @escaping @Sendable () -> Void) {
    let url = decisions
    Self.reviews.async {
      do { try JSONEncoder().encode(choices).write(to: url, options: .atomic) } catch { failure() }
    }
  }

  func clear() throws {
    try Self.reviews.sync {
      if FileManager.default.fileExists(atPath: folder.path) {
        try FileManager.default.removeItem(at: folder)
      }
    }
  }

  private func checkpoint(_ job: PersonalJob, _ choice: PersonalJob.Choice) -> URL {
    folder.appendingPathComponent(
      "resume-" + Self.hash([job.id.uuidString, choice.path, choice.slot]))
  }

  func resume(_ job: PersonalJob, _ choice: PersonalJob.Choice) throws -> ConvertedArtwork {
    let source = try String(contentsOf: checkpoint(job, choice), encoding: .utf8)
    return try verified(slot: choice.slot, source: source)
  }

  private func location(_ slot: String, _ source: String) -> URL {
    folder.appendingPathComponent(Self.hash([namespace, slot, source]), isDirectory: true)
  }

  private func verified(slot: String, source: String) throws -> ConvertedArtwork {
    let entry = location(slot, source)
    try InstalledContent.checkPath(entry)
    let metadata = entry.appendingPathComponent("report.json")
    try InstalledContent.checkPath(metadata)
    let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: metadata))
    let payload = entry.appendingPathComponent("model", isDirectory: true)
    let identity = try fingerprint(payload, report: record.motion, key: entry.lastPathComponent)
    guard identity.digest == record.digest else { throw ImportProblem.invalid }
    return ConvertedArtwork(
      slot: slot, source: source, report: record.motion, folder: payload, bytes: identity.size)
  }

  func verify(_ model: ConvertedArtwork) throws -> URL {
    guard let checked = try? verified(slot: model.slot, source: model.source),
      checked.report.status != .unsupported, checked.report.status == model.report.status,
      checked.report.note == model.report.note
    else {
      try Task.checkCancellation()
      throw ImportProblem.unavailable(model.slot)
    }
    return checked.folder
  }

  private func fingerprint(_ root: URL, report: MotionReport, key: String) throws -> (
    digest: String, size: Int64
  ) {
    try InstalledContent.checkPath(root)
    if report.status == .unsupported {
      guard !FileManager.default.fileExists(atPath: root.path) else { throw ImportProblem.invalid }
      return (Self.hash([key, report.status.rawValue, report.note]), 0)
    }
    var failure: Error?
    guard
      let scanner = FileManager.default.enumerator(
        at: root,
        includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey],
        errorHandler: { _, error in
          failure = error
          return false
        })
    else { throw ImportProblem.invalid }
    var members = [String]()
    var total: Int64 = 0
    for case let file as URL in scanner {
      try Task.checkCancellation()
      let info = try file.resourceValues(forKeys: [
        .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey,
      ])
      guard info.isSymbolicLink == false, scanner.level <= 32 else { throw ImportProblem.invalid }
      if info.isDirectory == true { continue }
      guard info.isRegularFile == true, members.count < 32768 else { throw ImportProblem.invalid }
      let path = file.pathComponents.suffix(scanner.level).joined(separator: "/")
      let sha: String = try autoreleasepool {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 256 << 10), !data.isEmpty {
          try Task.checkCancellation()
          hash.update(data: data)
          total += Int64(data.count)
        }
        return Self.hex(hash.finalize())
      }
      members.append(Self.hash([path, sha]))
    }
    if let failure { throw failure }
    guard !members.isEmpty, total > 0 else { throw ImportProblem.invalid }
    return (Self.hash([key, report.status.rawValue, report.note] + members.sorted()), total)
  }

  func convert(
    _ bytes: Data, choice: PersonalJob.Choice, job: PersonalJob,
    adapter: any PersonalArtwork
  ) throws -> ConvertedArtwork {
    let digest = Self.hex(SHA256.hash(data: bytes))
    let target = location(choice.slot, digest)
    let fm = FileManager.default
    let result: ConvertedArtwork
    if let existing = try? verified(slot: choice.slot, source: digest) {
      result = existing
    } else {
      try Task.checkCancellation()
      let work = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
      try fm.createDirectory(at: work, withIntermediateDirectories: true)
      defer { try? fm.removeItem(at: work) }
      let payload = work.appendingPathComponent("model", isDirectory: true)
      let report = try adapter.convert(bytes, slot: choice.slot, to: payload)
      try Task.checkCancellation()
      if report.status == .unsupported && fm.fileExists(atPath: payload.path) {
        try fm.removeItem(at: payload)
      }
      let identity = try fingerprint(payload, report: report, key: target.lastPathComponent)
      let metadata = try JSONEncoder().encode(Record(motion: report, digest: identity.digest))
      try metadata.write(to: work.appendingPathComponent("report.json"))
      if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
      try fm.moveItem(at: work, to: target)
      result = try verified(slot: choice.slot, source: digest)
    }
    try digest.write(to: checkpoint(job, choice), atomically: true, encoding: .utf8)
    return result
  }
}

/// Drop the temporary archive when the import sheet and any export picker
/// finish using it. The installed generation and user copies are independent.
final class PersonalArchive: Sendable {
  let directory: URL
  let file: URL
  let count: Int
  let bytes: Int64
  let source: ContentStore.ArtworkSource?

  init(
    _ models: [ConvertedArtwork], job: PersonalJob, cache: PersonalCache,
    adapter: any PersonalArtwork,
    store: ContentStore, revision: String, generation: String,
    progress: @Sendable (Int, Int) -> Void
  ) throws {
    let fm = FileManager.default
    let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
    do {
      var payload = [String: URL]()
      for item in models {
        try Task.checkCancellation()
        guard item.report.status != .unsupported, payload[item.slot] == nil else {
          throw ImportProblem.invalid
        }
        payload[item.slot] = try cache.verify(item)
      }
      guard !payload.isEmpty else { throw ImportProblem.empty }
      let input = scratch.appendingPathComponent("artwork", isDirectory: true)
      try adapter.assemble(payload, to: input)
      defer { try? fm.removeItem(at: input) }
      try Task.checkCancellation()
      let date = DateFormatter()
      date.locale = Locale(identifier: "en_US_POSIX")
      date.dateFormat = "yyyy-MM-dd HH-mm"
      let output = scratch.appendingPathComponent(
        "Personal artwork " + date.string(from: Date()) + ".dreampack")
      let info = try store.makePersonal(
        input, for: revision, expectedGeneration: generation,
        to: output, progress: progress)
      try Task.checkCancellation()
      directory = scratch
      file = output
      bytes = info.bytes
      count = payload.count
      source = info.layerID.map { job.artworkSource(id: $0, included: Set(payload.keys)) }
    } catch {
      try? fm.removeItem(at: scratch)
      throw error
    }
  }

  deinit { try? FileManager.default.removeItem(at: directory) }
}

private func personalWorker<T: Sendable>(_ action: @escaping @Sendable () async throws -> T)
  async throws -> T
{
  let worker = Task.detached(priority: .userInitiated) {
    try Task.checkCancellation()
    return try await action()
  }
  return try await withTaskCancellationHandler {
    try await worker.value
  } onCancel: {
    worker.cancel()
  }
}

@Observable @MainActor final class PersonalSession {
  enum Stage { case source, matches, motion, archive, installed }

  let adapter: any PersonalArtwork
  let store: ContentStore
  let revision, generation: String
  let beforeChange: @MainActor () throws -> Void
  let installed: @MainActor (URL) -> Void
  private(set) var stage = Stage.source
  private(set) var slots = [PersonalSlot]()
  private(set) var titles = [String: PersonalSlot]()
  private(set) var input: PersonalInput?
  private(set) var matches = PersonalMatches()
  var candidates: [PersonalCandidate] { matches.candidates }
  private(set) var selected = [String: String]()  // slot to source path
  private(set) var targets = [String: String]()  // source path to suggested or corrected slot
  private(set) var job: PersonalJob?
  private(set) var results = [String: ConvertedArtwork]()
  private(set) var failures = [String: String]()
  private(set) var archive: PersonalArchive?
  private(set) var included = Set<String>()
  private var review = [String: Bool]()
  var saved = false
  var message: String?
  var activity: String?
  var detail: String?
  var fraction: Double?
  var cancelling = false
  private(set) var previewing = false
  private var task: Task<Void, Never>?
  private var cache: PersonalCache?
  private let cacheDirectory: URL
  private var progressID = UUID()

  init(
    adapter: any PersonalArtwork, store: ContentStore, revision: String, generation: String,
    beforeChange: @escaping @MainActor () throws -> Void,
    installed: @escaping @MainActor (URL) -> Void, cacheDirectory: URL = .cachesDirectory
  ) {
    self.adapter = adapter
    self.store = store
    self.revision = revision
    self.generation = generation
    self.beforeChange = beforeChange
    self.installed = installed
    self.cacheDirectory = cacheDirectory
  }

  private func run(_ title: String, _ action: @escaping @MainActor () async throws -> Void) {
    guard task == nil else { return }
    message = nil
    activity = title
    fraction = nil
    detail = nil
    cancelling = false
    task = Task {
      defer {
        self.task = nil
        self.activity = nil
        self.cancelling = false
        self.progressID = UUID()
      }
      do { try await action() } catch is CancellationError {} catch {
        if case ImportProblem.unavailable(let slot) = error {
          self.results[slot] = nil
          self.included.remove(slot)
          self.failures[slot] = error.localizedDescription
        }
        self.message = error.localizedDescription
      }
    }
  }

  func cancel() {
    guard let task else { return }
    cancelling = true
    task.cancel()
  }

  func prepare() {
    guard cache == nil else { return }
    let adapter = adapter
    let revision = revision
    let generation = generation
    let root = cacheDirectory
    run(I18n.ui("Checking saved work")) {
      let (slots, cache) = try await personalWorker {
        (
          adapter.slots,
          PersonalCache(
            revision: revision, generation: generation, version: adapter.version, root: root)
        )
      }
      self.slots = slots
      self.titles = Dictionary(slots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      self.cache = cache
      self.job = try await personalWorker { try cache.previous() }
    }
  }

  func discard() {
    guard let cache else { return }
    run(I18n.ui("Removing saved work")) {
      try await personalWorker { try cache.clear() }
      self.job = nil
      self.results.removeAll()
      self.failures.removeAll()
      self.included.removeAll()
      self.input = nil
      self.matches = PersonalMatches()
      self.stage = .source
    }
  }

  func scan(_ kind: PersonalInput.Kind, urls: [URL]) {
    let adapter = adapter
    run(I18n.ui("Looking for models")) {
      let (input, list) = try await personalWorker {
        let input = try await PersonalInput.open(kind, urls)
        return (input, try PersonalMatches(input.source, adapter: adapter))
      }
      try Task.checkCancellation()
      self.input = input
      self.matches = list
      self.targets = list.targets
      self.clearSelection()
      self.selectMatches()
      self.stage = .matches
    }
  }

  func selectMatches() {
    for item in candidates where item.supportedSize && !item.conflict && item.suggestions.count == 1
    {
      if let slot = targets[item.path], selected[slot] == nil { selected[slot] = item.path }
    }
  }

  func clearSelection() { selected.removeAll() }

  func picked(_ row: PersonalCandidate) -> Bool {
    guard let target = targets[row.path] else { return false }
    return selected[target] == row.path
  }

  func assign(_ row: PersonalCandidate, to slot: String?) {
    if let previous = targets[row.path], selected[previous] == row.path {
      selected[previous] = nil
    }
    guard let slot, titles[slot] != nil, row.supportedSize else { return }
    targets[row.path] = slot
    selected[slot] = row.path
  }

  func back() {
    guard task == nil else { return }
    switch stage {
    case .matches:
      input = nil
      targets = [:]
      matches = PersonalMatches()
      clearSelection()
      stage = .source
    case .motion: stage = input == nil ? .source : .matches
    case .archive:
      archive = nil
      saved = false
      stage = .motion
    case .source, .installed: break
    }
  }

  func convert() {
    guard let input, let cache, !selected.isEmpty else { return }
    let choices = candidates.compactMap { row -> PersonalJob.Choice? in
      guard let slot = targets[row.path], selected[slot] == row.path else { return nil }
      return .init(path: row.path, size: row.size, slot: slot)
    }
    let job = PersonalJob(
      id: UUID(), name: input.source.name, reference: input.reference, choices: choices)
    run(I18n.ui("Preparing models")) {
      // Keep the short atomic plan write independent of the cancel button.
      // A stop during preparation must still leave a resumable selection.
      let decisions = try await Task.detached(priority: .userInitiated) {
        try cache.begin(job)
      }.value
      self.job = job
      self.results = [:]
      self.failures = [:]
      self.included = []
      self.review = decisions
      self.stage = .motion
      try Task.checkCancellation()
      try await self.process(job, cache: cache)
    }
  }

  func resume() {
    guard let job, let cache else { return }
    run(I18n.ui("Checking completed models")) {
      let (restored, review) = try await personalWorker {
        var results = [String: ConvertedArtwork]()
        for item in job.choices {
          try Task.checkCancellation()
          if let result = try? cache.resume(job, item) { results[item.slot] = result }
        }
        return (results, try cache.review())
      }
      try Task.checkCancellation()
      self.results = restored
      self.review = review
      self.included = Set(restored.values.filter(self.shouldInclude).map(\.slot))
      self.failures = [:]
      self.stage = .motion
      self.input = nil
      if restored.count < job.choices.count { try await self.process(job, cache: cache) }
    }
  }

  func retry() {
    guard let job, let cache else { return }
    run(I18n.ui("Continuing import")) { try await self.process(job, cache: cache) }
  }

  private func process(_ job: PersonalJob, cache: PersonalCache) async throws {
    let adapter = adapter
    if input == nil {
      let (input, list) = try await personalWorker {
        let input = try await job.reference.reopen()
        let list = try PersonalMatches(input.source, adapter: adapter)
        guard job.choices.allSatisfy({ list.sizes[$0.path] == $0.size }) else {
          throw ImportProblem.changed
        }
        return (input, list)
      }
      self.input = input
      matches = list
      selected = Dictionary(uniqueKeysWithValues: job.choices.map { ($0.slot, $0.path) })
      targets = list.targets
      for item in job.choices { targets[item.path] = item.slot }
    }
    guard let input else { throw ImportProblem.permission }
    let count = job.choices.count
    for (index, item) in job.choices.enumerated() where results[item.slot] == nil {
      try Task.checkCancellation()
      activity = I18n.format("Preparing %@ of %@", String(index + 1), String(count))
      detail = titles[item.slot]?.name ?? item.path
      fraction = Double(index) / Double(count)
      let id = UUID()
      progressID = id
      failures[item.slot] = nil
      do {
        let result = try await personalWorker { [weak self] in
          let bytes = try await input.read(item.path) { [weak self] received, total in
            Task { @MainActor in
              guard let self, self.progressID == id else { return }
              self.fraction =
                (Double(index) + 0.7 * Double(received) / Double(max(total, 1))) / Double(count)
            }
          }
          try Task.checkCancellation()
          return try cache.convert(bytes, choice: item, job: job, adapter: adapter)
        }
        results[item.slot] = result
        if shouldInclude(result) {
          included.insert(item.slot)
        }
      } catch {
        try Task.checkCancellation()
        if error is CancellationError { throw error }
        failures[item.slot] = error.localizedDescription
        if ModelSource.shouldPause(after: error)
          || (error as? CocoaError)?.code == .fileWriteOutOfSpace
        {
          throw error
        }
      }
    }
  }

  private func shouldInclude(_ model: ConvertedArtwork) -> Bool {
    model.report.status != .unsupported
      && (review[model.choiceKey] ?? true)
  }

  func toggle(_ model: ConvertedArtwork) {
    guard model.report.status != .unsupported else { return }
    if included.remove(model.slot) == nil { included.insert(model.slot) }
    review[model.choiceKey] = included.contains(model.slot)
    saveReview()
  }

  // Selection belongs to the player. A motion rating describes the result,
  // and must never silently undo a choice made on the matching screen.
  func selectUsable(animatedOnly: Bool) {
    var selection = Set<String>()
    var choices = review
    for model in results.values where model.report.status != .unsupported {
      let selected = !animatedOnly || model.report.status != .staticPose
      if selected { selection.insert(model.slot) }
      choices[model.choiceKey] = selected
    }
    included = selection
    review = choices
    saveReview()
  }

  private func saveReview() {
    guard let cache, let job else { return }
    cache.remember(review) { [weak self] in
      Task { @MainActor in
        guard let self, self.job?.id == job.id else { return }
        self.message = I18n.ui(
          "Your last change could not be saved for later. Check available storage.")
      }
    }
  }

  func preview(_ item: ConvertedArtwork, show: @escaping @MainActor (URL) -> Void) {
    guard let cache, task == nil else { return }
    previewing = true
    run(I18n.ui("Checking preview")) {
      defer { self.previewing = false }
      let url = try await personalWorker { try cache.verify(item) }
      try Task.checkCancellation()
      show(url)
    }
  }

  func build() {
    guard let cache, let job else { return }
    let models = included.compactMap { results[$0] }
    let adapter = adapter
    let store = store
    let revision = revision
    let generation = generation
    let id = UUID()
    progressID = id
    run(I18n.ui("Building personal pack")) { [self] in
      self.archive = try await personalWorker { [weak self] in
        try PersonalArchive(
          models, job: job, cache: cache, adapter: adapter, store: store,
          revision: revision, generation: generation
        ) { [weak self] done, total in
          Task { @MainActor in
            guard let self, self.progressID == id else { return }
            self.fraction = Double(done) / Double(max(total, 1))
          }
        }
      }
      self.saved = false
      self.stage = .archive
    }
  }

  func install() {
    guard let archive, stage == .archive else { return }
    let store = store
    let adapter = adapter
    let revision = revision
    let generation = generation
    run(I18n.ui("Checking and installing")) {
      try Task.checkCancellation()
      try self.beforeChange()
      try Task.checkCancellation()
      let root = try await personalWorker {
        try store.install(
          archive.file, for: revision, expectedKind: .overlay,
          expectedGeneration: generation, artwork: archive.source, validate: adapter.validate)
      }
      // After the atomic swap, always report success, even if cancellation
      // arrived too late to prevent it.
      self.stage = .installed
      self.installed(root)
      self.input = nil
      if let cache = self.cache { try? await personalWorker { try cache.clear() } }
    }
  }
}
