import UIKit

let arcadeGold = UIColor(red: 1, green: 0.81, blue: 0.32, alpha: 1)
let arcadeMint = UIColor(red: 0.33, green: 0.94, blue: 0.76, alpha: 1)
let arcadeInk = UIColor(red: 0.028, green: 0.038, blue: 0.10, alpha: 1)
let arcadePaper = UIColor(red: 1, green: 0.973, blue: 0.88, alpha: 1)

func arcadeText(_ size: CGFloat, _ color: UIColor = arcadePaper) -> UILabel {
  let label = UILabel()
  label.font =
    UIFont(name: "AvenirNextCondensed-HeavyItalic", size: size) ?? .boldSystemFont(ofSize: size)
  label.textColor = color
  label.adjustsFontSizeToFitWidth = true
  label.minimumScaleFactor = 0.54
  return label
}

// Shared safe-area-aware bezel for the counter, slots and roulette table.
class ArcadeBezel: UIView {
  fileprivate let shade = CAGradientLayer()
  let title = arcadeText(26), ledger = arcadeText(19, arcadeGold)
  let feedback = UIImpactFeedbackGenerator(style: .soft)
  private(set) var area = CGRect.zero
  override init(frame: CGRect) {
    super.init(frame: frame)
    isHidden = true
    clipsToBounds = true
    backgroundColor = arcadeInk
    shade.colors = [
      UIColor(red: 0.09, green: 0.28, blue: 0.33, alpha: 1).cgColor,
      arcadeInk.cgColor, UIColor(red: 0.15, green: 0.07, blue: 0.20, alpha: 1).cgColor,
    ]
    shade.startPoint = .zero
    shade.endPoint = CGPoint(x: 0.8, y: 1)
    layer.addSublayer(shade)
    ledger.textAlignment = .right
    ledger.font = .monospacedDigitSystemFont(ofSize: 18, weight: .heavy)
    for v in [title, ledger] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }
  func arrange(_ layout: Layout, available: CGRect) {
    frame = layout.mode == .field ? available : layout.screen
    area = available.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 12, dy: 5)
    if area.width > 680 { area = area.insetBy(dx: (area.width - 680) / 2, dy: 0) }
    setNeedsLayout()
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard !area.isEmpty else { return }
    shade.frame = bounds
    title.frame = CGRect(x: area.minX, y: area.minY, width: area.width * 0.51, height: 35)
    ledger.frame = CGRect(
      x: title.frame.maxX + 2, y: area.minY, width: area.width * 0.49 - 2, height: 35)
  }
}

// Keep the counter and both machines on the same ink wash. The curves
// follow the table rather than the screen, including in a folded layout.
private enum ArcadePaint {
  static func sweep(in area: CGRect, reverse: Bool) -> CGPath {
    func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(
        x: area.minX + (reverse ? 1 - x : x) * area.width,
        y: area.minY + (reverse ? 1 - y : y) * area.height)
    }
    let stroke = CGMutablePath()
    stroke.move(to: at(-0.35, 0.74))
    stroke.addQuadCurve(to: at(0.77, 0.16), control: at(0.03, 0.11))
    stroke.addQuadCurve(to: at(0.06, 0.42), control: at(0.37, 0.17))
    stroke.addLine(to: at(0.17, 0.36))
    stroke.addQuadCurve(to: at(-0.35, 0.95), control: at(-0.17, 0.64))
    stroke.closeSubpath()
    stroke.move(to: at(-0.28, 0.6))
    stroke.addQuadCurve(to: at(0.29, 0.19), control: at(-0.04, 0.25))
    stroke.addQuadCurve(to: at(-0.28, 0.6), control: at(-0.07, 0.3))
    return stroke
  }

  static func underline(in area: CGRect) -> CGPath {
    let mark = CGMutablePath()
    let x = area.minX
    let y = area.minY + 33
    let end = x + min(104, area.width * 0.26)
    mark.move(to: CGPoint(x: x - 2, y: y))
    mark.addQuadCurve(to: CGPoint(x: end, y: y - 1), control: CGPoint(x: x + 38, y: y - 3))
    mark.addLine(to: CGPoint(x: x + 19, y: y + 1))
    mark.addLine(to: CGPoint(x: end - 47, y: y + 0.4))
    mark.addLine(to: CGPoint(x: x - 5, y: y + 2.5))
    mark.closeSubpath()
    return mark
  }
}

class CornerBezel: ArcadeBezel {
  private let lead = CAShapeLayer(), tail = CAShapeLayer(), mark = CAShapeLayer()
  private var painted = CGRect.zero

  override init(frame: CGRect) {
    super.init(frame: frame)
    lead.fillColor = arcadeMint.withAlphaComponent(0.075).cgColor
    tail.fillColor = UIColor(red: 1, green: 0.32, blue: 0.43, alpha: 0.075).cgColor
    mark.fillColor = arcadeGold.cgColor
    for stroke in [lead, tail, mark] { shade.addSublayer(stroke) }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !area.isEmpty, area != painted else { return }
    painted = area
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for stroke in [lead, tail, mark] { stroke.frame = shade.bounds }
    lead.path = ArcadePaint.sweep(in: area, reverse: false)
    tail.path = ArcadePaint.sweep(in: area, reverse: true)
    mark.path = ArcadePaint.underline(in: area)
    CATransaction.commit()
  }
}

final class GameCornerHUD: CornerBezel {
  var swipeItems: [UIView] { rows }
  private let prompt = arcadeText(22)
  private let rows = (0..<6).map { _ in StartRow() }
  private weak var menu: GameCorner?
  private var page: GameCorner.Page?
  override init(frame: CGRect) {
    super.init(frame: frame)
    prompt.numberOfLines = 2
    prompt.textAlignment = .center
    prompt.textColor = arcadeMint
    addSubview(prompt)
    for (i, v) in rows.enumerated() {
      addSubview(v)
      v.addAction(
        UIAction { [weak self] _ in
          self?.feedback.impactOccurred(intensity: 0.42)
          self?.menu?.select(i)
        }, for: .touchUpInside)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let p = page, !area.isEmpty else { return }
    let n = p.options.count
    let split = n > 2 && area.height < CGFloat(n) * 46 + 98
    let count = split ? (n + 1) / 2 : n
    let height = min(61, max(44, (area.height - 94) / CGFloat(count)))
    let width = min(418, split ? area.width / 2 : area.width)
    let y = area.midY + 16 - (height * CGFloat(count) + 54) / 2
    prompt.frame = CGRect(x: area.minX, y: y, width: area.width, height: 52)
    for i in p.options.indices {
      let x = split ? area.midX + CGFloat(i % 2 - 1) * width : area.midX - width / 2
      rows[i].frame = CGRect(
        x: x, y: y + 54 + CGFloat(split ? i / 2 : i) * height, width: width, height: height)
    }
  }
  func update(_ model: GameCorner?) {
    menu = model
    guard let p = model?.page else {
      page = nil
      isHidden = true
      return
    }
    let old = page
    if old == p { return }
    page = p
    isHidden = false
    title.text = "GAME CORNER"
    ledger.text = "₽" + p.cash.formatted() + "    ·    " + p.credit.formatted() + " C"
    ledger.accessibilityLabel = "Money \(p.cash), \(p.credit) coins"
    prompt.text = p.prompt
    for (i, row) in rows.enumerated() {
      row.isHidden = !p.options.indices.contains(i)
      if row.isHidden { continue }
      let name = p.options[i]
      let icon: String
      switch name {
      case "No", "Exit": icon = "arrow.uturn.backward"
      case "Yes": icon = "checkmark"
      case "Continue": icon = "chevron.right"
      default:
        icon =
          p.mode == CornerDolls
          ? "gift.fill" : p.mode == CornerTMs ? "opticaldisc" : "circle.circle.fill"
      }
      row.configure(title: name, symbol: icon, selected: p.cursor == i)
      row.isEnabled = p.ready
      row.alpha = p.ready ? 1 : 0.53
    }
    setNeedsLayout()
    layoutIfNeeded()
    if p.mode != old?.mode {
      for (i, row) in rows.enumerated() where !row.isHidden { row.paint(after: Double(i) * 0.02) }
    }
  }
}
