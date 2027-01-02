import UIKit

final class SlotGuide: UIView {
  private let text = arcadeText(18)
  private let table = UIView()
  private let entries: [([Int], String)] = [
    ([0, 0, 0], "300"), ([1, 1, 1], "300"), ([0, 0, 1], "90"), ([1, 1, 0], "90"),
    ([2, 2, 2], "12"), ([3, 3, 3], "6"), ([4], "2, 4"), ([6, 6, 6], "REPLAY"),
    ([5, 5, 5], "POWER, 3"),
  ]
  private var rows = [([UIImageView], UILabel)]()
  override init(frame: CGRect) {
    super.init(frame: frame)
    text.numberOfLines = 0
    text.font = .systemFont(ofSize: 17, weight: .semibold)
    addSubview(text)
    addSubview(table)
    for (i, entry) in entries.enumerated() {
      let label = arcadeText(18, i < 4 ? arcadeGold : arcadePaper)
      label.textAlignment = .right
      label.text = entry.1
      let names = ["red seven", "blue seven", "Marill", "Lotad", "Cherries", "Replay", "Lightning"]
      label.accessibilityLabel = entry.0.map { names[$0] }.joined(separator: ", ") + ", " + entry.1
      let icons = entry.0.map { _ in UIImageView() }
      for icon in icons {
        icon.layer.magnificationFilter = .nearest
        table.addSubview(icon)
      }
      table.addSubview(label)
      rows.append((icons, label))
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ sprites: [Int: UIImage]) {
    // The view can be constructed before mount. Keep only the heading break.
    text.text = cartridgeText(emeraldAddress(0x085e_f750), until: 0xfe) + "\n" + cartridgeText(0x085e_f75a)
    for (i, row) in rows.enumerated() {
      for (j, image) in row.0.enumerated() { image.image = sprites[entries[i].0[j]] }
    }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    let side = bounds.width > bounds.height * 1.2
    let size = min(42, side ? bounds.height / 9 : (bounds.height - 84) / 9)
    let width = min(260, side ? bounds.width * 0.52 : bounds.width)
    table.frame = CGRect(
      x: side ? bounds.width - width : bounds.midX - width / 2,
      y: side ? bounds.midY - size * 4.5 : bounds.height - size * 9, width: width, height: size * 9)
    text.frame =
      side
      ? CGRect(x: 3, y: 0, width: table.frame.minX - 12, height: bounds.height)
      : CGRect(x: 4, y: 0, width: bounds.width - 8, height: table.frame.minY - 4)
    let step = min(width * 0.18, size * 1.15)
    for (i, row) in rows.enumerated() {
      for (j, image) in row.0.enumerated() {
        image.frame = CGRect(
          x: CGFloat(j) * step, y: (CGFloat(i) + 0.5) * size - step / 2, width: step, height: step)
      }
      row.1.frame = CGRect(
        x: 3 * step, y: CGFloat(i) * size, width: width - 3 * step - 5, height: size)
      row.1.font = .monospacedDigitSystemFont(ofSize: min(18, size * 0.8), weight: .bold)
    }
  }
}

final class ReelTime: UIView {
  private let mascot = UIImageView()
  private let dial = arcadeText(84, arcadeGold)
  private let halo = CAShapeLayer(), bezel = CAShapeLayer()
  private var poses = [Int: UIImage]()
  private var page: SlotMachine.Page?
  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = true
    layer.cornerRadius = 22
    layer.cornerCurve = .continuous
    layer.borderColor = arcadeGold.cgColor
    layer.borderWidth = 2
    backgroundColor = arcadeInk
    halo.fillColor = arcadeGold.withAlphaComponent(0.32).cgColor
    layer.addSublayer(halo)
    bezel.fillColor = arcadeInk.cgColor
    bezel.strokeColor = arcadeMint.cgColor
    bezel.lineWidth = 4
    layer.addSublayer(bezel)
    mascot.layer.magnificationFilter = .nearest
    dial.textAlignment = .center
    addSubview(mascot)
    addSubview(dial)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let h = bounds.height
    let d = min(w * 0.51, h * 0.9)
    mascot.frame = CGRect(x: w * 0.282 - d / 2, y: (h - d) / 2, width: d, height: d)
    let s = d * 0.68
    dial.frame = CGRect(x: w * 0.76 - s / 2, y: (h - s) / 2, width: s, height: s)
    dial.font = .monospacedDigitSystemFont(ofSize: s * 0.78, weight: .black)
    bezel.path =
      UIBezierPath(roundedRect: dial.frame.insetBy(dx: -4, dy: -4), cornerRadius: 14).cgPath
    let star = UIBezierPath()
    for i in 0..<48 {
      let a = CGFloat(i) * CGFloat.pi / 24
      let r = d * (i % 2 == 0 ? 0.35 : i % 4 == 1 ? 0.64 : 0.51)
      let point = CGPoint(x: mascot.center.x + r * cos(a), y: mascot.center.y + r * sin(a))
      if i == 0 { star.move(to: point) } else { star.addLine(to: point) }
    }
    star.close()
    halo.path = star.cgPath
  }
  func reset() {
    mascot.image = nil
    poses.removeAll()
    page = nil
    halo.removeAllAnimations()
    dial.layer.removeAllAnimations()
  }
  func show(_ p: SlotMachine.Page, art: [Int: Data]) {
    let old = page
    page = p
    if poses[p.pose] == nil, let data = art[p.pose] {
      poses[p.pose] = arcadeImage(data, width: 64, height: 64)
    }
    if let image = poses[p.pose] { mascot.image = image }
    let overload = p.stage >= 14
    let won = p.awarded
    let accent: UIColor = overload ? .systemRed : won ? arcadeMint : arcadeGold
    let glyph = overload ? "×" : String(p.dial)
    let reduce = UIAccessibility.isReduceMotionEnabled
    if dial.text != glyph {
      dial.text = glyph
      if !reduce && (p.stage >= 4 || p.stage == 0) {
        let step = CABasicAnimation(keyPath: "transform.translation.y")
        step.fromValue = min(15, bounds.height * 0.06)
        step.toValue = 0
        step.duration = 0.12
        dial.layer.add(step, forKey: "tumble")
      }
    }
    guard p.stage != old?.stage else { return }
    dial.textColor = accent
    bezel.strokeColor = accent.cgColor
    halo.fillColor = accent.withAlphaComponent(won ? 0.62 : 0.32).cgColor
    if !reduce && p.stage > 1 && p.stage < 11 {
      let bloom = CABasicAnimation(keyPath: "opacity")
      bloom.fromValue = 0.44
      bloom.toValue = 1
      bloom.duration = p.stage < 4 ? 0.72 : 0.28
      bloom.repeatCount = .infinity
      bloom.autoreverses = true
      halo.add(bloom, forKey: "charge")
    } else {
      halo.removeAnimation(forKey: "charge")
    }
  }
}
