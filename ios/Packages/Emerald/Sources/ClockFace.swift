import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

// Preview the exact touch position immediately. Only directional input moves
// the cartridge hands. A may be queued, but can't confirm a previewed value.
final class BedroomClock {
  enum Action { case adjust, accept, cancel, close }
  private(set) var state: BedroomClockState?
  private(set) var goal: Int?
  private var intent: Action?
  private var budget = 0
  private var journey = 0
  var actual: Int { Int(state?.hour ?? 0) * 60 + Int(state?.minute ?? 0) }
  var minutes: Int { goal ?? actual }
  var pending: Bool { intent == .adjust && goal != nil }
  static func wrap(_ time: Int) -> Int { (time % 1440 + 1440) % 1440 }

  private var remaining: Int {
    let d = abs(minutes - actual)
    return min(d, 1440 - d)
  }
  var progress: Int {
    guard pending, journey > 0 else { return 0 }
    return max(1, (journey - remaining) * 32 / journey)
  }

  func reset() {
    state = nil
    cancel()
  }
  private func cancel() {
    goal = nil
    intent = nil
    budget = 0
  }
  func sample() {
    var s = BedroomClockState()
    guard bedroomClockRead(&s) else {
      reset()
      return
    }
    if state?.mode != s.mode || !s.ready { cancel() }
    state = s
    if goal == actual && !s.moving { goal = nil }
  }
  func turn(to value: Int) {
    guard let state, state.ready, state.mode == BedroomClockEdit else { return }
    goal = Self.wrap(value)
    intent = nil
    budget = 1900
  }
  func request(_ action: Action) {
    guard let state, state.ready else { return }
    if action == .adjust && intent != action { journey = remaining }
    intent = action
    budget = max(budget, 24)
  }

  private func next(_ s: BedroomClockState) -> Int32 {
    if s.mode == BedroomClockEdit, let goal {
      let delta = Self.wrap(goal - actual)
      return delta == 0 ? 0 : delta <= 720 ? 16 : 32
    }
    guard let intent, s.held & 0xf3 == 0 else { return 0 }
    switch (s.mode, intent) {
    case (BedroomClockEdit, .adjust):
      if s.moving { return 0 }
      self.intent = nil
      return 1
    case (BedroomClockConfirm, .accept):
      if s.cursor == 1 { return 64 }
      self.intent = nil
      return 1
    case (BedroomClockConfirm, .cancel), (BedroomClockView, .close):
      self.intent = nil
      return 2
    default:
      cancel()
      return 0
    }
  }

  // The dial is a controller. It can preview any minute immediately but it
  // never advances the cartridge or acknowledges a time it hasn't observed.
  func input(_ pad: Pad) -> Int32? {
    guard pad.keys | pad.taps | pad.digital == 0, let state, state.ready, budget > 0 else {
      cancel()
      return nil
    }
    guard goal != nil || intent != nil else { return nil }
    budget -= 1
    return next(state)
  }
}

private struct Dial {
  let center: CGPoint
  let radius: CGFloat
  let time, leading, primary, label: CGRect
  init(area: CGRect) {
    let wide = area.width > area.height * 1.2 && area.width >= 300
    let w = area.width
    let h = area.height
    let diameter = max(80, min(418, wide ? min(h - 18, w * 0.54, w - 174) : min(w - 20, h - 151)))
    radius = diameter / 2
    let panelWidth = min(343, wide ? w - diameter - 34 : w - 24)
    let groupWidth = diameter + 14 + panelWidth
    let centerX = wide ? area.midX - groupWidth / 2 + radius : area.midX
    let panelHeight = wide ? min(212, h - 16) : min(179, h - diameter - 14)
    let centerY = wide ? area.midY : area.midY - panelHeight / 2 - 5
    center = CGPoint(x: centerX, y: centerY)
    let y = wide ? area.midY - panelHeight / 2 : centerY + radius + 8
    let x = wide ? centerX + radius + 14 : area.midX - panelWidth / 2
    let actionHeight = min(54, max(44, panelHeight * 0.3))
    let split = panelWidth * 0.418
    let actionY = y + panelHeight - actionHeight
    leading = CGRect(x: x, y: actionY, width: split - 4, height: actionHeight)
    primary = CGRect(
      x: x + split + 4, y: actionY, width: panelWidth - split - 4, height: actionHeight)
    let titleHeight = min(35, panelHeight * 0.213)
    label = CGRect(x: x, y: y, width: panelWidth, height: titleHeight)
    time = CGRect(
      x: x, y: y + titleHeight, width: panelWidth, height: actionY - y - titleHeight - 4)
  }
  var digitWidth: CGFloat { min(126, time.width - 62, time.height * 2.26) }
  var chip: CGRect {
    CGRect(x: time.midX + digitWidth / 2 - 17, y: time.midY - 16, width: 46, height: 32)
  }
  func point(_ value: CGFloat, at distance: CGFloat) -> CGPoint {
    CGPoint(
      x: center.x + sin(value * 2 * CGFloat.pi) * radius * distance,
      y: center.y - cos(value * 2 * CGFloat.pi) * radius * distance)
  }
  func distance(_ p: CGPoint) -> CGFloat { hypot(p.x - center.x, p.y - center.y) / radius }
  func angle(_ p: CGPoint) -> CGFloat { atan2(p.x - center.x, center.y - p.y) / (2 * CGFloat.pi) }
  func grabsHour(_ p: CGPoint, minutes: Int) -> Bool {
    let hour = point(CGFloat(minutes) / 720, at: 0.47)
    let minute = point(CGFloat(minutes) / 60, at: 0.76)
    let dh = hypot(p.x - hour.x, p.y - hour.y)
    let dm = hypot(p.x - minute.x, p.y - minute.y)
    if min(dh, dm) < max(21, radius * 0.23) { return dh < dm }
    return distance(p) < 0.59
  }
  // Preserve the fraction already swept by a grabbed hour hand. Touching
  // it at e.g. 10:55 should not immediately push it forward to 11:55.
  func hourOffset(_ p: CGPoint, minutes: Int) -> CGFloat {
    let tip = point(CGFloat(minutes) / 720, at: 0.47)
    guard hypot(p.x - tip.x, p.y - tip.y) < max(15, radius * 0.17) else { return 0 }
    return angle(p) - CGFloat(minutes / 60) / 12
  }
  // Going through twelve advances the hour or changes AM/PM naturally.
  func value(_ p: CGPoint, from base: Int, hour: Bool, offset: CGFloat = 0) -> Int {
    let count = hour ? 12 : 60
    let current = hour ? base / 60 : base
    var delta = (Int(((angle(p) - offset) * CGFloat(count)).rounded()) - current) % count
    if delta > count / 2 { delta -= count }
    if delta < -count / 2 { delta += count }
    return BedroomClock.wrap(base + delta * (hour ? 60 : 1))
  }
}

private struct ClockPlate: Equatable {
  let mode: BedroomClockMode
  let minutes: Int
  let cursor: Int32
  let ready, pending: Bool
  let progress: Int
  let opacity: CGFloat
  init?(_ input: BedroomClock?) {
    guard let input, let s = input.state else { return nil }
    mode = s.mode
    minutes = input.minutes
    cursor = s.cursor
    ready = s.ready
    pending = input.pending
    progress = input.progress
    opacity = CGFloat(s.opacity)
  }
  var display: String { String(format: "%d:%02d", (minutes / 60 + 11) % 12 + 1, minutes % 60) }
  var meridian: String { minutes < 720 ? "AM" : "PM" }
  var title: String {
    switch mode {
    case BedroomClockEdit: return pending ? "Setting hands…" : "Turn the hands"
    case BedroomClockConfirm: return cartridgeText(0x085e_fac6)
    default: return "Bedroom clock"
    }
  }
  var left: String { mode == BedroomClockEdit ? "Now" : "Back" }
  var right: String {
    mode == BedroomClockView ? "Close" : mode == BedroomClockEdit ? "Confirm" : "Yes"
  }
}

private struct ClockInk {
  let c: CGContext, bounds: CGRect, dial: Dial, plate: ClockPlate
  var pressed = -1
  private func color(_ code: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
      red: CGFloat(code >> 16 & 255) / 255, green: CGFloat(code >> 8 & 255) / 255,
      blue: CGFloat(code & 255) / 255, alpha: alpha)
  }
  private func gradient(_ box: CGRect, _ colors: [Int], radius: CGFloat = 0) {
    c.saveGState()
    c.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
    c.clip()
    let ramp = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map { color($0) } as CFArray,
      locations: nil)!
    c.drawLinearGradient(
      ramp, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY),
      options: [])
    c.restoreGState()
  }
  func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ paint: Int, _ alpha: CGFloat = 1) {
    c.setFillColor(color(paint, alpha))
    c.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
  }
  func text(
    _ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ paint: Int,
    _ width: CGFloat = 500, _ family: String = "AvenirNext-Bold"
  ) {
    let font = CTFontCreateWithName(family as CFString, size, nil)
    let att: NSAttributedString = NSAttributedString(
      string: value,
      attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(paint),
      ])
    let line = CTLineCreateWithAttributedString(att)
    let b = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
    let k = min(1, width / max(1, b.width))
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.scaleBy(x: k, y: -k)
    c.textMatrix = .identity
    c.textPosition = CGPoint(x: -b.midX, y: -b.midY)
    CTLineDraw(line, c)
    c.restoreGState()
  }
  private func face() {
    c.saveGState()
    c.translateBy(x: dial.center.x, y: dial.center.y)
    let k = dial.radius / 160
    c.scaleBy(x: k, y: k)
    func enamel(_ r: CGFloat, _ colors: [Int]) {
      gradient(CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), colors, radius: r)
    }
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: 9 * k), blur: 16 * k, color: color(0x001126, 0.63))
    circle(0, 0, 158, 0x092739)
    c.restoreGState()
    enamel(158, [0xfff0bb, 0xae7947, 0xffda85, 0x9e6040])
    enamel(154, [0x44878a, 0x1c485b, 0x0f354d, 0x17706d])
    enamel(145, [0x0b263e, 0xbdf7dd])
    enamel(142, [0xffe9a8, 0xc6843f, 0xffefbf])
    enamel(138, [0xd2bd91, 0xffefc9, 0xfff9dc])
    enamel(134, [0xfff4d8, 0xfffae8, 0xffe6af])
    if plate.mode == BedroomClockMount {
      c.restoreGState()
      return
    }
    let day = (360..<1080).contains(plate.minutes)
    let dusk = (300..<420).contains(plate.minutes) || (1020..<1140).contains(plate.minutes)
    let night = !day && !dusk
    enamel(88, [0xdcb061, 0xfff3c9, 0xba7f4e])
    enamel(
      85,
      night
        ? [0x13275b, 0x2f5995, 0x6facae]
        : dusk ? [0xb57591, 0xffac6d, 0xfff2ac] : [0x5abfd4, 0xacf0ee, 0xfff2bd])
    c.saveGState()
    c.addEllipse(in: CGRect(x: -85, y: -85, width: 170, height: 170))
    c.clip()
    let orbit = CGFloat(plate.minutes - (night ? 1080 : 360)) * .pi / 720
    let dx = -58 * cos(orbit)
    let dy = -16 - 39 * abs(sin(orbit))
    if night {
      for i in 0..<38 {
        let x = CGFloat((i * 39 + i * i * 3) % 161 - 80)
        let y = CGFloat((i * 11 + i * i * 29) % 83 - 84)
        if hypot(x - dx, y - dy) > 16 { circle(x, y, i % 5 == 0 ? 1.3 : 0.65, 0xfff9dd, 0.9) }
      }
      c.setFillColor(color(0xfff7c7))
      c.addArc(
        center: CGPoint(x: dx, y: dy), radius: 14, startAngle: -1.67, endAngle: 0.69,
        clockwise: true)
      c.addCurve(
        to: CGPoint(x: dx - 1.4, y: dy - 13.9),
        control1: CGPoint(x: dx - 4, y: dy + 9.5), control2: CGPoint(x: dx - 10, y: dy - 7))
      c.fillPath()
    } else {
      circle(dx, dy, 28, 0xffebaa, 0.29)
      circle(dx, dy, 20, 0xffefab, 0.38)
      circle(dx, dy, 15, 0xfffaac)
      for (x, y) in [(-59, -35), (-22, -22), (34, -40), (67, -29)] as [(CGFloat, CGFloat)] {
        c.setFillColor(color(0xffffff, 0.68))
        c.addEllipse(in: CGRect(x: x - 21, y: y, width: 43, height: 4))
        c.addEllipse(in: CGRect(x: x - 12, y: y - 3, width: 16, height: 6))
        c.addEllipse(in: CGRect(x: x - 5, y: y - 6, width: 14, height: 9))
        c.fillPath()
      }
    }
    // A little alpine lake, with a moving reflection of the sun or moon.
    func silhouette(_ paint: Int, _ xy: [(CGFloat, CGFloat)]) {
      c.setFillColor(color(paint))
      c.addLines(between: xy.map { CGPoint(x: $0.0, y: $0.1) })
      c.fillPath()
    }
    silhouette(
      night ? 0x5379a2 : dusk ? 0xb7838a : 0x80c7bf,
      [
        (-90, 36), (-90, -18), (-72, -14), (-50, 4), (-19, -16), (-8, -6), (6, -13), (17, -1),
        (36, -23), (53, -7), (60, -12), (90, 4), (90, 36),
      ])
    silhouette(
      night ? 0x385782 : dusk ? 0x926983 : 0x53969a,
      [
        (-90, 34), (-90, -3), (-67, 7), (-45, -10), (-14, 16), (-2, 7), (13, 14), (36, -23),
        (32, -6), (54, 8), (90, -12), (90, 34),
      ])
    silhouette(
      night ? 0xa6bddd : 0xfffaeb,
      [(25, -10), (36, -23), (46, -14), (40, -16), (40, -12), (35, -17), (29, -11), (30, -14)])
    gradient(
      CGRect(x: -87, y: 28, width: 174, height: 58),
      night ? [0x5585b7, 0x172d64] : dusk ? [0xffc578, 0x6e668c] : [0x8ee7df, 0x368d9b])
    for i in 0..<16 {
      let x = dx + CGFloat(i * 11 % 17 - 8)
      let w = CGFloat(5 + i * 13 % 26)
      c.setFillColor(color(0xfff9bc, 0.7 - CGFloat(i) * 0.04))
      c.fillEllipse(in: CGRect(x: x - w / 2, y: CGFloat(29 + 3 * i), width: w, height: 1.6))
    }
    let trees = night ? 0x173452 : dusk ? 0x494763 : 0x1e6769
    silhouette(trees, [(-90, 86), (-90, 7), (-53, 30), (-64, 34), (-13, 57), (-70, 62), (33, 86)])
    silhouette(
      trees, [(90, 86), (90, 0), (63, 14), (18, 39), (68, 42), (19, 57), (50, 63), (-4, 87)])
    for (x, y, h) in [
      (-74, 29, 38), (-62, 37, 45), (-49, 44, 29), (-30, 54, 18), (69, 37, 46), (53, 38, 23),
      (40, 34, 15), (60, 58, 33),
    ] as [(CGFloat, CGFloat, CGFloat)] {
      for i in 0..<3 {
        let w = h * (0.14 + CGFloat(i) * 0.036)
        let v = y - h * (1 - CGFloat(i) * 0.25)
        silhouette(trees, [(x, v), (x - w, v + h * 0.48), (x + w, v + h * 0.48)])
      }
    }
    c.restoreGState()
    for i in 0..<60 {
      let a = CGFloat(i) * CGFloat.pi / 30
      c.saveGState()
      c.rotate(by: a)
      c.setFillColor(color(i % 5 == 0 ? 0x144658 : 0x9e7b5a))
      c.fill(
        CGRect(
          x: i % 5 == 0 ? -1.9 : -0.72, y: -132, width: i % 5 == 0 ? 3.8 : 1.44,
          height: i % 5 == 0 ? 8 : 4))
      c.restoreGState()
      if i % 5 == 0 {
        text(String(i == 0 ? 12 : i / 5), 109 * sin(a), -109 * cos(a), 21, 0x153e51, 30)
      }
    }
    for i in 0..<4 {
      let a = CGFloat(i) * CGFloat.pi / 2 + CGFloat.pi / 4
      circle(149 * sin(a), 149 * cos(a), 3.3, 0x0e2a3c)
      circle(149 * sin(a), 149 * cos(a) - 0.6, 2.1, 0xf4c26c)
    }
    if plate.pending {
      c.setStrokeColor(color(0x88ffc3))
      c.setLineCap(.round)
      c.setLineWidth(4)
      c.addArc(
        center: .zero, radius: 149, startAngle: -.pi / 2,
        endAngle: -.pi / 2 + .pi * CGFloat(plate.progress) / 16, clockwise: false)
      c.strokePath()
    }
    func hand(_ angle: CGFloat, _ length: CGFloat, _ width: CGFloat, _ fill: Int, _ rim: Int) {
      c.saveGState()
      c.rotate(by: angle)
      c.move(to: CGPoint(x: 0, y: -length))
      c.addLine(to: CGPoint(x: -width, y: -length + 13))
      c.addLine(to: CGPoint(x: -width * 0.52, y: 14))
      c.addLine(to: CGPoint(x: 0, y: 22))
      c.addLine(to: CGPoint(x: width * 0.52, y: 14))
      c.addLine(to: CGPoint(x: width, y: -length + 13))
      c.closePath()
      c.setShadow(offset: CGSize(width: 0, height: 2), blur: 2, color: color(0x0c2638, 0.38))
      c.setStrokeColor(color(rim))
      c.setLineWidth(1.6)
      c.setFillColor(color(fill))
      c.drawPath(using: .fillStroke)
      circle(0, 12 - length, width * 0.46, rim)
      c.restoreGState()
    }
    hand(CGFloat(plate.minutes) * CGFloat.pi / 360, 79, 7.9, 0x132e46, 0xffecaf)
    hand(CGFloat(plate.minutes) * CGFloat.pi / 30, 122, 5.5, 0xd64036, 0xfff4c9)
    circle(0, 0, 12, 0x172944)
    enamel(9, [0xffebb3, 0xd68835])
    circle(0, 0, 4.5, 0x15344b)
    c.restoreGState()
  }
  func draw() {
    gradient(bounds, [0x0a243c, 0x14626c, 0x0c3b4d])
    let r = max(bounds.width, bounds.height)
    for i in 0..<6 {
      circle(bounds.minX, bounds.minY, r * (0.35 + CGFloat(i) * 0.12), 0x4ce9d2, 0.045)
      circle(bounds.maxX, bounds.maxY, r * (0.33 + CGFloat(i) * 0.12), 0x091e3c, 0.058)
    }
    for i in 0..<19 {
      let x = bounds.width * CGFloat((i * 79) % 101) / 101
      let y = bounds.height * CGFloat((i * 47) % 97) / 97
      circle(x, y, i % 2 == 0 ? 2 : 1.2, 0xacf6e2, 0.31)
    }
    face()
    defer {
      if plate.opacity < 1 {
        c.setFillColor(color(0x071524, 1 - plate.opacity))
        c.fill(bounds)
      }
    }
    guard plate.mode != BedroomClockMount else { return }
    let l = dial.label
    let t = dial.time
    text(plate.title, l.midX, l.midY, min(19, l.height * 0.68), 0xfff3d2, l.width - 4)
    text(
      plate.display, t.midX - 29, t.midY, min(48, t.height * 0.86), 0xffffff, dial.digitWidth,
      "AvenirNext-DemiBold")
    let chip = dial.chip.offsetBy(dx: 0, dy: pressed == 2 ? 2 : 0)
    gradient(
      chip, plate.mode == BedroomClockEdit ? [0xc4ffdf, 0x7ce2c9] : [0xfde6a4, 0xffc370], radius: 12
    )
    text(plate.meridian, chip.midX, chip.midY, 15, 0x143243)
    func button(_ rect: CGRect, _ title: String, _ index: Int, _ selected: Bool) {
      let down = pressed == index
      let box = rect.insetBy(dx: 1, dy: 2).offsetBy(dx: 0, dy: down ? 3 : 0)
      let corner = box.height * 0.42
      gradient(box.offsetBy(dx: 0, dy: down ? 0 : 4), [0x0d263d, 0x071e2e], radius: corner)
      gradient(box, selected ? [0xfff5ca, 0xf5c66e] : [0x488282, 0x225366], radius: corner)
      c.setLineWidth(1)
      c.setStrokeColor(color(selected ? 0xfff9df : 0x81c3bb))
      c.addPath(CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil))
      c.strokePath()
      text(title, box.midX, box.midY, 17, selected ? 0x192d41 : 0xf6fff2, box.width - 12)
    }
    if plate.mode == BedroomClockView {
      button(dial.primary.union(dial.leading), plate.right, 1, true)
    } else {
      button(dial.leading, plate.left, 0, plate.cursor == 1)
      button(dial.primary, plate.right, 1, plate.cursor != 1)
    }
  }
}

#if canImport(UIKit)
  private final class ClockCanvas: UIView {
    var ink: ((CGContext) -> Void)?
    override func draw(_ rect: CGRect) {
      if let c = UIGraphicsGetCurrentContext() { ink?(c) }
    }
  }

  private final class ClockHand: UIAccessibilityElement {
    var adjust: ((Int) -> Void)?
    override func accessibilityIncrement() { adjust?(1) }
    override func accessibilityDecrement() { adjust?(-1) }
  }

  final class ClockHUD: UIView {
    var swipeItems: [UIView] { [right, left] }
    private let canvas = ClockCanvas()
    private var dial: Dial?
    private var shown: ClockPlate?
    private var selected = -1
    private weak var clock: BedroomClock?
    private var hour = false
    private var grab: CGFloat = 0
    private lazy var hourHand = ClockHand(accessibilityContainer: self)
    private lazy var minuteHand = ClockHand(accessibilityContainer: self)
    private lazy var reading = UIAccessibilityElement(accessibilityContainer: self)
    private let feedback = UISelectionFeedbackGenerator()
    private let left = UIButton(type: .custom), right = UIButton(type: .custom),
      meridian = UIButton(type: .custom)
    func install(in parent: UIView, controls: Controls) {
      isHidden = true
      canvas.isHidden = true
      canvas.isUserInteractionEnabled = false
      canvas.contentMode = .redraw
      canvas.ink = { [weak self] c in
        guard let self, let dial, let shown else { return }
        ClockInk(c: c, bounds: self.bounds, dial: dial, plate: shown, pressed: self.selected).draw()
      }
      parent.insertSubview(canvas, belowSubview: controls)
      parent.addSubview(self)
      for (i, hand) in [hourHand, minuteHand].enumerated() {
        hand.accessibilityLabel = i == 0 ? "Hours" : "Minutes"
        hand.accessibilityTraits = .adjustable
        hand.adjust = { [weak self] step in
          guard let self, let clock = self.clock else { return }
          clock.turn(to: clock.minutes + step * (i == 0 ? 60 : 1))
          self.update(clock)
        }
      }
      for (i, button) in [left, right, meridian].enumerated() {
        button.accessibilityIdentifier = ["ClockAlternate", "ClockConfirm", "ClockMeridian"][i]
        addSubview(button)
        button.addAction(
          UIAction { [weak self] _ in
            self?.selected = i
            self?.canvas.setNeedsDisplay()
          }, for: .touchDown)
        button.addAction(UIAction { [weak self] _ in self?.select(i) }, for: .touchUpInside)
        button.addAction(
          UIAction { [weak self] _ in
            self?.selected = -1
            self?.canvas.setNeedsDisplay()
          }, for: [.touchCancel, .touchUpOutside])
      }
    }
    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.screen
      canvas.frame = layout.screen
      canvas.contentScaleFactor = min(
        window?.screen.scale ?? 2, sqrt(1_500_000 / max(1, frame.width * frame.height)))
      dial = Dial(area: available.offsetBy(dx: -frame.minX, dy: -frame.minY))
      shown = nil
      update(clock)
    }
    func update(_ input: BedroomClock?) {
      guard let dial, let plate = ClockPlate(input) else {
        clock = nil
        shown = nil
        isHidden = true
        canvas.isHidden = true
        selected = -1
        return
      }
      clock = input
      if shown == plate { return }
      let changed = shown?.mode != plate.mode
      shown = plate
      isHidden = false
      canvas.isHidden = false
      isUserInteractionEnabled = plate.ready
      accessibilityElementsHidden = plate.mode == BedroomClockMount
      canvas.setNeedsDisplay()
      guard plate.mode != BedroomClockMount else { return }
      left.frame = dial.leading
      right.frame = plate.mode == BedroomClockView ? dial.primary.union(dial.leading) : dial.primary
      meridian.frame = dial.chip.insetBy(dx: -2, dy: -6)
      left.isHidden = plate.mode == BedroomClockView
      meridian.isHidden = plate.mode != BedroomClockEdit
      left.accessibilityLabel = plate.left
      right.accessibilityLabel = plate.right
      let spoken = plate.display + " " + plate.meridian
      meridian.accessibilityLabel = plate.meridian + ", switch AM or PM"
      hourHand.accessibilityValue = spoken
      minuteHand.accessibilityValue = spoken
      reading.accessibilityLabel = plate.title + " " + spoken
      if changed {
        let x = dial.center.x
        let y = dial.center.y
        let r = dial.radius
        hourHand.accessibilityFrameInContainerSpace = CGRect(
          x: x - r, y: y - r, width: r, height: 2 * r)
        minuteHand.accessibilityFrameInContainerSpace = CGRect(
          x: x, y: y - r, width: r, height: 2 * r)
        reading.accessibilityFrameInContainerSpace = dial.label.union(dial.time)
        switch plate.mode {
        case BedroomClockEdit:
          accessibilityElements = [hourHand, minuteHand, meridian, left, right]
        case BedroomClockConfirm: accessibilityElements = [reading, left, right]
        default: accessibilityElements = [reading, right]
        }
      }
    }
    private func select(_ index: Int) {
      selected = -1
      canvas.setNeedsDisplay()
      guard let clock, let shown else { return }
      feedback.selectionChanged()
      switch shown.mode {
      case BedroomClockEdit:
        if index == 2 {
          clock.turn(to: clock.minutes + 720)
        } else if index == 0 {
          let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
          clock.turn(to: (now.hour ?? 0) * 60 + (now.minute ?? 0))
        } else {
          clock.request(.adjust)
        }
      case BedroomClockConfirm: clock.request(index == 0 ? .cancel : .accept)
      default: clock.request(.close)
      }
      update(clock)
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      if [left, right, meridian].contains(where: { !$0.isHidden && $0.frame.contains(point) }) {
        return true
      }
      return shown?.mode == BedroomClockEdit && (dial?.distance(point) ?? 2) < 1.04
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
      guard let p = touches.first?.location(in: self), let dial, let clock else { return }
      hour = dial.grabsHour(p, minutes: clock.minutes)
      grab = hour ? dial.hourOffset(p, minutes: clock.minutes) : 0
      turn(p)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
      if let p = touches.first?.location(in: self) { turn(p) }
    }
    private func turn(_ p: CGPoint) {
      guard let dial, let clock, dial.distance(p) > 0.16 else { return }
      let t = dial.value(p, from: clock.minutes, hour: hour, offset: grab)
      if t != clock.minutes {
        if hour || t / 5 != clock.minutes / 5 { feedback.selectionChanged() }
        clock.turn(to: t)
        update(clock)
      }
    }
  }
#endif
