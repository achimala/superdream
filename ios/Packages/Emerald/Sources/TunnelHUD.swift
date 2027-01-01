import UIKit

@MainActor private final class Strata: UIView {
  private let route = CAShapeLayer(), portrait = UIImageView()
  private let end = UIImageView(image: UIImage(systemName: "mappin.circle.fill"))

  override init(frame: CGRect) {
    super.init(frame: frame)
    layer.cornerCurve = .continuous
    layer.cornerRadius = 18
    clipsToBounds = true
    contentMode = .redraw
    isOpaque = false
    isUserInteractionEnabled = false
    route.strokeColor = arcadePaper.cgColor
    route.fillColor = nil
    route.lineWidth = 2.8
    route.lineCap = .round
    route.lineDashPattern = [2, 9]
    layer.addSublayer(route)
    portrait.contentMode = .scaleAspectFit
    portrait.layer.shadowColor = arcadeInk.cgColor
    portrait.layer.shadowRadius = 5
    portrait.layer.shadowOffset = CGSize(width: 1, height: 4)
    portrait.layer.shadowOpacity = 0.67
    end.tintColor = arcadeGold
    end.contentMode = .scaleAspectFit
    for v in [portrait, end] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }

  func show(_ species: Int) {
    portrait.image =
      ["rescue/face\(species).png", "dex/\(species)/face.png"].lazy.compactMap {
        UIImage(contentsOfFile: content.appendingPathComponent($0).path)
      }.first ?? UIImage(systemName: "mountain.2.fill")
    portrait.tintColor = arcadeGold
    if !UIAccessibility.isReduceMotionEnabled {
      let flow = CABasicAnimation(keyPath: "lineDashPhase")
      flow.fromValue = 0
      flow.toValue = -11
      flow.duration = 0.56
      flow.repeatCount = .infinity
      route.add(flow, forKey: "flow")
    }
  }
  func clear() {
    portrait.image = nil
    route.removeAllAnimations()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let side = min(w * 0.42, h * 1.04)
    portrait.bounds = CGRect(x: 0, y: 0, width: side, height: side)
    portrait.center = CGPoint(x: w * 0.23, y: h - side * 0.48)
    let marker = min(35, h * 0.36)
    end.frame = CGRect(
      x: w * 0.81 - marker / 2, y: h * 0.425 - marker, width: marker, height: marker)
    let trace = UIBezierPath()
    trace.move(to: CGPoint(x: w * 0.19, y: h * 0.60))
    trace.addCurve(
      to: CGPoint(x: w * 0.81, y: h * 0.42), controlPoint1: CGPoint(x: w * 0.37, y: h),
      controlPoint2: CGPoint(x: w * 0.71, y: h * 0.94))
    route.path = trace.cgPath
  }
  override func draw(_ rect: CGRect) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    c.scaleBy(x: bounds.width / 400, y: bounds.height / 160)
    func color(_ hex: Int) -> CGColor {
      UIColor(
        red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: 1
      ).cgColor
    }
    if let g = CGGradient(
      colorsSpace: CGColorSpaceCreateDeviceRGB(),
      colors: [color(0x2d8391), color(0xffca80)] as CFArray, locations: nil)
    {
      c.drawLinearGradient(
        g, start: CGPoint(x: 302, y: 0), end: CGPoint(x: 321, y: 60),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func stratum(_ hex: Int, _ points: [CGFloat]) {
      c.move(to: CGPoint(x: 0, y: 160))
      for i in stride(from: 0, to: points.count, by: 2) {
        c.addLine(to: CGPoint(x: points[i], y: points[i + 1]))
      }
      c.addLine(to: CGPoint(x: 400, y: 160))
      c.setFillColor(color(hex))
      c.fillPath()
    }
    stratum(
      0x438387,
      [0, 12, 161, 48, 187, 43, 228, 16, 255, 48, 279, 33, 307, 61, 349, 51, 390, 9, 400, 11])
    stratum(0x20604e, [0, 24, 191, 51, 202, 38, 247, 52, 289, 47, 317, 63, 367, 43, 400, 47])
    stratum(0x96c862, [0, 49, 115, 64, 203, 57, 225, 53, 236, 59, 324, 62, 351, 56, 400, 59])
    stratum(0xbc6b3f, [0, 47, 63, 57, 190, 71, 213, 61, 252, 74, 325, 69, 355, 61, 400, 69])
    stratum(0x783f37, [0, 66, 135, 76, 162, 95, 207, 77, 273, 85, 376, 73, 400, 84])
    stratum(0x462638, [0, 113, 101, 91, 136, 116, 192, 97, 250, 100, 298, 91, 320, 112, 400, 75])
    stratum(0x251c31, [0, 123, 156, 131, 193, 118, 236, 139, 287, 133, 400, 83])
    stratum(
      0x19203a,
      [
        0, 0, 148, 0, 124, 9, 122, 23, 175, 42, 192, 89, 156, 76, 162, 57, 68, 43, 59, 110, 109,
        143, 188, 128, 248, 145, 336, 122, 354, 137, 400, 107,
      ])
    c.setFillColor(arcadeGold.cgColor)
    for (x, y): (CGFloat, CGFloat) in [
      (157, 99), (209, 108), (301, 129), (375, 83), (180, 84), (234, 131), (263, 115),
    ] {
      c.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
    }
  }
}

final class TunnelHUD: ArcadeBezel {
  var swipeItems: [UIView] { [yes, no] }
  private let strata = Strata()
  private let prompt = arcadeText(23)
  private let yes = StartRow(), no = StartRow()
  private var previous: TunnelGesture.Page?
  private weak var model: TunnelPrompt?
  private let shutter = UIView()
  override init(frame: CGRect) {
    super.init(frame: frame)
    for v in [strata, prompt, yes, no, shutter] { addSubview(v) }
    shutter.backgroundColor = .black
    shutter.isUserInteractionEnabled = false
    prompt.numberOfLines = 3
    prompt.textAlignment = .center
    prompt.font = .systemFont(ofSize: 19, weight: .bold)
    title.text = "DIG"
    ledger.font = title.font.withSize(22)
    for (i, v) in [yes, no].enumerated() {
      v.addAction(
        UIAction { [weak self] _ in
          self?.feedback.impactOccurred(intensity: i == 0 ? 0.56 : 0.32)
          self?.model?.select(i)
        }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard !area.isEmpty else { return }
    let width = min(area.width, 441)
    let height = min(64, max(44, area.height * 0.17))
    let copy = min(94, max(62, area.height * 0.24))
    let h = min(width * 0.51, area.height - height - copy - 42)
    let y = area.midY + 17 - (height + copy + max(0, h)) / 2
    strata.isHidden = h < 42
    strata.frame = CGRect(x: area.midX - width / 2, y: y, width: width, height: max(1, h))
    prompt.frame = CGRect(
      x: strata.frame.minX + 4, y: strata.frame.maxY, width: width - 8, height: copy)
    yes.frame = CGRect(x: strata.frame.minX, y: prompt.frame.maxY, width: width / 2, height: height)
    no.frame = yes.frame.offsetBy(dx: width / 2, dy: 0)
    shutter.frame = bounds
  }
  func update(_ model: TunnelPrompt?) {
    self.model = model
    guard let model, let page = model.page else {
      if previous != nil {
        isHidden = true
        previous = nil
        strata.clear()
      }
      return
    }
    isHidden = false
    isUserInteractionEnabled = model.exitFrame == 0
    shutter.alpha = min(1, CGFloat(model.exitFrame) / 23)
    if previous == page { return }
    if previous == nil {
      strata.show(page.species)
      yes.paint(after: 0.02)
      no.paint(after: 0.04)
    }
    previous = page
    ledger.text = page.name
    prompt.text = page.prompt
    for (i, v) in [yes, no].enumerated() {
      v.configure(
        title: page.rows[i].capitalized, symbol: i == 0 ? "arrow.down.to.line" : "xmark",
        selected: i == page.cursor)
    }
  }
}
