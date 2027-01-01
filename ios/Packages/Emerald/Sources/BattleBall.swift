import Metal
import MetalCore
import simd

// A small indexed mesh in the same units as the rescue grip socket.
// Keep the two rims separate so the hinge never stretches a triangle.
struct BattleBall {
  typealias V = SIMD3<Float>
  struct Vertex {
    let x, y, z: Int16
    let u: Int16 = 0, v: Int16 = 0
    let nx, ny, nz, lid: UInt8
    let r, g, b: UInt8
    let tree: UInt8 = 0
    let foot: UInt16 = 0

    init(_ p: V, _ n: V, _ color: Int, _ upper: Bool) {
      func axis(_ a: Float) -> Int16 { Int16((a * 768).rounded()) }
      func normal(_ a: Float) -> UInt8 { UInt8((128 + 126 * a).rounded()) }
      func channel(_ shift: Int) -> UInt8 { UInt8(((color >> shift) & 255) * 160 / 255) }
      (x, y, z) = (axis(p.x), axis(p.y), axis(p.z))
      (nx, ny, nz) = (normal(n.x), normal(n.y), normal(n.z))
      lid = upper ? 1 : 0
      (r, g, b) = (channel(16), channel(8), channel(0))
    }
  }

  private(set) var vertices = [Vertex]()
  private(set) var indices = [UInt32]()
  private static let black = 0x14162a, white = 0xf6f7ff, red = 0xef2738, gold = 0xffca36

  // Emerald item order. The second component adds relief to the spherical cap.
  private static func enamel(_ kind: Int, _ p: V) -> (Int, Float) {
    let x = abs(p.x), y = p.y, z = p.z
    let band = abs(y)
    if band < 0.083 { return (kind == 12 ? red : black, 0) }
    if kind == 11 {
      if band < 0.15 { return (gold, 0.045) }
      if band < 0.22 { return (red, 0.015) }
      return (0x252137, 0)
    }
    guard y > 0 else { return (white, 0) }
    switch kind {
    case 1: // Master
      let pod = max(0, x * 0.78 + y * 0.62 - 0.87)
      if pod > 0 { return (0xff499c, pod * 1.25) }
      if z > 0, (0.32...0.74).contains(y), x < 0.30,
         x > 0.19 || abs(y - 0.47 - x) < 0.076 { return (white, 0.02) }
      return (0x8241ca, 0)
    case 2: // Ultra
      let stripe = (0.31...0.57).contains(x) || (x < 0.57 && abs(z) < 0.16)
      return stripe ? (gold, 0.035) : (black, 0)
    case 3: // Great
      if abs(x - 0.61) < 0.16 && y > 0.29 { return (red, 0.105) }
      return (0x2165dd, 0)
    case 5: // Safari
      let patch = sin(9 * p.x + 5 * z) + cos(11 * y - 6 * z) + sin(7 * y + 5 * p.x)
      return (patch > 0.7 ? 0x345c36 : patch < -0.5 ? 0xd9c577 : 0x87a64a, 0)
    case 6: // Net
      let net = min(abs(sin(6 * (p.x + z))), abs(sin(6 * (p.x - z))))
      return net < 0.29 ? (black, 0.045) : (0x26c8cb, 0)
    case 7: // Dive
      let wave = y + 0.105 * cos(10 * x)
      return wave < 0.34 ? (0x96edff, 0) : wave < 0.49 ? (white, 0.025) : (0x269cec, 0)
    case 8: // Nest
      let arc = y + 0.27 * x
      if (0.31...0.45).contains(arc) || (0.63...0.76).contains(arc) { return (0xffeb61, 0.025) }
      return (arc > 0.76 ? 0x259c65 : 0x93d749, 0)
    case 9: // Repeat
      let ring = hypot(sin(3 * atan2(p.x, z)), 3.2 * (y - 0.49))
      return ring < 0.42 ? (black, 0) : ring < 0.90 ? (gold, 0.055) : (red, 0)
    case 10: // Timer
      if x < 0.14 && y > 0.48 { return (red, 0.14 * y) }
      if x < 0.24 || (x > 0.65 && y < 0.42) { return (black, 0) }
      return (white, 0)
    case 12: return (white, 0)
    default: return (red, 0)
    }
  }

  // Sample a small footprint around each cap vertex once at mesh creation.
  // This softens diagonal stripes without adding textures or fragment work.
  private static func cap(_ kind: Int, _ n: V) -> (Int, Float) {
    guard n.y > 0.12, kind != 4, kind != 11, kind != 12 else { return enamel(kind, n) }
    var rgb = SIMD3<Int32>.zero
    var height: Float = 0
    let offsets: [Float] = [-0.022, 0, 0.022]
    let right = normalize(cross(abs(n.y) < 0.98 ? V(0, 1, 0) : V(0, 0, 1), n))
    let up = cross(n, right)
    for x in offsets {
      for y in offsets {
        let (c, h) = enamel(kind, normalize(n + right * x + up * y))
        rgb &+= SIMD3(Int32(c >> 16), Int32(c >> 8 & 255), Int32(c & 255))
        height += h
      }
    }
    let color = ((Int(rgb.x) / 9) << 16) | ((Int(rgb.y) / 9) << 8) | (Int(rgb.z) / 9)
    return (color, height / 9)
  }

  init(_ kind: Int) {
    let steps = 96
    // Rings are ordered from south to north for the shell, back to front
    // for the stepped latch. Share the longitude seam in each strip.
    func strip(_ first: Int) {
      for j in 0..<steps {
        let a = UInt32(first + j), b = UInt32(first + (j + 1) % steps)
        let c = a + UInt32(steps), d = b + UInt32(steps)
        indices += [a, b, c, b, d, c]
      }
    }
    let radius: Float = 0.115
    for upper in [false, true] {
      let rows = upper ? 36 : 18
      for row in 0...rows {
        let t = Float(upper ? row : row - rows) * (.pi / (2 * Float(rows)))
        let start = vertices.count
        for j in 0..<steps {
          let a = Float(j) * (2 * .pi / Float(steps))
          let n = V(sin(a) * cos(t), sin(t), cos(a) * cos(t))
          let (color, relief) = Self.cap(kind, n)
          vertices.append(Vertex(n * (radius * (1 + relief)), n, color, upper))
        }
        if row > 0 { strip(start - steps) }
      }
      // Dark, flat inner faces visible once the two halves part.
      let start = vertices.count
      let normal = V(0, upper ? -1 : 1, 0)
      vertices.append(Vertex(.zero, normal, Self.black, upper))
      for j in 0..<steps {
        let a = Float(j) * (2 * .pi / Float(steps))
        vertices.append(Vertex(V(sin(a), 0, cos(a)) * radius, normal, 0x37394c, upper))
        let a0 = UInt32(start), b = UInt32(start + 1 + j), c = UInt32(start + 1 + (j + 1) % steps)
        indices += upper ? [a0, c, b] : [a0, b, c]
      }
    }
    let rim = kind == 12 ? Self.red : kind == 11 ? Self.gold : Self.black
    let latch: [(Float, Float, Int)] = [
      (0.28, 0.94, rim), (0.28, 1.015, rim), (0.22, 1.045, rim),
      (0.19, 1.05, Self.white), (0.14, 1.05, 0x8597ae),
      (0.12, 1.08, Self.white), (0, 1.09, Self.white)
    ]
    for (i, ring) in latch.enumerated() {
      let start = vertices.count
      for j in 0..<steps {
        let a = Float(j) * (2 * .pi / Float(steps))
        let p = V(cos(a) * ring.0, sin(a) * ring.0, ring.1)
        let n = i < 2 ? V(cos(a), sin(a), 0) : V(0, 0, 1)
        vertices.append(Vertex(p * radius, n, ring.2, false))
      }
      if i > 0 { strip(start - steps) }
    }
  }

  func mesh(_ device: MTLDevice) -> MeshSlice? {
    guard MemoryLayout<Vertex>.stride == 20,
      let v = device.makeBuffer(bytes: vertices, length: vertices.count * 20),
      let i = device.makeBuffer(bytes: indices, length: indices.count * 4)
    else { return nil }
    return MeshSlice(vertices: v, offset: 0, nextOffset: 0, indices: i, indexOffset: 0, count: indices.count)
  }
}
