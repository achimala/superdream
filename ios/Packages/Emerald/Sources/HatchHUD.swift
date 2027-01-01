import UIKit

private let cream = UIColor(red: 1, green: 0.978, blue: 0.86, alpha: 1)
private let amber = UIColor(red: 1, green: 0.77, blue: 0.29, alpha: 1)
private let night = UIColor(red: 0.022, green: 0.052, blue: 0.123, alpha: 1)

// Render in a 320-point square. A single emulated frame drives the cracks,
// incandescent shell, falling fragments and hatchling's first bounce.
private final class Incubator: UIView {
  private let animal = UIImageView()
  private var page: Hatch.Page?
  private var portrait: Data?
  private let egg: UIBezierPath = {
    let p = UIBezierPath()
    p.move(to: CGPoint(x: 0, y: -94))
    p.addCurve(
      to: CGPoint(x: 76, y: 17), controlPoint1: CGPoint(x: 38, y: -94),
      controlPoint2: CGPoint(x: 76, y: -30))
    p.addCurve(
      to: CGPoint(x: 0, y: 91), controlPoint1: CGPoint(x: 76, y: 63),
      controlPoint2: CGPoint(x: 43, y: 91))
    p.addCurve(
      to: CGPoint(x: -76, y: 17), controlPoint1: CGPoint(x: -43, y: 91),
      controlPoint2: CGPoint(x: -76, y: 63))
    p.addCurve(
      to: CGPoint(x: 0, y: -94), controlPoint1: CGPoint(x: -76, y: -30),
      controlPoint2: CGPoint(x: -38, y: -94))
    p.close()
    return p
  }()
  private let surface = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
      UIColor.white.cgColor, cream.cgColor,
      UIColor(red: 0.96, green: 0.77, blue: 0.51, alpha: 1).cgColor,
      UIColor(red: 0.72, green: 0.50, blue: 0.45, alpha: 1).cgColor,
    ] as CFArray, locations: [0, 0.57, 0.87, 1])!

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    contentMode = .redraw
    animal.contentMode = .scaleAspectFit
    animal.layer.magnificationFilter = .nearest
    addSubview(animal)
  }
  required init?(coder: NSCoder) { fatalError() }
  func sample(_ p: Hatch.Page, photo: Data?) {
    if portrait != photo {
      portrait = photo
      if let data = photo, let provider = CGDataProvider(data: data as CFData),
        let image = CGImage(
          width: 64, height: 64, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 256,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      {
        animal.image = UIImage(cgImage: image)
      } else {
        animal.image = nil
      }
    }
    let changed = page?.phase != p.phase || page?.spring != p.spring
    page = p
    if changed || (!p.summary && p.phase < 8) {
      setNeedsLayout()
      setNeedsDisplay()
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = page else { return }
    let birth = p.phase == 7 ? min(1, CGFloat(p.tick) / 23) : 1
    let reduced = UIAccessibility.isReduceMotionEnabled
    let bounce = reduced ? 0 : CGFloat(p.spring) * bounds.width / 100
    let edge = bounds.width * (reduced ? 0.94 : 0.68 + 0.26 * birth)
    animal.alpha = birth
    animal.frame = CGRect(
      x: bounds.midX - edge / 2, y: bounds.midY - edge * 0.56 + bounce, width: edge, height: edge)
  }

  private func drawShell(_ c: CGContext, _ page: Hatch.Page, _ reduced: Bool) {
    c.saveGState()
    let crack = max(0, page.phase - 1)
    let jitter = reduced || page.phase < 2 ? 0 : CGFloat(page.drift) * 0.046
    c.rotate(by: jitter)
    c.setShadow(
      offset: CGSize(width: 0, height: 0), blur: 19, color: amber.withAlphaComponent(0.52).cgColor)
    cream.setFill()
    egg.fill()
    c.setShadow(offset: .zero, blur: 0, color: nil)
    egg.addClip()
    c.drawRadialGradient(
      surface, startCenter: CGPoint(x: -24, y: -52), startRadius: 0,
      endCenter: CGPoint(x: -20, y: -39), endRadius: 135, options: .drawsAfterEndLocation)
    let spots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
      (-42, -47, 19, 23), (20, 14, 26, 23), (-60, 47, 24, 21), (67, -20, 16, 20), (20, 84, 20, 13),
      (10, -89, 10, 7),
    ]
    for (i, spot) in spots.enumerated() {
      let (x, y, w, h) = spot
      UIColor(red: 0.33, green: 0.63, blue: 0.27, alpha: i == 0 ? 0.73 : 0.88).setFill()
      UIBezierPath(ovalIn: CGRect(x: x - w, y: y - h, width: 2 * w, height: 2 * h)).fill()
    }
    UIColor.white.withAlphaComponent(0.55).setFill()
    UIBezierPath(ovalIn: CGRect(x: -43, y: -62, width: 17, height: 26)).fill()
    if crack > 0 {
      let split = UIBezierPath()
      split.move(to: CGPoint(x: -80, y: 4))
      for point in [
        (-53, -9), (-39, 5), (-17, -18), (1, 6), (16, -13), (29, -7), (50, -31), (68, -15),
        (86, -34),
      ].prefix(min(9, crack * 2)) {
        split.addLine(to: CGPoint(x: point.0, y: point.1))
      }
      split.lineJoinStyle = .round
      night.withAlphaComponent(0.54).setStroke()
      split.lineWidth = 4
      split.stroke()
      c.setShadow(offset: .zero, blur: 10, color: amber.cgColor)
      UIColor.white.setStroke()
      split.lineWidth = CGFloat(crack)
      split.stroke()
    }
    c.restoreGState()
  }

  override func draw(_ rect: CGRect) {
    guard let page, let c = UIGraphicsGetCurrentContext() else { return }
    let reduced = UIAccessibility.isReduceMotionEnabled
    let scale = min(bounds.width, bounds.height) / 320
    let t = CGFloat(page.frame % 3600) / 60
    c.translateBy(x: bounds.midX, y: bounds.midY)
    c.scaleBy(x: scale, y: scale)
    night.withAlphaComponent(0.56).setFill()
    UIBezierPath(ovalIn: CGRect(x: -78, y: 83, width: 156, height: 18)).fill()
    for i in 0..<20 {
      let a = CGFloat(i) * 2.4
      let pulse = reduced ? 0.68 : 0.58 + sin(t * 2 + a) * 0.30
      let distance = CGFloat(103 + i % 4 * 12)
      let x = cos(a) * distance
      let y = sin(a) * distance
      let r = (i % 3 == 0 ? 5.8 : 2.8) * pulse
      let star = UIBezierPath()
      for j in 0..<8 {
        let phi = CGFloat(j) * CGFloat.pi / 4
        let size = j % 2 == 0 ? r : r * 0.36
        let point = CGPoint(x: x + cos(phi) * size, y: y + sin(phi) * size * 1.65)
        if j == 0 { star.move(to: point) } else { star.addLine(to: point) }
      }
      cream.withAlphaComponent(pulse).setFill()
      star.fill()
    }
    if page.phase < 7 { drawShell(c, page, reduced) }
    if page.phase == 7 && !reduced {
      let fade = CGFloat(page.tick) / 42
      for i in 0..<16 {
        let a = CGFloat(i) * 2.4
        let radius = 50 + fade * CGFloat(72 + i % 5 * 14)
        let x = cos(a) * radius
        let y = sin(a) * radius - 65 * fade + 100 * fade * fade
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: a + fade * 4)
        let shard = UIBezierPath()
        shard.move(to: CGPoint(x: -8, y: -7))
        shard.addLine(to: CGPoint(x: 10, y: 1))
        shard.addLine(to: CGPoint(x: -5, y: 9))
        cream.withAlphaComponent(max(0, 1 - fade)).setFill()
        shard.fill()
        c.restoreGState()
      }
    }
    if (page.phase == 6 || page.phase == 7) && !reduced {
      let bloom = page.phase == 6 ? CGFloat(page.tick) / 19 : max(0, 1 - CGFloat(page.tick) / 18)
      cream.withAlphaComponent(bloom * 0.82).setFill()
      UIBezierPath(
        ovalIn: CGRect(x: -120 * bloom, y: -120 * bloom, width: 240 * bloom, height: 240 * bloom)
      ).fill()
    }
  }
}

final class HatchHUD: UIView {
  var swipeItems: [UIView] { buttons }
  private let field = CAGradientLayer(), stage = Incubator()
  private let line = UILabel(), memo = UILabel()
  private let buttons = [StartRow(), StartRow(), StartRow()]
  private weak var model: Hatch?
  private var page: Hatch.Page?
  private var area = CGRect.zero
  private let effect = UIImpactFeedbackGenerator(style: .soft)

  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = night
    field.type = .radial
    field.startPoint = CGPoint(x: 0.5, y: 0.5)
    field.endPoint = CGPoint(x: 1, y: 1)
    field.colors = [UIColor(red: 0.13, green: 0.53, blue: 0.5, alpha: 1).cgColor, night.cgColor]
    layer.addSublayer(field)
    addSubview(stage)
    for v in [line, memo] {
      v.textAlignment = .center
      v.textColor = cream
      v.numberOfLines = 2
      v.adjustsFontSizeToFitWidth = true
      v.minimumScaleFactor = 0.6
      addSubview(v)
    }
    line.font =
      UIFont(name: "AvenirNextCondensed-HeavyItalic", size: 26) ?? .boldSystemFont(ofSize: 24)
    memo.font = .systemFont(ofSize: 16, weight: .semibold)
    memo.textColor = amber
    for (i, v) in buttons.enumerated() {
      addSubview(v)
      v.addAction(UIAction { [weak self] _ in self?.model?.select(i) }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 9, dy: 5)
    if area.width > 680 { area = area.insetBy(dx: (area.width - 680) / 2, dy: 0) }
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = page, !area.isEmpty else { return }
    let wide = area.width > 480 && area.height < 420
    let d =
      wide ? min(area.height, area.width * 0.42) : min(400, area.width, max(64, area.height - 155))
    let stack =
      wide
      ? CGRect(
        x: area.maxX - area.width * 0.55, y: area.midY - 81, width: area.width * 0.55, height: 162)
      : CGRect(x: area.minX, y: area.midY + d / 2 - 75, width: area.width, height: 155)
    stage.frame = CGRect(
      x: wide ? area.minX : area.midX - d / 2, y: wide ? area.midY - d / 2 : stack.minY - d,
      width: d, height: d)
    field.frame = stage.frame.insetBy(dx: -d * 0.10, dy: -d * 0.10)
    line.frame = CGRect(x: stack.minX, y: stack.minY, width: stack.width, height: 57)
    memo.frame = line.frame.offsetBy(dx: 0, dy: 51)
    let n = max(1, p.actions.count)
    let w = min(176, stack.width / CGFloat(n))
    for (i, v) in buttons.enumerated() {
      v.frame = CGRect(
        x: stack.midX + w * (CGFloat(i) - CGFloat(n) / 2), y: stack.maxY - 50, width: w, height: 50)
    }
  }
  func update(_ current: Hatch?) {
    model = current
    guard let p = current?.page else {
      page = nil
      isHidden = true
      return
    }
    let old = page
    page = p
    isHidden = false
    stage.sample(p, photo: current?.picture)
    if old?.phase != p.phase && p.phase >= 2 && p.phase <= 7 {
      effect.impactOccurred(intensity: p.phase == 7 ? 0.92 : 0.38)
    }
    if old?.caption != p.caption || old?.note != p.note {
      line.text = p.caption
      memo.text = p.note
    }
    guard old?.actions != p.actions || old?.choice != p.choice || old?.slot != p.slot else {
      return
    }
    for (i, v) in buttons.enumerated() {
      v.isHidden = !p.actions.indices.contains(i)
      guard !v.isHidden else { continue }
      let title = p.actions[i]
      let icon = [
        "Previous": "chevron.up", "Next": "chevron.down", "Back": "arrow.uturn.backward",
        "Yes": "checkmark", "No": "xmark",
      ][title]!
      v.configure(title: title, symbol: icon, selected: i == p.choice || (p.summary && i == 1))
      v.isEnabled = !p.summary || i == 1 || (i == 0 ? p.slot > 0 : p.slot + 1 < p.count)
      v.alpha = v.isEnabled ? 1 : 0.32
    }
    setNeedsLayout()
    layoutIfNeeded()
    if old?.actions != p.actions {
      for (i, v) in buttons.enumerated() where !v.isHidden { v.paint(after: 0.021 * Double(i)) }
    }
  }
}
