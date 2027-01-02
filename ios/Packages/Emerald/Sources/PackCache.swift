import Foundation
import Metal
#if EMERALD_PACKAGE
import CryptoKit
#endif

/// Maps of the phone app: unpacked into memory at first, then kept as files that are mapped
/// like the raw packs, which costs the app no memory. See Region.swift.
extension Packs: Region.Unpacking {
  /// Fresh memory with the file in it, for munmap. Nil if it is not a compact pack of this size.
  /// It counts towards the limit of the app until `keep` has written it out. Unpacking straight
  /// into a mapped file would not, but took five times as long.
  static func pages(_ url: URL, _ bytes: Int, _ length: Int) -> UnsafeMutableRawPointer? {
    guard let data = try? file(url),
      length >= bytes, compactSize(data) == bytes,
      let room = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0), room != MAP_FAILED
    else { return nil }
    if unpack(data, room) { return room }
    munmap(room, length)
    return nil
  }
  // Unpacked maps, in Caches: the system may empty it while the app is closed, and never backs it up.
  private static let limit = 500_000_000
  private static let folder: URL? = {
    let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    guard let folder = caches?.appendingPathComponent("Maps", isDirectory: true) else { return nil }
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }()
  private static let writer = NSLock()
  private static func prefix(_ file: URL) -> String {
    #if EMERALD_PACKAGE
    // Only the town and rescue scenes stay mapped. Keep at most one of each
    // across roots, since these two files are exempt from the map budget.
    if file.lastPathComponent == "scene.bin" {
      return file.deletingLastPathComponent().lastPathComponent == "rescue" ? "rescue.scene.bin-" : "town.scene.bin-"
    }
    #endif
    return file.pathComponents.suffix(2).joined(separator: ".") + "-"
  }
  /// Another version of the pack has another name.
  private static func place(_ file: URL, _ bytes: Int) -> URL? {
    var info = stat()
    guard stat(file.path, &info) == 0 else { return nil }
    let name = "\(prefix(file))\(bytes)-\(info.st_size)-\(info.st_mtimespec.tv_sec)"
    #if EMERALD_PACKAGE
    // Equal sizes and timestamps are common across cloned generations.
    // Derive the key from the worker's file, never the current mount.
    let identity = "\(file.path)\0\(info.st_ino)-\(info.st_mtimespec.tv_nsec)"
    let source = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    return folder?.appendingPathComponent(name + "-" + source)
    #else
    return folder?.appendingPathComponent(name)
    #endif
  }
  static func kept(_ file: URL, _ bytes: Int) -> URL? {
    guard let place = place(file, bytes) else { return nil }
    var info = stat()
    guard stat(place.path, &info) == 0, info.st_size == bytes else { return nil }
    utimes(place.path, nil)  // The oldest goes first.
    return place
  }
  /// The file as a buffer that costs the app no memory, once `keep` has written it.
  static func mapped(_ file: URL, _ bytes: Int, _ device: MTLDevice) -> MTLBuffer? {
    guard let kept = kept(file, bytes) else { return nil }
    let fd = open(kept.path, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    let page = Int(getpagesize()), length = (bytes + page - 1) / page * page
    guard let base = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0), base != MAP_FAILED else { return nil }
    var ahead = radvisory(ra_offset: 0, ra_count: Int32(clamping: bytes))
    _ = fcntl(fd, F_RDADVISE, &ahead)  // not madvise, see RegionMapping.readAhead
    let buffer = device.makeBuffer(bytesNoCopy: base, length: length, options: .storageModeShared) { munmap($0, $1) }
    if buffer == nil { munmap(base, length) }
    return buffer
  }
  /// Writes an unpacked buffer out and hands back the mapped one, on the main thread.
  static func lighten(_ file: URL, _ buffer: MTLBuffer, _ bytes: Int, then: @escaping (MTLBuffer) -> Void) {
    guard compact(file) else { return }
    nonisolated(unsafe) let (buffer, then) = (buffer, then)
    DispatchQueue.global(qos: .background).async {
      guard keep(file, buffer.contents(), bytes), let light = mapped(file, bytes, buffer.device) else { return }
      nonisolated(unsafe) let ready = light
      DispatchQueue.main.async { then(ready) }
    }
  }
  private static func compact(_ url: URL) -> Bool {
    (try? file(url)).map { compactSize($0) > 0 } ?? false
  }
  static func keep(_ file: URL, _ pages: UnsafeRawPointer, _ bytes: Int) -> Bool {
    writer.lock()  // one file at a time
    defer { writer.unlock() }
    if kept(file, bytes) != nil { return true }
    guard let folder, let place = place(file, bytes) else { return false }
    let fm = FileManager.default
    let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
    var room = limit - bytes
    let old = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? [])
      .compactMap { url in (try? url.resourceValues(forKeys: keys)).map { (url, $0.fileSize ?? 0, $0.contentModificationDate ?? .distantPast) } }
      .sorted { $0.2 > $1.2 }
    let mine = prefix(file)
    for (url, size, _) in old {
      let name = url.lastPathComponent
      // Files in use stay readable: their pages belong to the mapping, not to the name.
      if name.hasPrefix(mine) || url.pathExtension == "part" { try? fm.removeItem(at: url); continue }
      if name.contains("scene.bin") { continue }  // needed at every launch, and outside the limit
      room -= size
      if room < 0 { try? fm.removeItem(at: url) }
    }
    let part = folder.appendingPathComponent("new.part")
    let fd = open(part.path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o600)
    guard fd >= 0 else { return false }
    var at = 0
    while at < bytes {
      let n = write(fd, pages + at, min(4 << 20, bytes - at))
      if n <= 0 { break }  // a full disk: the map stays in memory
      at += n
    }
    guard close(fd) == 0, at == bytes, rename(part.path, place.path) == 0 else {
      unlink(part.path)
      return false
    }
    return true
  }
}
