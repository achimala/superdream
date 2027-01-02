import MetalKit
import UIKit
import simd

// Resolve both meshes from one installed generation. Validate offsets and
// indices before giving Metal direct access to the compact scene records.
private struct FlightMesh {
  struct Part: Decodable {
    let vertex, start, count, stride, poses, tex, actor: Int
    let skin: Int?
  }
  struct Identity: Decodable {
    let species, actor, joints: Int
    let shiny: Bool
  }
  struct Index: Decodable {
    let chunks: [Part], bytes, textures: Int
    let graphics: Int?
    let rigs: [String: [RescueJoint]]?
  }
  let buffer: MTLBuffer
  let parts: [Part], maps: [Int: MTLTexture], joints: [RescueJoint]
  let bind: RideSkeleton?

  init?(_ device: MTLDevice, root: URL, crew: FlyMap.Crew, human: Bool) {
    let graphic = crew.girl ? 92 : 2
    let dex = "dex/\(crew.species)" + (crew.shiny ? "-shiny" : "")
    let folder = root.appendingPathComponent(human ? "humans/\(graphic)" : dex)
    guard let index = try? Data(contentsOf: folder.appendingPathComponent("scene.json")),
      let scene = try? JSONDecoder().decode(Index.self, from: index),
      let first = scene.chunks.first, scene.bytes > 0, scene.bytes <= 64 << 20,
      let bytes = try? Packs.data(folder.appendingPathComponent("scene.bin")),
      bytes.count == scene.bytes
    else { return nil }
    let rig = scene.rigs?[String(first.actor)] ?? []
    if human {
      guard scene.graphics == graphic, [13, 19].contains(first.poses) else { return nil }
      bind = nil
    } else {
      guard let meta = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
        let identity = try? JSONDecoder().decode(Identity.self, from: meta),
        identity.species == crew.species, identity.shiny == crew.shiny,
        identity.actor == first.actor,
        identity.joints == rig.count, let fit = RideSkeleton(crew.species, rig)
      else { return nil }
      bind = fit
    }
    var textures = [Int: MTLTexture]()
    let loader = MTKTextureLoader(device: device)
    for c in scene.chunks {
      guard !human || c.skin == nil, c.actor == first.actor, c.poses == first.poses, c.vertex >= 0,
        c.vertex.isMultiple(of: 4), c.stride > 0, c.stride.isMultiple(of: 20),
        c.start <= bytes.count, c.start > c.vertex, c.start.isMultiple(of: 4),
        c.count > 0, c.count.isMultiple(of: 3), c.count <= (bytes.count - c.start) / 4,
        c.poses > 0, c.poses <= (c.start - c.vertex) / c.stride,
        c.tex > 0, c.tex < scene.textures
      else { return nil }
      let count = c.stride / 20
      guard
        bytes.withUnsafeBytes({ (raw: UnsafeRawBufferPointer) -> Bool in
          let indices = UnsafeRawBufferPointer(rebasing: raw[c.start..<(c.start + c.count * 4)])
          guard indices.bindMemory(to: UInt32.self).allSatisfy({ $0 < count }) else { return false }
          if human { return true }
          guard let skin = c.skin, skin >= 0, skin.isMultiple(of: 4),
            count <= (bytes.count - skin) / 8
          else { return false }
          for k in 0..<count {
            let b = skin + k * 8
            for i in 0..<4 where Int(raw[b + i]) >= rig.count { return false }
            if raw.loadUnaligned(fromByteOffset: b + 4, as: UInt32.self) == 0 { return false }
          }
          return true
        })
      else { return nil }
      if textures[c.tex] == nil {
        let url = folder.appendingPathComponent("t\(c.tex).png")
        guard
          let texture = try? loader.newTexture(
            URL: url,
            options: [
              .SRGB: true, .generateMipmaps: true,
              .textureStorageMode: MTLStorageMode.private.rawValue,
            ])
        else { return nil }
        textures[c.tex] = texture
      }
    }
    guard
      let mesh = bytes.withUnsafeBytes({
        device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)
      })
    else { return nil }
    buffer = mesh
    parts = scene.chunks
    joints = rig
    maps = textures
  }
}

private typealias F4 = SIMD4<Float>
private typealias F3 = SIMD3<Float>
private struct FlightLens {
  var clip: simd_float4x4
  var eye, forward, right, up, sun, seat, course, route, inlet: F4

  init(_ pose: FlightPose, _ page: FlyMap.Page, _ t: Float, _ aspect: Float, _ dragon: Bool) {
    let high = smooth(t, 59, 141) - smooth(t, 189, 259)
    let sweep = smooth(t, -20, 225)
    let bearing = pose.heading + 0.78 + 2.40 * sweep + 1.24 * smooth(t, 158, 249)
    let elevation = 0.13 + 0.42 * high + 0.72 * smooth(t, 176, 256) + ArtDirection.flightRise
    let ray = F3(sin(bearing) * cos(elevation), sin(elevation), cos(bearing) * cos(elevation))
    let wide = smooth(t, 13, 77) - smooth(t, 124, 202)
    let cruise = smooth(t, 36, 112)
    let lead: Float = dragon ? 1.04 - 3.36 * wide - 0.34 * cruise : 0
    let track = F3(sin(pose.heading), 0, cos(pose.heading))
    let descent = smooth(t, 203, 268)
    let focus = pose.center + F3(0, 0.16 - high * 0.28, 0) + track * (lead + 7.4 * descent)
    let zoom: Float = dragon ? 6.55 + 5.1 * wide + 1.38 * cruise : 5.6 + 1.26 * wide + high * 0.68
    let radius =
      (zoom + 13.9 * descent) * max(1, min(1.74, 1.26 / aspect)) / ArtDirection.flightLens
    let camera = focus + ray * radius
    let f = -ray
    let x = simd_quatf(angle: pose.roll * 0.23, axis: f).act(normalize(cross(f, FlightPose.up)))
    let y = cross(x, f)
    let h: Float = 0.418 + high * 0.067
    let w = aspect * h
    let depth: Float = 1000 / (1000 - 0.085)
    let view = simd_float4x4(
      F4(x, -dot(x, camera)), F4(y, -dot(y, camera)),
      F4(f, -dot(f, camera)), F4(0, 0, 0, 1)
    ).transpose
    clip =
      simd_float4x4(
        F4(1 / w, 0, 0, 0), F4(0, 1 / h, 0, 0), F4(0, 0, depth, 1), F4(0, 0, -0.085 * depth, 0))
      * view
    eye = F4(camera, t)
    forward = F4(f, 0)
    right = F4(x * w, 0)
    up = F4(y * h, 0)
    inlet = pose.inlet
    let az = atan2f(inlet.x - 32 * Float(page.home.x), inlet.y - 32 * Float(page.home.y)) + 4.34
    sun = F4(normalize(F3(sin(az), 0.245, cos(az))), 0)
    seat = F4(pose.center, high)
    course = F4(sin(pose.heading), cos(pose.heading), pose.roll, dragon ? 1 : 0)
    route =
      F4(Float(page.home.x), Float(page.home.y), Float(page.cursor.x), Float(page.cursor.y)) * 32
  }
}

// Published once after the background build. Only the HUD submits frames.
private final class FlightStage: @unchecked Sendable {
  let queue: MTLCommandQueue
  let body, trainer: FlightMesh
  let sky, land, vapor, spray, village, grove, skin, cloth: MTLRenderPipelineState
  private static let plots = 48 * 40
  private let parcels, relief: MTLComputePipelineState
  private let lots: MTLBuffer
  private let heights: MTLTexture
  private var mappedRoute: F4?
  let weather: MTLTexture
  let soft: MTLDepthStencilState
  let depth: MTLDepthStencilState
  let chart: MTLTexture
  let terrain: MTLBuffer
  var z: MTLTexture?

  init?(root: URL, crew: FlyMap.Crew, grid: [UInt8]) {
    guard let d = MTLCreateSystemDefaultDevice(), let queue = d.makeCommandQueue(),
      let library = d.makeDefaultLibrary(), grid.count == 420
    else { return nil }
    self.queue = queue
    func pipeline(_ v: String, _ f: String, translucent: Bool = false) -> MTLRenderPipelineState? {
      let p = MTLRenderPipelineDescriptor()
      guard let vs = library.makeFunction(name: v), let fs = library.makeFunction(name: f)
      else { return nil }
      p.vertexFunction = vs
      p.fragmentFunction = fs
      p.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
      if translucent, let a = p.colorAttachments[0] {
        a.isBlendingEnabled = true
        a.sourceRGBBlendFactor = .one
        a.sourceAlphaBlendFactor = .one
        a.destinationRGBBlendFactor = .oneMinusSourceAlpha
        a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      }
      p.depthAttachmentPixelFormat = .depth32Float
      return try? d.makeRenderPipelineState(descriptor: p)
    }
    let state = MTLDepthStencilDescriptor()
    state.depthCompareFunction = .lessEqual
    state.isDepthWriteEnabled = true
    let cloudDepth = MTLDepthStencilDescriptor()
    cloudDepth.depthCompareFunction = .lessEqual
    cloudDepth.isDepthWriteEnabled = false
    // Bake one tileable low-frequency volume at chart load. All banks
    // advance through the same fixed density field with the sea breeze.
    let fog = MTLTextureDescriptor()
    fog.textureType = .type3D
    fog.width = 64
    fog.height = 64
    fog.depth = 64
    fog.pixelFormat = .rgba8Unorm
    fog.storageMode = .private
    fog.usage = [.shaderRead, .shaderWrite]
    guard let weather = d.makeTexture(descriptor: fog),
      let compute = library.makeFunction(name: "flightWeather"),
      let weatherPass = try? d.makeComputePipelineState(function: compute),
      let cb = queue.makeCommandBuffer(), let encoder = cb.makeComputeCommandEncoder()
    else { return nil }
    encoder.setComputePipelineState(weatherPass)
    encoder.setTexture(weather, index: 0)
    encoder.dispatchThreadgroups(
      MTLSize(width: 8, height: 8, depth: 16),
      threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4))
    encoder.endEncoding()
    cb.commit()
    self.weather = weather
    guard let sky = pipeline("flightHorizon", "flightOcean"),
      let land = pipeline("flightRelief", "flightIsland"),
      let vapor = pipeline("flightCloud", "flightSilver", translucent: true),
      let spray = pipeline("flightSpray", "flightMist"),
      let village = pipeline("flightVillage", "flightTile"),
      let grove = pipeline("flightOrchard", "flightLeaves"),
      let sites = library.makeFunction(name: "flightSites"),
      let parcels = try? d.makeComputePipelineState(function: sites),
      let contour = library.makeFunction(name: "flightContour"),
      let relief = try? d.makeComputePipelineState(function: contour),
      let lots = d.makeBuffer(
        length: Self.plots * 4 * MemoryLayout<F4>.stride, options: .storageModePrivate),
      let soft = d.makeDepthStencilState(descriptor: cloudDepth),
      let skin = pipeline("flightActor", "flightPaint"),
      let cloth = pipeline("flightCape", "flightSilk"),
      let depth = d.makeDepthStencilState(descriptor: state),
      let body = FlightMesh(d, root: root, crew: crew, human: false),
      let trainer = FlightMesh(d, root: root, crew: crew, human: true)
    else { return nil }
    self.sky = sky
    self.land = land
    self.vapor = vapor
    self.village = village
    self.grove = grove
    self.parcels = parcels
    self.relief = relief
    self.lots = lots
    self.spray = spray
    self.soft = soft
    self.skin = skin
    self.cloth = cloth
    self.depth = depth
    self.body = body
    self.trainer = trainer
    // Region sections are route IDs, not height samples. Give inland
    // routes, sea routes, ports and the volcanic ridge different profiles.
    let td = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rg16Float, width: 30, height: 17, mipmapped: false)
    td.usage = .shaderRead
    guard let map = d.makeTexture(descriptor: td) else { return nil }
    var cells = [SIMD2<Float16>](repeating: .zero, count: 510)
    for (i, id) in grid.enumerated() {
      let x = i % 28
      let y = i / 28
      var h: Float = x < 14 && y < 10 ? 0.62 : 0
      switch id {
      case 0...15, 58: h = 1
      case 56, 57: h = 1.55
      case 16...19, 25...37: h = 0.87
      case 20...24, 38...49: h = 0.22
      default: break
      }
      cells[(y + 1) * 30 + x + 1] = SIMD2(Float16(h), id < 16 || id == 58 ? 1 : 0)
    }
    cells.withUnsafeBytes {
      map.replace(
        region: MTLRegionMake2D(0, 0, 30, 17), mipmapLevel: 0,
        withBytes: $0.baseAddress!, bytesPerRow: 30 * 4)
    }
    chart = map
    // One fixed lattice across the chart with an ocean margin, 16 samples
    // between section centres. Keep the two-unit spacing through the descent.
    let width = (map.width - 1) * 16
    let height = (map.height - 1) * 16
    let field = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba32Float, width: width + 1, height: height + 1, mipmapped: false)
    field.storageMode = .private
    field.usage = [.shaderRead, .shaderWrite]
    guard let heights = d.makeTexture(descriptor: field) else { return nil }
    self.heights = heights
    var indices = [UInt32]()
    indices.reserveCapacity(width * height * 6)
    let row = UInt32(width + 1)
    for y in 0..<height {
      for x in 0..<width {
        let k = UInt32(y * (width + 1) + x)
        indices.append(contentsOf: [k, k + 1, k + row, k + row, k + 1, k + row + 1])
      }
    }
    guard let terrain = d.makeBuffer(bytes: indices, length: indices.count * 4) else { return nil }
    self.terrain = terrain
  }

  @MainActor func draw(_ surface: CAMetalLayer, _ page: FlyMap.Page, _ frame: Int) -> Bool {
    guard let bind = body.bind, let drawable = surface.nextDrawable() else { return false }
    let color = drawable.texture
    let w = color.width
    let h = color.height
    if z?.width != w || z?.height != h {
      let td = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
      td.storageMode = .private
      td.usage = .renderTarget
      z = queue.device.makeTexture(descriptor: td)
    }
    guard let z, let cb = queue.makeCommandBuffer() else { return false }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = color
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = z
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    pass.depthAttachment.storeAction = .dontCare
    let t = Float(frame)
    let pose = FlightPose(bind, body.joints, page, t)
    var lens = FlightLens(
      pose, page, t, Float(w) / Float(h), body.joints.count == 56 || body.joints.count == 36)
    // Only the departure, destination and immutable chart determine the
    // terrain, coast and buildings. Never rebuild them as the lens moves.
    if mappedRoute != lens.route {
      guard let layout = cb.makeComputeCommandEncoder() else { return false }
      layout.setComputePipelineState(parcels)
      layout.setBytes(&lens, length: MemoryLayout<FlightLens>.stride, index: 0)
      layout.setBuffer(lots, offset: 0, index: 1)
      layout.setTexture(chart, index: 0)
      layout.dispatchThreads(
        MTLSize(width: Self.plots, height: 1, depth: 1),
        threadsPerThreadgroup: MTLSize(width: parcels.threadExecutionWidth, height: 1, depth: 1))
      layout.setComputePipelineState(relief)
      layout.setTexture(heights, index: 1)
      layout.dispatchThreads(
        MTLSize(width: heights.width, height: heights.height, depth: 1),
        threadsPerThreadgroup: MTLSize(width: relief.threadExecutionWidth, height: 4, depth: 1))
      layout.endEncoding()
    }
    guard let e = cb.makeRenderCommandEncoder(descriptor: pass) else { return false }
    e.setVertexBytes(&lens, length: MemoryLayout<FlightLens>.stride, index: 0)
    e.setFragmentBytes(&lens, length: MemoryLayout<FlightLens>.stride, index: 0)
    e.setVertexTexture(chart, index: 0)
    e.setFragmentTexture(chart, index: 0)
    e.setFragmentTexture(weather, index: 2)
    e.setDepthStencilState(depth)
    e.setRenderPipelineState(sky)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3 + 96 * 96 * 6)
    e.setFragmentBuffer(lots, offset: 0, index: 1)
    e.setRenderPipelineState(land)
    e.setVertexTexture(heights, index: 1)
    e.drawIndexedPrimitives(
      type: .triangle, indexCount: terrain.length / 4, indexType: .uint32, indexBuffer: terrain,
      indexBufferOffset: 0)
    e.setRenderPipelineState(village)
    e.setVertexBuffer(lots, offset: 0, index: 1)
    // Two seven-face roof and gable sets plus the five sides of a chimney.
    e.drawPrimitives(
      type: .triangle, vertexStart: 0, vertexCount: 19 * 6, instanceCount: Self.plots)
    e.setRenderPipelineState(grove)
    e.drawPrimitives(
      type: .triangle, vertexStart: 0, vertexCount: 7 * 4 * 6, instanceCount: Self.plots * 2)
    if pose.center.y < 5 {
      e.setRenderPipelineState(spray)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 8 * 5 * 6, instanceCount: 148)
    }
    e.setDepthStencilState(soft)
    e.setRenderPipelineState(vapor)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 112)
    e.setDepthStencilState(depth)
    e.setRenderPipelineState(skin)
    pose.bones.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 4) }
    for (mesh, model) in [(body, pose.mount), (trainer, pose.rider)] {
      var m = model
      e.setVertexBytes(&m, length: 64, index: 3)
      for c in mesh.parts {
        var mode: UInt32 = c.skin != nil ? 0 : c.poses == 19 ? 1 : 2
        let a = 6 + (0.144 * t).truncatingRemainder(dividingBy: 12)
        let first = mode == 1 ? Int(a) : 0
        let next = mode == 1 ? (first == 17 ? 6 : first + 1) : 0
        e.setVertexBuffer(mesh.buffer, offset: c.vertex + first * c.stride, index: 1)
        e.setVertexBuffer(mesh.buffer, offset: c.skin ?? c.vertex, index: 2)
        e.setVertexBuffer(mesh.buffer, offset: c.vertex + next * c.stride, index: 5)
        e.setVertexBytes(&mode, length: 4, index: 6)
        e.setFragmentTexture(mesh.maps[c.tex], index: 1)
        e.drawIndexedPrimitives(
          type: .triangle, indexCount: c.count, indexType: .uint32,
          indexBuffer: mesh.buffer, indexBufferOffset: c.start)
      }
    }
    e.setRenderPipelineState(cloth)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 10 * 24 * 6)
    e.endEncoding()
    cb.present(drawable)
    #if targetEnvironment(macCatalyst) && !EMERALD_PACKAGE
      MacScreen.submitted(drawable, on: cb)
    #endif
    cb.commit()
    mappedRoute = lens.route
    return true
  }
}

@MainActor final class FlightWindow: UIView {
  override class var layerClass: AnyClass { CAMetalLayer.self }
  private var surface: CAMetalLayer { layer as! CAMetalLayer }
  private var crew: FlyMap.Crew?
  private var stage: FlightStage?
  private var ticket = 0

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isHidden = true
    surface.pixelFormat = .bgra8Unorm_srgb
    surface.framebufferOnly = true
  }
  required init?(coder: NSCoder) { fatalError() }

  func clear() {
    ticket &+= 1
    isHidden = true
    stage = nil
    crew = nil
  }

  func update(_ model: FlyMap, _ page: FlyMap.Page, size: CGSize) {
    guard let pair = model.crew, [305, 309, 310, 406].contains(pair.species),
      !UIAccessibility.isReduceMotionEnabled
    else {
      clear()
      return
    }
    if crew != pair {
      clear()
      crew = pair
      let request = ticket
      let root = content
      let grid = model.sections
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let loaded = FlightStage(root: root, crew: pair, grid: grid)
        DispatchQueue.main.async {
          guard let self, self.ticket == request else { return }
          self.stage = loaded
          self.surface.device = loaded?.queue.device
        }
      }
    }
    guard page.phase != FlyLand || page.age < 37 else {
      isHidden = true
      return
    }
    guard let stage, [FlyLift, FlyCross, FlyLand].contains(page.phase),
      size.width > 1, size.height > 1
    else {
      isHidden = true
      return
    }
    if bounds.size != size { bounds.size = size }
    let scale = min(max(1, traitCollection.displayScale), 1920 / max(size.width, size.height))
    let pixels = CGSize(width: round(size.width * scale), height: round(size.height * scale))
    if surface.drawableSize != pixels { surface.drawableSize = pixels }
    if stage.draw(surface, page, model.flightFrame) { isHidden = false }
    #if targetEnvironment(macCatalyst) && !EMERALD_PACKAGE
      if MacTuning.interactive {
        let tick = model.flightFrame
        MacTuning.secondary = { [weak self] in
          guard let self, !self.isHidden else { return }
          _ = self.stage?.draw(self.surface, page, tick)
        }
      }
    #endif
  }
}
