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
    public let message: String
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
    let (pulled, _) = syncSlotLocked(slot: slot, localDir: localDir, remoteDir: resolved.url, direction: .pullOnly)
    if pulled {
      recordStatus("Pulled newer save from cloud folder")
    }
    return pulled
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
    return remoteTime.timeIntervalSince(localTime) > 2.0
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
    let (pulled, _) = syncSlotLocked(slot: slot, localDir: localDir, remoteDir: resolved.url, direction: .pullOnly)
    if pulled {
      recordStatus("Pulled newer save from cloud folder")
    }
    return pulled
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
      let (_, pushed) = self.syncSlotLocked(slot: slot, localDir: localDir, remoteDir: resolved.url, direction: .pushOnly)
      if pushed {
        self.recordStatus("Synced latest progress to cloud folder")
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
    for slot in slots {
      let (pulled, pushed) = syncSlotLocked(slot: slot, localDir: localDir, remoteDir: folder, direction: .bidirectional)
      if pulled { pulledCount += 1 }
      if pushed { pushedCount += 1 }
    }
    let msg: String
    if pulledCount > 0 && pushedCount > 0 {
      msg = "\("Synced"): ↓\(pulledCount) ↑\(pushedCount)"
    } else if pulledCount > 0 {
      msg = "\("Pulled newer save from cloud folder") (\(pulledCount))"
    } else if pushedCount > 0 {
      msg = "\("Synced latest progress to cloud folder") (\(pushedCount))"
    } else {
      msg = "Already up to date"
    }
    recordStatus(msg)
    return Summary(pulled: pulledCount, pushed: pushedCount, message: msg)
  }

  private enum Direction { case pullOnly, pushOnly, bidirectional }

  private func syncSlotLocked(
    slot: String, localDir: URL, remoteDir: URL, direction: Direction
  ) -> (pulled: Bool, pushed: Bool) {
    let fm = FileManager.default
    let localSav = localDir.appendingPathComponent(slot + ".sav")
    let localState = localDir.appendingPathComponent(slot + "-v1.state")
    let remoteSav = remoteDir.appendingPathComponent(slot + ".sav")
    let remoteState = remoteDir.appendingPathComponent(slot + "-v1.state")

    // Trigger iCloud Drive download if files are currently cloud placeholders
    try? fm.startDownloadingUbiquitousItem(at: remoteSav)
    try? fm.startDownloadingUbiquitousItem(at: remoteState)

    // Choose authoritative comparison file: prefer battery .sav if either side has one, else -v1.state
    let localSavInfo = fileInfo(localSav)
    let remoteSavInfo = coordinatedReadInfo(remoteSav)
    let localStateInfo = fileInfo(localState)
    let remoteStateInfo = coordinatedReadInfo(remoteState)

    let localTime = max(localSavInfo?.mtime ?? .distantPast, localStateInfo?.mtime ?? .distantPast)
    let remoteTime = max(remoteSavInfo?.mtime ?? .distantPast, remoteStateInfo?.mtime ?? .distantPast)

    if localTime == .distantPast && remoteTime == .distantPast {
      return (false, false)
    }

    // Check if content is already identical
    let savSame = localSavInfo?.sha256 == remoteSavInfo?.sha256
    let stateSame = localStateInfo?.sha256 == remoteStateInfo?.sha256
    if savSame && stateSame {
      return (false, false)
    }

    let remoteIsNewer = remoteTime.timeIntervalSince(localTime) > 2.0
    let localIsNewer = localTime.timeIntervalSince(remoteTime) > 2.0

    if remoteIsNewer && (direction == .pullOnly || direction == .bidirectional) {
      var didPull = false
      // Safety backup before overwriting local progress
      backupLocalIfExists(localSav, localDir: localDir)
      backupLocalIfExists(localState, localDir: localDir)
      if let rSav = remoteSavInfo, rSav.sha256 != localSavInfo?.sha256 {
        if coordinatedCopy(from: remoteSav, to: localSav, mtime: rSav.mtime) { didPull = true }
      }
      if let rState = remoteStateInfo, rState.sha256 != localStateInfo?.sha256 {
        if coordinatedCopy(from: remoteState, to: localState, mtime: rState.mtime) { didPull = true }
      } else if remoteStateInfo == nil && didPull && fm.fileExists(atPath: localState.path) {
        // Remove stale local quick-resume so synced .sav loads cleanly
        try? fm.removeItem(at: localState)
      }
      return (didPull, false)
    }

    if (localIsNewer || remoteTime == .distantPast) && (direction == .pushOnly || direction == .bidirectional) {
      var didPush = false
      if let lSav = localSavInfo, lSav.sha256 != remoteSavInfo?.sha256 {
        if coordinatedWrite(from: localSav, to: remoteSav, mtime: lSav.mtime) { didPush = true }
      }
      if let lState = localStateInfo, lState.sha256 != remoteStateInfo?.sha256 {
        if coordinatedWrite(from: localState, to: remoteState, mtime: lState.mtime) { didPush = true }
      }
      return (false, didPush)
    }

    return (false, false)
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
