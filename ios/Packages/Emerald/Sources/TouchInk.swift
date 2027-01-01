import UIKit

enum TouchInk {
  static let chalk = UIColor(red: 1, green: 0.977, blue: 0.916, alpha: 1)
  static let saffron = UIColor(red: 1, green: 0.812, blue: 0.295, alpha: 1)
  static let crimson = UIColor(red: 0.84, green: 0.044, blue: 0.18, alpha: 1)
  static let ink = UIColor(red: 0.027, green: 0.055, blue: 0.097, alpha: 1)
  static func lettering(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  }

  // One turn of a loaded brush. It is broad where the thumb leads, at angle
  // zero, and runs dry behind, where the bristles part and the ring stays open.
  static func ring(_ radius: CGFloat, weight: CGFloat) -> CGPath {
    let path = CGMutablePath()
    func stroke(_ from: CGFloat, _ to: CGFloat, _ offset: CGFloat, _ width: (CGFloat) -> CGFloat) {
      let count = 120
      var back = [CGPoint]()
      for i in 0...count {
        let t = CGFloat(i) / CGFloat(count), a = from + (to - from) * t
        let half = max(0.12, width(t) / 2), r = radius + offset + 0.8 * sin(a * 2 + 0.7)
        let p = CGPoint(x: cos(a) * (r + half), y: sin(a) * (r + half))
        back.append(CGPoint(x: cos(a) * (r - half), y: sin(a) * (r - half)))
        i == 0 ? path.move(to: p) : path.addLine(to: p)
      }
      for p in back.reversed() { path.addLine(to: p) }
      path.closeSubpath()
    }
    func ease(_ x: CGFloat) -> CGFloat { let v = min(1, max(0, x)); return v * v * (3 - 2 * v) }
    stroke(-2.55, 2.2, 0) { t in
      weight * ease(t * 5) * (1 - 0.8 * ease((t - 0.5) * 2)) * (1 + 0.05 * sin(t * 31))
    }
    stroke(1.3, 2.86, 1.9) { t in 1.5 * ease(t * 4) * (1 - ease((t - 0.35) * 1.55)) }
    stroke(1.55, 2.62, -2.0) { t in 1.2 * ease(t * 4) * (1 - ease((t - 0.35) * 1.55)) }
    return path
  }

  // The part under the thumb: a short, full stroke with the slant of the menu
  // rows. The bristles part at its tail.
  static func grip() -> CGPath {
    let path = CGMutablePath()
    func shape(_ points: [(CGFloat, CGFloat)]) {
      path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
      path.closeSubpath()
    }
    path.move(to: CGPoint(x: -19, y: -16))
    path.addQuadCurve(to: CGPoint(x: 28, y: -20), control: CGPoint(x: 4, y: -21.5))
    path.addLine(to: CGPoint(x: 25, y: -9))
    path.addLine(to: CGPoint(x: 27, y: -9.6))
    path.addLine(to: CGPoint(x: 20, y: 15))
    path.addQuadCurve(to: CGPoint(x: -27, y: 18.5), control: CGPoint(x: -4, y: 16))
    path.addLine(to: CGPoint(x: -24, y: 6))
    path.addLine(to: CGPoint(x: -26, y: 6.8))
    path.closeSubpath()
    shape([(-26, 21), (12, 18), (17, 17.6), (-14, 22.4)])
    return path
  }

  // A single dab. Flat enough to carry a glyph, never a perfect disc.
  static func dab(_ rect: CGRect) -> CGPath {
    let w = rect.width, h = rect.height, path = CGMutablePath()
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + w * x, y: rect.minY + h * y) }
    path.move(to: p(0.10, 0.17))
    path.addQuadCurve(to: p(0.97, 0.05), control: p(0.50, 0.01))
    path.addLine(to: p(0.93, 0.33))
    path.addLine(to: p(0.98, 0.31))
    path.addLine(to: p(0.90, 0.88))
    path.addQuadCurve(to: p(0.03, 0.96), control: p(0.46, 0.93))
    path.addLine(to: p(0.08, 0.67))
    path.addLine(to: p(0.02, 0.69))
    path.closeSubpath()
    return path
  }
}

/// The one thing that can be done here, painted like the answers in a dialogue.
final class TouchTag: UIControl {
  private let word = UILabel()
  private var down = false { didSet { if oldValue != down { setNeedsDisplay() } } }
  var changed: ((Bool) -> Void)?
  private(set) var title = ""

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    isExclusiveTouch = false
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.3
    layer.shadowRadius = 4
    layer.shadowOffset = CGSize(width: 0, height: 3)
    word.font = TouchInk.lettering(25)
    word.textColor = TouchInk.chalk
    word.textAlignment = .center
    addSubview(word)
    isAccessibilityElement = true
    accessibilityTraits = .button
  }
  required init?(coder: NSCoder) { fatalError() }

  func write(_ title: String) {
    guard title != self.title else { return }
    self.title = title
    word.text = title.uppercased()
    accessibilityLabel = title
    let width = max(104, ceil(word.intrinsicContentSize.width) + 52)
    bounds.size = CGSize(width: width, height: 54)
    setNeedsLayout()
    setNeedsDisplay()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    word.frame = bounds.offsetBy(dx: -1, dy: -1)
  }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: -14, dy: -14).contains(point)
  }
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    down = true
    changed?(true)
    return true
  }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) { lift() }
  override func cancelTracking(with event: UIEvent?) { lift() }
  func lift() {
    guard down else { return }
    down = false
    changed?(false)
  }
  override func accessibilityActivate() -> Bool {
    changed?(true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.changed?(false) }
    return true
  }

  override func draw(_ rect: CGRect) {
    let w = bounds.width, h = bounds.height
    guard let c = UIGraphicsGetCurrentContext() else { return }
    let wash = UIBezierPath()
    wash.move(to: CGPoint(x: 13, y: 8))
    wash.addQuadCurve(to: CGPoint(x: w - 3, y: 3), controlPoint: CGPoint(x: w * 0.5, y: 3))
    wash.addLine(to: CGPoint(x: w - 9, y: 16))
    wash.addLine(to: CGPoint(x: w - 5, y: 15))
    wash.addLine(to: CGPoint(x: w - 15, y: h - 9))
    wash.addQuadCurve(to: CGPoint(x: 3, y: h - 5), controlPoint: CGPoint(x: w * 0.44, y: h - 6))
    wash.addLine(to: CGPoint(x: 8, y: h - 20))
    wash.addLine(to: CGPoint(x: 4, y: h - 18))
    wash.close()
    layer.shadowPath = wash.cgPath
    let solid: CGFloat = UIAccessibility.isDarkerSystemColorsEnabled ? 1 : 0.94
    c.setFillColor((down ? TouchInk.crimson : TouchInk.ink.withAlphaComponent(solid)).cgColor)
    c.addPath(wash.cgPath)
    c.fillPath()
    // The tail of the stroke, where the bristles part.
    for i in 0..<3 {
      let x = CGFloat(i) * w * 0.13, y = CGFloat(i) * 1.1
      let hair = UIBezierPath()
      hair.move(to: CGPoint(x: 1 + x, y: h - 2 - y))
      hair.addQuadCurve(
        to: CGPoint(x: w * (i == 0 ? 0.58 : 0.9), y: h - 7 - y),
        controlPoint: CGPoint(x: 0.38 * w, y: h - 5 - y))
      hair.addLine(to: CGPoint(x: 13 + x, y: h - 4.6 - y))
      hair.close()
      (down ? TouchInk.crimson : TouchInk.ink).setFill()
      hair.fill()
    }
  }

  // The brush crosses once. Matches the Start menu's rows.
  func paint() {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let w = bounds.width, h = bounds.height
    let mask = CAShapeLayer(), curve = UIBezierPath()
    curve.move(to: CGPoint(x: -w - 38, y: -8))
    for (i, offset) in [0, 14, 5, 21, 19, 29, 14, 16, 4, 8, 0].enumerated() {
      curve.addLine(to: CGPoint(x: CGFloat(offset), y: (h + 16) * CGFloat(i) / 10 - 8))
    }
    curve.addLine(to: CGPoint(x: -w - 38, y: h + 8))
    curve.close()
    mask.path = curve.cgPath
    mask.position.x = w + 7
    let load = CABasicAnimation(keyPath: "position.x")
    load.fromValue = -20
    load.toValue = w + 7
    load.duration = 0.17
    load.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.28, 0.55, 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak self] in
      if self?.layer.mask === mask { self?.layer.mask = nil }
    }
    layer.mask = mask
    mask.add(load, forKey: "ink")
    CATransaction.commit()
  }
}

/// Menu, registered item, library, pause, fast forward and the original picture.
final class TouchMark: UIControl {
  enum Glyph { case menu, cartridge, pause, speed(Int), word(String), pixels(CGImage) }
  var glyph: Glyph { didSet { setNeedsDisplay() } }
  var changed: ((Bool) -> Void)?
  private var down = false { didSet { if oldValue != down { setNeedsDisplay() } } }

  private let quiet: Bool
  init(_ glyph: Glyph, id: String, label: String, quiet: Bool = false) {
    self.glyph = glyph
    self.quiet = quiet
    super.init(frame: CGRect(origin: .zero, size: quiet ? TouchLayout.quiet : TouchLayout.small))
    isOpaque = false
    contentMode = .redraw
    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityIdentifier = id
    accessibilityLabel = label
  }
  required init?(coder: NSCoder) { fatalError() }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    bounds.insetBy(dx: quiet ? -4 : -6, dy: quiet ? -6.5 : -9).contains(point)
  }
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    down = true
    changed?(true)
    return true
  }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    down = bounds.insetBy(dx: -30, dy: -30).contains(touch.location(in: self))
    return true
  }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    let chosen = down
    down = false
    changed?(false)
    if chosen { sendActions(for: .primaryActionTriggered) }
  }
  override func cancelTracking(with event: UIEvent?) {
    down = false
    changed?(false)
  }
  override func accessibilityActivate() -> Bool {
    sendActions(for: .primaryActionTriggered)
    return true
  }
  /// Further choices for a mark that is held.
  var choices: (() -> UIMenu)? { didSet { isContextMenuInteractionEnabled = choices != nil } }
  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
  ) -> UIContextMenuConfiguration? {
    guard let choices else { return nil }
    return UIContextMenuConfiguration(actionProvider: { _ in choices() })
  }

  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    let solid: CGFloat = UIAccessibility.isDarkerSystemColorsEnabled ? 0.96 : quiet ? 0.42 : 0.66
    let activeSpeed: Bool = {
      if case .speed(let rate) = glyph { return rate > 1 }
      return false
    }()
    c.addPath(TouchInk.dab(bounds.insetBy(dx: 1, dy: 1)))
    if down {
      c.setFillColor(TouchInk.crimson.cgColor)
    } else if activeSpeed {
      c.setFillColor(TouchInk.saffron.cgColor)
    } else {
      c.setFillColor(TouchInk.ink.withAlphaComponent(solid).cgColor)
    }
    c.fillPath()
    let mid = CGPoint(x: bounds.midX, y: bounds.midY)
    c.setFillColor((activeSpeed && !down ? TouchInk.ink : TouchInk.chalk).cgColor)
    switch glyph {
    case .menu:
      for i in 0..<3 {
        let y = mid.y - 8 + CGFloat(i) * 7.4, x = mid.x - 10.5 - CGFloat(i) * 1.1
        let stroke = UIBezierPath()
        stroke.move(to: CGPoint(x: x, y: y))
        stroke.addQuadCurve(
          to: CGPoint(x: x + 23 - CGFloat(i) * 2, y: y - 1.6), controlPoint: CGPoint(x: x + 11, y: y - 1.9))
        stroke.addLine(to: CGPoint(x: x + 21.4 - CGFloat(i) * 2, y: y + 1.5))
        stroke.addQuadCurve(to: CGPoint(x: x - 0.8, y: y + 2.7), controlPoint: CGPoint(x: x + 10, y: y + 1.9))
        stroke.close()
        c.addPath(stroke.cgPath)
        c.fillPath()
      }
    case .cartridge:
      c.saveGState()
      c.translateBy(x: mid.x, y: mid.y)
      c.scaleBy(x: 1.08, y: 1.08)
      c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.14, d: 1, tx: 0, ty: 0))
      // The same pak as on the machined keys, one turn quieter.
      c.scaleBy(x: 1, y: -1)
      let shell = CGMutablePath()
      shell.addLines(between: [
        CGPoint(x: -7.8, y: -9.4), CGPoint(x: 7.8, y: -9.4), CGPoint(x: 7.8, y: 6.6),
        CGPoint(x: 5, y: 9.4), CGPoint(x: -7.8, y: 9.4),
      ])
      shell.closeSubpath()
      for y in [6.4, 4.2] { shell.addRect(CGRect(x: -4.4, y: y, width: 8.2, height: 1.1)) }
      shell.addRect(CGRect(x: -5.2, y: -5.2, width: 10.4, height: 7.6))
      c.addPath(shell)
      c.fillPath(using: .evenOdd)
      c.restoreGState()
    case .pause:
      // Two strokes with the slant of the cartridge mark.
      c.saveGState()
      c.translateBy(x: mid.x, y: mid.y)
      c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.14, d: 1, tx: 0, ty: 0))
      c.fill([CGRect(x: -6, y: -6.5, width: 4.2, height: 13), CGRect(x: 1.8, y: -6.5, width: 4.2, height: 13)])
      c.restoreGState()
    case .speed(let rate):
      if rate > 1 {
        let color = down ? TouchInk.chalk : TouchInk.ink
        let line = NSAttributedString(
          string: "\(rate)×", attributes: [.font: TouchInk.lettering(14), .foregroundColor: color])
        let size = line.size()
        line.draw(at: CGPoint(x: mid.x - size.width / 2 - 0.5, y: mid.y - size.height / 2))
      } else {
        c.saveGState()
        c.translateBy(x: mid.x, y: mid.y)
        c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.14, d: 1, tx: 0, ty: 0))
        for offset: CGFloat in [-4.8, 3.2] {
          let tri = CGMutablePath()
          tri.addLines(between: [
            CGPoint(x: offset - 3.6, y: -5.8), CGPoint(x: offset + 4.4, y: 0),
            CGPoint(x: offset - 3.6, y: 5.8),
          ])
          tri.closeSubpath()
          c.addPath(tri)
          c.fillPath()
        }
        c.restoreGState()
      }
    case .word(let text):
      let line = NSAttributedString(
        string: text, attributes: [.font: TouchInk.lettering(14), .foregroundColor: TouchInk.chalk])
      let size = line.size()
      line.draw(at: CGPoint(x: mid.x - size.width / 2 - 1, y: mid.y - size.height / 2))
    case .pixels(let image):
      c.interpolationQuality = .none
      UIImage(cgImage: image).draw(in: CGRect(x: mid.x - 18, y: mid.y - 18, width: 36, height: 36))
    }
  }
}
