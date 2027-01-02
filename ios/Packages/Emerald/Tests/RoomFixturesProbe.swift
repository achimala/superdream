@main
enum RoomFixturesProbe {
  static func main() {
    for (map, tile): (Int32, UInt16) in [(0x0101, 0x284), (0x0301, 0x289), (0x0606, 0x2d3)] {
      var cells = [UInt16](repeating: 0x3001, count: 9)
      cells[4] = tile | 0x3000
      cells[7] = (tile + 8) | 0x400
      let edge = RoomFixtures(map: map, width: 3, height: 3, cells: cells).bed!
      let above = SIMD2<Int32>(1, 0), here = SIMD2<Int32>(1, 1)
      precondition(edge.center == SIMD2<Float>(1, 0.5))
      precondition(edge.crosses(above, here) && edge.crosses(here, above))
      precondition(!edge.crosses(.init(0, 1), here) && !edge.crosses(here, .init(2, 1)))
      precondition(!edge.crosses(.init(0, 0), .init(0, 1)))
      precondition(RoomFixtures(map: 0x0001, width: 3, height: 3, cells: cells).bed == nil)
      cells[7] &= 0x3ff
      precondition(RoomFixtures(map: map, width: 3, height: 3, cells: cells).bed == nil)
    }

    func kinds(_ map: Int32, _ word: UInt16) -> [RoomFixtures.Kind] {
      RoomFixtures(map: map, width: 2, height: 1, cells: [word, 1]).pieces.map(\.kind)
    }
    let east = RoomFixtures.Kind.border(dx: 1, dz: 0)
    for map: Int32 in [0x3718, 0x3818, 0x3a18, 0x3e18, 0x4218] {
      precondition(kinds(map, 0x3601) == [.bulkhead])
      precondition(kinds(map, 0x3201).isEmpty)
    }
    for map: Int32 in [0x0d0f, 0x10d0f, 0x0e0f] {
      precondition(kinds(map, 0x61b) == [.plant])
    }
    precondition(kinds(0x161a, 0x610) == [.pillar])
    precondition(kinds(0x171a, 0x612) == [.pillar])
    precondition(kinds(0x121a, 0x77b) == [.terminal])
    precondition(kinds(0x411a, 0x76b) == [east])
    precondition(kinds(0x411a, 0x36b).isEmpty)
    precondition(kinds(0x000e, 0x608) == [east])
    precondition(kinds(0x071d, 0x668) == [east])
    precondition(kinds(0x031d, 0x677) == [.door])
    precondition(kinds(0x031d, 0x277).isEmpty)
    for number: Int32 in 0..<24 {
      let map = number * 256 + 25
      precondition(kinds(map, 0x620) == [.terminal])
      precondition(kinds(map, 0x623) == [.pit])
      precondition(kinds(map, 0x223).isEmpty)
    }
    // Same tile numbers at unrelated sites, a live Trainer Hill course,
    // a switch-controlled Mauville beam, and a partial grid.
    precondition(kinds(0x1819, 0x620).isEmpty)
    precondition(kinds(0x3d1a, 0x608).isEmpty)
    precondition(kinds(0x000a, 0x628).isEmpty)
    precondition(RoomFixtures(map: 0x3718, width: 2, height: 1, cells: [0x601]).pieces.isEmpty)
  }
}
