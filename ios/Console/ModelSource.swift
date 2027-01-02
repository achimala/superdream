import CryptoKit
import Darwin
import Foundation
import PlatformKit
import zlib

/// A read-only list of model candidates. The caller keeps access to picked
/// URLs until the import finishes. Scanning never reads model contents.
public struct ModelSource: Sendable {
  public struct Entry: Hashable, Sendable {
    public let path: String
    public let size: Int
  }

  public typealias Progress = @Sendable (_ received: Int, _ total: Int) -> Void
  public static let maximumModelBytes = 64 << 20
  public let name: String
  public let inventory: [Entry]
  /// A durable GitHub reference must not follow branch changes on resume.
  let repositorySnapshot: URL?
  private let reader: Reader

  private enum Location: Sendable {
    case local(URL, dev_t, ino_t)
    case remote(URL, String)
    case zip(ZIP, ZIP.Member)
  }

  private struct Item: Sendable {
    let size: Int
    let location: Location
  }

  private init(
    name: String, items: [String: Item], session: URLSession? = nil,
    repositorySnapshot: URL? = nil
  ) throws {
    try Task.checkCancellation()
    guard !items.isEmpty else { throw SourceError.empty }
    self.name = name
    self.repositorySnapshot = repositorySnapshot
    inventory = items.map { Entry(path: $0.key, size: $0.value.size) }
      .sorted { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }
    reader = Reader(items: items, session: session)
  }

  static func isSnapshot(_ url: URL) -> Bool {
    (try? Repository(url).pinnedCommit) != nil
  }

  /// Pause a batch for service-wide failures. An individual missing,
  /// malformed or unsupported file can still be skipped independently.
  static func shouldPause(after error: Error) -> Bool {
    switch error {
    case SourceError.rateLimit, SourceError.unavailable, is URLError: true
    default: false
    }
  }

  public static func github(_ url: URL) async throws -> Self {
    try await github(url, protocolClass: nil)
  }

  /// Fetch metadata for one immutable snapshot. Scope the recursive tree to
  /// the requested directory so unrelated branches of a large tree stay out.
  static func github(_ url: URL, protocolClass: URLProtocol.Type?) async throws -> Self {
    let repo = try Repository(url)
    let session = ModelTransfer.session(protocolClass)
    var handedOff = false
    defer { if !handedOff { session.invalidateAndCancel() } }
    let (commit, folders) = try await repo.resolve(session)
    var budget = TreeBudget()
    var treeID = commit.commit.tree.sha
    for folder in folders {
      let tree = try await repo.tree(treeID, recursive: false, session, budget: &budget)
      guard
        let item = tree.first(where: {
          $0.path == folder && $0.type == "tree" && $0.mode == "040000"
        })
      else { throw SourceError.missing }
      treeID = item.sha
    }
    // Try a single recursive request per group. Never use the partial
    // response from a truncated tree. Fall back to its direct children
    // and visit each subtree separately at the same immutable revision.
    var pending = [(id: treeID, prefix: "")]
    var items = [String: Item]()
    while let group = pending.popLast() {
      var split = false
      let tree: [Repository.Node]
      do {
        tree = try await repo.tree(group.id, recursive: true, session, budget: &budget)
      } catch SourceError.largeTree {
        split = true
        tree = try await repo.tree(group.id, recursive: false, session, budget: &budget)
      }
      for file in tree {
        try Task.checkCancellation()
        if file.type == "tree" && !split { continue }
        guard !split || !file.path.contains("/") else { throw SourceError.invalid }
        let path = group.prefix + file.path
        let parts = try components(path)
        guard !parts.contains(where: { $0.hasPrefix(".") }) else { continue }
        if file.type == "tree" {
          guard file.sha != group.id, Repository.isID(file.sha) else { throw SourceError.invalid }
          guard pending.count < budget.requests else { throw SourceError.largeTree }
          pending.append((file.sha, path + "/"))
          continue
        }
        guard let size = file.size, size >= 0, Repository.isID(file.sha) else {
          throw SourceError.invalid
        }
        let url = try repo.raw(commit.sha, folders + parts)
        try add(Item(size: size, location: .remote(url, file.sha)), path: path, to: &items)
      }
    }
    let name = ([repo.name] + folders).joined(separator: "/")
    let snapshot = try repo.snapshot(url, commit: commit.sha, folders: folders)
    let result = try Self(name: name, items: items, session: session, repositorySnapshot: snapshot)
    handedOff = true
    return result
  }

  /// Synchronous file metadata work. Call off the main actor.
  public static func folder(_ url: URL) throws -> Self {
    let root = try localURL(url)
    let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    guard values.isDirectory == true, values.isSymbolicLink == false else {
      throw SourceError.local
    }
    var problem: Error?
    guard
      let scanner = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey],
        options: [.skipsHiddenFiles, .skipsPackageDescendants],
        errorHandler: { _, error in
          problem = error
          return false
        }
      )
    else { throw SourceError.local }
    var items = [String: Item]()
    let prefix = root.path + "/"
    // Walk lazily. A large number of unrelated files does not fill the
    // model inventory or require a corresponding in-memory listing.
    while let value = autoreleasepool(invoking: { scanner.nextObject() }) {
      try Task.checkCancellation()
      try autoreleasepool {
        guard let file = value as? URL, file.path.hasPrefix(prefix) else { throw SourceError.local }
        let flags = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        if flags.isSymbolicLink == true {
          scanner.skipDescendants()
          return
        }
        guard flags.isRegularFile == true, file.pathExtension.lowercased() == "glb" else { return }
        let path = String(file.path.dropFirst(prefix.count))
        _ = try components(path)
        try add(localItem(file), path: path, to: &items)
      }
    }
    if let problem { throw problem }
    return try Self(name: root.lastPathComponent, items: items)
  }

  /// Seek to the ZIP directory without copying the archive or extracting any
  /// files. Hold the picker's security scope for subsequent selected reads.
  public static func zip(_ url: URL) throws -> Self {
    let file = try localURL(url)
    let archive = try ZIP(file)
    return try Self(name: file.lastPathComponent, items: archive.inventory())
  }

  public static func files(_ urls: [URL]) throws -> Self {
    var items = [String: Item]()
    for value in urls {
      try Task.checkCancellation()
      let file = try localURL(value)
      guard file.pathExtension.lowercased() == "glb", !file.lastPathComponent.hasPrefix(".")
      else { throw SourceError.local }
      let path = file.lastPathComponent
      _ = try components(path)
      try add(localItem(file), path: path, to: &items)
    }
    let name = urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files"
    return try Self(name: name, items: items)
  }

  /// Read exactly one inventoried GLB. No file paths supplied here are ever
  /// appended to a URL. The inventory owns every local and remote location.
  public func read(path: String, progress: @escaping Progress = { _, _ in }) async throws -> Data {
    try await reader.read(path, progress)
  }

  private static func add(_ item: Item, path: String, to items: inout [String: Item]) throws {
    guard items.count < 20_000 else { throw SourceError.largeTree }
    guard items.updateValue(item, forKey: path) == nil else { throw SourceError.duplicate }
  }

  private static func components(_ path: String) throws -> [String] {
    guard path.utf8.count <= 2048, !path.contains("\\"),
      path.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw SourceError.invalid }
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count <= 64, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
    else { throw SourceError.invalid }
    return parts.map(String.init)
  }

  private static func localURL(_ url: URL) throws -> URL {
    guard url.isFileURL, url.host.map({ $0.isEmpty || $0 == "localhost" }) ?? true,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
      !url.lastPathComponent.isEmpty
    else { throw SourceError.local }
    // Canonicalize system aliases such as /var, never a picked symlink.
    guard let parent = realpath(url.deletingLastPathComponent().path, nil) else {
      throw SourceError.local
    }
    defer { free(parent) }
    return URL(fileURLWithPath: String(cString: parent), isDirectory: true)
      .appendingPathComponent(url.lastPathComponent, isDirectory: url.hasDirectoryPath)
  }

  private static func localItem(_ file: URL) throws -> Item {
    var info = stat()
    guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0
    else { throw SourceError.local }
    return Item(size: Int(info.st_size), location: .local(file, info.st_dev, info.st_ino))
  }

  private actor Reader {
    let items: [String: Item]
    let session: URLSession?
    var busy = false

    init(items: [String: Item], session: URLSession?) {
      self.items = items
      self.session = session
    }

    deinit { session?.invalidateAndCancel() }

    func read(_ path: String, _ progress: @escaping Progress) async throws -> Data {
      try Task.checkCancellation()
      guard !busy else { throw SourceError.busy }
      guard let item = items[path] else { throw SourceError.unknown }
      guard item.size <= maximumModelBytes else { throw SourceError.largeFile }
      guard item.size >= 20 else { throw SourceError.notGLB }
      busy = true
      defer { busy = false }
      progress(0, item.size)
      let data: Data
      switch item.location {
      case .local(let file, let device, let inode):
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw SourceError.local }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          info.st_dev == device, info.st_ino == inode, info.st_size == item.size
        else { throw SourceError.changed }
        var buffer = Data()
        var last = ContinuousClock.now
        while buffer.count < item.size {
          try Task.checkCancellation()
          guard let block = try handle.read(upToCount: min(256 << 10, item.size - buffer.count)),
            !block.isEmpty
          else { throw SourceError.changed }
          buffer.append(block)
          if last.duration(to: .now) >= .milliseconds(120) {
            progress(buffer.count, item.size)
            last = .now
          }
        }
        guard try handle.read(upToCount: 1)?.isEmpty != false else { throw SourceError.changed }
        data = buffer
      case .zip(let archive, let member):
        data = try archive.read(member, size: item.size, progress: progress)
      case .remote(let url, let sha):
        guard let session else { throw SourceError.invalid }
        data = try await ModelTransfer(limit: item.size, exact: true, progress: progress)
          .fetch(url, session)
        // A Git blob ID covers the object header as well as the file bytes.
        var hash = Insecure.SHA1()
        hash.update(data: Data("blob \(item.size)\0".utf8))
        hash.update(data: data)
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == sha
        else { throw SourceError.changed }
      }
      try Task.checkCancellation()
      // Some repositories expose only a small Git LFS pointer. Parse the
      // version line as metadata. Never request the URL in the file.
      if data.count <= 1024, data.starts(with: "version ".utf8),
        let line = String(data: data, encoding: .utf8)?.split(whereSeparator: \.isNewline).first,
        let spec = URLComponents(string: String(line.dropFirst(8))),
        spec.scheme == "https", spec.host == "git-lfs.github.com", spec.path == "/spec/v1"
      {
        throw SourceError.lfs
      }
      let header = data.withUnsafeBytes { bytes in
        (0..<5).map {
          UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))
        }
      }
      guard header[0] == 0x4654_6C67, header[1] == 2, header[2] == data.count,
        header[3] > 0, header[3] % 4 == 0, header[3] <= data.count - 20,
        header[4] == 0x4E4F_534A
      else { throw SourceError.notGLB }
      progress(data.count, item.size)
      return data
    }
  }
}

extension ModelSource {
  // Cap the complete metadata walk, including unsuccessful recursive
  // requests, independently of the 20,000-model inventory limit.
  private struct TreeBudget {
    var requests = 48
    var bytes = 96 << 20
  }

  private struct Repository: Sendable {
    let name: String
    let selection: [String]

    init(_ url: URL) throws {
      guard url.absoluteString.utf8.count <= 4096,
        let input = URLComponents(url: url, resolvingAgainstBaseURL: false),
        input.scheme?.lowercased() == "https", input.host?.lowercased() == "github.com",
        input.port == nil, input.user == nil, input.password == nil,
        input.query == nil, input.fragment == nil
      else { throw SourceError.address }
      var path = input.percentEncodedPath
      if path.hasSuffix("/") { path.removeLast() }
      let raw = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
      guard path.hasPrefix("/"), raw.count >= 2, raw.count <= 28 else { throw SourceError.address }
      var parts = [String]()
      for (i, segment) in raw.enumerated() {
        guard let decoded = segment.removingPercentEncoding,
          let names = try? ModelSource.components(decoded), names.count == 1 || i == 3
        else { throw SourceError.address }
        parts.append(decoded)
      }
      if parts[1].hasSuffix(".git") { parts[1].removeLast(4) }
      guard
        parts[0].range(of: #"\A[A-Za-z0-9][A-Za-z0-9-]{0,38}\z"#, options: .regularExpression)
          != nil,
        parts[1].range(of: #"\A[A-Za-z0-9_.-]{1,100}\z"#, options: .regularExpression) != nil,
        ![".", ".."].contains(parts[1]),
        parts.count == 2 || (parts.count >= 4 && parts[2] == "tree")
      else { throw SourceError.address }
      name = parts[0] + "/" + parts[1]
      selection = Array(parts.dropFirst(3))
    }

    struct ObjectID: Decodable {
      let sha: String
    }
    struct Commit: Decodable {
      struct Details: Decodable { let tree: ObjectID }
      let sha: String
      let commit: Details
    }
    struct Node: Decodable {
      let path, type, mode, sha: String
      let size: Int?
    }
    private struct Tree: Decodable {
      let sha: String
      let truncated: Bool
      var tree = [Node]()
      private enum Keys: CodingKey { case sha, truncated, tree }

      init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: Keys.self)
        sha = try data.decode(String.self, forKey: .sha)
        truncated = try data.decode(Bool.self, forKey: .truncated)
        guard !truncated else { return }
        var entries = try data.nestedUnkeyedContainer(forKey: .tree)
        while !entries.isAtEnd {
          if entries.currentIndex.isMultiple(of: 256) { try Task.checkCancellation() }
          let entry = try entries.decode(Node.self)
          let folder = entry.type == "tree" && entry.mode == "040000"
          let model =
            entry.type == "blob" && ["100644", "100755"].contains(entry.mode)
            && entry.path.lowercased().hasSuffix(".glb")
          guard folder || model else { continue }
          guard tree.count < 50_000 else { throw SourceError.largeTree }
          tree.append(entry)
        }
      }
    }

    static func isID(_ value: String) -> Bool {
      value.utf8.count == 40
        && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static let unreserved = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    private static func encode(_ value: String) throws -> String {
      guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved)
      else { throw SourceError.invalid }
      return encoded
    }

    private func api(_ path: String, limit: Int, _ session: URLSession) async throws -> Data {
      try Task.checkCancellation()
      guard let url = URL(string: "https://api.github.com/repos/" + name + "/" + path)
      else { throw SourceError.address }
      return try await ModelTransfer(limit: limit, exact: false).fetch(url, session)
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
      try Task.checkCancellation()
      do { return try JSONDecoder().decode(T.self, from: data) } catch is DecodingError {
        throw SourceError.invalid
      }
    }

    var pinnedCommit: String? {
      guard let first = selection.first, Self.isID(first) else { return nil }
      return first
    }

    func snapshot(_ original: URL, commit: String, folders: [String]) throws -> URL {
      guard var parts = URLComponents(url: original, resolvingAgainstBaseURL: false)
      else { throw SourceError.address }
      let path = try ([commit] + folders).map(Self.encode).joined(separator: "/")
      parts.percentEncodedPath = "/" + name + "/tree/" + path
      guard let url = parts.url, url.absoluteString.utf8.count <= 4096 else {
        throw SourceError.address
      }
      return url
    }

    func resolve(_ session: URLSession) async throws -> (Commit, [String]) {
      // GET /commits returns a short list without embedding the commit's diff.
      // GitHub tree links can include slashes in a branch. Try bounded prefixes
      // only on an unknown ref. An encoded slash also works without retries.
      let attempts =
        pinnedCommit != nil ? [1] : selection.isEmpty ? [0] : Array(1...min(selection.count, 4))
      for count in attempts {
        let ref = selection.prefix(count).joined(separator: "/")
        let query = ref.isEmpty ? "" : "&sha=" + (try Self.encode(ref))
        do {
          let data = try await api("commits?per_page=1" + query, limit: 1 << 20, session)
          let result: [Commit] = try decode(data)
          guard let item = result.first, Self.isID(item.sha), Self.isID(item.commit.tree.sha)
          else { throw SourceError.invalid }
          if let pinnedCommit, item.sha != pinnedCommit { throw SourceError.changed }
          return (item, Array(selection.dropFirst(count)))
        } catch SourceError.missing {
          continue
        }
      }
      throw SourceError.missing
    }

    func tree(_ id: String, recursive: Bool, _ session: URLSession, budget: inout TreeBudget)
      async throws -> [Node]
    {
      guard Self.isID(id) else { throw SourceError.invalid }
      guard budget.requests > 0, budget.bytes > 0 else { throw SourceError.largeTree }
      budget.requests -= 1
      let path = "git/trees/" + id + (recursive ? "?recursive=1" : "")
      let limit = min((recursive ? 8 : 32) << 20, budget.bytes)
      let data: Data
      do {
        data = try await api(path, limit: limit, session)
      } catch SourceError.largeTree {
        budget.bytes -= limit
        throw SourceError.largeTree
      }
      budget.bytes -= data.count
      let response: Tree = try decode(data)
      guard response.sha == id else { throw SourceError.invalid }
      guard !response.truncated else { throw SourceError.largeTree }
      return response.tree
    }

    func raw(_ commit: String, _ components: [String]) throws -> URL {
      let path = try components.map(Self.encode).joined(separator: "/")
      guard
        let url = URL(
          string: "https://raw.githubusercontent.com/" + name + "/" + commit + "/" + path)
      else { throw SourceError.invalid }
      return url
    }
  }
}

private enum SourceError: LocalizedError {
  case address, missing, rateLimit, unavailable, redirect, invalid, largeTree, zip
  case local, empty, duplicate, unknown, busy, largeFile, changed, notGLB, lfs

  var errorDescription: String? {
    switch self {
    case .address: return I18n.ui("Paste the HTTPS link to a public GitHub repository or a folder in it.")
    case .missing: return I18n.ui("Check that the repository, branch and folder exist and are public.")
    case .rateLimit: return I18n.ui("GitHub is limiting requests. Try again later or choose a local folder.")
    case .unavailable:
      return I18n.ui("GitHub couldn’t serve this request. Try again later or choose local files.")
    case .redirect: return I18n.ui("The repository redirected the request. Use its current public link.")
    case .zip:
      return I18n.ui("Choose a complete ZIP with regular, unencrypted, stored or deflated GLB files.")
    case .invalid: return I18n.ui("The model list or transfer could not be verified.")
    case .largeTree:
      return I18n.ui("The model list is too large. Choose a smaller folder or individual files.")
    case .local: return I18n.ui("Choose a readable local folder or regular .glb files.")
    case .empty: return I18n.ui("No .glb models were found. Choose a different folder or files.")
    case .duplicate:
      return I18n.ui("Multiple files have the same path. Choose a folder or rename them first.")
    case .unknown: return I18n.ui("Select a model from the scanned list.")
    case .busy: return I18n.ui("Wait for the current model to finish loading.")
    case .largeFile: return I18n.ui("This model exceeds the 64 MiB limit. Choose a smaller .glb file.")
    case .changed: return I18n.ui("The file changed or was incomplete. Scan the source again.")
    case .notGLB: return I18n.ui("Choose a binary glTF 2.0 model with a .glb extension.")
    case .lfs:
      return I18n.ui("This is a Git LFS pointer. Download the full model first and select it in Files.")
    }
  }
}

/// Each task gets its own serial delegate callbacks while imports reuse the
/// source's connection pool. Only cancellation touches state from another queue.
private final class ModelTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  static func session(_ mock: URLProtocol.Type?) -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    config.httpCookieAcceptPolicy = .never
    config.httpShouldSetCookies = false
    config.timeoutIntervalForRequest = 25
    config.timeoutIntervalForResource = 150
    if let mock { config.protocolClasses = [mock] }
    return URLSession(configuration: config)
  }

  let limit: Int
  let exact: Bool
  let progress: ModelSource.Progress
  private let lock = NSLock()
  private var completion: CheckedContinuation<Data, Error>?
  private var failure: SourceError?
  private var accepted = false
  private var payload = Data()
  private var last = ContinuousClock.now

  init(limit: Int, exact: Bool, progress: @escaping ModelSource.Progress = { _, _ in }) {
    self.limit = limit
    self.exact = exact
    self.progress = progress
  }

  func fetch(_ url: URL, _ session: URLSession) async throws -> Data {
    try Task.checkCancellation()
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
    request.httpShouldHandleCookies = false
    request.setValue("ModelImporter/1", forHTTPHeaderField: "User-Agent")
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    if !exact { request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept") }
    let task = session.dataTask(with: request)
    task.delegate = self
    do {
      let data = try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { (result: CheckedContinuation<Data, Error>) in
          lock.withLock {
            if Task.isCancelled {
              task.cancel()
              result.resume(throwing: CancellationError())
            } else {
              completion = result
              task.resume()
            }
          }
        }
      } onCancel: {
        self.lock.withLock { if self.completion != nil { task.cancel() } }
      }
      try Task.checkCancellation()
      return data
    } catch {
      try Task.checkCancellation()
      throw error
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    let trust =
      challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
    completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    failure = request.url?.host == "media.githubusercontent.com" ? .lfs : .redirect
    completionHandler(nil)
    task.cancel()
  }

  private func responseError(_ response: URLResponse, _ url: URL?) -> SourceError? {
    guard let http = response as? HTTPURLResponse, http.url == url else { return .invalid }
    switch http.statusCode {
    case 200: break
    case 429: return .rateLimit
    case 403:
      if http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0"
        || http.value(forHTTPHeaderField: "Retry-After") != nil
      {
        return .rateLimit
      }
      return .unavailable
    case 401, 404, 422: return .missing
    case 409: return .empty
    default: return .unavailable
    }
    guard
      (http.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity",
      http.value(forHTTPHeaderField: "Content-Range") == nil
    else { return .invalid }
    if let length = http.value(forHTTPHeaderField: "Content-Length") {
      guard let value = Int64(length), value > 0 else { return .invalid }
      if value > limit { return exact ? .changed : .largeTree }
      if exact && value != limit { return .changed }
    }
    if http.expectedContentLength != NSURLSessionTransferSizeUnknown {
      if http.expectedContentLength > limit { return exact ? .changed : .largeTree }
      if exact && http.expectedContentLength != limit { return .changed }
    }
    return nil
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    if let error = failure ?? responseError(response, dataTask.originalRequest?.url) {
      failure = error
      dataTask.cancel()
      completionHandler(.cancel)
      return
    }
    accepted = true
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard failure == nil else { return }
    guard accepted, data.count <= limit - payload.count else {
      failure = exact ? .changed : .largeTree
      dataTask.cancel()
      return
    }
    payload.append(data)
    if exact && payload.count < limit && last.duration(to: .now) >= .milliseconds(120) {
      progress(payload.count, limit)
      last = .now
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    let result = lock.withLock {
      defer { completion = nil }
      return completion
    }
    if let error = failure ?? error {
      result?.resume(throwing: error)
    } else if !accepted || payload.isEmpty || (exact && payload.count != limit) {
      result?.resume(throwing: SourceError.changed)
    } else {
      result?.resume(returning: payload)
    }
  }
}

extension ModelSource {
  /// ZIP64 offsets allow large archives, but the directory and each selected
  /// payload are bounded independently. Never extract an archive to disk.
  private struct ZIP: Sendable {
    let url: URL
    let size: Int
    let device: dev_t
    let inode: ino_t

    struct Member: Sendable {
      let name: String
      let offset, compressed, directory, flags, method: Int
      let crc: UInt32
    }

    init(_ url: URL) throws {
      let file = try localItem(url)
      guard case .local(_, let device, let inode) = file.location,
        file.size >= 22
      else { throw SourceError.zip }
      self.url = url
      self.device = device
      self.inode = inode
      size = file.size
    }

    private func handle() throws -> FileHandle {
      let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
      guard fd >= 0 else { throw SourceError.local }
      var info = stat()
      guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
        info.st_dev == device, info.st_ino == inode, info.st_size == size
      else {
        close(fd)
        throw SourceError.changed
      }
      return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private func bytes(_ file: FileHandle, _ start: Int, _ count: Int) throws -> Data {
      guard start >= 0, count >= 0, start <= size - count else { throw SourceError.zip }
      try file.seek(toOffset: UInt64(start))
      var result = Data()
      while result.count < count {
        try Task.checkCancellation()
        guard let part = try file.read(upToCount: min(256 << 10, count - result.count)),
          !part.isEmpty
        else { throw SourceError.zip }
        result.append(part)
      }
      return result
    }

    private func directory(_ file: FileHandle) throws -> (Int, Int, Int) {
      let start = max(0, size - (22 + 65535))
      let tail = try bytes(file, start, size - start)
      guard
        let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: {
          tail.zip32($0) == 0x0605_4b50 && $0 + 22 + tail.zip16($0 + 20) == tail.count
        }), tail.zip32(end + 4) == 0, tail.zip16(end + 8) == tail.zip16(end + 10)
      else { throw SourceError.zip }
      var count = tail.zip16(end + 10)
      var length = tail.zip32(end + 12)
      var offset = tail.zip32(end + 16)
      var limit = start + end
      if count == 65535 || length == 0xffff_ffff || offset == 0xffff_ffff
        || offset + length != limit
      {
        let locator = try bytes(file, limit - 20, 20)
        guard locator.zip32(0) == 0x0706_4b50, locator.zip32(4) == 0, locator.zip32(16) == 1
        else { throw SourceError.zip }
        let position = try locator.zip64(8)
        let record = try bytes(file, position, 56)
        guard record.zip32(0) == 0x0606_4b50, position <= limit - 76,
          try record.zip64(4) == limit - position - 32,
          record.zip32(16) == 0, record.zip32(20) == 0,
          try record.zip64(24) == record.zip64(32)
        else { throw SourceError.zip }
        limit = position
        count = try record.zip64(32)
        length = try record.zip64(40)
        offset = try record.zip64(48)
      }
      guard length <= 16 << 20 else { throw SourceError.largeTree }
      // A central-directory record always occupies at least 46 bytes.
      guard count <= length / 46, offset == limit - length else { throw SourceError.zip }
      return (count, offset, length)
    }

    func inventory() throws -> [String: Item] {
      let file = try handle()
      defer { try? file.close() }
      let (count, directory, length) = try directory(file)
      let data = try bytes(file, directory, length)
      var items = [String: Item]()
      var p = 0
      for _ in 0..<count {
        try Task.checkCancellation()
        guard p <= length - 46, data.zip32(p) == 0x0201_4b50, data.zip16(p + 34) == 0
        else { throw SourceError.zip }
        let flags = data.zip16(p + 8)
        let method = data.zip16(p + 10)
        let nameEnd = p + 46 + data.zip16(p + 28)
        let extraEnd = nameEnd + data.zip16(p + 30)
        let next = extraEnd + data.zip16(p + 32)
        guard next <= length,
          let path = String(data: data[p + 46..<nameEnd], encoding: .utf8)
        else { throw SourceError.zip }
        defer { p = next }
        let folder = path.hasSuffix("/")
        let parts = try components(folder ? String(path.dropLast()) : path)
        guard !parts[0].contains(":") else { throw SourceError.zip }
        guard !folder, path.lowercased().hasSuffix(".glb"), parts.first != "__MACOSX",
          !parts.contains(where: { $0.hasPrefix(".") })
        else { continue }
        let type = (data.zip32(p + 38) >> 16) & 0xf000
        guard type == 0 || type == 0x8000, flags & ~0x80e == 0, method == 0 || method == 8
        else { throw SourceError.zip }
        let values = try data.zipFields(
          [data.zip32(p + 24), data.zip32(p + 20), data.zip32(p + 42)],
          extra: nameEnd..<extraEnd)
        let size = values[0]
        let packed = values[1]
        let offset = values[2]
        guard offset <= directory - 30, packed <= directory - offset - 30,
          method != 0 || size == packed
        else { throw SourceError.zip }
        let member = Member(
          name: path, offset: offset, compressed: packed, directory: directory,
          flags: flags, method: method, crc: UInt32(data.zip32(p + 16)))
        try add(Item(size: size, location: .zip(self, member)), path: path, to: &items)
      }
      guard p == length else { throw SourceError.zip }
      return items
    }

    func read(_ member: Member, size: Int, progress: Progress) throws -> Data {
      let file = try handle()
      defer { try? file.close() }
      let header = try bytes(file, member.offset, 30)
      let n = header.zip16(26)
      let extra = header.zip16(28)
      guard header.zip32(0) == 0x0403_4b50, header.zip16(6) == member.flags,
        header.zip16(8) == member.method, n == member.name.utf8.count,
        member.compressed <= maximumModelBytes + (1 << 20),
        n + extra <= member.directory - member.offset - 30 - member.compressed
      else { throw SourceError.zip }
      let fields = try bytes(file, member.offset + 30, n + extra)
      guard fields.prefix(n).elementsEqual(member.name.utf8) else { throw SourceError.zip }
      if member.flags & 8 == 0 {
        let sizes = try fields.zipFields(
          [header.zip32(22), header.zip32(18)], extra: n..<(n + extra))
        guard sizes == [size, member.compressed], header.zip32(14) == member.crc else {
          throw SourceError.zip
        }
      }
      var output = Data(count: size + 1)
      try output.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
        let destination = buffer.bindMemory(to: UInt8.self).baseAddress!
        var z = z_stream()
        let compressed = member.method == 8
        if compressed {
          guard
            inflateInit2_(&z, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
          else { throw SourceError.zip }
          z.next_out = destination
          z.avail_out = uInt(buffer.count)
        }
        defer { if compressed { inflateEnd(&z) } }
        var remaining = member.compressed
        var written = 0
        var ended = false
        var last = ContinuousClock.now
        while remaining > 0 {
          try Task.checkCancellation()
          guard let chunk = try file.read(upToCount: min(64 << 10, remaining)), !chunk.isEmpty
          else { throw SourceError.zip }
          remaining -= chunk.count
          if compressed {
            try chunk.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
              z.next_in = UnsafeMutablePointer(
                mutating: input.bindMemory(to: UInt8.self).baseAddress!)
              z.avail_in = uInt(input.count)
              let result = inflate(&z, Z_NO_FLUSH)
              ended = result == Z_STREAM_END
              guard ended ? remaining == 0 : result == Z_OK, z.avail_in == 0, z.avail_out > 0
              else { throw SourceError.zip }
              written = Int(z.total_out)
            }
          } else {
            guard chunk.count <= size - written else { throw SourceError.zip }
            chunk.copyBytes(to: destination + written, count: chunk.count)
            written += chunk.count
          }
          if written < size && last.duration(to: .now) >= .milliseconds(120) {
            progress(written, size)
            last = .now
          }
        }
        guard written == size, !compressed || ended, crc32(0, destination, uInt(size)) == member.crc
        else { throw SourceError.zip }
      }
      output.removeLast()
      return output
    }
  }
}

// Fixed-width reads follow a bounds check on the enclosing ZIP record.
extension Data {
  fileprivate func zip16(_ offset: Int) -> Int {
    withUnsafeBytes {
      Int(UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self)))
    }
  }
  fileprivate func zip32(_ offset: Int) -> Int {
    withUnsafeBytes {
      Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
    }
  }
  fileprivate func zip64(_ offset: Int) throws -> Int {
    let n = withUnsafeBytes {
      UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
    }
    guard let value = Int(exactly: n) else { throw SourceError.zip }
    return value
  }
  fileprivate func zipFields(_ fields: [Int], extra: Range<Int>) throws -> [Int] {
    guard fields.contains(0xffff_ffff) else { return fields }
    var p = extra.lowerBound
    while p <= extra.upperBound - 4 {
      let kind = zip16(p)
      let end = p + 4 + zip16(p + 2)
      guard end <= extra.upperBound else { throw SourceError.zip }
      p += 4
      if kind == 1 {
        return try fields.map { field in
          guard field == 0xffff_ffff else { return field }
          guard p <= end - 8 else { throw SourceError.zip }
          defer { p += 8 }
          return try zip64(p)
        }
      }
      p = end
    }
    throw SourceError.zip
  }
}
