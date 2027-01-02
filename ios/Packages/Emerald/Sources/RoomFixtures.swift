// The head of the bed is a north edge, not a solid cell. Emerald lets
// the player pass behind the foot from either side. Use the same edge
// for the model, stick projection and the cartridge step search.
struct BedEdge: Equatable {
  let x, z: Int32

  func crosses(_ a: SIMD2<Int32>, _ b: SIMD2<Int32>) -> Bool {
    a.x == x && b.x == x && min(a.y, b.y) == z - 1 && max(a.y, b.y) == z
  }

  var center: SIMD2<Float> { SIMD2(Float(x), Float(z) - 0.5) }
}

final class RoomFixtures {
  let map: Int32
  enum Kind: Equatable {
    case plant, bulkhead, panel, pillar, terminal, door, pit
    case border(dx: Int, dz: Int)
  }
  struct Piece {
    let x, z: Int
    let kind: Kind
  }
  private(set) var bed: BedEdge?
  private(set) var pieces = [Piece]()

  init() { map = -1 }

  // Use the installed grid, including script changes. IDs are local to
  // a tileset. Do not infer walls from collision alone: the gym beams,
  // movable statues, decorations and Trainer Hill courses have live art.
  init(map: Int32, width: Int, height: Int, cells: [UInt16]) {
    self.map = map
    guard width > 0, height > 0, width * height == cells.count else { return }
    let base = map & 255 == 25 && (0..<24).contains(map >> 8)
    let trick = map & 255 == 29 && (3...10).contains(map >> 8)
    switch map {
    case 0x0101, 0x0301, 0x0606, 0x0d0f, 0x0e0f, 0x10d0f,
      0x3718, 0x3818, 0x3a18, 0x3e18, 0x4218, 0x161a, 0x171a,
      0x121a, 0x411a, 0x000e: break
    default: if !base && !trick { return }
    }
    for i in cells.indices {
      let x = i % width, z = i / width
      let code = cells[i] & 0x3ff
      if cells[i] & 0xc00 == 0 {
        switch (map, code) {
        case (0x0101, 0x284), (0x0301, 0x289), (0x0606, 0x2d3):
          if z > 0, z + 1 < height, cells[i + width] & 0x3ff == code + 8,
            cells[i + width] & 0xc00 != 0
          { bed = BedEdge(x: Int32(x), z: Int32(z)) }
        default: break
        }
        continue
      }
      func add(_ kind: Kind) { pieces.append(Piece(x: x, z: z, kind: kind)) }
      // Mark only exposed edges of voids and recessed walls. The
      // border stays entirely on the blocked side of the shared edge.
      func border() {
        if x > 0 && cells[i - 1] & 0xc00 == 0 { add(.border(dx: -1, dz: 0)) }
        if x + 1 < width && cells[i + 1] & 0xc00 == 0 { add(.border(dx: 1, dz: 0)) }
        if z > 0 && cells[i - width] & 0xc00 == 0 { add(.border(dx: 0, dz: -1)) }
        if z + 1 < height && cells[i + width] & 0xc00 == 0 { add(.border(dx: 0, dz: 1)) }
      }
      switch map {
      case 0x0d0f, 0x0e0f, 0x10d0f: // Mystery Events House and its unlocked layout
        if code == 0x21b { add(.plant) }
      case 0x3718, 0x3818, 0x3a18, 0x3e18, 0x4218: // Abandoned Ship
        if code == 0x201 { add(.bulkhead) }
      case 0x161a, 0x171a: // Battle Palace lobby and corridor
        switch code {
        case 0x210, 0x212: add(.pillar)
        case 0x20d, 0x209: if z < (map == 0x161a ? 4 : 3) { border() }
        case 0x213...0x215, 0x21d, 0x28b...0x28d: add(.panel)
        default: break
        }
      case 0x121a: // Battle Dome lobby
        if code == 0x209 { add(.door) }
        if code == 0x37b { add(.terminal) }
      case 0x411a: // Trainer Hill roof
        if code == 0x36b { border() }
        if code == 0x383 { add(.door) }
      case 0x000e: // Mossdeep Gym
        if code == 0x208 { border() }
      case 0x071d where code == 0x268: border()
      default:
        if trick && code == 0x277 { add(.door) }
        if base {
          switch code {
          case 0x220: add(.terminal)
          case 0x222, 0x223: add(.pit)
          case 0x202, 0x207, 0x209, 0x20f, 0x212: border()
          default: break
          }
        }
      }
    }
  }
}
