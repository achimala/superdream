import UIKit

private let paper = UIColor(red: 1, green: 0.976, blue: 0.895, alpha: 1)
private let saffron = UIColor(red: 1, green: 0.81, blue: 0.33, alpha: 1)

// Thin dragged edges follow the shape of the painted backing. Keep the
// text baseline level even though the ink curves up at the ends.
private final class Ribbon: UIButton {
  var onActivate: (() -> Void)?
  override func accessibilityActivate() -> Bool {
    guard let onActivate else { return super.accessibilityActivate() }
    onActivate()
    return true
  }

  var accent = false {
    didSet {
      if oldValue != accent { setNeedsDisplay() }
    }
  }
  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    contentMode = .redraw
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0.36
    layer.shadowRadius = 5
    layer.shadowOffset = CGSize(width: 0, height: 4)
    titleLabel?.font =
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 22)
      ?? .boldSystemFont(ofSize: 21)
    setTitleColor(paper, for: .normal)
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    if let title = titleLabel { title.frame = bounds.insetBy(dx: 12, dy: 0) }
  }

  override func draw(_ rect: CGRect) {
    let w = bounds.width
    let h = bounds.height
    guard let c = UIGraphicsGetCurrentContext(), w > 30, h > 20 else { return }
    let wash = UIBezierPath()
    wash.move(to: CGPoint(x: 14, y: 8))
    wash.addQuadCurve(
      to: CGPoint(x: w - 3, y: 3), controlPoint: CGPoint(x: w * 0.52, y: 5))
    wash.addLine(to: CGPoint(x: w - 8, y: 13))
    wash.addLine(to: CGPoint(x: w - 5, y: 12))
    wash.addLine(to: CGPoint(x: w - 15, y: h - 9))
    wash.addQuadCurve(
      to: CGPoint(x: 3, y: h - 4), controlPoint: CGPoint(x: w * 0.44, y: h - 5))
    wash.addLine(to: CGPoint(x: 7, y: h - 19))
    wash.addLine(to: CGPoint(x: 4, y: h - 17))
    wash.close()
    layer.shadowPath = wash.cgPath
    let dark =
      accent
      ? UIColor(red: 0.77, green: 0.035, blue: 0.19, alpha: 1)
      : UIColor(red: 0.032, green: 0.052, blue: 0.106, alpha: 0.97)
    let light =
      accent
      ? UIColor(red: 1, green: 0.28, blue: 0.25, alpha: 1)
      : UIColor(red: 0.036, green: 0.18, blue: 0.215, alpha: 0.96)
    c.saveGState()
    wash.addClip()
    if let gradient = CGGradient(
      colorsSpace: nil, colors: [light.cgColor, dark.cgColor] as CFArray, locations: nil)
    {
      c.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: 0),
        end: CGPoint(x: w * 0.43, y: h * 0.72), options: .drawsAfterEndLocation)
    }
    c.restoreGState()
    for i in 0..<5 {
      let x = CGFloat(i % 3) * w * 0.12
      let y = CGFloat(i) * 0.96
      let stroke = UIBezierPath()
      stroke.move(to: CGPoint(x: 1 + x, y: h - 1 - y))
      stroke.addQuadCurve(
        to: CGPoint(x: w * (i == 0 ? 0.61 : 0.91), y: h - 6 - y),
        controlPoint: CGPoint(x: 0.38 * w, y: h - 4 - y))
      stroke.addLine(to: CGPoint(x: 13 + x, y: h - 3.8 - y))
      stroke.close()
      (i == 0 ? saffron : dark).setFill()
      stroke.fill()
    }
  }
}

final class DialogueHUD: UIView {
  var swipeItems: [UIView] { buttons }
  private let swatch = WaldaSwatch()
  private let growth = BerryGrowth()
  private let band = Ribbon(), yes = Ribbon(), no = Ribbon(), exit = Ribbon(), fourth = Ribbon()
  private let fifth = Ribbon(), sixth = Ribbon(), seventh = Ribbon()
  private var buttons: [Ribbon] { [yes, no, exit, fourth, fifth, sixth, seventh] }
  private let lines = [UILabel(), UILabel()]
  private let arrow = UIImageView(image: UIImage(systemName: "chevron.down"))
  private weak var session: DialogueSession?
  private var page: DialoguePage?
  private let feedback = UIImpactFeedbackGenerator(style: .light)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    addSubview(band)
    addSubview(growth)
    addSubview(swatch)
    for label in lines {
      label.textColor = paper
      label.adjustsFontSizeToFitWidth = true
      label.minimumScaleFactor = 0.55
      label.baselineAdjustment = .alignCenters
      band.addSubview(label)
    }
    arrow.tintColor = saffron
    arrow.contentMode = .scaleAspectFit
    band.addSubview(arrow)
    band.accessibilityIdentifier = "Dialogue"
    band.accessibilityHint = "Hold to read faster. Tap to continue."
    band.onActivate = { [weak self] in
      self?.session?.press(true)
      self?.session?.press(false)
    }
    band.addAction(UIAction { [weak self] _ in self?.session?.press(true) }, for: .touchDown)
    band.addAction(
      UIAction { [weak self] _ in self?.session?.press(false) },
      for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    for (index, button) in buttons.enumerated() {
      addSubview(button)
      button.titleLabel?.textAlignment = .center
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.titleLabel?.minimumScaleFactor = 0.53
      button.addAction(
        UIAction { [weak self] _ in
          self?.feedback.impactOccurred(intensity: 0.54)
          self?.session?.select(Int32(index))
        }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    subviews.contains { $0 !== growth && $0 !== swatch && !$0.isHidden && $0.frame.contains(point) }
  }

  // In book and tabletop mode this never crosses the hinge. In landscape
  // the lower corners belong to the emulated buttons and movement stick.
  func arrange(_ layout: Layout, safe: UIEdgeInsets) {
    var available = layout.screen
    let landscape = layout.mode == .field
    if landscape {
      available = available.inset(by: safe)
      let side = min(158, available.width * 0.225)
      available = available.insetBy(dx: side, dy: 0)
    }
    let width = min(620, available.width - 12)
    let height: CGFloat = width < 420 ? 84 : 96
    let bottom = available.maxY - (landscape ? 5 : 12)
    frame = CGRect(
      x: available.midX - width / 2, y: bottom - height - 62, width: width, height: height + 62)
    swatch.frame = CGRect(x: width - 100, y: 0, width: 87, height: 58)
    band.frame = CGRect(x: 0, y: 62, width: width, height: height)
    arrangeButtons()
    let baseSize = min(20, max(15, (width - 60) / 21))
    let fontSize = min((height - 32) / 2, UIFontMetrics.default.scaledValue(for: baseSize))
    for (i, label) in lines.enumerated() {
      label.font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
      label.frame = CGRect(
        x: 25, y: height / 2 + CGFloat(i - 1) * (fontSize + 7),
        width: width - 60, height: fontSize + 7)
    }
    arrow.frame = CGRect(x: width - 34, y: height - 33, width: 15, height: 15)
    if let page { typeset(page.text) }
  }

  private func arrangeButtons() {
    let width = bounds.width
    let above = (page?.choice ?? -1) >= 0 && width < 410
    growth.frame = CGRect(x: 2, y: above ? -53 : 3, width: min(198, width - 4), height: 52)
    if let page, page.menu == FieldApprenticeMenu, !page.labels.isEmpty {
      // Any row can be a long move or species name, including the third.
      let line = min(width, page.labels.count == 3 ? 510 : 388)
      let cell = line / CGFloat(page.labels.count)
      for index in page.labels.indices {
        buttons[index].frame = CGRect(
          x: (width - line) / 2 + CGFloat(index) * cell, y: index % 2 == 0 ? 3 : 0,
          width: cell, height: 56)
      }
    } else if page?.menu == 7 {
      // Give the city name the space a short Yes/No pair doesn't need.
      let line = min(310, width)
      let start = (width - line) / 2
      yes.frame = CGRect(x: start, y: 3, width: line * 0.69, height: 56)
      no.frame = CGRect(x: start + line * 0.69, y: 0, width: line * 0.31, height: 56)
    } else if page?.menu == 8 && width < 410 {
      yes.frame = CGRect(x: 0, y: -52, width: width / 2, height: 55)
      no.frame = CGRect(x: width / 2, y: -52, width: width / 2, height: 55)
      exit.frame = CGRect(x: width - 100, y: 3, width: 100, height: 55)
    } else if page?.labels.count == 7 {
      // S.S. Tidal. Keep Exit reachable even before the cartridge scrolls.
      let columns = width >= 460 ? 3 : 2
      let cell = width / CGFloat(columns)
      let pitch: CGFloat = columns == 3 ? 55 : 46
      for (index, button) in buttons.prefix(6).enumerated() {
        let row = index / columns - 6 / columns
        button.frame = CGRect(
          x: cell * CGFloat(index % columns), y: 3 + pitch * CGFloat(row),
          width: cell, height: pitch)
      }
      seventh.frame = CGRect(x: (width - cell) / 2, y: 3, width: cell, height: 55)
    } else if page?.labels.count == 6 {
      // Fallarbor rules board. Use three rows on narrow screens so the
      // two long topics keep the same tap area as the shorter rulings.
      let columns = width >= 490 ? 3 : 2
      let cell = width / CGFloat(columns)
      for (index, button) in buttons.enumerated() {
        let row = index / columns - (6 / columns - 1)
        button.frame = CGRect(
          x: cell * CGFloat(index % columns), y: CGFloat(3 + row * 55),
          width: cell, height: 55)
      }
    } else if page?.labels.count == 5 {
      let cell = width / 2
      for (i, button) in [yes, no, exit, fourth].enumerated() {
        button.frame = CGRect(
          x: CGFloat(i % 2) * cell, y: i < 2 ? -107 : -52, width: cell, height: 55)
      }
      fifth.frame = CGRect(x: width / 4, y: 3, width: cell, height: 55)
    } else if page?.labels.count == 4 {
      // Keep the two-line question in place on compact and split screens.
      // point(inside:) includes the extra row as it does the growth tag.
      let wide = width >= 560
      let cell = width / (wide ? 4 : 2)
      for (index, button) in [yes, no, exit, fourth].enumerated() {
        let column = wide ? index : index % 2
        let y: CGFloat = wide || index > 1 ? 3 : -52
        button.frame = CGRect(x: cell * CGFloat(column), y: y, width: cell, height: 55)
      }
    } else if page?.labels.count == 3 {
      let line = min(428, width)
      let port = floor(line * 0.38)
      let start = (width - line) / 2
      yes.frame = CGRect(x: start, y: 3, width: port, height: 56)
      no.frame = CGRect(x: start + port, y: 1, width: port, height: 56)
      exit.frame = CGRect(x: start + 2 * port, y: 0, width: line - 2 * port, height: 56)
    } else {
      yes.frame = CGRect(x: width - 204, y: 3, width: 100, height: 56)
      no.frame = CGRect(x: width - 104, y: 0, width: 100, height: 56)
    }
  }

  private func typeset(_ message: String) {
    let words = message.components(separatedBy: "\n")
    for (i, line) in lines.enumerated() {
      let text = i < words.count ? words[i] : ""
      let copy = NSMutableAttributedString(
        string: text, attributes: [.foregroundColor: paper, .font: line.font as Any])
      if i == 0, let mark = text.prefix(20).firstIndex(of: ":") {
        copy.addAttribute(
          .foregroundColor, value: saffron,
          range: NSRange(text.startIndex...mark, in: text))
      }
      line.attributedText = copy
    }
  }

  func update(_ input: DialogueSession?) {
    session = input
    let old = page
    guard let next = input?.page else {
      if !isHidden {
        isHidden = true
        swatch.paper = nil
        arrow.layer.removeAllAnimations()
        page = nil
      }
      return
    }
    swatch.paper = next.choice < 0 ? input?.storage.reward : nil
    guard old != next else { return }
    page = next
    isHidden = false
    let choice = next.choice
    growth.update(BerryGrowthState())
    if old?.menu != next.menu || old?.choice != next.choice { arrangeButtons() }
    let names = next.labels
    for (index, button) in buttons.enumerated() {
      button.isHidden = choice < 0 || !names.indices.contains(index)
      if button.isHidden { continue }
      button.setTitle(names[index].uppercased(), for: .normal)
      button.accessibilityIdentifier = names[index]
      button.accent = choice == Int32(index)
      button.accessibilityTraits = button.accent ? [.button, .selected] : .button
    }
    band.isUserInteractionEnabled = choice < 0
    band.accessibilityTraits = choice < 0 ? .button : .staticText
    band.accessibilityLabel = next.text
    typeset(next.text)
    arrow.isHidden = !next.waiting
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    if next.waiting && arrow.layer.animation(forKey: "more") == nil {
      let pulse = CABasicAnimation(keyPath: "transform.translation.y")
      pulse.fromValue = -1
      pulse.toValue = 2
      pulse.duration = 0.5
      pulse.autoreverses = true
      pulse.repeatCount = .infinity
      pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      arrow.layer.add(pulse, forKey: "more")
    }
    if old == nil || (old?.choice == -1 && choice >= 0) {
      for button in old == nil ? [band] + buttons : buttons where !button.isHidden {
        let lift = CABasicAnimation(keyPath: "transform.translation.y")
        lift.fromValue = 6
        lift.toValue = 0
        lift.duration = 0.2
        lift.timingFunction = CAMediaTimingFunction(name: .easeOut)
        button.layer.add(lift, forKey: "settle")
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.fromValue = 0.15
        appear.toValue = 1
        appear.duration = 0.15
        button.layer.add(appear, forKey: "ink")
      }
    }
  }
}
