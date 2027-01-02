import CoreGraphics
import Foundation
import UIKit

/// Declarative screen overlay descriptor. Built-in presets are pure parameter
/// sets so contributors can add new retro looks in one entry; players can also
/// import transparent PNG overlays stored locally in Application Support.
public struct RetroOverlay: Codable, Equatable, Identifiable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case none
    case lcd
    case crt
    case dmg
    case custom
  }

  public struct Look: Codable, Equatable, Sendable {
    public var scanlineAlpha: Double
    public var gridAlpha: Double
    public var subpixelAlpha: Double
    public var vignetteAlpha: Double
    public var bezelShadow: Double
    public var tintRed: Double
    public var tintGreen: Double
    public var tintBlue: Double
    public var tintAlpha: Double
    public var monochromeDMG: Bool
    public var scanlinePitch: Double

    public init(
      scanlineAlpha: Double = 0,
      gridAlpha: Double = 0,
      subpixelAlpha: Double = 0,
      vignetteAlpha: Double = 0,
      bezelShadow: Double = 0,
      tintRed: Double = 0,
      tintGreen: Double = 0,
      tintBlue: Double = 0,
      tintAlpha: Double = 0,
      monochromeDMG: Bool = false,
      scanlinePitch: Double = 3
    ) {
      self.scanlineAlpha = scanlineAlpha
      self.gridAlpha = gridAlpha
      self.subpixelAlpha = subpixelAlpha
      self.vignetteAlpha = vignetteAlpha
      self.bezelShadow = bezelShadow
      self.tintRed = tintRed
      self.tintGreen = tintGreen
      self.tintBlue = tintBlue
      self.tintAlpha = tintAlpha
      self.monochromeDMG = monochromeDMG
      self.scanlinePitch = scanlinePitch
    }
  }

  public let id: String
  public let name: String
  public let kind: Kind
  public let look: Look
  public let imageName: String?

  public var isCustom: Bool { kind == .custom }

  public init(
    id: String, name: String, kind: Kind, look: Look = Look(),
    imageName: String? = nil
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.look = look
    self.imageName = imageName
  }

  public static let clean = RetroOverlay(
    id: "none",
    name: "Original",
    kind: .none
  )

  public static let builtIn: [RetroOverlay] = [
    .clean,
    RetroOverlay(
      id: "lcd",
      name: "LCD",
      kind: .lcd,
      look: Look(
        gridAlpha: 0.34,
        subpixelAlpha: 0.12,
        bezelShadow: 0.24,
        tintRed: 0.96, tintGreen: 0.98, tintBlue: 1.0, tintAlpha: 0.03
      )
    ),
    RetroOverlay(
      id: "crt",
      name: "CRT",
      kind: .crt,
      look: Look(
        scanlineAlpha: 0.42,
        subpixelAlpha: 0.10,
        vignetteAlpha: 0.36,
        bezelShadow: 0.16,
        tintRed: 1.0, tintGreen: 0.94, tintBlue: 0.86, tintAlpha: 0.05,
        scanlinePitch: 3.0
      )
    ),
    RetroOverlay(
      id: "dmg",
      name: "Game Boy",
      kind: .dmg,
      look: Look(
        gridAlpha: 0.40,
        vignetteAlpha: 0.14,
        bezelShadow: 0.34,
        tintRed: 0.54, tintGreen: 0.68, tintBlue: 0.08, tintAlpha: 0.30,
        monochromeDMG: true
      )
    ),
  ]

  /// Map a classic RGBA8888 framebuffer toward the classic 4-shade olive DMG
  /// palette while preserving intensity blending for the slider.
  public static func applyDMGPalette(to pixels: Data, intensity: Double) -> Data {
    let blend = max(0, min(1, intensity))
    guard blend > 0.01, pixels.count >= 4 else { return pixels }
    // Classic 4-tone Game Boy DMG olive ramps (darkest to lightest).
    let palette: [(Double, Double, Double)] = [
      (15, 56, 15),
      (48, 98, 48),
      (139, 172, 15),
      (155, 188, 15),
    ]
    var out = pixels
    out.withUnsafeMutableBytes { raw in
      let bytes = raw.bindMemory(to: UInt8.self)
      var i = 0
      while i + 3 < bytes.count {
        let r = Double(bytes[i])
        let g = Double(bytes[i + 1])
        let b = Double(bytes[i + 2])
        let lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        let idx = min(3, max(0, Int((lum * 3.99).rounded(.down))))
        let tone = palette[idx]
        bytes[i] = UInt8(max(0, min(255, (r + (tone.0 - r) * blend).rounded())))
        bytes[i + 1] = UInt8(max(0, min(255, (g + (tone.1 - g) * blend).rounded())))
        bytes[i + 2] = UInt8(max(0, min(255, (b + (tone.2 - b) * blend).rounded())))
        i += 4
      }
    }
    return out
  }
}

/// One RGBA frame from the core, before any overlay.
public struct GameFrame {
  public let pixels: Data
  public let width, height: Int

  public init?(_ pixels: Data, width: Int, height: Int) {
    guard width > 0, height > 0, pixels.count >= width * height * 4 else { return nil }
    (self.pixels, self.width, self.height) = (pixels, width, height)
  }

  public var image: UIImage? {
    guard let provider = CGDataProvider(data: pixels as CFData),
      let frame = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { return nil }
    return UIImage(cgImage: frame)
  }

  /// The middle of the picture, close enough to tell one pixel from the next.
  func detail(_ columns: Int, _ rows: Int) -> GameFrame? {
    let w = min(columns, width), h = min(rows, height)
    let x = (width - w) / 2, y = (height - h) / 2
    var part = Data(capacity: w * h * 4)
    for row in y..<(y + h) {
      let start = pixels.startIndex + (row * width + x) * 4
      part.append(pixels[start..<(start + w * 4)])
    }
    return GameFrame(part, width: w, height: h)
  }
}

/// Manages optional user-imported PNG overlays stored in Application Support.
/// Overlays are pure image data—never executable code.
public struct RetroOverlayStore: Sendable {
  private static let maxPNGBytes = 16 * 1024 * 1024
  private static let pngHeader: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

  public enum Failure: LocalizedError {
    case invalidPNG
    case tooLarge
    case unsafe

    public var errorDescription: String? {
      switch self {
      case .invalidPNG: "Choose a PNG image."
      case .tooLarge: "Choose an image of 16 MB or less."
      case .unsafe: "The overlays folder isn’t a local folder."
      }
    }
  }

  private let folder: URL

  public init(directory: URL) {
    folder = directory.appendingPathComponent("Overlays", isDirectory: true)
  }

  private var manifestURL: URL { folder.appendingPathComponent("overlays.json") }

  public func imageURL(for overlay: RetroOverlay) -> URL? {
    guard overlay.isCustom, let name = overlay.imageName, !name.contains("/") else { return nil }
    let url = folder.appendingPathComponent(name)
    guard isRegularFile(url) else { return nil }
    return url
  }

  public func listCustom() -> [RetroOverlay] {
    guard isRegularFile(manifestURL), let data = try? Data(contentsOf: manifestURL),
      let items = try? JSONDecoder().decode([RetroOverlay].self, from: data)
    else { return [] }
    return items.filter { $0.isCustom && imageURL(for: $0) != nil }
  }

  @discardableResult
  public func importPNG(from source: URL) throws -> RetroOverlay {
    let scoped = source.startAccessingSecurityScopedResource()
    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
    let values = try source.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard values.isRegularFile == true else { throw Failure.invalidPNG }
    guard let bytesCount = values.fileSize, bytesCount > 8, bytesCount <= Self.maxPNGBytes else {
      throw Failure.tooLarge
    }
    let data = try Data(contentsOf: source)
    guard data.count <= Self.maxPNGBytes, Array(data.prefix(8)) == Self.pngHeader,
      UIImage(data: data) != nil
    else { throw Failure.invalidPNG }
    try ensureFolder()
    let id = "custom-" + UUID().uuidString.lowercased()
    let filename = id + ".png"
    let destination = folder.appendingPathComponent(filename)
    try data.write(to: destination, options: .atomic)
    let rawTitle = source.deletingPathExtension().lastPathComponent
      .replacingOccurrences(of: "_", with: " ")
      .replacingOccurrences(of: "-", with: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let name = rawTitle.isEmpty ? "Overlay" : String(rawTitle.prefix(28))
    let item = RetroOverlay(
      id: id, name: name, kind: .custom, look: RetroOverlay.Look(),
      imageName: filename)
    var current = listCustom()
    current.append(item)
    try writeManifest(current)
    return item
  }

  public func remove(id: String) throws {
    var current = listCustom()
    guard let index = current.firstIndex(where: { $0.id == id }) else { return }
    let removed = current.remove(at: index)
    if let url = imageURL(for: removed) {
      try? FileManager.default.removeItem(at: url)
    }
    try writeManifest(current)
  }

  private func writeManifest(_ items: [RetroOverlay]) throws {
    try ensureFolder()
    let payload = try JSONEncoder().encode(items)
    try payload.write(to: manifestURL, options: .atomic)
  }

  private func ensureFolder() throws {
    let fm = FileManager.default
    if fm.fileExists(atPath: folder.path) {
      let info = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      guard info.isDirectory == true, info.isSymbolicLink != true else { throw Failure.unsafe }
    } else {
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    }
  }

  private func isRegularFile(_ url: URL) -> Bool {
    guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
      return false
    }
    return info.isRegularFile == true && info.isSymbolicLink != true
  }
}

/// Zero-overhead per-frame retro screen overlay composited by CoreAnimation.
/// Rebuilds cached layers only when the selected overlay, intensity, viewport
/// dimensions, or native cartridge resolution change.
public final class RetroOverlayView: UIView {
  public var overlay: RetroOverlay = .clean { didSet { if oldValue != overlay { invalidate() } } }
  public var intensity: CGFloat = 0.75 {
    didSet {
      let clamped = max(0, min(1, intensity))
      if clamped != intensity { intensity = clamped; return }
      if abs(oldValue - intensity) > 0.004 { invalidate() }
    }
  }
  /// Native game resolution (e.g. 240×160 for GBA, 160×144 for GB/GBC), or nil
  /// when overlaying a full-screen 3D scene.
  public var sourceSize: CGSize? { didSet { if oldValue != sourceSize { invalidate() } } }
  /// Set to true when the underlying framebuffer already applied DMG palette
  /// conversion so the wash stays subtle instead of doubling up.
  public var paletteApplied = false { didSet { if oldValue != paletteApplied { invalidate() } } }

  private let tintLayer = CALayer()
  private let patternLayer = CALayer()
  private let vignetteLayer = CAGradientLayer()
  private let bezelLayer = CALayer()
  private let customImageView = UIImageView()

  private struct Signature: Equatable {
    let overlay: RetroOverlay
    let intensityBucket: Int
    let width: Int
    let height: Int
    let sourceWidth: Int
    let sourceHeight: Int
    let scale: CGFloat
    let paletteApplied: Bool
  }
  private var rendered: Signature?

  public override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isOpaque = false
    backgroundColor = .clear
    clipsToBounds = true

    tintLayer.isHidden = true
    patternLayer.isHidden = true
    patternLayer.magnificationFilter = .nearest
    patternLayer.minificationFilter = .linear

    vignetteLayer.type = .radial
    vignetteLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
    vignetteLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
    vignetteLayer.isHidden = true

    bezelLayer.isHidden = true
    bezelLayer.masksToBounds = true

    customImageView.isHidden = true
    customImageView.contentMode = .scaleToFill
    customImageView.isUserInteractionEnabled = false

    layer.addSublayer(tintLayer)
    layer.addSublayer(patternLayer)
    layer.addSublayer(vignetteLayer)
    layer.addSublayer(bezelLayer)
    addSubview(customImageView)
  }

  public required init?(coder: NSCoder) { fatalError() }

  private func invalidate() {
    rendered = nil
    setNeedsLayout()
  }

  public override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 1, bounds.height > 1 else { return }
    let scale = max(1, traitCollection.displayScale)
    let sig = Signature(
      overlay: overlay,
      intensityBucket: Int((intensity * 100).rounded()),
      width: Int(bounds.width.rounded()),
      height: Int(bounds.height.rounded()),
      sourceWidth: Int((sourceSize?.width ?? 0).rounded()),
      sourceHeight: Int((sourceSize?.height ?? 0).rounded()),
      scale: scale,
      paletteApplied: paletteApplied
    )
    guard sig != rendered else { return }
    rendered = sig
    rebuild(scale: scale)
  }

  private func rebuild(scale: CGFloat) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    tintLayer.frame = bounds
    patternLayer.frame = bounds
    vignetteLayer.frame = bounds
    bezelLayer.frame = bounds
    customImageView.frame = bounds

    if overlay.kind == .none || intensity <= 0.01 {
      tintLayer.isHidden = true
      patternLayer.isHidden = true
      vignetteLayer.isHidden = true
      bezelLayer.isHidden = true
      customImageView.isHidden = true
      customImageView.image = nil
      return
    }

    if overlay.kind == .custom {
      tintLayer.isHidden = true
      patternLayer.isHidden = true
      vignetteLayer.isHidden = true
      bezelLayer.isHidden = true
      let store = RetroOverlayStore(directory: Library.directory)
      if let url = store.imageURL(for: overlay), let img = UIImage(contentsOfFile: url.path) {
        customImageView.image = img
        customImageView.alpha = intensity
        customImageView.isHidden = false
      } else {
        customImageView.image = nil
        customImageView.isHidden = true
      }
      return
    }

    customImageView.isHidden = true
    customImageView.image = nil
    let look = overlay.look
    let k = intensity

    // 1. Subtle screen color wash (reduced when classic framebuffer already mapped DMG palette).
    let washScale: CGFloat = (look.monochromeDMG && paletteApplied) ? 0.18 : 1.0
    let washAlpha = CGFloat(look.tintAlpha) * k * washScale
    if washAlpha > 0.004 {
      tintLayer.isHidden = false
      tintLayer.backgroundColor = UIColor(
        red: look.tintRed, green: look.tintGreen, blue: look.tintBlue, alpha: washAlpha
      ).cgColor
    } else {
      tintLayer.isHidden = true
    }

    // 2. Scanlines / LCD pixel matrix / RGB subpixel aperture pattern.
    if look.gridAlpha > 0 || look.scanlineAlpha > 0 || look.subpixelAlpha > 0 {
      patternLayer.isHidden = false
      patternLayer.contentsScale = scale
      patternLayer.contents = makePatternImage(look: look, intensity: k, scale: scale)
    } else {
      patternLayer.isHidden = true
      patternLayer.contents = nil
    }

    // 3. Soft radial tube vignette.
    let vig = CGFloat(look.vignetteAlpha) * k
    if vig > 0.01 {
      vignetteLayer.isHidden = false
      vignetteLayer.colors = [
        UIColor.clear.cgColor,
        UIColor.clear.cgColor,
        UIColor.black.withAlphaComponent(vig * 0.42).cgColor,
        UIColor.black.withAlphaComponent(vig).cgColor,
      ]
      vignetteLayer.locations = [0, 0.56, 0.84, 1.0]
    } else {
      vignetteLayer.isHidden = true
    }

    // 4. Recessed handheld LCD inner shadow frame.
    let bezel = CGFloat(look.bezelShadow) * k
    if bezel > 0.01 {
      bezelLayer.isHidden = false
      bezelLayer.contentsScale = scale
      bezelLayer.contents = makeBezelShadow(strength: bezel, scale: scale)
    } else {
      bezelLayer.isHidden = true
      bezelLayer.contents = nil
    }
  }

  private func makePatternImage(look: RetroOverlay.Look, intensity k: CGFloat, scale: CGFloat)
    -> CGImage?
  {
    let w = max(1, Int((bounds.width * scale).rounded()))
    let h = max(1, Int((bounds.height * scale).rounded()))
    // Cap backing raster size so even a full-bleed inner Duo display stays lightweight.
    let maxDim: CGFloat = 1440
    let factor = min(1, maxDim / CGFloat(max(w, h)))
    let rw = max(1, Int((CGFloat(w) * factor).rounded()))
    let rh = max(1, Int((CGFloat(h) * factor).rounded()))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.clear(CGRect(x: 0, y: 0, width: rw, height: rh))
    let fW = CGFloat(rw)
    let fH = CGFloat(rh)

    // Pixel-exact handheld LCD grid (or clean retro matrix when overlaying 3D).
    if look.gridAlpha > 0 {
      let cols: CGFloat
      let rows: CGFloat
      if let src = sourceSize, src.width > 0, src.height > 0 {
        cols = src.width
        rows = src.height
      } else {
        // Keep a tasteful, fine matrix over full-screen 3D scenes.
        let pitch = max(3.5, min(fW, fH) / 160.0)
        cols = max(80, (fW / pitch).rounded())
        rows = max(60, (fH / pitch).rounded())
      }
      let cellW = fW / cols
      let cellH = fH / rows
      let line = max(1.0, min(cellW, cellH) * 0.16)
      let gridAlpha = CGFloat(look.gridAlpha) * k
      let gridColor =
        look.monochromeDMG
        ? UIColor(red: 0.08, green: 0.16, blue: 0.05, alpha: gridAlpha).cgColor
        : UIColor(white: 0, alpha: gridAlpha).cgColor

      if look.subpixelAlpha > 0 && cellW >= 3.0 {
        let sub = CGFloat(look.subpixelAlpha) * k
        let third = cellW / 3.0
        let colors = [
          UIColor(red: 1, green: 0.15, blue: 0.15, alpha: sub).cgColor,
          UIColor(red: 0.15, green: 1, blue: 0.25, alpha: sub).cgColor,
          UIColor(red: 0.2, green: 0.45, blue: 1, alpha: sub).cgColor,
        ]
        for c in 0..<Int(cols) {
          let x = CGFloat(c) * cellW
          for s in 0..<3 {
            ctx.setFillColor(colors[s])
            ctx.fill(CGRect(x: x + CGFloat(s) * third, y: 0, width: max(0.75, third * 0.8), height: fH))
          }
        }
      }

      ctx.setFillColor(gridColor)
      if cellW >= 2.0 {
        for c in 1..<Int(cols) {
          let x = (CGFloat(c) * cellW).rounded()
          ctx.fill(CGRect(x: x, y: 0, width: line, height: fH))
        }
      }
      if cellH >= 2.0 {
        for r in 1..<Int(rows) {
          let y = (CGFloat(r) * cellH).rounded()
          ctx.fill(CGRect(x: 0, y: y, width: fW, height: line))
        }
      }
    }

    // Horizontal CRT scanlines + subtle vertical aperture grille.
    if look.scanlineAlpha > 0 {
      let pitch: CGFloat
      if let src = sourceSize, src.height > 0 {
        pitch = max(2.0, fH / src.height)
      } else {
        pitch = max(2.5, CGFloat(look.scanlinePitch) * scale * factor)
      }
      let band = max(1.0, pitch * 0.42)
      let alpha = CGFloat(look.scanlineAlpha) * k
      ctx.setFillColor(UIColor(white: 0, alpha: alpha).cgColor)
      var y: CGFloat = 0
      while y < fH {
        ctx.fill(CGRect(x: 0, y: y, width: fW, height: band))
        y += pitch
      }
      // Faint bright phosphor highlight between dark scanlines.
      ctx.setFillColor(UIColor(white: 1, alpha: alpha * 0.08).cgColor)
      y = band
      while y < fH {
        ctx.fill(CGRect(x: 0, y: y, width: fW, height: max(0.75, pitch * 0.2)))
        y += pitch
      }
      if look.subpixelAlpha > 0 {
        let grillePitch = max(3.0, pitch)
        ctx.setFillColor(UIColor(white: 0, alpha: CGFloat(look.subpixelAlpha) * k * 0.7).cgColor)
        var x: CGFloat = 0
        while x < fW {
          ctx.fill(CGRect(x: x, y: 0, width: 1.0, height: fH))
          x += grillePitch
        }
      }
    }

    return ctx.makeImage()
  }

  private func makeBezelShadow(strength: CGFloat, scale: CGFloat) -> CGImage? {
    let w = max(1, Int((bounds.width * min(scale, 2)).rounded()))
    let h = max(1, Int((bounds.height * min(scale, 2)).rounded()))
    let maxDim: CGFloat = 720
    let factor = min(1, maxDim / CGFloat(max(w, h)))
    let rw = max(1, Int((CGFloat(w) * factor).rounded()))
    let rh = max(1, Int((CGFloat(h) * factor).rounded()))
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let ctx = CGContext(
        data: nil, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let rect = CGRect(x: 0, y: 0, width: rw, height: rh)
    let depth = max(4, min(CGFloat(rw), CGFloat(rh)) * 0.045)
    let dark = UIColor(white: 0, alpha: strength).cgColor
    let clear = UIColor.clear.cgColor
    guard let grad = CGGradient(colorsSpace: space, colors: [dark, clear] as CFArray, locations: [0, 1])
    else { return nil }
    // Recessed shadow strongest along top and left edges, like an inset handheld LCD.
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.maxY - depth * 1.4), options: [])
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: depth * 1.2, y: 0), options: [])
    ctx.saveGState()
    ctx.setAlpha(0.55)
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: depth), options: [])
    ctx.drawLinearGradient(grad, start: CGPoint(x: rect.maxX, y: 0), end: CGPoint(x: rect.maxX - depth, y: 0), options: [])
    ctx.restoreGState()
    return ctx.makeImage()
  }
}
