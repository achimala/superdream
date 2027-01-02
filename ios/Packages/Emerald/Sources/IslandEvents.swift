import simd

// A frame of field effects. The cartridge chooses every destination, clue,
// colour and reveal. No route, previous input or animation clock to restore.
struct IslandEvents {
  private typealias Point = SIMD3<Float>
  private(set) var vertices = [BattleInk.Vertex]()

  mutating func stage(_ map: Int32?, poses: inout [Int32: Pose]) {
    vertices.removeAll(keepingCapacity: true)
    guard let map,
      map == FarawayGrass || map == BirthShore || map == NavelSummit || map == SouthernGrove,
      let port = gameReadFrame(), islandSite(port) == map, regionMap() == map,
      let hero = poses[255]
    else { return }
    let g = port.pointee
    func sprite(_ slot: UInt32) -> UInt32 { 0x0202_0630 + 68 * slot }
    func pixel(_ s: UInt32) -> V2 {
      V2(
        Float(Int16(truncatingIfNeeded: g.half(s + 32))),
        Float(Int16(truncatingIfNeeded: g.half(s + 34))))
    }
    let player = g.byte(0x0203_7594)
    guard player < 16 else { return }
    let actor = 0x0203_7350 + player * 36
    let avatar = g.byte(actor + 4)
    guard g.byte(actor) & 1 != 0, g.byte(actor + 8) == 255,
      avatar < 64, g.half(sprite(avatar) + 46) == player
    else { return }
    let origin = pixel(sprite(avatar))
    var stone: V2?
    var liveMew = false
    for i: UInt32 in 0..<16 {
      let o = 0x0203_7350 + 36 * i
      guard g.byte(o) & 1 != 0, g.byte(o + 9) == UInt32(map >> 8), g.byte(o + 10) == 26,
        g.byte(o + 4) < 64
      else { continue }
      let id = 1000 + Int32(g.byte(o + 8))
      let s = sprite(g.byte(o + 4))
      guard g.byte(s + 62) & 1 != 0, g.half(s + 46) == i else { continue }
      let graphic = Int32(g.byte(o + 5))
      let offset = (pixel(s) - origin) / 16
      if (map == NavelSummit && id == 1001 && graphic == 238)
        || (map == SouthernGrove && id == 1002 && (graphic == 187 || graphic == 188))
      {
        guard g.byte(o + 1) & 32 == 0 else {
          poses[id] = nil
          continue
        }
        // The flight and the moving camera share a sprite offset. Read
        // their difference to preserve the exact approach on a mid-flight
        // restore, then lift the model clear of the intervening terrain.
        if gameLocked() && islandScript(port, g.word(0x0300_0e48)) {
          let reach: Float = map == NavelSummit ? 5 : 9
          let progress = min(1, max(0, 1 - (simd_length(offset) - 1) / reach))
          let arc = sin(.pi * progress)
          poses[id]?.position = hero.position + offset
          poses[id]?.lift = 0.28 + 0.83 * arc + 0.14 * progress
          poses[id]?.tilt = 0.13 * sin(2 * .pi * progress)
        }
      }
      if map == BirthShore, id == 1001, graphic == 233 {
        let center = hero.position + offset
        stone = center
        // During a glide the grid already names the landing tile. Both
        // sprites share the same camera offset and the trainer is locked.
        if gameLocked() { poses[id]?.position = center }
        // Second shade of the sprite's current OBJ palette. Red separates
        // from green with each success and collapses back on a reset.
        let bank = g.byte(s + 5) >> 4
        let shade = g.half(0x0500_0204 + 32 * bank)
        let warmth = Float(shade & 31) - Float((shade >> 5) & 31)
        poses[id]?.action.w = -233  // Only this instance of the shared props material.
        poses[id]?.flash = min(1, max(0, warmth / 21))
      }
      if map == FarawayGrass, id == 1001, graphic == 229 {
        liveMew = g.byte(o + 1) & 32 == 0
        // The reveal can cross the trainer's tile. Lift the model over
        // their head and the canopy of grass while it passes.
        if gameLocked() {
          poses[id]?.position = hero.position + offset
          poses[id]?.lift = 0.25 + max(0, 1 - simd_length(offset)) * 1.1
        }
      }
    }
    // A distant template is a spawn point, never a sighting in the grass.
    if map == FarawayGrass && !liveMew { poses[1001] = nil }
    for i: UInt32 in 0..<64 {
      let s = sprite(i)
      guard g.byte(s + 62) & 5 == 1 else { continue }
      switch g.word(s + 28) {
      case emeraldAddress(0x080b_4725) where map == FarawayGrass:
        // The entrance reaction has its own sprite and vertical bounce.
        guard g.half(s + 46) == 0x0101, g.half(s + 48) == 57,
          g.half(s + 50) == 26, let mew = poses[1001], mew.graphic == 229
        else { continue }
        let rise = -Float(Int16(truncatingIfNeeded: g.half(s + 38))) / 16
        let p = Point(mew.position.x, mew.lift + 0.87 + rise, mew.position.y)
        let edge = Point(0.09, 0, 0)
        let top = p + Point(0, 0.44, 0)
        triangle(top - edge, top + edge, p, Point(1, 0.63, 0.15))
        triangle(p - edge, p + edge, p - Point(0, 0.14, 0), Point(1, 0.94, 0.61))
      case emeraldAddress(0x0815_4801) where map == FarawayGrass:
        // Tall grass data[1...5] carries grid coordinates, packed owner,
        // group and current map. Ignore the trainer and resting tufts.
        guard g.half(s + 52) == 0x0139, g.half(s + 54) == 26,
          g.half(s + 56) == FarawayGrass, g.byte(s + 63) & 16 == 0
        else { continue }
        let tile = V2(Float(g.half(s + 48)), Float(g.half(s + 50))) - 7
        let phase = Float(g.byte(s + 43)) + 1 - Float(g.byte(s + 44) & 63) / 4
        rustle(tile, phase / 7)
      case emeraldAddress(0x080b_9db9) where map == BirthShore:
        // The four fragments are screen-space sprites, unlike the stone.
        if let stone {
          let d = (pixel(s) - V2(120, 92)) / 16
          shard(Point(stone.x + d.x, 0.6, stone.y + d.y), d)
        }
      default: break
      }
    }
  }

  private mutating func triangle(_ a: Point, _ b: Point, _ c: Point, _ color: Point) {
    for p in [a, b, c] {
      vertices.append(.init(position: p, color: SIMD4(color, 1)))
    }
  }

  private mutating func rustle(_ tile: V2, _ t: Float) {
    guard t > 0, t < 1 else { return }
    let arc = sin(.pi * t)
    for i in 0..<7 {
      let a = Float(i) * 2.4
      let ray = Point(cos(a), 0, sin(a))
      let side = Point(-ray.z, 0, ray.x) * (0.085 * arc)
      let root = Point(tile.x, 0.32, tile.y) + ray * (0.12 + 0.38 * t)
      let tip = root + Point(0, arc * (0.54 + 0.19 * sin(a)), 0) + ray * (0.42 * t)
      let fold = root + (tip - root) * 0.58 + Point(0, 0.09 * arc, 0)
      triangle(root, fold - side, tip, Point(0.12, 0.44, 0.10))
      triangle(root, tip, fold + side, Point(0.82, 0.94, 0.28))
    }
  }

  private mutating func shard(_ p: Point, _ d: V2) {
    let tail = p - Point(d.x, 0.12, d.y) * 0.68
    let side = Point(0, 0.18, 0)
    triangle(tail, p, p + side, Point(1, 0.64, 0.14))
    triangle(tail, p - side, p, Point(0.88, 0.08, 0.04))
  }
}
