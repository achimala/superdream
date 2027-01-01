import Metal
import UIKit
import simd

/// Shapes, light and lens shared by the Game Corner's slot machine and roulette table. One unit is
/// one pixel of the cartridge's own screen, so a machine can be laid exactly over its picture.
struct ArcadeVertex {
  var place, normal: MTLPackedFloat3
  var uv: SIMD2<Float>
  init(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: SIMD2<Float> = .zero) {
    place = MTLPackedFloat3Make(p.x, p.y, p.z)
    normal = MTLPackedFloat3Make(n.x, n.y, n.z)
    self.uv = uv
  }
}

/// Builds meshes in memory. Nothing is loaded from a file.
struct ArcadeShape {
  typealias P2 = SIMD2<Float>
  typealias P3 = SIMD3<Float>
  var vertices = [ArcadeVertex](), indices = [UInt32]()

  private mutating func grid(_ rows: Int, _ columns: Int, _ point: (Int, Int) -> ArcadeVertex) {
    let first = UInt32(vertices.count)
    let w = UInt32(columns + 1)
    for r in 0...rows { for c in 0...columns { vertices.append(point(r, c)) } }
    for r in 0..<UInt32(rows) {
      for c in 0..<UInt32(columns) {
        let a = first + r * w + c
        indices += [a, a + 1, a + w, a + 1, a + w + 1, a + w]
      }
    }
  }
  /// Adds another shape, turned and moved.
  mutating func add(_ s: ArcadeShape, _ m: simd_float4x4 = matrix_identity_float4x4) {
    let first = UInt32(vertices.count)
    let turn = simd_float3x3(
      P3(m.columns.0.x, m.columns.0.y, m.columns.0.z),
      P3(m.columns.1.x, m.columns.1.y, m.columns.1.z),
      P3(m.columns.2.x, m.columns.2.y, m.columns.2.z)
    ).inverse.transpose
    for v in s.vertices {
      let p = m * SIMD4(v.place.x, v.place.y, v.place.z, 1)
      let n = simd_normalize(turn * P3(v.normal.x, v.normal.y, v.normal.z))
      vertices.append(ArcadeVertex(P3(p.x, p.y, p.z), n, v.uv))
    }
    indices += s.indices.map { $0 + first }
  }
  static func plane(_ w: Float, _ h: Float, columns: Int = 1, rows: Int = 1) -> ArcadeShape {
    var s = ArcadeShape()
    s.grid(rows, columns) { r, c in
      let u = Float(c) / Float(columns)
      let v = Float(r) / Float(rows)
      return ArcadeVertex(P3((u - 0.5) * w, (0.5 - v) * h, 0), P3(0, 0, 1), P2(u, v))
    }
    return s
  }
  /// A profile of (radius, height) turned around the y axis. A repeated point keeps an edge sharp.
  static func lathe(_ profile: [P2], segments: Int = 48) -> ArcadeShape {
    var s = ArcadeShape()
    var normals = [P2](repeating: .zero, count: profile.count)
    for i in 0..<profile.count {
      func edge(_ a: Int, _ b: Int) -> P2 {
        guard a >= 0, b < profile.count else { return .zero }
        let d = profile[b] - profile[a]
        return simd_length(d) < 1e-5 ? .zero : simd_normalize(P2(d.y, -d.x))
      }
      let n = edge(i - 1, i) + edge(i, i + 1)
      normals[i] = simd_length(n) < 1e-5 ? P2(0, 1) : simd_normalize(n)
    }
    s.grid(profile.count - 1, segments) { r, c in
      let a = Float(c) / Float(segments) * 2 * .pi
      let p = profile[r]
      let n = normals[r]
      return ArcadeVertex(
        P3(p.x * cos(a), p.y, p.x * sin(a)), P3(n.x * cos(a), n.y, n.x * sin(a)),
        P2(Float(c) / Float(segments), Float(r) / Float(max(1, profile.count - 1))))
    }
    return s
  }
  static func rounded(_ w: Float, _ h: Float, _ r: Float, steps: Int = 7, top: Float? = nil) -> [P2]
  {
    var out = [P2]()
    let corners: [(P2, Float, Float)] = [
      (P2(w / 2, h / 2), 0, top ?? r), (P2(-w / 2, h / 2), .pi / 2, top ?? r),
      (P2(-w / 2, -h / 2), .pi, r), (P2(w / 2, -h / 2), 1.5 * .pi, r),
    ]
    for (corner, start, r) in corners {
      let center = P2(corner.x - (corner.x > 0 ? r : -r), corner.y - (corner.y > 0 ? r : -r))
      for i in 0...steps {
        let a = start + Float(i) / Float(steps) * .pi / 2
        out.append(center + r * P2(cos(a), sin(a)))
      }
    }
    return out
  }
  private static func outward(_ line: [P2]) -> [P2] {
    line.indices.map { i in
      let a = line[(i + line.count - 1) % line.count]
      let b = line[i]
      let c = line[(i + 1) % line.count]
      func side(_ d: P2) -> P2 { simd_length(d) < 1e-5 ? .zero : simd_normalize(P2(d.y, -d.x)) }
      let n = side(b - a) + side(c - b)
      return simd_length(n) < 1e-5 ? P2(1, 0) : simd_normalize(n)
    }
  }
  /// An outline pushed from `back` to `front`, with a rounded front edge. The outline runs
  /// counterclockwise and every point of it must be visible from its middle.
  static func slab(_ line: [P2], back: Float, front: Float, bevel: Float, steps: Int = 4)
    -> ArcadeShape
  {
    var s = ArcadeShape()
    let out = outward(line)
    let lo = line.reduce(P2(repeating: .infinity), simd_min)
    let hi = line.reduce(P2(repeating: -.infinity), simd_max)
    func uv(_ p: P2) -> P2 { P2((p.x - lo.x) / (hi.x - lo.x), (hi.y - p.y) / (hi.y - lo.y)) }
    let n = line.count
    s.grid(steps + 1, n) { r, c in
      let i = c % n
      guard r > 0 else {
        return ArcadeVertex(P3(line[i].x, line[i].y, back), P3(out[i].x, out[i].y, 0), uv(line[i]))
      }
      let a = Float(r - 1) / Float(steps) * .pi / 2
      let p = line[i] - out[i] * bevel * (1 - cos(a))
      return ArcadeVertex(
        P3(p.x, p.y, front - bevel * (1 - sin(a))),
        P3(out[i].x * cos(a), out[i].y * cos(a), sin(a)), uv(p))
    }
    let first = UInt32(s.vertices.count)
    let mid = line.reduce(.zero, +) / Float(n)
    s.vertices.append(ArcadeVertex(P3(mid.x, mid.y, front), P3(0, 0, 1), uv(mid)))
    for i in 0..<n {
      let p = line[i] - out[i] * bevel
      s.vertices.append(ArcadeVertex(P3(p.x, p.y, front), P3(0, 0, 1), uv(p)))
      s.indices += [first, first + 1 + UInt32(i), first + 1 + UInt32((i + 1) % n)]
    }
    return s
  }
  /// A round bar bent along a closed outline.
  static func frame(_ line: [P2], thick: Float, tall: Float? = nil, sides: Int = 10) -> ArcadeShape
  {
    var s = ArcadeShape()
    let out = outward(line)
    let n = line.count
    let tall = tall ?? thick
    s.grid(sides, n) { r, c in
      let i = c % n
      let a = Float(r) / Float(sides) * 2 * .pi
      let p = line[i] + out[i] * thick * cos(a)
      return ArcadeVertex(
        P3(p.x, p.y, tall * sin(a)),
        simd_normalize(P3(out[i].x * cos(a) / thick, out[i].y * cos(a) / thick, sin(a) / tall)),
        P2(Float(c) / Float(n), Float(r) / Float(sides)))
    }
    return s
  }
  /// The inside of a hole.
  static func sleeve(_ line: [P2], back: Float, front: Float) -> ArcadeShape {
    var s = ArcadeShape()
    let out = outward(line)
    let n = line.count
    s.grid(1, n) { r, c in
      let i = c % n
      return ArcadeVertex(
        P3(line[i].x, line[i].y, r == 0 ? front : back), P3(-out[i].x, -out[i].y, 0),
        P2(Float(c) / Float(n), Float(r)))
    }
    return s
  }
  /// The front of a drum whose axis lies along x. The texture's y counts along its skin from the middle, upwards.
  static func drum(_ width: Float, radius: Float, reach: Float, rows: Int = 40) -> ArcadeShape {
    var s = ArcadeShape()
    s.grid(rows, 1) { r, c in
      let along = reach * (1 - 2 * Float(r) / Float(rows))
      let a = along / radius
      return ArcadeVertex(
        P3((Float(c) - 0.5) * width, radius * sin(a), radius * (cos(a) - 1)), P3(0, sin(a), cos(a)),
        P2(Float(c), along))
    }
    return s
  }
  static func dome(_ rx: Float, _ ry: Float, _ rz: Float, rows: Int = 10, columns: Int = 32)
    -> ArcadeShape
  {
    var s = ArcadeShape()
    s.grid(rows, columns) { r, c in
      let a = Float(r) / Float(rows) * .pi / 2
      let b = Float(c) / Float(columns) * 2 * .pi
      let d = P3(sin(a) * cos(b), sin(a) * sin(b), cos(a))
      return ArcadeVertex(
        d * P3(rx, ry, rz), simd_normalize(d / P3(rx, ry, rz)), P2(0.5 + 0.5 * d.x, 0.5 - 0.5 * d.y)
      )
    }
    return s
  }
  static func ball(_ r: Float) -> ArcadeShape {
    lathe(
      (0...24).map {
        let a = Float($0) / 24 * .pi
        return P2(r * sin(a), -r * cos(a))
      }, segments: 48)
  }
}

final class ArcadeMesh {
  let vertices, indices: MTLBuffer
  let count: Int
  init?(_ device: MTLDevice, _ s: ArcadeShape) {
    guard
      let v = device.makeBuffer(
        bytes: s.vertices, length: s.vertices.count * MemoryLayout<ArcadeVertex>.stride),
      let i = device.makeBuffer(bytes: s.indices, length: s.indices.count * 4)
    else { return nil }
    (vertices, indices, count) = (v, i, s.indices.count)
  }
}

/// How a surface looks. The numbers are those of `arcadeSurface` in Arcade.metal.
enum ArcadeLook: Float {
  case plain, face, reel, matrix, digits, bulb, label, coin, wheel, felt, ball, tile, room, body,
    hub, sprite
}

struct ArcadePart {
  var model = matrix_identity_float4x4
  var tint = SIMD4<Float>(1, 1, 1, 0.4)  // colour, roughness
  var glow = SIMD4<Float>.zero  // light of its own, metal
  var look = SIMD4<Float>.zero  // which look, picture in the atlas, two free numbers
  var spare = SIMD4<Float>.zero
  init(
    _ look: ArcadeLook, _ model: simd_float4x4 = matrix_identity_float4x4,
    _ color: SIMD3<Float> = .one, rough: Float = 0.4,
    metal: Float = 0, glow: SIMD3<Float> = .zero, print: Float = -1, a: Float = 0, b: Float = 0,
    spare: SIMD4<Float> = .zero
  ) {
    self.model = model
    tint = SIMD4(color, rough)
    self.glow = SIMD4(glow, metal)
    self.look = SIMD4(look.rawValue, print, a, b)
    self.spare = spare
  }
}

struct ArcadeItem {
  let mesh: ArcadeMesh
  var parts: [ArcadePart]
  var casts = true, glass = false
}

struct ArcadeLamp { var place = SIMD4<Float>.zero, color = SIMD4<Float>.zero }

struct ArcadeFrame {
  var camera = matrix_identity_float4x4, shadow = matrix_identity_float4x4
  var eye = SIMD4<Float>.zero  // w: ticks
  var key = SIMD4<Float>.zero  // towards the main light, strength
  // Stand-up progress, table type and picture offset.
  var flat = SIMD4<Float>(1, 0, 0, 0)
  var screen = SIMD4<Float>.zero
  var strips:
    (
      SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
      SIMD4<Float>, SIMD4<Float>, SIMD4<Float>
    ) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
}

extension simd_float4x4 {
  static func move(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4(x, y, z, 1)
    return m
  }
  static func turn(_ a: Float, _ axis: SIMD3<Float>) -> simd_float4x4 {
    simd_float4x4(simd_quatf(angle: a, axis: axis))
  }
  static func size(_ x: Float, _ y: Float, _ z: Float) -> simd_float4x4 {
    simd_float4x4(diagonal: SIMD4(x, y, z, 1))
  }
}

/// Where the camera is. `extent` is how much of the world, in cartridge pixels, fits the height of
/// the screen at the distance of the target.
struct ArcadeView {
  var target = SIMD3<Float>.zero, away = SIMD3<Float>(0, 0, 1)
  var extent: Float = 200, far: Float = 520, shift = SIMD2<Float>.zero

  static func mix(_ a: ArcadeView, _ b: ArcadeView, _ t: Float) -> ArcadeView {
    var v = ArcadeView()
    v.target = simd_mix(a.target, b.target, .init(repeating: t))
    v.away = simd_normalize(simd_mix(a.away, b.away, .init(repeating: t)))
    v.extent = exp(log(a.extent) + (log(b.extent) - log(a.extent)) * t)
    v.far = a.far + (b.far - a.far) * t
    v.shift = simd_mix(a.shift, b.shift, .init(repeating: t))
    return v
  }
  var eye: SIMD3<Float> { target + away * far }
  func matrix(aspect: Float, up: SIMD3<Float>) -> simd_float4x4 {
    let z = simd_normalize(away)
    let x = simd_normalize(simd_cross(up, z))
    let y = simd_cross(z, x)
    let e = eye
    let view = simd_float4x4(
      SIMD4(x.x, y.x, z.x, 0), SIMD4(x.y, y.y, z.y, 0), SIMD4(x.z, y.z, z.z, 0),
      SIMD4(-simd_dot(x, e), -simd_dot(y, e), -simd_dot(z, e), 1))
    let near = max(10, far * 0.12)
    let end = far + 1400
    let f = 2 * far / extent
    let lens = simd_float4x4(
      SIMD4(f / aspect, 0, 0, 0), SIMD4(0, f, 0, 0),
      SIMD4(-shift.x, -shift.y, end / (near - end), -1), SIMD4(0, 0, near * end / (near - end), 0))
    return ArtDirection.compose(
      lens * view, lens: ArtDirection.machineLens, rise: ArtDirection.machineRise)
  }
}

/// The renderer. One drawing buffer per displayed tick of the game.
final class ArcadeStage {
  enum Failure: Error { case metal }
  let device: MTLDevice
  private let queue: MTLCommandQueue
  private let slots, roulette, shade, glass, bright, blur, lens: MTLRenderPipelineState
  private let deep, over, none: MTLDepthStencilState
  private let shadows, white: MTLTexture
  private var color, resolved, depth: MTLTexture?, soft = [MTLTexture]()
  private var ring = [[MTLBuffer]](), turn = 0
  private let gate = DispatchSemaphore(value: 3)
  private var screens = [MTLTexture]()
  static let sheet = 2048

  private enum Load {
    case idle
    case preparing
    case ready(ArcadeStage)
    case failed
  }
  private static var load = Load.idle
  static var ready: ArcadeStage? {
    if case .ready(let stage) = load { return stage }
    return nil
  }
  static var preparing: Bool {
    if case .preparing = load { return true }
    return false
  }
  static func approaching(_ map: Int32) {
    // Mauville Game Corner. Entering the building gives Metal time to
    // prepare the machines before a player reaches either one.
    if map == (3 << 8 | 10) { warm() }
  }
  /// Everything is compiled away from the main thread, long before somebody sits down.
  static func warm() {
    guard case .idle = load else { return }
    load = .preparing
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.metal }
        let stage = try ArcadeStage(device, device.makeDefaultLibrary())
        DispatchQueue.main.async { load = .ready(stage) }
      } catch {
        NSLog("Arcade unavailable · %@", String(describing: error))
        DispatchQueue.main.async { load = .failed }
      }
    }
  }

  init(_ device: MTLDevice, _ library: MTLLibrary?) throws {
    guard device.supportsTextureSampleCount(4), let queue = device.makeCommandQueue(), let library
    else { throw Failure.metal }
    (self.device, self.queue) = (device, queue)
    func pipe(
      _ vertex: String, _ fragment: String?, _ format: MTLPixelFormat, samples: Int = 1,
      deep: Bool = false, blend: Bool = false, roulette: Bool? = nil
    )
      throws -> MTLRenderPipelineState
    {
      let p = MTLRenderPipelineDescriptor()
      p.vertexFunction = library.makeFunction(name: vertex)
      if let fragment, var roulette {
        let values = MTLFunctionConstantValues()
        values.setConstantValue(&roulette, type: .bool, index: 0)
        p.fragmentFunction = try library.makeFunction(name: fragment, constantValues: values)
      } else {
        p.fragmentFunction = fragment.flatMap { library.makeFunction(name: $0) }
      }
      guard p.vertexFunction != nil, fragment == nil || p.fragmentFunction != nil else {
        throw Failure.metal
      }
      p.rasterSampleCount = samples
      if format != .invalid, let c = p.colorAttachments[0] {
        c.pixelFormat = format
        if blend {
          c.isBlendingEnabled = true
          c.sourceRGBBlendFactor = .one
          c.destinationRGBBlendFactor = .oneMinusSourceAlpha
          c.writeMask = [.red, .green, .blue]
        }
      }
      if deep { p.depthAttachmentPixelFormat = .depth32Float }
      return try device.makeRenderPipelineState(descriptor: p)
    }
    slots = try pipe(
      "arcadeVertex", "arcadeSurface", .rgba16Float, samples: 4, deep: true, roulette: false)
    roulette = try pipe(
      "arcadeVertex", "arcadeSurface", .rgba16Float, samples: 4, deep: true, roulette: true)
    glass = try pipe(
      "arcadeVertex", "arcadeGlass", .rgba16Float, samples: 4, deep: true, blend: true)
    shade = try pipe("arcadeCast", "arcadeCut", .invalid, deep: true)
    bright = try pipe("arcadeScreen", "arcadeBright", .rgba16Float)
    blur = try pipe("arcadeScreen", "arcadeBlur", .rgba16Float)
    lens = try pipe("arcadeScreen", "arcadeLens", .bgra8Unorm_srgb)
    func rule(_ f: MTLCompareFunction, _ write: Bool) throws -> MTLDepthStencilState {
      let d = MTLDepthStencilDescriptor()
      (d.depthCompareFunction, d.isDepthWriteEnabled) = (f, write)
      guard let s = device.makeDepthStencilState(descriptor: d) else { throw Failure.metal }
      return s
    }
    (deep, over, none) = (
      try rule(.less, true), try rule(.lessEqual, false), try rule(.always, false)
    )
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .depth32Float, width: Self.sheet, height: Self.sheet, mipmapped: false)
    (d.usage, d.storageMode) = ([.renderTarget, .shaderRead], .private)
    let w = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm_srgb, width: 1, height: 1, mipmapped: false)
    guard let map = device.makeTexture(descriptor: d), let one = device.makeTexture(descriptor: w)
    else { throw Failure.metal }
    var pixel = UInt32.max
    one.replace(
      region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
    (shadows, white) = (map, one)
    for _ in 0..<3 {
      let t = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .rgba8Unorm_srgb, width: 240, height: 160, mipmapped: false)
      t.usage = .shaderRead
      guard let screen = device.makeTexture(descriptor: t),
        let a = device.makeBuffer(length: 1 << 18)
      else { throw Failure.metal }
      screens.append(screen)
      ring.append([a])
    }
  }

  private func fit(_ image: MTLTexture) -> Bool {
    if resolved?.width == image.width, resolved?.height == image.height, color != nil, depth != nil,
      soft.count == 4
    {
      return true
    }
    func make(_ format: MTLPixelFormat, _ divide: Int, samples: Int = 1) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: max(1, image.width / divide),
        height: max(1, image.height / divide), mipmapped: false)
      d.usage = samples > 1 ? .renderTarget : [.renderTarget, .shaderRead]
      d.storageMode = .private
      if samples > 1 {
        (d.textureType, d.sampleCount) = (.type2DMultisample, samples)
        #if !targetEnvironment(simulator)
          if device.supportsFamily(.apple1) { d.storageMode = .memoryless }
        #endif
      }
      return device.makeTexture(descriptor: d)
    }
    color = make(.rgba16Float, 1, samples: 4)
    depth = make(.depth32Float, 1, samples: 4)
    resolved = make(.rgba16Float, 1)
    soft = [
      make(.rgba16Float, 4), make(.rgba16Float, 4), make(.rgba16Float, 12), make(.rgba16Float, 12),
    ].compactMap { $0 }
    return color != nil && depth != nil && resolved != nil && soft.count == 4
  }

  /// `picture` is the cartridge's own screen: the source of the lit display and of the flat side of a flip.
  func draw(
    _ items: [ArcadeItem], _ frame: ArcadeFrame, lamps: [ArcadeLamp], art: MTLTexture?,
    print: MTLTexture?,
    picture: UnsafePointer<UInt32>?, into image: MTLTexture, showing drawable: MTLDrawable? = nil
  ) -> Bool {
    guard gate.wait(timeout: .now() + 0.5) == .success else { return false }
    guard fit(image), let cb = queue.makeCommandBuffer() else {
      gate.signal()
      return false
    }
    cb.addCompletedHandler { [gate] done in
      #if DEBUG
        ArcadeStage.time(done.gpuEndTime - done.gpuStartTime)
      #endif
      gate.signal()
    }
    turn = (turn + 1) % 3
    if let picture {
      screens[turn].replace(
        region: MTLRegionMake2D(0, 0, 240, 160), mipmapLevel: 0, withBytes: picture,
        bytesPerRow: 960)
    }
    var frame = frame
    var lamps =
      lamps.prefix(8) + [ArcadeLamp](repeating: ArcadeLamp(), count: max(0, 8 - lamps.count))
    frame.screen = SIMD4(Float(image.width), Float(image.height), 0, 0)
    let stride = MemoryLayout<ArcadePart>.stride
    let total = items.reduce(0) { $0 + $1.parts.count } * stride
    if ring[turn][0].length < total, let more = device.makeBuffer(length: total * 2) {
      ring[turn][0] = more
    }
    let store = ring[turn][0]
    guard store.length >= total else {
      gate.signal()
      return false
    }
    var offsets = [Int]()
    var at = 0
    for item in items {
      offsets.append(at)
      item.parts.withUnsafeBytes { bytes in
        if let from = bytes.baseAddress {
          store.contents().advanced(by: at).copyMemory(from: from, byteCount: bytes.count)
        }
      }
      at += item.parts.count * stride
    }
    func bind(_ e: MTLRenderCommandEncoder) {
      withUnsafeBytes(of: &frame) {
        e.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
        e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1)
      }
      lamps.withUnsafeMutableBufferPointer {
        e.setFragmentBytes($0.baseAddress!, length: 8 * MemoryLayout<ArcadeLamp>.stride, index: 3)
      }
      e.setFragmentTexture(art ?? white, index: 0)
      e.setFragmentTexture(print ?? white, index: 1)
      e.setFragmentTexture(screens[turn], index: 2)
      e.setFragmentTexture(shadows, index: 3)
    }
    func draw(_ e: MTLRenderCommandEncoder, _ wanted: (ArcadeItem) -> Bool) {
      for (i, item) in items.enumerated() where wanted(item) && !item.parts.isEmpty {
        e.setVertexBuffer(item.mesh.vertices, offset: 0, index: 0)
        e.setVertexBuffer(store, offset: offsets[i], index: 2)
        e.setFragmentBuffer(store, offset: offsets[i], index: 2)
        e.drawIndexedPrimitives(
          type: .triangle, indexCount: item.mesh.count, indexType: .uint32,
          indexBuffer: item.mesh.indices,
          indexBufferOffset: 0, instanceCount: item.parts.count)
      }
    }
    let first = MTLRenderPassDescriptor()
    first.depthAttachment.texture = shadows
    first.depthAttachment.loadAction = .clear
    first.depthAttachment.storeAction = .store
    first.depthAttachment.clearDepth = 1
    if let e = cb.makeRenderCommandEncoder(descriptor: first) {
      e.setRenderPipelineState(shade)
      e.setDepthStencilState(deep)
      e.setDepthBias(2, slopeScale: 2.4, clamp: 0.01)
      bind(e)
      draw(e) { $0.casts && !$0.glass }
      e.endEncoding()
    }
    let main = MTLRenderPassDescriptor()
    main.colorAttachments[0].texture = color
    main.colorAttachments[0].resolveTexture = resolved
    main.colorAttachments[0].loadAction = .clear
    main.colorAttachments[0].storeAction = .multisampleResolve
    main.depthAttachment.texture = depth
    main.depthAttachment.loadAction = .clear
    main.depthAttachment.storeAction = .dontCare
    main.depthAttachment.clearDepth = 1
    if let e = cb.makeRenderCommandEncoder(descriptor: main) {
      bind(e)
      e.setRenderPipelineState(frame.flat.y > 0.5 ? roulette : slots)
      e.setDepthStencilState(deep)
      draw(e) { !$0.glass }
      e.setRenderPipelineState(glass)
      e.setDepthStencilState(over)
      draw(e) { $0.glass }
      e.endEncoding()
    }
    func screen(
      _ to: MTLTexture, _ pipe: MTLRenderPipelineState, _ from: [MTLTexture?], _ step: SIMD4<Float>
    ) {
      let d = MTLRenderPassDescriptor()
      d.colorAttachments[0].texture = to
      d.colorAttachments[0].loadAction = .dontCare
      d.colorAttachments[0].storeAction = .store
      guard let e = cb.makeRenderCommandEncoder(descriptor: d) else { return }
      var step = step
      e.setRenderPipelineState(pipe)
      e.setDepthStencilState(none)
      for (i, t) in from.enumerated() { e.setFragmentTexture(t, index: i) }
      e.setFragmentBytes(&step, length: 16, index: 0)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.endEncoding()
    }
    let near = SIMD2<Float>(1 / Float(soft[0].width), 1 / Float(soft[0].height))
    let wide = SIMD2<Float>(1 / Float(soft[2].width), 1 / Float(soft[2].height))
    screen(soft[0], bright, [resolved], SIMD4(near.x, near.y, 0, 0))
    screen(soft[1], blur, [soft[0]], SIMD4(near.x, 0, 0, 0))
    screen(soft[0], blur, [soft[1]], SIMD4(0, near.y, 0, 0))
    screen(soft[2], blur, [soft[0]], SIMD4(wide.x, 0, 0, 0))
    screen(soft[3], blur, [soft[2]], SIMD4(0, wide.y, 0, 0))
    screen(image, lens, [resolved, soft[0], soft[3]], SIMD4(frame.flat.x, frame.eye.w, 0, 0))
    if let drawable {
      cb.present(drawable)
      #if targetEnvironment(macCatalyst) && !EMERALD_PACKAGE
        if let page = drawable as? CAMetalDrawable { MacScreen.submitted(page, on: cb) }
      #endif
    }
    cb.commit()
    #if targetEnvironment(macCatalyst) && !EMERALD_PACKAGE
      // A film takes the layer's picture right after this tick.
      cb.waitUntilCompleted()
    #endif
    return true
  }

  #if DEBUG
    private static var spent = 0.0, counted = 0
    private static func time(_ t: Double) {
      DispatchQueue.main.async {
        (spent, counted) = (spent + t, counted + 1)
        if counted == 180 {
          NSLog("Arcade GPU %.2f ms", spent / 180 * 1000)
          (spent, counted) = (0, 0)
        }
      }
    }
  #endif

  /// Light falls on a patch `reach` wide around the target.
  static func light(_ toward: SIMD3<Float>, at target: SIMD3<Float>, reach: Float, up: SIMD3<Float>)
    -> simd_float4x4
  {
    let z = simd_normalize(toward)
    let x = simd_normalize(simd_cross(up, z))
    let y = simd_cross(z, x)
    let e = target + z * 600
    let view = simd_float4x4(
      SIMD4(x.x, y.x, z.x, 0), SIMD4(x.y, y.y, z.y, 0), SIMD4(x.z, y.z, z.z, 0),
      SIMD4(-simd_dot(x, e), -simd_dot(y, e), -simd_dot(z, e), 1))
    let far: Float = 1200
    return simd_float4x4(
      SIMD4(1 / reach, 0, 0, 0), SIMD4(0, 1 / reach, 0, 0), SIMD4(0, 0, -1 / far, 0),
      SIMD4(0, 0, 0, 1)) * view
  }
}

extension ArcadeFeed {
  /// A recessed payout gate. The tunnel starts behind the guided section of
  /// each coin's trajectory. Its roof, comb and lower sill all write depth.
  func build(
    _ shell: inout ArcadeShape, _ shadow: inout ArcadeShape,
    _ chrome: inout ArcadeShape, _ brass: inout ArcadeShape
  ) {
    typealias S = ArcadeShape
    let p = center
    let w = width
    func rail(_ width: Float, _ height: Float, _ corner: Float, _ depth: Float) -> S {
      S.slab(
        S.rounded(width, height, corner, steps: 4), back: -depth,
        front: 0, bevel: min(0.65, corner * 0.65), steps: 3)
    }
    shadow.add(rail(w + 4, 12, 1.5, 1), .move(p.x, p.y - 1.4, p.z - 20))
    shell.add(rail(w + 9, 6.4, 1.8, 21), .move(p.x, p.y + 6.1, p.z + 0.5))
    chrome.add(rail(w + 3, 1.9, 0.8, 21), .move(p.x, p.y - 6.8, p.z))
    shadow.add(rail(w - 0.4, 0.56, 0.26, 17.2), .move(p.x, p.y - 5.73, p.z - 1.5))
    brass.add(rail(w + 6, 1.5, 0.6, 1.5), .move(p.x, p.y + 3.5, p.z + 1.0))
    brass.add(rail(w + 5, 0.75, 0.32, 2), .move(p.x, p.y + 7.7, p.z + 1))
    for i in 0...ports {
      let edge = i == 0 || i == ports
      let x = p.x - w * 0.5 + pitch * Float(i)
      chrome.add(
        rail(edge ? 2.6 : 1.1, 9.4, 0.5, 18),
        .move(x, p.y - 1.4, p.z - (edge ? 0 : 1.7)))
    }
    for i in 0..<ports {
      // Rolled exit lip and a narrow brass pawl inside each feed path.
      brass.add(rail(pitch - 3.2, 1.25, 0.56, 1.75), .move(x(i), p.y - 5.5, p.z - 0.5))
      chrome.add(rail(5, 1.5, 0.65, 13), .move(x(i), p.y + 2.25, p.z - 3))
    }
  }
}

extension ArcadeCoins {
  func parts(visibleScale: P3 = .one) -> [ArcadePart] {
    coins.map { c in
      let p = c.place
      let shade = max(0, min(0.66, (feed.center.z + 1 - p.z) * 0.055))
      return ArcadePart(
        .coin,
        .move(p.x, p.y, p.z) * simd_float4x4(c.turn)
          * .size(visibleScale.x, visibleScale.y, visibleScale.z), P3(0.96, 0.66, 0.25),
        rough: 0.28, metal: 1, a: shade)
    }
  }
  /// A coin with a raised rim and a reeded edge.
  static var shape: ArcadeShape {
    let r = radius
    let h = thick / 2
    var s = ArcadeShape.lathe(
      [
        SIMD2(0, -h * 0.72), SIMD2(r * 0.76, -h * 0.72), SIMD2(r * 0.76, -h * 0.72),
        SIMD2(r * 0.82, -h), SIMD2(r * 0.94, -h), SIMD2(r, -h * 0.55),
        SIMD2(r, h * 0.55), SIMD2(r * 0.94, h), SIMD2(r * 0.82, h), SIMD2(r * 0.76, h * 0.72),
        SIMD2(r * 0.76, h * 0.72), SIMD2(0, h * 0.72),
      ], segments: 32)
    for i in s.vertices.indices {
      let p = s.vertices[i].place
      s.vertices[i].uv = SIMD2(p.x, p.z) / (2 * r) + 0.5
    }
    return s
  }
}
