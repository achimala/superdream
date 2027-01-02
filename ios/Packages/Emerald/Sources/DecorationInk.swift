import Foundation
import Metal
import simd

// Models use tile units and the existing field ink pass. All components are
// local to a piece. Even the wall hanging has a backing, rim and painted face.
struct Joinery {
  typealias V = SIMD3<Float>
  typealias C = SIMD4<Float>
  let origin: V
  let cream = C(1, 0.88, 0.60, 1), dark = C(0.07, 0.045, 0.095, 1)
  let gold = C(1, 0.62, 0.11, 1), wood = C(0.46, 0.20, 0.10, 1)
  let palette = [
    C(0.90, 0.10, 0.16, 1), C(0.12, 0.46, 0.91, 1), C(1, 0.65, 0.09, 1),
    C(0.08, 0.65, 0.45, 1), C(0.72, 0.26, 0.60, 1), C(0.45, 0.38, 0.80, 1),
  ]

  func shade(_ color: C, _ value: Float) -> C {
    C(color.x * value, color.y * value, color.z * value, 1)
  }

  // Frusta, pots, cushions and leaves share rings with sloping sides.
  func form(
    _ ink: inout BattleInk, _ center: V, _ size: V, _ color: C,
    sides: Int = 4, taper: Float = 1, bend: Float = 0
  ) {
    let base = origin + center - V(0, size.y / 2, 0)
    let top = base + V(bend, size.y, 0)
    var a = V.zero
    var b = V.zero
    for i in 0...sides {
      let angle = Float(i) * (2 * .pi / Float(sides)) + .pi / 4
      let unit = V(cos(angle), 0, sin(angle))
      let radial = unit * size * (sides == 4 ? 0.707107 : 0.5)
      let c = base + radial
      let d = top + radial * taper
      if i > 0 {
        let light = 0.70 - 0.16 * cos(angle - .pi / Float(sides))
        ink.quad(a, c, d, b, shade(color, light * 0.65), shade(color, light))
        ink.quad(b, d, top, top, color, shade(color, 1.08))
      }
      a = c
      b = d
    }
  }

  func make(_ ink: inout BattleInk, _ p: DecorPiece, wave: Float) {
    let id = Int(p.id)
    let w = Float(p.width)
    let d = Float(p.depth)
    let tint = palette[(id - 1) % palette.count]
    let paint = [
      wood, palette[0], dark, wood, palette[4], palette[1],
      C(0.71, 0.21, 0.12, 1), palette[3], C(0.31, 0.36, 0.47, 1),
    ][(id - 1) % 9]
    let pair: [Float] = [-1, 1]
    switch p.group {
    case 0, 1:
      let desk = p.group == 0
      let height: Float = desk ? 0.66 : 0.36
      for x in pair {
        for z in pair {
          form(
            &ink, V(x * (w / 2 - 0.21), height / 2, z * (d / 2 - 0.21)), V(0.13, height, 0.13),
            paint)
        }
      }
      form(&ink, V(0, height, 0), V(w - 0.13, 0.13, d - 0.13), dark)
      form(&ink, V(0, height + 0.07, 0), V(w - 0.10, 0.11, d - 0.10), paint, taper: 0.94)
      if desk {
        form(&ink, V(0, height + 0.13, 0), V(w - 0.32, 0.018, d - 0.32), cream)
        form(&ink, V(0, height + 0.14, 0), V(w - 0.39, 0.02, d - 0.39), paint)
      } else {
        form(&ink, V(0, 0.73, -0.33), V(0.76, 0.67, 0.12), paint, taper: 0.87)
        form(&ink, V(0, 0.85, -0.26), V(0.48, 0.13, 0.03), cream)
        form(&ink, V(0, 0.51, 0.04), V(0.7, 0.1, 0.56), tint, taper: 0.85)
      }
    case 2:
      form(&ink, V(0, 0.24, 0), V(w * 0.53, 0.48, 0.57), wood, sides: 8, taper: 1.36)
      form(&ink, V(0, 0.47, 0), V(w * 0.78, 0.11, 0.83), cream, sides: 8)
      for i in -2...2 {
        let a = Float(i)
        let leaf = C(0.13 + abs(a) * 0.07, 0.51 + a * 0.09, 0.21, 1)
        let h: Float = 1.04 - abs(a) * 0.21
        let bend = a * w * 0.21 + wave * 0.035
        form(&ink, V(0, 0.5 + h / 2, a * 0.09), V(0.31, h, 0.37), leaf, taper: 0.06, bend: bend)
        if id != 20 && id != 23 {
          form(&ink, V(bend, 0.5 + h, a * 0.09), V(0.26, 0.21, 0.26), tint, sides: 7, taper: 0.6)
        }
      }
    case 3:
      ornament(&ink, id, tint, w, d, wave)
    case 4:
      form(&ink, V(0, 0.019, 0), V(w - 0.05, 0.036, d - 0.05), tint)
      form(&ink, V(0, 0.04, 0), V(w - 0.18, 0.01, d - 0.18), cream)
      form(&ink, V(0, 0.051, 0), V(w - 0.27, 0.013, d - 0.27), tint)
      form(&ink, V(0, 0.063, 0), V(w * 0.49, 0.01, d * 0.49), gold, sides: 6)
      if (51...58).contains(id) {
        form(&ink, V(-0.06, 0.076, 0.11), V(0.23, 0.01, 0.18), dark, sides: 8)
        form(&ink, V(0.02, 0.076, -0.06), V(0.06, 0.01, 0.36), dark)
      }
    case 5:
      form(&ink, V(0, 0.84, 0.44), V(w - 0.08, 1.1, 0.09), wood)
      form(&ink, V(0, 0.84, 0.50), V(w - 0.16, 1, 0.05), cream)
      form(&ink, V(0, 0.84, 0.54), V(w - 0.25, 0.88, 0.035), tint)
      form(&ink, V(0, 0.92, 0.57), V(0.28, 0.28, 0.05), gold)
      form(&ink, V(0, 0.62, 0.57), V(w - 0.31, 0.09, 0.05), cream)
    case 6:
      // A stitched toy, with a taller body for the large dolls.
      let h = d * 0.37
      form(&ink, V(0, h / 2, 0), V(0.61, h, 0.53), tint, sides: 8, taper: 0.78)
      form(&ink, V(0, h + 0.18, 0), V(0.77, 0.42, 0.68), tint, sides: 8, taper: 0.79)
      for sign in pair {
        form(
          &ink, V(sign * 0.19, h + 0.45, 0), V(0.19, 0.25, 0.17), tint, taper: 0.16,
          bend: sign * 0.09)
        form(&ink, V(sign * 0.13, h + 0.20, 0.29), V(0.078, 0.11, 0.05), dark)
        form(&ink, V(sign * 0.21, 0.09, 0.22), V(0.24, 0.16, 0.25), cream, sides: 7)
      }
    default:
      form(&ink, V(0, 0.11, 0), V(0.83, 0.18, 0.77), tint, sides: 8, taper: 1.1)
      form(&ink, V(0, 0.20, 0), V(0.96, 0.035, 0.87), cream, sides: 8)
      form(&ink, V(0, 0.29, 0), V(0.92, 0.16, 0.84), tint, sides: 8, taper: 0.69)
      form(&ink, V(0, 0.37, 0), V(0.13, 0.04, 0.13), gold, sides: 6)
    }
  }

  func ornament(_ ink: inout BattleInk, _ id: Int, _ tint: C, _ w: Float, _ d: Float, _ wave: Float)
  {
    switch id {
    case 25...27:
      for i in 0..<3 {
        form(
          &ink, V(0, 0.17 + 0.34 * Float(i), 0), V(0.87, 0.31, 0.79), palette[[0, 2, 1][id - 25]])
      }
    case 28...30, 39:
      let h: Float = id == 39 ? 0.30 : 1.08 + wave * 0.045
      let color = id == 39 ? wood : palette[id - 28]
      form(&ink, V(0, h / 2, 0), V(0.024, h, 0.024), cream)
      form(&ink, V(0, h - 0.16, 0), V(0.20, 0.34, 0.20), color, sides: 9, taper: 3.4)
      form(&ink, V(0, h + 0.16, 0), V(0.68, 0.31, 0.68), color, sides: 9, taper: 0.39)
    case 31, 32:
      for side: Float in [-1, 1] {
        form(
          &ink, V(side * 0.84, 0.75, 0), V(1.1, 1.5, 2.64), palette[id - 31], taper: 0.52,
          bend: -side * 0.55)
      }
      form(&ink, V(0, 1.52, 0), V(0.68, 0.13, 1.5), cream)
    case 33, 38:
      for i in 0..<4 {
        form(&ink, V(0, 0.08, (Float(i) - 1.5) * d / 4), V(w, 0.16, d / 4 - 0.03), wood)
      }
    case 34:
      for i in 0..<12 {
        form(&ink, V(0, 0.12 * Float(12 - i), Float(i) / 3 - 1.8), V(1.7, 0.14, 0.38), tint)
      }
    case 35, 36, 40:
      let along = id == 35
      for side: Float in [-1, 1] {
        form(
          &ink, V(along ? 0 : side * 0.4, 0.48, along ? side * 0.4 : 0), V(0.14, 0.96, 0.14), wood)
      }
      form(&ink, V(0, 0.60, 0), V(along ? 0.09 : 1, id == 40 ? 0.69 : 0.2, along ? 1 : 0.09), cream)
    case 37:
      for i in 0..<12 {
        let a = Float(i) * .pi / 6
        form(&ink, V(cos(a) * 0.65, 0.18, sin(a) * 0.65), V(0.44, 0.36, 0.44), dark, sides: 8)
      }
    case 45...47:
      form(&ink, V(0, 0.42, 0), V(0.87, 0.77, 0.56), id == 47 ? tint : dark)
      form(&ink, V(0, 0.46, 0.29), V(0.72, 0.5, 0.06), C(0.32, 0.73, 0.89, 1))
      form(&ink, V(0.26, 0.12, 0.29), V(0.10, 0.07, 0.06), gold)
    default:
      form(&ink, V(0, 0.26, 0), V(0.77, 0.52, 0.77), wood, taper: 0.6)
      let metal = id == 42 ? C(0.68, 0.78, 0.90, 1) : id == 43 ? gold : tint
      form(&ink, V(0, 0.81, 0), V(0.35, 0.65, 0.27), metal, taper: 2.2)
      form(&ink, V(0, 1.21, 0), V(0.78, 0.18, 0.60), cream, taper: 0.23)
    }
  }
}

extension DecorationScene {
  func draw(_ ink: inout BattleInk, quiet: Bool) {
    guard present else { return }
    let wave: Float = quiet ? 0 : sin(Float(room.tick % 120) * .pi / 60)
    let placed = pieces.prefix(Int(room.count))
    func furniture(_ p: DecorPiece, preview: Bool) {
      let x = p.x + Float(p.width - 1) / 2
      let z = p.z - Float(p.depth - 1) / 2
      var y: Float = preview ? 0.14 + wave * 0.035 : 0
      if p.group >= 6 {
        for base in placed where base.group == 0 || base.group == 4 {
          if p.x >= base.x && p.x < base.x + Float(base.width) && p.z <= base.z
            && p.z > base.z - Float(base.depth)
          {
            y += base.group == 0 ? 0.82 : 0.075
          }
        }
      }
      // Plants and tall ornaments use their back row for vertical art.
      let front =
        p.group == 2 || (p.group == 3 && p.depth == 2 && p.id != 33 && p.id != 38) || p.group == 6
      Joinery(origin: .init(x, y, front ? p.z : z)).make(&ink, p, wave: wave)
    }
    for p in placed {
      if let state = field[p] {
        let center = p.x + Float(p.width - 1) / 2
        Joinery(origin: .init(center, 0, p.z - (state == .tent ? 1 : 0))).field(
          &ink, p, state)
      } else {
        furniture(p, preview: false)
      }
    }
    guard let center = focus else { return }
    let p = room.cursor
    if !room.removing { furniture(p, preview: true) }
    let pen = Joinery(origin: .init(center.x, 0, center.y))
    let color = room.removing ? pen.cream : pen.gold
    for i: Float in [-1, 1] {
      for j: Float in [-1, 1] {
        let corner = Joinery.V(i * Float(p.width) / 2, 0.11, j * Float(p.depth) / 2)
        pen.form(&ink, corner - .init(i * 0.15, 0, 0), .init(0.39, 0.09, 0.085), color)
        pen.form(&ink, corner - .init(0, 0, j * 0.15), .init(0.085, 0.09, 0.39), color)
      }
    }
    let tip: Float = 2.12 + wave * 0.10
    pen.form(&ink, .init(0, tip, 0), .init(0.065, 0.32, 0.065), color, taper: 6)
    pen.form(&ink, .init(0, tip + 0.21, 0), .init(0.39, 0.10, 0.39), pen.cream, taper: 0.35)
  }
}

// Cache the static additions for one installed grid. Decoration editing
// and script unlocks replace the grid, even when the map ID is unchanged.
struct RoomInk {
  private weak var last: RoomFixtures?
  private var model = BattleInk()

  mutating func draw(_ room: RoomFixtures, into ink: inout BattleInk, regions: RegionStream) {
    guard room.bed != nil || !room.pieces.isEmpty else { return }
    if last !== room {
      model.vertices.removeAll(keepingCapacity: true)
      if let bed = room.bed {
        guard let part = regions.loaded.first(where: { $0.map.id == room.map }) else { return }
        // Keep the correction off replacement room meshes. Read the
        // installed buffer once without modifying GPU or cache bytes.
        let data = Data(bytesNoCopy: part.vertices.contents(), count: part.map.bytes,
                        deallocator: .none)
        if Self.beds[room.map] == digest(data) {
          Joinery(origin: .init(bed.center.x, 0, bed.center.y)).headboard(&model)
        }
      }
      for piece in room.pieces {
        Joinery(origin: .init(Float(piece.x), 0, Float(piece.z))).fixture(&model, piece.kind)
      }
      last = room
    }
    ink.vertices.append(contentsOf: model.vertices)
  }

  private static let beds: [Int32: String] = [
    0x0101: "346d6be8221f0f5f2681d5a3443ae8b0776786f56cec05d537ea6fe54d1026ff",
    0x0301: "d160e9bd261cf01865333acb61715e9cce803b9029d2ad6d18c6541e12a5ee94",
    0x0606: "86cf91ac656169022ec60c5d5f184d4d08a0948e8151408b092c7d759e520ed2",
  ]
}

private extension Joinery {
  func headboard(_ ink: inout BattleInk) {
    form(&ink, V(0, 0.26, 0), V(0.94, 0.52, 0.08), wood)
    form(&ink, V(0, 0.32, 0), V(0.80, 0.24, 0.09), cream)
    form(&ink, V(0, 0.54, 0), V(0.97, 0.06, 0.11), gold)
    for x: Float in [-0.425, 0.425] {
      form(&ink, V(x, 0.31, 0), V(0.11, 0.62, 0.12), wood)
      form(&ink, V(x, 0.63, 0), V(0.14, 0.08, 0.14), gold, sides: 8, taper: 0.72)
    }
  }

  func fixture(_ ink: inout BattleInk, _ kind: RoomFixtures.Kind) {
    let steel = C(0.23, 0.36, 0.44, 1)
    switch kind {
    case .plant:
      make(&ink, DecorPiece(id: 20, group: 2, width: 1, depth: 1, x: 0, z: 0), wave: 0)
    case .bulkhead:
      form(&ink, V(0, 0.29, 0), V(1, 0.58, 1), steel)
      form(&ink, V(0, 0.59, 0), V(1, 0.06, 1), dark)
      form(&ink, V(0, 0.63, 0), V(0.94, 0.04, 0.94), shade(steel, 1.4))
    case .panel:
      form(&ink, V(0, 0.31, 0), V(1, 0.62, 1), wood)
      form(&ink, V(0, 0.64, 0), V(1, 0.06, 1), gold)
    case .pillar:
      form(&ink, V(0, 0.10, 0), V(0.94, 0.20, 0.94), wood)
      form(&ink, V(0, 0.46, 0), V(0.79, 0.56, 0.79), palette[0], sides: 8)
      form(&ink, V(0, 0.77, 0), V(0.91, 0.10, 0.91), gold, sides: 8)
    case .terminal:
      form(&ink, V(0, 0.20, 0), V(0.80, 0.40, 0.66), steel)
      ornament(&ink, 45, cream, 1, 1, 0)
    case .door:
      form(&ink, V(0, 0.64, -0.24), V(0.98, 1.28, 0.21), wood)
      form(&ink, V(0, 0.66, -0.12), V(0.75, 1.08, 0.04), dark)
      form(&ink, V(0, 1.28, -0.20), V(1, 0.09, 0.36), gold)
      form(&ink, V(0.24, 0.56, -0.06), V(0.09, 0.09, 0.12), gold)
    case .pit:
      form(&ink, V(0, 0.025, 0), V(0.94, 0.05, 1), wood)
      form(&ink, V(0, 0.054, 0), V(0.82, 0.012, 1), dark)
    case .border(let dx, let dz):
      let edge = V(Float(dx), 0, Float(dz)) * 0.41
      let span = dx == 0 ? V(1, 0.22, 0.16) : V(0.16, 0.22, 1)
      form(&ink, edge + V(0, 0.11, 0), span, dark)
      form(&ink, edge + V(0, 0.23, 0), span * V(1, 0.16, 1), cream)
    }
  }
}
