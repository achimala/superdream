import simd

// Scales point along the three walkable lanes. Emphasis follows the actual
// walker, never the hidden room roll. The hint giver keeps her own dialogue.
struct BattlePike {
  private var doors = [V2]()
  private var tick: UInt32 = 0
  private(set) var striking = false

  mutating func sample(_ map: Int32) {
    doors.removeAll(keepingCapacity: true)
    striking = false
    guard map == PikePaths || map == PikeRoom, let frame = gameReadFrame(),
      regionMap() == map, pikeField(frame, map)
    else { return }
    let port = frame.pointee
    tick = port.frame
    let events = port.word(0x0203_731c)
    if map == PikeRoom {
      // Wait between the status creature's approach and the result printer.
      striking = port.word(0x0300_0e48) == PikeStrike && regionPhase() == RegionScript
      return
    }
    guard events == emeraldAddress(0x0853_cd40), port.byte(events + 2) == 9, !gameLocked() else { return }
    let triggers = port.word(events + 12)
    guard triggers == emeraldAddress(0x0853_ccb0) else { return }
    for i: UInt32 in 0..<3 {
      let p = triggers + i * 16
      doors.append(V2(Float(port.half(p)), Float(port.half(p + 2))))
    }
  }

  func draw(_ ink: inout BattleInk, hero: V2, source: V2?, quiet: Bool) {
    typealias V = SIMD3<Float>
    typealias C = SIMD4<Float>
    let beat = Float(tick % 96) * (.pi / 48)
    for door in doors {
      let near = max(0, 1 - distance(hero, door) / 5)
      for i in 0..<3 {
        let pulse = quiet ? 0 : 0.5 + 0.5 * cos(beat + Float(i) * 1.3)
        let center = V(door.x, 0.035, door.y + 0.32 + Float(i) * 0.29)
        let tip = V(0, 0, 0.115)
        let edge = V(0.28 - 0.05 * Float(i), 0, 0)
        let alpha = 0.42 + near * (0.25 + pulse * 0.32)
        ink.quad(
          center - edge, center - tip, center + edge, center + tip,
          C(0.09, 0.32, 0.31, alpha), C(1, 0.79, 0.36, alpha))
      }
    }
    guard striking, let source else { return }
    // Two crossing washes between the moving creature and player. The
    // script owns both ends of the effect, including mid-animation restores.
    let start = V(source.x, 0.55, source.y)
    let end = V(hero.x, 0.72, hero.y)
    for sign: Float in [-1, 1] {
      var line = [V]()
      var widths = [V]()
      for i in 0...16 {
        let u = Float(i) / 16
        let wave = quiet ? 0 : beat * 5
        let r = sin(.pi * u) * sign
        let arc = V(0.38 * cos(8 * u - wave), 0.24 * sin(8 * u - wave), 0)
        line.append(start + (end - start) * u + r * arc)
        widths.append(V(0.028, 0.086, 0) * r)
      }
      ink.strip(line, widths, C(0.83, 0.48, 0.97, 0.92), 1)
    }
  }
}
