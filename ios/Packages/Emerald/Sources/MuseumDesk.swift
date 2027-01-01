import CoreGraphics
import CoreText
import Foundation

#if canImport(UIKit)
  import UIKit
#endif

private func deskString<T>(_ field: T) -> String {
  withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
}

struct FieldMoney: Equatable {
  let title: String
  let amount: Int
  init(_ state: FieldMoneyState) {
    title = deskString(state.title)
    amount = Int(state.amount)
  }

  var display: String {
    "₽" + amount.formatted(.number.locale(Locale(identifier: "en_US")))
  }
}

// The regular field reader deliberately rejects extra windows. Keep its
// DialoguePage and press/select semantics, with the desk as the sole panel
// owner until the last money tile has gone. Only Session steps the core.
final class MuseumDesk {
  struct Page: Equatable {
    let money: FieldMoney
    let fee: Int
    let message: String
    let dialogue: DialoguePage
    let answers: [String]
    let speaking: Bool
    var text: String { dialogue.text }
    var waiting: Bool { dialogue.waiting }
    var choice: Int32 { dialogue.choice }
  }

  private(set) var page: Page?
  var visible: Bool { page != nil }
  private(set) var ready = false
  private var held: UInt16 = 0
  private var pressed = false, tapped = false
  private var target: Int32?
  private var remaining = 0

  func sample() {
    var state = MuseumDeskState()
    guard museumDeskRead(&state) else {
      if visible { reset() }
      return
    }
    let message = deskString(state.message)
    let dialogue = DialoguePage(
      text: String(message.prefix(Int(state.revealed))), waiting: state.waiting,
      choice: state.choice, menu: 0)
    if page?.message != message || page?.speaking != state.speaking
      || (page?.choice == -1) != (state.choice == -1)
    {
      cancel()
    }
    // Speeding through prose must never acknowledge a page or pay a fee.
    if state.waiting && page?.waiting != true { pressed = false }
    ready = state.ready
    held = state.held
    page = Page(
      money: FieldMoney(state.money), fee: Int(state.fee), message: message, dialogue: dialogue,
      answers: deskString(state.answers).split(separator: " ").map(String.init),
      speaking: state.speaking)
  }

  private func cancel() {
    pressed = false
    tapped = false
    target = nil
    remaining = 0
  }

  func reset() {
    cancel()
    page = nil
    ready = false
    held = 0
  }

  func press(_ down: Bool) {
    pressed = down && page?.speaking == true
    if pressed { tapped = true }
  }

  @discardableResult
  func select(_ index: Int32) -> Bool {
    guard let page, page.choice >= 0, page.answers.indices.contains(Int(index)),
      target == nil
    else { return false }
    target = index
    remaining = 24
    return true
  }

  func input(_ pad: Pad) -> Pad {
    guard let page, pad.keys == 0, pad.taps == 0, pad.digital == 0 else {
      cancel()
      return pad
    }
    var next = pad
    if let target {
      guard remaining > 0, page.choice >= 0 else {
        cancel()
        return pad
      }
      remaining -= 1
      // Wait through the five-tick guard and a sampled key-up after
      // moving the live cursor. Never guess which option will be selected.
      guard ready, held == 0 else { return pad }
      if page.choice != target {
        next.taps = target < page.choice ? 64 : 128
      } else {
        next.taps = 1
        cancel()
      }
    } else if page.speaking && (pressed || tapped) {
      // End-of-text precedes WaitButton. Keep a quick tap through that
      // gap and release A after a fast read before delivering the edge.
      if page.text == page.message && (!page.waiting || held & 1 != 0) { return pad }
      next.taps = 1
      tapped = false
      if page.waiting { pressed = false }
    }
    return next
  }
}

// Coordinates are local to the usable part of the field. In a shallow
// pane stack responses down the right edge, leaving the trainer in view.
private struct DeskLayout {
  let wallet, speech: CGRect
  let buttons: [CGRect]

  init(_ size: CGSize) {
    let w = min(620, size.width - 12)
    let x = (size.width - w) / 2
    let h = size.height
    let compact = h < 380
    let band = min(max(84, h * 0.29), w < 380 ? 104 : 96)
    let bottom = h - (compact ? 5 : 10)
    speech = CGRect(x: x, y: bottom - band, width: w, height: band)
    let width = min(152, w * (compact ? 0.37 : 0.44))
    let height = compact ? min(56, max(44, (h - band - 20) / 2)) : 58
    let right = x + w - width
    let y = bottom - band - height - 3
    buttons = [
      CGRect(
        x: compact ? right : right - width - 5, y: compact ? y - height - 2 : y,
        width: width, height: height),
      CGRect(x: right, y: y, width: width, height: height),
    ]
    wallet = CGRect(
      x: x, y: compact ? 4 : 10, width: min(224, compact ? w - width - 6 : w),
      height: compact ? 54 : 62)
  }
}

private let gold = CGColor(red: 1, green: 0.81, blue: 0.30, alpha: 1)
private let paper = CGColor(red: 1, green: 0.976, blue: 0.90, alpha: 1)

// Break the complete current page once. Each cartridge glyph maps to one
// UTF-16 unit in this script, including the space replacing a hard break.
private struct DeskLines {
  let text: String
  let rows: [NSRange]
  let font: CTFont
  let leading: CGFloat
  let left: CGFloat

  init(_ message: String, size: CGSize, scale: CGFloat) {
    left = min(28, size.width * 0.074)
    let width = size.width - left - 40
    let height = size.height - 22
    let target = min(28, min(22, max(17, size.width / 20)) * max(1, scale))
    var pt = min(target, height / 1.28)
    var copy = message
    while true {
      let face = CTFontCreateWithName("AvenirNext-DemiBold" as CFString, pt, nil)
      let string = NSAttributedString(
        string: copy, attributes: [.init(kCTFontAttributeName as String): face])
      let setter = CTTypesetterCreateWithAttributedString(string)
      func breaks(_ limit: CGFloat) -> [NSRange] {
        var ranges: [NSRange] = []
        var i = 0
        while i < string.length {
          let length = max(1, CTTypesetterSuggestLineBreak(setter, i, Double(limit)))
          ranges.append(NSRange(location: i, length: length))
          i += length
        }
        return ranges
      }
      var ranges = breaks(width)
      // A hard break on top of a soft wrap can strand a single word.
      // Reflow the page before reducing the type size.
      if copy.contains("\n") && ranges.count > 2 {
        copy = message.replacingOccurrences(of: "\n", with: " ")
        continue
      }
      if CGFloat(ranges.count) * pt * 1.28 <= height || pt <= 10 {
        if !copy.contains("\n") && ranges.count > 1 {
          var limit = width
          while limit > width * 0.55 {
            limit -= 6
            let balanced = breaks(limit)
            if balanced.count > ranges.count { break }
            ranges = balanced
          }
        }
        text = copy
        rows = ranges
        font = face
        leading = pt * 1.28
        return
      }
      pt -= 0.5
      copy = message
    }
  }

  func draw(_ c: CGContext, in size: CGSize, revealed: Int, fee: Int) {
    let copy = NSMutableAttributedString(
      string: text,
      attributes: [
        .init(kCTFontAttributeName as String): font,
        .init(kCTForegroundColorAttributeName as String): paper,
      ])
    let price = (text as NSString).range(of: "₽\(fee)")
    if price.location != NSNotFound {
      copy.addAttribute(.init(kCTForegroundColorAttributeName as String), value: gold, range: price)
    }
    let top = (size.height - CGFloat(rows.count) * leading) * 0.5
    for (i, row) in rows.enumerated() where row.location < revealed {
      let range = NSRange(location: row.location, length: min(row.length, revealed - row.location))
      let line = CTLineCreateWithAttributedString(copy.attributedSubstring(from: range))
      c.saveGState()
      c.translateBy(x: left, y: top + leading * (CGFloat(i) + 0.75))
      c.scaleBy(x: 1, y: -1)
      c.textMatrix = .identity
      c.textPosition = .zero
      CTLineDraw(line, c)
      c.restoreGState()
    }
  }
}

private func brush(_ c: CGContext, _ size: CGSize, wallet: Bool) {
  let w = size.width
  let h = size.height
  let edge = min(17, w * 0.055)
  let stroke = CGMutablePath()
  stroke.move(to: CGPoint(x: edge, y: 8))
  stroke.addQuadCurve(to: CGPoint(x: w - 2, y: 2), control: CGPoint(x: w * 0.46, y: 3))
  stroke.addLine(to: CGPoint(x: w - 10, y: h * 0.33))
  stroke.addLine(to: CGPoint(x: w - 5, y: h * 0.29))
  stroke.addLine(to: CGPoint(x: w - edge, y: h - 9))
  stroke.addQuadCurve(to: CGPoint(x: 2, y: h - 4), control: CGPoint(x: w * 0.37, y: h - 8))
  stroke.addLine(to: CGPoint(x: 10, y: h * 0.64))
  stroke.addLine(to: CGPoint(x: 5, y: h * 0.69))
  stroke.closeSubpath()
  let sea = CGColor(red: 0.045, green: wallet ? 0.35 : 0.22, blue: 0.27, alpha: 1)
  let night = CGColor(red: 0.025, green: 0.052, blue: 0.109, alpha: 0.98)
  c.saveGState()
  c.addPath(stroke)
  c.clip()
  if let wash = CGGradient(colorsSpace: nil, colors: [sea, night] as CFArray, locations: nil) {
    c.drawLinearGradient(
      wash, start: .zero, end: CGPoint(x: w * 0.29, y: h * 0.88), options: .drawsAfterEndLocation)
  }
  if wallet {
    // Split impression under the heading, in the same wash as the field.
    let radius = h * 0.68
    c.setStrokeColor(CGColor(red: 0.48, green: 1, blue: 0.86, alpha: 0.105))
    c.setLineWidth(h * 0.12)
    for turn: CGFloat in [0, .pi] {
      c.addArc(
        center: CGPoint(x: w * 0.16, y: h * 0.4), radius: radius,
        startAngle: turn + 0.38, endAngle: turn + 3.28, clockwise: false)
      c.strokePath()
    }
  }
  c.restoreGState()
  c.move(to: CGPoint(x: w * 0.52, y: 5))
  c.addQuadCurve(to: CGPoint(x: w - 1, y: 0.5), control: CGPoint(x: w * 0.8, y: 1))
  c.addLine(to: CGPoint(x: w - 21, y: 3))
  c.closePath()
  c.setFillColor(CGColor(red: 0.47, green: 0.97, blue: 0.86, alpha: wallet ? 0.93 : 0.6))
  c.fillPath()
  for i in 0..<5 {
    let x = CGFloat(i % 3) * w * 0.095
    let y = h - 1.5 - CGFloat(i) * 1.38
    c.move(to: CGPoint(x: 1 + x, y: y))
    c.addQuadCurve(
      to: CGPoint(x: w * (i == 0 ? 0.73 : 0.94), y: y - 6),
      control: CGPoint(x: w * 0.38, y: y - 4))
    c.addLine(to: CGPoint(x: x + 19, y: y - 2.9))
    c.closePath()
    c.setFillColor(i == 0 ? gold : night)
    c.fillPath()
  }
  c.move(to: CGPoint(x: w * 0.13, y: h - 1))
  c.addLine(to: CGPoint(x: w * 0.47, y: h - 5.8))
  c.addLine(to: CGPoint(x: w * 0.85, y: h - 7.4))
  c.closePath()
  c.setFillColor(gold)
  c.fillPath()
}

#if canImport(UIKit)
  private func preparePlate(_ view: UIView) {
    view.isOpaque = false
    view.contentMode = .redraw
    view.layer.shadowColor = UIColor.black.cgColor
    view.layer.shadowOffset = CGSize(width: 0, height: 3)
    view.layer.shadowRadius = 4
    view.layer.shadowOpacity = 0.35
    view.isAccessibilityElement = true
  }

  private func settle(_ layer: CALayer, key: String, values: [CGFloat], duration: Double) {
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let spring = CAKeyframeAnimation(keyPath: key)
    spring.values = values
    spring.keyTimes = [0, 0.72, 1]
    spring.timingFunctions = [.init(name: .easeOut), .init(name: .easeInEaseOut)]
    spring.duration = duration
    layer.add(spring, forKey: "settle")
  }

  final class FieldMoneyWindow: UIView {
    private let title = UILabel(), amount = UILabel()

    override init(frame: CGRect) {
      super.init(frame: frame)
      preparePlate(self)
      isUserInteractionEnabled = false
      accessibilityIdentifier = "Money"
      accessibilityTraits = .staticText
      for label in [title, amount] {
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.62
        label.baselineAdjustment = .alignCenters
        label.isAccessibilityElement = false
        addSubview(label)
      }
      title.textColor = UIColor(cgColor: gold)
      amount.textAlignment = .right
      amount.textColor = UIColor(cgColor: paper)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
      super.layoutSubviews()
      let w = bounds.width
      let h = bounds.height
      let cut = w * 0.41
      let pt = min(h * 0.39, UIFontMetrics.default.scaledValue(for: 20))
      title.font =
        UIFont(name: "AvenirNextCondensed-HeavyItalic", size: pt)
        ?? .boldSystemFont(ofSize: pt)
      amount.font = .monospacedDigitSystemFont(ofSize: min(25, pt + 2), weight: .bold)
      title.frame = CGRect(x: 16, y: 0, width: cut - 18, height: h - 2)
      amount.frame = CGRect(x: cut, y: 0, width: w - cut - 18, height: h - 2)
    }

    override func draw(_ rect: CGRect) {
      if let c = UIGraphicsGetCurrentContext() { brush(c, bounds.size, wallet: true) }
    }

    func show(_ money: FieldMoney, entering: Bool) {
      title.text = money.title
      amount.text = money.display
      accessibilityLabel = money.title.capitalized
      accessibilityValue = "\(money.amount) Pokédollars"
      if entering {
        settle(layer, key: "transform.translation.x", values: [-19, 2, 0], duration: 0.3)
      } else {
        // The ROM posts a single new balance. Accent that value immediately.
        settle(amount.layer, key: "transform.scale", values: [0.91, 1.045, 1], duration: 0.26)
      }
    }

    func clearMotion() {
      layer.removeAnimation(forKey: "settle")
      amount.layer.removeAnimation(forKey: "settle")
    }
  }

  private final class DeskSpeech: UIButton {
    private let more = UIImageView(image: UIImage(systemName: "chevron.down"))
    private var lines: DeskLines?
    private var page: MuseumDesk.Page?
    weak var model: MuseumDesk?

    override init(frame: CGRect) {
      super.init(frame: frame)
      preparePlate(self)
      accessibilityIdentifier = "Dialogue"
      more.tintColor = UIColor(cgColor: gold)
      more.contentMode = .scaleAspectFit
      more.isAccessibilityElement = false
      addSubview(more)
      addAction(UIAction { [weak self] _ in self?.model?.press(true) }, for: .touchDown)
      addAction(
        UIAction { [weak self] _ in self?.model?.press(false) },
        for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityActivate() -> Bool {
      guard let model, model.page?.speaking == true else { return false }
      model.press(true)
      model.press(false)
      return true
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      more.frame = CGRect(x: bounds.maxX - 38, y: bounds.maxY - 36, width: 16, height: 16)
      if let page, bounds.width > 64 {
        lines = DeskLines(
          page.message, size: bounds.size, scale: UIFontMetrics.default.scaledValue(for: 1))
        setNeedsDisplay()
      }
    }

    override func draw(_ rect: CGRect) {
      guard let c = UIGraphicsGetCurrentContext(), let page else { return }
      brush(c, bounds.size, wallet: false)
      lines?.draw(c, in: bounds.size, revealed: page.text.count, fee: page.fee)
    }

    func show(_ next: MuseumDesk.Page?) {
      let old = page
      page = next
      if next?.message != old?.message {
        lines = nil
        setNeedsLayout()
      }
      setNeedsDisplay()
      isUserInteractionEnabled = next?.speaking == true
      if old?.waiting != next?.waiting { updateArrow() }
      guard let next else { return }
      accessibilityTraits = next.speaking ? .button : .staticText
      accessibilityLabel = next.text.replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "₽\(next.fee)", with: "\(next.fee) Pokédollars")
      accessibilityHint = next.waiting ? "Double-tap to continue." : nil
      isAccessibilityElement = !next.text.isEmpty
    }

    func updateArrow() {
      more.layer.removeAllAnimations()
      more.isHidden = page?.waiting != true
      guard !more.isHidden, !UIAccessibility.isReduceMotionEnabled else { return }
      let lift = CABasicAnimation(keyPath: "transform.translation.y")
      lift.fromValue = -1
      lift.toValue = 2
      lift.duration = 0.48
      lift.autoreverses = true
      lift.repeatCount = .infinity
      lift.timingFunction = .init(name: .easeInEaseOut)
      more.layer.add(lift, forKey: "more")
    }
  }

  final class MuseumDeskHUD: UIView {
    var swipeItems: [UIView] { buttons }
    private let wallet = FieldMoneyWindow(), speech = DeskSpeech()
    private let buttons = [StartRow(), StartRow()]
    private let feedback = UISelectionFeedbackGenerator()
    private weak var model: MuseumDesk?
    private var page: MuseumDesk.Page?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isHidden = true
      clipsToBounds = true
      addSubview(wallet)
      addSubview(speech)
      for (index, button) in buttons.enumerated() {
        addSubview(button)
        button.isExclusiveTouch = true
        button.addAction(
          UIAction { [weak self] _ in
            guard let self, self.model?.select(Int32(index)) == true else { return }
            self.feedback.selectionChanged()
          }, for: .touchUpInside)
      }
      registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
        (view: MuseumDeskHUD, _: UITraitCollection) in
        view.speech.setNeedsLayout()
        view.wallet.setNeedsLayout()
      }
      NotificationCenter.default.addObserver(
        self, selector: #selector(motionChanged),
        name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    func arrange(_ layout: Layout, available: CGRect) {
      frame = layout.screen.intersection(available)
      setNeedsLayout()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard !bounds.isEmpty else { return }
      let boxes = DeskLayout(bounds.size)
      wallet.frame = boxes.wallet
      speech.frame = boxes.speech
      for (i, button) in buttons.enumerated() {
        if button.frame.size != boxes.buttons[i].size { button.layer.mask = nil }
        button.frame = boxes.buttons[i]
      }
    }

    // A transparent pane never swallows touches on the map or controller.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      (speech.isUserInteractionEnabled && speech.frame.contains(point))
        || buttons.contains { !$0.isHidden && $0.frame.contains(point) }
    }

    override func accessibilityPerformEscape() -> Bool { model?.select(1) ?? false }

    @objc private func motionChanged() {
      speech.updateArrow()
      if UIAccessibility.isReduceMotionEnabled { clearMotion() }
    }

    private func clearMotion() {
      wallet.clearMotion()
      for view in [speech] as [UIView] + buttons {
        view.layer.removeAnimation(forKey: "settle")
        view.layer.mask = nil
      }
    }

    func update(_ model: MuseumDesk?) {
      self.model = model
      speech.model = model
      let old = page
      guard let next = model?.page else {
        if !isHidden {
          page = nil
          isHidden = true
          speech.cancelTracking(with: nil)
          speech.show(nil)
          for button in buttons { button.cancelTracking(with: nil) }
          clearMotion()
        }
        return
      }
      guard old != next else { return }
      page = next
      isHidden = false
      if next.money != old?.money { wallet.show(next.money, entering: old == nil) }
      let deciding = next.choice >= 0
      let asking = deciding && (old?.choice ?? -1) < 0
      if old?.message != next.message || old?.waiting != next.waiting || asking {
        speech.cancelTracking(with: nil)
      }
      speech.show(next)
      if old == nil || old?.choice != next.choice {
        for (index, button) in buttons.enumerated() {
          button.isHidden = !deciding
          guard deciding else {
            button.cancelTracking(with: nil)
            button.layer.mask = nil
            continue
          }
          let selected = next.choice == Int32(index)
          let title = next.answers[index].capitalized
          button.configure(
            title: title, symbol: index == 0 ? "checkmark" : "xmark", selected: selected)
          button.accessibilityHint = index == 0 ? speech.accessibilityLabel : nil
          if !asking && selected {
            settle(button.layer, key: "transform.scale", values: [0.96, 1.02, 1], duration: 0.2)
          }
        }
      }
      if old == nil {
        settle(speech.layer, key: "transform.translation.y", values: [9, -1, 0], duration: 0.23)
      }
      if asking {
        layoutIfNeeded()
        for (i, button) in buttons.enumerated() { button.paint(after: Double(i) * 0.035) }
      }
      if UIAccessibility.isVoiceOverRunning && (asking || next.waiting && old?.waiting != true) {
        UIAccessibility.post(notification: .layoutChanged, argument: speech)
      }
    }
  }
#endif
