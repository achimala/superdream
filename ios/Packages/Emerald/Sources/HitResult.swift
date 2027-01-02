import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

// A result lives from the first printed glyph through the cartridge's hold.
// Keep the strike clock independent. A single hit may have a critical page,
// a clearing command, an effectiveness page and finally a total.
final class HitResult {
  struct Page: Equatable {
    let frame, start, strike: UInt32
    let kind: Int
    let stringID, move, attacker, target, hits, remaining: Int32
    let printing, waiting, right: Bool
    /// The whole line from its first letter on. A line with a name in it is only
    /// known once the cartridge has printed it, and is empty until then.
    let text: String
    private let typed: String

    var age: UInt32 { frame &- start }
    var strikeAge: UInt32 { frame &- strike }
    var actionable: Bool { printing || waiting }
    var trailingCounter: Bool { right && hits > 0 }

    init(_ s: inout HitResultState, after old: Page?) {
      frame = s.frame
      kind = Int(s.kind)
      stringID = s.stringID
      move = s.move
      attacker = s.attacker
      target = s.target
      right = s.subject & 1 != 0
      hits = s.hits
      printing = s.printing
      waiting = s.waiting
      remaining = s.remaining
      let seen = withUnsafeBytes(of: &s.text) {
        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
      }
      typed = seen
      let fixed: String? = switch Int(s.kind) {
        case HitCritical: cartridgeText(emeraldAddress(0x085c_b424))
        case HitStrong: cartridgeText(emeraldAddress(0x085c_b4b4))
        case HitResisted: cartridgeText(emeraldAddress(0x085c_b49b))
      default: nil
      }
      let same = old != nil && s.stringID == old!.stringID && seen.hasPrefix(old!.typed)
      text = fixed ?? (!printing ? typed : same ? old!.text : "")
      // Session can batch up to three advances. Never inherit a touch or
      // an old animation across a restore or a gap in observation.
      if let old, frame &- old.frame <= 3, move == old.move,
        attacker == old.attacker, target == old.target, hits == old.hits
      {
        strike = old.strike
        start = same && (old.text == text || old.text.isEmpty == text.isEmpty) ? old.start : frame
      } else {
        strike = frame
        start = frame
      }
    }
  }

  private(set) var page: Page? { didSet { Self.line = page?.text } }
  /// What the banner is saying, so that the caption does not say it again.
  private static var line: String?
  static func speaks(_ caption: String) -> Bool {
    guard let line else { return false }
    let a = line.lowercased().filter(\.isLetter), b = caption.lowercased().filter(\.isLetter)
    return !b.isEmpty && (a.hasPrefix(b) || b.hasPrefix(a) && !a.isEmpty)
  }
  private var held = false, tapped = false

  func sample() {
    var s = HitResultState()
    guard hitResultRead(&s) else {
      reset()
      return
    }
    let next = Page(&s, after: page)
    if next.start != page?.start || !next.actionable || next.waiting != page?.waiting {
      cancel()
    }
    page = next
  }

  fileprivate func cancel() {
    tapped = false
    held = false
  }

  func reset() {
    cancel()
    page = nil
  }

  func press(_ down: Bool) {
    held = down && page?.actionable == true
    if held { tapped = true }
  }

  func input(_ pad: Pad) -> Pad {
    guard let page, page.actionable, pad.keys == 0, pad.taps == 0, pad.digital == 0 else {
      cancel()
      return pad
    }
    guard tapped || (held && !page.waiting) else { return pad }
    tapped = false
    var result = pad
    result.taps = 1
    return result
  }
}

// The field's available rect already excludes the 58-point control strip.
// Reserve the rest of the vitals row and stay above Continue / the move brush.
// Split layouts have their controls on the far side of the division.
private struct HitLayout {
  let plate: CGRect
  static let size = CGSize(width: 320, height: 84)

  // `taken` holds the two bodies and their labels. The plate goes to the
  // nearest place to its usual one that leaves all of them in view.
  init(screen: CGRect, available: CGRect, field: Bool, split: Bool, right: Bool, taken: [CGRect] = []) {
    let area = screen.intersection(available)
    let top = max(screen.minY + 80, area.minY + (field ? 22 : 80))
    let bottom = area.maxY - (split ? 88 : field ? 144 : 12)
    let scale = min(1.16, (area.width - 8) / Self.size.width, (bottom - top) / Self.size.height)
    guard !area.isEmpty, scale * Self.size.height >= 44 else {
      plate = .zero
      return
    }
    let w = Self.size.width * scale, h = Self.size.height * scale
    let offset = min(112, (area.width - w) * 0.38)
    let gap = min(16, (bottom - top - h) * 0.14)
    let usual = CGRect(x: area.midX - w / 2 + (right ? offset : -offset), y: top + gap,
                       width: w, height: h)
    var best = (cost: CGFloat.infinity, plate: usual)
    for size in taken.isEmpty ? [] : [CGFloat(1), 0.84, 0.7] {
      let w = w * size, h = h * size
      for row in 0...12 {
        for column in 0...16 {
          let r = CGRect(x: area.minX + 4 + (area.width - 8 - w) * CGFloat(column) / 16,
                         y: top + (bottom - top - h) * CGFloat(row) / 12, width: w, height: h)
          // The brush fills the middle of its box, not the corners.
          let ink = r.insetBy(dx: -2, dy: h * 0.08)
          var hidden: CGFloat = 0
          for other in taken {
            let over = ink.intersection(other)
            if !over.isNull { hidden += over.width * over.height }
          }
          let away = hypot(r.midX - usual.midX, r.midY - usual.midY) / max(area.width, area.height)
          let cost = hidden / (w * h) * 12 + away + (1 - size) * 1.6
          if cost < best.cost { best = (cost, r) }
        }
      }
    }
    plate = best.plate
  }
}

// All movement is sampled in cartridge frames. A second display of the same
// frame, a rotation or a paused core cannot restart or finish a stroke.
private struct HitMotion: Equatable {
  let punch, fade, glint: CGFloat
  /// Over its final size, and how far it has moved out.
  let slam, leave: CGFloat

  init(_ page: HitResult.Page, reduced: Bool) {
    guard !reduced else {
      slam = 1
      leave = 0
      punch = 0
      fade = 1
      glint = 0
      return
    }
    let t = CGFloat(page.age)
    let stamp = CGFloat(page.hits > 0 ? page.strikeAge : page.age)
    // The whole line lands at once, from twice its size, and gives a little.
    let u = min(1, (t + 1) / 6)
    slam = 1 + 1.1 * pow(1 - u, 2) - (t < 16 && u >= 1 ? 0.05 * sin((t - 5) / 11 * .pi) : 0)
    punch = stamp < 17 ? sin(stamp * 0.38) * pow(1 - stamp / 17, 2) : 0
    // The cartridge's count stops at 1 and can stay there for a while. That is the end
    // of the fade, or a ghost of the line would hang in the picture.
    let left = page.remaining == 0 ? 1 : min(1, CGFloat(page.remaining - 1) / 8)
    leave = (1 - left) * (1 - left)
    fade = left * min(1, (t + 1) / 3)
    glint = min(1, stamp / 18)
  }
}

private struct HitInk {
  let c: CGContext
  let page: HitResult.Page
  let motion: HitMotion

  private let navy = 0x081626, cream = 0xfffae8, lemon = 0xffd451
  private var pigment: (base: Int, light: Int) {
    switch page.kind {
    case HitCritical: return (0xe32b39, 0xffcf45)
    case HitStrong: return (0x008375, 0x81ffd2)
    case HitResisted: return (0x3862a1, 0x98d8ff)
    case HitImmune: return (0x694499, 0xdec4ff)
    case HitProtected: return (0x087298, 0x87f4ff)
    case HitMissed: return (0x485879, 0xd0e8ff)
    case HitRecoil: return (0xc4482d, 0xffaa6b)
    default: return (0xc35815, lemon)
    }
  }

  private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
  }

  private func fill(_ path: CGPath, _ rgb: Int, _ opacity: CGFloat = 1) {
    c.setFillColor(color(rgb, opacity))
    c.addPath(path)
    c.fillPath()
  }

  private func cut(_ ink: Int, _ points: CGFloat...) {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: points[0], y: points[1]))
    for i in stride(from: 2, to: points.count, by: 2) {
      path.addLine(to: CGPoint(x: points[i], y: points[i + 1]))
    }
    path.closeSubpath()
    fill(path, ink)
  }

  private func arc(_ radius: CGFloat, _ from: CGFloat, _ to: CGFloat, _ width: CGFloat, _ rgb: Int) {
    c.setStrokeColor(color(rgb))
    c.setLineWidth(width)
    c.beginPath()
    c.addArc(center: .zero, radius: radius, startAngle: from, endAngle: to, clockwise: false)
    c.strokePath()
  }

  // Use the actual visible page, including substitutions and cartridge line
  // breaks. Left bearings stay fixed as the next letters are printed.
  private func type(_ text: String, size: CGFloat, x: CGFloat, y: CGFloat,
                    width: CGFloat, ink: Int, center: Bool = false) {
    let font = CTFontCreateWithName("AvenirNextCondensed-HeavyItalic" as CFString, size, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(
      string: text.uppercased(), attributes: [
        .init(kCTFontAttributeName as String): font,
        .init(kCTForegroundColorAttributeName as String): color(ink)
      ]))
    let length = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    let fit = min(1, width / max(1, length))
    c.saveGState()
    c.translateBy(x: center ? x - fit * length / 2 : x, y: y + CTFontGetCapHeight(font) / 2)
    c.scaleBy(x: fit, y: -1)
    c.textMatrix = .identity
    c.textPosition = .zero
    CTLineDraw(line, c)
    c.restoreGState()
  }

  // Tapered outside bristles, a darker return stroke, and a thin spine of
  // fresh pigment just inside the lower edge.
  private func brush(_ w: CGFloat) {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 24, y: 19))
    path.addQuadCurve(to: CGPoint(x: w, y: 17), control: CGPoint(x: 133, y: 12))
    path.addLine(to: CGPoint(x: w - 13, y: 26))
    path.addLine(to: CGPoint(x: w - 4, y: 23))
    path.addLine(to: CGPoint(x: w - 20, y: 56))
    path.addLine(to: CGPoint(x: w - 12, y: 54))
    path.addLine(to: CGPoint(x: w - 26, y: 67))
    path.addQuadCurve(to: CGPoint(x: 26, y: 69), control: CGPoint(x: 165, y: 65))
    path.closeSubpath()
    c.saveGState()
    // The count stays under the recipient's vitals when the message clears.
    // Mirror the brush around it, leaving the type upright.
    if page.trailingCounter {
      c.translateBy(x: HitLayout.size.width, y: 0)
      c.scaleBy(x: -1, y: 1)
    }
    let edge = 119 + (w - 113)
    cut(pigment.base, 28, 55, w - 12, 45, w - 41, 71, 18, 66)
    cut(navy, 37, 23, w - 28, 11, w - 102, 18, w - 2, 15, 70, 30)
    fill(path, navy)
    cut(pigment.light, 28, 68, w - 36, 63, w - 81, 67, w - 29, 66, 40, 71)
    cut(pigment.base, w - 23, 61, w + 2, 26, w - 15, 58)
    cut(cream, w - 11, 58, w + 3, 40, w - 6, 56)
    c.addPath(path)
    c.clip()
    let colors = [color(pigment.base, 0.66), color(pigment.base, 0)] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                 locations: nil) {
      c.drawLinearGradient(gradient, start: CGPoint(x: 42, y: 9), end: CGPoint(x: w * 0.75, y: 58),
                           options: [.drawsBeforeStartLocation])
    }
    if page.trailingCounter {
      c.translateBy(x: edge + 42, y: 0)
      c.scaleBy(x: -1, y: 1)
    }
    let lines = page.text.components(separatedBy: "\n")
    let width = w - (page.trailingCounter ? 119 : 107)
    switch page.kind {
    case HitCritical, HitStrong, HitResisted, HitTotal:
      let size: CGFloat = page.kind == HitCritical ? 30 : page.kind == HitResisted ? 21 : 24
      type(lines[0], size: size, x: 78, y: 41, width: width, ink: cream)
    default:
      type(lines[0], size: 17, x: 81, y: 30, width: width - 2, ink: pigment.light)
      if lines.count > 1 {
        type(lines[1], size: 23, x: 77, y: 51, width: width, ink: cream)
      }
    }
    c.restoreGState()
  }

  private func stamp() {
    let light = pigment.light
    let full = CGFloat.pi * 2
    // The interrupted ring and the swept edge share a tangent.
    cut(pigment.base, -38, 10, -17, -19, 36, -28, 21, 19, -29, 32)
    fill(CGPath(ellipseIn: CGRect(x: -26, y: -26, width: 52, height: 52), transform: nil), navy)
    arc(25, -2.65, 0.15, 3.4, light)
    arc(25, 0.37, 3.13, 2.2, cream)
    arc(29, 1.68, 2.83, 1.5, light)
    cut(light, -31, -7, -37, -20, -27, -12)
    cut(cream, 23, -20, 35, -28, 27, -18)

    if page.hits > 0 {
      type("×\(page.hits)", size: 29, x: -1, y: -3, width: 38, ink: cream, center: true)
      // Only earned strokes. An early knockout must never leave empty slots.
      for i in 0..<Int(page.hits) {
        let x = (CGFloat(i) - CGFloat(page.hits - 1) / 2) * 6
        cut(light, x - 3, 16, x, 10, x + 4, 10, x + 1, 16)
      }
    } else {
      switch page.kind {
      case HitCritical:
        cut(pigment.base, -32, -1, -10, -8, -13, -25, 4, -13, 29, -26, 16, -4,
            32, 4, 12, 8, 13, 24, -3, 14, -28, 23, -15, 6)
        cut(lemon, -11, -4, 8, -25, 3, -6, 17, -9, -10, 26, -4, 5, -20, 10)
        cut(cream, -20, 10, -11, -4, 8, -25, -4, -2, 6, -3)
      case HitStrong, HitResisted:
        if page.kind == HitResisted { c.rotate(by: .pi) }
        for y: CGFloat in [-7, 6] {
          cut(y < 0 ? cream : light, -17, 4+y, 1, y-10, 17, y+2, 15, y+11, 0, y+2, -17, y+13)
        }
      case HitImmune:
        arc(14, 0, full, 6, light)
        cut(navy, -24, 16, 21, -23, 21, -12, -18, 24)
        cut(cream, -23, 19, 14, -19, 24, -18, -12, 19)
      case HitRecoil:
        cut(light, 0, -19, -19, -4, -3, 12, -2, 3, 8, 3, 11, 9, 9, 17,
            17, 10, 17, 1, 10, -6, -2, -7)
        cut(cream, -19, -4, 0, -19, -2, -7, 10, -6)
      case HitProtected:
        cut(cream, -16, -12, 0, -19, 16, -12, 13, 5, 7, 14, 0, 19, -9, 12, -15, 1)
        cut(light, 0, -15, 13, -10, 10, 4, 6, 10, 0, 15)
        cut(navy, -11, -2, -4, 1, 11, -9, -3, 9)
      case HitMissed:
        arc(14, -1.6, 0.7, 4, light)
        arc(14, 1.2, 3.7, 4, light)
        cut(cream, -27, 5, 16, -7, 26, -5, 4, 2, 8, -1)
        cut(cream, -19, 9, 11, 2, -4, 8)
      default: break
      }
    }
    let u = motion.glint
    if u > 0 && u < 1 {
      c.translateBy(x: 16 + 15 * u, y: -11 - 16 * u)
      let r = 9 * sin(.pi * u)
      cut(cream, -r, 0, -2, -2, 0, -r, 2, -2, r, 0, 2, 2, 0, r, -2, 2)
    }
  }

  func draw(in bounds: CGRect, pressed: Bool) {
    c.saveGState()
    c.translateBy(x: bounds.minX, y: bounds.minY)
    c.scaleBy(x: bounds.width / HitLayout.size.width, y: bounds.height / HitLayout.size.height)
    c.translateBy(x: 160, y: 42 + (pressed ? 2 : 0))
    c.rotate(by: -0.038)
    c.translateBy(x: -160, y: -42)
    c.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: color(0x020813, 0.46))
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    if page.kind != HitCounter, !page.text.isEmpty {
      c.saveGState()
      c.setAlpha(motion.fade)
      c.beginTransparencyLayer(auxiliaryInfo: nil)
      brush(311)
      c.endTransparencyLayer()
      c.restoreGState()
    }
    c.translateBy(x: page.trailingCounter ? HitLayout.size.width - 45 : 45,
                  y: page.trailingCounter ? 44 : 41)
    if page.hits == 0 || page.kind == HitTotal { c.setAlpha(motion.fade) }
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    let s = 1 + 0.17 * motion.punch
    c.scaleBy(x: s, y: s)
    c.rotate(by: motion.punch * -0.17)
    stamp()
    c.endTransparencyLayer()
    c.endTransparencyLayer()
    c.restoreGState()
  }
}

#if canImport(UIKit)
  final class HitResultHUD: UIControl {
    private weak var model: HitResult?
    private var page: HitResult.Page?
    private var motion: HitMotion?
    private var space: (Layout, CGRect)?
    private var goal = CGRect.zero
    private let feedback = UIImpactFeedbackGenerator(style: .soft)

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      isOpaque = false
      contentMode = .redraw
      isAccessibilityElement = true
      accessibilityIdentifier = "Hit result"
      addAction(UIAction { [weak self] _ in self?.press() }, for: .touchDown)
      addAction(UIAction { [weak self] _ in self?.model?.press(false) }, for: .touchUpInside)
      addAction(UIAction { [weak self] _ in self?.model?.cancel() },
                for: [.touchUpOutside, .touchCancel, .touchDragExit])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
      didSet { setNeedsDisplay() }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      page?.actionable == true && super.point(inside: point, with: event)
    }

    @discardableResult private func press() -> Bool {
      guard !isHidden, let page, page.actionable, model?.page?.start == page.start else {
        return false
      }
      model?.press(true)
      feedback.impactOccurred(intensity: 0.46)
      return true
    }

    override func accessibilityActivate() -> Bool {
      guard press() else { return false }
      model?.press(false)
      return true
    }

    func arrange(_ layout: Layout, available: CGRect) {
      space = (layout, available)
      place()
    }

    private func place() {
      goal = spot()
      transform = .identity
      frame = goal
      isHidden = frame.isEmpty
    }

    private func spot() -> CGRect {
      guard let (layout, area) = space, let page else { return goal }
      let split = layout.mode == .book || layout.mode == .table
      return HitLayout(screen: layout.screen, available: area, field: layout.mode == .field,
                        split: split, right: page.right, taken: StageBoard.taken).plate
    }

    override var accessibilityFrame: CGRect {
      get {
        var box = bounds
        if page?.kind == HitCounter {
          box.size.width *= 0.28
          if page?.right == true { box.origin.x = bounds.maxX - box.width }
        }
        return UIAccessibility.convertToScreenCoordinates(box, in: self)
      }
      set { super.accessibilityFrame = newValue }
    }

    func update(_ model: HitResult?) {
      guard let model, let next = model.page else {
        guard page != nil else { return }
        self.model?.cancel()
        cancelTracking(with: nil)
        self.model = nil
        page = nil
        motion = nil
        isHidden = true
        return
      }
      let old = self.model === model ? page : nil
      if old?.start != next.start || (!next.actionable && old?.actionable == true) {
        cancelTracking(with: nil)
        isHighlighted = false
      }
      self.model = model
      page = next
      let pose = HitMotion(next, reduced: UIAccessibility.isReduceMotionEnabled)
      let changed = old?.kind != next.kind || old?.right != next.right
      if changed || old?.start != next.start { place() }
      // The plate keeps its place on the glass. Only its size and its exit move.
      transform = CGAffineTransform(translationX: (next.right ? 60 : -60) * pose.leave, y: 0).scaledBy(x: pose.slam, y: pose.slam)
      if changed || pose != motion || old?.text != next.text || old?.hits != next.hits {
        motion = pose
        setNeedsDisplay()
      }

      guard old?.start != next.start || old?.text != next.text ||
        old?.printing != next.printing || old?.waiting != next.waiting else { return }
      let count = next.hits == 1 ? "1 hit" : "\(next.hits) hits"
      let words = next.text.replacingOccurrences(of: "\n", with: " ")
      accessibilityLabel = words.isEmpty ? count : words
      accessibilityTraits = next.actionable ? .button : .staticText
      accessibilityHint = next.actionable ? (next.waiting ? "Continue" : "Advance text") : nil
      guard !isHidden, window != nil, UIAccessibility.isVoiceOverRunning else { return }
      if next.hits > 0, old?.strike != next.strike {
        UIAccessibility.post(notification: .announcement, argument: count)
      }
      if !words.isEmpty, !next.printing || next.waiting,
        old?.start != next.start || (old?.printing == true && old?.waiting == false)
      {
        UIAccessibility.post(notification: .announcement, argument: words)
      }
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext(), let page, let motion else { return }
      HitInk(c: c, page: page, motion: motion).draw(in: bounds, pressed: isHighlighted)
    }
  }
#endif
