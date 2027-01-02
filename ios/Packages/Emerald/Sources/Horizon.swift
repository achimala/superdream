import Foundation
import Metal
import simd

/// The land past the neighbours. `RegionStream` draws the map the player is on
/// and those around it in full. Every map further out that a camera can still
/// reach is drawn here from a light version of its pack (ios/Tools/far.py),
/// standing where the connections put it.
final class Horizon {
  struct Part {
    let map: Region
    let vertices: MTLBuffer
    let offset: V2
    /// 0 is all there. Above 0 it dissolves, below 0 it is the other half of that pattern.
    var veil: Float = 0
  }
  /// How far the cameras see from the player: 46 tiles north upright, 25 to the sides.
  private static let west: Float = 27, east: Float = 27, north: Float = 50, south: Float = 18
  /// Land carried on past the edge of a map.
  private static let border = V2(25, 46)
  private static let seconds = 0.7
  #if EMERALD_PACKAGE
  private static let distant = GenerationValue { Region.Catalog($0.appendingPathComponent("far")) }
  private static let bases = GenerationValue { Region.Catalog($0.appendingPathComponent("far/base"), ground: true) }
  static var catalog: Region.Catalog { distant.value(at: content) }
  static var grounds: Region.Catalog { bases.value(at: content) }
  #else
  static let catalog = Region.catalog(Region.farDirectory)
  /// What lies under and beyond all of them, one for each map: more of the same land, or sea.
  static let grounds = Region.catalog(Region.farDirectory.appendingPathComponent("base"), ground: true)
  #endif

  private(set) var parts: [Part] = []
  private var current: Int32?
  private var fullCount = 0
  private var standing: [Region.Link] = []
  private var leaving: [Part] = []
  private var arriving = Set<Int32>()
  private var since = -10.0
  private var shelf = LightPacks()
  private var landing: (id: Int32, shelf: LightPacks, ready: DispatchGroup)?

  func trim() {
    landing = nil
    loading = nil
  }

  // Only the game thread resolves a mounted catalog. A new selection retires
  // the old request even when its metadata is still being read.
  private final class Maps: Sendable {
    let full = RegionStream.catalog
    let far = Horizon.catalog
    let ground = Horizon.grounds
    func links(_ id: Int32) -> [Region.Link] { RegionStream.links(id) { full[$0] } }
  }
  private var loading: Maps?
  private static let ahead = DispatchQueue(label: "horizon.metadata", qos: .utility)

  private static func size(_ id: Int32, _ maps: Maps) -> V2? {
    if id == Region.town { return V2(20, 20) }
    return (maps.full[id] ?? maps.far[id]).map { V2(Float($0.width), Float($0.height)) }
  }

  /// Where the maps around `id` stand, nearest first. Some connections of the
  /// game contradict each other in space. The first map to claim a place keeps it.
  private static func layout(_ id: Int32, near: [Region.Link], _ maps: Maps) -> [Region.Link] {
    guard let own = size(id, maps) else { return near }
    var placed = near
    var next = 0
    func free(_ p: V2, _ s: V2) -> Bool {
      placed.allSatisfy { q in
        guard let t = size(q.id, maps) else { return true }
        return p.x + s.x <= q.x || q.x + t.x <= p.x || p.y + s.y <= q.z || q.z + t.y <= p.y
      }
    }
    while next < placed.count {
      let from = placed[next]
      next += 1
      for exit in maps.links(from.id) {
        let p = V2(from.x + exit.x, from.z + exit.z)
        guard !placed.contains(where: { $0.id == exit.id }), let s = size(exit.id, maps),
          p.x < own.x + east + border.x, p.x + s.x > -west - border.x,
          p.y < own.y + south + border.y, p.y + s.y > -north - border.y, free(p, s)
        else { continue }
        placed.append(.init(id: exit.id, x: p.x, z: p.y))
      }
    }
    return placed
  }

  // Plan one more crossing on the same catalogs as the visible view. This
  // covers both the newly visible map and its own distant lookahead.
  private static func beyond(_ id: Int32, near: [Region.Link], _ maps: Maps) -> [Int32] {
    var ahead = [Int32]()
    for link in near where link.id != id {
      let next = [Region.Link(id: link.id, x: 0, z: 0)] + maps.links(link.id)
      ahead += layout(link.id, near: next, maps).dropFirst(next.count).map(\.id)
    }
    return ahead
  }
  @discardableResult
  private static func prepare(_ id: Int32, _ maps: Maps) -> [Region?] {
    let near = [Region.Link(id: id, x: 0, z: 0)] + maps.links(id)
    for link in near { _ = maps.full[link.id]; _ = maps.ground[link.id] }
    let far = layout(id, near: near, maps).dropFirst(near.count).map { maps.far[$0.id] }
    for key in beyond(id, near: near, maps) { _ = maps.far[key] }
    return [maps.ground[id]] + far
  }

  // When leaving an interior, the empty shelf would otherwise upload
  // everything on the first outdoor frame. Keep the visible room intact
  // until the new map and the completed destination agree.
  func expect(_ id: Int32, _ device: MTLDevice) {
    #if EMERALD_PACKAGE
      let maps = Maps()
      loading = maps
      let next = shelf.isEmpty ? LightPacks() : nil
      let ready = DispatchGroup()
      landing = next.map { (id, $0, ready) }
      Self.ahead.async(group: ready) { [weak maps, weak next] in
        guard let maps else { return }
        let visible = Self.prepare(id, maps)
        next?.fetch(visible, ahead: [], device)
      }
    #endif
  }

  func select(_ id: Int32, _ regions: RegionStream, before: [RegionStream.Loaded], device: MTLDevice, time: Double, quiet: Bool) {
    // A cold neighbor can become ready after the player crosses.
    // Rebuild its placement once and fade from its distant mesh.
    if id != current || fullCount != regions.loaded.count {
      let promotion = id == current
      fullCount = regions.loaded.count
      let near = regions.loaded.map { Region.Link(id: $0.map.id, x: $0.offset.x, z: $0.offset.y) }
        + (regions.townOffset.map { [Region.Link(id: Region.town, x: $0.x, z: $0.y)] } ?? [])
      // Not the ground below the last map, which carries that map's number.
      let old = Dictionary(parts.filter { $0.map.light == true && $0.map.ground != true }.map { ($0.map.id, $0) }) { a, _ in a }
      let maps = Maps()
      let all = Self.layout(id, near: near, maps)
      standing = Array(all.dropFirst(near.count))
      let known = current != nil && all.contains { $0.id == current }
      // Preserve an in-progress fade if more buffers land a few frames later.
      let continuing = promotion && !leaving.isEmpty && time - since < Self.seconds
      if !continuing {
        leaving = []
        arriving = []
      }
      if known {
        // The full map takes over from the light one, and the other way round.
        for link in near {
          if let part = old[link.id], part.veil == 0 {
            leaving.append(Part(map: part.map, vertices: part.vertices, offset: V2(link.x, link.z)))
            arriving.insert(link.id)
          }
        }
        for link in standing {
          if let part = before.first(where: { $0.map.id == link.id }), Self.catalog[link.id] != nil {
            leaving.append(Part(map: part.map, vertices: part.vertices, offset: V2(link.x, link.z)))
            arriving.insert(link.id)
          }
        }
      }
      if !continuing { since = known ? time : -10 }
      current = id
      // What the next step over an edge will show.
      let ahead = Self.beyond(id, near: near, maps)
      let visible = [maps.ground[id]] + standing.map { maps.far[$0.id] }
      if let landing, landing.id == id, landing.ready.wait(timeout: .now()) == .success,
        visible.compactMap({ $0 }).allSatisfy({ landing.shelf[$0.key] != nil })
      {
        shelf = landing.shelf
      }
      landing = nil
      shelf.fetch(
        visible,
        ahead: near.map { maps.ground[$0.id] } + ahead.map { maps.far[$0] }, device)
      #if EMERALD_PACKAGE
        loading = maps
        if near.count > 1 {
          Self.ahead.async { [weak maps] in
            for link in near where link.id != id {
              guard let maps else { return }
              Self.prepare(link.id, maps)
            }
          }
        }
      #endif
    }
    let t = Float((time - since) / Self.seconds)
    if t >= 1 || t < 0 || quiet { leaving = []; arriving = [] }
    parts = standing.compactMap { link in
      guard let map = Self.catalog[link.id], let buffer = shelf[map.key] else { return nil }
      return Part(map: map, vertices: buffer, offset: V2(link.x, link.z), veil: arriving.contains(link.id) ? -max(t, 0.001) : 0)
    } + leaving.map { Part(map: $0.map, vertices: $0.vertices, offset: $0.offset, veil: max(t, 0.001)) }
    if let map = Self.grounds[id], let buffer = shelf[map.key] {
      parts.append(Part(map: map, vertices: buffer, offset: .zero))
    }
  }
  /// The share of a full map that shows while it takes over from its light version.
  func veil(_ id: Int32, _ time: Double) -> Float {
    arriving.contains(id) ? -max(0.001, Float((time - since) / Self.seconds)) : 0
  }
}

/// Light packs in memory. Only the visible missing packs wait on the
/// render thread; the lookahead set is always prefetched off-thread.
private final class LightPacks: @unchecked Sendable {
  private let visibleQueue = DispatchQueue(
    label: "horizon.visible", qos: .userInitiated, attributes: .concurrent)
  private let aheadQueue = DispatchQueue(
    label: "horizon.ahead", qos: .background, attributes: .concurrent)
  private let lock = NSLock()
  private var packs = [Int32: MTLBuffer]()
  private var wanted = Set<Int32>()
  private var loading = Set<Int32>()
  private var pending = [Int32: DispatchGroup]()
  var isEmpty: Bool { lock.withLock { packs.isEmpty } }
  subscript(_ id: Int32) -> MTLBuffer? { lock.withLock { packs[id] } }

  @discardableResult
  func fetch(_ now: [Region?], ahead: [Region?], _ device: MTLDevice) -> Bool {
    let visible = now.compactMap { $0 }
    let later = ahead.compactMap { $0 }
    let keys = Set((visible + later).map(\.key))
    lock.lock()
    wanted = keys
    packs = packs.filter { keys.contains($0.key) }
    var scheduled = Set<Int32>()
    var visibleMissing = [Region]()
    var waiting = [DispatchGroup]()
    for map in visible where packs[map.key] == nil {
      if let group = pending[map.key] {
        // An ahead request for this pack is still in flight; join it when the
        // map becomes visible instead of skipping it and drawing no terrain.
        waiting.append(group)
        continue
      }
      guard scheduled.insert(map.key).inserted else { continue }
      loading.insert(map.key)
      let group = DispatchGroup()
      group.enter()
      pending[map.key] = group
      waiting.append(group)
      visibleMissing.append(map)
    }
    var aheadMissing = [Region]()
    for map in later where packs[map.key] == nil && !loading.contains(map.key) {
      guard scheduled.insert(map.key).inserted else { continue }
      loading.insert(map.key)
      let group = DispatchGroup()
      group.enter()
      pending[map.key] = group
      aheadMissing.append(map)
    }
    lock.unlock()
    // Only visible missing maps are awaited; the rest load asynchronously
    // and never hold up this frame or block behind lookahead work.
    for map in visibleMissing {
      visibleQueue.async { [self] in load(map, device) }
    }
    if !waiting.isEmpty {
      for group in waiting { group.wait() }
    }
    for map in aheadMissing {
      aheadQueue.async { [self] in load(map, device) }
    }
    return !waiting.isEmpty
  }

  private func load(_ map: Region, _ device: MTLDevice) {
    let buffer = Packs.buffer(map.file, map.bytes, device)
    let group = lock.withLock { () -> DispatchGroup? in
      if let buffer, wanted.contains(map.key) { packs[map.key] = buffer }
      loading.remove(map.key)
      return pending.removeValue(forKey: map.key)
    }
    group?.leave()
  }
}
