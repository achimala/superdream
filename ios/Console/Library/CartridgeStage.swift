import PlatformKit
import SceneKit
import UIKit

extension UIColor {
  fileprivate convenience init(hex: Int, alpha: CGFloat = 1) {
    self.init(
      red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
      blue: CGFloat(hex & 255) / 255, alpha: alpha)
  }
}

extension SCNNode {
  @discardableResult
  fileprivate func part(_ geo: SCNGeometry?, _ m: SCNMaterial?, _ x: Float, _ y: Float, _ z: Float)
    -> SCNNode
  {
    let node = SCNNode(geometry: geo)
    if let m { geo?.materials = [m] }
    node.position = SCNVector3(x, y, z)
    addChildNode(node)
    return node
  }
  @discardableResult
  fileprivate func box(
    _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float, _ w: CGFloat, _ h: CGFloat, _ d: CGFloat,
    _ r: CGFloat = 0
  ) -> SCNNode {
    let geo = SCNBox(width: w, height: h, length: d, chamferRadius: r)
    if r > 0 { geo.chamferSegmentCount = 6 }
    return part(geo, m, x, y, z)
  }
  @discardableResult
  fileprivate func disc(
    _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float, _ r: CGFloat, _ h: CGFloat,
    _ segments: Int = 80
  ) -> SCNNode {
    let geo = SCNCylinder(radius: r, height: h)
    geo.radialSegmentCount = segments
    return part(geo, m, x, y, z)
  }
  @discardableResult
  fileprivate func ring(_ m: SCNMaterial, _ y: Float, _ r: CGFloat, _ thickness: CGFloat) -> SCNNode
  {
    let g = SCNTorus(ringRadius: r, pipeRadius: thickness)
    g.ringSegmentCount = 96
    g.pipeSegmentCount = 8
    return part(g, m, 0, y, 0)
  }
}

private func material(_ hex: Int, shine: CGFloat = 0.35, alpha: CGFloat = 1, luminous: Bool = false)
  -> SCNMaterial
{
  let m = SCNMaterial()
  m.diffuse.contents = UIColor(hex: hex)
  if luminous {
    m.lightingModel = .constant
  } else {
    m.lightingModel = .blinn
    m.shininess = shine
    m.specular.contents = UIColor(white: 1, alpha: 1)
    m.specular.intensity = 0.48
    m.locksAmbientWithDiffuse = true
  }
  if alpha < 1 {
    m.transparency = alpha
    m.writesToDepthBuffer = false
  }
  return m
}

private func texture(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> UIImage {
  let fmt = UIGraphicsImageRendererFormat()
  fmt.scale = 1
  return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: fmt).image {
    draw($0.cgContext)
  }
}

private func gradient(_ c: CGContext, _ colors: [Int], _ end: CGPoint) {
  let stops = colors.map { UIColor(hex: $0).cgColor }
  let g = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops as CFArray, locations: nil)!
  c.drawLinearGradient(g, start: .zero, end: end, options: [.drawsAfterEndLocation])
}

/// A decorative circuit texture sits below the translucent cover. The baked blur
/// keeps the moving light independent of the circuit details.
private func boardArt() -> UIImage {
  let image = texture(768, 768) { c in
    gradient(c, [0x9970df, 0x382661, 0x6743ab], CGPoint(x: 630, y: 720))
    c.setLineWidth(2.4)
    for i in 0..<86 {
      let x = CGFloat((i * 331) % 792 - 30)
      let y = CGFloat((i * 47) % 768)
      let d: CGFloat = i % 2 == 0 ? 1 : -1
      c.setStrokeColor(UIColor(hex: 0xcfb3ff, alpha: 0.62).cgColor)
      c.beginPath()
      c.move(to: CGPoint(x: x, y: y))
      c.addLine(to: CGPoint(x: x + 42 * d, y: y))
      c.addLine(to: CGPoint(x: x + 84 * d, y: y + 42))
      c.addLine(to: CGPoint(x: x + 204 * d, y: y + 42))
      c.strokePath()
      c.setFillColor(UIColor(hex: 0xf4dbc5, alpha: 0.8).cgColor)
      c.fillEllipse(in: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
    }
    for (x, y, size) in [
      (50, 195, 72), (55, 435, 85), (114, 516, 35), (633, 388, 62), (580, 680, 47), (38, 641, 45),
      (198, 36, 48),
    ] {
      c.setFillColor(UIColor(hex: 0x21154b).cgColor)
      c.fill(CGRect(x: x, y: y, width: size, height: size))
      c.setFillColor(UIColor(hex: 0xdec4fa).cgColor)
      for k in stride(from: 5, to: size - 3, by: 8) {
        for side in [y - 6, y + size - 5] {
          c.fill(CGRect(x: x + k, y: side, width: 4, height: 11))
        }
      }
    }
    for i in 0..<12 {
      c.setFillColor(UIColor(hex: 0x281d4d).cgColor)
      c.fill(CGRect(x: 643, y: 128 + i * 17, width: 64, height: 9))
    }
    c.setFillColor(UIColor(hex: 0x150d34).cgColor)
    c.fillEllipse(in: CGRect(x: 120, y: 21, width: 528, height: 528))
  }
  guard let source = CIImage(image: image) else { return image }
  let blur = source.clampedToExtent().applyingGaussianBlur(sigma: 3).cropped(to: source.extent)
  guard
    let cg = CIContext(options: [.cacheIntermediates: false]).createCGImage(
      blur, from: source.extent)
  else { return image }
  return UIImage(cgImage: cg)
}

private func cartridgeLabel(_ item: Cartridge, accent: UIColor) -> UIImage {
  texture(640, 304) { c in
    let isField = item.recognized
    gradient(
      c, isField ? [0x0a795f, 0x8ce1bc, 0xf9df85] : [0x192449, 0x686ad2, 0xebafd3],
      CGPoint(x: 65, y: 240))
    c.setFillColor(UIColor(hex: 0xfff4bd).cgColor)
    c.fillEllipse(in: CGRect(x: 440, y: 33, width: 114, height: 114))
    for i in 0..<4 {
      let fills =
        isField
        ? [0x489480, 0x23756e, 0x155251, 0x0b3137] : [0x9969aa, 0x5456a1, 0x3d3a81, 0x1a1940]
      c.setFillColor(UIColor(hex: fills[i]).cgColor)
      c.beginPath()
      c.move(to: CGPoint(x: 0, y: 304))
      for x in stride(from: 0, through: 640, by: 2) {
        let hill =
          Double(i * 32 + 113) + sin(Double(x) * 0.018 + Double(i) * 2) * 27 + cos(
            Double(x) * 0.035) * 7
        c.addLine(to: CGPoint(x: Double(x), y: hill))
        if i == 3 && x % 12 == 0 {
          c.addLine(to: CGPoint(x: Double(x) + 4, y: hill - Double((x * 31) % 29 + 10)))
          c.addLine(to: CGPoint(x: Double(x) + 8, y: hill))
        }
      }
      c.addLine(to: CGPoint(x: 640, y: 304))
      c.closePath()
      c.fillPath()
    }
    let title = item.coverTitle
    let f = UIFont.systemFont(ofSize: 92, weight: .black)
    let font = UIFont(
      descriptor: f.fontDescriptor.withSymbolicTraits(.traitItalic) ?? f.fontDescriptor, size: 92)
    let p = NSMutableParagraphStyle()
    p.lineBreakMode = .byTruncatingTail
    let shadow = NSShadow()
    shadow.shadowOffset = CGSize(width: 0, height: 3)
    shadow.shadowBlurRadius = 14
    shadow.shadowColor = UIColor(hex: 0x072b36)
    (title as NSString).draw(
      in: CGRect(x: 31, y: 107, width: 582, height: 124),
      withAttributes: [
        .font: font, .foregroundColor: UIColor(hex: 0xfff8d2), .shadow: shadow, .paragraphStyle: p,
      ])
    (item.console as NSString).draw(
      at: CGPoint(x: 38, y: 245),
      withAttributes: [
        .font: UIFont.monospacedSystemFont(ofSize: 26, weight: .semibold), .kern: 6,
        .foregroundColor: UIColor.white,
      ])
    c.setFillColor(accent.cgColor)
    for j in 0..<3 { c.fillEllipse(in: CGRect(x: 547 + 20 * j, y: 255, width: 12, height: 12)) }
  }
}

/// One orthographic scene per visible shelf. Browsing never starts an emulator.
final class CartridgeStage: UIControl {
  private let renderer = SCNView(frame: .zero, options: nil)
  private let scene = SCNScene()
  private let camera = SCNCamera()
  private let cartridge = SCNNode(), beam = SCNNode(), town = SCNNode(), generic = SCNNode()
  private let plastic = material(0x138668, alpha: 0.84), label = material(0xffffff, luminous: true)
  private let pool = SCNLight()
  private let caption = UILabel()
  private let signal = material(0x82ffdc, luminous: true)
  private var lastSlot: String?
  override init(frame: CGRect) {
    super.init(frame: frame)
    renderer.backgroundColor = .clear
    renderer.isUserInteractionEnabled = false
    renderer.antialiasingMode = .multisampling4X
    renderer.preferredFramesPerSecond = 30
    renderer.scene = scene
    addSubview(renderer)
    let root = scene.rootNode
    let eye = root.part(nil, nil, 1, 10.8, 14.8)
    camera.usesOrthographicProjection = true
    camera.projectionDirection = .vertical
    eye.camera = camera
    eye.look(at: SCNVector3(0, 1.65, 0))
    renderer.pointOfView = eye
    func light(
      _ type: SCNLight.LightType, _ color: Int, _ power: CGFloat, _ x: Float, _ y: Float, _ z: Float
    ) -> SCNNode {
      let o = root.part(nil, nil, x, y, z)
      let l = SCNLight()
      l.type = type
      l.intensity = power
      l.color = UIColor(hex: color)
      o.light = l
      o.look(at: SCNVector3(0, 0, 0))
      return o
    }
    _ = light(.ambient, 0xede5ff, 430, 0, 5, 0)
    _ = light(.directional, 0xffead7, 725, -5, 9, 4)
    _ = light(.directional, 0xd9baff, 530, 4, 4, -8)
    let poolNode = root.part(nil, nil, 0, 2.1, -0.53)
    poolNode.light = pool
    pool.type = .omni
    pool.color = UIColor(hex: 0x64ffde)
    pool.attenuationStartDistance = 0.18
    pool.attenuationEndDistance = 3.6
    buildMachine()
    buildCartridge()
    buildProjection()
    addSubview(caption)
    caption.textAlignment = .center
    caption.textColor = UIColor(hex: 0xa6ffea)
    caption.font = .systemFont(ofSize: 16, weight: .semibold)
    caption.lineBreakMode = .byTruncatingTail
    caption.isUserInteractionEnabled = false
    isAccessibilityElement = true
    accessibilityTraits = .button
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    renderer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(1, bounds.height - 32))
    camera.orthographicScale = max(
      2.95, 3.08 * Double(renderer.bounds.height / max(1, renderer.bounds.width)))
    caption.frame = CGRect(x: 12, y: renderer.frame.maxY, width: bounds.width - 24, height: 30)
  }

  private func buildMachine() {
    let root = scene.rootNode
    let tint = material(0x9461ed, shine: 0.36, alpha: 0.41)
    let berry = material(0x7144be)
    let dark = material(0x231637)
    let black = material(0x0d0b18)
    let silver = material(0xaca6bd, shine: 0.65)
    let gloss = material(0xb89eff, shine: 0.48, alpha: 0.56)
    let board = material(0xffffff)
    board.diffuse.contents = boardArt()
    let shadow = material(0xffffff, luminous: true)
    shadow.diffuse.contents = texture(512, 512) { c in
      c.setShadow(offset: .zero, blur: 35, color: UIColor.black.cgColor)
      c.setFillColor(UIColor.black.cgColor)
      c.fill(CGRect(x: 60, y: 60, width: 392, height: 392))
    }
    shadow.writesToDepthBuffer = false
    root.part(SCNPlane(width: 6.9, height: 6.6), shadow, 0, 0, 0.1).eulerAngles.x = -.pi / 2
    root.box(black, 0, 0.18, 0, 5.42, 0.32, 5.18, 0.16)
    root.box(berry, 0, 0.43, 0, 5.55, 0.42, 5.33, 0.19)
    root.box(dark, 0, 0.61, 0, 5.49, 0.09, 5.26, 0.04)
    root.box(gloss, 0, 0.68, 0, 5.53, 0.115, 5.28, 0.051)
    root.box(board, 0, 0.76, 0, 5.25, 0.06, 5.02, 0.023)
    let cover = root.box(tint, 0, 0.85, 0, 5.56, 0.39, 5.35, 0.19)
    cover.renderingOrder = 2
    tint.shaderModifiers = [
      .fragment: """
      #pragma body
      float2 uv = _surface.diffuseTexcoord;
      float2 border = abs(uv-0.5);
      float rim = pow(1.0-abs(dot(_surface.normal,_surface.view)),2.0);
      float grain = fract(sin(dot(uv,float2(1278.0,901.0)))*43271.13)-0.5;
      float glint = pow(max(0.0,1.0-abs(uv.x+uv.y*0.57-0.89)),9.0);
      _output.color.rgb += float3(0.14,0.1,0.21)*(rim+glint)+grain*0.066;
      """
    ]
    for x: Float in [-2.48, 2.48] {
      for z: Float in [-2.39, 2.39] {
        root.disc(dark, x, 0.958, z, 0.166, 0.16, 24)
        root.disc(silver, x, 1.05, z, 0.098, 0.025, 24)
        root.box(black, x, 1.064, z, 0.12, 0.004, 0.023).eulerAngles.y = x
      }
    }
    let plate = root.part(nil, nil, 0, 1.04, -0.62)
    plate.disc(dark, 0, 0.02, 0, 1.83, 0.13)
    plate.disc(silver, 0, 0.097, 0, 1.77, 0.042)
    plate.disc(black, 0, 0.144, 0, 1.73, 0.06)
    plate.ring(signal, 0.184, 1.535, 0.016)
    for i in 0..<56 {
      let a = Float(i) * 2 * Float.pi / 56
      plate.box(
        silver, 1.61 * sin(a), 0.18, 1.61 * cos(a), 0.014, 0.007, i % 4 == 0 ? 0.093 : 0.041
      ).eulerAngles.y = a
    }
    root.box(dark, 0, 1.085, 1.71, 3.12, 0.11, 0.913, 0.052)
    root.box(silver, 0, 1.163, 1.71, 2.99, 0.06, 0.79, 0.029)
    root.box(black, 0, 1.208, 1.71, 2.89, 0.04, 0.69, 0.018)
    for i in 0..<30 {
      root.box(material(0xdcaa66), Float(i) * 0.07 - 1.01, 1.234, 1.49, 0.038, 0.006, 0.09)
    }
    for i in 0..<7 {
      for j in 0..<4 {
        root.disc(black, -2.34 + Float(j) * 0.13, 1.05, 1.34 + Float(i) * 0.116, 0.039, 0.012, 12)
      }
    }
    root.disc(dark, 2.046, 1.054, 1.71, 0.365, 0.044)
    root.disc(material(0xff672d), 2.046, 1.124, 1.71, 0.286, 0.13)
    root.disc(material(0xfff4ee, luminous: true), 2.046, 1.191, 1.71, 0.126, 0.01, 3).eulerAngles
      .y = -.pi / 2
    for i in 0..<3 {
      root.disc(i == 0 ? signal : dark, 2.12, 1.051, -1.93 + Float(i) * 0.19, 0.056, 0.02, 24)
    }
  }
  private func buildCartridge() {
    scene.rootNode.addChildNode(cartridge)
    cartridge.box(plastic, 0, 0, 0, 2.56, 1.66, 0.468, 0.097)
    cartridge.box(plastic, 0, 0.792, 0, 2.672, 0.232, 0.51, 0.068)
    cartridge.box(material(0x16152c), 0, 0, 0, 2.37, 1.46, 0.08, 0.025)
    cartridge.part(SCNPlane(width: 2.114, height: 1.028), label, 0, 0.031, 0.246)
    for x: Float in [-1.163, 1.163] {
      for i in 0..<8 {
        cartridge.box(plastic, x, 0.445 - Float(i) * 0.114, 0.23, 0.106, 0.039, 0.047, 0.016)
      }
    }
    cartridge.position = SCNVector3(0, 1.472, 1.71)
  }
  private func buildProjection() {
    beam.position = SCNVector3(0, 1.58, -0.62)
    scene.rootNode.addChildNode(beam)
    let light = material(0x65fff2, luminous: true)
    light.shaderModifiers = [
      .fragment: """
      #pragma body
      float3 n = normalize(_surface.normal);
      float key=max(0.0,dot(n,normalize(float3(-0.35,0.86,0.36))));
      float edge=pow(1.0-abs(dot(n,_surface.view)),1.7);
      float stripe=smoothstep(0.6,1.0,sin(_surface.position.y*164.0));
      _output.color.rgb *= 0.18+0.57*key+0.47*edge+0.15*stripe;
      """
    ]
    town.disc(light, 0, 0, 0, 1.36, 0.08)
    town.box(light, 0, 0.44, -0.15, 1.14, 0.79, 0.84, 0.028)
    for side: Float in [-1, 1] {
      town.box(light, 0.333 * side, 1, -0.15, 0.86, 0.085, 1.09, 0.014).eulerAngles.z = -side * 0.61
      town.box(light, 0.368 * side, 0.48, 0.28, 0.22, 0.25, 0.063)
      for i in 0..<6 {
        town.box(light, side * (0.28 + Float(i) * 0.14), 0.19, 0.77, 0.066, 0.27, 0.064)
      }
      town.box(light, side * 0.65, 0.2, 0.77, 0.84, 0.055, 0.039)
    }
    town.box(light, 0.29, 1.12, -0.24, 0.174, 0.56, 0.19)
    town.box(light, 0, 0.31, 0.298, 0.26, 0.52, 0.09)
    for i in 0..<5 { town.box(light, 0, 0.063, 0.45 + Float(i) * 0.195, 0.27, 0.035, 0.13) }
    for i in 0..<14 {
      let a = Float(i - 7) * 0.327
      let x = 1.088 * sin(a)
      let z = -1.088 * cos(a)
      let size = 0.76 + Float((i * 29) % 13) * 0.06
      town.disc(light, x, 0.189, z, 0.044, 0.285, 8)
      for j in 0..<3 {
        let cone = SCNCone(
          topRadius: 0, bottomRadius: 0.238 - 0.043 * CGFloat(j), height: CGFloat(size) * 0.65)
        cone.radialSegmentCount = 10
        town.part(cone, light, x, 0.17 + size * (0.286 + Float(j) * 0.233), z)
      }
    }
    generic.box(light, 0, 0.74, 0, 1.61, 1.78, 0.316, 0.14)
    generic.box(material(0x07333d, luminous: true), 0, 1.016, 0.17, 1.246, 0.774, 0.05, 0.016)
    generic.box(light, -0.422, 0.31, 0.23, 0.36, 0.106, 0.06, 0.02)
    generic.box(light, -0.422, 0.31, 0.23, 0.106, 0.36, 0.06, 0.02)
    for i in 0..<2 {
      generic.disc(light, 0.32 + Float(i) * 0.21, 0.27 + Float(i) * 0.128, 0.235, 0.086, 0.071, 24)
        .eulerAngles.x = .pi / 2
    }
    for i in 0..<4 {
      generic.box(light, -0.36 + Float(i) * 0.24, 1, 0.2, 0.168, 0.137, 0.04).eulerAngles.z =
        .pi / 4
    }
    beam.addChildNode(town)
    beam.addChildNode(generic)
    let vapor = material(0x64ffe4, alpha: 0.14, luminous: true)
    vapor.blendMode = .add
    let cylinder = SCNTube(innerRadius: 1.4, outerRadius: 1.434, height: 0.33)
    beam.part(cylinder, vapor, 0, -0.157, 0)
    beam.ring(signal, -0.29, 1.427, 0.018)
    for i in 0..<56 {
      let a = Float(i) * 2.399
      beam.box(signal, sin(a) * 1.434, Float(i % 13) * 0.134, cos(a) * 1.434, 0.012, 0.021, 0.012)
    }
  }
  func show(_ item: Cartridge?, animated: Bool) {
    cartridge.isHidden = item == nil
    beam.isHidden = item == nil
    caption.text = item.map { "▶   " + $0.title } ?? I18n.ui("Import from Files")
    accessibilityLabel = item.map { I18n.ui("Play") + " " + $0.title } ?? I18n.ui("Import a game")
    pool.intensity = item == nil ? 0 : 235
    guard let item, lastSlot != item.slot else { return }
    lastSlot = item.slot
    let enhanced = item.label != nil
    town.isHidden = !enhanced
    generic.isHidden = enhanced
    let color =
      enhanced
      ? UIColor(hex: 0x00c68a)
      : UIColor(
        hue: CGFloat(UInt8(item.digest.prefix(2), radix: 16) ?? 154) / 256, saturation: 0.72,
        brightness: 0.95,
        alpha: 1)
    plastic.diffuse.contents = color
    label.diffuse.contents = cartridgeLabel(item, accent: color)
    cartridge.removeAllActions()
    beam.removeAllActions()
    cartridge.position = SCNVector3(0, 1.472, 1.71)
    beam.scale = SCNVector3(1, 1, 1)
    if !UIAccessibility.isReduceMotionEnabled {
      if animated {
        cartridge.position.y += 0.65
        let insert = SCNAction.moveBy(x: 0, y: -0.65, z: 0, duration: 0.19)
        insert.timingMode = .easeInEaseOut
        cartridge.runAction(insert)
        beam.scale = SCNVector3(0.001, 0.001, 0.001)
        let rise = SCNAction.scale(to: 1, duration: 0.26)
        rise.timingMode = .easeOut
        beam.runAction(.sequence([.wait(duration: 0.14), rise]))
      }
      let left = SCNAction.rotateBy(x: 0, y: 0.33, z: 0, duration: 4.8)
      let right = left.reversed()
      left.timingMode = .easeInEaseOut
      right.timingMode = .easeInEaseOut
      beam.eulerAngles.y = -0.165
      beam.runAction(.repeatForever(.sequence([left, right])))
    }
  }
}
