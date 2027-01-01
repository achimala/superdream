import CoreGraphics
import Foundation

private func navText<T>(_ value: T) -> String {
  withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct MatchCallPage: Equatable {
  struct Row: Equatable {
    let id: Int
    let label, role: String
    var rematch = false

    var contactSymbol: String {
      rematch ? "arrow.triangle.2.circlepath" : "person.crop.circle.fill"
    }
  }
  let mode: MatchCallMode
  let rows: [Row]
  let cursor, registered, battles: Int
  let name, role, location, message: String
  let ready, waiting, forced, ringing, closing, unreachable, rematch: Bool

  // Closing gift and power pages have no selectable rows. Their instrument
  // follows the cartridge palette and, during Stone's rest, the time left
  // on the task. A cold sample gives the same pose as uninterrupted play.
  var resting: Bool { mode == NavGift && closing }
  var returning: Bool { mode == NavPower && closing }
  var opacity: CGFloat {
    guard resting || returning else { return 1 }
    let t = CGFloat(min(16, cursor)) / 16
    return t * t * (3 - 2 * t)
  }
  var restAngle: CGFloat {
    // One revolution over the cartridge's rest countdown. Both ends
    // coincide with the stationary dial used during the palette ramps.
    -2 * .pi * CGFloat(max(0, cursor - 16)) / 160
  }
  var field: Bool {
    switch mode {
    case NavGift, NavFeature, NavPrompt, NavRegistration, NavScriptMenu, NavIncoming: return true
    default: return false
    }
  }
  var talking: Bool { (field && mode != NavScriptMenu && !resting) || mode == NavOutgoing }
  // The call printer advances one 16-pixel line before retiring the
  // old text. A restored page can be partway through that same movement.
  var scroll: CGFloat { mode == NavIncoming || mode == NavOutgoing ? CGFloat(cursor) / 16 : 0 }
  var transmitting: Bool {
    talking && !closing && !unreachable && ((ready && !waiting) || ringing)
  }
  var showRematch: Bool { rematch && (mode == NavDirectory || mode == NavOptions) }
  var back: Bool { mode == NavDirectory && !forced }
  var title: String {
    switch mode {
    case NavIncoming, NavOutgoing, NavOptions: return name
    case NavDirectory, NavFeature: return "MATCH CALL"
    default: return "POKéNAV"
    }
  }
  var detail: String {
    switch mode {
    case NavMain: return "MAIN MENU"
    case NavOptions, NavDirectory:
      return (rematch ? "REMATCH  /  " : "") + role + "  /  " + location
    case NavOutgoing: return role + "  /  " + location
    case NavIncoming: return ringing ? "MATCH CALL" : role
    default: return ""
    }
  }
  var footnote: String {
    mode == NavMain || mode == NavDirectory ? message : ""
  }
}

// All navigation happens on the core clock, including releases between
// taps. A row press never assumes a successful move or crosses into a popup.
final class MatchCall {
  private(set) var page: MatchCallPage?
  private var rows = [MatchCallRow](repeating: MatchCallRow(), count: Int(MatchCallCapacity))
  private var target: Int?
  private var budget = 0
  private var held = false, tapped = false, release = false

  func sample() {
    var s = MatchCallState()
    guard matchCallRead(&s, &rows) else {
      reset()
      return
    }
    var choices = rows.prefix(Int(s.count)).map {
      MatchCallPage.Row(
        id: Int($0.id), label: navText($0.label), role: navText($0.role),
        rematch: $0.rematch)
    }
    if s.mode == NavDirectory {
      if s.first > 0 { choices.append(.init(id: -2, label: "Previous", role: "")) }
      if s.first + s.count < s.registered {
        choices.append(.init(id: -3, label: "Next", role: ""))
      }
    }
    let next = MatchCallPage(
      mode: s.mode, rows: choices,
      cursor: Int(s.cursor), registered: Int(s.registered), battles: Int(s.battles),
      name: navText(s.name), role: navText(s.role), location: navText(s.location),
      message: navText(s.message), ready: s.ready, waiting: s.waiting,
      forced: s.forced, ringing: s.ringing, closing: s.closing, unreachable: s.unreachable,
      rematch: s.rematch)
    if next.mode != page?.mode || next.rows != page?.rows || next.closing
      || (next.mode == NavIncoming && next.name != page?.name)
    {
      cancel()
    }
    page = next
  }

  private func cancel() {
    target = nil
    tapped = false
    held = false
  }

  func reset() {
    cancel()
    release = false
    page = nil
  }

  func select(_ row: Int) {
    guard let page, !page.closing, page.rows.indices.contains(row) || (row == -1 && page.back)
    else { return }
    target = row
    budget = 90
  }

  func press(_ down: Bool) {
    held = down && page?.talking == true && page?.closing == false
    if held { tapped = true }
  }

  func input(_ pad: Pad) -> Pad {
    guard let page else { return pad }
    guard pad.keys == 0, pad.taps == 0, pad.digital == 0 else {
      cancel()
      release = true
      return pad
    }
    var next = pad
    if release {
      release = false
      if !held { return pad }
    }
    if page.talking {
      if page.ready && (held || tapped) {
        next.taps = 1
        tapped = false
        release = true
      }
    } else if let target {
      guard budget > 0 else {
        cancel()
        return pad
      }
      budget -= 1
      guard page.ready else { return pad }
      // Page controls move only until the live group changes. sample()
      // cancels the target then, without confirming the new contact.
      if target >= 0 && page.rows[target].id < 0 {
        next.taps = page.rows[target].id == -2 ? 64 : 128
      } else if target == -1 || target == page.cursor {
        next.taps = target == -1 ? 2 : 1
        cancel()
      } else {
        next.taps = target < page.cursor ? 64 : 128
      }
      release = true
    }
    return next
  }
}

// The same geometry runs in the host replay and in UIKit. All frames are
// relative to the safe part of the screen above the deck or beside the hinge.
struct MatchCallLayout {
  var title = CGRect.zero, detail = CGRect.zero, footer = CGRect.zero
  var dial = CGRect.zero, speech = CGRect.zero
  var buttons = [CGRect]()

  static func textWindow(in ribbon: CGRect, badge: Bool) -> CGRect {
    // Clear both the heading and the lower rim of the field compass.
    let top = badge ? max(35, ribbon.height * 0.28 + 5) : 12
    return CGRect(x: ribbon.minX + 21, y: ribbon.minY + top,
                  width: ribbon.width - 54, height: ribbon.height - top - 14)
  }

  init(_ p: MatchCallPage, in available: CGRect) {
    let w = min(660, available.width - 10)
    let h = min(650, available.height - 8)
    guard w > 120, h > 100 else { return }
    let box = CGRect(x: available.midX - w / 2, y: available.midY - h / 2, width: w, height: h)
    func square(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat) -> CGRect {
      CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
    }
    if p.talking {
      let band = min(p.field ? 127 : 113, max(99, w * 0.29), h * 0.48)
      speech = CGRect(x: box.minX, y: available.maxY - band - 5, width: w, height: band)
      if p.field {
        let side = min(band * 0.56, w * 0.22)
        dial = square(box.minX + side * 0.62, speech.minY + 4, side)
        title = CGRect(x: dial.maxX, y: speech.minY + 6, width: w - side * 1.2 - 20, height: 29)
        return
      }
      speech.origin.y = box.maxY - band
    }
    if p.mode == NavPower || p.resting {
      dial = square(box.midX, box.midY, min(w, h) * 0.58)
      return
    }
    let count = p.rows.count + (p.back ? 1 : 0)
    let script = p.mode == NavScriptMenu
    let bottom: CGFloat = p.footnote.isEmpty ? 0 : min(52, max(31, h * 0.11))
    footer = CGRect(x: box.minX + 5, y: box.maxY - bottom, width: w - 10, height: bottom)
    let room = h - bottom - speech.height
    let columns = count > 1 && room < CGFloat(count) * 46 + (script ? 0 : 66) ? 2 : 1
    let lines = (count + columns - 1) / columns
    let split = !script && columns == 1 && count > 0 && w >= 350 && w > room * 1.04
    let width = min(split ? w * 0.56 : w, CGFloat(columns) * (script ? 230 : 360))
    let compact = p.mode == NavDirectory && room < CGFloat(lines) * 44 + 66 && !split
    let top =
      compact
      ? max(0, room - CGFloat(lines) * 44)
      : (script || split ? 0 : min(room * 0.42, max(66, room - CGFloat(lines) * 54)))
    let rowH = floor(min(script ? 61 : 70, (room - top) / CGFloat(max(1, lines))))
    let listH = CGFloat(lines) * rowH
    let left = split || script ? box.maxX - width : box.midX - width / 2
    let listY = box.minY + (script || split ? (room - listH) / 2 : (room - listH + top) / 2)
    for i in 0..<count {
      buttons.append(
        CGRect(
          x: left + CGFloat(i / lines) * width / CGFloat(columns),
          y: listY + CGFloat(i % lines) * rowH, width: width / CGFloat(columns), height: rowH))
    }
    if script { return }
    let head = CGRect(
      x: box.minX, y: box.minY, width: split ? w - width : w,
      height: split || count == 0 ? room : listY - box.minY)
    if compact {
      let side = head.height * 0.95
      dial = square(head.minX + side / 2, head.midY, side)
      title = CGRect(x: dial.maxX, y: head.minY, width: w * 0.34, height: head.height)
      detail = CGRect(
        x: title.maxX, y: head.minY, width: head.maxX - title.maxX, height: head.height)
      return
    }
    let stacked = split || count == 0 || head.height > 180
    let d = min(
      260, head.width * (stacked ? 0.92 : 0.34),
      stacked ? head.height - 63 : head.height * 0.97)
    let middle = stacked ? head.midX : head.minX + d * 0.55
    dial = square(middle, stacked ? head.midY - 28 : head.midY, d)
    let tx = stacked ? head.minX : dial.maxX + 4
    let ty = stacked ? dial.maxY : head.midY - 32
    title = CGRect(x: tx, y: ty, width: head.maxX - tx - 4, height: 38)
    detail = CGRect(x: tx, y: title.maxY, width: title.width, height: 20)
  }
}

// Draw the instrument at display scale. The recessed glass, bezel ticks
// and needle share one pivot, even in the miniature field badge.
enum NavigatorInk {
  static let ink = color(0x070e1b), deep = color(0x10263a), teal = color(0x14606a)
  static let sea = color(0x1ab8a2), foam = color(0x8ffed1), paper = color(0xfff8df)
  static let lemon = color(0xffcf46), orange = color(0xff8527), copper = color(0xb33919)
  static let red = color(0xe41236), poppy = color(0xff5040)

  static func color(_ rgb: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: a)
  }

  static func wash(
    _ c: CGContext, _ shape: CGPath, _ colors: [CGColor],
    from: CGPoint, to: CGPoint
  ) {
    c.saveGState()
    c.addPath(shape)
    c.clip()
    if let gradient = CGGradient(
      colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
      colors: colors as CFArray, locations: nil)
    {
      c.drawLinearGradient(
        gradient, start: from, end: to,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    c.restoreGState()
  }

  static func device(_ c: CGContext, size: CGFloat, rematch: Bool = false) {
    c.saveGState()
    c.scaleBy(x: size / 208, y: size / 208)
    c.translateBy(x: 104, y: 104)
    c.setLineJoin(.round)
    c.setLineCap(.round)
    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
      CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2), transform: nil)
    }
    func fill(_ shape: CGPath, _ color: CGColor) {
      c.addPath(shape)
      c.setFillColor(color)
      c.fillPath()
    }
    func line(_ shape: CGPath, _ color: CGColor, _ width: CGFloat) {
      c.addPath(shape)
      c.setStrokeColor(color)
      c.setLineWidth(width)
      c.strokePath()
    }
    func arc(_ r: CGFloat, _ a: CGFloat, _ b: CGFloat, _ color: CGColor, _ w: CGFloat) {
      let path = CGMutablePath()
      path.addArc(center: .zero, radius: r, startAngle: a, endAngle: b, clockwise: false)
      line(path, color, w)
    }
    // A knurled thumbwheel and the eyelet sit behind the enamel shell.
    c.saveGState()
    c.rotate(by: 0.32)
    for i in -3...3 {
      let rib = CGPath(
        roundedRect: CGRect(x: CGFloat(i) * 6 - 3, y: -85, width: 6, height: 16),
        cornerWidth: 2, cornerHeight: 2, transform: nil)
      line(rib, ink, 4)
      fill(rib, i < 0 ? paper : lemon)
    }
    c.restoreGState()
    fill(circle(-39, -67, 25), ink)
    fill(circle(-39, -67, 21), orange)
    fill(circle(-40, -69, 19), lemon)
    fill(circle(-40, -69, 10), ink)
    fill(circle(-40, -69, 6), teal)
    let shell = CGMutablePath()
    shell.move(to: CGPoint(x: -66, y: -34))
    shell.addCurve(
      to: CGPoint(x: 58, y: -46), control1: CGPoint(x: -51, y: -83),
      control2: CGPoint(x: 25, y: -91))
    shell.addCurve(
      to: CGPoint(x: 83, y: 26), control1: CGPoint(x: 79, y: -19),
      control2: CGPoint(x: 83, y: 4))
    shell.addCurve(
      to: CGPoint(x: 23, y: 89), control1: CGPoint(x: 86, y: 66),
      control2: CGPoint(x: 59, y: 92))
    shell.addCurve(
      to: CGPoint(x: -72, y: 49), control1: CGPoint(x: -35, y: 86),
      control2: CGPoint(x: -65, y: 69))
    shell.addCurve(
      to: CGPoint(x: -66, y: -34), control1: CGPoint(x: -84, y: 20),
      control2: CGPoint(x: -79, y: -6))
    shell.closeSubpath()
    c.saveGState()
    c.translateBy(x: -2, y: 5)
    line(shell, ink, 10)
    fill(shell, copper)
    c.restoreGState()
    line(shell, ink, 6)
    wash(
      c, shell, [paper, lemon, orange, copper],
      from: CGPoint(x: -39, y: -67), to: CGPoint(x: 64, y: 97))
    arc(71, 3.37, 4.89, paper, 3.2)
    arc(69, 3.45, 4.17, lemon, 2)
    fill(circle(0, 2, 65), copper)
    fill(circle(0, -1, 63), ink)
    arc(60, 0.55, 2.9, lemon, 2.2)
    arc(59, 3.3, 5.11, teal, 3.2)
    wash(
      c, circle(0, 0, 54), [ink, teal, sea],
      from: CGPoint(x: -22, y: -34), to: CGPoint(x: 18, y: 66))
    line(circle(0, 0, 51), foam, 1.2)
    line(circle(0, 0, 30), color(0x89fede, 0.45), 1)
    for i in 0..<32 {
      c.saveGState()
      c.rotate(by: CGFloat(i) * .pi / 16)
      let major = i % 8 == 0
      let tick = CGMutablePath()
      tick.move(to: CGPoint(x: 0, y: -46))
      tick.addLine(to: CGPoint(x: 0, y: major ? -36 : -43))
      line(tick, i == 0 ? lemon : foam, major ? 4 : 1.6)
      c.restoreGState()
    }
    let glint = CGMutablePath()
    glint.move(to: CGPoint(x: -48, y: 0))
    glint.addQuadCurve(to: CGPoint(x: 33, y: -36), control: CGPoint(x: -14, y: -3))
    glint.addQuadCurve(to: CGPoint(x: -48, y: 0), control: CGPoint(x: -33, y: -75))
    fill(glint, color(0xf8ffea, 0.14))
    // Recessed signal lamp and three small speaker slots in the grip.
    fill(circle(51, 54, 14), ink)
    if rematch {
      // A steady pair of opposing arrows. Reserve pulses for an active call.
      fill(circle(51, 54, 12), lemon)
      c.saveGState()
      c.translateBy(x: 51, y: 54)
      for _ in 0..<2 {
        let arrow = CGMutablePath()
        arrow.addLines(between: [
          CGPoint(x: -8, y: -2), CGPoint(x: -8, y: -5), CGPoint(x: 2, y: -5),
          CGPoint(x: 2, y: -9), CGPoint(x: 9, y: -2),
        ])
        arrow.closeSubpath()
        fill(arrow, ink)
        c.rotate(by: .pi)
      }
      c.restoreGState()
    } else {
      fill(circle(51, 54, 11), red)
      fill(circle(49, 51, 8), poppy)
      fill(circle(47, 49, 3), paper)
    }
    for i in 0..<3 {
      c.saveGState()
      c.translateBy(x: -5 + CGFloat(i * 10), y: 71 + CGFloat(i))
      c.rotate(by: 0.34)
      let slot = CGPath(
        roundedRect: CGRect(x: -2, y: 0, width: 4, height: 7),
        cornerWidth: 2, cornerHeight: 2, transform: nil)
      fill(slot, copper)
      c.restoreGState()
    }
    c.restoreGState()
  }

  static func needle(_ c: CGContext, size: CGFloat) {
    c.saveGState()
    c.translateBy(x: size / 2, y: size / 2)
    c.scaleBy(x: size / 208, y: size / 208)
    for color in [poppy, paper] {
      let triangle = CGMutablePath()
      triangle.addLines(between: [
        CGPoint(x: -10, y: 0), CGPoint(x: 0, y: -41),
        CGPoint(x: 10, y: 0),
      ])
      triangle.closeSubpath()
      c.addPath(triangle)
      c.setLineWidth(3)
      c.setLineJoin(.round)
      c.setStrokeColor(ink)
      c.setFillColor(color)
      c.drawPath(using: .fillStroke)
      c.rotate(by: .pi)
    }
    c.setFillColor(ink)
    c.fillEllipse(in: CGRect(x: -9, y: -9, width: 18, height: 18))
    c.setFillColor(lemon)
    c.fillEllipse(in: CGRect(x: -5, y: -5, width: 10, height: 10))
    c.restoreGState()
  }

  // A crescent and a pair of glints on the outer scale distinguish the
  // rest from a power-up. The orbit shares the needle's centre and clock.
  static func night(_ radius: CGFloat) -> CGPath {
    let sky = CGMutablePath()
    let moon = CGPoint(x: -0.9 * radius, y: -1.05 * radius)
    let r = 0.185 * radius
    sky.addArc(center: moon, radius: r, startAngle: 0.14, endAngle: 4.57, clockwise: false)
    sky.addQuadCurve(
      to: CGPoint(x: moon.x + r * cos(0.14), y: moon.y + r * sin(0.14)),
      control: CGPoint(x: moon.x - 0.36 * r, y: moon.y + 0.4 * r))
    sky.closeSubpath()
    for (x, y, size): (CGFloat, CGFloat, CGFloat) in [(-0.62, -1.23, 0.105), (0.9, 1.05, 0.14)] {
      for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4
        let d = size * (i.isMultiple(of: 2) ? 1 : 0.3)
        let p = CGPoint(x: radius * (x + d * cos(a)), y: radius * (y + d * sin(a)))
        if i == 0 { sky.move(to: p) } else { sky.addLine(to: p) }
      }
      sky.closeSubpath()
    }
    return sky
  }

  static func ribbon(_ c: CGContext, _ bounds: CGRect) {
    let w = bounds.width
    let h = bounds.height
    let band = CGMutablePath()
    band.move(to: CGPoint(x: 12, y: 8))
    band.addQuadCurve(to: CGPoint(x: w - 2, y: 1), control: CGPoint(x: 0.58 * w, y: 6))
    band.addLine(to: CGPoint(x: w - 11, y: 0.42 * h))
    band.addLine(to: CGPoint(x: w - 6, y: 0.37 * h))
    band.addLine(to: CGPoint(x: w - 16, y: h - 9))
    band.addQuadCurve(to: CGPoint(x: 1, y: h - 3), control: CGPoint(x: 0.32 * w, y: h - 9))
    band.addLine(to: CGPoint(x: 9, y: 0.41 * h))
    band.addLine(to: CGPoint(x: 5, y: 0.46 * h))
    band.closeSubpath()
    wash(c, band, [teal, deep, ink], from: CGPoint(x: 12, y: -22), to: CGPoint(x: w * 0.33, y: h))
    c.setFillColor(lemon)
    let trail = CGMutablePath()
    trail.move(to: CGPoint(x: 0, y: h))
    trail.addQuadCurve(to: CGPoint(x: w - 8, y: h - 7), control: CGPoint(x: w * 0.48, y: h - 9))
    trail.addLine(to: CGPoint(x: w * 0.39, y: h - 3))
    trail.addLine(to: CGPoint(x: w * 0.51, y: h - 2))
    trail.closeSubpath()
    c.addPath(trail)
    c.fillPath()
  }
}

#if canImport(UIKit)
  import UIKit

  private typealias Paint = NavigatorInk

  private func navHeadline(_ size: CGFloat) -> UIFont {
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  }

  private func navCaption(_ color: CGColor) -> UILabel {
    let label = UILabel()
    label.textAlignment = .center
    label.adjustsFontSizeToFitWidth = true
    label.minimumScaleFactor = 0.48
    label.baselineAdjustment = .alignCenters
    label.textColor = UIColor(cgColor: color)
    label.isUserInteractionEnabled = false
    return label
  }

  private final class CompassFace: UIView {
    private final class Hand: UIView {
      override func draw(_ rect: CGRect) {
        if let c = UIGraphicsGetCurrentContext() { Paint.needle(c, size: bounds.width) }
      }
    }

    private let hand = Hand()
    private let pulse = CAShapeLayer()
    var rematch = false {
      didSet { if oldValue != rematch { setNeedsDisplay() } }
    }
    private var unavailable = false
    private var bearing: CGFloat = 0

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      for view in [self, hand] {
        view.isOpaque = false
        view.contentMode = .redraw
        view.backgroundColor = .clear
      }
      addSubview(hand)
      layer.shadowColor = Paint.ink
      layer.shadowRadius = 6
      layer.shadowOffset = CGSize(width: 1, height: 5)
      layer.shadowOpacity = 0.45
      pulse.strokeColor = Paint.paper
      pulse.fillColor = nil
      pulse.opacity = 0
      pulse.lineWidth = 2.5
      layer.addSublayer(pulse)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
      if let c = UIGraphicsGetCurrentContext() {
        Paint.device(c, size: bounds.width, rematch: rematch)
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      hand.bounds = bounds
      hand.center = CGPoint(x: bounds.midX, y: bounds.midY)
      let d = bounds.width * 0.13
      pulse.bounds = CGRect(x: 0, y: 0, width: d, height: d)
      pulse.position = CGPoint(x: bounds.width * 155 / 208, y: bounds.height * 158 / 208)
      let lamp = UIBezierPath(ovalIn: pulse.bounds)
      if unavailable {
        lamp.move(to: CGPoint(x: d * 0.15, y: d * 0.85))
        lamp.addLine(to: CGPoint(x: d * 0.85, y: d * 0.15))
      }
      pulse.path = lamp.cgPath
    }

    func point(_ angle: CGFloat, animated: Bool) {
      let delta = atan2(sin(angle - bearing), cos(angle - bearing))
      let start = hand.layer.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat
      bearing += delta
      hand.transform = CGAffineTransform(rotationAngle: bearing)
      guard animated else {
        hand.layer.removeAllAnimations()
        return
      }
      let spin = CASpringAnimation(keyPath: "transform.rotation.z")
      let from = start ?? bearing - delta
      spin.fromValue = from
      spin.toValue = from + atan2(sin(bearing - from), cos(bearing - from))
      spin.mass = 0.4
      spin.damping = 6.7
      spin.stiffness = 125
      spin.duration = min(0.72, spin.settlingDuration)
      hand.layer.add(spin, forKey: "needle")
    }

    func signal(_ active: Bool, unreachable: Bool = false) {
      // Keep the lamp crossed out for the entire failed connection,
      // including while the printer waits for dismissal.
      if unavailable != unreachable {
        unavailable = unreachable
        pulse.opacity = unreachable ? 1 : 0
        pulse.strokeColor = unreachable ? Paint.lemon : Paint.paper
        setNeedsLayout()
      }
      guard active else {
        pulse.removeAllAnimations()
        return
      }
      if pulse.animation(forKey: "ping") != nil { return }
      let size = CABasicAnimation(keyPath: "transform.scale")
      size.fromValue = 0.55
      size.toValue = 2.5
      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [0, 1, 0]
      fade.keyTimes = [0, 0.2, 1]
      let ping = CAAnimationGroup()
      ping.animations = [size, fade]
      ping.duration = 0.86
      ping.repeatCount = .infinity
      pulse.add(ping, forKey: "ping")
    }
  }

  // Only the ribbon intercepts touches during a field call. The two lines
  // scroll behind its upper edge without disturbing the caller or prompt.
  private final class CallRibbon: UIButton {
    private let viewport = UIView()
    private var scroll: CGFloat = 0
    private let lines = [navCaption(Paint.paper), navCaption(Paint.paper)]
    private let arrow = UIImageView(
      image: UIImage(
        systemName: "chevron.down",
        withConfiguration: UIImage.SymbolConfiguration(weight: .black)))
    private var badge = false
    weak var model: MatchCall?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isOpaque = false
      contentMode = .redraw
      isAccessibilityElement = true
      accessibilityIdentifier = "Match Call dialogue"
      accessibilityHint = "Hold to read faster. Tap to continue."
      viewport.clipsToBounds = true
      viewport.isUserInteractionEnabled = false
      addSubview(viewport)
      for line in lines {
        line.textAlignment = .left
        viewport.addSubview(line)
      }
      arrow.contentMode = .scaleAspectFit
      arrow.tintColor = UIColor(cgColor: Paint.lemon)
      addSubview(arrow)
      layer.shadowColor = Paint.ink
      layer.shadowOpacity = 0.48
      layer.shadowRadius = 4
      layer.shadowOffset = CGSize(width: 0, height: 4)
      addAction(UIAction { [weak self] _ in self?.model?.press(true) }, for: .touchDown)
      addAction(
        UIAction { [weak self] _ in self?.model?.press(false) },
        for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityActivate() -> Bool {
      guard let model else { return false }
      model.press(true)
      model.press(false)
      return true
    }

    override func draw(_ rect: CGRect) {
      if let c = UIGraphicsGetCurrentContext() { Paint.ribbon(c, bounds) }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let h = bounds.height
      guard w > 54, h > 50 else { return }
      viewport.frame = MatchCallLayout.textWindow(in: bounds, badge: badge)
      let lineHeight = viewport.bounds.height / 2
      viewport.bounds.origin.y = lineHeight * scroll
      let font = min(UIFontMetrics.default.scaledValue(for: max(15, w / 23)), 21, lineHeight * 0.79)
      for (i, line) in lines.enumerated() {
        line.frame = CGRect(
          x: 0, y: CGFloat(i) * lineHeight, width: viewport.bounds.width, height: lineHeight)
        line.font = .systemFont(ofSize: font, weight: .semibold)
      }
      arrow.frame = CGRect(x: w - 33, y: h - 31, width: 14, height: 14)
    }

    func show(_ page: MatchCallPage, motion: Bool) {
      let offset = motion ? page.scroll : 0
      if badge != page.field || scroll != offset {
        badge = page.field
        scroll = offset
        setNeedsLayout()
      }
      let content = page.message.components(separatedBy: "\n")
      for (i, line) in lines.enumerated() {
        line.text = i < content.count ? content[i] : ""
        line.textColor = UIColor(cgColor: page.ringing ? Paint.lemon : Paint.paper)
      }
      let prompt = page.ringing ? (page.field ? "Incoming call, " : "Calling, ") + page.title : page.title
      accessibilityLabel = [prompt, page.message].filter { !$0.isEmpty }.joined(separator: ", ")
      accessibilityTraits = page.mode == NavGift && !page.ready ? .staticText : .button
      accessibilityHint = page.mode == NavGift ? nil : "Hold to read faster. Tap to continue."
      arrow.isHidden = !page.waiting
      if !motion || !page.waiting {
        arrow.layer.removeAnimation(forKey: "advance")
      } else if arrow.layer.animation(forKey: "advance") == nil {
        let bounce = CABasicAnimation(keyPath: "transform.translation.y")
        bounce.fromValue = -2
        bounce.toValue = 2
        bounce.autoreverses = true
        bounce.duration = 0.36
        bounce.repeatCount = .infinity
        arrow.layer.add(bounce, forKey: "advance")
      }
    }
  }

  final class MatchCallHUD: UIView {
    var swipeItems: [UIView] { buttons }
    private let shade = CAGradientLayer(), rose = CAShapeLayer(), sweep = CAShapeLayer()
    private let night = CAShapeLayer()
    private let dial = CompassFace(), speech = CallRibbon()
    private let heading = navCaption(Paint.lemon), detail = navCaption(Paint.foam)
    private let footer = navCaption(Paint.paper)
    private let buttons = (0...Int(MatchCallCapacity)).map { _ in StartRow() }
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    private var space = CGRect.zero
    private var powerSpace = CGRect.zero
    private var page: MatchCallPage?
    private weak var model: MatchCall?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      shade.colors = [Paint.teal, Paint.deep, Paint.ink]
      shade.startPoint = .zero
      shade.endPoint = CGPoint(x: 0.78, y: 0.94)
      layer.addSublayer(shade)
      for ring in [rose, sweep] {
        ring.fillColor = nil
        ring.strokeColor = Paint.foam
        ring.opacity = ring === rose ? 0.12 : 0.32
        ring.lineCap = .round
        layer.addSublayer(ring)
      }
      night.fillColor = Paint.lemon
      night.shadowColor = Paint.orange
      night.shadowRadius = 5
      night.shadowOpacity = 0.65
      night.shadowOffset = .zero
      layer.addSublayer(night)
      addSubview(speech)
      addSubview(dial)
      for label in [heading, detail, footer] { addSubview(label) }
      heading.isAccessibilityElement = true
      heading.accessibilityTraits = .header
      detail.isAccessibilityElement = false
      footer.font = .systemFont(ofSize: 15, weight: .semibold)
      detail.font = .systemFont(ofSize: 13, weight: .bold)
      for (i, button) in buttons.enumerated() {
        button.addAction(
          UIAction { [weak self] _ in
            guard let self, let page = self.page else { return }
            self.feedback.impactOccurred(intensity: 0.48)
            self.model?.select(i == page.rows.count ? -1 : i)
          }, for: .touchUpInside)
        addSubview(button)
      }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      subviews.contains { !$0.isHidden && $0.isUserInteractionEnabled && $0.frame.contains(point) }
    }

    override func accessibilityPerformEscape() -> Bool {
      guard let page, !page.closing else { return false }
      if page.back {
        model?.select(-1)
        return true
      }
      if page.mode == NavOptions, let i = page.rows.firstIndex(where: { $0.id == 2 }) {
        model?.select(i)
        return true
      }
      if page.mode == NavMain && !page.forced, let i = page.rows.firstIndex(where: { $0.id == 4 }) {
        model?.select(i)
        return true
      }
      return false
    }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.mode == .field ? available : layout.screen
      space = available.offsetBy(dx: -frame.minX, dy: -frame.minY)
      // Portrait gains height on the first field frame. Keep the dial
      // on its original pivot until the field has faded all the way in.
      powerSpace = space
      if layout.mode == .portrait {
        let classic = Layout(layout.screen.union(layout.deck), division: nil, classic: true)
        powerSpace = space.intersection(classic.screen)
      }
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard let page else { return }
      let plan = MatchCallLayout(page, in: page.returning ? powerSpace : space)
      shade.frame = bounds
      dial.frame = plan.dial
      speech.frame = plan.speech
      heading.frame = plan.title
      heading.textAlignment = page.field ? .left : .center
      heading.font = navHeadline(page.field ? 23 : 34)
      detail.frame = plan.detail
      footer.frame = plan.footer
      for (button, frame) in zip(buttons, plan.buttons) { button.frame = frame }
      guard !rose.isHidden, plan.dial.width > 0 else { return }
      // Instrument graduations radiate from the actual needle, even when
      // book mode places the list directly underneath the instrument.
      let r = plan.dial.width * 0.52
      if page.resting {
        night.position = dial.center
        night.path = Paint.night(r)
      }
      let marks = UIBezierPath()
      func polar(_ angle: CGFloat, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: cos(angle) * distance, y: sin(angle) * distance)
      }
      for scale: CGFloat in [1, 1.36, 1.97, 2.59] {
        marks.move(to: polar(0, r * scale))
        marks.addArc(
          withCenter: .zero, radius: r * scale, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
      }
      for i in 0..<72 {
        let a = CGFloat(i) * .pi / 36
        marks.move(to: polar(a, r * 1.09))
        marks.addLine(to: polar(a, r * (i % 6 == 0 ? 1.29 : 1.14)))
      }
      rose.position = dial.center
      rose.path = marks.cgPath
      rose.lineWidth = 1.3
      let echoes = UIBezierPath()
      for i in 0..<3 {
        let rad = r * (1.12 + CGFloat(i) * 0.24)
        let angle = CGFloat(i) * 0.12
        for a in [-1.05, CGFloat.pi - 1.05] {
          echoes.move(to: polar(a - angle, rad))
          echoes.addArc(
            withCenter: .zero, radius: rad, startAngle: a - angle,
            endAngle: a + 0.59 + angle, clockwise: true)
        }
      }
      sweep.lineWidth = min(5, r * 0.06)
      sweep.position = dial.center
      sweep.path = echoes.cgPath
    }

    private func configure(_ page: MatchCallPage) {
      shade.isHidden = page.field && !page.resting
      shade.opacity = page.resting ? 0.74 : 1
      rose.isHidden = shade.isHidden
      sweep.isHidden = shade.isHidden
      night.isHidden = !page.resting
      dial.rematch = page.showRematch
      dial.isHidden = page.mode == NavScriptMenu
      heading.isHidden = page.mode == NavScriptMenu || page.mode == NavPower || page.resting
      detail.isHidden = page.field || page.detail.isEmpty
      footer.isHidden = page.footnote.isEmpty
      speech.isHidden = !page.talking
      heading.text = page.mode == NavIncoming ? page.title + "   /   " + page.detail : page.title
      heading.accessibilityLabel = [page.title, page.detail].filter { !$0.isEmpty }.joined(
        separator: ", ")
      detail.text = page.detail
      footer.text = page.footnote
      for (i, button) in buttons.enumerated() {
        let back = i == page.rows.count && page.back
        button.isHidden = !page.rows.indices.contains(i) && !back
        guard !button.isHidden else { continue }
        if back {
          button.configure(title: "Back", symbol: "arrow.uturn.backward", selected: false)
          continue
        }
        let row = page.rows[i]
        let selected = page.cursor == i
        if page.mode == NavScriptMenu {
          button.configure(UInt8(row.id), trainer: row.label, selected: selected)
        } else {
          let symbol: String
          if page.mode == NavMain {
            symbol = ["map.fill", "chart.bar.fill", "phone.fill", "rosette", "power"][row.id]
          } else if page.mode == NavOptions {
            symbol = ["phone.fill", "person.text.rectangle.fill", "arrow.uturn.backward"][row.id]
          } else {
            switch row.id {
            case -2: symbol = "chevron.up"
            case -3: symbol = "chevron.down"
            default: symbol = row.contactSymbol
            }
          }
          button.configure(title: row.label, symbol: symbol, selected: selected)
        }
        button.accessibilityLabel = [row.label, row.role, row.rematch ? "Rematch available" : ""]
          .filter { !$0.isEmpty }.joined(separator: ", ")
        button.accessibilityHint =
          page.forced && page.mode == NavMain && row.id != 2
          ? "The tutorial requires Match Call." : nil
      }
    }

    private func enter(_ page: MatchCallPage, from origin: CGRect?) {
      for (i, button) in buttons.enumerated() where !button.isHidden {
        button.paint(after: Double(i) * 0.022)
      }
      if !dial.isHidden {
        // Carry the same instrument between views. Use the presentation
        // layer so a quick contact choice can interrupt the previous arc.
        if let origin, dial.bounds.width > 0 {
          let start = CGPoint(x: origin.midX, y: origin.midY)
          let path = UIBezierPath()
          path.move(to: start)
          path.addQuadCurve(
            to: dial.center,
            controlPoint: CGPoint(
              x: (start.x + dial.center.x) * 0.5, y: min(start.y, dial.center.y) - 12))
          let travel = CAKeyframeAnimation(keyPath: "position")
          travel.path = path.cgPath
          travel.duration = 0.31
          travel.timingFunction = CAMediaTimingFunction(name: .easeOut)
          dial.layer.add(travel, forKey: "travel")
        }
        let land = CAKeyframeAnimation(keyPath: "transform.scale")
        let scale = origin.map { $0.width / max(1, dial.bounds.width) } ?? 0.64
        land.values = [scale, 1.06, 0.98, 1]
        land.keyTimes = [0, 0.51, 0.84, 1]
        land.duration = 0.4
        dial.layer.add(land, forKey: "land")
      }
      if page.talking {
        let lift = CABasicAnimation(keyPath: "transform.translation.y")
        lift.fromValue = 13
        lift.toValue = 0
        lift.duration = 0.21
        lift.timingFunction = CAMediaTimingFunction(name: .easeOut)
        speech.layer.add(lift, forKey: "answer")
      }
      if !page.field && !page.returning {
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.68
        rose.add(draw, forKey: "trace")
        let scan = CABasicAnimation(keyPath: "transform.rotation.z")
        scan.fromValue = 0
        scan.toValue = 2 * CGFloat.pi
        scan.duration = page.talking ? 5 : 18
        scan.repeatCount = .infinity
        sweep.add(scan, forKey: "scan")
      }
    }

    // The menu is still allocated while the device switches off. Let the
    // paint recede around the instrument, keeping its position for the
    // handoff to the loader. These decorative fades never gate input.
    private func dimMenu(_ closing: Bool, motion: Bool) {
      for view: UIView in buttons + [heading, detail, footer] {
        view.layer.removeAnimation(forKey: "power")
        view.alpha = closing ? 0 : 1
        if closing && motion && !view.isHidden {
          let fade = CABasicAnimation(keyPath: "opacity")
          fade.fromValue = 1
          fade.toValue = 0
          fade.duration = 0.17
          view.layer.add(fade, forKey: "power")
        }
      }
    }

    func update(_ model: MatchCall?) {
      self.model = model
      speech.model = model
      let previous = page
      guard let next = model?.page else {
        guard previous != nil else { return }
        page = nil
        isHidden = true
        dial.signal(false)
        sweep.removeAllAnimations()
        layer.removeAnimation(forKey: "disconnect")
        layer.opacity = 1
        return
      }
      guard next != previous else { return }
      page = next
      let motion = !UIAccessibility.isReduceMotionEnabled
      if next.mode == NavIncoming && next.closing {
        if previous?.mode == NavIncoming && !isHidden {
          isUserInteractionEnabled = false
          accessibilityElementsHidden = true
          dial.signal(false)
          layer.opacity = 0
          if motion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.16
            layer.add(fade, forKey: "disconnect")
          }
        } else {
          isHidden = true
        }
        return
      }
      isHidden = false
      isUserInteractionEnabled = !next.closing
      accessibilityElementsHidden = next.closing
      layer.removeAnimation(forKey: "disconnect")
      layer.opacity = Float(next.opacity)
      let changed =
        previous?.mode != next.mode || previous?.rows != next.rows
        || previous?.resting != next.resting || previous?.returning != next.returning
        || (previous?.closing == true && !next.closing)
      let moved = changed || (!next.rows.isEmpty && previous?.cursor != next.cursor)
      if moved || (next.mode == NavIncoming && previous?.detail != next.detail) {
        let origin =
          !next.field && previous?.field == false
          ? dial.layer.presentation()?.frame ?? dial.frame : nil
        if changed {
          for button in buttons where button.isTracking { button.cancelTracking(with: nil) }
        }
        configure(next)
        if changed {
          dial.layer.removeAllAnimations()
          setNeedsLayout()
          layoutIfNeeded()
          if !next.returning { sweep.removeAllAnimations() }
          if motion && !next.resting && (!next.returning || origin != nil) {
            enter(next, from: origin)
          }
          if UIAccessibility.isVoiceOverRunning && next.mode != NavPower && !next.closing {
            UIAccessibility.post(
              notification: .layoutChanged, argument: heading.isHidden ? buttons.first : heading)
          }
        }
      }
      if changed || previous?.closing != next.closing {
        dimMenu(next.mode == NavMain && next.closing, motion: motion && !changed)
      }
      if next.resting {
        let turn = motion ? next.restAngle : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        night.setAffineTransform(CGAffineTransform(rotationAngle: turn))
        dial.point(0.48 + turn, animated: false)
        dial.signal(false)
        CATransaction.commit()
        return
      }
      if next.talking { speech.show(next, motion: motion) }
      if moved || previous?.ringing != next.ringing {
        let row = next.rows.isEmpty ? 0 : next.cursor
        let angle: CGFloat = next.ringing ? -0.78 : 0.48 + CGFloat(row) * 0.87
        dial.point(next.returning ? 0 : angle, animated: motion && (!next.returning || previous != nil))
      }
      dial.signal(motion && next.transmitting, unreachable: next.unreachable)
      let received = next.mode == NavGift && !next.ready && previous?.ready != false
      if (received || (next.waiting && previous?.waiting != true)) && next.talking
        && UIAccessibility.isVoiceOverRunning
      {
        UIAccessibility.post(notification: .announcement, argument: speech.accessibilityLabel)
      }
    }
  }
#endif
