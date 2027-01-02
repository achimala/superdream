import CryptoKit
import Foundation

/// Cross-device save sync using any user-selected folder in the iOS Files app
/// (such as an iCloud Drive folder). Works with free Apple Personal Team signing
/// without requiring paid CloudKit / iCloud container entitlements.
public final class CloudSaveSync: @unchecked Sendable {
  public static let shared = CloudSaveSync()
  public static let didChangeNotification = Notification.Name("superdream.cloudSync.didChange")

  public struct Summary: Sendable {
    public let pulled: Int
    public let pushed: Int
    public let conflicts: Int
    public let message: String

    public init(pulled: Int, pushed: Int, conflicts: Int = 0, message: String) {
      self.pulled = pulled
      self.pushed = pushed
      self.conflicts = conflicts
      self.message = message
    }
  }

  public struct SlotStatus: Sendable {
    public let localDate: Date?
    public let remoteDate: Date?
    public let identical: Bool
  }

  private let lock = NSLock()
  private let queue = DispatchQueue(label: "superdream.cloudSync", qos: .utility)
  private static let bookmarkKey = "cloudSyncFolderBookmark"
  private static let folderNameKey = "cloudSyncFolderName"
  private static let lastSyncKey = "cloudSyncLastSummary"

  /// Native Apple iCloud ubiquity container (auto-enabled when signed with a paid developer team).
  private var nativeICloudDirectory: URL? {
    guard let root = FileManager.default.url(forUbiquityContainerIdentifier: nil) else {
      return nil
    }
    let dir = root.appendingPathComponent("Documents/Saves", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  public var isAutomaticICloud: Bool {
    UserDefaults.standard.data(forKey: Self.bookmarkKey) == nil && nativeICloudDirectory != nil
  }

  public var isConfigured: Bool {
    UserDefaults.standard.data(forKey: Self.bookmarkKey) != nil || nativeICloudDirectory != nil
  }

  public var folderName: String? {
    if let custom = UserDefaults.standard.string(forKey: Self.folderNameKey) {
      return custom
    }
    if nativeICloudDirectory != nil {
      return "iCloud Drive (Automatic)"
    }
    return nil
  }

  public var lastSummary: String? {
    UserDefaults.standard.string(forKey: Self.lastSyncKey)
  }

  private init() {}

  /// Save security-scoped bookmark for a user-picked folder (e.g. inside iCloud Drive).
  public func configureFolder(_ url: URL) throws {
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
    let data = try url.bookmarkData(
      options: .minimalBookmark,
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    )
    UserDefaults.standard.set(data, forKey: Self.bookmarkKey)
    UserDefaults.standard.set(url.lastPathComponent, forKey: Self.folderNameKey)
    postChanged()
  }

  public func disconnect() {
    UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
    UserDefaults.standard.removeObject(forKey: Self.folderNameKey)
    UserDefaults.standard.removeObject(forKey: Self.lastSyncKey)
    postChanged()
  }

  private func resolveFolder() -> (url: URL, scoped: Bool)? {
    if let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) {
      var stale = false
      if let url = try? URL(
        resolvingBookmarkData: data,
        options: [],
        relativeTo: nil,
        bookmarkDataIsStale: &stale
      ) {
        if stale {
          let accessed = url.startAccessingSecurityScopedResource()
          defer { if accessed { url.stopAccessingSecurityScopedResource() } }
          if let fresh = try? url.bookmarkData(
            options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
          {
            UserDefaults.standard.set(fresh, forKey: Self.bookmarkKey)
          }
        }
        return (url, true)
      }
    }
    if let auto = nativeICloudDirectory {
      return (auto, false)
    }
    return nil
  }

  /// Synchronously check if the cloud folder has a newer save for `slot` and pull it before booting.
  @discardableResult
  public func pullIfNewer(slot: String, localDir: URL) -> Bool {
    guard let resolved = resolveFolder() else { return false }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let outcome = syncSlotLocked(slot: slot, localDir: localDir, remoteDir: resolved.url, direction: .pullOnly)
    if outcome.pulled {
      recordStatus("Pulled newer save from cloud folder")
    } else if outcome.diverged {
      recordStatus("Sync conflict preserved both versions")
    }
    return outcome.pulled
  }

  /// Read-only check used when returning to foreground so we can prompt to reload
  /// instead of overwriting another device's newer progress.
  public func hasNewerRemote(slot: String, localDir: URL) -> Bool {
    guard let resolved = resolveFolder() else { return false }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let folder = resolved.url
    let fm = FileManager.default
    let localSav = localDir.appendingPathComponent(slot + ".sav")
    let localState = localDir.appendingPathComponent(slot + "-v1.state")
    let remoteSav = folder.appendingPathComponent(slot + ".sav")
    let remoteState = folder.appendingPathComponent(slot + "-v1.state")
    try? fm.startDownloadingUbiquitousItem(at: remoteSav)
    try? fm.startDownloadingUbiquitousItem(at: remoteState)
    let lSav = fileInfo(localSav)
    let rSav = coordinatedReadInfo(remoteSav)
    let lState = fileInfo(localState)
    let rState = coordinatedReadInfo(remoteState)
    if lSav?.sha256 == rSav?.sha256 && lState?.sha256 == rState?.sha256 { return false }
    let localTime = max(lSav?.mtime ?? .distantPast, lState?.mtime ?? .distantPast)
    let remoteTime = max(rSav?.mtime ?? .distantPast, rState?.mtime ?? .distantPast)
    guard remoteTime.timeIntervalSince(localTime) > 2.0 else { return false }
    if lSav?.sha256 != rSav?.sha256, let lSav {
      guard let rSav, rSav.mtime.timeIntervalSince(lSav.mtime) >= -2.0 else { return false }
    }
    if lState?.sha256 != rState?.sha256, let lState {
      if let rState {
        guard rState.mtime.timeIntervalSince(lState.mtime) >= -2.0 else { return false }
      } else {
        guard let rSav, rSav.mtime.timeIntervalSince(lState.mtime) > 2.0 else { return false }
      }
    }
    return true
  }

  /// Read-only comparison of local vs cloud timestamps for a specific game slot.
  public func inspectSlot(slot: String, localDir: URL) -> SlotStatus {
    guard let resolved = resolveFolder() else {
      let lSav = fileInfo(localDir.appendingPathComponent(slot + ".sav"))
      let lState = fileInfo(localDir.appendingPathComponent(slot + "-v1.state"))
      let lt = max(lSav?.mtime ?? .distantPast, lState?.mtime ?? .distantPast)
      return SlotStatus(localDate: lt == .distantPast ? nil : lt, remoteDate: nil, identical: false)
    }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let folder = resolved.url
    let fm = FileManager.default
    let localSav = localDir.appendingPathComponent(slot + ".sav")
    let localState = localDir.appendingPathComponent(slot + "-v1.state")
    let remoteSav = folder.appendingPathComponent(slot + ".sav")
    let remoteState = folder.appendingPathComponent(slot + "-v1.state")
    try? fm.startDownloadingUbiquitousItem(at: remoteSav)
    try? fm.startDownloadingUbiquitousItem(at: remoteState)
    let lSav = fileInfo(localSav)
    let rSav = coordinatedReadInfo(remoteSav)
    let lState = fileInfo(localState)
    let rState = coordinatedReadInfo(remoteState)
    let lt = max(lSav?.mtime ?? .distantPast, lState?.mtime ?? .distantPast)
    let rt = max(rSav?.mtime ?? .distantPast, rState?.mtime ?? .distantPast)
    let same = (lt != .distantPast && rt != .distantPast)
      && lSav?.sha256 == rSav?.sha256 && lState?.sha256 == rState?.sha256
    return SlotStatus(
      localDate: lt == .distantPast ? nil : lt,
      remoteDate: rt == .distantPast ? nil : rt,
      identical: same
    )
  }

  /// Force-upload this device's saves to overwrite the cloud folder (ideal for initializing from your main device).
  public func forcePushAll(localDir: URL) -> Summary {
    guard let resolved = resolveFolder() else {
      return Summary(pulled: 0, pushed: 0, message: "No sync folder selected")
    }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let folder = resolved.url
    let fm = FileManager.default
    var slots = Set<String>()
    if let items = try? fm.contentsOfDirectory(at: localDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
      for item in items {
        let name = item.lastPathComponent
        if name.hasSuffix(".sav") { slots.insert(String(name.dropLast(4))) }
        else if name.hasSuffix("-v1.state") { slots.insert(String(name.dropLast(9))) }
      }
    }
    var pushedCount = 0
    for slot in slots {
      let localSav = localDir.appendingPathComponent(slot + ".sav")
      let localState = localDir.appendingPathComponent(slot + "-v1.state")
      let remoteSav = folder.appendingPathComponent(slot + ".sav")
      let remoteState = folder.appendingPathComponent(slot + "-v1.state")
      var did = false
      let now = Date()
      if fileInfo(localSav) != nil {
        if coordinatedWrite(from: localSav, to: remoteSav, mtime: now) { did = true }
      }
      if fileInfo(localState) != nil {
        if coordinatedWrite(from: localState, to: remoteState, mtime: now) { did = true }
      }
      if did { pushedCount += 1 }
    }
    let msg = pushedCount > 0
      ? "\("Uploaded this device’s saves to cloud") (\(pushedCount))"
      : "No local saves found to upload"
    recordStatus(msg)
    return Summary(pulled: 0, pushed: pushedCount, message: msg)
  }

  /// Force-download cloud saves to overwrite this device (backs up local saves safely first).
  public func forcePullAll(localDir: URL) -> Summary {
    guard let resolved = resolveFolder() else {
      return Summary(pulled: 0, pushed: 0, message: "No sync folder selected")
    }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let folder = resolved.url
    let fm = FileManager.default
    var slots = Set<String>()
    if let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
      for item in items {
        let name = item.lastPathComponent
        if name.hasSuffix(".sav") { slots.insert(String(name.dropLast(4))) }
        else if name.hasSuffix("-v1.state") { slots.insert(String(name.dropLast(9))) }
      }
    }
    var pulledCount = 0
    for slot in slots {
      let localSav = localDir.appendingPathComponent(slot + ".sav")
      let localState = localDir.appendingPathComponent(slot + "-v1.state")
      let remoteSav = folder.appendingPathComponent(slot + ".sav")
      let remoteState = folder.appendingPathComponent(slot + "-v1.state")
      try? fm.startDownloadingUbiquitousItem(at: remoteSav)
      try? fm.startDownloadingUbiquitousItem(at: remoteState)
      let rSav = coordinatedReadInfo(remoteSav)
      let rState = coordinatedReadInfo(remoteState)
      guard rSav != nil || rState != nil else { continue }
      backupLocalIfExists(localSav, localDir: localDir)
      backupLocalIfExists(localState, localDir: localDir)
      var did = false
      let now = Date()
      if rSav != nil {
        if coordinatedCopy(from: remoteSav, to: localSav, mtime: now) { did = true }
      }
      if rState != nil {
        if coordinatedCopy(from: remoteState, to: localState, mtime: now) { did = true }
      } else if did && fm.fileExists(atPath: localState.path) {
        try? fm.removeItem(at: localState)
      }
      if did { pulledCount += 1 }
    }
    let msg = pulledCount > 0
      ? "\("Downloaded cloud saves to this device") (\(pulledCount))"
      : "No saves found in cloud folder yet"
    recordStatus(msg)
    return Summary(pulled: pulledCount, pushed: 0, message: msg)
  }

  /// Pull remote save & state unconditionally (after backing up local files), used on user confirm.
  @discardableResult
  public func forcePull(slot: String, localDir: URL) -> Bool {
    guard let resolved = resolveFolder() else { return false }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let outcome = syncSlotLocked(slot: slot, localDir: localDir, remoteDir: resolved.url, direction: .pullOnly)
    if outcome.pulled {
      recordStatus("Pulled newer save from cloud folder")
    } else if outcome.diverged {
      recordStatus("Sync conflict preserved both versions")
    }
    return outcome.pulled
  }

  /// Asynchronously push `slot` save & quick resume state to the cloud folder after suspend/save.
  public func pushAsync(slot: String, localDir: URL) {
    guard isConfigured else { return }
    queue.async { [weak self] in
      guard let self, let resolved = self.resolveFolder() else { return }
      self.lock.lock()
      defer { self.lock.unlock() }
      let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
      defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
      let outcome = self.syncSlotLocked(slot: slot, localDir: localDir, remoteDir: resolved.url, direction: .pushOnly)
      if outcome.pushed {
        self.recordStatus("Synced latest progress to cloud folder")
      } else if outcome.diverged {
        self.recordStatus("Sync conflict preserved both versions")
      }
    }
  }

  /// Bidirectional sync for all discovered game slots (used by "Sync Now" in Settings).
  public func syncAll(localDir: URL) -> Summary {
    guard let resolved = resolveFolder() else {
      return Summary(pulled: 0, pushed: 0, message: "No sync folder selected")
    }
    lock.lock()
    defer { lock.unlock() }
    let accessed = resolved.scoped ? resolved.url.startAccessingSecurityScopedResource() : false
    defer { if accessed { resolved.url.stopAccessingSecurityScopedResource() } }
    let folder = resolved.url

    var slots = Set<String>()
    let fm = FileManager.default
    for dir in [localDir, folder] {
      if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
        for item in items {
          let name = item.lastPathComponent
          if name.hasSuffix(".sav") {
            slots.insert(String(name.dropLast(4)))
          } else if name.hasSuffix("-v1.state") {
            slots.insert(String(name.dropLast(9)))
          }
        }
      }
    }
    var pulledCount = 0
    var pushedCount = 0
    var conflictCount = 0
    for slot in slots {
      let outcome = syncSlotLocked(slot: slot, localDir: localDir, remoteDir: folder, direction: .bidirectional)
      if outcome.pulled { pulledCount += 1 }
      if outcome.pushed { pushedCount += 1 }
      if outcome.diverged { conflictCount += 1 }
    }
    let msg: String
    if conflictCount > 0 {
      msg = "Sync conflict preserved both versions (\(conflictCount))"
    } else if pulledCount > 0 && pushedCount > 0 {
      msg = "\("Synced"): ↓\(pulledCount) ↑\(pushedCount)"
    } else if pulledCount > 0 {
      msg = "\("Pulled newer save from cloud folder") (\(pulledCount))"
    } else if pushedCount > 0 {
      msg = "\("Synced latest progress to cloud folder") (\(pushedCount))"
    } else {
      msg = "Already up to date"
    }
    recordStatus(msg)
    return Summary(pulled: pulledCount, pushed: pushedCount, conflicts: conflictCount, message: msg)
  }

  private enum Direction { case pullOnly, pushOnly, bidirectional }

  private struct SyncOutcome {
    let pulled: Bool
    let pushed: Bool
    let diverged: Bool
  }

  private struct FileSnapshot {
    let existed: Bool
    let data: Data?
    let mtime: Date?
  }

  private func snapshotFile(_ url: URL) -> FileSnapshot {
    guard FileManager.default.fileExists(atPath: url.path) else {
      return FileSnapshot(existed: false, data: nil, mtime: nil)
    }
    let data = try? Data(contentsOf: url)
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    return FileSnapshot(existed: true, data: data, mtime: attrs?[.modificationDate] as? Date)
  }

  private func restoreSnapshot(_ snap: FileSnapshot, to url: URL, coordinated: Bool) {
    let fm = FileManager.default
    let apply: (URL) -> Void = { target in
      if snap.existed, let data = snap.data {
        try? data.write(to: target, options: .atomic)
        if let mtime = snap.mtime {
          try? fm.setAttributes([.modificationDate: mtime], ofItemAtPath: target.path)
        }
      } else {
        try? fm.removeItem(at: target)
      }
    }
    if coordinated {
      var err: NSError?
      NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &err) { coordURL in
        apply(coordURL)
      }
    } else {
      apply(url)
    }
  }

  private func preserveDivergentConflict(
    slot: String,
    localDir: URL,
    localSav: URL,
    localState: URL,
    remoteSav: URL,
    remoteState: URL
  ) {
    let fm = FileManager.default
    let stamp = String(Int(Date().timeIntervalSince1970))
    let root = localDir
      .appendingPathComponent("SyncBackups", isDirectory: true)
      .appendingPathComponent("conflicts", isDirectory: true)
      .appendingPathComponent("\(slot)-\(stamp)", isDirectory: true)
    let localCopyDir = root.appendingPathComponent("local", isDirectory: true)
    let remoteCopyDir = root.appendingPathComponent("remote", isDirectory: true)
    try? fm.createDirectory(at: localCopyDir, withIntermediateDirectories: true)
    try? fm.createDirectory(at: remoteCopyDir, withIntermediateDirectories: true)
    for src in [localSav, localState] where fm.fileExists(atPath: src.path) {
      let dst = localCopyDir.appendingPathComponent(src.lastPathComponent)
      try? fm.removeItem(at: dst)
      try? fm.copyItem(at: src, to: dst)
    }
    for src in [remoteSav, remoteState] {
      if let info = coordinatedReadInfo(src) {
        let dst = remoteCopyDir.appendingPathComponent(src.lastPathComponent)
        _ = coordinatedCopy(from: src, to: dst, mtime: info.mtime)
      }
    }
  }

  private func syncSlotLocked(
    slot: String, localDir: URL, remoteDir: URL, direction: Direction
  ) -> SyncOutcome {
    let fm = FileManager.default
    let localSav = localDir.appendingPathComponent(slot + ".sav")
    let localState = localDir.appendingPathComponent(slot + "-v1.state")
    let remoteSav = remoteDir.appendingPathComponent(slot + ".sav")
    let remoteState = remoteDir.appendingPathComponent(slot + "-v1.state")

    // Trigger iCloud Drive download if files are currently cloud placeholders
    try? fm.startDownloadingUbiquitousItem(at: remoteSav)
    try? fm.startDownloadingUbiquitousItem(at: remoteState)

    let localSavInfo = fileInfo(localSav)
    let remoteSavInfo = coordinatedReadInfo(remoteSav)
    let localStateInfo = fileInfo(localState)
    let remoteStateInfo = coordinatedReadInfo(remoteState)

    let localTime = max(localSavInfo?.mtime ?? .distantPast, localStateInfo?.mtime ?? .distantPast)
    let remoteTime = max(remoteSavInfo?.mtime ?? .distantPast, remoteStateInfo?.mtime ?? .distantPast)

    if localTime == .distantPast && remoteTime == .distantPast {
      return SyncOutcome(pulled: false, pushed: false, diverged: false)
    }

    // Check if content is already identical
    let savSame = localSavInfo?.sha256 == remoteSavInfo?.sha256
    let stateSame = localStateInfo?.sha256 == remoteStateInfo?.sha256
    if savSame && stateSame {
      return SyncOutcome(pulled: false, pushed: false, diverged: false)
    }

    let savDiffers = !savSame
    let stateDiffers = !stateSame
    let remoteStrictlyDominates: Bool = {
      guard remoteTime.timeIntervalSince(localTime) > 2.0 else { return false }
      if savDiffers, let lSav = localSavInfo {
        guard let rSav = remoteSavInfo, rSav.mtime.timeIntervalSince(lSav.mtime) >= -2.0 else {
          return false
        }
      }
      if stateDiffers, let lState = localStateInfo {
        if let rState = remoteStateInfo {
          guard rState.mtime.timeIntervalSince(lState.mtime) >= -2.0 else { return false }
        } else {
          // Only drop local quick-resume if remote battery save is strictly newer than it.
          guard let rSav = remoteSavInfo, rSav.mtime.timeIntervalSince(lState.mtime) > 2.0 else {
            return false
          }
        }
      }
      return true
    }()

    let localStrictlyDominates: Bool = {
      guard localTime.timeIntervalSince(remoteTime) > 2.0 || remoteTime == .distantPast else {
        return false
      }
      if savDiffers, let rSav = remoteSavInfo {
        guard let lSav = localSavInfo, lSav.mtime.timeIntervalSince(rSav.mtime) >= -2.0 else {
          return false
        }
      }
      if stateDiffers, let rState = remoteStateInfo {
        if let lState = localStateInfo {
          guard lState.mtime.timeIntervalSince(rState.mtime) >= -2.0 else { return false }
        } else {
          guard let lSav = localSavInfo, lSav.mtime.timeIntervalSince(rState.mtime) > 2.0 else {
            return false
          }
        }
      }
      return true
    }()

    if !remoteStrictlyDominates && !localStrictlyDominates {
      // Divergent progress (e.g., newer battery save on phone + newer Quick Resume on cloud).
      // Preserve both versions safely without rolling back either file.
      preserveDivergentConflict(
        slot: slot,
        localDir: localDir,
        localSav: localSav,
        localState: localState,
        remoteSav: remoteSav,
        remoteState: remoteState
      )
      return SyncOutcome(pulled: false, pushed: false, diverged: true)
    }

    if remoteStrictlyDominates && (direction == .pullOnly || direction == .bidirectional) {
      let needSav = remoteSavInfo != nil && savDiffers
      let needState = remoteStateInfo != nil && stateDiffers
      let origSav = snapshotFile(localSav)
      let origState = snapshotFile(localState)
      // Safety backup before overwriting local progress
      backupLocalIfExists(localSav, localDir: localDir)
      backupLocalIfExists(localState, localDir: localDir)
      var copiedSav = false
      var copiedState = false
      if needSav, let rSav = remoteSavInfo {
        guard coordinatedCopy(from: remoteSav, to: localSav, mtime: rSav.mtime) else {
          restoreSnapshot(origSav, to: localSav, coordinated: false)
          return SyncOutcome(pulled: false, pushed: false, diverged: false)
        }
        copiedSav = true
      }
      if needState, let rState = remoteStateInfo {
        guard coordinatedCopy(from: remoteState, to: localState, mtime: rState.mtime) else {
          // Roll back both files so a failed second copy never leaves a mismatched pair.
          if copiedSav { restoreSnapshot(origSav, to: localSav, coordinated: false) }
          restoreSnapshot(origState, to: localState, coordinated: false)
          return SyncOutcome(pulled: false, pushed: false, diverged: false)
        }
        copiedState = true
      } else if remoteStateInfo == nil && copiedSav && fm.fileExists(atPath: localState.path) {
        // Remove stale local quick-resume so synced .sav loads cleanly
        try? fm.removeItem(at: localState)
      }
      return SyncOutcome(pulled: copiedSav || copiedState, pushed: false, diverged: false)
    }

    if localStrictlyDominates && (direction == .pushOnly || direction == .bidirectional) {
      let needSav = localSavInfo != nil && savDiffers
      let needState = localStateInfo != nil && stateDiffers
      let origSav = snapshotFile(remoteSav)
      let origState = snapshotFile(remoteState)
      var pushedSav = false
      var pushedState = false
      if needSav, let lSav = localSavInfo {
        guard coordinatedWrite(from: localSav, to: remoteSav, mtime: lSav.mtime) else {
          restoreSnapshot(origSav, to: remoteSav, coordinated: true)
          return SyncOutcome(pulled: false, pushed: false, diverged: false)
        }
        pushedSav = true
      }
      if needState, let lState = localStateInfo {
        guard coordinatedWrite(from: localState, to: remoteState, mtime: lState.mtime) else {
          if pushedSav { restoreSnapshot(origSav, to: remoteSav, coordinated: true) }
          restoreSnapshot(origState, to: remoteState, coordinated: true)
          return SyncOutcome(pulled: false, pushed: false, diverged: false)
        }
        pushedState = true
      }
      return SyncOutcome(pulled: false, pushed: pushedSav || pushedState, diverged: false)
    }

    return SyncOutcome(pulled: false, pushed: false, diverged: false)
  }

  private struct FileMeta {
    let mtime: Date
    let sha256: String
  }

  private func fileInfo(_ url: URL) -> FileMeta? {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else {
      return nil
    }
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let mtime = (attrs?[.modificationDate] as? Date) ?? Date()
    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    return FileMeta(mtime: mtime, sha256: digest)
  }

  private func coordinatedReadInfo(_ url: URL) -> FileMeta? {
    var result: FileMeta?
    var err: NSError?
    let coord = NSFileCoordinator(filePresenter: nil)
    coord.coordinate(readingItemAt: url, options: .withoutChanges, error: &err) { coordURL in
      result = self.fileInfo(coordURL)
    }
    return result
  }

  private func coordinatedCopy(from remote: URL, to local: URL, mtime: Date) -> Bool {
    var ok = false
    var err: NSError?
    let coord = NSFileCoordinator(filePresenter: nil)
    coord.coordinate(readingItemAt: remote, options: [], error: &err) { coordURL in
      guard let data = try? Data(contentsOf: coordURL), !data.isEmpty else { return }
      do {
        try data.write(to: local, options: .atomic)
        try? FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: local.path)
        ok = true
      } catch {
        NSLog("CloudSaveSync pull failed: %@", error.localizedDescription)
      }
    }
    return ok
  }

  private func coordinatedWrite(from local: URL, to remote: URL, mtime: Date) -> Bool {
    guard let data = try? Data(contentsOf: local), !data.isEmpty else { return false }
    var ok = false
    var err: NSError?
    let coord = NSFileCoordinator(filePresenter: nil)
    coord.coordinate(writingItemAt: remote, options: .forReplacing, error: &err) { coordURL in
      do {
        try data.write(to: coordURL, options: .atomic)
        try? FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: coordURL.path)
        ok = true
      } catch {
        NSLog("CloudSaveSync push failed: %@", error.localizedDescription)
      }
    }
    return ok
  }

  private func backupLocalIfExists(_ file: URL, localDir: URL) {
    let fm = FileManager.default
    guard fm.fileExists(atPath: file.path) else { return }
    let backupDir = localDir.appendingPathComponent("SyncBackups", isDirectory: true)
    try? fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
    let dest = backupDir.appendingPathComponent(file.lastPathComponent + ".bak")
    try? fm.removeItem(at: dest)
    try? fm.copyItem(at: file, to: dest)
  }

  private func recordStatus(_ msg: String) {
    let fmt = DateFormatter()
    fmt.timeStyle = .short
    fmt.dateStyle = .none
    UserDefaults.standard.set("\(msg) · \(fmt.string(from: Date()))", forKey: Self.lastSyncKey)
    postChanged()
  }

  private func postChanged() {
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
  }
}
