import Darwin
import Foundation
import Metal
import simd

// Files are independent so adding a newly authored map needs no central
// registry edits. Coordinates are tile centres. The ID matches SaveBlock1.
struct Region: Decodable {
  static let town: Int32 = 0x900, route: Int32 = 0x1000
  static var directory: URL { content.appendingPathComponent("regions", isDirectory: true) }
  static var farDirectory: URL { content.appendingPathComponent("far", isDirectory: true) }
  // An earlier session's writer may still be running when the renderer registers again.
  private static let packsLock = NSLock()
  nonisolated(unsafe) private static var unpacker: Unpacking.Type?
  /// Set by the renderer (Packs.swift). Nil in the replay tools, which read raw packs.
  static var packs: Unpacking.Type? {
    get { packsLock.withLock { unpacker } }
    set { packsLock.withLock { unpacker = newValue } }
  }
  protocol Unpacking {
    /// The raw pack, if it was unpacked and kept earlier.
    static func kept(_ file: URL, _ bytes: Int) -> URL?
    /// The raw pack in fresh memory of the app. Nil if the file is raw already.
    static func pages(_ file: URL, _ bytes: Int, _ length: Int) -> UnsafeMutableRawPointer?
    /// Writes it out, so that the next mapping costs the app no memory.
    static func keep(_ file: URL, _ pages: UnsafeRawPointer, _ bytes: Int) -> Bool
  }
  struct Link: Decodable {
    let id: Int32
    let x, z: Float
  }
  let id: Int32
  let name: String
  let width, height, bytes: Int
  let indoor: Bool
  let actors: [String: Int32]
  let graphics: [String: Int32]?
  // Legacy regions may already contain the static ship or loose pickups.
  // Only a region built for live props should require or draw a second mesh.
  let fieldModels: Bool?
  // Open-water direction for live passenger ships. No object coordinates.
  let berths: [String: Int32]?
  // Alias zero leaves the field outfit entirely to the live object. Older
  // packs with an explicit town fallback keep that existing fallback.
  func requiresLiveOutfit(_ localID: Int32) -> Bool {
    let key = String(localID)
    guard actors[key] == 0, let raw = graphics?[key] else { return false }
    return (240...255).contains(raw)
  }
  // Omitted by older packs, which baked these objects into the terrain.
  let propIDs: [Int32]?
  let circuit: Circuit.Layout?
  let relief: LedgeRelief?
  /// A light version, for the distance. See Horizon.swift.
  let light: Bool?
  private(set) var ground: Bool?
  /// The full map, its light version and the ground under it share an ID.
  var key: Int32 { ground == true ? id + (1 << 21) : light == true ? id + (1 << 20) : id }
  let chunks: [RegionChunk]
  let links: [Link]
  let buildings: [[Float]]
  // Where this map lies in the whole land, for patterns that cross its borders.
  let at: [Float]?
  // The stream, light packs and disk writer can all outlive the mount.
  private var packDirectory: URL?
  var file: URL {
    let directory = packDirectory ?? (ground == true ? Self.farDirectory.appendingPathComponent("base")
      : light == true ? Self.farDirectory : Self.directory)
    return directory.appendingPathComponent("\(id & 255).\(id >> 8).bin", isDirectory: false)
  }
  // The connected views of a live field all use the same immutable mesh.
  // Construct the metadata once per origin without serializing mesh records
  // through JSON or retaining any file path in the installed pack.
  static func live(
    id: Int32, name: String, width: Int, height: Int, bytes: Int, indoor: Bool,
    actors: [String: Int32], propIDs: [Int32], chunks: [RegionChunk],
    links: [Link], buildings: [[Float]]
  ) -> Region? {
    let region = Region(
      id: id, name: name, width: width, height: height, bytes: bytes, indoor: indoor,
      actors: actors, graphics: nil, fieldModels: nil, berths: nil, propIDs: propIDs,
      circuit: nil, relief: nil, light: nil, ground: nil, chunks: chunks, links: links,
      buildings: buildings, at: [0, 0], packDirectory: nil)
    return region.valid ? region : nil
  }
  private static func read(_ file: URL, in directory: URL, ground: Bool) -> Self? {
    guard let data = try? Data(contentsOf: file),
      var region = try? JSONDecoder().decode(Self.self, from: data), region.valid
    else { return nil }
    region.ground = ground
    region.packDirectory = directory
    return FileManager.default.fileExists(atPath: region.file.path) ? region : nil
  }
  static func catalog(_ directory: URL = Self.directory, ground: Bool = false) -> [Int32: Self] {
    let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    var result: [Int32: Self] = [:]
    for file in files where file.pathExtension == "json" {
      if let region = read(file, in: directory, ground: ground) { result[region.id] = region }
    }
    return result
  }
  #if EMERALD_PACKAGE
  /// The installer already checked every filename against its map ID. Decode
  /// only maps that enter the view or its prefetch list, once per mount.
  final class Catalog: @unchecked Sendable {
    private let directory: URL
    private let ground: Bool
    private let files: Set<String>
    private let lock = NSLock()
    private var loaded: [Int32: Region] = [:]

    init(_ directory: URL, ground: Bool = false) {
      self.directory = directory
      self.ground = ground
      files = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    subscript(_ id: Int32) -> Region? {
      if let known = lock.withLock({ loaded[id] }) { return known }
      // A crossing need not wait for a worker decoding another map.
      let name = "\(id & 255).\(id >> 8).json"
      guard files.contains(name),
        let map = Region.read(directory.appendingPathComponent(name), in: directory, ground: ground),
        map.id == id
      else { return nil }
      lock.withLock { loaded[id] = map }
      return map
    }
  }
  #endif
  // A layout-only swap borrows the event aliases of the active header.
  func withEvents(from source: Region) -> Region {
    Region(
      id: id, name: name, width: width, height: height, bytes: bytes, indoor: indoor,
      actors: source.actors, graphics: source.graphics, fieldModels: source.fieldModels,
      berths: source.berths, propIDs: source.propIDs, circuit: circuit, relief: relief,
      light: light, ground: ground, chunks: chunks, links: links, buildings: buildings,
      at: at, packDirectory: packDirectory)
  }
  private var valid: Bool {
    (1...1024).contains(width) && (1...1024).contains(height)
      && (width + 15) * (height + 14) <= 10240 && (1...134_217_728).contains(bytes)
      && (at == nil || at?.count == 2)
      && !chunks.isEmpty && chunks.allSatisfy { $0.valid(bytes) }
  }
}

struct RegionChunk: Decodable {
  let start, count, vertex: Int
  let material: UInt32
  let tex: Int
  let x, z, top, radius, yaw, scale: Float
  let y: Float?  // a tree on the rise behind a ledge
  func valid(_ bytes: Int) -> Bool {
    // Archive.geometry writes 20-byte vertices, then UInt32 triangles.
    // Only the span is a multiple of 20. Instances may share the same span.
    vertex >= 0 && vertex % 4 == 0 && start > vertex && start <= bytes
      && (start - vertex) % 20 == 0 && count > 0 && count % 3 == 0 && count <= (bytes - start) / 4
  }
}

// Keep the compiler's exact file layout. Only the VM range handed to Metal
// includes the zero-filled tail of the final page. All geometry is immutable.
private final class RegionMapping: @unchecked Sendable {
  static func length(_ bytes: Int) -> Int {
    let page = Int(getpagesize())
    return (bytes + page - 1) / page * page
  }

  private let base: UnsafeMutableRawPointer
  private let bytes, length: Int
  private let packs = Region.packs
  /// Memory of the app, not pages of a file.
  var unpacked: Bool { file == nil }
  private let file: URL?
  #if REGION_STREAM_TEST
    private let lifetime = MappingLifetime()
  #endif

  init?(_ map: Region) {
    let source = map.file
    // A writer can evict the cached name between lookup and open. Once
    // opened, the descriptor pins the right file even if its name goes away.
    let cached = packs?.kept(source, map.bytes).flatMap { url -> (URL, Int32)? in
      let fd = open(url.path, O_RDONLY | O_CLOEXEC)
      return fd < 0 ? nil : (url, fd)
    }
    if cached == nil, let room = packs?.pages(source, map.bytes, Self.length(map.bytes)) {
      (base, bytes, length, self.file) = (room, map.bytes, Self.length(map.bytes), nil)
      return
    }
    let (file, fd) = cached ?? (source, open(source.path, O_RDONLY | O_CLOEXEC))
    self.file = file
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_size == map.bytes,
      info.st_mode & S_IFMT == S_IFREG
    else { return nil }
    bytes = map.bytes
    length = Self.length(bytes)
    guard let address = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0),
      address != MAP_FAILED
    else { return nil }
    base = address
  }

  /// Asks for the file, not for the mapping: madvise would copy every page of a private,
  /// writable mapping into memory of the app.
  func readAhead() {
    guard let file else { return }
    let fd = open(file.path, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else { return }
    var ahead = radvisory(ra_offset: 0, ra_count: Int32(clamping: bytes))
    _ = fcntl(fd, F_RDADVISE, &ahead)
    close(fd)
  }

  private static let writer = DispatchQueue(label: "region.keep", qos: .utility)
  func keep(_ map: Region, then: @escaping @Sendable () -> Void) {
    guard unpacked else { return }
    Self.writer.async { [self] in
      if packs?.keep(map.file, base, bytes) == true { then() }
    }
  }

  func buffer(_ device: MTLDevice) -> MTLBuffer? {
    // Command buffers can outlive both the visible set and the stream.
    // Keep a single owner of munmap even if Metal declines the mapping.
    device.makeBuffer(bytesNoCopy: base, length: length, options: .storageModeShared) {
      [self] _, _ in withExtendedLifetime(self) {}
    } ?? device.makeBuffer(bytes: base, length: bytes, options: .storageModeShared)
  }

  deinit {
    let status = munmap(base, length)
    assert(status == 0)
  }
}

// One replaceable list, even if crossings outpace the disk. No I/O under
// the lock. A cold selection can map immediately without waiting in line.
private final class RegionPrefetch: @unchecked Sendable {
  private let queue = DispatchQueue(label: "region.prefetch", qos: .background)
  private let lock = NSLock()
  private var pending: [Region] = []
  private let device: MTLDevice
  private var ready: [Int32: MTLBuffer] = [:]
  private var running = false
  private var kept: [Int32: MTLBuffer] = [:]

  init(_ device: MTLDevice) { self.device = device }

  /// Writes an unpacked map out. After that it can be mapped instead.
  func keep(_ map: Region, _ mapping: RegionMapping) {
    mapping.keep(map) { [weak self] in
      guard let self, let light = RegionMapping(map), !light.unpacked else { return }
      light.readAhead()
      guard let buffer = light.buffer(device) else { return }
      lock.withLock {
        if self.ready[map.id] != nil { self.ready[map.id] = buffer }
        else { self.kept[map.id] = buffer }
      }
    }
  }
  func takeKept() -> [Int32: MTLBuffer] {
    lock.withLock {
      defer { kept = [:] }
      return kept
    }
  }

  #if REGION_STREAM_TEST
    func drain() -> Set<Int32> { queue.sync { lock.withLock { Set(ready.keys) } } }
  #endif

  func readyKeys() -> Set<Int32> { lock.withLock { Set(ready.keys) } }

  // Visible neighbors outrank speculation. Reuse an in-flight read even
  // if it just moved from the speculative list into the visible set. Keep
  // only as many ready mappings as the new slot and byte budgets hold before
  // scheduling more work.
  func retarget(
    _ maps: [Region], required: [Region] = [], consuming: Bool = false,
    slots: Int = 5, bytes: Int = Int.max
  ) -> [Int32: MTLBuffer] {
    lock.lock()
    let previous = ready
    var seen = Set<Int32>()
    let ordered = (required + maps).filter { seen.insert($0.id).inserted }
    let slotLimit = max(0, slots)
    let byteLimit = max(0, bytes)
    var usedSlots = 0
    var usedBytes = 0
    var retained = [Int32: MTLBuffer]()
    var scheduled = [Region]()
    // Only a selection takes ownership of finished visible neighbors.
    // A trim or warp hint must leave them for the next frame.
    var consumed = Set<Int32>()
    if consuming {
      for map in required where previous[map.id] != nil { consumed.insert(map.id) }
    }
    for map in ordered where !consumed.contains(map.id) {
      let length = RegionMapping.length(map.bytes)
      guard usedSlots < slotLimit, length <= byteLimit - usedBytes else { continue }
      usedSlots += 1
      usedBytes += length
      if let buffer = previous[map.id] {
        retained[map.id] = buffer
      } else {
        scheduled.append(map)
      }
    }
    ready = retained
    pending = scheduled
    let start = !running && !pending.isEmpty
    if start { running = true }
    lock.unlock()
    if start {
      queue.async { [weak self] in
        while self?.step() == true {}
      }
    }
    return previous
  }

  // Poll without joining the worker. A failed mapping leaves no buffer
  // but must still finish its request so the other maps can be published.
  func collect(_ links: [Region.Link]) -> [Int32: MTLBuffer]? {
    lock.withLock {
      guard !pending.contains(where: { map in links.contains { $0.id == map.id } }) else { return nil }
      var result: [Int32: MTLBuffer] = [:]
      for link in links { result[link.id] = ready.removeValue(forKey: link.id) }
      return result
    }
  }

  private func step() -> Bool {
    lock.lock()
    guard let map = pending.first else {
      running = false
      lock.unlock()
      return false
    }
    lock.unlock()
    let mapping = RegionMapping(map)
    mapping?.readAhead()
    let buffer = mapping?.buffer(device)
    lock.lock()
    guard let index = pending.firstIndex(where: { $0.id == map.id }) else {
      lock.unlock()
      return true
    }
    pending.remove(at: index)
    ready[map.id] = buffer
    lock.unlock()
    if let mapping { keep(map, mapping) }
    return true
  }
}

final class RegionStream {
  #if EMERALD_PACKAGE
  private static let maps = GenerationValue { Region.Catalog($0.appendingPathComponent("regions")) }
  static var catalog: Region.Catalog { maps.value(at: content) }
  #else
  static let catalog = Region.catalog()
  #endif
  struct Loaded {
    let map: Region
    let vertices: MTLBuffer
    let offset: V2
  }
  private(set) var current: Int32?
  private(set) var loaded: [Loaded] = []
  private(set) var townOffset: V2?
  private var device: MTLDevice?
  private var reverse: [Int32: MTLBuffer] = [:]
  private var prefetch: RegionPrefetch?
  private var deferred: [Region.Link] = []
  /// For maps out of view. Unpacked ones are memory of the app, so phones with 4 GB keep less.
  private static let budget = (ProcessInfo.processInfo.physicalMemory > 5 << 30 ? 96 : 48) << 20
  /// When memory is short: what is out of view goes, and is read again if it is needed.
  func trim() {
    reverse = [:]
    _ = prefetch?.retarget(
      [], required: deferred.compactMap { Self.catalog[$0.id] },
      slots: 5, bytes: Self.budget)
    _ = prefetch?.takeKept()
  }

  #if REGION_STREAM_TEST
    func drainPrefetch() -> Set<Int32> { prefetch?.drain() ?? [] }
  #endif

  static func links(_ id: Int32) -> [Region.Link] {
    links(id) { catalog[$0] }
  }
  static func links(_ id: Int32, read: (Int32) -> Region?) -> [Region.Link] {
    if id != Region.town { return read(id)?.links ?? [] }
    guard let route = read(Region.route) else { return [] }
    return [Region.Link(id: route.id, x: 0, z: -Float(route.height))]
  }

  // Measure from the closest playable tile on this side of a connection.
  // A link's two offsets can both be nonzero, even for an east/west exit.
  static func approach(_ map: Region, at point: V2) -> (link: Region.Link, distance: Float)? {
    var nearest: (link: Region.Link, distance: Float)?
    for link in map.links {
      let size: V2
      if link.id == Region.town { size = V2(20, 20) }
      else if let other = catalog[link.id] { size = V2(Float(other.width), Float(other.height)) }
      else { continue }
      let local = point - V2(link.x, link.z)
      let distance = max(0, -local.x - 1, -local.y - 1, local.x - size.x, local.y - size.y)
      if distance < (nearest?.distance ?? .infinity) { nearest = (link, distance) }
    }
    return nearest
  }

  private var expected: Int32?
  /// Return true once for a newly announced warp to a different map.
  @discardableResult
  func expect(_ id: Int32) -> Bool {
    guard id >= 0, id != expected else { return false }
    let first = expected == nil  // left over from before the game was opened
    expected = id
    guard !first, id != current else { return false }
    let here = Set(loaded.map(\.map.id))
    let maps = ([id] + Self.links(id).map(\.id)).filter { !here.contains($0) && reverse[$0] == nil }
    _ = prefetch?.retarget(
      maps.compactMap { Self.catalog[$0] },
      required: deferred.compactMap { Self.catalog[$0.id] },
      slots: 5, bytes: Self.budget)
    return true
  }

  /// What was unpacked for this visit and is on disk by now: draw it from there, and the
  /// memory is free as soon as the last frame that used it is done. Not during the flip to
  /// 3D, which knows the pieces of a map by their buffer.
  func lighten() {
    guard let kept = prefetch?.takeKept(), !kept.isEmpty else { return }
    for i in loaded.indices {
      if let buffer = kept[loaded[i].map.id] {
        loaded[i] = Loaded(map: loaded[i].map, vertices: buffer, offset: loaded[i].offset)
      }
    }
    for (id, buffer) in kept where reverse[id] != nil { reverse[id] = buffer }
  }

  func select(_ id: Int32, device: MTLDevice) {
    if self.device !== device {
      self.device = device
      prefetch = RegionPrefetch(device)
      current = nil
      expected = nil
      loaded = []
      reverse = [:]
    }
    guard let prefetch else { return }
    if id == current {
      guard !deferred.isEmpty, let buffers = prefetch.collect(deferred) else { return }
      for link in deferred {
        guard let map = Self.catalog[link.id], let vertices = buffers[link.id] else { continue }
        loaded.append(Loaded(map: map, vertices: vertices, offset: V2(link.x, link.z)))
      }
      deferred.removeAll()
      return
    }
    deferred.removeAll()
    let links = Self.links(id)
    let placements = [Region.Link(id: id, x: 0, z: 0)] + links
    let visible = Set(placements.map(\.id))
    var buffers = reverse.filter { visible.contains($0.key) }
    reverse = [:]

    // The previous edge is kept whole for a U-turn, at most three more
    // maps. Required visible neighbors reserve capacity before reverse or
    // speculative buffers, so a crossing cannot drop one of them.
    var seen = visible
    var slots = 5
    var bytes = Self.budget
    let crossed = loaded.contains { $0.map.id == id } || links.contains { $0.id == current }
    for part in loaded where visible.contains(part.map.id) {
      buffers[part.map.id] = part.vertices
    }
    // On a connected crossing the new center is already drawn in full.
    // Keep using the distant versions of cold neighbors until the worker
    // has mapped, decompressed and created their Metal buffers.
    let connected = crossed && (buffers[id] != nil || id == Region.town)
    let required = connected ? links.compactMap { link -> Region? in
      guard link.id != Region.town, buffers[link.id] == nil else { return nil }
      return Self.catalog[link.id]
    } : []
    let ready = prefetch.readyKeys()
    var requiredNext: [Region] = []
    var scheduledRequired = Set<Int32>()
    var requiredBytes = 0
    for map in required where !ready.contains(map.id) && !scheduledRequired.contains(map.id) {
      let length = RegionMapping.length(map.bytes)
      guard slots > 0, length <= bytes else { continue }
      slots -= 1
      bytes -= length
      requiredBytes += length
      scheduledRequired.insert(map.id)
      requiredNext.append(map)
    }
    for part in loaded where !visible.contains(part.map.id) {
      let length = RegionMapping.length(part.map.bytes)
      guard crossed, slots > 0, length <= bytes,
        seen.insert(part.map.id).inserted else { continue }
      reverse[part.map.id] = part.vertices
      slots -= 1
      bytes -= length
    }
    // The prefetch budget covers the speculative exits below plus the
    // visible neighbors that still need buffers on a connected crossing.
    let prefetchSlots = slots + requiredNext.count
    let prefetchBytes = bytes + requiredBytes
    func reserve(_ map: Region) -> Bool {
      let length = RegionMapping.length(map.bytes)
      guard slots > 0, length <= bytes, seen.insert(map.id).inserted else { return false }
      slots -= 1
      bytes -= length
      return true
    }
    loaded = []
    var next: [Region] = []
    for link in links {
      for exit in Self.links(link.id) {
        if let map = Self.catalog[exit.id], reserve(map) { next.append(map) }
      }
    }
    let prepared = prefetch.retarget(
      next, required: requiredNext, consuming: true,
      slots: prefetchSlots, bytes: prefetchBytes)
    current = id
    townOffset = nil
    loaded = placements.compactMap { link in
      let key = link.id
      let offset = V2(link.x, link.z)
      if key == Region.town {
        townOffset = offset
        return nil
      }
      guard let map = Self.catalog[key] else { return nil }
      if let buffer = buffers[key] ?? prepared[key] {
        return Loaded(map: map, vertices: buffer, offset: offset)
      }
      if connected && key != id && scheduledRequired.contains(key) {
        deferred.append(link)
        return nil
      }
      guard let mapping = RegionMapping(map), let buffer = mapping.buffer(device) else { return nil }
      buffers[key] = buffer
      prefetch.keep(map, mapping)
      return Loaded(map: map, vertices: buffer, offset: offset)
    }
  }
}
